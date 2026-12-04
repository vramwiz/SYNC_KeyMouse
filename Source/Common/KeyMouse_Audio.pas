unit KeyMouse_Audio;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 打鍵とマウスクリックを、帯域ごとに異なる減衰を持つノイズから合成する。
// 元のサンプル位置だけで計算し、バッファ分割やシークで音が変わらない。

interface

uses KeyMouse_Timeline;

// 指示列と先頭サンプル番号から、指定個数のモノラル float PCM を Buffer へ書く。
procedure Synthesize(Playback: TPlayback; StartSample: Int64; Count, SampleRate: Integer;
  Volume: Double; var Buffer: TArray<Single>);

implementation

uses System.Math, KeyMouse_Keyboard;

const
  MaxTail = 0.073;
  VoiceSampleRate = 48000;
  VoiceLastSample = (55*VoiceSampleRate) div 1000;
  KeyVoiceCount = 16;
  MouseVoiceCount = 8;
  EnterBodyGain = 1.18;

type
  TStrikeVoice = record
    Contact, Body: array[0..VoiceLastSample] of Single;
  end;

  TBandPass = record
    Feed, Feedback1, Feedback2: Double;
    Input1, Input2, Output1, Output2: Double;
  end;

var
  KeyVoices: array[0..KeyVoiceCount-1] of TStrikeVoice;
  MouseVoices: array[0..MouseVoiceCount-1] of TStrikeVoice;

function Noise(Seed: Cardinal; Sample: Integer): Double;
var
  H: UInt64;
begin
  H := (UInt64(Seed)*747796405+UInt64(Sample)*2891336453) and $FFFFFFFF;
  H := ((H xor (H shr 16))*2246822519) and $FFFFFFFF;
  Result := (H shr 8)/8388607.5-1;
end;

function BandPass(Frequency, Quality: Double): TBandPass;
var
  W, Alpha, Divisor: Double;
begin
  Result := Default(TBandPass);
  W := 2*Pi*Frequency/VoiceSampleRate;
  Alpha := Sin(W)/(2*Quality);
  Divisor := 1+Alpha;
  Result.Feed := Alpha/Divisor;
  Result.Feedback1 := 2*Cos(W)/Divisor;
  Result.Feedback2 := (Alpha-1)/Divisor;
end;

function FilterNoise(var Filter: TBandPass; Input: Double): Double; inline;
begin
  Result := Filter.Feed*(Input-Filter.Input2)+
    Filter.Feedback1*Filter.Output1+Filter.Feedback2*Filter.Output2;
  Filter.Input2 := Filter.Input1;
  Filter.Input1 := Input;
  Filter.Output2 := Filter.Output1;
  Filter.Output1 := Result;
end;

function Burst(Elapsed, Rise, Decay: Double): Double; inline;
begin
  if Elapsed <= 0 then Exit(0);
  Result := Min(1.0,Elapsed/Rise)*Exp(-Elapsed/Decay);
end;

procedure NormalizeVoice(var Voice: TStrikeVoice; MaxBodyGain: Double);
var
  I: Integer;
  Peak, Scale: Double;
begin
  Peak := 0;
  for I := 0 to VoiceLastSample do
    Peak := Max(Peak,Abs(Voice.Contact[I])+MaxBodyGain*Abs(Voice.Body[I]));
  Scale := 0.90/Peak;
  for I := 0 to VoiceLastSample do
  begin
    Voice.Contact[I] := Scale*Voice.Contact[I];
    Voice.Body[I] := Scale*Voice.Body[I];
  end;
end;

procedure GenerateKeyVoice(var Voice: TStrikeVoice; Seed: Cardinal);
var
  HighBand, HighContour, MidBand, LowBand, LowContour: TBandPass;
  I: Integer;
  Follow, Rattle, Strength, T, Fade, NoiseHigh, NoiseLow: Double;
