unit KeyMouse_Hands;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 手首を支点として指先をキーに合わせ、実際に接触した深さを返す。
// キーごとの到達姿勢は初期化時に求め、描画中は時刻から補間する。

interface

uses Hand_Mesh, Hand_Model, Hand_Pose, Hand_Shading, KeyMouse_Mesh, KeyMouse_Keyboard,
  KeyMouse_Timeline;

const HandScale = 0.53;

type
  THandFrame = record
    Transform, Forearm: TTransform;
    Base, Target: THandMesh; // メッシュは描画側から変更しない。
    Wrist: TVec3;             // 手首の中心。手のモデル座標を HandScale で換算済み。
    Blend: Single;
    Mirrored, PlantForearm: Boolean;
  end;
  THandFrames = array[Boolean] of THandFrame;

  TOperatingHands = record
  private type
    TJointControl = (jcYaw, jcPitch, jcSpread, jcBase, jcMiddle, jcTip);
    TControls = array[TJointControl] of Single; // 角度は度で保持する。
    TStroke = record
      Approach, Bottom: TControls;
      WristMove: TVec3;
      Digit: THandDigit;
      Vertex: Integer;
    end;
  private
    FModel: THandModel;
    FShape: THandProportions;
    FRestState: THandPoseState;
    FRest, FGrip: TPosedHand;
    FClick: array[0..1] of TPosedHand;
    FPadPoint: array[THandDigit] of Integer;
    FWrist: TVec3;
    FHome: array[TKeyboardKind,Boolean] of TVec3;
    FStrokes: array[TKeyboardKind] of TArray<TStroke>;
    function FingerPose(Digit: THandDigit; const Controls: TControls): THandPoseState;
    function Solve(const Want, Wrist: TVec3; Right: Boolean; Digit: THandDigit;
      var Controls: TControls; FixedBasis: Boolean = False; ExtendFinger: Boolean = False): TVec3;
    function FitKey(Kind: TKeyboardKind; const Key: TKey): TStroke;
  public
    // 2機種分のキー到達姿勢と共有メッシュを組み立てる。配列はこのレコードが所有する。
    procedure Prepare(const Desktop, Laptop: TArray<TKey>);
    // 返すメッシュの手首はホーム位置を基準にする。KeyTravel はキー天面の沈む量。
    function Motion(Kind: TKeyboardKind; const Keys: TArray<TKey>; ActiveKey: Integer;
      const Frame: TOperationFrame; MouseX: Single; LidAngle: Double;
      out KeyTravel: Single): THandFrames;
    // 肌色の RGB 値から、爪とシワを含む描画用の配色を返す。
    function Palette(SkinColor: Cardinal): THandPalette;
  end;

implementation

uses System.Math, KeyMouse_Model;

const
  WristYaw: array[Boolean] of Single = (8,-7);
  RestPitch = -1.8;
  MaxKeyTravel: array[TKeyboardKind] of Single = (1.6,0.85);
  FingerApproachHeight = 12.0;

function AxisTransform(Mirrored: Boolean; Yaw, Pitch: Single): TTransform;
var
  S,C,SP,CP: Double;
  Mirror: Single;
begin
  SinCos(DegToRad(Yaw),S,C);
  SinCos(DegToRad(Pitch),SP,CP);
  Mirror := 1-2*Ord(Mirrored);
  Result.Offset := Vec(0,0,0);
  Result.X := Vec(Mirror*C,Mirror*S,0);
  Result.Y := Vec(-S*CP,C*CP,SP);
  Result.Z := Vec(S*SP,-C*SP,CP);
end;

function AtWrist(const Basis: TTransform; const Local, World: TVec3): TTransform;
begin
  Result := Basis;
  Result.Offset := Subtract(World,Basis.Vector(Local));
end;

function HandPose(const Model: THandModel; const State: THandPoseState): TPosedHand;
var
  Pair: THandPosePair;
