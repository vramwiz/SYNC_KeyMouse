unit SYNC_KeyMouse_FilterPlugin;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// メディアオブジェクトの登録。映像と音声は別スレッドで処理される。
// ホスト所有ポインターはコールバック内だけで参照する。

interface

uses AviUtl2FilterTypes;

const KEYMOUSE_REQUIRED_VERSION = 2011600;

// ホストの ABI バージョンからカメラ状態取得 API の利用可否を決める。
procedure SetHostVersion(Version: Cardinal);
// ホストへ DLL 所有の登録テーブルを返す。
function GetKeyMouseFilterTable: PFILTER_PLUGIN_TABLE;

implementation

uses System.SysUtils, System.SyncObjs, Winapi.Windows, PluginFilterTable, KeyMouse_Parameters,
  KeyMouse_Settings, KeyMouse_Keyboard, KeyMouse_Timeline, KeyMouse_Audio, KeyMouse_Renderer;

type
  TKeyMouseSession = class
  private
    FVideoLock, FAudioLock: TCriticalSection;
    FRenderer: TKeyMouseRenderer;
    FVideoPlayback, FAudioPlayback: TPlayback;
    FSamples: TArray<Single>;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Draw(Video: PFILTER_PROC_VIDEO);
    function Audio(Input: PFILTER_PROC_AUDIO): Byte;
  end;

var
  Registered, CameraAPI: Boolean;

procedure SetHostVersion(Version: Cardinal);
begin
  CameraAPI := Version >= 2011700;
end;

constructor TKeyMouseSession.Create;
begin
  inherited;
  FVideoLock := TCriticalSection.Create;
  FAudioLock := TCriticalSection.Create;
  FRenderer := TKeyMouseRenderer.Create;
  FVideoPlayback := TPlayback.Create;
  FAudioPlayback := TPlayback.Create;
end;

destructor TKeyMouseSession.Destroy;
begin
  FAudioPlayback.Free;
  FVideoPlayback.Free;
  FRenderer.Free;
  FAudioLock.Free;
  FVideoLock.Free;
  inherited;
end;

procedure TKeyMouseSession.Draw(Video: PFILTER_PROC_VIDEO);
var
  S: TKeyMouseSettings;
  Frame: TOperationFrame;
begin
  FVideoLock.Acquire;
  try
    ReadSettings(S);
    FVideoPlayback.Prepare(S.Mode,S.Keyboard,S.Manual,S.Speeds);
    Frame := EvaluateFrame(FVideoPlayback,Video^.Object_^.Time);
    FRenderer.Draw(Video,S,Frame,CameraAPI);
  finally
    FVideoLock.Release;
  end;
end;

function TKeyMouseSession.Audio(Input: PFILTER_PROC_AUDIO): Byte;
var
  Count, Channels, Channel, Rate: Integer;
  Mode: TOperationMode;
  Kind: TKeyboardKind;
  Text: string;
  Speeds: TOperationSpeeds;
begin
  Result := 0;
  if (Input^.Scene = nil) or not Assigned(Input^.SetSampleData) then Exit;
  Count := Input^.Object_^.SampleNum;
  Channels := Input^.Object_^.ChannelNum;
  Rate := Input^.Scene^.SampleRate;
  if (Count < 0) or (Count > 16777216) or (Channels < 1) or (Channels > 32) or
    (Rate < 8000) or (Rate > 384000) then Exit;
  if Count = 0 then Exit(1);
  FAudioLock.Acquire;
  try
    ReadPlayback(Mode,Kind,Text,Speeds);
    FAudioPlayback.Prepare(Mode,Kind,Text,Speeds);
    Synthesize(FAudioPlayback,Input^.Object_^.SampleIndex,Count,Rate,SoundVolume,FSamples);
    for Channel := 0 to Channels-1 do Input^.SetSampleData(@FSamples[0],Channel);
    Result := 1;
  finally
    FAudioLock.Release;
  end;
end;

function CreateSession(EffectID: Int64): Pointer; cdecl;
begin
  Result := nil;
  try
    Result := TKeyMouseSession.Create;
  except
    // 生成失敗は nil でホストへ伝える。
  end;
end;

procedure DestroySession(EffectID: Int64; UserData: Pointer); cdecl;
begin
  try
    TKeyMouseSession(UserData).Free;
  except
    // DLL 境界へ例外を漏らさない。
  end;
end;

function ProcVideo(Video: PFILTER_PROC_VIDEO): Byte; cdecl;
begin
  Result := 0; // DrawPoly で直接描画した画像を標準処理で二重出力しない。
  if (Video = nil) or (Video^.Object_ = nil) or (Video^.UserData = nil) then Exit;
  try
    TKeyMouseSession(Video^.UserData).Draw(Video);
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_KeyMouse video: '+E.Message));
  end;
end;

function ProcAudio(Audio: PFILTER_PROC_AUDIO): Byte; cdecl;
begin
  Result := 0;
  if (Audio = nil) or (Audio^.Object_ = nil) or (Audio^.UserData = nil) then Exit;
  try
    Result := TKeyMouseSession(Audio^.UserData).Audio(Audio);
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_KeyMouse audio: '+E.Message));
  end;
end;

function GetKeyMouseFilterTable: PFILTER_PLUGIN_TABLE;
begin
  Result := GetPluginTable;
  if Registered then Exit;
  SetupPluginTable(FILTER_FLAG_VIDEO or FILTER_FLAG_AUDIO or FILTER_FLAG_INPUT or FILTER_FLAG_USERDATA,
    'キーボード・マウス操作','SYNC','キーボード・マウス操作 / SYNC_KeyMouse v1.0.0',
    ProcVideo,ProcAudio);
  RegisterParameters;
  Result^.Func_Create := CreateSession;
  Result^.Func_Destroy := DestroySession;
  Registered := True;
end;

end.
