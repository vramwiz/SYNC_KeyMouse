unit KeyMouse_Parameters;

// 設定欄を登録し、ホストの現在値を描画・音声処理用に取り込む。

interface

uses KeyMouse_Settings, KeyMouse_Keyboard, KeyMouse_Timeline;

procedure RegisterParameters;
procedure ReadSettings(out S: TKeyMouseSettings);
procedure ReadPlayback(out Mode: TOperationMode; out Kind: TKeyboardKind;
  out Text: string; out Speed: Double);
function SoundVolume: Double;

implementation

uses System.Math, AviUtl2FilterTypes, PluginFilterTable, Hand_Shading;

const
  KeyboardName = 'キーボード';
  ModeName = '操作モード';
  LightName = 'キーボード照明';
  TextName = '手動入力';
  AngleName = 'モニター開閉角度';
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
  SpeedItem, VolumeItem, GapItem, AngleItem: TFILTER_ITEM_TRACK;
  Colors: array[TColorSlot] of TFILTER_ITEM_COLOR;
  ColorsGroup: TFILTER_ITEM_GROUP;
  TextRule, AngleRule: TFILTER_ITEM_HIDE_RULE;

procedure RegisterParameters;
var
  Slot: TColorSlot;
  Color: Cardinal;
begin
  AddSelect(KeyboardItem,KeyboardName,Ord(kkDesktop),@KeyboardOptions[0]);
  AddSelect(ModeItem,ModeName,Ord(omAuto),@ModeOptions[0]);
  AddTrack(SpeedItem,'操作速度 (%)',DefaultSpeed,25,280,1);
  AddTrack(VolumeItem,'効果音量 (%)',DefaultVolume,0,100,1);
  AddText(TextItem,TextName,'Hello[Enter][Mouse]');
  AddTrack(GapItem,'左右の間隔',DefaultMouseGap,0,260,1);
  AddTrack(AngleItem,AngleName,DefaultScreenAngle,0,180,1);
  AddSelect(LightingItem,LightName,Ord(klNone),@LightOptions[0]);
  AddSelect(HandItem,'手の描画スタイル',Ord(hdsReal),@HandOptions[0]);
  AddGroup(ColorsGroup,'配色',0);
  for Slot := Low(TColorSlot) to High(TColorSlot) do
  begin
    Color := DefaultColors[Slot];
    AddColor(Colors[Slot],ColorNames[Slot],Byte(Color and 255),
      Byte((Color shr 8) and 255),Byte(Color shr 16),0);
  end;
  AddHideRule(TextRule,TextName,ModeName,1,Ord(omManual));
  AddHideRule(AngleRule,AngleName,KeyboardName,0,Ord(kkDesktop));
end;

function Limited(V,L,H,D: Double): Double;
begin
  if IsNan(V) or IsInfinite(V) then Exit(D);
  Result := EnsureRange(V,L,H);
end;

function SoundVolume: Double;
begin
  Result := Limited(VolumeItem.Value,0,100,DefaultVolume)/100;
end;

procedure ReadPlayback(out Mode: TOperationMode; out Kind: TKeyboardKind;
  out Text: string; out Speed: Double);
begin
  Mode := TOperationMode(EnsureRange(ModeItem.Value,0,Ord(High(TOperationMode))));
  Kind := TKeyboardKind(EnsureRange(KeyboardItem.Value,0,Ord(High(TKeyboardKind))));
  Speed := Limited(SpeedItem.Value,25,280,DefaultSpeed)/100;
  Text := '';
  if (Mode = omManual) and (TextItem.Value <> nil) then Text := string(TextItem.Value);
end;

procedure ReadSettings(out S: TKeyMouseSettings);
var
  Slot: TColorSlot;
begin
  ReadPlayback(S.Mode,S.Keyboard,S.Manual,S.Speed);
  S.MouseGap := Limited(GapItem.Value,0,260,DefaultMouseGap);
  S.ScreenAngle := Limited(AngleItem.Value,0,180,DefaultScreenAngle);
  S.Lighting := TKeyLighting(EnsureRange(LightingItem.Value,0,Ord(High(TKeyLighting))));
  S.HandStyle := THandDrawStyle(EnsureRange(HandItem.Value,0,Ord(High(THandDrawStyle))));
  for Slot := Low(TColorSlot) to High(TColorSlot) do
    S.Colors[Slot] := (Cardinal(Colors[Slot].R) shl 16) or
      (Cardinal(Colors[Slot].G) shl 8) or Colors[Slot].B;
end;

end.
