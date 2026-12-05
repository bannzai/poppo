# 取り込みの録画の見本

画面の取り込み (ScreenCaptureKit) の代わりに、チャットの画面を録画した動画を、取り込みの後段 (`Poppo/ScreenCapture/ScreenCaptureController.swift` の映像の間引き・画素の比較・キーボードの判定・`Poppo/ChatReading/` の読み取りと発言の抜き出し) に流し、翻訳に回る文言を確かめるための見本の置き場。simulator では取り込みが始まらないため (AGENTS.md「simulator で確かめられないこと」)、取り込みの代わりに録画を流す。

`PoppoTests/CaptureVideoReplayTests.swift` が、ここの録画を `replayCaptureVideo(videoFileURL:latestReadingFileURL:)` (`Poppo/Debug/DebugCaptureVideoReplay.swift`) で流し、`make test` (PR の CI) で確かめる。開発用のチャットの画面を録った録画 (`capture-video-dev-chat-with-keyboard.mp4`) では、次の 2 つを確かめる。チャットをスクロールする録画で確かめることは、下の「チャットをスクロールする録画」に書く。

- 画面の正解の発言 (`Poppo/Debug/DebugChatScreen.swift` の `debugChatScreenMessages`) が、すべて翻訳に渡されること
- 翻訳に渡された原文に、Poppo のキーボードに出ていた文 (訳文・返信案の文・返信案の意味) が入らないこと

文字の読み取りは本物の Vision を使い、翻訳と返信案は偽物 (画面の正解の訳と返信案を返す) にする。同じ確かめを、開発者メニューの「録画を取り込みの代わりに流す」で、写真に入れた録画にもできる。

