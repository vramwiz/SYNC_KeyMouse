unit KeyMouse_Renderer;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 共有メッシュをオブジェクトの頂点へ変換し、StandFan と同じ DrawPoly で描画する。
// 標準描画のアングル、位置、拡大率、透明度は AviUtl2 が適用する。

interface

uses AviUtl2FilterTypes, Hand_Mesh, Hand_Shading, KeyMouse_Mesh, KeyMouse_Hands,
  KeyMouse_Settings, KeyMouse_Timeline;

type
  TKeyMouseRenderer = class
  private type
    TDepth = record
      Index: Integer;
      Depth: Single;
    end;
    TMaterials = array[TMaterial] of TVec3;
  private
    FVertices, FOutput: TArray<TVertexColorNorm>;
    FHandVertices: TArray<TVertexColorNorm>;
    FDepth: TArray<TDepth>;
    FUsed: Integer;
    FColor: TMaterials;
    FOpacity: array[TKeyboardSurface] of Single;
    FHasTranslucent: Boolean;
    procedure Grow(Count: Integer);
    procedure AddMesh(const Mesh: TMesh; const T: TTransform; Keyboard: Boolean = False);
    procedure AddHand(const Hand: THandFrame; const Palette: THandPalette; Style: THandDrawStyle;
      ArmLength: Single);
    procedure Assemble(const Settings: TKeyMouseSettings; const Frame: TOperationFrame);
    procedure Sort(const Axis: TVec3; OpaqueFirst: Boolean);
  public
    // Video はコールバック中だけ借用する。送出バッファはこのインスタンスが所有する。
    procedure Draw(Video: PFILTER_PROC_VIDEO; const Settings: TKeyMouseSettings;
      const Frame: TOperationFrame; CameraAPI: Boolean);
  end;

// DLL が共有する機器・手の資源を初期化する。
procedure PrepareRenderer;
// エフェクトの描画停止後に DLL の共有資源を解放する。
procedure ReleaseRenderer;

implementation

uses System.Math, System.Generics.Collections, System.Generics.Defaults,
  KeyMouse_Keyboard, KeyMouse_Model;

const
  WhitePixel: TPIXEL_RGBA = (R:255;G:255;B:255;A:255);
  KeyLight: TVec3 = (X:-0.38;Y:-0.43;Z:-0.819);
  MaxDrawVertices = 12288;
  HostWinding: array[0..2] of Integer = (0,2,1);
  MirroredWinding: array[0..2] of Integer = (0,1,2);

var
  Devices: TDeviceModels;
  Hands: TOperatingHands;
  DepthComparer: IComparer<TKeyMouseRenderer.TDepth>;

function CompareDepth(const A,B: TKeyMouseRenderer.TDepth): Integer;
begin
  if A.Depth > B.Depth then Exit(-1);
  if A.Depth < B.Depth then Exit(1);
  Result := A.Index-B.Index;
end;

procedure PrepareRenderer;
begin
  if Assigned(DepthComparer) then Exit;
  Devices := BuildDevices;
  Hands.Prepare(Devices.Keyboards[kkDesktop].Keys,Devices.Keyboards[kkLaptop].Keys);
  DepthComparer := TComparer<TKeyMouseRenderer.TDepth>.Construct(CompareDepth);
end;

procedure ReleaseRenderer;
begin
  Devices := Default(TDeviceModels);
  Hands := Default(TOperatingHands);
  DepthComparer := nil;
end;

function DrawVertex(const P,N,C: TVec3; Alpha: Single = 1): TVertexColorNorm; inline;
begin
  Result.X := P.X;
  Result.Y := P.Y;
  Result.Z := P.Z;
  Result.NX := N.X;
  Result.NY := N.Y;
  Result.NZ := N.Z;
  Result.R := C.X*Alpha;
  Result.G := C.Y*Alpha;
  Result.B := C.Z*Alpha;
  Result.A := Alpha;
end;

procedure TKeyMouseRenderer.Grow(Count: Integer);
begin
  if Length(FVertices) < FUsed+Count then
    SetLength(FVertices,Max(FUsed+Count,Length(FVertices)*2));
end;

