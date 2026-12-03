unit KeyMouse_Timeline;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// キーとマウスの指示をオブジェクト先頭からの決定的な時刻に割り当てる。
// 映像と音声は別々のキャッシュから同じ結果を得る。

interface

uses KeyMouse_Keyboard;

type
  TOperationMode = (omStopped, omAuto, omManual);
  TOperationSpeeds = record
    Key, Mouse, Move: Double;
  end;
  TAction = record
    Code, Button: Integer;
    Duration, Strike: Double; // 実時間の秒数。Strike < 0 は無音。
    AtMouse, LeaveMouse: Double; // マウス指示内の到着・離脱時刻（秒）。
  end;
  TPlayback = class
  private type
    TEntry = record
      At: Double;
      Action: TAction;
    end;
    TSequence = record
      Entries: TArray<TEntry>;
      Duration: Double;
    end;
  private
    FKind: TKeyboardKind;
    FText: string;
    FSequence: TSequence;
    FMode, FCompiledMode: TOperationMode;
    FSpeeds: TOperationSpeeds;
    class function Compile(const Input: string; Kind: TKeyboardKind;
      Auto: Boolean; const Speeds: TOperationSpeeds): TSequence; static;
  public
    // 入力、機種、モード、速度に応じて、実時間の指示列を更新する。
    procedure Prepare(Mode: TOperationMode; Kind: TKeyboardKind; const Input: string;
      const Speeds: TOperationSpeeds);
    // オブジェクト内の実時間から、その時点の指示と開始位置を返す。
    function AtTime(Time: Double; out Action: TAction; out Start: Double): Boolean;
  end;

  TOperationFrame = record
    KeyCode: Integer;
    Reach, Press, Lift: Single;
    Grip, MousePress, MouseX, MouseOffsetY: Single;
    MouseButton: Integer;
  end;

const
  // 設定欄の 100 に対応する実効倍率。マウス上の操作と往復は別々に適用する。
  DefaultSpeeds: TOperationSpeeds = (Key:1; Mouse:2; Move:2);

// 指示列とオブジェクト内の秒数から、描画側へ渡すポーズと押し込み量を返す。
function EvaluateFrame(Playback: TPlayback; Time: Double): TOperationFrame;
function Ease(Amount: Single): Single; inline;

implementation

uses System.SysUtils, System.Math, System.Generics.Collections;

const
  KeyStrikePhase = 0.52;
  MouseDuration = 1.85;
  MouseArrivalPhase = 0.34;
  MouseDeparturePhase = 0.75;
  MouseStrikePhase = 0.595;
  AutoText =
    '[F3]Log[Down][Enter][Right][Mouse]'+
    'Review the list.[F2]Open tasks[Enter][Up][Left][Mouse]'+
    'Add a short note.[Enter][F5][Mouse]Check the preview and send the reply.[Enter]';

function TokenCode(const Token: string): Integer;
var
  S: string;
  N, I: Integer;
const
  Names: array[0..8] of string =
    ('ENTER','BACKSPACE','TAB','ESC','UP','DOWN','LEFT','RIGHT','MOUSE');
  Codes: array[0..8] of Integer =
    (KeyEnter,KeyBackspace,KeyTab,KeyEsc,KeyUp,KeyDown,KeyLeft,KeyRight,KeyMouseAction);
begin
  S := UpperCase(Trim(Token));
  for I := Low(Names) to High(Names) do
    if S = Names[I] then Exit(Codes[I]);
  if S = 'SPACE' then Exit(Ord(' '));
  if (Length(S) = 1) and CharInSet(S[1],['0'..'9']) then
    Exit(KeyNum0+Ord(S[1])-Ord('0'));
  if (Length(S) in [2,3]) and (S[1] = 'F') and TryStrToInt(Copy(S,2),N) and
    (N >= 1) and (N <= 12) and (S = 'F'+IntToStr(N)) then Exit(KeyF1+N-1);
  Result := KeyNone;
end;

function CharCode(C: Char): Integer;
const
  Shifted = '!"#$%&''()=~|{}'#96'+*<>?';
  Underlying = '123456789-^\[]@;:,./';
var
  P: Integer;
