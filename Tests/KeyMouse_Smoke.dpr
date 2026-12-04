program KeyMouse_Smoke;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 本番 AUF2 をロードして公開コールバックだけを検証する。
// オプションのプレビューは送出頂点をソフトウェアで投影した RGB24 と生の PCM を記録する。

{$APPTYPE CONSOLE}
{$POINTERMATH ON}

uses
  System.SysUtils, System.Math, System.Classes, Winapi.Windows,
  AviUtl2FilterTypes in '..\Source\Lib\AviUtl2FilterTypes.pas';

const
  W = 900;
  H = 480;
  Rate = 48000;
  FPS = 30;

type
  TRequired = function: Cardinal; cdecl;
  TInitialize = function(Version: Cardinal): Byte; cdecl;
  TUninitialize = procedure; cdecl;
  TGetTable = function: PFILTER_PLUGIN_TABLE; cdecl;
  TPixel = packed record R,G,B: Byte; end;
  TProjected = record
    X,Y,Z,R,G,B,A: Single;
  end;

var
  Table: PFILTER_PLUGIN_TABLE;
  Video: TFILTER_PROC_VIDEO;
  Audio: TFILTER_PROC_AUDIO;
  Obj: TOBJECT_INFO;
  Scene: TSCENE_INFO;
  Output: TOBJECT_IMAGE_PARAM;
  Culling, Preview, Camera, BufferValid: Boolean;
  VerticesSeen, AnchorWidth, AnchorHeight, ChannelsSeen, Width, Height: Integer;
  Digest: Cardinal;
  PitchSin, PitchCos, YawSin, YawCos, ViewY: Double;
  Pixels: array[0..W*H-1] of TPixel;
  Depth: array[0..W*H-1] of Single;
  PCM: TArray<Single>;
  ModeItem, KeyboardItem, LightItem, HandItem: PFILTER_ITEM_SELECT;
  KeySpeedItem, MouseSpeedItem, MoveSpeedItem, GapItem, AngleItem, VolumeItem: PFILTER_ITEM_TRACK;
  LegacyVolumeItem, ArmLengthItem: PFILTER_ITEM_TRACK;
  FaceTransparencyItem, FrameTransparencyItem, TextTransparencyItem: PFILTER_ITEM_TRACK;
  MeasureGeometry, SeenTranslucent, MixedDepthOrder: Boolean;
  AlphaCounts, ReverseCounts: array[0..100] of Integer;
  SkinMaximumY, GlyphZ: Single;
  TextItem: PFILTER_ITEM_STRING;

procedure Check(Value: Boolean; const Description: string);
begin
  if not Value then raise EInvalidOp.Create(Description);
end;

function FindItem(const Name: string): Pointer;
var
  Current: PPointer;
  Strings: ^TFILTER_ITEM_STRING;
begin
  Current := PPointer(Table^.Items);
  while Current^ <> nil do
  begin
    Strings := Current^;
    if (string(Strings^.Name) = Name) and (string(Strings^.ItemType) <> 'hiderule') then
      Exit(Strings);
    Inc(Current);
  end;
  Result := nil;
end;

function Item(const Name: string): Pointer;
begin
  Result := FindItem(Name);
  if Result = nil then raise EInvalidOp.Create('Item missing: '+Name);
end;

procedure SetImage(Buffer: PPIXEL_RGBA; AWidth,AHeight: Integer); cdecl;
begin
  Width := AWidth;
  Height := AHeight;
end;

procedure SetAnchor(AWidth,AHeight: Integer); cdecl;
begin
  AnchorWidth := AWidth;
  AnchorHeight := AHeight;
end;

function GetOutput(Handle: OBJECT_HANDLE; Offset: Double;
  Data: POBJECT_IMAGE_PARAM; Size: Integer): Boolean; cdecl;
begin
  Result := Size = SizeOf(Output);
  if Result then Data^ := Output;
end;

function GetCameraMode: Integer; cdecl;
begin
  Result := Ord(Camera);
end;

procedure Cull(Value: Boolean); cdecl;
begin
  Culling := Value;
end;