procedure TKeyMouseRenderer.AddMesh(const Mesh: TMesh; const T: TTransform; Keyboard: Boolean);
var
  I: Integer;
  Face: ^TTriangle;
  Alpha: Single;
  ShowReverse: Boolean;

  procedure SubmitFace(Reverse: Boolean);
  var
    J, Index: Integer;
    A: ^TCorner;
    P,N,Color: TVec3;
    Light: Single;
  begin
    for J := 0 to 2 do
    begin
      Index := HostWinding[J];
      if Reverse and (Face^.Surface = ksFrame) then Index := J;
      A := @Face^.V[Index];
      P := A^.P;
      N := A^.N;
      if Reverse then
      begin
        if Face^.Surface = ksText then P.X := -P.X;
        N := Scale(N,-1);
      end;
      P := T.Point(P);
      N := T.Vector(N);
      case Face^.Material of
        mtLegend, mtIndicator: Color := FColor[Face^.Material];
        mtUnderlight: Color := MixVec(FColor[mtDeck],FColor[mtUnderlight],A^.Gain*0.92);
      else
        Light := 0.56+0.44*Max(0,Dot(N,KeyLight));
        Color := Scale(FColor[Face^.Material],Light);
        if ShowReverse and (Face^.Surface = ksFrame) then
          Color := MixVec(Color,Vec(0.59,0.65,0.72),0.85*(1-FOpacity[ksFace]));
      end;
      FVertices[FUsed+J] := DrawVertex(P,N,Color,Alpha);
    end;
    Inc(FUsed,3);
  end;

begin
  ShowReverse := Keyboard and (FOpacity[ksFace] < 1);
  if ShowReverse then Grow(Length(Mesh)*6)
  else Grow(Length(Mesh)*3);
  for I := 0 to High(Mesh) do
  begin
    Face := @Mesh[I];
    Alpha := 1;
    if Keyboard then Alpha := FOpacity[Face^.Surface];
    if Alpha <= 0 then Continue;
    if Alpha < 1 then FHasTranslucent := True;
    SubmitFace(False);
    // キー面の裏で輪郭を残し、文字は反対側でも読める向きにする。
    if ShowReverse and (Face^.Surface in [ksFrame,ksText]) then SubmitFace(True);
  end;
end;

procedure ScaleForearm(var P,N: TVec3; WristY, ArmLength: Single);
const
  Transition = 6.0;
var
  Distance, Delta, Slope: Single;
begin
  Distance := P.Y-WristY;
  if (ArmLength = 1) or (Distance <= 0) then Exit;
  Delta := ArmLength-1;
  // 手首の位置と接線を保ち、前腕の軸方向にだけ伸縮する。
  if Distance < Transition then P.Y := P.Y+Delta*Sqr(Distance)/(2*Transition)
  else P.Y := P.Y+Delta*(Distance-Transition/2);
  Slope := 1+Delta*Min(Distance/Transition,1.0);
  N.Y := N.Y/Slope;
  N := Normalize(N);
end;

procedure TKeyMouseRenderer.AddHand(const Hand: THandFrame; const Palette: THandPalette;
  Style: THandDrawStyle; ArmLength: Single);
var
  I,J,CornerIndex: Integer;
  Skin: THandVertex;
  P, Color, Local: TVec3;
  Weight, OriginalY: Single;
begin
  SetLength(FHandVertices,Length(Hand.Base.Vertices));
  for I := 0 to High(Hand.Base.Vertices) do
  begin
    Skin := Hand.Base.Vertices[I];
    if Hand.Blend > 0 then
    begin
      Skin.Position := MixVec(Skin.Position,Hand.Target.Vertices[I].Position,Hand.Blend);
      Skin.Normal := Normalize(MixVec(Skin.Normal,Hand.Target.Vertices[I].Normal,Hand.Blend));
    end;
    Local := Scale(Skin.Position,HandScale);
    OriginalY := Local.Y;
    ScaleForearm(Local,Skin.Normal,Hand.Wrist.Y,ArmLength);
    P := Hand.Transform.Point(Local);
    if Hand.PlantForearm and (OriginalY > Hand.Wrist.Y-14) then
    begin
      // 手首の帯域だけをなじませ、前腕はホームと同じ向きに保つ。
      Weight := Ease((OriginalY-Hand.Wrist.Y+14)/20);
      P := MixVec(P,Hand.Forearm.Point(Local),Weight);
      Skin.Normal := Normalize(MixVec(Hand.Transform.Vector(Skin.Normal),
        Hand.Forearm.Vector(Skin.Normal),Weight));
    end
    else
      Skin.Normal := Hand.Transform.Vector(Skin.Normal);
    Color := ShadeHandVertex(Skin,Palette,Style);
    FHandVertices[I] := DrawVertex(P,Skin.Normal,Color);
  end;
  Grow(Length(Hand.Base.Triangles)*3);
  for I := 0 to High(Hand.Base.Triangles) do
  begin
    for J := 0 to 2 do
    begin
      if Hand.Mirrored then CornerIndex := MirroredWinding[J]
      else CornerIndex := HostWinding[J];
      FVertices[FUsed+J] := FHandVertices[Hand.Base.Triangles[I][CornerIndex]];
    end;
    Inc(FUsed,3);
  end;