begin
  // 接点の短い衝撃が数 ms の間に不規則に重なり、低域は遅れて立ち上がる。
  Follow := 0.0029+0.0009*Noise(Seed,0);
  Rattle := 0.008+0.002*Noise(Seed,1);
  Strength := 0.86+0.17*Noise(Seed,2);
  HighBand := BandPass(7150+950*Noise(Seed,3),1.30);
  HighContour := BandPass(7700+650*Noise(Seed,3),1.26);
  MidBand := BandPass(830+230*Noise(Seed,4),0.72);
  LowBand := BandPass(152+36*Noise(Seed,5),0.62);
  LowContour := BandPass(124+28*Noise(Seed,5),0.53);
  for I := 0 to VoiceLastSample do
  begin
    T := I/VoiceSampleRate;
    Fade := Min(1.0,(VoiceLastSample-I)/(0.012*VoiceSampleRate));
    NoiseHigh := FilterNoise(HighBand,Noise(Seed,I+8));
    NoiseLow := FilterNoise(LowBand,Noise(Seed xor $3E2869B1,I+8));
    Voice.Contact[I] := 1.40*Fade*FilterNoise(HighContour,NoiseHigh)*
      (0.54*Burst(T,0.00030,0.0022)+1.16*Strength*Burst(T-Follow,0.00045,0.00275)+
       0.19*Burst(T-Rattle,0.00045,0.0030)+0.13*Burst(T-0.015,0.0007,0.0028));
    Voice.Body[I] := Fade*(
      5.1*FilterNoise(LowContour,NoiseLow)*Burst(T-0.0007,0.008,0.014)+
      0.51*FilterNoise(MidBand,Noise(Seed xor $716CA403,I+8))*
        (Burst(T-0.0006,0.0019,0.0045)+0.48*Burst(T-Follow,0.0016,0.0065)));
  end;
  NormalizeVoice(Voice,EnterBodyGain);
end;

procedure GenerateMouseVoice(var Voice: TStrikeVoice; Seed: Cardinal);
var
  Snap, SnapContour, Shell, ShellContour, Contact, Housing: TBandPass;
  I: Integer;
  Delay, Rebound, Bias, T, Fade, SnapNoise, ShellNoise, ContactNoise, HousingNoise: Double;
begin
  // スイッチの衝撃は主に 3～12 kHz。押し切った直後の反発と、筐体に残る弱い音を重ねる。
  Delay := 0.00145+0.00035*Noise(Seed,0);
  Rebound := Delay+0.0020+0.00055*Noise(Seed,1);
  Bias := Noise(Seed,2);
  Snap := BandPass(9000+650*Bias,1.50);
  SnapContour := BandPass(9550+450*Bias,1.50);
  Shell := BandPass(5600-400*Bias,0.98);
  ShellContour := BandPass(6220-320*Bias,0.93);
  Contact := BandPass(2700+280*Noise(Seed,3),0.85);
  Housing := BandPass(670+95*Noise(Seed,4),0.63);
  for I := 0 to VoiceLastSample do
  begin
    T := I/VoiceSampleRate;
    Fade := EnsureRange((0.036-T)/0.008,0.0,1.0);
    SnapNoise := FilterNoise(Snap,Noise(Seed,I+8));
    ShellNoise := FilterNoise(Shell,Noise(Seed xor $382719C5,I+8));
    ContactNoise := FilterNoise(Contact,Noise(Seed xor $1A9B7371,I+8));
    HousingNoise := FilterNoise(Housing,Noise(Seed xor $71A84EB2,I+8));

    Voice.Contact[I] := Fade*(
      (1.12+0.18*Bias)*FilterNoise(SnapContour,SnapNoise)*
        (0.44*Burst(T,0.00032,0.0016)+Burst(T-Delay,0.00055,0.0025)+
         0.25*Burst(T-Rebound,0.00030,0.0021))+
      (0.83-0.12*Bias)*FilterNoise(ShellContour,ShellNoise)*
        (0.39*Burst(T,0.00042,0.0018)+Burst(T-Delay,0.00062,0.0032)+
         0.11*Burst(T-0.006,0.0008,0.0042)));
    Voice.Body[I] := Fade*(
      0.18*ContactNoise*(Burst(T,0.00075,0.0031)+0.55*Burst(T-Delay,0.00085,0.0043))+
      0.46*HousingNoise*Burst(T-0.0010,0.0018,0.0078));
  end;
  NormalizeVoice(Voice,1);