procedure SetSamples(Buffer: System.PSingle; Channel: Integer); cdecl;
begin
  Inc(ChannelsSeen);
  Move(Buffer^,PCM[0],Length(PCM)*SizeOf(Single));
  if (Channel <> 0) and (Channel <> 1) then BufferValid := False;
end;

function Project(const V: TVertexColorNorm): TProjected;
var
  X,Y,Z: Single;
begin
  Y := PitchCos*V.Y-PitchSin*V.Z;
  Z := PitchSin*V.Y+PitchCos*V.Z;
  X := YawCos*V.X+YawSin*Z;
  Result.Z := -YawSin*V.X+YawCos*Z;
  Result.X := W/2+X*1.18;
  Result.Y := H/2+ViewY+Y*1.18;
  Result.R := V.R*255;
  Result.G := V.G*255;
  Result.B := V.B*255;
  Result.A := V.A;
end;

procedure Rasterize(const A,B,C: TProjected);
var
  Area, U,V,T, Z, MinX,MaxX,MinY,MaxY, Background: Single;
  IX,IY,Index: Integer;
begin
  Area := (B.X-A.X)*(C.Y-A.Y)-(B.Y-A.Y)*(C.X-A.X);
  if (Abs(Area) < 0.00001) or (Culling and (Area < 0)) then Exit;
  MinX := Max(0,Floor(Min(A.X,Min(B.X,C.X))));
  MaxX := Min(W-1,Ceil(Max(A.X,Max(B.X,C.X))));
  MinY := Max(0,Floor(Min(A.Y,Min(B.Y,C.Y))));
  MaxY := Min(H-1,Ceil(Max(A.Y,Max(B.Y,C.Y))));
  for IY := Trunc(MinY) to Trunc(MaxY) do
    for IX := Trunc(MinX) to Trunc(MaxX) do
    begin
      U := ((IX+0.5-A.X)*(C.Y-A.Y)-(IY+0.5-A.Y)*(C.X-A.X))/Area;
      V := ((B.X-A.X)*(IY+0.5-A.Y)-(B.Y-A.Y)*(IX+0.5-A.X))/Area;
      T := 1-U-V;
      if (U < 0) or (V < 0) or (T < 0) then Continue;
      Z := T*A.Z+U*B.Z+V*C.Z;
      Index := IY*W+IX;
      if Z >= Depth[Index] then Continue;
      Background := Max(0,1-(T*A.A+U*B.A+V*C.A));
      if Background < 1E-5 then Depth[Index] := Z;
      Pixels[Index].R := EnsureRange(Round(T*A.R+U*B.R+V*C.R+Pixels[Index].R*Background),0,255);
      Pixels[Index].G := EnsureRange(Round(T*A.G+U*B.G+V*C.G+Pixels[Index].G*Background),0,255);
      Pixels[Index].B := EnsureRange(Round(T*A.B+U*B.B+V*C.B+Pixels[Index].B*Background),0,255);
    end;
end;

function DrawPoly(VertexType: Integer; Vertices: Pointer; Count: Integer;
  Resource: PWideChar): Boolean; cdecl;
var
  V: ^TVertexColorNorm;
  Words: PCardinal;
  I, Alpha: Integer;
begin
  Result := (VertexType = VERTEX_TRIANGLE_COLOR_NORM) and Culling and (Count mod 3 = 0)
    and (Count <= 12288) and (Count > 0) and (Vertices <> nil);
  BufferValid := BufferValid and Result;
  if not Result then Exit;
  Inc(VerticesSeen,Count);
  if MeasureGeometry then
  begin
    V := Vertices;
    for I := 0 to Count-1 do
    begin
      Alpha := Round(V[I].A*100);
      Inc(AlphaCounts[Alpha]);
      if V[I].NZ > 0.98 then Inc(ReverseCounts[Alpha]);
      if Alpha < 100 then
      begin
        SeenTranslucent := True;
        BufferValid := BufferValid and (V[I].R <= V[I].A+1E-5) and
          (V[I].G <= V[I].A+1E-5) and (V[I].B <= V[I].A+1E-5);
      end
      else if SeenTranslucent then MixedDepthOrder := True;
      if (Alpha = 100) and (V[I].R > V[I].B+0.12) then
        SkinMaximumY := Max(SkinMaximumY,V[I].Y);
      // F の天面の文字。面を透明にしても押下に追従する。
      if (Alpha = 80) and (V[I].NZ < -0.98) and (Abs(V[I].X+215.25) < 6) and
        (Abs(V[I].Y+34) < 6) then GlyphZ := Min(GlyphZ,V[I].Z);
    end;
  end;
  if Preview then
  begin
    V := Vertices;
    for I := 1 to Count div 3 do
    begin
      Rasterize(Project(V[0]),Project(V[1]),Project(V[2]));
      Inc(V,3);
    end;
  end
  else
  begin
    Words := Vertices;
    for I := 1 to Count*10 do
    begin
      Digest := Cardinal((UInt64(Digest xor Words^)*16777619) and $FFFFFFFF);
      Inc(Words);
    end;
  end;
