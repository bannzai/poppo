# 取り込みの録画の見本

画面の取り込み (ScreenCaptureKit) の代わりに、チャットの画面を録画した動画を、取り込みの後段 (`Poppo/ScreenCapture/ScreenCaptureController.swift` の映像の間引き・画素の比較・キーボードの判定・`Poppo/ChatReading/` の読み取りと発言の抜き出し) に流し、翻訳に回る文言を確かめるための見本の置き場。simulator では取り込みが始まらないため (AGENTS.md「simulator で確かめられないこと」)、取り込みの代わりに録画を流す。

`PoppoTests/CaptureVideoReplayTests.swift` が、ここの録画を `replayCaptureVideo(videoFileURL:latestReadingFileURL:keyboardVisibilityEvents:startedAt:readingHistoryDirectoryURL:)` (`Poppo/Debug/DebugCaptureVideoReplay.swift`) で流し、`make test` (`ci.yml` の `build-and-test`。マージの前の手動起動で流れる) で確かめる。開発用のチャットの画面を録った録画 (`capture-video-dev-chat-with-keyboard.mp4`) では、次の 2 つを確かめる。チャットをスクロールする録画で確かめることは、下の「チャットをスクロールする録画」に書く。キーボードを出し入れした録画で確かめることは、下の「キーボードを出し入れした録画」に書く。

- 画面の正解の発言 (`Poppo/Debug/DebugChatScreen.swift` の `debugChatScreenMessages`) が、すべて翻訳に渡されること
- 翻訳に渡された原文に、Poppo のキーボードに出ていた文 (訳文・返信案の文・返信案の意味) が入らないこと

文字の読み取りは本物の Vision を使い、翻訳と返信案は偽物 (画面の正解の訳と返信案を返す) にする。同じ確かめを、開発者メニューの「録画を取り込みの代わりに流す」で、写真に入れた録画にもできる。