この README はテストのバンドルに入れない (`Poppo.xcodeproj/project.pbxproj` の PoppoTests の同期フォルダの除外)。テストのバンドルではディレクトリが無くなり、入れると `ChatScreenSamples/README.md` と同じ場所に同じ名前で並んで、ビルドが「Multiple commands produce '.../PoppoTests.xctest/README.md'」で失敗するため (CI の実測: https://github.com/bannzai/poppo/actions/runs/46358047588 )。

## 記録

録画ごとの記録は `capture-video-samples.json` に置く (項目の意味は `PoppoTests/CaptureVideoReplayTests.swift` の `CaptureVideoSample`)。開発用のチャットの画面の録画の `messages` は画面に映っている発言で、`debugChatScreenMessages` と同じ内容にする (チャットをスクロールする録画の書き方は「チャットをスクロールする録画 › 記録の書き方」)。テスト (`captureVideoSampleRecordMatchesDevChatScreenMessages`) が一致を確かめ、画面の発言を変えると落ちて、録り直しが要ることを知らせる。

## 録り方

1. `.github/workflows/simulator-session.yml` で simtunnel のセッションを起動し、このリポジトリのアプリ (DEBUG ビルド) を入れる
2. 設定の「一般 › キーボード › キーボード」で Poppo のキーボードを足す
3. アプリの開発者メニュー (右上の虫のボタン) の「開発用のチャットの画面を開く」を開き、右上の「保存」を押す (キーボードに、この会話の訳と返信案を出すため)
4. `simtunnel record <session> --mp4 --out capture-video-dev-chat-with-keyboard.mp4` で録画を始める
5. キーボード無しで 3 秒ほど映した後、入力欄をタップしてキーボードを Poppo に切り替え、そのまま 5 秒ほど映して録画を止める

キーボード無しの映像を前に置くのは、controller がキーボードの出ていない画面を読んで、読み取り結果を作り直す流れも通すため。キーボードの出ている映像だけの録画では、キーボードの判定で読み取りが毎回止まり、発言が翻訳に渡らない。

`simtunnel record --mp4` は simulator の画面の JPEG を並べて mp4 にするため、実機の取り込みの映像と、画質・解像度・映像の間隔が違う。controller は前に画像にしてから 2 秒経つまで映像を見送るため、録画の映像の時刻 (`ffprobe` で確かめる) が実際の時間とずれていると、読む映像の数が実機と変わる。

## チャットをスクロールする録画

ファイル名が `capture-video-scroll-<画面の形>-<言語>.mp4` の録画は、作った会話をチャットアプリの画面に似せて描き、スクロールと新しい発言の動きを付けた動画 ( https://github.com/bannzai/poppo/issues/105 )。画面の形は 3 つ (`thread-dark`: Discord 風の、全員の発言が左に並ぶ暗い画面、`thread-light`: Slack 風の、全員の発言が左に並ぶ明るい画面、`bubble-green`: LINE 風の、吹き出しが左右に並び、時刻と既読が付く画面) で、それぞれに英語・日本語・スペイン語・フランス語の会話がある。会話も名前も作ったもので、実在の人・実在の会話ではない。

`PoppoTests/CaptureVideoReplayTests.swift` の `scrollCaptureVideoPassesShownMessagesToTranslation` が、録画ごとに `replayCaptureVideo(videoFileURL:latestReadingFileURL:)` で流し、翻訳に渡された原文を記録の正解と比べる。

### 作り方と録り直し

`python3 documents/design/chat-scroll-video-samples/render.py` で、12 本の録画と `capture-video-samples.json` の記録をまとめて作り直す (前提: macOS の Google Chrome と ffmpeg。同じ HTML からは同じ名前のファイルを上書きするため、何度実行してもよい)。会話は `documents/design/chat-scroll-video-samples/conversations.js`、画面の形はそのディレクトリの HTML にある。

`render.py` は、HTML を headless の Chrome で描いた絵 (上のバーと入力欄の絵と、発言の並ぶ範囲の中身を縦に全部描いた絵) を、ffmpeg で時刻ごとに位置を変えて切り出して重ね、mp4 にする。録画の中の動き (12.3 秒):

1. 0〜3.5 秒: 一番下を映して止まる
2. 3.5〜4.5 秒: 会話の先頭まで上へスクロールして止まる
3. 7.5〜8.5 秒: 一番下へ戻る
4. 9.5 秒: 新しい発言が下に足されて、発言の並びが上へずれ、終わりまで止まる

controller は前に絵を読んでから 2 秒経った後に届いた映像を読むため、0・2・4・6・8・10・12 秒の映像を読む。止まっている間を 2.5 秒以上にして、どの止まった位置も少なくとも 1 回読まれるようにし、4 秒と 8 秒をスクロールの途中にして、画面の端で発言が切れた映像も読まれるようにしてある。

正解の記録は、HTML の発言と発言でない文の位置から `render.py` が作る (人が画像を見て書くのではない)。`knownIssues` だけは人が書き、作り直しても前の値を残す。

### Simulator で描いた画面の録画

ファイル名が `capture-video-scroll-sim-<画面の形>-english.mp4` の 2 本は、HTML ではなく iOS の Simulator が描いた画面 (iOS の文字の形・大きさ) で同じ確かめをするための録画 ( https://github.com/bannzai/poppo/issues/107 )。画面は開発者メニューの「スクロールを録る画面を開く (全員の発言が左に並ぶ形)」「スクロールを録る画面を開く (吹き出しの形)」で開く (`Poppo/Debug/DebugChatScreen.swift` の `debugChatScrollThreadMessages`・`debugChatScrollBubbleMessages`)。記録の `messages` はこの 2 つと同じ内容にし、テスト (`simulatorScrollCaptureVideoSampleRecordMatchesScreenMessages`) が一致を確かめる。

`simtunnel record` の MJPEG は、WDA で画面を動かしている間に 14 秒で 5 フレームしか届かず途中で切れたため (2026-12-05 の実測)、動画は止めた画面のスクリーンショットから作る:

1. `.github/workflows/simulator-session.yml` で simtunnel のセッションを起動し、オンボーディングを飛ばして開発者メニューから上の画面を開く。オンボーディングと開発者メニューはアニメーションが続き、WDA の既定の設定ではアプリの idle を待つ操作が 60 秒止まって、セッションが WDA の無応答で終わる。先に `shouldWaitForQuiescence: false`・`waitForIdleTimeout: 0` の WDA のセッションを作って使う
2. 一番上で撮り、1500ms で 150pt ゆっくり下へ動かして (勢いで流れないように) 撮り、一番下へ動かして撮り、150pt 上へ戻して撮る
3. 撮った 4 枚を、0〜3.6 秒は一番上、3.6〜4.4 秒は下へ動かした位置、4.4〜7.6 秒は一番下、7.6〜8.4 秒は上へ戻した位置、8.4〜12.2 秒は一番上の順に 5 fps で並べ、ffmpeg (libx264、crf 28、yuv420p) で mp4 にする

発言の数は、一番上と一番下で止めた時にどの発言もどちらかで全体が映る数にしてある (`debugChatScrollThreadMessages` のコメント)。そのため `partlyShownMessages` は空にする。

### 実機の取り込みの映像との違い

HTML で描いた 12 本の値。Simulator で描いた 2 本は、解像度が 1206×2622 (iPhone 17 の Simulator の画面のまま)、描き方が iOS の文字と部品で、スクロールは止めた画面だけを並べている (上の「Simulator で描いた画面の録画」)。

- 映像の間隔: 5 fps (0.2 秒ごと)。実機の取り込みの映像の間隔は確かめていない。controller が読むのは 2 秒ごとの映像なので、読む映像の時刻は変わらない
- 解像度: 1178×2556。iPhone 17 の画面 (1179×2556) から右端の 1px を落とした (H.264 の yuv420p は幅が偶数でないと書き出せないため)
- 画質: H.264 (crf 28) で圧縮してあり、文字の輪郭に圧縮のにじみがある。実機の取り込みの映像は圧縮されていない画素で届く
- 描き方: Chrome で描いた HTML で、本物のチャットアプリの画面ではない。文字の形 (フォント)・余白・色は似せただけ
- スクロール: 位置を時刻の式で動かすだけで、慣性・はね返り・スクロールバーは無い

1 本の大きさは約 160〜210 KB (2026-12-05 の作り直しの実測)。

### 記録の書き方

- `messages`: 画面が止まっている 3 つの位置 (一番下・会話の先頭・新しい発言が足された後の一番下) のどれかで、全体が発言の並ぶ範囲に映る発言。画面の上から下の順。書き方は `PoppoTests/ChatScreenSamples/README.md`「記録」と同じ (名前と時刻の見出し行は発言の先頭に残す。同じ人が続けて書いた発言は見出しが付かず、本文だけ)。Simulator で描いた 2 本は、止まる位置が一番上と一番下の 2 つで、`messages` は画面に出す発言の一覧と同じ本文だけにする (見出し行を含めない。上の「Simulator で描いた画面の録画」)
- `partlyShownMessages`: 録画のどこかで映るが、止まっている間に全体が映ることの無い発言 (画面の上端・下端で切れたままの発言)
- `nonMessageTexts`: 止まっている間に全体が映る、発言でない文 (日付の区切り・既読・リアクション・返信の数)。同じ文は 1 つにする
- `knownIssues`: 今の作りで正解と合わない内容。テストはこの録画の比べた結果を既知の不一致として扱い、合うようになった時に失敗して消し忘れを知らせる

### 比べ方

テストは、翻訳に渡された原文 (`translateTexts` に渡された文。読み取りごとの発言の文) を集め、次の 5 つを数える。どれも、空白と改行を除き、大文字と小文字・アクセント記号・全角と半角の違いを無くした形で比べる (文字の読み取りが折り返し・空白を変え、アクセント記号を落とす (「Inès」を「Ines」) ことがあるため。発言の抜き出しの外れと分けて数える)。

- 正解の発言が渡らなかった: `messages` の文のうち、渡されたどの原文にも全体が含まれないもの
- 発言でない文が渡った: 渡された原文の行のうち、`nonMessageTexts` の文を含むもの。空白を含まない文 (Read・既読・Lu 等) は、行を空白で区切った語と一致した時だけ数える (「Read」が「bread」の一部に一致したものを数えないため)。空白を含む文 (「3 replies」等) は行の一部に含まれれば数える
- 画面の端で切れた発言が渡った: ある読み取りで、発言 (`messages` と `partlyShownMessages`) の一部だけが渡り、その読み取りの原文をつないでも全体にならなかったもの。発言の一部とみなすのは、発言でない文を除いて 4 文字以上残る行だけ (時刻・数字の短い行が、たまたま発言の一部に一致したものを数えないため)。同じ原文に全体が入っている別の発言の一部でもある行は数えない (同じ人が同じ時刻に書いた 2 つの発言は見出し行が同じため)。スクロールの途中で読んだ映像の、端で切れた発言はここに入る
- 1 つの発言が分かれて渡った: ある読み取りで、発言の全体が 1 つの原文に入らず、複数の原文に分かれて渡ったもの (分かれた原文をつなぐと全体になる)
- 発言した人の違う発言が 1 つにつながって渡った: 渡された原文のうち、発言した人の違う 2 つ以上の発言の全体が入ったもの

翻訳に渡されるのは発言の文だけのため、発言者の取り違えは、見出し行 (名前と時刻) が発言の先頭に入っているかと、つながって渡った発言でだけ確かめる。Simulator で描いた全員の発言が左に並ぶ形の録画は、記録に見出し行を含めないため、見出し行が発言の先頭に入っているかは確かめず、つながって渡った発言 (`speakerName` の違う 2 つの発言の全体が 1 つの原文に入ったもの) でだけ確かめる。吹き出しの画面の `isFromUser` の取り違えは、このテストでは確かめない。

`knownIssues` を書いた録画は、5 つのどれかが 0 でなければ通り、すべて 0 になると失敗する (`withKnownIssue` の `isIntermittent: false`)。合わない内容の種類や数が変わったことは確かめない (文字の読み取りの結果は simulator の Vision の版で変わり得て、数を固定すると直していない所でも落ちるため)。変わったかは、テストが標準出力に出す録画ごとの結果 (`[scroll-capture-video]` で始まる行) を CI のログで見る。
