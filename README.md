# Poppo

画面のチャットを読んで、翻訳と返信案をキーボードに出す iOS アプリ (iOS 27 以降)。

## 何をするアプリか

外国語のチャット (Slack・Discord など) を読み書きする時の、翻訳アプリとの間のコピーと貼り付けの往復を無くす。

まだ作り始めたところで、下の 2 つの使い方はどちらも通して実装してあるが、実機での確認はこれから。「取り込みで読む」の手順 3 (キーボードで頼まれた時に、背面にいる本体アプリが取り込んだ画面から文字を読んで翻訳と返信案を作る) が実機で動くかは分かっておらず、各段 (文字の読み取り・翻訳・返信案の生成・保存) の成功と失敗を開発者メニューの診断の記録で確かめる。simulator では取り込みが始まらないため、キーボードの表示は、開発者メニューで保存した見本の読み取り結果と見本の画面で確かめ、キーボードの「翻訳」を押してから結果が出るまでは、開発者メニューの通しの確認 (作り物のチャットの画面を取り込みの代わりに流す) で確かめる。進み具合は https://github.com/bannzai/poppo/issues/7 にある。

使い方は 2 つある。

スクリーンショットから読む:

1. チャットの画面のスクリーンショットを撮る
2. 本体アプリを開き、最初の画面の下端の「スクリーンショット」から直近に撮ったスクリーンショットを選ぶ (一覧の絞り込みで写真や画面収録などの動画も並べられる。動画は読み取る場面を選ぶ)
3. 発言の翻訳と返信案が出る。返信案をコピーしてチャットアプリに貼り付ける

取り込みで読む (アプリを切り替えない):

1. 本体アプリの最初の画面の下端の「画面の取り込み」から取り込みを始める (画面全体を選ぶ。初めての時だけ同意のアラートが出る)
2. チャットアプリを開き、入力欄でキーボードを Poppo に切り替える (取り込み中でない時は、キーボードに取り込みを始める案内が出る)。キーボードから本体アプリへ翻訳を頼むには、iPhone の「設定」>「一般」>「キーボード」>「キーボード」>「Poppo」で「フルアクセスを許可」を入れておく (入れていない時は、キーボードに許可の案内が出て「翻訳」を押せない。出来ている翻訳と返信案の表示と入力は、許可が無くても使える)
3. キーボードの「翻訳」の下に、取り込みの間に大きく変わった画面の小さい画像が新しい順に横に並ぶ (画像は切り落とさず、画面の全体を出す。Poppo のキーボードが映った画面は、キーボードより上だけ)。始めは新しい方から 2 枚が選ばれている。画像をタップすると、その画面がキーボードの全体に幅いっぱいで大きく出て (上下に送って見られる。キーボードの高さは変わらない)、大きく出た画像には、訳す範囲の外が暗く重なり (始めの範囲は、本体アプリが画面を残した後に文字を読み、上の端・下の端で途中で切れた発言を外して決める。写真やスタンプのような文字の無い発言が切れているかは見分けない)、範囲の上の端と下の端の赤い線を指で上下に動かして範囲を直せる (範囲は、「翻訳」で読む発言に使う。「翻訳」は、範囲の中の発言だけを読む。訳文を重ねた画像は範囲に関わらず画面の全体に訳文を重ね、開発者メニューで選ぶ、画像をモデルに渡す読み取りは範囲を使わない。本体アプリに知らせるため、フルアクセスの許可が要る。実機では未確認)。大きく出た画像をタップすると、画面の文字の位置に訳文を重ねた画像に替わり (待ち時間を減らすため、Poppo のキーボードが画面に出ている間、本体アプリが新しい方から 2 枚を先に読んで訳しておく。先に訳していない画面は、タップしてから数秒待つ。先に訳すのは、本体アプリの最初の画面の右上のメニューの「キーボードの画像を先に訳しておく」で止められる。背景と文字の色は画面から取る。発言した人の名前の行が発言と 1 つにまとまって訳文に置き換わることがある)、もう一度タップすると元の画像に戻る (本体アプリに頼むため、「翻訳」と同じくフルアクセスの許可が要る。許可していない時は、許可の案内が出る)。そこで「この画面を外す」「この画面を訳す」を押して、訳す画面から外す・選び直すができる (左上の左向きの山形のボタンを押すと、元の表示に戻る)。「翻訳」を押すと、本体アプリが選ばれた画像の画面を古い順に読み、スクロールで 2 枚に映った同じ発言を 1 つにまとめて (同じ発言かを決められない時は消さずにどちらも残すため、同じ発言が 2 回並ぶ場合がある。ただし、文が同じで 20 文字以上の発言がほかに重なっている 2 枚で、20 文字以上の発言が 1 文字だけ違う時は、文字の読み違いとみなして前の画面の文だけを残す。1 文字だけ編集した発言も、この時は後の文が出ない)、発言の翻訳と返信案を作ってキーボードに出す (画像がまだ 1 枚も並んでいない時は、その時の画面を読む)。結果を出せない時は、キーボードに理由 (頼みが本体アプリに届いていない・読む画面がまだ無い・画面に発言が無い・訳す言語のデータが端末に無い など) と次にすることを出す。訳す言語のデータが無い時は、本体アプリの下端に出る帯の「言語をダウンロード」から入れて、もう一度「翻訳」を押す。画面が変わっても、次に「翻訳」を押すか、下のとおりスクリーンショットを撮るまで、キーボードの中身は入れ替わらない。キーボードの左に並ぶチャットのアイコンをタップして選んでおくと、そのチャットで選んだ訳す言語と相手との関係で作り、読み取った時点をそのチャットに入れる (選んでいない時は、画面の上部から読んだ名前でチャットを決める)
4. 返信案をタップすると、その文が入力欄に入る