この README はテストのバンドルに入れない (`Poppo.xcodeproj/project.pbxproj` の PoppoTests の同期フォルダの除外)。テストのバンドルではディレクトリが無くなり、入れると `ChatScreenSamples/README.md` と同じ場所に同じ名前で並んで、ビルドが「Multiple commands produce '.../PoppoTests.xctest/README.md'」で失敗するため (CI の実測: https://github.com/bannzai/poppo/actions/runs/46358047588 )。

## 記録

録画ごとの記録は `capture-video-samples.json` に置く (項目の意味は `PoppoTests/CaptureVideoReplayTests.swift` の `CaptureVideoSample`)。開発用のチャットの画面の録画の `messages` は画面に映っている発言で、`debugChatScreenMessages` と同じ内容にする (チャットをスクロールする録画の書き方は「チャットをスクロールする録画 › 記録の書き方」)。テスト (`captureVideoSampleRecordsMatchDevChatScreenMessages`) が一致を確かめ、画面の発言を変えると落ちて、録り直しが要ることを知らせる。

## 録り方

1. `.github/workflows/simulator-session.yml` で simtunnel のセッションを起動し、このリポジトリのアプリ (DEBUG ビルド) を入れる
2. 設定の「一般 › キーボード › キーボード」で Poppo のキーボードを足す
3. アプリの開発者メニュー (右上の虫のボタン) の「開発用のチャットの画面を開く」を開き、右上の「保存」を押す (キーボードに、この会話の訳と返信案を出すため)
4. `simtunnel record <session> --mp4 --out capture-video-dev-chat-with-keyboard.mp4` で録画を始める
5. キーボード無しで 3 秒ほど映した後、入力欄をタップしてキーボードを Poppo に切り替え、そのまま 5 秒ほど映して録画を止める

キーボード無しの映像を前に置くのは、controller がキーボードの出ていない画面を読んで、読み取り結果を作り直す流れも通すため。キーボードの出ている映像だけの録画では、キーボードの判定で読み取りが毎回止まり、発言が翻訳に渡らない。

`simtunnel record --mp4` は simulator の画面の JPEG を並べて mp4 にするため、実機の取り込みの映像と、画質・解像度・映像の間隔が違う。controller は前に画像にしてから 2 秒経つまで映像を見送るため、録画の映像の時刻 (`ffprobe` で確かめる) が実際の時間とずれていると、読む映像の数が実機と変わる。

## キーボードを出し入れした録画

ファイル名が `capture-video-keyboard-` で始まる 5 本は、開発用のチャットの画面で Poppo のキーボードと標準のキーボードを出し入れした録画 ( https://github.com/bannzai/poppo/issues/94 )。録った時に本体アプリが受け取ったキーボードの出来事 (記録の `keyboardEvents`) と一緒に流し、どの映像を読み、どの映像を読まなかったかを `PoppoTests/KeyboardSignalReplayTests.swift` が確かめる。読んだ映像の時刻と翻訳に渡された原文は、テストが `[keyboard-signal-replay]` で始まる行で標準出力に出す。

| 録画 | 操作 | 確かめること |
| --- | --- | --- |
| `capture-video-keyboard-poppo-retranslate.mp4` | Poppo のキーボードを約 15 秒出したままにして、「Retranslate」で引っ込める | 出している間は 1 枚も読まない。引っ込んだ合図の後に届いた映像から読み直す。キーボードに映る訳文・返信案が翻訳に渡らない |
| `capture-video-keyboard-poppo-retranslate-still.mp4` | 上の録画を、キーボードが引っ込み切った所で切ったもの | 引っ込んだ合図の後に映像が届かなければ、読み直さない (出ている間に見送った映像を読まない) |
| `capture-video-keyboard-poppo-switch.mp4` | Poppo のキーボードを、地球儀のキーで標準のキーボードに切り替える | 切り替えた時に引っ込んだ合図が届き、すぐ後の映像から読み直す。引っ込んだ合図を除いて流すと、最後の出ている合図から 6 秒 (`keyboardShownSignalTimeout`) 経ってから読み直す |
| `capture-video-keyboard-poppo-drag.mp4` | Poppo のキーボードの一覧に指を付けたまま 8.8 秒動かし続ける | 動かしている間も出ている合図が 2 秒ごとに届き、読み取りが止まったままになる |
| `capture-video-keyboard-standard.mp4` | 標準のキーボードを出して、return のキーで引っ込める | Poppo の合図は届かず、読み取りが止まらない。標準のキーボードのキーの文字が翻訳に渡らない |

「出している間は読まない」は、Poppo のキーボードが映っている最初の映像 (記録の `poppoKeyboardFirstShownSeconds`。映像を目で見て決めた時刻) から、引っ込んだ合図までの間に読んだ映像が無いことで確かめる。始まりを映像から決めるのは、合図の時刻と録画の時刻の合わせ方 (下の節) のずれによらずに、キーボードが映った映像を読んでいないと言うため。CI の実測 ( https://github.com/bannzai/poppo/actions/runs/47765486455 ) では、出始めの前に最後に読んだ映像は、キーボードが映り始める 0.12〜0.35 秒前の、キーボードの無い映像だった。

### 録り方

1. `.github/workflows/simulator-session.yml` で simtunnel のセッションを起動し、設定で Poppo のキーボードを足し、開発用のチャットの画面を開いて「保存」を押す (上の「録り方」の 1〜3 と同じ)。WDA は「Simulator で描いた画面の録画」と同じく、アプリの idle を待たないセッションを使う
2. 録る操作で最初に出るキーボードをそろえる。入力欄を押して出るのは最後に使ったキーボードのため、Poppo のキーボードを録る前は、Poppo のキーボードに切り替えて「Retranslate」で引っ込めておく。標準のキーボードを録る前は、標準のキーボードに切り替えて return のキーで引っ込めておく
3. `simtunnel agentd <session> record/start '{"slot": 0}'` で録り始め、WDA で上の表の操作をして、`record/stop` で止め、`simtunnel record-download <session> <recordingId>` で取り出す。runner の Simulator の録画 (`simctl recordVideo`) は、画面が変わった時にだけ映像を書くため、画面が変わらない間は映像が無い (キーボードが出ている間と、引っ込めた後に入力欄にカーソルが残っている間は、カーソルの点滅で約 0.5 秒ごとに映像がある)
4. 開発者メニューの「キーボードの出来事の控えを開く」(`Poppo/Debug/DebugKeyboardSignalLog.swift`) の文を写す。1 行が、本体アプリが受け取った出来事の名前と時刻 (1970-01-01 からの秒)。Poppo のキーボードの合図 (`appeared`・`shown`・`disappeared`) と、本体アプリが UIKit から受け取ったキーボードの知らせ (`host-keyboard-will-show` 等) が並ぶ。開発者メニューを開いた時から控えるため、録る前に開発者メニューを 1 回開いておく
5. 取り出した動画 (可変の fps) を、映像の間隔が 0.1 秒以上になるよう間引いて圧縮する (映像の無い間は無いまま残す): `ffmpeg -i <取り出した動画> -vf "select='isnan(prev_selected_t)+gte(t-prev_selected_t\,0.1)'" -fps_mode vfr -c:v libx264 -crf 28 -pix_fmt yuv420p -an <録画>`
6. 控えの時刻から、下の「録画の時刻と控えの時刻の合わせ方」の差を引いて録画の中の時刻にし、録画の長さに入るものを記録の `keyboardEvents` に書く。切った録画 (`capture-video-keyboard-poppo-retranslate-still.mp4`) の記録には、切る前の録画の出来事をそのまま書き、録画の長さより後の `disappeared` も残す (引っ込んだ合図の後に映像が届かない場合を確かめる録画のため)

### 録画の時刻と控えの時刻の合わせ方

録画の先頭の時刻は、録画にも控えにも残らない。そのため、録画に映る動きと、その動きを起こした本体アプリの知らせを 1 組選び、控えの時刻と映像の時刻の差を求める。Poppo のキーボードの合図は合わせるのに使わない (合図で合わせると、合図と映像の前後を確かめられないため)。

- キーボードを引っ込めた録画: 画面の下 6 割が変わり始めた映像 (引っ込み始め) の時刻を、`host-keyboard-will-hide` の時刻に合わせる
- 標準のキーボードへ切り替えた録画: キーボードが入れ替わった映像の時刻を、切り替えた時の `host-keyboard-will-show` の時刻に合わせる

| 録画 | 合わせた映像の時刻 (秒) | 合わせた知らせ | 差 (控えの時刻 − 録画の時刻) |
| --- | --- | --- | --- |
| `capture-video-keyboard-poppo-retranslate.mp4` (切った録画も同じ) | 19.272 | `host-keyboard-will-hide` 1796624008.402 | 1796623989.130 |
| `capture-video-keyboard-poppo-switch.mp4` | 10.207 | 2 回目の `host-keyboard-will-show` 1796623533.681 | 1796623523.474 |
| `capture-video-keyboard-poppo-drag.mp4` | 20.875 | `host-keyboard-will-hide` 1796624129.242 | 1796624108.367 |
| `capture-video-keyboard-standard.mp4` | 11.872 | `host-keyboard-will-hide` 1796623770.226 | 1796623758.354 |

合わせた時刻のずれの見当は 0.4 秒以内。出し始めの知らせ (`host-keyboard-will-show`) で合わせた時との差が、4 本で 0.13〜0.37 秒だった (出し始めの知らせから、キーボードが映像で動き始めるまでが 0.13〜0.37 秒。どちらの知らせが映像の動きに近いかは確かめていない)。この合わせ方では、Poppo のキーボードの出た合図 (`appeared`) は、キーボードが映像で動き始める 0.02〜0.15 秒前に届いている。

### 録った時に分かったこと (2026-12-07、iPhone 17 / iOS 27.2 の simulator)

- simulator でも、キーボード拡張の合図は本体アプリに届く。出ている合図 (`shown`) は 2 秒ごとに届き、一覧に指を付けて動かしている間も途切れなかった
- 地球儀のキーで標準のキーボードへ切り替えると、引っ込んだ合図 (`disappeared`) が 0.13 秒後に届く。出ている合図が途絶えて 6 秒待つ流れにはならない
- 「Retranslate」で引っ込めると、引っ込んだ合図は、引っ込み始めの知らせの約 0.5 秒後に届く。入力欄にカーソルが残り、点滅で映像が届き続ける
- 録り始めの時点でキーボードが画面に出ていないのに、出た合図と出ている合図が届いていた録画がある (`capture-video-keyboard-poppo-drag.mp4` の 0.959 秒と 2.961 秒の `shown`。その前の `appeared` は録画の先頭より前)。記録には受け取ったとおりに残してある ( https://github.com/bannzai/poppo/issues/118 )

- Poppo のキーボードを出すと、入力欄のすぐ上に iOS の「AutoFill」のボタンが出る。引っ込めた直後と、標準のキーボードへ切り替えた直後の映像にも映るが、入力欄のすぐ上の一番下の行の「AutoFill」は発言から除くため、翻訳に渡らない ( https://github.com/bannzai/poppo/issues/117 )
- 標準のキーボードのキーの文字は、標準のキーボードが出ている映像を読んでも翻訳に渡らなかった

### 実機の取り込みとの違い (確かめていないこと)

- 録画は本体アプリが前面にいる画面で、合図も本体アプリが前面にいる間に受け取ったもの。取り込みで読む使い方では本体アプリは背面にいる。背面にいる本体アプリに合図が届くかは、simulator では確かめていない
- 画面が変わらない間に映像が届かないのは `simctl recordVideo` の動きで、実機の取り込み (ScreenCaptureKit) が、画面が変わらない間に映像を届けるかは確かめていない
- 引っ込んだ合図が届かない場合 (キーボード拡張が止められた等) は simulator で起こせなかった。テストは、録った合図から引っ込んだ合図だけを除いて流している

## 試すケース

ファイル名が `capture-video-scroll-` か `capture-video-case-` で始まる録画は、作った会話をチャットアプリの画面に似せて描き、動き (スクロール・新しい発言・知らせ) を付けた動画 ( https://github.com/bannzai/poppo/issues/105 )。会話も名前も作ったもので、実在の人・実在の会話ではない。止まった 1 枚の画面のケースも、取り込みと同じ経路で流すため 1 枚だけの動画にしてある。

どのケースを作るかは `documents/design/chat-scroll-video-samples/render.py` の `CASES` が正で、軸は次のとおり。

| 軸 | ケース (ファイル名の `<形>` は `thread-dark`: Discord 風・`thread-light`: Slack 風・`bubble-green`: LINE 風) |
| --- | --- |
| スクロールと新しい発言 | `scroll-<形>-<言語>` (形 3 つ × 英語・日本語・スペイン語・フランス語)。12.3 秒: 一番下 → 会話の先頭までスクロール → 一番下へ戻る → 新しい発言が足される |
| 発言の間の要素 | `case-rich-<形>-<言語>`: 参加・取り消しの知らせ、未読の区切り、引用、リンクの見出し、編集済みの印、絵文字だけの発言、長い発言 |
| グループの吹き出し | `case-group-bubble-group-<言語>`: 相手の吹き出しの上に名前が出る |
| 大きな文字 | `case-large-text-<形>-english`: 発言の並ぶ範囲を 1.35 倍 |
| 入力欄の文 | `case-draft-<形>-english`: 書きかけの文。`case-inserted-reply-bubble-green-japanese`: 返信案をタップして入れた直後 |
| 通知のバナー | `case-banner-thread-light-english`: 別のチャットの通知が上に出ている |
| チャットでない画面 | `case-chat-list-english` (トークの一覧)・`case-home-english` (ホーム画面)。翻訳に渡すものは無いのが正解 |
| キーボード | `case-keyboard-scroll-<形>-english` と `bubble-green` の日本語: キーボードを出して発言の並ぶ範囲が狭い画面でスクロールする |
| 続けて届く発言 | `case-burst-<形>-english`: 2 秒の間に 3 つの発言が届き、入力中の知らせが出る |
| 上へ戻っている間の新しい発言 | `case-pill-<形>-english`: 新しい発言の知らせが出て、その後に下へスクロールする |
| 止まった画面の端で切れる発言 | `case-midway-<形>-english`: 何行にも折り返す発言が、止まった画面の上端と下端で切れる |

`PoppoTests/ChatReadingCaseTests.swift` の 2 つのテストが、ケースごとに確かめる。

- `chatReadingCaseVideoPassesShownMessagesToTranslation`: 録画を `replayCaptureVideo(videoFileURL:latestReadingFileURL:keyboardVisibilityEvents:startedAt:readingHistoryDirectoryURL:)` で流し (文字の読み取りは本物の Vision)、読み取りごとに、翻訳に渡された原文をその映像の正解と比べる
- `chatReadingCaseIdealLinesPassShownMessages`: 読む時刻の見当の映像ごとに、文字の行の正解 (`idealLines`。文字の読み取りが正しく読めた時に返す行) を `extractMessages(lines:)` に渡し、同じように比べる。本物の Vision で外れたケースがこちらでも外れるなら、外れの原因は発言の抜き出しの決まりにある (この画面の配置では、文字の読み取りの精度によらず外れる。本物のアプリの配置で同じに外れるかは確かめていない)。こちらで合って Vision で外れるなら、原因は文字の読み取り (実機の Vision で変わり得る) にある

### 作り方と録り直し

`python3 documents/design/chat-scroll-video-samples/render.py [ケースの名前の一部 ...]` で、録画と `capture-video-samples.json` の記録を作り直す (引数を省くと全部。前提: macOS の Google Chrome と ffmpeg。同じ HTML からは同じ名前のファイルを上書きするため、何度実行してもよい。`CASES` から消したケースの記録と録画は、引数を省いた時に消える)。会話は `documents/design/chat-scroll-video-samples/conversations.js` と `case-conversations.js`、画面の形はそのディレクトリの HTML にある。

`render.py` は、HTML を headless の Chrome で描いた絵 (上のバーと入力欄 (とキーボード) の絵と、発言の並ぶ範囲の中身を縦に全部描いた絵と、知らせの絵) を、ffmpeg で時刻ごとに位置を変えて切り出して重ね、mp4 にする。動きの時刻は `render.py` の `motion_plan` が正。controller は前に絵を読んでから 2 秒経った後に届いた映像を読むため、どの動きも、止まった位置が少なくとも 1 回読まれ、2 秒・4 秒のどれかがスクロールの途中か知らせの出ている間になるようにしてある。

正解の記録は、HTML の発言・発言でない文・文字の行の位置から `render.py` が作る (人が画像を見て書くのではない)。`knownIssues` と `knownIssuesWithIdealLines` だけは人が書き、作り直しても前の値を残す。

### Simulator で描いた画面の録画

ファイル名が `capture-video-sim-scroll-<画面の形>-english.mp4` の 2 本は、HTML ではなく iOS の Simulator が描いた画面 (iOS の文字の形・大きさ) で同じ確かめをするための録画 ( https://github.com/bannzai/poppo/issues/107 )。記録に `checkpoints` があるため、上の 2 つのテストが試すケースと同じに比べる。`render.py` は作らず、全部を作り直す時も消さない。

画面は開発者メニューの「スクロールを録る画面を開く (全員の発言が左に並ぶ形)」「スクロールを録る画面を開く (吹き出しの形)」で開く (`Poppo/Debug/DebugChatScreen.swift` の `debugChatScrollThreadMessages`・`debugChatScrollBubbleMessages`)。記録の `messages` はこの 2 つと同じ発言にし (全員の発言が左に並ぶ形は、試すケースと同じに名前と時刻の見出し行を先頭に入れる)、テスト `simulatorScrollCaptureVideoSampleRecordMatchesScreenMessages` が一致を確かめる。発言の数は、一番上と一番下で止めた時にどの発言もどちらかで全体が映る数にしてある (`debugChatScrollThreadMessages` のコメント)。

録り方 (慣性で動いている間の映像を含めるため、runner の Simulator の録画 (`simctl recordVideo`) を使う。`simtunnel record` の MJPEG は、WDA で画面を動かしている間に 14 秒で 5 フレームしか届かず使えなかった。2026-12-05 の実測):

1. `.github/workflows/simulator-session.yml` で simtunnel のセッションを起動し、オンボーディングを飛ばして開発者メニューから上の画面を開く。オンボーディングと開発者メニューはアニメーションが続き、WDA の既定の設定ではアプリの idle を待つ操作が 60 秒止まって、セッションが WDA の無応答で終わる。先に `shouldWaitForQuiescence: false`・`waitForIdleTimeout: 0` の WDA のセッションを作って使う
2. `simtunnel agentd <session> record/start '{"slot": 0}'` で録り始め、WDA の swipe で、一番上で止まる → 1500ms で 150pt ゆっくり下へ動かす → 勢いを付けて下へ動かして止まる → 1500ms で 150pt ゆっくり上へ戻す → 勢いを付けて一番上へ戻して止まる、の順に動かす。`record/stop` で止め、`simtunnel record-download <session> <recordingId>` で手元に取り出す
3. 取り出した動画 (可変の fps) を ffmpeg で 10 fps (libx264、crf 28、yuv420p) にする
4. `checkpoints` は、映像 0.2 秒ごとを macOS の Vision で読んだ行から作る。発言の文が、上のナビゲーションバーと下の入力欄の段の間 (画像の高さの 0.135〜0.9) に映る行で全部そろう発言を全体が映る発言、一部だけが読める発言を一部だけが映る発言にする (動いている間のぶれで読めなかった発言は、全体が映っていても一部だけが映る発言になる)。`idealLines` は 2 秒ごとの映像に読んだ行を置き、正解の発言の文と食い違う読み違え (ぶれ・バーの下のぼけで読み違えた行) だけを、発言の文の同じ部分に直す

### 実機の取り込みの映像との違い

- 映像の間隔: 5 fps (0.2 秒ごと)。実機の取り込みの映像の間隔は確かめていない。controller が読むのは 2 秒ごとの映像なので、読む映像の時刻は変わらない
- 解像度: 1178×2556。iPhone 17 の画面 (1179×2556) から右端の 1px を落とした (H.264 の yuv420p は幅が偶数でないと書き出せないため)
- 画質: H.264 (crf 28) で圧縮してあり、文字の輪郭に圧縮のにじみがある。実機の取り込みの映像は圧縮されていない画素で届く
- 描き方: Chrome で描いた HTML で、本物のチャットアプリ・本物のキーボード・本物のホーム画面ではない。文字の形 (フォント)・余白・色は似せただけ
- スクロール: 位置を時刻の式で動かすだけで、慣性・はね返り・スクロールバーは無い

### 記録の書き方

- `messages`: 録画のどこかで一部でも映る発言。会話の順。書き方は `PoppoTests/ChatScreenSamples/README.md`「記録」と同じ (名前と時刻の見出し行は発言の先頭に残す。同じ人が続けて書いた発言は見出しが付かず、本文だけ)。引用・リンクの見出し・編集済みの印は発言の文に入れない
- `nonMessageTexts`: 録画のどこかで全体が映る、発言でない文 (日付や未読の区切り・既読・リアクション・返信の数・引用・リンクの見出し・編集済みの印・参加や取り消しの知らせ)。同じ文は 1 つにする
- `checkpoints`: 映像 1 枚ごとの `fullyShownMessageIndices` (全体が映り、知らせに覆われていない発言) と `partlyShownMessageIndices` (端で切れた・知らせに覆われた発言)。どちらも `messages` の添字。読む時刻の見当 (0 秒から 2 秒ごとと最後の映像) には `idealLines` (文字の行の正解) も書く。文字の行は、文字を直接持つ要素ごとに見た目の 1 行を 1 行にしたもの (見出しの名前と時刻は 1 行、吹き出しと横の時刻は別の行)
- `knownIssues` と `knownIssuesWithIdealLines`: 今の作りで正解と合わない内容 (本物の Vision の経路と、文字の行の正解の経路)。テストはその経路の比べた結果を既知の不一致として扱い、合うようになった時に失敗して消し忘れを知らせる

### 比べ方

読み取りごとに、翻訳に渡された原文 (`translateTexts` に渡された文) を、その映像の正解と比べて次の 5 つを数える。どれも、空白と改行を除き、大文字と小文字・アクセント記号・全角と半角の違いを無くした形で比べる (文字の読み取りが折り返し・空白を変え、アクセント記号を落とす (「Inès」を「Ines」) ことがあるため。発言の抜き出しの外れと分けて数える)。発言の全体が入っているかは、原文の行から発言でない文 (`nonMessageTexts`) を除いてから見る (編集済みの印や引用がつながって読まれても、発言が渡らなかったとは数えない。つながって読まれた行は「発言でない文が渡った」に数える)。

- 正解の発言が渡らなかった: 読んだ時に全体が映っていた発言のうち、全体が 1 つの原文に入らず、分かれて渡ってもいないもの。翻訳へ進まなかった読み取り (発言が無い・前と同じ) では、前に翻訳した時に全体が映っていなかった発言 (キーボードに出ていない発言) を数える
- 発言でない文が渡った: 渡された原文の行のうち、`nonMessageTexts` の文を含むものと、発言でない文を除いて 4 文字以上残りどの発言の一部でもないもの (キーボードのキー・入力欄の文・通知のバナー・トークの一覧の文・読み違えた行)。空白を含まない文 (Read・既読・Lu 等) は、行を空白で区切った語と一致した時だけ数える (「Read」が「bread」の一部に一致したものを数えないため)
- 画面の端で切れた・覆われた発言が渡った: 読んだ時に一部だけが映っていた発言のうち、全体は入らず、発言でない文を除いて 4 文字以上残る行が発言の一部になっているもの (時刻・数字の短い行が、たまたま発言の一部に一致したものを数えないため)。同じ原文に全体が入っている別の発言の一部でもある行は数えない (同じ人が同じ時刻に書いた 2 つの発言は見出し行が同じため)
- 1 つの発言が分かれて渡った: 読んだ時に全体が映っていた発言のうち、全体が 1 つの原文に入らず、その一部を含む原文をつなぐと全体になるもの
- 発言した人の違う発言が 1 つにつながって渡った: 渡された原文のうち、発言した人の違う 2 つ以上の発言の全体が入ったもの

文字の行の正解の経路は、読む時刻の見当の映像ごとに必ず抜き出しの結果を比べる (本物の Vision の経路と違い、前と同じ発言の時に翻訳へ進まない扱いを再現しない)。同じ止まった画面を 2 回読む時は 2 回とも比べるが、同じ文は 1 つにして数えるため、数の差はほぼ出ない。

翻訳に渡されるのは発言の文だけのため、発言者の取り違えは、見出し行 (名前と時刻) が発言の先頭に入っているかと、つながって渡った発言でだけ確かめる。吹き出しの画面の `isFromUser` の取り違えは確かめない。

`knownIssues` を書いたケースは、5 つのどれかが 0 でなければ通り、すべて 0 になると失敗する (`withKnownIssue` の `isIntermittent: false`)。合わない内容の種類や数が変わったことは確かめない (文字の読み取りの結果は simulator の Vision の版で変わり得て、数を固定すると直していない所でも落ちるため)。変わったかは、テストが標準出力に出すケースごとの結果 (`[reading-case]` で始まる行) を CI のログで見る。結果の表は `python3 documents/design/chat-scroll-video-samples/report.py <CI のログ>` で作る。
