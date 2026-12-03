unit KeyMouse_Legends;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// キーの印字を小さな面の集合として生成する。素材ファイルやフォントを参照しない。

interface

uses KeyMouse_Mesh;

// 文字列を W×H の範囲に収め、指定したキー天面の座標へポリゴンを追加する。
procedure AddLegend(var Mesh: TMeshBuilder; const Text: string; X,Y,Z,W,H: Single);

implementation

uses System.Math, Hand_Mesh;

const
  Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-^@[];:,./_*↑↓←→';
  Glyphs: array[1..52] of string = (
    '0E11111F111111','1E11111E11111E','0E11101010110E','1E11111111111E',
    '1F10101E10101F','1F10101E101010','0E11101711110F','1111111F111111',
    '0E04040404040E','0702020212120C','11121418141211','1010101010101F',
    '111B1515111111','11191915131311','0E11111111110E','1E11111E101010',
    '0E11111115120D','1E11111E141211','0F10100E01011E','1F040404040404',
    '1111111111110E','11111111110A04','1111111515150A','11110A040A1111',
    '11110A04040404','1F01020408101F',
    '0E11131519110E','040C040404040E','0E11010204081F','1E01010601011E',
    '02060A121F0202','1F10101E01011E','0608101E11110E','1F010204080808',
    '0E11110E11110E','0E11110F01020C',
    '0000001F000000','040A1100000000','0E11151716100F','0E08080808080E',
    '0E02020202020E','000C0C000C0C08','000C0C000C0C00','00000000000C08',
    '00000000000C0C','01010204081010','0000000000001F','00150E1F0E1500',
    '040E1504040400','00040404150E04','0004081F080400','0004021F020400');

function Hex(C: Char): Integer; inline;
begin
  if C <= '9' then Result := Ord(C)-Ord('0')
  else Result := Ord(C)-Ord('A')+10;
end;

procedure AddLegend(var Mesh: TMeshBuilder; const Text: string; X,Y,Z,W,H: Single);
var
  P,I,Row,Mask,Col,First: Integer;
  Glyph: string;
  Step, Left, Top, X1, X2, Y1: Single;
begin
  if Text = '' then Exit;
  Mesh.Material := mtLegend;
  Step := Min(1.0,Min(W/(Length(Text)*6-1),H/7));
  Left := X-(Length(Text)*6-1)*Step/2;
  Top := Y-3.5*Step;
  for I := 1 to Length(Text) do
  begin
    P := Pos(Text[I],Alphabet);
    if P = 0 then Continue;
    Glyph := Glyphs[P];
    for Row := 0 to 6 do
    begin
      Mask := Hex(Glyph[2*Row+1])*16+Hex(Glyph[2*Row+2]);
      Col := 0;
      while Col < 5 do
      begin
        First := Col;
        while (Col < 5) and ((Mask and (16 shr Col)) <> 0) do Inc(Col);
        if Col = First then
        begin
          Inc(Col);
          Continue;
        end;
        X1 := Left+(6*(I-1)+First)*Step;
        X2 := Left+(6*(I-1)+Col)*Step;
        Y1 := Top+Row*Step;
        Mesh.Face(Vec(X1,Y1,Z),Vec(X1,Y1+Step,Z),Vec(X2,Y1+Step,Z),Vec(X2,Y1,Z));
      end;
    end;
  end;
end;

end.
