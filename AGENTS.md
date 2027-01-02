# Poppo

画面のチャットを読んで、翻訳と返信案をキーボードに出す iOS アプリ (iOS 27 以降)。

## 概要
@README.md

方向性 (仮説・判定基準・必要な機能・決めたこと・用語) は `documents/DIRECTION.md`。issue を書く時と読む時は、プロダクト固有の言葉の意味を同文書の「用語」で確かめる。

## Xcode プロジェクト構成の変更

- `Poppo.xcodeproj` をプロジェクト構成の唯一の正とする。XcodeGen と `project.yml` は使わず、`xcodegen generate` を実行しない (理由: [ADR 0001](documents/adr/0001-manage-xcode-project-directly.md)。機械検査: `~/.agents/skills/create-new-app/scripts/check-setup.sh` の `xcode-project-source` 項目)
- ソースのディレクトリ (`Poppo/`・`PoppoKeyboard/`・`PoppoTests/`・`Shared/`) は Xcode の同期フォルダで、ファイルを足す・消すだけでターゲットに反映される。`Shared/` は本体アプリとキーボード拡張の両方のターゲットに入るため、両方から使う型だけを置く。ターゲットに入れないファイル (拡張の Info.plist 等) は `Config/` に置く
- ターゲット、Build Settings、Build Phases、Scheme、Swift Package の変更は Xcode の GUI で行う。自動化が必要な場合は、プロジェクト構成を `Poppo.xcodeproj/project.pbxproj`、Scheme を `Poppo.xcodeproj/xcshareddata/xcschemes/*.xcscheme` で直接編集する
- 変更後は `git diff -- Poppo.xcodeproj` で意図した差分だけであることを確認し、ビルドとユニットテスト (`make build-ios`・`make build-ios-device`・`make test`) を、下記の「検証方法」の冒頭のとおりユーザー設定が決める場所で実行する

## 検証方法

ビルド・テスト・Simulator・ブラウザをどのマシンで動かすかは、このリポジトリでは決めず、ユーザー設定 (`~/.claude/CLAUDE.md` と、verify skill `~/.claude/skills/verify/SKILL.md` の「実行場所の判定」、ios-simulator skill `~/.claude/skills/ios-simulator/SKILL.md` の Phase 1) に従う。下は、このリポジトリに固有の入口だけを書く。

