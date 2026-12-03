program KeyMouse_WristTests;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 主配列の手首位置、キーに到達する順序、遠いキーのための移動を検査する。

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Math, Hand_Mesh, KeyMouse_Mesh, KeyMouse_Keyboard, KeyMouse_Timeline,
  KeyMouse_Hands;

type
  TLayouts = array[TKeyboardKind] of TArray<TKey>;

var
  FailureCount: Integer;

function Distance(const A,B: TVec3): Single;
var
  Diff: TVec3;
begin
  Diff := Subtract(A,B);
  Result := Sqrt(Dot(Diff,Diff));
end;

function Wrist(const Frame: THandFrame): TVec3;
begin
  Result := Frame.Transform.Point(Frame.Wrist);
end;

procedure Check(Value: Boolean; const Description: string);
begin
  if Value then Exit;
  Inc(FailureCount);
  Writeln(Description);
end;

function FingertipDrop(const Aim, Hit: THandFrame; Kind: TKeyboardKind;
  const K: TKey; Travel: Single): Single;
var
  I: Integer;
  Pressed, Raised: TVec3;
begin
  Result := 0;
  for I := 0 to High(Hit.Base.Vertices) do
  begin
    Pressed := Hit.Transform.Point(Scale(Hit.Base.Vertices[I].Position,HandScale));
    if (Abs(Pressed.X-KeyboardCenter[Kind]-K.X) > K.Width/2-2) or
      (Abs(Pressed.Y-K.Y) > K.Height/2-1.6) or
      (Abs(Pressed.Z-KeySurfaceZ[Kind]-Travel) > 0.75) then Continue;
    Raised := Aim.Transform.Point(Scale(Aim.Base.Vertices[I].Position,HandScale));
    if (Abs(Pressed.X-Raised.X) > 6) or (Abs(Pressed.Y-Raised.Y) > 6) then Continue;
    Result := Max(Result,Pressed.Z-Raised.Z);
  end;
end;

procedure TestAuto(Kind: TKeyboardKind);
var
  Playback: TPlayback;
  Cursor, Start: Double;
  Action: TAction;
  Frame: TOperationFrame;
  FunctionKey, EnterKey, ArrowKey, Mouse: Boolean;
begin
  FunctionKey := False;
  EnterKey := False;
  ArrowKey := False;
  Mouse := False;
  Playback := TPlayback.Create;
  try
    Playback.Prepare(omAuto,Kind,'',DefaultSpeeds);
    Cursor := 0;
    while (Cursor < 3) and Playback.AtTime(Cursor,Action,Start) do
    begin
      Frame := EvaluateFrame(Playback,Start+Action.Strike);
      FunctionKey := FunctionKey or ((Frame.KeyCode >= KeyF1) and (Frame.KeyCode <= KeyF1+11));
      EnterKey := EnterKey or (Frame.KeyCode = KeyEnter);
      ArrowKey := ArrowKey or ((Frame.KeyCode >= KeyUp) and (Frame.KeyCode <= KeyRight));
      Mouse := Mouse or (Action.Code = KeyMouseAction);
      Cursor := Start+Action.Duration+1E-8;
    end;
    Check(FunctionKey and EnterKey and ArrowKey and Mouse,'Default auto opening actions');
  finally
    Playback.Free;
  end;
end;

procedure TestSpeeds;
var
  Playback: TPlayback;
  Speeds: TOperationSpeeds;
  Key, Mouse, ChangedKey, ChangedMouse: TAction;
  Frame, ChangedFrame: TOperationFrame;
  Start, Local: Double;

  procedure ReadActions(out First, Second: TAction);
  begin
    Playback.Prepare(omManual,kkDesktop,'[Enter][Mouse]',Speeds);
    Check(Playback.AtTime(0,First,Start) and (First.Code = KeyEnter),'Missing Enter action');
    Check(Playback.AtTime(First.Duration+1E-8,Second,Start) and
      (Second.Code = KeyMouseAction),'Missing Mouse action');
  end;

begin
  Playback := TPlayback.Create;
  try
    Speeds := DefaultSpeeds;
    ReadActions(Key,Mouse);
    Local := Mouse.AtMouse*0.5;
    Frame := EvaluateFrame(Playback,Key.Duration+Local);
    Check(SameValue(Mouse.AtMouse,0.3145,1E-6),'Default transfer is not twice as fast');
    Check(SameValue(Mouse.Strike-Mouse.AtMouse,0.235875,1E-6),
      'Default mouse operation is not twice as fast');
    Check(SameValue(Mouse.Duration-Mouse.LeaveMouse,0.23125,1E-6),'Default return is not twice as fast');
    Speeds.Move := 1;
    ReadActions(ChangedKey,ChangedMouse);
    ChangedFrame := EvaluateFrame(Playback,ChangedKey.Duration+2*Local);
    Check(SameValue(ChangedFrame.Reach,Frame.Reach,1E-6),'Transfer phase differs with speed');
    Check(SameValue(ChangedKey.Duration,Key.Duration,1E-6) and
      SameValue(ChangedMouse.Strike-ChangedMouse.AtMouse,Mouse.Strike-Mouse.AtMouse,1E-6),
      'Transfer speed affected typing or mouse operations');
    Speeds := DefaultSpeeds;
    Speeds.Mouse := 2*DefaultSpeeds.Mouse;
    ReadActions(ChangedKey,ChangedMouse);
    Check(SameValue(ChangedKey.Duration,Key.Duration,1E-6) and
      SameValue(ChangedMouse.AtMouse,Mouse.AtMouse,1E-6) and
      SameValue(ChangedMouse.Duration-ChangedMouse.LeaveMouse,Mouse.Duration-Mouse.LeaveMouse,1E-6) and
      SameValue(2*(ChangedMouse.Strike-ChangedMouse.AtMouse),Mouse.Strike-Mouse.AtMouse,1E-6),
      'Mouse operation speed influenced the wrong phases');
    ChangedFrame := EvaluateFrame(Playback,ChangedKey.Duration+ChangedMouse.Strike);
    Check(SameValue(ChangedFrame.MousePress,1,1E-6) and (ChangedFrame.Reach > 0.99),
      'Click timing and geometry differed');
    Speeds := DefaultSpeeds;
    Speeds.Key := 2;
    ReadActions(ChangedKey,ChangedMouse);
    Check(SameValue(2*ChangedKey.Duration,Key.Duration,1E-6) and
      SameValue(ChangedMouse.Duration,Mouse.Duration,1E-6) and
      SameValue(ChangedMouse.Strike,Mouse.Strike,1E-6),'Typing rate influenced the mouse');
  finally
    Playback.Free;
  end;
