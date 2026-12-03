unit KeyMouse_Keyboard;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// キー配置と入力指示で共用する論理キー番号。座標は本体中央を基準とする。

interface

uses Hand_Model;

type
  TKeyboardKind = (kkDesktop, kkLaptop);

  TKey = record
    Code: Integer;
    Legend: string;
    X, Y, Width, Height: Single;
    EnterShape, RightHand: Boolean;
    Digit: THandDigit;
  end;

const
  KeyNone = 0;
  KeyEnter = 256;
  KeyBackspace = 257;
  KeyTab = 258;
  KeyEsc = 259;
  KeyUp = 260;
  KeyDown = 261;
  KeyLeft = 262;
  KeyRight = 263;
  KeyF1 = 270;
  KeyNum0 = 290;
  KeyMouseAction = 310;
  KeyboardWidth: array[TKeyboardKind] of Single = (450,320);
  KeyboardCenter: array[TKeyboardKind] of Single = (-104,-93);
  KeySurfaceZ: array[TKeyboardKind] of Single = (-20,-13.5);
  NumberRowY: array[TKeyboardKind] of Single = (-72,-89);
  PadWidth = 194;
  MouseY = -19;

// 機種ごとのキー配置を本体中央からの座標で返す。
function BuildKeys(Kind: TKeyboardKind): TArray<TKey>;
// 論理キー番号から配列内の位置を返す。対象がなければ -1。
function FindKey(const Keys: TArray<TKey>; Code: Integer): Integer;
// 本体とマウスパッドの余白から、マウスのホーム位置の X を求める。
function MouseCenterX(Kind: TKeyboardKind; Gap: Single): Single; inline;

implementation

uses System.SysUtils, System.Generics.Collections;

function MouseCenterX(Kind: TKeyboardKind; Gap: Single): Single;
begin
  Result := KeyboardCenter[Kind]+KeyboardWidth[Kind]/2+Gap+PadWidth/2;
end;

function FindKey(const Keys: TArray<TKey>; Code: Integer): Integer;
var
  I: Integer;
begin
  if Code <> KeyNone then
    for I := 0 to High(Keys) do
      if Keys[I].Code = Code then Exit(I);
  Result := -1;
end;

function BuildKeys(Kind: TKeyboardKind): TArray<TKey>;
const
  Pitch = 19.0;
  FirstX: array[TKeyboardKind] of Single = (-211,-144);
  FunctionY: array[TKeyboardKind] of Single = (-105,-113);
  Digits: array[1..12] of THandDigit = (hdLittle,hdRing,hdMiddle,hdIndex,hdIndex,
    hdIndex,hdIndex,hdMiddle,hdRing,hdLittle,hdLittle,hdLittle);
var
  Keys: TList<TKey>;
  X, Y, StartX: Single;
  I: Integer;

  procedure AddKey(Code: Integer; const Legend: string; Left, CenterY, W, H: Single;
    RightHand: Boolean; Digit: THandDigit; EnterShape: Boolean = False);
  var
    Key: TKey;
  begin
    Key.Code := Code;
    Key.Legend := Legend;
    Key.X := Left+W/2;
    Key.Y := CenterY;
    Key.Width := W;
    Key.Height := H;
    Key.RightHand := RightHand;
    Key.Digit := Digit;
    Key.EnterShape := EnterShape;
    Keys.Add(Key);
  end;

  procedure NextRow(Row: Integer);
  begin
    X := StartX;
    Y := NumberRowY[Kind]+Pitch*Row;
  end;

  procedure Add(Code: Integer; const Legend: string; Units: Single; RightHand: Boolean;
    Digit: THandDigit);
  begin
    AddKey(Code,Legend,X,Y,Units*Pitch,Pitch,RightHand,Digit);
    X := X+Pitch*Units;
  end;

  procedure Letters(const Value: string; LeftCount: Integer);
  var
    J: Integer;
  begin
    for J := 1 to Length(Value) do
      Add(Ord(Value[J]),Value[J],1,J>LeftCount,Digits[J]);
  end;

  procedure Nav(Code: Integer; const Legend: string; Col, Row: Integer);
  begin
    AddKey(Code,Legend,84+Col*Pitch,NumberRowY[Kind]+Row*Pitch,Pitch,Pitch,True,hdIndex);
  end;

  procedure Num(Code: Integer; const Legend: string; Col, Row: Integer; W: Single = 1;
    H: Single = 1);
  begin
    AddKey(Code,Legend,147+Col*Pitch,NumberRowY[Kind]+(Row+(H-1)/2)*Pitch,
      W*Pitch,H*Pitch,True,Digits[6+Col]);
  end;