end;

function Draw(Time: Double): Cardinal;
begin
  Obj.Time := Time;
  Obj.Frame := Round(Time*FPS);
  Digest := 2166136261;
  VerticesSeen := 0;
  FillChar(AlphaCounts,SizeOf(AlphaCounts),0);
  FillChar(ReverseCounts,SizeOf(ReverseCounts),0);
  SkinMaximumY := -MaxSingle;
  GlyphZ := MaxSingle;
  SeenTranslucent := False;
  MixedDepthOrder := False;
  BufferValid := True;
  Check(Table^.Func_Proc_Video(@Video) = 0,'Standard output must be suppressed');
  Check((Width = 1) and (Height = 1) and (AnchorWidth > 600) and
    (AnchorHeight > 250) and BufferValid and not Culling,'Video callback state');
  if Output.Alpha > 0 then Check(VerticesSeen > 10000,'Missing geometry')
  else Check(VerticesSeen = 0,'Zero opacity still draws');
  Result := Digest;
end;

function Sound(Start: Int64; Count: Integer): TArray<Single>;
begin
  Obj.SampleIndex := Start;
  Obj.SampleNum := Count;
  ChannelsSeen := 0;
  BufferValid := True;
  SetLength(PCM,Count);
  Check(Table^.Func_Proc_Audio(@Audio) = 1,'Audio callback failed');
  Check((ChannelsSeen = 2) and BufferValid,'Stereo output');
  Result := Copy(PCM);
end;

function Peak(const Samples: TArray<Single>): Single;
var
  S: Single;
begin
  Result := 0;
  for S in Samples do Result := Max(Result,Abs(S));
end;

procedure VerifyKeyboardAppearance;
var
  DefaultSkinY, DefaultZ: Single;
  DefaultDigest: Cardinal;
begin
  ModeItem^.Value := 2;
  TextItem^.Value := 'F';
  LightItem^.Value := 0;
  Camera := True;
  MeasureGeometry := True;
  DefaultDigest := Draw(0);
  DefaultSkinY := SkinMaximumY;
  Check(AlphaCounts[100] = 129864,'Default opaque keyboard changed topology');
  FaceTransparencyItem^.Value := 90;
  FrameTransparencyItem^.Value := 40;
  TextTransparencyItem^.Value := 20;
  Output.RY := 174;
  Draw(0);
  Check((AlphaCounts[10] > 0) and (AlphaCounts[60] > 0) and (AlphaCounts[80] > 0) and
    (ReverseCounts[80] > 0) and (AlphaCounts[0] = 0) and not MixedDepthOrder,
    'Keyboard opacity layers, reverse text or camera pass order');
  Check(SameValue(DefaultSkinY,SkinMaximumY,1E-5),'Keyboard opacity affected skin');
  FaceTransparencyItem^.Value := 100;
  Draw(0);
  Check((AlphaCounts[10] = 0) and (AlphaCounts[60] > 0) and
    (AlphaCounts[80] > 0) and (AlphaCounts[0] = 0),'Transparent faces still emitted');
  FrameTransparencyItem^.Value := 100;
  Draw(0);
  DefaultZ := GlyphZ;
  Check((AlphaCounts[60] = 0) and (AlphaCounts[80] > 0) and
    (DefaultZ < 0),'Legend-only appearance');
  Draw(0.09048);
  Check(GlyphZ > DefaultZ+1,'Legend did not follow pressed key');
  TextTransparencyItem^.Value := 100;
  Draw(0);
  Check((AlphaCounts[80] = 0) and (AlphaCounts[100] > 10000) and
    SameValue(DefaultSkinY,SkinMaximumY,1E-5),'Hidden keyboard removed other objects');
  FaceTransparencyItem^.Value := 0;
  FrameTransparencyItem^.Value := 0;
  TextTransparencyItem^.Value := 0;
  Output.RY := 0;
  Check(Draw(0) = DefaultDigest,'Default appearance not restored');
  ArmLengthItem^.Value := 200;
  Draw(0);
  Check(SkinMaximumY > DefaultSkinY+25,'Longer forearm did not extend');
  ArmLengthItem^.Value := 1;
  Draw(0);
  Check(SkinMaximumY < DefaultSkinY-20,'Shorter forearm did not contract');
  ArmLengthItem^.Value := 100;
  Check(Draw(0) = DefaultDigest,'Entered arm length 100 differs from the default');
  MeasureGeometry := False;
  Camera := False;
