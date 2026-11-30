# 取り込みの録画の見本

画面の取り込み (ScreenCaptureKit) の代わりに、チャットの画面を録画した動画を、取り込みの後段 (`Poppo/ScreenCapture/ScreenCaptureController.swift` の映像の間引き・画素の比較・キーボードの判定・`Poppo/ChatReading/` の読み取りと発言の抜き出し) に流し、翻訳に回る文言を確かめるための見本の置き場。simulator では取り込みが始まらないため (AGENTS.md「simulator で確かめられないこと」)、取り込みの代わりに録画を流す。

`PoppoTests/CaptureVideoReplayTests.swift` が、ここの録画を `replayCaptureVideo(videoFileURL:latestReadingFileURL:)` (`Poppo/Debug/DebugCaptureVideoReplay.swift`) で流し、次の 2 つを `make test` (PR の CI) で確かめる。

- 画面の正解の発言 (`Poppo/Debug/DebugChatScreen.swift` の `debugChatScreenMessages`) が、すべて翻訳に渡されること
- 翻訳に渡された原文に、Poppo のキーボードに出ていた文 (訳文・返信案の文・返信案の意味) が入らないこと

文字の読み取りは本物の Vision を使い、翻訳と返信案は偽物 (画面の正解の訳と返信案を返す) にする。同じ確かめを、開発者メニューの「録画を取り込みの代わりに流す」で、写真に入れた録画にもできる。

この README はテストのバンドルに入れない (`Poppo.xcodeproj/project.pbxproj` の PoppoTests の同期フォルダの除外)。テストのバンドルではディレクトリが無くなり、入れると `ChatScreenSamples/README.md` と同じ場所に同じ名前で並んで、ビルドが「Multiple commands produce '.../PoppoTests.xctest/README.md'」で失敗するため (CI の実測: https://github.com/bannzai/poppo/actions/runs/46358047588 )。

## 記録

録画ごとの記録は `capture-video-samples.json` に置く (項目の意味は `PoppoTests/CaptureVideoReplayTests.swift` の `CaptureVideoSample`)。`messages` は画面に映っている発言で、`debugChatScreenMessages` と同じ内容にする。テスト (`captureVideoSampleRecordMatchesDevChatScreenMessages`) が一致を確かめ、画面の発言を変えると落ちて、録り直しが要ることを知らせる。

## 録り方

1. `.github/workflows/simulator-session.yml` で simtunnel のセッションを起動し、このリポジトリのアプリ (DEBUG ビルド) を入れる
2. 設定の「一般 › キーボード › キーボード」で Poppo のキーボードを足す
3. アプリの開発者メニュー (右上の虫のボタン) の「開発用のチャットの画面を開く」を開き、右上の「保存」を押す (キーボードに、この会話の訳と返信案を出すため)
4. `simtunnel record <session> --mp4 --out capture-video-dev-chat-with-keyboard.mp4` で録画を始める
5. キーボード無しで 3 秒ほど映した後、入力欄をタップしてキーボードを Poppo に切り替え、そのまま 5 秒ほど映して録画を止める

キーボード無しの映像を前に置くのは、controller がキーボードの出ていない画面を読んで、読み取り結果を作り直す流れも通すため。キーボードの出ている映像だけの録画では、キーボードの判定で読み取りが毎回止まり、発言が翻訳に渡らない。

`simtunnel record --mp4` は simulator の画面の JPEG を並べて mp4 にするため、実機の取り込みの映像と、画質・解像度・映像の間隔が違う。controller は前に画像にしてから 2 秒経つまで映像を見送るため、録画の映像の時刻 (`ffprobe` で確かめる) が実際の時間とずれていると、読む映像の数が実機と変わる。
