program KeyMouse_Smoke;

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
    X,Y,Z,R,G,B: Single;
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
  SpeedItem, GapItem, AngleItem, VolumeItem: PFILTER_ITEM_TRACK;
  TextItem: PFILTER_ITEM_STRING;

procedure Check(Value: Boolean; const Description: string);
begin
  if not Value then raise EInvalidOp.Create(Description);
end;

function Item(const Name: string): Pointer;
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
  raise EInvalidOp.Create('Item missing: '+Name);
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
end;

procedure Rasterize(const A,B,C: TProjected);
var
  Area, U,V,T, Z, MinX,MaxX,MinY,MaxY: Single;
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
      Depth[Index] := Z;
      Pixels[Index].R := EnsureRange(Round(T*A.R+U*B.R+V*C.R),0,255);
      Pixels[Index].G := EnsureRange(Round(T*A.G+U*B.G+V*C.G),0,255);
      Pixels[Index].B := EnsureRange(Round(T*A.B+U*B.B+V*C.B),0,255);
    end;
end;

function DrawPoly(VertexType: Integer; Vertices: Pointer; Count: Integer;
  Resource: PWideChar): Boolean; cdecl;
var
  V: ^TVertexColorNorm;
  Words: PCardinal;
  I: Integer;
begin
  Result := (VertexType = VERTEX_TRIANGLE_COLOR_NORM) and Culling and (Count mod 3 = 0)
    and (Count <= 12288) and (Count > 0) and (Vertices <> nil);
  BufferValid := BufferValid and Result;
  if not Result then Exit;
  Inc(VerticesSeen,Count);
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
  Check(Draw(1.46) <> Draw(2.05),'Mouse pose did not move');
  Ended := Draw(3);
  Check((Ended = Idle) and (Draw(0.185) = Mid) and (Draw(0) = Idle),'Manual end or seek');
  Baseline := Sound(0,Rate*3);
  Check(Peak(Baseline) > 0.06,'No visible audio signal');
  Check(Peak(Copy(Baseline,0,Round(0.18*Rate))) = 0,'Audio before strike');
  Check(Peak(Copy(Baseline,Round(0.193*Rate),160)) > 0.05,'Enter onset');
  Check(Peak(Copy(Baseline,Round(1.468*Rate),200)) > 0.05,'Mouse onset');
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
  SpeedItem^.Value := 200;
  Check(Draw(0.05) = A,'Speed scaling');
  SpeedItem^.Value := 100;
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
  A := Draw(1.07);
  GapItem^.Value := 107;
  Check(Draw(1.07) <> A,'Gap adjustment has no effect');
  GapItem^.Value := 18;
  Started := GetTickCount64;
  for I := 0 to 15 do Draw(I/FPS);
  Writeln('Video + geometry hash, standard path, 16 frames: ',GetTickCount64-Started,' ms');
  Writeln('PASS: registration, timeline, AV synchronization, seeks, layout, lighting and camera');
end;

procedure WritePreview(const Dir,Name: string; Laptop: Boolean; AutoMode: Boolean = False);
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
  SpeedItem^.Value := 100;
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
      SpeedItem := Item('操作速度 (%)');
      GapItem := Item('左右の間隔');
      AngleItem := Item('モニター開閉角度');
      VolumeItem := Item('効果音量 (%)');
      Check((LightItem^.Value = 0) and (TextItem^.ItemType = 'text'),'Default illumination or memo ABI');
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
        Verify;
        if ParamCount >= 2 then
        begin
          Directory := IncludeTrailingPathDelimiter(ParamStr(2));
          ForceDirectories(Directory);
          if not SameText(ParamStr(3),'auto') then
          begin
            WritePreview(Directory,'Desktop',False);
            WritePreview(Directory,'Laptop',True);
          end;
          WritePreview(Directory,'Auto',False,True);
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