end;

procedure GenerateVoices;
var
  I: Integer;
begin
  for I := Low(KeyVoices) to High(KeyVoices) do
    GenerateKeyVoice(KeyVoices[I],$42E71671+Cardinal(I)*254329);
  for I := Low(MouseVoices) to High(MouseVoices) do
    GenerateMouseVoice(MouseVoices[I],$38BCE945+Cardinal(I)*318967);
end;

function VoiceSample(const Voice: TStrikeVoice; T, ContactGain, BodyGain: Double): Double;
var
  Position, Fraction, First, Next: Double;
  I: Integer;
begin
  Position := T*VoiceSampleRate;
  I := Trunc(Position);
  if I >= VoiceLastSample then Exit(0);
  Fraction := Position-I;
  First := ContactGain*Voice.Contact[I]+BodyGain*Voice.Body[I];
  Next := ContactGain*Voice.Contact[I+1]+BodyGain*Voice.Body[I+1];
  Result := First+Fraction*(Next-First);
end;

procedure Synthesize(Playback: TPlayback; StartSample: Int64; Count, SampleRate: Integer;
  Volume: Double; var Buffer: TArray<Single>);
var
  Action: TAction;
  Cursor, Limit, Start, T, Gain, Value, ContactGain, BodyGain, Strength: Double;
  LastSample, StrikeAt, First, Last, Sample: Int64;
  N, Local, VoiceIndex, VoiceCount: Integer;
  Seed: Cardinal;
begin
  SetLength(Buffer,Count);
  if Count = 0 then Exit;
  FillChar(Buffer[0],Count*SizeOf(Single),0);
  if (Volume <= 0) or (SampleRate <= 0) then Exit;
  LastSample := StartSample+Count-1;
  Cursor := Max(0,StartSample/SampleRate-MaxTail-1/SampleRate);
  Limit := (LastSample+0.5)/SampleRate;
  Gain := 0.78*Volume;
  // 低いサンプルレートでは高域の接触音を抑える。
  ContactGain := EnsureRange((SampleRate-16000)/12000,0.0,1.0);
  N := Ceil(MaxTail*SampleRate);
  while (Cursor <= Limit) and Playback.AtTime(Cursor,Action,Start) do
  begin
    if Action.Strike >= 0 then
    begin
      StrikeAt := Round((Start+Action.Strike)*SampleRate);
      First := Max(StartSample,StrikeAt);
      Last := Min(LastSample,StrikeAt+N-1);
      Seed := Cardinal((StrikeAt xor (Int64(Action.Code) shl 21)) and $FFFFFFFF);
      VoiceCount := KeyVoiceCount;
      if Action.Code = KeyMouseAction then
        VoiceCount := MouseVoiceCount;
      VoiceIndex := Min(VoiceCount-1,Trunc((Noise(Seed,0)+1)*0.5*VoiceCount));
      Strength := 0.91+0.09*Noise(Seed,2);
      case Action.Code of
        KeyMouseAction: BodyGain := 1;
        KeyEnter: BodyGain := EnterBodyGain;
        Ord(' '): BodyGain := 1.10;
      else
        BodyGain := 0.93+0.07*Noise(Seed,1);
      end;
      for Sample := First to Last do
      begin
        Local := Integer(Sample-StrikeAt);
        T := Local/SampleRate;
        if Action.Code = KeyMouseAction then
          Value := Strength*VoiceSample(MouseVoices[VoiceIndex],T,ContactGain,BodyGain)
        else
          Value := Strength*VoiceSample(KeyVoices[VoiceIndex],T,ContactGain,BodyGain);
        Buffer[Sample-StartSample] := Buffer[Sample-StartSample]+
          Gain*Value*(1-Sqr(T/MaxTail));
      end;
    end;
    Cursor := Start+Action.Duration+1E-8;
  end;
end;

initialization
  GenerateVoices;

end.