begin
  Pair.BeforePose := State;
  Pair.AfterPose := State;
  Result := BuildEditedHand(Model,Pair,0);
end;

function FingerTip(const Pose: TPosedHand; Digit: THandDigit): TVec3;
var
  Joint: THandJoint;
begin
  for Joint in Pose.Joints do
    if (Joint.Digit = Digit) and (Joint.Kind = hjTip) then
      Exit(Joint.Position);
  Result := Vec(0,0,0);
end;

function PadVertex(const Model: THandModel; Digit: THandDigit): Integer;
var
  I, TipIndex: Integer;
  Tip, Want, Offset: TVec3;
  Score, Best: Single;
begin
  TipIndex := 0;
  for I := 0 to High(Model.Joints) do
    if (Model.Joints[I].Digit = Digit) and (Model.Joints[I].Kind = hjTip) then
    begin
      TipIndex := I;
      Break;
    end;
  Tip := Model.Joints[TipIndex].Position;
  // 爪の反対側で、末節の腹を実際に構成している頂点を選ぶ。
  Want := Add(Tip,Vec(0,3,7.5));
  Result := 0;
  Best := MaxSingle;
  for I := 0 to High(Model.Skin.Vertices) do
  begin
    if Model.DigitWeights[I][Digit] < 0.94 then Continue;
    Offset := Subtract(Model.Skin.Vertices[I].Position,Want);
    Score := Dot(Offset,Offset)+4*Sqr(Min(0,Model.Skin.Vertices[I].Normal.Z));
    if Score < Best then
    begin
      Result := I;
      Best := Score;
    end;
  end;
end;

function TOperatingHands.FingerPose(Digit: THandDigit; const Controls: TControls): THandPoseState;
var
  Segment,Spread,Lift: Integer;
  Other: THandDigit;
begin
  Result := FRestState;
  for Segment := 0 to 2 do
  begin
    Spread := Result.Angles[Digit,Segment].Spread;
    if Segment = 0 then Inc(Spread,Round(10*Controls[jcSpread]));
    Result.Angles[Digit,Segment] := ClampJointAngle(hpOpen,Digit,Segment,
      Result.Angles[Digit,Segment].Flex+Round(10*Controls[TJointControl(Ord(jcBase)+Segment)]),Spread);
  end;
  // 手首を下へ回すときは待機中の指を起こし、周囲のキーへの突き抜けを抑える。
  if Controls[jcPitch] < 0 then
    for Other := Low(THandDigit) to High(THandDigit) do
    begin
      if Other = Digit then Continue;
      Lift := Round(21*Controls[jcPitch]);
      if Other = hdThumb then Lift := Lift div 2;
      with Result.Angles[Other,0] do
        Flex := ClampJointAngle(hpOpen,Other,0,Flex+Lift,Spread).Flex;
    end;
end;

function TOperatingHands.Solve(const Want, Wrist: TVec3; Right: Boolean; Digit: THandDigit;
  var Controls: TControls; FixedBasis, ExtendFinger: Boolean): TVec3;
const
  Lower: TControls = (-35,-9,-19,-108,-110,-100);
  Upper: TControls = (35,10,19,92,96,64);
  Penalty: TControls = (0.0014,0.004,0.005,0.001,0.001,0.0035);
var
  Trial, Preferred, Weight: TControls;
  Axis: TJointControl;
  Difference, Projection, Candidate: TVec3;
  Value, Step, Derivative, CurrentError, CandidateError: Single;
  Iteration: Integer;
  Improved: Boolean;

  function Position(const C: TControls): TVec3;
  var
    Basis: TTransform;
    Point: TVec3;
  begin
    Basis := AxisTransform(not Right,WristYaw[Right]+C[jcYaw],RestPitch+C[jcPitch]);
    Point := Scale(EditedSkinPoint(FModel,FingerPose(Digit,C),FPadPoint[Digit]),HandScale);
    Result := Add(Wrist,Basis.Vector(Subtract(Point,FWrist)));
  end;

  function Cost(const Point: TVec3; const C: TControls): Single;
  var
    E: TVec3;
    I: TJointControl;
  begin
    E := Subtract(Want,Point);
    Result := Sqr(E.X)+Sqr(E.Y)+3*Sqr(E.Z);
    for I := Low(TJointControl) to High(TJointControl) do
      Result := Result+Weight[I]*Sqr(C[I]-Preferred[I]);
  end;

