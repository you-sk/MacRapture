# 検証結果

実施日: 2026-11-03（日本時間）

## 環境

- Apple Silicon / arm64、実行ホスト macOS 27.0.1（26A434）
- Xcode 27.2（27B52）、Swift 6.4.2、macOS SDK 27.2
- アプリのDeployment Target: macOS 14.0、Swift 5言語モード
- 外部ライブラリ・追加ツールのインストールなし
- ローカル実行用アドホック署名。配布・公証は対象外

## ビルド

- 画面取得・範囲指定段階: Debug BUILD SUCCEEDED
- 独立画像ウィンドウ段階: Debug BUILD SUCCEEDED
- 右クリック・コピー・保存段階: Debug BUILD SUCCEEDED
- Dock導線・複数画面共有選択段階: Debug BUILD SUCCEEDED
- 最終単体テスト時のDebugビルド・署名: 成功
- 最終アプリのReleaseビルド・署名: BUILD SUCCEEDED

最初のビルドではエントリーポイントのMainActor分離を修正しました。テスト初回にはDebugのENABLE_TESTABILITYを追加しました。サンドボックス内ではtestmanagerd接続が拒否されたため、許可された昇格実行でXCTestを実施しました。

## 単体テスト

`xcodebuild -project MacRapture.xcodeproj -scheme MacRapture -configuration Debug -derivedDataPath .build -destination 'platform=macOS,arch=arm64' -maximum-test-execution-time-allowance 60 test`

**TEST SUCCEEDED — 15件実行、失敗0件。**

SelectionStateMachineTests（6件）:

- 四方向のドラッグ正規化
- 全未確定状態からのEscape相当キャンセル
- 移動閾値の境界
- ドラッグ中の最大移動量
- 2点クリックと移動プレビュー
- ゼロ面積・極小選択の拒否と状態リセット

CaptureGeometryTests（9件）:

- 巨大出力の安全な拒否
- 実際の合成画像の上下方向とクロップ位置
- 右クリックメニュー項目・キー・クリックした画像への対象固定
- 画面の隙間と交差しない画面の倍率除外
- ピクセル座標変換の端数処理
- 独立ウィンドウの維持と閉じたコントローラの解放（AppKitのautoreleasepool終了後）
- 負座標・倍率混在で画面をまたぐ実画像合成
- PNGと専用テスト用クリップボードの元解像度・PNG/TIFFデータ保持
- Retina倍率と負座標のポイント→ピクセル変換

色検証ではNSBitmapImageRep.colorAtの色空間ラベルが環境依存だったため、合成画像の明示的なRGBA/sRGBバイト値を比較しました。途中のテスト失敗でXcodeのシンボル解析が停止する事象もあり、対象を修正して全件再実行しました。ユーザーの一般クリップボードはテストで上書きしていません。

テスト結果:
`.build/Logs/Test/Test-MacRapture-2026.11.03_11-33-04-+0900.xcresult`

## 通常起動

ReleaseのMacRapture.appを通常起動し、画面収録権限がない状態で説明ダイアログと「システム設定を開く」「キャンセル」が表示されることをGUIで確認しました。権限の付与・変更は行っていません。

## 未検証・既知の制約

実画面の取得、選択中の見た目・マウス操作、ショートカットの実キー入力、他アプリへの貼り付け、保存パネルの実操作、権限付与後・権限取り消し後の再試行、Dock再クリックの3条件、実ディスプレイ構成変更、Spaces・フルスクリーン・ミラーリングは未検証です。macOS 14実機での実行も未検証です。

Dock再クリックは公開APIの通知に依存します。通知されない条件ではCommand+N・右クリックを使います。倍率が異なる画面の合成では交差画面の最大倍率に統一して低倍率部分を補間します。画面間の隙間は黒、画面の取得は順次のため撮影時刻に微小差があり、出力は最大1億ピクセルです。

具体的な実機手順はREADME.mdの「手動検証」に記載しています。

