unit KeyMouse_Model;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 卓上機器の共有メッシュ。キートップ、画面、マウスの各ボタンは独立して動く。

interface

uses KeyMouse_Keyboard, KeyMouse_Mesh;

type
  TKeyboardModel = record
    Keys: TArray<TKey>;
    Keycaps: TArray<TMesh>;
    CaseMesh, Surround, Lid: TMesh;
  end;

  TDeviceModels = record
    Keyboards: array[TKeyboardKind] of TKeyboardModel;
    Pad, Mouse: TMesh;
    Buttons: array[0..1] of TMesh;
  end;

const
  HingeY = -128;
  HingeZ = -16.6;
  MouseClickX = 13.8;
  MouseClickY = -29.0;
  MouseClickZ = -28.0;
  MouseClickTravel = 0.9;

// 初期化用。各機器の共有メッシュを生成し、呼び出し元へ譲渡する。
function BuildDevices: TDeviceModels;
// 開閉角度（度）から、ヒンジを支点とする画面の変換を返す。
function LidTransform(Angle: Double): TTransform;

implementation

uses System.Math, Hand_Mesh, KeyMouse_Legends;

procedure EnterCap(var B: TMeshBuilder; W,H,Z,Bottom,Bevel: Single);
const
  InsetX: array[0..5] of Integer = (1,-1,-1,1,1,1);
  InsetY: array[0..5] of Integer = (1,1,-1,-1,-1,-1);
var
  Outline, Top, Shoulder: array[0..5] of TVec3;
  Left, Right, Stem, Front, StepY, Back: Single;
  I,J: Integer;
begin
  Left := -W/2;
  Right := W/2;
  Stem := Left+4.75;
  Back := -H/2;
  StepY := H/2-0.8;
  Front := H/2+18.9;
  Outline[0] := Vec(Left,Back,Bottom);
  Outline[1] := Vec(Right,Back,Bottom);
  Outline[2] := Vec(Right,Front,Bottom);
  Outline[3] := Vec(Stem,Front,Bottom);
  Outline[4] := Vec(Stem,StepY,Bottom);
  Outline[5] := Vec(Left,StepY,Bottom);
  for I := 0 to 5 do
  begin
    Top[I] := Vec(Outline[I].X+Bevel*InsetX[I],Outline[I].Y+Bevel*InsetY[I],Z);
    Shoulder[I] := Vec(Outline[I].X,Outline[I].Y,Z+Bevel);
  end;
  B.Face(Top[0],Top[5],Top[4],Vec(Top[4].X,Top[0].Y,Z));
  B.Face(Vec(Top[4].X,Top[0].Y,Z),Top[3],Top[2],Top[1]);
  B.Face(Outline[0],Vec(Stem,Back,Bottom),Outline[4],Outline[5]);
  B.Face(Vec(Stem,Back,Bottom),Outline[1],Outline[2],Outline[3]);
  for I := 0 to 5 do
  begin
    J := (I+1) mod 6;
    B.Surface := ksFrame;
    B.Face(Top[I],Top[J],Shoulder[J],Shoulder[I]);
    B.Surface := ksFace;
    B.Face(Shoulder[I],Shoulder[J],Outline[J],Outline[I]);
  end;
end;

procedure GlowRing(var B: TMeshBuilder; X,Y,W,H,Z,Gap: Single);
const
  Up: TVec3 = (X:0;Y:0;Z:-1);
  DX: array[0..3] of Integer = (-1,-1,1,1);
  DY: array[0..3] of Integer = (-1,1,1,-1);
var
  A,C: array[0..3] of TCorner;
  I,J: Integer;
begin
  B.Material := mtUnderlight;
  for I := 0 to 3 do
  begin
    A[I] := Corner(Vec(X+DX[I]*W/2,Y+DY[I]*H/2,Z),Up,1);
    C[I] := Corner(Vec(X+DX[I]*(W/2+Gap),Y+DY[I]*(H/2+Gap),Z),Up,0.1);
  end;
  for I := 0 to 3 do
  begin
    J := (I+1) mod 4;
    B.Quad(A[I],A[J],C[J],C[I]);
  end;
