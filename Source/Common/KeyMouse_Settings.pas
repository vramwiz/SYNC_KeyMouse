unit KeyMouse_Settings;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// AviUtl2 の各コールバックが当該時刻の値を取り込むための設定スナップショット。

interface

uses KeyMouse_Keyboard, KeyMouse_Timeline, Hand_Shading;

type
  TKeyLighting = (klNone, klLegends, klSurround, klBoth);
  TColorSlot = (csKeyboard, csMouse, csMouseAccent, csPad, csSkin, csLight);
  TKeyMouseColors = array[TColorSlot] of Cardinal;

  TKeyMouseSettings = record
    Keyboard: TKeyboardKind;
    Mode: TOperationMode;
    Lighting: TKeyLighting;
    HandStyle: THandDrawStyle;
    Manual: string;
    Speeds: TOperationSpeeds;
    MouseGap, ScreenAngle, ArmLength: Double;
    FaceOpacity, FrameOpacity, TextOpacity: Single; // 0～1。
    Colors: TKeyMouseColors; // $RRGGBB
  end;

const
  DefaultColors: TKeyMouseColors = ($373D46,$414852,$252A31,$303D48,DefaultHandColor,$54D8FF);
  DefaultVolume = 45;
  DefaultMouseGap = 18;
  DefaultArmLengthFactor = 1.0;
  DefaultScreenAngle = 108;

implementation

end.