取り込み中にスクリーンショットを撮ると (すべての写真へのアクセスを許可している時)、本体アプリがそのスクリーンショットを読んで翻訳と返信案を作る。結果は、次に Poppo のキーボードを出した時に出ている (撮った時にキーボードが出たままかは実機で確かめていない)。背面の本体アプリに写真ライブラリの変化の知らせが届くことは実機で確かめたが (2026-12-21)、この読み取りが実機で動くかは未確認。

読んだ発言・翻訳・返信案と画面は、読み取った時点として本体アプリの中に 14 日残る。本体アプリの最初の画面はチャットの一覧で、チャットに入ると読み取った時点を横に送って見返せる。一覧の上には「すべて」とチャットのアイコンと名前のタブが横に並び、チャットのタブを選ぶと、一覧の代わりにそのチャットの読み取った時点が同じ場所に出る。取り込みの間の画面は動画として 14 日残り、時点から動画のその位置を開ける。キーボードに並べる画面は、8 枚まで・残してから 10 分までで、取り込みを止めると消える。訳す言語と相手との関係はチャットごとに選び、後から選び直せる。チャットは、画面から読んだ名前で自動で作られるほか、一覧のメニューの「チャットを足す」から、名前・アイコン (絵文字か色つきの頭文字)・相手との関係・訳す言語を選んで自分で足せる (自分で足したチャットは、消すまで残る)。検索・メモ・利用者が作るセクションでの分け方・全部消す操作がある。