end;

procedure VerifyEnteredDefaults;
const
  Times: array[0..6] of Double = (0,0.07,0.28,0.84,1.4,2.4,3.5);
var
  Frames: array[Low(Times)..High(Times)] of Cardinal;
  InitialPCM, EnteredPCM: TArray<Single>;
  I: Integer;
begin
  for I := Low(Times) to High(Times) do Frames[I] := Draw(Times[I]);
  InitialPCM := Sound(0,Rate*4);
  KeySpeedItem^.Value := 160;
  MouseSpeedItem^.Value := 80;
  MoveSpeedItem^.Value := 50;
  Draw(0.07);
  Sound(0,Rate*4);

  KeySpeedItem^.Value := 100;
  MouseSpeedItem^.Value := 100;
  MoveSpeedItem^.Value := 100;
  for I := Low(Times) to High(Times) do
    Check(Draw(Times[I]) = Frames[I],'Entered speed defaults change the frame');
  EnteredPCM := Sound(0,Rate*4);
  Check(CompareMem(@InitialPCM[0],@EnteredPCM[0],Length(InitialPCM)*SizeOf(Single)),
    'Entered speed defaults change the audio');
end;

procedure Verify;
var
  Idle, Mid, Ended, A, B: Cardinal;
  Baseline, Part, Other: TArray<Single>;
  Count, Offset, I: Integer;
  Started: UInt64;