## 自動タブ化の修正（2026-11-03）

macOSの「書類を開くときはタブで開く」設定による自動タブ化を防ぐため、起動時に `NSWindow.allowsAutomaticWindowTabbing = false` を設定し、画像ウィンドウと選択ウィンドウに `.disallowed` を設定しました。独立ウィンドウのテストにタブ化禁止・タブグループ不在の検証を追加し、15件すべて成功しました。

最新結果: `.build/Logs/Test/Test-MacRapture-2026.11.03_13-11-05-+0900.xcresult`

仕様書の機能区分（起動と権限、範囲選択、静止画と座標変換、独立画像ウィンドウ、右クリック、コピーと保存、ショートカット、Dock再オープン、エラー時の選択終了）にはすべて実装があります。ただし、実装済みは全条件の実機検証済みを意味しません。特にDockの通知条件、権限付与後のキャプチャ、実キー入力と保存パネル、実ディスプレイ間の操作は引き続き手動確認が必要です。以前の完了報告では、自動タブ化の防止が漏れていました。

## 起動先混在の再発対応（2026-11-05）

権限の再登録後も案内が出るとの報告を受け、起動プロセスを調査。実際にはDebug/MacRapture.appが起動していた。Debug版を終了し、LaunchServicesから旧Debug版の登録を解除、Release版を登録して明示起動した。フォルダ直下のMacRapture.appリンクを開いた後も、Release版だけが起動していることを確認した。

今後の混在を防ぐため、Debug構成のBundle Identifierをlocal.MacRapture.Debugへ分離した。Release版は再ビルド・再署名しておらず、権限設定は変更していない。起動先の修正後にキャプチャ可能かはユーザー確認待ち。

## Dockアイコンの表示更新（2026-11-05）

Release版のInfo.plistのCFBundleIconFile/CFBundleIconName、AppIcon.icns、Assets.carの16〜1024pxのアイコンを確認。署名検証も成功した。一方、NSWorkspace.icon(forFile:)が汎用アプリ画像を返していた。

アプリバンドルの更新日時をtouchで更新し、LaunchServicesへRelease版を再登録したところ、同APIが採用したおにぎりアイコンを返すことを確認。続いてDockだけを再起動して表示を再読込した。MacRaptureは終了せず、再ビルド・再署名・権限変更は行っていない。Dock上の最終的な見え方はユーザー確認が必要。

## キャプチャ位置での表示と既存画像の維持（2026-11-05）

ユーザーの新しい指示に合わせて以下を変更した。

- CapturedImageに選択範囲のグローバルAppKit座標を保持し、画像部分をその位置に配置する。ウィンドウ中央配置と自動カスケードは無効化した。
- タイトルバーが画面外へ出る場合は必要な分だけ補正する。画面に収まらない画像は最も重なる画面の表示領域に合わせて縮小し、画像部分の左上を基準に配置する。元画像の解像度は維持する。
- ScreenCaptureKitの既存ウィンドウ除外を撤去し、既存キャプチャ画像も静止画と範囲選択に含める。オーバーレイは撮影後に生成するため取得画像に含まれない。
- IMPLEMENTATION.mdとREADME.mdを最新の指示に合わせて更新した。

DebugのXCTestは20件、失敗0件。5件の追加検証は、通常位置、負座標ディスプレイ、上端のタイトルバー補正、大きすぎる画像、実際に表示したNSWindowの画像位置を対象とする。既存の合成画像テストでも元の選択範囲の保持を確認した。

結果: `.build/Logs/Test/Test-MacRapture-2026.11.05_15-19-43-+0900.xcresult`

Release BUILD SUCCEEDED、署名検証成功。起動中の画像保持を優先して自動再起動は行っていない。再起動後、中央以外の位置でのキャプチャと、既存画像を表示したまま新規キャプチャして画像が消えずに選択できることを実機確認する。複数画面をまたぐ場合などの画面への収まり方も実機未検証。
