unit KeyMouse_Parameters;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 設定欄を登録し、ホストの現在値を描画・音声処理用に取り込む。

interface

uses KeyMouse_Settings, KeyMouse_Keyboard, KeyMouse_Timeline;

// DLL が所有する項目をホストのテーブルへ登録する。
procedure RegisterParameters;
// コールバック時点の映像設定をスナップショットとして返す。
procedure ReadSettings(out S: TKeyMouseSettings);
// 音声・映像で共通の操作設定を取得する。数値は実効速度の倍率。
procedure ReadPlayback(out Mode: TOperationMode; out Kind: TKeyboardKind;
  out Text: string; out Speeds: TOperationSpeeds);
// 効果音の振幅倍率を 0～1 で返す。
function SoundVolume: Double;

implementation

uses System.Math, AviUtl2FilterTypes, PluginFilterTable, Hand_Shading;

const
  KeyboardName = 'キーボード';
  ModeName = '操作モード';
  LightName = 'キーボード照明';
  TextName = '手動入力';
  AngleName = 'モニター開閉角度';
  LegacyVolumeName = '効果音量 (%)';
  SpeedBase = 100;
  MinSpeed = 25;
  MaxOperationSpeed = 280;
  ArmLengthBase = 100;
  MaxArmLength = 200;
  KeyboardOptions: array[0..2] of TFILTER_ITEM_SELECT_ITEM = (
    (Name:'デスクトップ';Value:Ord(kkDesktop)),(Name:'ノート';Value:Ord(kkLaptop)),
    (Name:nil;Value:0));
  ModeOptions: array[0..3] of TFILTER_ITEM_SELECT_ITEM = (
    (Name:'停止';Value:Ord(omStopped)),(Name:'自動';Value:Ord(omAuto)),
    (Name:'手動';Value:Ord(omManual)),(Name:nil;Value:0));
  LightOptions: array[0..4] of TFILTER_ITEM_SELECT_ITEM = (
    (Name:'なし';Value:Ord(klNone)),(Name:'キー文字の発光';Value:Ord(klLegends)),
    (Name:'キー周辺の発光';Value:Ord(klSurround)),(Name:'キー文字と周辺の発光';Value:Ord(klBoth)),
    (Name:nil;Value:0));
  HandOptions: array[0..3] of TFILTER_ITEM_SELECT_ITEM = (
    (Name:'リアル';Value:Ord(hdsReal)),(Name:'イラスト';Value:Ord(hdsIllustration)),
    (Name:'アニメ';Value:Ord(hdsAnime)),(Name:nil;Value:0));
  ColorNames: array[TColorSlot] of PWideChar = (
    'キーボード本体色','マウス本体色','マウス補助色','マウスパッド色','肌色','発光色');

var
  KeyboardItem, ModeItem, LightingItem, HandItem: TFILTER_ITEM_SELECT;
  TextItem: TFILTER_ITEM_TEXT;
  KeySpeedItem, MouseSpeedItem, MoveSpeedItem, VolumeItem, GapItem, AngleItem: TFILTER_ITEM_TRACK;
  ArmLengthItem, LegacyVolumeItem: TFILTER_ITEM_TRACK;
  FaceTransparencyItem, FrameTransparencyItem, TextTransparencyItem: TFILTER_ITEM_TRACK;
  Colors: array[TColorSlot] of TFILTER_ITEM_COLOR;
  TransparencyGroup, ColorsGroup: TFILTER_ITEM_GROUP;
  TextRule, AngleRule, LegacyVolumeRule: TFILTER_ITEM_HIDE_RULE;

procedure RegisterParameters;
var
  Slot: TColorSlot;
  Color: Cardinal;