begin
  ModeItem^.Value := 0;
  Idle := Draw(0);
  Writeln('Vertices (desktop, unlit): ',VerticesSeen);
  Check(Draw(4) = Idle,'Stopped video moved');
  Check(Peak(Sound(0,Rate)) = 0,'Stopped mode produced sound');
  ModeItem^.Value := 2;
  TextItem^.Value := '[EnTeR][Mouse]';
  Mid := Draw(0.185);
  Check(Mid <> Idle,'Enter pose did not move');
  Check(Draw(0.92) <> Draw(1.40),'Mouse pose did not move');
  Ended := Draw(3);
  Check((Ended = Idle) and (Draw(0.185) = Mid) and (Draw(0) = Idle),'Manual end or seek');
  Baseline := Sound(0,Rate*3);
  Check(Peak(Baseline) > 0.06,'No visible audio signal');
  Check(Peak(Copy(Baseline,0,Round(0.18*Rate))) = 0,'Audio before strike');
  Check(Peak(Copy(Baseline,Round(0.193*Rate),160)) > 0.05,'Enter onset');
  Check(Peak(Copy(Baseline,Round(0.912*Rate),200)) > 0.05,'Mouse onset');
  Check(Peak(Copy(Baseline,Round(2.3*Rate))) = 0,'Manual end loops audio');
  Offset := 0;
  while Offset < Length(Baseline) do
  begin
    Count := Min(1799,Length(Baseline)-Offset);
    Part := Sound(Offset,Count);
    Check(CompareMem(@Part[0],@Baseline[Offset],Count*SizeOf(Single)),'Audio block size changes samples');
    Inc(Offset,Count);
  end;
  VolumeItem^.Value := 0;
  Check(Peak(Sound(0,Rate*3)) = 0,'Volume zero not silent');
  VolumeItem^.Value := 45;
  Other := Sound(0,Rate*3);
  Check(CompareMem(@Other[0],@Baseline[0],Length(Baseline)*SizeOf(Single)),'Audio seek differs');

  TextItem^.Value := 'A';
  Other := Sound(0,Rate);
  Offset := Round(0.09048*Rate);
  Check(Peak(Copy(Other,0,Offset)) = 0,'Audio before letter strike');
  Check(Peak(Copy(Other,Offset,Rate div 100)) > 0.05,'Letter onset');
  Part := Sound(Offset+137,1799);
  Check(CompareMem(@Part[0],@Other[Offset+137],Length(Part)*SizeOf(Single)),'Letter audio seek differs');

  KeyboardItem^.Value := 1;
  TextItem^.Value := '[3]';
  A := Draw(0.101);
  TextItem^.Value := '3';
  Check(Draw(0.101) = A,'Laptop numpad fallback');
  KeyboardItem^.Value := 0;
  A := Draw(0.15);
  TextItem^.Value := '[3]';
  Check(Draw(0.15) <> A,'Desktop number and numpad key are identical');
  TextItem^.Value := '[]漢字[unknown]'+#13#10+'[[[F12][Tab][Esc][BackSpace][Space][Up][Down][Left][Right]';
  Check(Draw(0.16) <> Idle,'CRLF token parsing');
  TextItem^.Value := '[unknown]漢字';
  Check(Draw(1) = Idle,'Unsupported text produced a keystroke');
  ModeItem^.Value := 1;
  A := Draw(0.10);
  Check(Draw(500.20) <> Idle,'Auto ended prematurely');
  Check(Draw(0.10) = A,'Auto seek differs');
  KeySpeedItem^.Value := 200;
  Check(Draw(0.05) = A,'Speed scaling');
  KeySpeedItem^.Value := 2;
  Check(Draw(0.05) = A,'Saved fractional speed');
  KeySpeedItem^.Value := 100;
  LegacyVolumeItem^.Value := 0;
  Check(Peak(Sound(0,Rate*3)) = 0,'Saved legacy volume');
  LegacyVolumeItem^.Value := 45;
  ModeItem^.Value := 2;
  TextItem^.Value := '[Mouse]';
  MouseSpeedItem^.Value := 200;
  Check(Peak(Sound(Round(0.416*Rate),220)) = 0,'Fast mouse sounded before its click');
  Check(Peak(Sound(Round(0.434*Rate),220)) > 0.05,'Fast mouse click did not follow mouse speed');
  MouseSpeedItem^.Value := 100;
  MoveSpeedItem^.Value := 50;
  Check(Peak(Sound(Round(0.847*Rate),220)) = 0,'Slow transfer sounded before reaching the mouse');
  Check(Peak(Sound(Round(0.866*Rate),220)) > 0.05,'Click did not follow hand transfer speed');
  MoveSpeedItem^.Value := 200;
  Check(Peak(Sound(Round(0.394*Rate),220)) > 0.05,'Transfer value 200 did not scale the standard transfer');
  MoveSpeedItem^.Value := 100;
  ModeItem^.Value := 0;
  for I := 1 to 3 do
  begin
    LightItem^.Value := I;
    B := Draw(0);
    Check(B <> Idle,'Lighting mode has no change');
    Idle := B;
  end;
  HandItem^.Value := 2;
  Check(Draw(0) <> Idle,'Hand style has no change');
  HandItem^.Value := 0;
  KeyboardItem^.Value := 1;
  Output.RX := -26;
  Output.RY := 11;
  AngleItem^.Value := 109;
  A := Draw(0);
  AngleItem^.Value := 142;
  Check(Draw(0) <> A,'Hinge does not rotate');
  Camera := True;
  B := Draw(0);
  Check(B <> A,'Camera depth route');
  Output.Alpha := 0;
  Draw(0);
  Output.Alpha := 0.55;
  Check(Draw(0) <> B,'Translucent depth route');
  Output.Alpha := 1;
  Camera := False;
  KeyboardItem^.Value := 0;
  ModeItem^.Value := 2;
  TextItem^.Value := '[Mouse]';
  A := Draw(0.55);
  GapItem^.Value := 107;
  Check(Draw(0.55) <> A,'Gap adjustment has no effect');
  GapItem^.Value := 18;
  Started := GetTickCount64;
  for I := 0 to 15 do Draw(I/FPS);
  Writeln('Video + geometry hash, standard path, 16 frames: ',GetTickCount64-Started,' ms');
  Writeln('PASS: registration, timeline, AV synchronization, seeks, layout, lighting and camera');