| 確かめること | 経路 | 補足 |
| --- | --- | --- |
| ビルドとユニットテスト | CI (`.github/workflows/ci.yml` の `build-and-test`。`make build-ios`・`make build-ios-device`・`make test`)。PR の作業ブランチでは手で起動しない | macOS の runner を 5 分以上使うため、PR の push では動かさない。未リリース (GitHub Release が 1 件も無い) の間は、マージの後の main への push の `ci` が流す。マージの検査 (`auto-merge-pr.sh`) が PR の最後の commit で起動する条件は、bannzai/castle の setup-ci skill の `references/ci-design.md` の 12 にある。途中の commit で確かめる時は、CI を起動せず、この節の冒頭のとおりユーザー設定が決める場所で流す。自分で `gh workflow run ci.yml --ref <ブランチ>` を実行してよいのは、verify skill「印 `# dispatch-before-merge` のある workflow は途中の commit で起動しない」の例外に当たる時だけ (前の run が終わる前に起動し直すと取り消され、macOS の runner が捨てられる run で埋まるため。起票元: https://github.com/bannzai/castle/issues/4869 )。runner は `xcode-27` (iOS 27 の SDK と simulator がある GitHub-hosted runner はこれだけ)。`make build-ios-device` は実機向けの SDK での署名なしのビルドで、simulator 向けビルドではコンパイルされないコード (ScreenCaptureKit を使う画面の取り込みの実体) のコンパイルを確かめる |
| 返信の文を作るサーバーの処理 (`server/`。Genkit の flow) の型検査とテスト | PR の CI (`.github/workflows/ci.yml` の `server-tests`。`npm run typecheck`・`npm test`) | 提供元の API は呼ばず、API キーも使わない。手元での流し方と起動の仕方は `server/README.md` |
| 本体アプリの画面と、キーボードの表示 | iOS Simulator。simtunnel (GitHub Actions の runner 上のリモート iOS Simulator) を使う時の caller workflow は `.github/workflows/simulator-session.yml` | キーボードに出す内容は、開発者メニューで保存した読み取り結果の見本で確かめる (`.claude/rules/debug-menu-for-verification.md`)。本物のキーボードの「返信を書く」を押してから返信案が出るまでは、開発者メニューの「キーボードの翻訳の通しを確かめる」で確かめる (作り物のチャットの画面を取り込みの代わりに流し、翻訳と返信案は決まった文を返す。本体アプリは前面のままで、背面で頼みが届くかは確かめられない。`Poppo/Debug/DebugKeyboardTranslationSession.swift`)。simulator の端末は iPhone Duo を使わない (Xcode 27.1 の既知の問題: 「Running and debugging most app extensions is unavailable in the iPhone Duo Simulator runtime.」) |
| 紹介ページ・利用規約・プライバシーポリシーの表示 | ブラウザ。webtunnel (GitHub Actions の runner 上の Chromium) を使う時の caller workflow は `.github/workflows/browser-session.yml` | webtunnel では `docs/` を静的サーバでそのまま配信して開く。今の `docs/` は Markdown だけで、公開時に GitHub Pages (Jekyll) が HTML にした後の表示はこの経路では確かめられない。今の構成では日本語が文字化けし、文の中身も読めない (実行した結果は表の下の webtunnel の項)。紹介ページ (`docs/index.html`) を作る時に、Jekyll でビルドした出力を配信するよう workflow を直す |
| 訳文を重ねた画像の見た目と、言語が混ざった画面の訳され方 (本物の翻訳で) | 仮想マシンでない Mac。`scripts/render-translation-overlay-with-mac-translation.sh <画面の画像> <simulator の UDID>` | 3 段に分ける: simulator で画像の文字を読み、本体アプリと同じ処理で言語の組と原文の言語を決めて、訳す文を書き出す → Mac の上の Translation で訳す (`scripts/translate-texts-on-mac.swift`) → simulator で訳文を画像に重ねて書き出す。Mac の翻訳のスクリプトは、コンパイルしてから流す: `swift <スクリプト>` でそのまま流すと、対応している言語は 21 で、入っている組は英語と日本語の間だけと返り、コンパイルした実行ファイルでは、対応している言語は 47 で、どの組も「入っている」と返った (2027-01-01 に macOS 27.0 で測った。本体アプリもコンパイルして作るため、コンパイルした方で確かめる)。測ったのは、システム設定 (一般 > 言語と地域 > 翻訳言語) で英語と日本語のデータを入れた後の Mac だけで、入れる前の Mac でコンパイルした実行ファイルが訳せるかは確かめていない。実機のスクリーンショットを使う時は、画像と出力をリポジトリ・issue・PR に入れない (置き場所は `./tmp` の下) |
| 取り込み → 読み取り → 翻訳 → 返信案 → キーボードへの表示の通し | 実機 (iOS 27)。「ユーザー作業の一覧」issue の「実機・実環境での確認」に書いて owner に頼む | 下の「simulator で確かめられないこと」のため。実機には TestFlight の内部テストで入れる。配るのは `gh workflow run ios-deploy.yml --ref main -f developer_menu=true` (`.github/workflows/ios-deploy.yml`。`developer_menu=true` で開発者メニューと診断の記録が入る)。2026-11-18 に最初のビルド (1.0.0 のビルド 1) を配り、owner を内部テスターのグループに入れてある。手順は `documents/ios-testflight-distribution.md` |
| TestFlight へ配るビルドのコンパイル (Release 構成。開発者メニューあり・なし) | CI (`.github/workflows/ci.yml` の `build-and-test` の Release 構成の 2 つの step)。PR の作業ブランチでは手で起動しない (いつ流れるかと、手で起動してよい例外は、上の「ビルドとユニットテスト」の行) | 配布の workflow は main で手動で起動した時にだけ動くため、Release 構成でだけ出るコンパイルエラーを、配布の workflow を起動しなくても見つけられるようにする。署名とアップロードはこの 2 つの step では確かめられない |

simtunnel と webtunnel は、リポジトリの Secrets の `TS_OIDC_CLIENT_ID` と `TS_OIDC_AUDIENCE` で tailnet に参加する (`gh secret list` で確かめる)。2026-11-17 に両方の caller workflow を初めて実行し、次を確かめた。

- simtunnel: iPhone 17 (iOS 27.2) の simulator でアプリが起動し、画面の撮影とタップができた ( https://github.com/bannzai/poppo/actions/runs/44035813671 )。試したのは https://github.com/bannzai/poppo/pull/11 のブランチ (`issue-3`) のアプリ。
- webtunnel: `docs/` の Markdown は変換されずに原文のまま表示され、日本語は文字化けした ( https://github.com/bannzai/poppo/actions/runs/44039659729 )。配信の対象外のファイル (`documents/design/` のモック等) は、runner 上の checkout を `file:///home/runner/work/poppo/poppo/<リポジトリ内のパス>` で開くと描画を確かめられた

### simulator で確かめられないこと

- 翻訳: Translation は simulator で訳さない (「It doesn't translate text in iOS or iPadOS simulators.」 https://developer.apple.com/documentation/translation/translating-text-within-your-app )。iOS 27.0 の simulator で測ると (2027-01-01)、`LanguageAvailability` は、どの言語の組も「対応していない」と返し (英語から日本語を含む)、`TranslationSession` の翻訳は `unsupportedLanguagePairing` で失敗した。訳文を重ねた画像は、翻訳だけを Mac の上で行う上の表の経路で確かめられる。「返信を書く」の翻訳 (発言の訳文) を本物の翻訳で確かめる経路は、まだ無い
- 返信案の生成: GitHub-hosted runner の simulator では Foundation Models が使えない見込み。Apple の DTS の回答 (2025-06、macOS 26 の時点) は「An iOS simulator uses the models on macOS 26, and yet, Apple Intelligence currently isn't available on macOS running on a VM」( https://developer.apple.com/forums/thread/790860 ) で、GitHub-hosted runner は仮想マシンである。この 2 つからの推測で、macOS 27 の runner での実測はしていない
- 画面の取り込み (ScreenCaptureKit): simulator では使えない。Xcode 27.1 の iOS Simulator の SDK には ScreenCaptureKit.framework が無く、simulator 向けビルドで `import ScreenCaptureKit` は「Unable to resolve module dependency: 'ScreenCaptureKit'」になる (CI の実測: https://github.com/bannzai/poppo/actions/runs/44024115556 )。取り込みの実体は `#if canImport(ScreenCaptureKit)` で実機向けだけにコンパイルし、simulator では始める操作にエラーを返す。Apple のサンプルも「This sample requires a device running iOS 27 or later.」と書いている ( https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-on-ios )

そのため、取り込み・翻訳・生成に依存しない部分 (読み取った文字から発言を抜き出す処理、読み取り結果の保存と読み出し、画面の表示) は、外から値を渡せる形にしてユニットテストと simulator で確かめる。

キーボードが映った画面の読み取りは、描いたチャットの画面と本物のキーボードの板を読み取りに通す通しの再現 (`PoppoTests/ClosedLoopKeyboardSessionTests.swift`) で確かめる。`make test` は 3 つの組だけを流す (画面を描いて文字を読むため、GitHub Actions の runner では 1 つの組に 40〜80 秒かかる)。読み取り・キーボードの表示・翻訳の頼みの扱いを変えた時は、仮想マシンでない Mac の simulator で、すべての組 (48) を `TEST_RUNNER_POPPO_CLOSED_LOOP_ALL_CASES=1` を付けた `xcodebuild test` で流す (出入りの合図で組を分けていた時の 81 の組は手元の Mac で 1550 秒。48 の組の時間は測っていない)。返信の文の言語を端末内のモデルで確かめるテスト (`PoppoTests/ReplyLanguageOnDeviceModelTests.swift`) は、同じ Mac で `TEST_RUNNER_POPPO_ON_DEVICE_MODEL_CHECK=1` を付けた時だけ動く。

文字の読み取り (Vision) は simulator で動く。`ci.yml` の `build-and-test` の `make test` で、`PoppoTests/ChatScreenSamples/` のチャットの画面の画像の見本を `recognizeTextLines(image:)` と `extractMessages(lines:)` に通している (CI の実測: https://github.com/bannzai/poppo/actions/runs/45577168564 )。実機の Vision と読み取りの結果が同じかは未確認。

### 実機の取り込みの記録を受け取る

開発者メニューのあるビルドでは、開発者メニューの「取り込みの記録を書き出す」で、1 回の取り込みの記録を 1 つの zip (`poppo-capture-<始めた時刻>.zip`。時刻は端末の時間帯の時刻と UTC との差) にして AirDrop などで Mac へ渡せる (`Poppo/Debug/DebugCaptureRecordingExport.swift`)。zip には相手の名前と発言・画面の画像・動画が入る。このリポジトリは public のため、zip と中のファイルはリポジトリ (テストの見本を含む)・issue・PR・コメントに入れない。置き場所はリポジトリの外か `./tmp` の下 (`~/.gitignore` で無視される) にする。

- 展開: `unzip <zip> -d ./tmp/device-captures/`。中身は `manifest.json` (ビルド・端末・OS・書いた一言)、`capture.mov` (取り込みの動画)、`reading-moments.json` (その取り込みの読み取った時点。読んだ時刻の古い順)、`screen-images/` (時点の画面の画像。ファイル名は時点の id)、`chats.json`、`screen-capture-diagnostics.json` (取り込みの診断の記録。端末は直近の 1 回の取り込みの分だけを持つため、書き出した取り込みがその回の時だけ入る)、`keyboard-visibility-diagnostics.json` (キーボードの出入りの合図の記録。取り込みごとに分けず、端末で数え続けた合計)、`latest-reading.json` (キーボードに渡した読み取り結果。取り込みを止めると消えるため、ふつうは入らない。読んだ時刻が書き出した取り込みの時点のどれかと同じ時だけ入る)。JSON は本体アプリが保存する形のままで、時刻は 2001-01-01 からの秒
- 動画を読み取りに流す: 仮想マシンでない Mac の simulator で、`TEST_RUNNER_POPPO_CAPTURE_EXPORT_VIDEO_FILE=<展開した capture.mov の絶対パス>` を付けて `-only-testing:PoppoTests/capturedExportVideoReplaysDevChatMessages` の `xcodebuild test` を流すと、動画を取り込みの代わりに controller へ流す (`replayCaptureVideo`)。このテストは開発用のチャットの画面の発言と比べるため、実機の動画では比べる部分が落ちる (流せたこと自体と、テストの出力の `CAPTURE_EXPORT_REPLAY` の行の読んだ回数は確かめられる)。実機の動画で読み取りを見る時は、`xcrun simctl addmedia <UDID> <capture.mov>` で simulator の写真に入れ、開発者メニューの「録画を取り込みの代わりに流す」で流す

### 手元の Mac で実行する時の入口

- `make` (既定 target の `ios`): simulator 向けにビルドし、sim-boot で起動したプロジェクト固有の simulator に入れて起動する
- `make install-device`: 実機向けにビルドして実機に入れる (`FASTLANE_TEAM_ID` か `DEVELOPMENT_TEAM=<Team ID>` が要る)。実機に入れる経路は TestFlight (上の表の実機の行) で、これは TestFlight へ配れない時だけ使う
- ビルドのログは `./tmp/build.log` に保存し、全文を warning / error で検査する

<!-- ai-review-config begin -->
<!--
このブロックは自動生成です。直接編集せず、テンプレートを更新してから再生成してください。
内容は AI コードレビュー時の挙動指示であり、コードベース自体への規約ではありません。
-->

## レビュー時の応答スタイル

- 応答は日本語で行う

## レビュー範囲外

以下は自動レビューで指摘しない (別の検出経路があるため):

- コンパイルエラー・型エラー (ローカル/CI のビルドで検出される)
- Lint/フォーマット違反 (リンター・フォーマッターで検出される)
<!-- ai-review-config end -->