begin
  AddSelect(KeyboardItem,KeyboardName,Ord(kkDesktop),@KeyboardOptions[0]);
  AddSelect(ModeItem,ModeName,Ord(omAuto),@ModeOptions[0]);
  AddTrack(KeySpeedItem,'キー速度',SpeedBase,MinSpeed,MaxOperationSpeed,1);
  AddTrack(MouseSpeedItem,'マウス速度',SpeedBase,MinSpeed,MaxOperationSpeed,1);
  AddTrack(MoveSpeedItem,'移動速度',SpeedBase,MinSpeed,MaxOperationSpeed,1);
  AddTrack(VolumeItem,'効果音量',DefaultVolume,0,100,1);
  // 保存済みオブジェクトの音量を読み取るため、旧名を非表示のまま保持する。
  AddTrack(LegacyVolumeItem,LegacyVolumeName,DefaultVolume,0,100,1);
  AddText(TextItem,TextName,'Hello[Enter][Mouse]');
  AddTrack(GapItem,'左右の間隔',DefaultMouseGap,0,260,1);
  AddTrack(AngleItem,AngleName,DefaultScreenAngle,0,180,1);
  AddSelect(LightingItem,LightName,Ord(klNone),@LightOptions[0]);
  AddSelect(HandItem,'手の描画スタイル',Ord(hdsReal),@HandOptions[0]);
  AddTrack(ArmLengthItem,'腕の長さ',DefaultArmLengthFactor*ArmLengthBase,1,MaxArmLength,1);
  AddGroup(TransparencyGroup,'キーボードの透明度',0);
  AddTrack(FaceTransparencyItem,'面の透明度',0,0,100,1);
  AddTrack(FrameTransparencyItem,'枠の透明度',0,0,100,1);
  AddTrack(TextTransparencyItem,'文字の透明度',0,0,100,1);
  AddGroup(ColorsGroup,'配色',0);
  for Slot := Low(TColorSlot) to High(TColorSlot) do
  begin
    Color := DefaultColors[Slot];
    AddColor(Colors[Slot],ColorNames[Slot],Byte(Color and 255),
      Byte((Color shr 8) and 255),Byte(Color shr 16),0);
  end;
  AddHideRule(TextRule,TextName,ModeName,1,Ord(omManual));
  AddHideRule(AngleRule,AngleName,KeyboardName,0,Ord(kkDesktop));
  AddAlwaysHideRule(LegacyVolumeRule,LegacyVolumeName);
end;

function Limited(V,L,H,D: Double): Double;
begin
  if IsNan(V) or IsInfinite(V) then Exit(D);
  Result := EnsureRange(V,L,H);
end;

function SoundVolume: Double;
var
  Volume: Double;
begin
  Volume := Limited(VolumeItem.Value,0,100,DefaultVolume);
  if Volume = DefaultVolume then Volume := Limited(LegacyVolumeItem.Value,0,100,DefaultVolume);
  Result := Volume/100;
end;

function SpeedValue(Value, StandardRate: Double): Double;
begin
  // 倍率で保存された版の値は、その実効速度で読み取る。
  if InRange(Value,MinSpeed/SpeedBase,MaxOperationSpeed/SpeedBase*StandardRate) then
    Exit(Value);
  Result := Limited(Value,MinSpeed,MaxOperationSpeed,SpeedBase)/SpeedBase*StandardRate;
end;

procedure ReadPlayback(out Mode: TOperationMode; out Kind: TKeyboardKind;
  out Text: string; out Speeds: TOperationSpeeds);
begin
  Mode := TOperationMode(EnsureRange(ModeItem.Value,0,Ord(High(TOperationMode))));
  Kind := TKeyboardKind(EnsureRange(KeyboardItem.Value,0,Ord(High(TKeyboardKind))));
  Speeds.Key := SpeedValue(KeySpeedItem.Value,DefaultSpeeds.Key);
  Speeds.Mouse := SpeedValue(MouseSpeedItem.Value,DefaultSpeeds.Mouse);
  Speeds.Move := SpeedValue(MoveSpeedItem.Value,DefaultSpeeds.Move);
  Text := '';
  if (Mode = omManual) and (TextItem.Value <> nil) then Text := string(TextItem.Value);
end;

procedure ReadSettings(out S: TKeyMouseSettings);
var
  Slot: TColorSlot;
begin
  ReadPlayback(S.Mode,S.Keyboard,S.Manual,S.Speeds);
  S.FaceOpacity := (100-Limited(FaceTransparencyItem.Value,0,100,0))/100;
  S.FrameOpacity := (100-Limited(FrameTransparencyItem.Value,0,100,0))/100;
  S.TextOpacity := (100-Limited(TextTransparencyItem.Value,0,100,0))/100;
  S.MouseGap := Limited(GapItem.Value,0,260,DefaultMouseGap);
  S.ScreenAngle := Limited(AngleItem.Value,0,180,DefaultScreenAngle);
  S.ArmLength := Limited(ArmLengthItem.Value,1,MaxArmLength,DefaultArmLengthFactor*ArmLengthBase)/ArmLengthBase;
  S.Lighting := TKeyLighting(EnsureRange(LightingItem.Value,0,Ord(High(TKeyLighting))));
  S.HandStyle := THandDrawStyle(EnsureRange(HandItem.Value,0,Ord(High(THandDrawStyle))));
  for Slot := Low(TColorSlot) to High(TColorSlot) do
    S.Colors[Slot] := (Cardinal(Colors[Slot].R) shl 16) or
      (Cardinal(Colors[Slot].G) shl 8) or Colors[Slot].B;
end;

end.