begin
  Preferred := Default(TControls);
  Weight := Penalty;
  if ExtendFinger then
  begin
    // 奥のキーでは中節と末節を伸ばし、指の付け根を曲げて面へ届かせる。
    Preferred[jcMiddle] := 4-FRestState.Angles[Digit,1].Flex/10;
    Preferred[jcTip] := 2-FRestState.Angles[Digit,2].Flex/10;
    Weight[jcMiddle] := 0.075;
    Weight[jcTip] := 0.065;
  end;
  Result := Position(Controls);
  CurrentError := Cost(Result,Controls);
  for Iteration := 1 to 62 do
  begin
    Improved := False;
    for Axis := Low(TJointControl) to High(TJointControl) do
    begin
      if FixedBasis and (Axis in [jcYaw,jcPitch]) then Continue;
      Trial := Controls;
      Value := Controls[Axis];
      Step := 1;
      if Value >= Upper[Axis]-1 then Step := -1;
      Trial[Axis] := Value+Step;
      Projection := Scale(Subtract(Position(Trial),Result),1/Step);
      Difference := Subtract(Want,Result);
      Derivative := Sqr(Projection.X)+Sqr(Projection.Y)+3*Sqr(Projection.Z)+Weight[Axis];
      Step := (Projection.X*Difference.X+Projection.Y*Difference.Y+
        3*Projection.Z*Difference.Z-Weight[Axis]*(Value-Preferred[Axis]))/Derivative;
      Trial[Axis] := EnsureRange(Value+EnsureRange(Step,-11.0,11.0),Lower[Axis],Upper[Axis]);
      Candidate := Position(Trial);
      CandidateError := Cost(Candidate,Trial);
      if CandidateError >= CurrentError-0.001 then Continue;
      Controls := Trial;
      Result := Candidate;
      CurrentError := CandidateError;
      Improved := True;
    end;
    if not Improved then Break;
  end;
end;

function FitsKey(const Key: TKey; KeyX: Single; const Contact: TVec3): Boolean;
begin
  Result := (Abs(Contact.X-KeyX) <= Key.Width/2-3.0) and
    (Abs(Contact.Y-Key.Y) <= Key.Height/2-2.3);
end;

function TOperatingHands.FitKey(Kind: TKeyboardKind; const Key: TKey): TStroke;
var
  Home, Want, Point, Offset, BestPoint, RestThumb: TVec3;
  KeyX, Error, BestError: Single;
  Digit: THandDigit;
  Controls: TControls;
  Rotation: TTransform;
  UpperRow: Boolean;