翻訳と返信案の生成は端末内で行う構成で作り始める。端末の外のモデル (Private Cloud Compute・Claude・Gemini など) も使えるようにすると決まったが、利用者に配るビルドは今も端末内だけで作る。開発者メニューのあるビルドだけ、返信案を作るモデルを「端末内」「Private Cloud Compute」「OpenAI」「Gemini」「Claude」から選べる (質を比べるため。「端末内」のほかを選ぶと、画面から読んだ発言がそのモデルの提供元 (Apple・OpenAI・Google・Anthropic) のサーバーへ送られる。Private Cloud Compute は、Apple から entitlement の割り当てを 2026-11-25 に受け、本体アプリの entitlements に入れてある。OpenAI と Gemini は、開発者メニューで入力して端末の Keychain に保存した API キーで使う。Claude は API キーを持たず、App Attest で認証するため実機でだけ使える。どれも実機では確かめていない)。開発者メニューでは、翻訳を作る方法も、端末内の Translation と、選んだ返信案を作るモデルで翻訳と返信案を 1 回で作る方法から選べる (モデルを選ぶと、翻訳のためにも発言がそのモデルの提供元へ送られる)。費用の許容など owner の返答待ちの点と、決まるまでの進め方は [documents/DIRECTION.md](documents/DIRECTION.md) の「bannzai の返答を待っていること」に書いてある。

## 使う技術

| 役割 | 技術 | 確かめたこと (2026-11-17) |
| --- | --- | --- |
| 画面の取り込み | ScreenCaptureKit | iOS 27 から使える。「ScreenCaptureKit replaces ReplayKit for screen streaming and mirroring. A broadcast extension is no longer necessary.」( https://developer.apple.com/documentation/screencapturekit ) |
| 背面での取り込みの継続 | `UIBackgroundModes` の `screen-capture` | Apple のサンプル: 「`screen-capture` in UIBackgroundModes, so the stream survives backgrounding for full-display capture.」( https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-on-ios ) |
| 文字の読み取り | Vision | 背面で実行できるかは Apple の文書に記述が無く、実機で確かめる |
| 翻訳 | Translation | view 無しで訳せる (`TranslationSession` の `init(installedSource:target:)`)。simulator では訳せない: 「It doesn't translate text in iOS or iPadOS simulators.」( https://developer.apple.com/documentation/translation/translating-text-within-your-app ) |
| 返信案の生成 | Foundation Models (`SystemLanguageModel`) | 背面で実行できるかは実機で確かめる。iOS 27 は背面での Neural Engine の利用に entitlement を求める ( https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes ) |
| 結果の受け渡し | App Group の共有コンテナ | キーボードは Full Access 無しでも読める: 「prevents writing to the containing app's shared group containers (reading is permitted)」( https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard )。キーボードから本体アプリへ翻訳の頼みを知らせるには Full Access が要るため、キーボードは Full Access を求める (Full Access 無しの実機では、Darwin notification の登録と送信が失敗した。2026-12-20 の測定: https://github.com/bannzai/poppo/issues/159#issuecomment-7882195174 )。Full Access を許可した実機で頼みが届くかは未確認 |

## 文書

- 方向性 (仮説・判定基準・必要な機能・決めたこと・用語): [documents/DIRECTION.md](documents/DIRECTION.md)
- 評価の記録: [documents/evaluation/2026-11-17-report.md](documents/evaluation/2026-11-17-report.md)
- 返信案を作るモデルの候補の測定と提案: [documents/evaluation/2026-11-22-reply-model-benchmark.md](documents/evaluation/2026-11-22-reply-model-benchmark.md)
- 知らないことを聞かれた会話で、作り物の答えを返信案に出さない指示の文の測定: [documents/evaluation/2026-11-28-reply-instructions-unknown-facts.md](documents/evaluation/2026-11-28-reply-instructions-unknown-facts.md)
- 開発の手順と検証方法: [AGENTS.md](AGENTS.md)
- 端末の外のモデルで返信の文を作るサーバーの処理 (デプロイしていない。手元での起動とテスト): [server/README.md](server/README.md)。置き場所・費用・呼び方の案: [documents/adr/0003-serve-off-device-reply-models-through-genkit-server.md](documents/adr/0003-serve-off-device-reply-models-through-genkit-server.md)
- TestFlight の内部テストへの配布: [documents/ios-testflight-distribution.md](documents/ios-testflight-distribution.md)
- 利用規約: [docs/Terms-ja.md](docs/Terms-ja.md)、プライバシーポリシー: [docs/PrivacyPolicy-ja.md](docs/PrivacyPolicy-ja.md)