begin
  if CharInSet(C,['a'..'z']) then Exit(Ord(C)-Ord('a')+Ord('A'));
  if C = #9 then Exit(KeyTab);
  if C = #10 then Exit(KeyEnter);
  P := Pos(C,Shifted);
  if P <> 0 then Exit(Ord(Underlying[P]));
  if CharInSet(C,['A'..'Z','0'..'9',' ', '-', '^', '\', '@','[',']',';',':',',','.','/','_']) then
    Exit(Ord(C));
  Result := KeyNone;
end;

class function TPlayback.Compile(const Input: string; Kind: TKeyboardKind;
  Auto: Boolean; const Speeds: TOperationSpeeds): TSequence;
var
  Items: TList<TEntry>;
  Entry: TEntry;
  I, TokenEnd, Code, Count, MouseCount: Integer;
  RowAir: Double;
begin
  Result.Duration := 0;
  Items := TList<TEntry>.Create;
  try
    I := 1;
    Count := 0;
    MouseCount := 0;
    while I <= Length(Input) do
    begin
      if (Input[I] = '[') and (I < Length(Input)) and (Input[I+1] = '[') then
      begin
        Code := Ord('[');
        Inc(I,2);
      end
      else if Input[I] = '[' then
      begin
        TokenEnd := I+1;
        while (TokenEnd <= Length(Input)) and (TokenEnd-I <= 24) and
          not CharInSet(Input[TokenEnd],[']','[',#10,#13]) do Inc(TokenEnd);
        if (TokenEnd <= Length(Input)) and (Input[TokenEnd] = ']') then
        begin
          Code := TokenCode(Copy(Input,I+1,TokenEnd-I-1));
          I := TokenEnd+1;
        end
        else
        begin
          Code := Ord('[');
          Inc(I);
        end;
      end
      else
      begin
        Code := CharCode(Input[I]);
        if (Input[I] = #13) and ((I = Length(Input)) or (Input[I+1] <> #10)) then
          Code := KeyEnter;
        Inc(I);
      end;

      if Code = KeyNone then Continue;
      if (Kind = kkLaptop) and (Code >= KeyNum0) and (Code <= KeyNum0+9) then
        Code := Ord('0')+Code-KeyNum0;

      Entry := Default(TEntry);
      Entry.At := Result.Duration;
      Entry.Action.Code := Code;
      Entry.Action.Button := 0;
      if Code = KeyMouseAction then
      begin
        Entry.Action.AtMouse := MouseDuration*MouseArrivalPhase/Speeds.Move;
        Entry.Action.LeaveMouse := Entry.Action.AtMouse+
          MouseDuration*(MouseDeparturePhase-MouseArrivalPhase)/Speeds.Mouse;
        Entry.Action.Duration := Entry.Action.LeaveMouse+
          MouseDuration*(1-MouseDeparturePhase)/Speeds.Move;
        Entry.Action.Strike := Entry.Action.AtMouse+
          MouseDuration*(MouseStrikePhase-MouseArrivalPhase)/Speeds.Mouse;
        if Auto and (MouseCount = 2) then Entry.Action.Button := 1;
        Inc(MouseCount);
      end
      else
      begin
        // 短い入力のまとまりと、区切りに置く休止を持たせる。
        RowAir := ((Count*13 mod 17)/16)*0.053;
        Entry.Action.Duration := 0.174+RowAir;
        case Code of
          Ord(' '): Entry.Action.Duration := Entry.Action.Duration+0.037;
          Ord('.'), Ord(','): Entry.Action.Duration := Entry.Action.Duration+0.085;
          KeyEnter: Entry.Action.Duration := 0.36;
          KeyEsc, KeyF1..KeyF1+11, KeyUp..KeyRight, KeyNum0..KeyNum0+9:
            Entry.Action.Duration := 0.30+RowAir;
        end;
        Entry.Action.Duration := Entry.Action.Duration/Speeds.Key;
        Entry.Action.Strike := Entry.Action.Duration*KeyStrikePhase;
      end;
      Items.Add(Entry);
      Result.Duration := Result.Duration+Entry.Action.Duration;
      Inc(Count);
    end;
    if Auto then
    begin
      Entry := Default(TEntry);
      Entry.At := Result.Duration;
      Entry.Action.Code := KeyNone;
      Entry.Action.Duration := 0.70/Speeds.Key;
      Entry.Action.Strike := -1;
      Items.Add(Entry);
      Result.Duration := Result.Duration+Entry.Action.Duration;
    end;
    Result.Entries := Items.ToArray;
  finally
    Items.Free;
  end;
end;

procedure TPlayback.Prepare(Mode: TOperationMode; Kind: TKeyboardKind; const Input: string;
  const Speeds: TOperationSpeeds);
var
  Text: string;
begin
  FMode := Mode;
  if Mode = omStopped then Exit;
  if Mode = omAuto then Text := AutoText else Text := Input;
  if (FCompiledMode = Mode) and (FKind = Kind) and (FText = Text) and
    (FSpeeds.Key = Speeds.Key) and (FSpeeds.Mouse = Speeds.Mouse) and
    (FSpeeds.Move = Speeds.Move) then Exit;
  FSequence := Compile(Text,Kind,Mode = omAuto,Speeds);
  FCompiledMode := Mode;
  FKind := Kind;
  FText := Text;
  FSpeeds := Speeds;
end;

function TPlayback.AtTime(Time: Double; out Action: TAction; out Start: Double): Boolean;
var
  Cycle: Double;
  LowIndex, HighIndex, Middle: Integer;
begin
  Result := False;
  if (Time < 0) or IsNan(Time) or IsInfinite(Time) or (FMode = omStopped) then Exit;
  Cycle := 0;
  if FMode = omAuto then
  begin
    Cycle := Int(Time/FSequence.Duration)*FSequence.Duration;
    Time := Time-Cycle;
  end;
  if (Time >= FSequence.Duration) or (Length(FSequence.Entries) = 0) then Exit;
  LowIndex := 0;
  HighIndex := High(FSequence.Entries);
  while LowIndex < HighIndex do
  begin
    Middle := (LowIndex+HighIndex+1) div 2;
    if FSequence.Entries[Middle].At <= Time then LowIndex := Middle
    else HighIndex := Middle-1;
  end;
  Action := FSequence.Entries[LowIndex].Action;
  Start := Cycle+FSequence.Entries[LowIndex].At;
  Result := True;
end;

function Ease(Amount: Single): Single;
begin
  Amount := EnsureRange(Amount,0.0,1.0);
  Result := Sqr(Amount)*(3-2*Amount);
end;

function MousePhase(const Action: TAction; Elapsed: Double): Double;
begin
  // 往路と復路は移動速度、マウス上の操作はマウス速度で進める。
  if Elapsed < Action.AtMouse then
    Exit(MouseArrivalPhase*Elapsed/Action.AtMouse);
  if Elapsed < Action.LeaveMouse then
    Exit(MouseArrivalPhase+(MouseDeparturePhase-MouseArrivalPhase)*
      (Elapsed-Action.AtMouse)/(Action.LeaveMouse-Action.AtMouse));
  Result := MouseDeparturePhase+(1-MouseDeparturePhase)*
    (Elapsed-Action.LeaveMouse)/(Action.Duration-Action.LeaveMouse);
end;

function EvaluateFrame(Playback: TPlayback; Time: Double): TOperationFrame;
var
  Action: TAction;
  Start, P: Double;
  Slide, Direction: Single;
begin
  Result := Default(TOperationFrame);
  if not Playback.AtTime(Time,Action,Start) then Exit;
  P := EnsureRange((Time-Start)/Action.Duration,0.0,1.0);
  if Action.Code = KeyMouseAction then
  begin
    P := EnsureRange(MousePhase(Action,Time-Start),0.0,1.0);
    Result.MouseButton := Action.Button;
    Result.Reach := Ease(P/MouseArrivalPhase)*Ease((1-P)/(1-MouseDeparturePhase));
    Result.Lift := Sin(Pi*Result.Reach);
    Result.Grip := Ease((P-0.20)/0.17)*Ease((0.87-P)/0.15);
    Slide := Ease((P-MouseArrivalPhase)/0.19)*Ease((MouseDeparturePhase-P)/0.11);
    Direction := 1-2*Action.Button;
    Result.MouseX := 13*Direction*Slide;
    Result.MouseOffsetY := -9*Slide+3*Sin(Pi*Slide);
    Result.MousePress := Ease((P-MouseStrikePhase+0.048)/0.048)*
      Ease((MouseStrikePhase+0.047-P)/0.047);
  end
  else if Action.Code <> KeyNone then
  begin
    Result.KeyCode := Action.Code;
    // 指先をキー上へ合わせ、押し切る時刻から短く保持してから離す。
    Result.Reach := Ease(P/0.31)*Ease((1-P)/0.18);
    Result.Press := Ease((P-KeyStrikePhase+0.21)/0.21)*
      Ease((KeyStrikePhase+0.30-P)/0.22);
    Result.Lift := Sin(Pi*Result.Reach);
  end;
end;

end.