end;

procedure WritePreview(const Dir,Name: string; Laptop: Boolean; AutoMode: Boolean = False; Behind: Boolean = False);
var
  Track, Snd: TFileStream;
  Samples: TArray<Single>;
  I,J: Integer;
const
  Frames = FPS*5;
begin
  Preview := True;
  ModeItem^.Value := 2;
  KeyboardItem^.Value := Ord(Laptop);
  KeySpeedItem^.Value := 100;
  MouseSpeedItem^.Value := 100;
  MoveSpeedItem^.Value := 100;
  LightItem^.Value := 3*Ord(Laptop);
  AngleItem^.Value := 114;
  TextItem^.Value := 'Search[Enter][Mouse]OK[Enter]';
  Output.RX := -26*Ord(Laptop);
  Output.RY := 11*Ord(Laptop);
  if AutoMode then
  begin
    // 配置時の自動入力で、機能キーやカーソル移動へ移ることを確認する。
    ModeItem^.Value := 1;
    Output.RX := -40;
    Output.RY := -15;
  end;
  if Behind then
  begin
    Camera := True;
    Output.RX := -19;
    Output.RY := 164;
    FaceTransparencyItem^.Value := 90;
    FrameTransparencyItem^.Value := 40;
    TextTransparencyItem^.Value := 20;
  end;
  ViewY := -22+111*Ord(Laptop);
  SinCos(DegToRad(Output.RX),PitchSin,PitchCos);
  SinCos(DegToRad(Output.RY),YawSin,YawCos);
  Track := TFileStream.Create(Dir+Name+'.rgb',fmCreate);
  try
    for I := 0 to Frames-1 do
    begin
      FillChar(Pixels,SizeOf(Pixels),164);
      for J := 0 to High(Depth) do Depth[J] := 1E10;
      Draw(I/FPS);
      Track.WriteBuffer(Pixels,SizeOf(Pixels));
    end;
  finally
    Track.Free;
  end;
  Samples := Sound(0,Rate*5);
  Snd := TFileStream.Create(Dir+Name+'.f32',fmCreate);
  try
    Snd.WriteBuffer(Samples[0],Length(Samples)*SizeOf(Single));
  finally
    Snd.Free;
  end;
end;

procedure Run;
var
  DLL: HMODULE;
  Init: TInitialize;
  Done: TUninitialize;
  Required: TRequired;
  GetTable: TGetTable;
  Directory: string;
  OpaqueOnly: Boolean;
