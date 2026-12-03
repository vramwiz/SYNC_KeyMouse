unit Hand_Shading;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// SYNC_Hand の皮膚と爪の頂点シェーディング。

interface

uses Hand_Mesh, Hand_Model;

type
  THandDrawStyle = (hdsReal, hdsIllustration, hdsAnime);

  THandColors = record
    Skin, Nail, Crease, PalmCrease: Cardinal; // $RRGGBB
  end;

  THandPalette = record
    Skin, Nail, NailTip, Crease, PalmCrease: TVec3;
    DefaultCrease: Boolean;
    CreaseStrength, NailGloss: Single;
  end;

const
  DefaultHandColor = $EDB89F;
  DefaultNailColor = $F1C4B1;
  DefaultCreaseColor = $B98F7C;
  DefaultPalmCreaseColor = $B28A7D;

// 既定色の補正とユーザーの配色をまとめ、両方の描画先へ渡す。
function HandPalette(const Colors: THandColors; const Shape: THandProportions;
  NailGloss: Single = 0): THandPalette;
// 照明や爪の反射を頂点色へ反映する。頂点の座標や法線はそのまま使う。
function ShadeHandVertex(const V: THandVertex; const Palette: THandPalette;
  Style: THandDrawStyle = hdsReal): TVec3;

implementation

uses System.Math;

const
  KeyLight: TVec3 = (X:-0.36; Y:-0.49; Z:-0.794);
  FillLight: TVec3 = (X:0.52; Y:-0.36; Z:0.774);

function RGB(Color: Cardinal): TVec3;
begin
  Result := Vec(((Color shr 16) and $FF)/255,((Color shr 8) and $FF)/255,(Color and $FF)/255);
end;

function HandPalette(const Colors: THandColors; const Shape: THandProportions;
  NailGloss: Single): THandPalette;
begin
  Result.Skin := RGB(Colors.Skin);
  if (Colors.Skin = DefaultHandColor) and (Shape.SkinLight > 0) then
    Result.Skin := Add(Scale(Result.Skin,1-Shape.SkinLight),
      Scale(Vec(1,0.975,0.947),Shape.SkinLight));
  if Colors.Nail = DefaultNailColor then
  begin
    Result.Nail := Add(Scale(Result.Skin,0.73),Vec(0.267,0.244,0.239));
    Result.NailTip := Vec(0.994,0.960,0.932);
  end
  else
  begin
    Result.Nail := RGB(Colors.Nail);
    Result.NailTip := Add(Scale(Result.Nail,0.87),Vec(0.13,0.13,0.13));
  end;
  Result.Crease := RGB(Colors.Crease);
  Result.PalmCrease := RGB(Colors.PalmCrease);
  if Colors.PalmCrease = DefaultPalmCreaseColor then
    Result.PalmCrease := Scale(Vec(Result.Skin.X,0.95*Result.Skin.Y,0.98*Result.Skin.Z),0.77);
  Result.DefaultCrease := Colors.Crease = DefaultCreaseColor;
  Result.CreaseStrength := Shape.CreaseStrength;
  Result.NailGloss := NailGloss;
end;

function ToneStep(Low, High, Light: Single): Single; inline;
var
  T: Single;
begin
  T := EnsureRange((Light-Low)/(High-Low),0.0,1.0);
  Result := T*T*(3-2*T);
end;

function ShadeHandVertex(const V: THandVertex; const Palette: THandPalette;
  Style: THandDrawStyle): TVec3;
var
  Light, Palm, Crease, TipLight, Glint: Single;
  Base: TVec3;
begin
  Base := Palette.Skin;
  Palm := V.PalmTone;
  if Style = hdsAnime then Palm := 0;
  Result := Vec(Base.X+0.07*Palm*(1-Base.X),Base.Y+0.065*Palm*(1-Base.Y),
    Base.Z+0.071*Palm*(1-Base.Z));
  if V.Nail > 0 then
  begin
    Result := Add(Scale(Result,1-V.Nail),Scale(Palette.Nail,V.Nail));
    if Style = hdsAnime then
    begin
      TipLight := 0.13*V.NailTip;
      Result := Add(Scale(Result,1-TipLight),Scale(Palette.NailTip,TipLight));
    end
    else
      Result := Add(Scale(Result,1-0.23*V.NailTip),Scale(Palette.NailTip,0.23*V.NailTip));
  end;

  if Style = hdsAnime then
    Light := 1
  else
  begin
    Light := 0.68+0.32*Max(0,Dot(V.Normal,KeyLight))+
      0.25*Max(0,Dot(V.Normal,FillLight));
    Light := Min(1.0,Light);
    // 影・中間色・明部を使い、境界だけ狭い幅でなじませる。
    if Style = hdsIllustration then
      Light := 0.73+0.14*ToneStep(0.765,0.805,Light)+0.13*ToneStep(0.885,0.929,Light);
  end;
  Crease := V.Crease*Palette.CreaseStrength;
  if Palette.DefaultCrease then
  begin
    case Style of
      hdsIllustration: Light := Light*(1-0.17*Crease);
      hdsAnime: Light := Light*(1-0.13*Crease);
    else
      Light := Light*(1-0.22*Crease);
    end;
  end
  else
  begin
    Crease := Min(1.0,Crease);
    Result := Add(Scale(Result,1-Crease),Scale(Palette.Crease,Crease));
  end;
  if V.PalmCrease > 0 then
    Result := Add(Scale(Result,1-V.PalmCrease),Scale(Palette.PalmCrease,V.PalmCrease));
  Result := Scale(Result,Light);
  if (Palette.NailGloss > 0) and (V.NailGlint > 0) then
  begin
    case Style of
      hdsAnime: Glint := 0.82*ToneStep(0.38,0.60,V.NailGlint);
      hdsIllustration: Glint := ToneStep(0.13,0.84,V.NailGlint);
    else
      Glint := V.NailGlint*(0.57+0.43*Max(0,Dot(V.Normal,KeyLight)));
    end;
    Glint := Glint*Palette.NailGloss;
    Result := Add(Scale(Result,1-Glint),Scale(Vec(1,0.99,0.98),Glint));
  end;
end;

end.
