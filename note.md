# SYNC_KeyMouse 作業ノート

## プロジェクトの前提

- 本番は `SYNC_KeyMouse.dproj` と `SYNC_KeyMouse.auf2` の1つ。登録名は「キーボード・マウス操作」、グループは `SYNC`。
- WeatherFX のプロジェクト構成、ビルド設定、登録基盤、リソース、ライセンスを継承した。コンパイラ、ビルドイベント、デバッガーの設定は同じ。プロジェクト識別情報・ユニット登録、出力先を KeyMouse 用に設定した。
- 3D出力は StandFan の法線付きポリゴン送出、ホストのカメラ深度と標準描画の奥行き順の切り替えを参考にした。Delphi 用 SDK も StandFan を基に、Typewriter と公式 SDK の定義に合わせて複数行テキストと音声コールバックを追加した。
- `Hand_*` は SYNC_Hand のメッシュ、骨階層、変形、頂点色を流用した。KeyMouse では前腕を短くしたメッシュを生成し、タイピング、把持、クリックの姿勢を補間する。
- 機器の寸法比率・基本形状の参考は [Logicool K120](https://www.logitech.com/en-us/shop/p/k120-usb-standard-computer.920-002478)、[VAIO SX14](https://vaio.com/products/sx144/14-0/specification_pm.html)、[Logicool M185](https://www.logitech.com/en-us/shop/p/m185-wireless-mouse.910-002225)。モデル、キー文字、効果音はプログラム内で生成する。

## 打鍵時の手首と指先

- 主配列の英数字は、左右それぞれのホーム位置を手首の支点として押す。キーごとの到達姿勢は初期化時に計算する。待機中は軽く曲げた指を浮かせ、キー上まで指を上げてから打鍵する。前腕の標準形状は手首より手前を少し長くした。降下中は手首の角度を維持し、打鍵する指を曲げる。上段では指の中節・末節を伸ばしてキーの手前寄りを押す。遠いキーでは、指を伸ばしても届かない分だけ手首を移動する。
- キーの沈み量は指腹のメッシュ頂点とキー天面の距離で決める。打鍵音は押し切る時刻に合わせる。
- `Tests/KeyMouse_WristTests.dpr` で両機種の英数字、指先の降下量、遠いキーへの手首移動、自動入力の開始直後にファンクション・Enter・矢印キーが現れることを確認する。

## 速度、透明度、腕の長さ

- キー速度は打鍵全体、マウス速度はマウス上での滞在と操作、移動速度はキーボードとマウス間の往復に適用する。表示値の初期値はすべて 100。マウス速度と移動速度は表示値を倍率に変換したうえで、別々に 2 倍を適用する。映像と音声は同じ実時間の指示列から再生時刻を得る。
- 旧「操作速度」の値は速度計算から外し、表示値が同じときは新規配置でも手入力でも同じ速度にする。旧版の音量と、倍率で保存された版の速度には読み込み互換を保つ。移動速度を 200 として保存したオブジェクトは、100 にすると前版の初期移動速度になる。
- キーボード本体・キーの面、輪郭を成す面取り、文字を別々に扱う。面を透過させると枠と文字は背面も描画する。カメラ描画では不透明面を先に送出し、半透明面を奥から重ねる。頂点色には乗算済みアルファを使う。
- 腕の長さは 1～200 の整数で、初期値の 100 を標準長とする。手首より手前のメッシュだけに適用し、関節の接続が滑らかになるよう手首付近で伸縮を補間する。

## ビルド

Delphi 37.0 / Win64。プロジェクトルートで `rsvars.bat` を呼び、MSBuild で Debug / Release の両方をビルドする。最後に Release を配置する。

```powershell
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_KeyMouse.dproj /t:Rebuild /p:Config=Debug /p:Platform=Win64'
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_KeyMouse.dproj /t:Rebuild /p:Config=Release /p:Platform=Win64'
```

## ビルド後イベントとプロジェクト登録

- 出力先は Debug / Release ともに `C:\ProgramData\aviutl2\Plugin\SYNC_KeyMouse\`。ビルド後イベントが DLL を AUF2 へコピーし、成功後に DLL を削除する。Release では RSM も削除する。
- DCU は `Win64\Debug\DCU` / `Win64\Release\DCU`。デバッガーホストは両構成とも `D:\aviutl2_v2.1.16\aviutl2.exe`。
- ユニット追加時は `.dpr` の `in`、`.dproj` の `DCCReference`、必要な検索パスを更新する。外部更新中に IDE で開いていた場合はプロジェクトを開き直す。

## ソースと作業規則

- `Source/Common/KeyMouse_Keyboard.pas` はキー配列、`KeyMouse_Timeline.pas` は指示の解析と時刻評価、`KeyMouse_Audio.pas` は同じ動作時刻での効果音を担当する。
- `KeyMouse_Model.pas` と `KeyMouse_Mesh.pas` は機器の形状、`KeyMouse_Hands.pas` は左右の手の姿勢、`KeyMouse_Renderer.pas` は AviUtl2 への3D頂点送出を担当する。
- `Source/Plugin/Filter` はオブジェクト・項目の登録とコールバック、`Source/Lib` は SDK と共通登録処理を置く。
- ユニット先頭に責務を記載する。公開処理には入出力・重要な副作用を書き、必要に応じて値の単位と所有権を明記する。約1,500行を目安に責務で分割し、UI・描画・データ処理を分ける。
- 日本語を含む Delphi ソース・Windows PowerShell 用スクリプトは UTF-8 BOM と CRLF を使用する。SDK の型順序・サイズ・配置は公式定義と照合する。ホスト所有ポインターはコールバック内だけで参照し、Delphi 例外を DLL 境界で処理する。

## 検査

- 通常のビルドと検査はコマンドラインで行う。本番 AUF2 のエクスポートとコールバックを使い、IDE・実機のアプリ操作による検査は区別する。
- `Tests/KeyMouse_Smoke.dpr` で登録、操作・音声のシーク再現性、照明、画面開閉、標準描画・カメラ向けの送出を検査する。第2引数に出力ディレクトリを指定すると、5秒・30fps のプレビューソースを、デスクトップ、ノート、自動入力、背面の透明表示を出力する。第3引数に `auto` または `behind` を指定すると対象のプレビューだけを出力する。映像は 900×480 の RGB24、音声は 48kHz の float32 PCM・モノラル。
- `Win64/BuildLogs` にビルド記録、`Win64/Verification` に検査記録とプレビューを置く。

```powershell
New-Item -ItemType Directory -Path Win64\Verification -Force | Out-Null
Push-Location Tests
try {
  cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && dcc64 -B -Q -E..\Win64\Verification -NU..\Win64\Verification KeyMouse_Smoke.dpr'
} finally {
  Pop-Location
}
& .\Win64\Verification\KeyMouse_Smoke.exe 'C:\ProgramData\aviutl2\Plugin\SYNC_KeyMouse\SYNC_KeyMouse.auf2'
```

## Setup

`Setup` は SYNC_KeyMouse の配布用。v1.0.0 の ZIP とカタログを GitHub リリースへ添付する。配布物の作成方法は `Setup/README.md` を参照する。