end;

function BuildKeyboard(Kind: TKeyboardKind): TKeyboardModel;
var
  B, Light: TMeshBuilder;
  K: TKey;
  I: Integer;
  Z, Deck, Gap, Bevel, W, H: Single;
begin
  B := Default(TMeshBuilder);
  Light := Default(TMeshBuilder);
  Z := KeySurfaceZ[Kind];
  if Kind = kkDesktop then
  begin
    Deck := -12.2;
    Gap := 2.4;
    Bevel := 1.35;
    B.Material := mtCaseDark;
    B.RoundBox(0,-47,447,148,-8.8,0,10,2.2,4);
    B.Material := mtCase;
    B.RoundBox(0,-48,450,151,Deck+0.4,-5,10,2.6,4,ksFrame);
    B.Material := mtDeck;
    B.RoundBox(0,-50,435,130,Deck,-10,5,0.65,4);
    B.Material := mtIndicator;
    for I := 0 to 2 do
      B.RoundBox(173+11*I,-106,4.0,2.3,Deck-0.1,Deck+0.8,0.6,0.18);
  end
  else
  begin
    Deck := -11.8;
    Gap := 2.0;
    Bevel := 0.5;
    B.Material := mtCaseDark;
    B.RoundBox(0,-20.5,318,220,-7.6,0,8,1.8,4);
    B.Material := mtCase;
    B.RoundBox(0,-20.5,320,223,-11.2,-4,8,1.3,4,ksFrame);
    B.Material := mtDeck;
    B.RoundBox(0,-64,296,117,Deck,-10.9,3.9,0.35,3);
    B.Material := mtScreenFrame;
    B.RoundBox(0,HingeY,306,6.2,-17.7,-9.5,2.3,0.9,3);
  end;
  Result.CaseMesh := B.Finish;
  if Kind = kkLaptop then
  begin
    B.Material := mtCase;
    B.RoundBox(0,96,319,193,-2.9,2.4,7,1.6,4);
    B.Material := mtScreenFrame;
    B.RoundBox(0,98,313,187,1.9,2.6,5,0.32,4);
    B.Material := mtScreen;
    B.RoundBox(0,100,305,171.5,2.4,2.85,3,0.17,3);
    B.Material := mtIndicator;
    B.RoundBox(0,188.7,1.7,1.7,2.5,2.89,0.8,0.12);
    Result.Lid := B.Finish;
  end;

  Result.Keys := BuildKeys(Kind);
  SetLength(Result.Keycaps,Length(Result.Keys));
  for I := 0 to High(Result.Keys) do
  begin
    K := Result.Keys[I];
    W := K.Width-Gap;
    H := K.Height-Gap;
    B.Material := mtKey;
    if K.EnterShape or (K.Code = KeyTab) or (K.Code = KeyEsc) or
      (K.Code = KeyBackspace) or (K.Width > 30) then B.Material := mtKeyAccent;
    if K.EnterShape then
      EnterCap(B,W,H,Z,Deck+0.3,Bevel)
    else
      B.RoundBox(0,0,W,H,Z,Deck+0.3,1.3+Bevel,Bevel,1,ksFrame);
    B.Surface := ksText;
    AddLegend(B,K.Legend,0,0,Z-0.06,W-2*Bevel-2,H-2*Bevel-1.5);
    B.Surface := ksFace;
    if (K.Code = Ord('F')) or (K.Code = Ord('J')) then
    begin
      B.Material := mtKeyAccent;
      B.RoundBox(0,H/2-3.6,3.8,0.8,Z-0.27,Z+0.1,0.35,0.13,1);
    end;
    Result.Keycaps[I] := B.Finish;
    if K.EnterShape then
    begin
      GlowRing(Light,K.X,K.Y,W,H,Deck-0.065,Gap*0.44);
      GlowRing(Light,K.X+2.38,K.Y+19,W-4.76,H,Deck-0.065,Gap*0.44);
    end
    else
      GlowRing(Light,K.X,K.Y,W,H,Deck-0.065,Gap*0.44);
  end;
  Result.Surround := Light.Finish;