begin
  Result := Default(TStroke);
  Home := FHome[Kind,Key.RightHand];
  KeyX := KeyboardCenter[Kind]+Key.X;
  UpperRow := Key.Y <= NumberRowY[Kind];
  Want := Vec(KeyX,Key.Y,KeySurfaceZ[Kind]+MaxKeyTravel[Kind]+0.25);
  if UpperRow then Want.Y := Want.Y+2.8;
  Result.Digit := Key.Digit;
  if Key.Code = Ord(' ') then
  begin
    Rotation := AxisTransform(not Key.RightHand,WristYaw[Key.RightHand],RestPitch);
    RestThumb := Scale(FRest.Skin.Vertices[FPadPoint[hdThumb]].Position,HandScale);
    RestThumb := Add(Home,Rotation.Vector(Subtract(RestThumb,FWrist)));
    Want.X := EnsureRange(RestThumb.X,KeyX-Key.Width/2+8,KeyX+Key.Width/2-8);
  end;
  BestPoint := Solve(Want,Home,Key.RightHand,Result.Digit,Result.Bottom,False,UpperRow);
  if not FitsKey(Key,KeyX,BestPoint) or (Abs(BestPoint.Z-Want.Z) > 0.37) then
  begin
    // 端のキーは、手首を動かす前に隣の指からも届くかを調べる。
    BestError := MaxSingle;
    for Digit := hdIndex to hdLittle do
    begin
      if Key.Digit = hdThumb then Break;
      Controls := Default(TControls);
      Point := Solve(Want,Home,Key.RightHand,Digit,Controls,False,UpperRow);
      Offset := Subtract(Point,Want);
      Error := Sqr(Offset.X)+Sqr(Offset.Y)+9*Sqr(Offset.Z)+2*Abs(Ord(Digit)-Ord(Key.Digit));
      if Error < BestError then
      begin
        BestError := Error;
        BestPoint := Point;
        Result.Digit := Digit;
        Result.Bottom := Controls;
      end;
    end;
  end;
  Result.Vertex := FPadPoint[Result.Digit];

  if not FitsKey(Key,KeyX,BestPoint) or (Abs(BestPoint.Z-Want.Z) > 0.37) then
  begin
    // 主配列の英数字は手首を置いたまま、端寄りに接触してもよい。
    if ((Key.Code >= Ord('0')) and (Key.Code <= Ord('9'))) or
      ((Key.Code >= Ord('A')) and (Key.Code <= Ord('Z'))) then
    begin
      Want.X := EnsureRange(BestPoint.X,KeyX-Key.Width/2+3.6,KeyX+Key.Width/2-3.6);
      Want.Y := EnsureRange(BestPoint.Y,Key.Y-Key.Height/2+2.8,Key.Y+Key.Height/2-2.8);
      BestPoint := Solve(Want,Home,Key.RightHand,Result.Digit,Result.Bottom,False,UpperRow);
    end
    else
    begin
      if not UpperRow and (Sqr(BestPoint.X-Want.X)+Sqr(BestPoint.Y-Want.Y) > Sqr(17)) then
      begin
        // 遠いキーでは手全体を移し、無理に手首を捻ったまま打たない。
        Result.Digit := Key.Digit;
        Result.Vertex := FPadPoint[Result.Digit];
        Result.Bottom := Default(TControls);
        Result.Bottom[jcBase] := 7;
        Rotation := AxisTransform(not Key.RightHand,WristYaw[Key.RightHand],RestPitch);
        Point := Scale(EditedSkinPoint(FModel,FingerPose(Result.Digit,
          Result.Bottom),Result.Vertex),HandScale);
        BestPoint := Add(Home,Rotation.Vector(Subtract(Point,FWrist)));
      end;
      Result.WristMove := Subtract(Want,BestPoint);
      Home := Add(Home,Result.WristMove);
    end;
  end;
  Want.X := BestPoint.X+Result.WristMove.X;
  Want.Y := BestPoint.Y+Result.WristMove.Y;
  // 押す指だけをキーの上へ持ち上げる。降下中は手首の角度を維持する。
  Want.Z := KeySurfaceZ[Kind]-FingerApproachHeight;
  Result.Approach := Result.Bottom;
  Result.Approach[jcBase] := Result.Approach[jcBase]-11;
  Result.Approach[jcMiddle] := Result.Approach[jcMiddle]-8;
  Result.Approach[jcTip] := Result.Approach[jcTip]-4;
  Solve(Want,Home,Key.RightHand,Result.Digit,Result.Approach,True,UpperRow);
end;

procedure TOperatingHands.Prepare(const Desktop, Laptop: TArray<TKey>);
const
  GripFlex: array[THandDigit,0..2] of SmallInt = (
    (108,165,95),(37,155,85),(42,186,110),(210,390,180),(245,495,175));
  HomeCode: array[Boolean] of Integer = (Ord('D'),Ord('K'));
  RestFlex: array[THandDigit,0..2] of SmallInt = (
    (84,122,42),(85,205,75),(81,211,65),(89,230,74),(100,242,78));