end;

procedure TKeyMouseRenderer.Assemble(const Settings: TKeyMouseSettings; const Frame: TOperationFrame);
var
  Model: ^TKeyboardModel;
  K: ^TKey;
  I, ActiveKey: Integer;
  KeyX, MouseX, Z, KeyTravel: Single;
  T: TTransform;
  HandFrames: THandFrames;
  Palette: THandPalette;
  BodyColor: TVec3;
begin
  FUsed := 0;
  FHasTranslucent := False;
  FOpacity[ksFace] := Settings.FaceOpacity;
  FOpacity[ksFrame] := Settings.FrameOpacity;
  FOpacity[ksText] := Settings.TextOpacity;
  BodyColor := RGB(Settings.Colors[csKeyboard]);
  FColor[mtCase] := BodyColor;
  FColor[mtCaseDark] := Scale(BodyColor,0.62);
  FColor[mtDeck] := MixVec(Scale(BodyColor,0.72),RGB($1C2025),0.36);
  FColor[mtKey] := MixVec(RGB($252A32),BodyColor,0.17);
  FColor[mtKeyAccent] := MixVec(RGB($30353F),BodyColor,0.18);
  FColor[mtLegend] := RGB($D9DDE4);
  FColor[mtUnderlight] := RGB(Settings.Colors[csLight]);
  FColor[mtScreenFrame] := RGB($1B1E24);
  FColor[mtScreen] := RGB($242D3C);
  FColor[mtPad] := RGB(Settings.Colors[csPad]);
  FColor[mtPadEdge] := Scale(FColor[mtPad],0.66);
  FColor[mtMouse] := RGB(Settings.Colors[csMouse]);
  FColor[mtMouseButton] := MixVec(FColor[mtMouse],Vec(0.8,0.83,0.88),0.055);
  FColor[mtMouseAccent] := RGB(Settings.Colors[csMouseAccent]);
  FColor[mtWheel] := RGB($22272E);
  FColor[mtWheelTread] := RGB($343B44);
  FColor[mtIndicator] := RGB($72AAA7);
  if Settings.Lighting in [klLegends,klBoth] then
    FColor[mtLegend] := MixVec(FColor[mtUnderlight],Vec(1,1,1),0.11);

  Model := @Devices.Keyboards[Settings.Keyboard];
  KeyX := KeyboardCenter[Settings.Keyboard];
  ActiveKey := FindKey(Model^.Keys,Frame.KeyCode);
  MouseX := MouseCenterX(Settings.Keyboard,Settings.MouseGap);
  HandFrames := Hands.Motion(Settings.Keyboard,Model^.Keys,ActiveKey,Frame,MouseX,
    Settings.ScreenAngle,KeyTravel);
  T := Translate(KeyX,0,0);
  AddMesh(Model^.CaseMesh,T,True);
  if Settings.Lighting in [klSurround,klBoth] then AddMesh(Model^.Surround,T,True);
  for I := 0 to High(Model^.Keys) do
  begin
    K := @Model^.Keys[I];
    Z := 0;
    if I = ActiveKey then Z := KeyTravel;
    AddMesh(Model^.Keycaps[I],Translate(KeyX+K^.X,K^.Y,Z),True);
  end;
  if Settings.Keyboard = kkLaptop then
    AddMesh(Model^.Lid,LidTransform(Settings.ScreenAngle));
  AddMesh(Devices.Pad,Translate(MouseX,0,0));
  T := Translate(MouseX+Frame.MouseX,MouseY+Frame.MouseOffsetY,0);
  AddMesh(Devices.Mouse,T);
  for I := 0 to 1 do
  begin
    T.Offset.Z := 0;
    if I = Frame.MouseButton then T.Offset.Z := MouseClickTravel*Frame.MousePress;
    AddMesh(Devices.Buttons[I],T);
  end;

  Palette := Hands.Palette(Settings.Colors[csSkin]);
  AddHand(HandFrames[False],Palette,Settings.HandStyle,Settings.ArmLength);
  AddHand(HandFrames[True],Palette,Settings.HandStyle,Settings.ArmLength);