end;

function LidTransform(Angle: Double): TTransform;
var
  S,C: Double;
begin
  SinCos(DegToRad(Angle),S,C);
  Result := Translate(KeyboardCenter[kkLaptop],HingeY,HingeZ);
  Result.Y := Vec(0,C,-S);
  Result.Z := Vec(0,S,C);
end;

procedure BuildMouse(var Mouse: TMesh; var Buttons: array of TMesh);
const
  Count = 12;
  SwitchStation = 4;
  Rows: array[0..10] of record Y,W,Top: Single; end = (
    (Y:-49.0;W:1.6;Top:14), (Y:-47;W:14.7;Top:19.0),
    (Y:-42;W:22.7;Top:23.0), (Y:-30;W:26.7;Top:27.5),
    (Y:-13;W:28.5;Top:31.8), (Y:0;W:30.2;Top:37.8),
    (Y:14;W:30.7;Top:40), (Y:27;W:28.8;Top:38.0),
    (Y:39;W:24.3;Top:30.0), (Y:46.5;W:15.3;Top:21),
    (Y:49;W:1.6;Top:13));
  WheelCenter: TVec3 = (X:0;Y:-22.0;Z:-29.7);
  WheelRadius = 9.0;
var
  B: TMeshBuilder;
  I,J, Which: Integer;
  A0,A1: Single;
  V: array[0..3] of TCorner;

  function Surface(Row: Integer; Angle, RaiseTop: Single): TVec3;
  var
    S,C: Double;
  begin
    SinCos(Angle,S,C);
    Result := Vec(Rows[Row].W*S,Rows[Row].Y,-9-(Rows[Row].Top-9+RaiseTop)*C);
  end;

  function Shell(Row: Integer; Angle, RaiseTop: Single): TCorner;
  var
    P,U,W: TVec3;
  begin
    P := Surface(Row,Angle,RaiseTop);
    U := Subtract(Surface(Row,Angle+0.005,RaiseTop),Surface(Row,Angle-0.005,RaiseTop));
    W := Subtract(Surface(Min(High(Rows),Row+1),Angle,RaiseTop),
      Surface(Max(0,Row-1),Angle,RaiseTop));
    Result := Corner(P,Normalize(Cross(W,U)));
  end;

  function WheelPoint(X,Angle: Single): TCorner;
  var
    S,C: Double;
    N: TVec3;
  begin
    SinCos(Angle,S,C);
    N := Vec(0,S,C);
    Result := Corner(Add(WheelCenter,Add(Vec(X,0,0),Scale(N,WheelRadius))),N);
  end;