var
  Keys: TArray<TKey>;
  Grip, P: THandPoseState;
  D: THandDigit;
  I: Integer;
  Kind: TKeyboardKind;
  Right: Boolean;
  Rotation: TTransform;
  Key: TKey;
  Pad, Relative: TVec3;
begin
  FShape := HandProportions(haAdult,hsMale);
  FModel := BuildHandModel(FShape,False,True);
  FWrist := Scale(FModel.Joints[1].Position,HandScale);
  // 待機中は各関節を軽く曲げ、指先はキーに乗せずに浮かせる。
  FRestState := PresetPose(hpOpen);
  for D := Low(THandDigit) to High(THandDigit) do
  begin
    FPadPoint[D] := PadVertex(FModel,D);
    for I := 0 to 2 do FRestState.Angles[D,I].Flex := RestFlex[D,I];
  end;
  FRestState.Angles[hdThumb,0].Spread := 125;
  FRest := HandPose(FModel,FRestState);
  for Right := False to True do
  begin
    Rotation := AxisTransform(not Right,WristYaw[Right],RestPitch);
    Pad := Scale(FRest.Skin.Vertices[FPadPoint[hdMiddle]].Position,HandScale);
    Relative := Rotation.Vector(Subtract(Pad,FWrist));
    Key := Desktop[FindKey(Desktop,HomeCode[Right])];
    FHome[kkDesktop,Right] := Vec(KeyboardCenter[kkDesktop]+Key.X-Relative.X-5*Ord(Right),
      Key.Y+89,KeySurfaceZ[kkDesktop]-33);
    Key := Laptop[FindKey(Laptop,HomeCode[Right])];
    FHome[kkLaptop,Right] := Vec(KeyboardCenter[kkLaptop]+Key.X-Relative.X-5*Ord(Right),
      Key.Y+89,KeySurfaceZ[kkLaptop]-33);
  end;

  for Kind := Low(TKeyboardKind) to High(TKeyboardKind) do
  begin
    if Kind = kkDesktop then Keys := Desktop else Keys := Laptop;
    SetLength(FStrokes[Kind],Length(Keys));
    for I := 0 to High(Keys) do
      if Keys[I].Code <> KeyNone then FStrokes[Kind][I] := FitKey(Kind,Keys[I]);
  end;

  Grip := PresetPose(hpOpen);
  for D := Low(THandDigit) to High(THandDigit) do
    for I := 0 to 2 do Grip.Angles[D,I].Flex := GripFlex[D,I];
  Grip.Angles[hdThumb,0].Spread := 130;
  Grip.Angles[hdRing,0].Spread := -62;
  Grip.Angles[hdLittle,0].Spread := -99;
  FGrip := HandPose(FModel,Grip);
  for I := 0 to 1 do
  begin
    P := Grip;
    D := THandDigit(Ord(hdIndex)+I);
    Inc(P.Angles[D,0].Flex,18);
    Inc(P.Angles[D,1].Flex,13);
    FClick[I] := HandPose(FModel,P);
  end;
end;

function TOperatingHands.Palette(SkinColor: Cardinal): THandPalette;
var
  Colors: THandColors;
begin
  Colors.Skin := SkinColor;
  Colors.Nail := DefaultNailColor;
  Colors.Crease := DefaultCreaseColor;
  Colors.PalmCrease := DefaultPalmCreaseColor;
  Result := HandPalette(Colors,FShape,0.19);
end;

function TOperatingHands.Motion(Kind: TKeyboardKind; const Keys: TArray<TKey>;
  ActiveKey: Integer; const Frame: TOperationFrame; MouseX: Single;
  LidAngle: Double; out KeyTravel: Single): THandFrames;
