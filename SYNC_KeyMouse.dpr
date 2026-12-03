
library SYNC_KeyMouse;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// AviUtl2 の DLL 境界。初期化、終了、最低対応バージョン、登録テーブルを公開する。

{$ALIGN 8}

uses
  AviUtl2FilterTypes in 'Source\Lib\AviUtl2FilterTypes.pas',
  PluginFilterTable in 'Source\Lib\FilterTable\PluginFilterTable.pas',
  Hand_Mesh in 'Source\Common\Hand_Mesh.pas',
  Hand_Details in 'Source\Common\Hand_Details.pas',
  Hand_Model in 'Source\Common\Hand_Model.pas',
  Hand_Pose in 'Source\Common\Hand_Pose.pas',
  Hand_Shading in 'Source\Common\Hand_Shading.pas',
  KeyMouse_Keyboard in 'Source\Common\KeyMouse_Keyboard.pas',
  KeyMouse_Timeline in 'Source\Common\KeyMouse_Timeline.pas',
  KeyMouse_Settings in 'Source\Common\KeyMouse_Settings.pas',
  KeyMouse_Mesh in 'Source\Common\KeyMouse_Mesh.pas',
  KeyMouse_Legends in 'Source\Common\KeyMouse_Legends.pas',
  KeyMouse_Model in 'Source\Common\KeyMouse_Model.pas',
  KeyMouse_Hands in 'Source\Common\KeyMouse_Hands.pas',
  KeyMouse_Renderer in 'Source\Common\KeyMouse_Renderer.pas',
  KeyMouse_Audio in 'Source\Common\KeyMouse_Audio.pas',
  KeyMouse_Parameters in 'Source\Plugin\Filter\KeyMouse_Parameters.pas',
  SYNC_KeyMouse_FilterPlugin in 'Source\Plugin\Filter\SYNC_KeyMouse_FilterPlugin.pas';

{$R *.res}

// 対応するホストで共有メッシュを構築する。成功時は1、初期化失敗時は0。
function InitializePlugin(Version: Cardinal): Byte; cdecl;
begin
  Result := 0;
  if Version < KEYMOUSE_REQUIRED_VERSION then Exit;
  try
    SetHostVersion(Version);
    GetKeyMouseFilterTable;
    PrepareRenderer;
    Result := 1;
  except
    ReleaseRenderer;
  end;
end;

// ホストがエフェクトを破棄した後に、DLL 所有の共有メッシュを解放する。
procedure UninitializePlugin; cdecl;
begin
  ReleaseRenderer;
end;

// ホストへ SDK 形式の最低対応バージョンを返す。
function RequiredVersion: Cardinal; cdecl;
begin
  Result := KEYMOUSE_REQUIRED_VERSION;
end;

// DLL 所有の登録テーブルを返す。ホスト側での解放は不要。
function GetFilterPluginTable: PFILTER_PLUGIN_TABLE; cdecl;
begin
  Result := nil;
  try
    Result := GetKeyMouseFilterTable;
  except
    // DLL 境界の外へ Delphi 例外を伝播させない。
  end;
end;

exports
  RequiredVersion name 'RequiredVersion',
  InitializePlugin name 'InitializePlugin',
  UninitializePlugin name 'UninitializePlugin',
  GetFilterPluginTable name 'GetFilterPluginTable';

begin
end.
