unit KeyMouse_Audio;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 打鍵とクリックを減衰振動と短いノイズで合成する。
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

function Noise(Seed: Cardinal; Sample: Integer): Double;
var
  H: UInt64;
begin
  H := (UInt64(Seed)*747796405+UInt64(Sample)*2891336453) and $FFFFFFFF;
  H := ((H xor (H shr 16))*2246822519) and $FFFFFFFF;
  Result := (H shr 8)/8388607.5-1;
end;

function SampleSound(Code: Integer; T,N: Double): Double;
var
  Fast, Body, Tail, Attack: Double;
begin
  Attack := Min(1.0,T*5700);
  case Code of
    KeyMouseAction:
      begin
        Fast := (0.46*N+0.38*Sin(2*Pi*2480*T))*Exp(-410*T);
        Body := 0.31*Sin(2*Pi*1420*T)*Exp(-235*T);
        Tail := T-0.011;
        if Tail > 0 then
          Body := Body+Min(1.0,4900*Tail)*0.21*Sin(2*Pi*1930*Tail)*Exp(-395*Tail);
      end;
    KeyEnter:
      begin
        Fast := 0.39*N*Exp(-193*T);
        Body := 0.46*Sin(2*Pi*250*T)*Exp(-91*T)+
          0.23*Sin(2*Pi*675*T)*Exp(-142*T);
      end;
  else
    Fast := (0.43*N+0.18*Sin(2*Pi*1570*T))*Exp(-232*T);
    Body := 0.36*Sin(2*Pi*537*T)*Exp(-113*T);
  end;
  Result := Attack*(Fast+Body);
end;

procedure Synthesize(Playback: TPlayback; StartSample: Int64; Count, SampleRate: Integer;
  Volume: Double; var Buffer: TArray<Single>);
var
  Action: TAction;
  Cursor, Limit, Start, T, Gain: Double;
  LastSample, StrikeAt, First, Last, Sample: Int64;
  N, Local: Integer;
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
  N := Ceil(MaxTail*SampleRate);
  while (Cursor <= Limit) and Playback.AtTime(Cursor,Action,Start) do
  begin
    if Action.Strike >= 0 then
    begin
      StrikeAt := Round((Start+Action.Strike)*SampleRate);
      First := Max(StartSample,StrikeAt);
      Last := Min(LastSample,StrikeAt+N-1);
      Seed := Cardinal((StrikeAt xor (Int64(Action.Code) shl 21)) and $FFFFFFFF);
      for Sample := First to Last do
      begin
        Local := Integer(Sample-StrikeAt);
        T := Local/SampleRate;
        Buffer[Sample-StartSample] := Buffer[Sample-StartSample]+
          Gain*SampleSound(Action.Code,T,Noise(Seed,Local))*(1-Sqr(T/MaxTail));
      end;
    end;
    Cursor := Start+Action.Duration+1E-8;
  end;
end;

end.