var
  Right: Boolean;
  Key: TKey;
  H: ^THandFrame;
  Home, Wrist, Tip, Want, MouseTip: TVec3;
  Neutral, Basis: TTransform;
  Reach, Closed, Pitch, Lift: Single;
  Stroke: ^TStroke;
  C: TJointControl;
  Controls: TControls;
  Pair: THandPosePair;
begin
  KeyTravel := 0;
  Closed := 0;
  if Kind = kkLaptop then Closed := Ease((59-LidAngle)/42);
  for Right := False to True do
  begin
    H := @Result[Right];
    H^.Mirrored := not Right;
    H^.PlantForearm := False;
    H^.Wrist := FWrist;
    H^.Base := FRest.Skin;
    H^.Target := FRest.Skin;
    H^.Blend := 0;
    Home := Add(FHome[Kind,Right],Vec(0,141*Closed,17*Closed));
    Wrist := Home;
    Neutral := AxisTransform(not Right,WristYaw[Right],RestPitch);
    Basis := Neutral;
    if (ActiveKey >= 0) and (Closed < 1) then
    begin
      Key := Keys[ActiveKey];
      Reach := Frame.Reach*(1-Closed);
      if (Key.RightHand = Right) and (Reach > 0) then
      begin
        Stroke := @FStrokes[Kind][ActiveKey];
        for C := Low(TJointControl) to High(TJointControl) do
          Controls[C] := Stroke^.Approach[C]+(Stroke^.Bottom[C]-Stroke^.Approach[C])*Frame.Press;
        Wrist := Add(Home,Scale(Stroke^.WristMove,Reach));
        Lift := Min(12,0.15*Sqrt(Dot(Stroke^.WristMove,Stroke^.WristMove)));
        Wrist.Z := Wrist.Z-Frame.Lift*Lift;
        Basis := AxisTransform(not Right,WristYaw[Right]+Controls[jcYaw]*Reach,
          RestPitch+Controls[jcPitch]*Reach);
        Pair.BeforePose := FRestState;
        Pair.AfterPose := FingerPose(Stroke^.Digit,Controls);
        H^.Base := BuildEditedHand(FModel,Pair,Reach).Skin;
        H^.PlantForearm := True;
        H^.Forearm := AtWrist(Neutral,FWrist,Wrist);
        Tip := AtWrist(Basis,FWrist,Wrist).Point(
          Scale(H^.Base.Vertices[Stroke^.Vertex].Position,HandScale));
        if FitsKey(Key,KeyboardCenter[Kind]+Key.X,Tip) then
          KeyTravel := EnsureRange(Tip.Z-KeySurfaceZ[Kind],0.0,MaxKeyTravel[Kind]);
      end;
    end;

    if Right and (Frame.Reach > 0) and (ActiveKey < 0) then
    begin
      Reach := Frame.Reach;
      Pitch := RestPitch+(-2-RestPitch)*Reach;
      Basis := AxisTransform(False,WristYaw[True]*(1-Reach)+4*Reach,Pitch);
      Neutral := AxisTransform(False,4,-2);
      MouseTip := Scale(Add(FingerTip(FGrip,hdIndex),FingerTip(FGrip,hdMiddle)),0.5*HandScale);
      Tip := Neutral.Vector(Subtract(MouseTip,FWrist));
      Want := Vec(MouseX+Frame.MouseX,MouseY+MouseClickY+Frame.MouseOffsetY,MouseClickZ-4.5);
      Wrist := MixVec(Home,Subtract(Want,Tip),Reach);
      Wrist.Z := Wrist.Z-Frame.Lift*23;
      H^.Target := FGrip.Skin;
      H^.Blend := Frame.Grip;
      if Frame.MousePress > 0 then
      begin
        H^.Base := FGrip.Skin;
        H^.Target := FClick[Frame.MouseButton].Skin;
        H^.Blend := Frame.MousePress;
      end;
    end;
    H^.Transform := AtWrist(Basis,FWrist,Wrist);
  end;
end;

end.
