unit KeyMouse_Mesh;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// StandFan と同じ座標・外向き法線を使う、機器のポリゴン組み立てと部品変換。

interface

uses Hand_Mesh;

type
  TMaterial = (mtCase, mtCaseDark, mtDeck, mtKey, mtKeyAccent, mtLegend, mtUnderlight,
    mtScreenFrame, mtScreen, mtPadEdge, mtPad, mtMouse, mtMouseButton, mtMouseAccent, mtWheel,
    mtWheelTread, mtIndicator);
  TKeyboardSurface = (ksFace, ksFrame, ksText);
  TCorner = record
    P, N: TVec3;
    Gain: Single;
  end;
  TTriangle = record
    V: array[0..2] of TCorner;
    Material: TMaterial;
    Surface: TKeyboardSurface;
  end;
  TMesh = TArray<TTriangle>;
  TMeshBuilder = record
  private
    FMesh: TMesh;
    FCount: Integer;
  public
    Material: TMaterial;
    Surface: TKeyboardSurface;
    procedure Triangle(const A, B, C: TCorner);
    procedure Quad(const A, B, C, D: TCorner);
    procedure Face(const A, B, C, D: TVec3);
    // XY に平行な面と側面を持ち、天面の縁を面取りした角丸の直方体。
    procedure RoundBox(X,Y,W,H,Top,Bottom,Radius,Bevel: Single; ArcSteps: Integer = 2;
      EdgeSurface: TKeyboardSurface = ksFace);
    // 材質付きの面を呼び出し元へ譲渡する。
    function Finish: TMesh;
  end;
  TTransform = record
    Offset, X, Y, Z: TVec3;
    function Vector(const V: TVec3): TVec3; inline;
    function Point(const V: TVec3): TVec3; inline;
  end;

function Corner(const P, N: TVec3; Gain: Single = 1): TCorner; inline;
function Translate(X,Y,Z: Single): TTransform; inline;
function MixVec(const A,B: TVec3; Amount: Single): TVec3; inline;
function RGB(Color: Cardinal): TVec3; inline;

implementation

uses System.Math;

function Corner(const P,N: TVec3; Gain: Single): TCorner;
begin
  Result.P := P;
  Result.N := N;
  Result.Gain := Gain;
end;

procedure TMeshBuilder.Triangle(const A,B,C: TCorner);
var
  N: TVec3;
begin
  N := Cross(Subtract(B.P,A.P),Subtract(C.P,A.P));
  if Dot(N,N) < 1E-10 then Exit;
  if FCount = Length(FMesh) then SetLength(FMesh,Max(128,FCount*2));
  FMesh[FCount].Material := Material;
  FMesh[FCount].Surface := Surface;
  FMesh[FCount].V[0] := A;
  if Dot(N,Add(A.N,Add(B.N,C.N))) > 0 then
  begin
    FMesh[FCount].V[1] := B;
    FMesh[FCount].V[2] := C;
  end
  else
  begin
    FMesh[FCount].V[1] := C;
    FMesh[FCount].V[2] := B;
  end;
  Inc(FCount);
end;

procedure TMeshBuilder.Quad(const A,B,C,D: TCorner);
begin
  Triangle(A,B,C);
  Triangle(A,C,D);
end;

procedure TMeshBuilder.Face(const A,B,C,D: TVec3);
var
  N: TVec3;
begin
  N := Normalize(Cross(Subtract(B,A),Subtract(C,A)));
  Quad(Corner(A,N),Corner(B,N),Corner(C,N),Corner(D,N));
end;

procedure TMeshBuilder.RoundBox(X,Y,W,H,Top,Bottom,Radius,Bevel: Single; ArcSteps: Integer;
  EdgeSurface: TKeyboardSurface);
const
  XSigns: array[0..3] of Integer = (1,-1,-1,1);
  YSigns: array[0..3] of Integer = (1,1,-1,-1);
  Up: TVec3 = (X:0;Y:0;Z:-1);
  Down: TVec3 = (X:0;Y:0;Z:1);
var
  A,B: array[0..31] of TCorner;
  Center, N, Outer, Inner: TVec3;
  S,C: Double;
  Q,J,I,K,Segments: Integer;
  MainSurface: TKeyboardSurface;
begin
  Radius := Min(Radius,Min(W,H)/2-0.02);
  Bevel := Min(Bevel,Min(Radius-0.01,(Bottom-Top)*0.65));
  Segments := 4*(ArcSteps+1);
  MainSurface := Surface;
  for Q := 0 to 3 do
  begin
    Center := Vec(X+XSigns[Q]*(W/2-Radius),Y+YSigns[Q]*(H/2-Radius),Top);
    for J := 0 to ArcSteps do
    begin
      I := Q*(ArcSteps+1)+J;
      SinCos((Q+J/ArcSteps)*Pi/2,S,C);
      N := Vec(C,S,0);
      Inner := Add(Center,Scale(N,Radius-Bevel));
      Outer := Add(Center,Scale(N,Radius));
      Outer.Z := Top+Bevel;
      A[I] := Corner(Inner,Up);
      B[I] := Corner(Outer,Normalize(Add(N,Up)));
    end;
  end;

  for I := 0 to Segments-1 do
  begin
    K := (I+1) mod Segments;
    Triangle(Corner(Vec(X,Y,Top),Up),A[I],A[K]);
    Surface := EdgeSurface;
    Quad(A[I],B[I],B[K],A[K]);
    Surface := MainSurface;
    Outer := Vec(B[I].P.X,B[I].P.Y,Bottom);
    Inner := Vec(B[K].P.X,B[K].P.Y,Bottom);
    Face(B[I].P,B[K].P,Inner,Outer);
    Triangle(Corner(Vec(X,Y,Bottom),Down),Corner(Outer,Down),Corner(Inner,Down));
  end;
end;

function TMeshBuilder.Finish: TMesh;
begin
  SetLength(FMesh,FCount);
  Result := FMesh;
  FMesh := nil;
  FCount := 0;
end;

function TTransform.Vector(const V: TVec3): TVec3;
begin
  Result := Vec(X.X*V.X+Y.X*V.Y+Z.X*V.Z,
    X.Y*V.X+Y.Y*V.Y+Z.Y*V.Z,X.Z*V.X+Y.Z*V.Y+Z.Z*V.Z);
end;

function TTransform.Point(const V: TVec3): TVec3;
begin
  Result := Add(Offset,Vector(V));
end;

function Translate(X,Y,Z: Single): TTransform;
begin
  Result.Offset := Vec(X,Y,Z);
  Result.X := Vec(1,0,0);
  Result.Y := Vec(0,1,0);
  Result.Z := Vec(0,0,1);
end;

function MixVec(const A,B: TVec3; Amount: Single): TVec3;
begin
  Result := Add(A,Scale(Subtract(B,A),Amount));
end;

function RGB(Color: Cardinal): TVec3;
begin
  Result := Vec(((Color shr 16) and 255)/255,((Color shr 8) and 255)/255,(Color and 255)/255);
end;

end.
