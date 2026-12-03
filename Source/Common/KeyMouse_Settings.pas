unit KeyMouse_Settings;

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
    Speed, MouseGap, ScreenAngle: Double;
    Colors: TKeyMouseColors; // $RRGGBB
  end;

const
  DefaultColors: TKeyMouseColors = ($373D46,$414852,$252A31,$303D48,DefaultHandColor,$54D8FF);
  DefaultSpeed = 100;
  DefaultVolume = 45;
  DefaultMouseGap = 18;
  DefaultScreenAngle = 108;

implementation

end.