begin
  Check(ParamCount >= 1,'Expected path to the AUF2');
  Check((SizeOf(TVertexColorNorm) = 40) and (NativeUInt(@Audio.UserData)-NativeUInt(@Audio) = 72),
    'AviUtl2 Win64 ABI mismatch');
  DLL := LoadLibrary(PWideChar(ParamStr(1)));
  Check(DLL <> 0,'LoadLibrary failed: '+SysErrorMessage(GetLastError));
  try
    @Init := GetProcAddress(DLL,'InitializePlugin');
    @Done := GetProcAddress(DLL,'UninitializePlugin');
    @Required := GetProcAddress(DLL,'RequiredVersion');
    @GetTable := GetProcAddress(DLL,'GetFilterPluginTable');
    Check(Assigned(Init) and Assigned(Done) and Assigned(Required) and Assigned(GetTable),
      'Missing exports');
    Check((Required() = 2011600) and (Init(2011500) = 0) and (Init(2011800) = 1),
      'Unsupported version or renderer initialization');
    try
      Table := GetTable();
      Check((Table <> nil) and (Table^.Name = 'キーボード・マウス操作') and
        (Table^.Label_ = 'SYNC') and (Table^.Flag = 23),'Media object registration');
      ModeItem := Item('操作モード');
      KeyboardItem := Item('キーボード');
      LightItem := Item('キーボード照明');
      TextItem := Item('手動入力');
      HandItem := Item('手の描画スタイル');
      OpaqueOnly := SameText(ParamStr(2),'--opaque-signature');
      if not OpaqueOnly then
      begin
        KeySpeedItem := Item('キー速度');
        MouseSpeedItem := Item('マウス速度');
        MoveSpeedItem := Item('移動速度');
        Check(FindItem('操作速度 (%)') = nil,'Legacy speed can override the visible settings');
        LegacyVolumeItem := Item('効果音量 (%)');
        ArmLengthItem := Item('腕の長さ');
        FaceTransparencyItem := Item('面の透明度');
        FrameTransparencyItem := Item('枠の透明度');
        TextTransparencyItem := Item('文字の透明度');
        VolumeItem := Item('効果音量');
        Check((KeySpeedItem^.Value = 100) and (MouseSpeedItem^.Value = 100) and
          (MoveSpeedItem^.Value = 100) and (ArmLengthItem^.Value = 100) and
          (FaceTransparencyItem^.Value = 0) and (FrameTransparencyItem^.Value = 0) and
          (TextTransparencyItem^.Value = 0),'Default speed, appearance or arm length');
        Check((KeySpeedItem^.Step = 1) and (MouseSpeedItem^.Step = 1) and
          (MoveSpeedItem^.Step = 1),'Speed fields should use integer steps');
        Check((ArmLengthItem^.S = 1) and (ArmLengthItem^.E = 200) and
          (ArmLengthItem^.Step = 1),'Arm length range or step');
        Check((LightItem^.Value = 0) and (TextItem^.ItemType = 'text'),'Default illumination or memo ABI');
      end;
      GapItem := Item('左右の間隔');
      AngleItem := Item('モニター開閉角度');
      Scene.Rate := FPS;
      Scene.Scale := 1;
      Scene.SampleRate := Rate;
      Obj.ChannelNum := 2;
      Output.SX := 1; Output.SY := 1; Output.SZ := 1; Output.Alpha := 1;
      Video.Scene := @Scene;
      Video.Object_ := @Obj;
      Video.SetImageData := SetImage;
      Video.SetDefaultAnchor := SetAnchor;
      Video.GetOutputImageParam := GetOutput;
      Video.SetCullingState := Cull;
      Video.GetCameraMode := GetCameraMode;
      Video.DrawPoly := DrawPoly;
      Audio.Scene := @Scene;
      Audio.Object_ := @Obj;
      Audio.SetSampleData := SetSamples;
      Video.UserData := Table^.Func_Create(1);
      Check(Video.UserData <> nil,'Session creation failed');
      Audio.UserData := Video.UserData;
      try
        if OpaqueOnly then
        begin
          ModeItem^.Value := 0;
          Writeln('Opaque standard: ',IntToHex(Draw(0),8),' ',VerticesSeen);
          Camera := True;
          Writeln('Opaque camera: ',IntToHex(Draw(0),8),' ',VerticesSeen);
          Exit;
        end;
        VerifyEnteredDefaults;
        Verify;
        VerifyKeyboardAppearance;
        Writeln('PASS: independent keyboard opacity, reverse lettering, camera order and arm length');
        if ParamCount >= 2 then
        begin
          Directory := IncludeTrailingPathDelimiter(ParamStr(2));
          ForceDirectories(Directory);
          if ParamStr(3) = '' then
          begin
            WritePreview(Directory,'Desktop',False);
            WritePreview(Directory,'Laptop',True);
          end;
          if not SameText(ParamStr(3),'behind') then WritePreview(Directory,'Auto',False,True);
          if not SameText(ParamStr(3),'auto') then WritePreview(Directory,'Behind',False,True,True);
        end;
      finally
        Table^.Func_Destroy(1,Video.UserData);
      end;
    finally
      Done;
    end;
  finally
    FreeLibrary(DLL);
  end;
end;

begin
  try
    Run;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName+': '+E.Message);
      ExitCode := 1;
    end;
  end;
end.