begin
  Keys := TList<TKey>.Create;
  try
    StartX := FirstX[Kind];
    X := StartX;
    if Kind = kkDesktop then
    begin
      AddKey(KeyEsc,'ESC',X,FunctionY[Kind],Pitch,15,False,hdLittle);
      X := X+31;
      for I := 1 to 12 do
      begin
        AddKey(KeyF1+I-1,'F'+IntToStr(I),X,FunctionY[Kind],Pitch,15,I>6,Digits[I]);
        X := X+Pitch;
        if (I mod 4 = 0) then X := X+7;
      end;
      AddKey(KeyNone,'PRT',84,FunctionY[Kind],Pitch,15,True,hdIndex);
      AddKey(KeyNone,'SCR',103,FunctionY[Kind],Pitch,15,True,hdMiddle);
      AddKey(KeyNone,'PAU',122,FunctionY[Kind],Pitch,15,True,hdRing);
    end
    else
    begin
      AddKey(KeyEsc,'ESC',X,FunctionY[Kind],23,14,False,hdLittle);
      for I := 1 to 12 do
        AddKey(KeyF1+I-1,'F'+IntToStr(I),X+25+(I-1)*20.5,FunctionY[Kind],20,14,
          I>6,Digits[I]);
    end;

    NextRow(0);
    Add(KeyNone,'IME',1,False,hdLittle);
    Letters('1234567890-^',5);
    Add(Ord(#92),'YEN',1,True,hdLittle);
    Add(KeyBackspace,'BKSP',1,True,hdLittle);

    NextRow(1);
    Add(KeyTab,'TAB',1.5,False,hdLittle);
    Letters('QWERTYUIOP@[',5);
    // 日本語配列の Enter は上段が広く、下段は右寄り。
    AddKey(KeyEnter,'ENTER',X,Y,1.5*Pitch,Pitch,True,hdLittle,True);

    NextRow(2);
    Add(KeyNone,'CAPS',1.75,False,hdLittle);
    Letters('ASDFGHJKL;:]',5);

    NextRow(3);
    Add(KeyNone,'SHIFT',2.25,False,hdLittle);
    Letters('ZXCVBNM,./_',5);
    Add(KeyNone,'SHIFT',1.75,True,hdLittle);

    NextRow(4);
    Add(KeyNone,'CTRL',1.5,False,hdLittle);
    Add(KeyNone,'SYS',1.25,False,hdLittle);
    Add(KeyNone,'ALT',1.25,False,hdLittle);
    Add(KeyNone,'NCONV',1.25,False,hdThumb);
    Add(Ord(' '),'',4.25,False,hdThumb);
    Add(KeyNone,'CONV',1.25,True,hdThumb);
    Add(KeyNone,'KANA',1.25,True,hdThumb);
    if Kind = kkDesktop then
    begin
      Add(KeyNone,'ALT',1.5,True,hdThumb);
      Add(KeyNone,'CTRL',1.5,True,hdLittle);
      Nav(KeyNone,'INS',0,0); Nav(KeyNone,'HOME',1,0); Nav(KeyNone,'PGUP',2,0);
      Nav(KeyNone,'DEL',0,1); Nav(KeyNone,'END',1,1); Nav(KeyNone,'PGDN',2,1);
      Nav(KeyUp,'↑',1,3);
      Nav(KeyLeft,'←',0,4); Nav(KeyDown,'↓',1,4); Nav(KeyRight,'→',2,4);

      Num(KeyNone,'NUM',0,0); Num(KeyNone,'/',1,0);
      Num(KeyNone,'*',2,0); Num(KeyNone,'-',3,0);
      for I := 1 to 9 do
        Num(KeyNum0+I,IntToStr(I),(I-1) mod 3,3-(I-1) div 3);
      Num(KeyNone,'+',3,1,1,2);
      Num(KeyNone,'ENT',3,3,1,2);
      Num(KeyNum0,'0',0,4,2);
      Num(KeyNone,'.',2,4);
    end
    else
    begin
      Add(KeyLeft,'←',1,True,hdIndex);
      AddKey(KeyUp,'↑',X,Y-4.75,Pitch,9.5,True,hdMiddle);
      AddKey(KeyDown,'↓',X,Y+4.75,Pitch,9.5,True,hdMiddle);
      X := X+Pitch;
      Add(KeyRight,'→',1,True,hdRing);
    end;
    Result := Keys.ToArray;
  finally
    Keys.Free;
  end;
end;

end.