end;

procedure TestLayout(const Hands: TOperatingHands; Kind: TKeyboardKind; const Keys: TArray<TKey>);
const
  MinimumTravel: array[TKeyboardKind] of Single = (1.40,0.69);
var
  I: Integer;
  K: TKey;
  Frame: TOperationFrame;
  Rest, Aim, Hit, Partial: THandFrames;
  Travel, PartialTravel, MouseX, WristDelta, Drop, ArmLength, UpperShift: Single;
  Vertex: THandVertex;
  MainKey, FarKey: Boolean;
  Label_: string;
begin
  MouseX := MouseCenterX(Kind,18);
  Frame := Default(TOperationFrame);
  Rest := Hands.Motion(Kind,Keys,-1,Frame,MouseX,108,Travel);
  ArmLength := 0;
  UpperShift := 0;
  for Vertex in Rest[False].Base.Vertices do
    ArmLength := Max(ArmLength,Vertex.Position.Y*HandScale-Rest[False].Wrist.Y);
  Check((ArmLength >= 31) and (ArmLength <= 37),
    Format('%d: unexpected default forearm length (%.2f)',[Ord(Kind),ArmLength]));
  for I := 0 to High(Keys) do
  begin
    K := Keys[I];
    if K.Code = KeyNone then Continue;
    Label_ := Format('%d %s (%d)',[Ord(Kind),K.Legend,K.Code]);
    MainKey := ((K.Code >= Ord('A')) and (K.Code <= Ord('Z'))) or
      ((K.Code >= Ord('0')) and (K.Code <= Ord('9')));
    FarKey := (K.Code = KeyF1+11) or ((K.Code >= KeyNum0) and (K.Code <= KeyNum0+9));
    Frame := Default(TOperationFrame);
    Frame.KeyCode := K.Code;
    Frame.Reach := 1;
    Aim := Hands.Motion(Kind,Keys,I,Frame,MouseX,108,Travel);
    Check(Travel < 0.001,Label_+': aiming moved the key');
    Frame.Press := 0.82;
    Partial := Hands.Motion(Kind,Keys,I,Frame,MouseX,108,PartialTravel);
    Frame.Press := 1;
    Hit := Hands.Motion(Kind,Keys,I,Frame,MouseX,108,Travel);
    Check(Travel >= MinimumTravel[Kind],Format('%s: inadequate contact (%.3f)',[Label_,Travel]));
    Drop := FingertipDrop(Aim[K.RightHand],Hit[K.RightHand],Kind,K,Travel);
    Check(Drop > 9,Format('%s: inadequate vertical finger motion (%.2f)',[Label_,Drop]));
    Check(PartialTravel <= Travel+0.01,Label_+': pre-strike travel exceeds bottom travel');
    Check(Distance(Wrist(Partial[not K.RightHand]),Wrist(Rest[not K.RightHand])) < 0.01,
      Label_+': opposite wrist moved');
    WristDelta := Distance(Wrist(Hit[K.RightHand]),Wrist(Rest[K.RightHand]));
    if K.Y <= NumberRowY[Kind] then
      UpperShift := Max(UpperShift,Wrist(Rest[K.RightHand]).Y-Wrist(Hit[K.RightHand]).Y);
    if MainKey then
    begin
      Check(WristDelta < 0.01,Format('%s: wrist translated %.3f',[Label_,WristDelta]));
      Check(Distance(Wrist(Aim[K.RightHand]),Wrist(Rest[K.RightHand])) < 0.01,
        Label_+': wrist moved during approach');
    end;
    if FarKey then
      Check(WristDelta > 2,Format('%s: expected wrist relocation (%.3f)',[Label_,WristDelta]));
  end;
  Writeln(Format('Layout %d: largest forward wrist movement on upper rows %.2f',[Ord(Kind),UpperShift]));
  Check(UpperShift <= 40,Format('%d: very large wrist movement to upper row (%.2f)',[Ord(Kind),UpperShift]));
end;

var
  Layouts: TLayouts;
  Hands: TOperatingHands;
  Kind: TKeyboardKind;
begin
  for Kind := Low(TKeyboardKind) to High(TKeyboardKind) do Layouts[Kind] := BuildKeys(Kind);
  TestSpeeds;
  Hands.Prepare(Layouts[kkDesktop],Layouts[kkLaptop]);
  for Kind := Low(TKeyboardKind) to High(TKeyboardKind) do
  begin
    TestLayout(Hands,Kind,Layouts[Kind]);
    TestAuto(Kind);
  end;
  if FailureCount > 0 then Halt(1);
  Writeln('PASS: both layouts, forearm length, planted wrists, vertical finger travel and default auto phase');
end.