end;

procedure TKeyMouseRenderer.Sort(const Axis: TVec3; OpaqueFirst: Boolean);
var
  I,J,Count, Written, ToSort: Integer;
  A,B,C: ^TVertexColorNorm;
begin
  Count := FUsed div 3;
  SetLength(FDepth,Count);
  SetLength(FOutput,FUsed);
  Written := 0;
  ToSort := 0;
  for I := 0 to Count-1 do
  begin
    J := 3*I;
    A := @FVertices[J];
    if OpaqueFirst and (A^.A >= 1) then
    begin
      Move(A^,FOutput[Written],3*SizeOf(TVertexColorNorm));
      Inc(Written,3);
      Continue;
    end;
    B := @FVertices[J+1];
    C := @FVertices[J+2];
    FDepth[ToSort].Index := J;
    FDepth[ToSort].Depth := (A^.X+B^.X+C^.X)*Axis.X+(A^.Y+B^.Y+C^.Y)*Axis.Y+
      (A^.Z+B^.Z+C^.Z)*Axis.Z;
    Inc(ToSort);
  end;
  // カメラ描画では先に不透明な手などを深度に書く。半透明面は奥から重ねる。
  TArray.Sort<TDepth>(FDepth,DepthComparer,0,ToSort);
  for I := 0 to ToSort-1 do
    Move(FVertices[FDepth[I].Index],FOutput[Written+3*I],3*SizeOf(TVertexColorNorm));
end;

function DepthAxis(const Param: TOBJECT_IMAGE_PARAM): TVec3;
var
  SX,CX,SY,CY: Double;
begin
  SinCos(DegToRad(Param.RX),SX,CX);
  SinCos(DegToRad(Param.RY),SY,CY);
  Result := Vec(-SY*Param.SX,SX*CY*Param.SY,CX*CY*Param.SZ);
end;

procedure TKeyMouseRenderer.Draw(Video: PFILTER_PROC_VIDEO; const Settings: TKeyMouseSettings;
  const Frame: TOperationFrame; CameraAPI: Boolean);
var
  Output: TOBJECT_IMAGE_PARAM;
  HasOutput, CameraDepth: Boolean;
  Axis: TVec3;
  Width, Height, Offset, Count: Integer;
  Data: TArray<TVertexColorNorm>;
begin
  if not Assigned(Video^.DrawPoly) or not Assigned(Video^.SetImageData) then Exit;
  Video^.SetImageData(@WhitePixel,1,1);
  if Assigned(Video^.SetDefaultAnchor) then
  begin
    Width := Ceil(2*Max(327,MouseCenterX(Settings.Keyboard,Settings.MouseGap)+PadWidth/2));
    if Settings.Keyboard = kkLaptop then Height := 670 else Height := 345;
    Video^.SetDefaultAnchor(Width,Height+Ceil(68*Max(0,Settings.ArmLength-1)));
  end;
  Output := Default(TOBJECT_IMAGE_PARAM);
  HasOutput := Assigned(Video^.GetOutputImageParam) and
    Video^.GetOutputImageParam(nil,0,@Output,SizeOf(Output));
  if HasOutput and (Output.Alpha <= 0) then Exit;
  CameraDepth := (Video^.Object_^.Flag and 4) <> 0;
  if CameraAPI and Assigned(Video^.GetCameraMode) then
    CameraDepth := Video^.GetCameraMode() <> 0;
  CameraDepth := CameraDepth and (not HasOutput or (Output.Alpha >= 1));
  Assemble(Settings,Frame);
  if CameraDepth and not FHasTranslucent then Data := FVertices
  else
  begin
    Axis := Vec(0,0,1);
    if HasOutput then Axis := DepthAxis(Output);
    Sort(Axis,CameraDepth);
    Data := FOutput;
  end;
  try
    if Assigned(Video^.SetCullingState) then Video^.SetCullingState(True);
    Offset := 0;
    while Offset < FUsed do
    begin
      Count := Min(MaxDrawVertices,FUsed-Offset);
      if not Video^.DrawPoly(VERTEX_TRIANGLE_COLOR_NORM,@Data[Offset],Count,nil) then Break;
      Inc(Offset,Count);
    end;
  finally
    if Assigned(Video^.SetCullingState) then Video^.SetCullingState(False);
  end;
end;

end.