begin
  B := Default(TMeshBuilder);
  for I := Low(Rows) to High(Rows)-1 do
  begin
    B.Material := mtMouseAccent;
    // 下部の側面を天面と同じ幅に合わせる。
    for Which := -1 to 1 do
    begin
      if Which = 0 then Continue;
      V[0] := Corner(Vec(Which*Rows[I].W,Rows[I].Y,-9),Vec(Which,0,0));
      V[1] := Corner(Vec(Which*Rows[I+1].W,Rows[I+1].Y,-9),Vec(Which,0,0));
      V[2] := Corner(Vec(Which*Rows[I+1].W*0.92,Rows[I+1].Y,-3.6),Vec(Which,0,0));
      V[3] := Corner(Vec(Which*Rows[I].W*0.92,Rows[I].Y,-3.6),Vec(Which,0,0));
      B.Quad(V[0],V[1],V[2],V[3]);
    end;
    B.Face(Vec(-Rows[I].W*0.92,Rows[I].Y,-3.6),Vec(Rows[I].W*0.92,Rows[I].Y,-3.6),
      Vec(Rows[I+1].W*0.92,Rows[I+1].Y,-3.6),Vec(-Rows[I+1].W*0.92,Rows[I+1].Y,-3.6));
    if I >= SwitchStation then B.Material := mtMouse;
    for J := 0 to 2*Count-1 do
    begin
      A0 := Pi*(J-Count)/(2*Count);
      A1 := Pi*(J-Count+1)/(2*Count);
      B.Quad(Shell(I,A0,0),Shell(I+1,A0,0),Shell(I+1,A1,0),Shell(I,A1,0));
    end;
  end;
  for I in TArray<Integer>.Create(Low(Rows),High(Rows)) do
  begin
    B.Material := mtMouseAccent;
    for J := 0 to 2*Count-1 do
    begin
      A0 := Pi*(J-Count)/(2*Count);
      A1 := Pi*(J-Count+1)/(2*Count);
      V[0] := Shell(I,A0,0);
      V[1] := Shell(I,A1,0);
      V[2] := Corner(Vec(0,Rows[I].Y,-3.6),Vec(0,2*Ord(I>0)-1,0));
      V[0].N := V[2].N;
      V[1].N := V[2].N;
      B.Triangle(V[0],V[1],V[2]);
    end;
  end;
  B.Material := mtWheel;
  for J := 0 to 31 do
  begin
    A0 := J*Pi/16;
    A1 := (J+1)*Pi/16;
    V[0] := WheelPoint(-3.2,A0);
    V[1] := WheelPoint(-3.2,A1);
    V[2] := WheelPoint(3.2,A1);
    V[3] := WheelPoint(3.2,A0);
    if J mod 2 = 0 then B.Material := mtWheelTread else B.Material := mtWheel;
    B.Quad(V[0],V[1],V[2],V[3]);
    B.Material := mtMouseAccent;
    B.Face(Add(WheelCenter,Vec(-3.2,0,0)),V[1].P,V[0].P,V[0].P);
    B.Face(Add(WheelCenter,Vec(3.2,0,0)),V[3].P,V[2].P,V[2].P);
  end;
  Mouse := B.Finish;

  for Which := 0 to 1 do
  begin
    B.Material := mtMouseButton;
    for I := 0 to SwitchStation-1 do
      for J := 0 to Count-1 do
      begin
        A0 := (0.09+J*(1.39/Count))*(2*Which-1);
        A1 := (0.09+(J+1)*(1.39/Count))*(2*Which-1);
        B.Quad(Shell(I,A0,1.4),Shell(I+1,A0,1.4),Shell(I+1,A1,1.4),Shell(I,A1,1.4));
      end;
    B.Material := mtMouseAccent;
    for J := 0 to Count-1 do
    begin
      A0 := (0.09+J*(1.39/Count))*(2*Which-1);
      A1 := (0.09+(J+1)*(1.39/Count))*(2*Which-1);
      B.Quad(Shell(SwitchStation,A0,1.4),Shell(SwitchStation,A1,1.4),
        Shell(SwitchStation,A1,-0.1),Shell(SwitchStation,A0,-0.1));
    end;
    Buttons[Which] := B.Finish;
  end;
end;

function BuildDevices: TDeviceModels;
var
  Kind: TKeyboardKind;
  B: TMeshBuilder;
begin
  for Kind := Low(TKeyboardKind) to High(TKeyboardKind) do
    Result.Keyboards[Kind] := BuildKeyboard(Kind);
  B := Default(TMeshBuilder);
  B.Material := mtPadEdge;
  B.RoundBox(0,MouseY+3,PadWidth,184,-3.2,0,13,1.1,5);
  B.Material := mtPad;
  B.RoundBox(0,MouseY+3,PadWidth-4,180,-3.6,-2.7,11,0.28,5);
  Result.Pad := B.Finish;
  BuildMouse(Result.Mouse,Result.Buttons);
end;

end.
