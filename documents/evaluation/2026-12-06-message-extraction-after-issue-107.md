# 発言の抜き出しを直した後の、試すケースの結果 (2026-12-06)

スクロールの途中で一部が欠けた発言や発言でない文字を翻訳に渡さないように、発言の抜き出し (`Poppo/ChatReading/MessageExtraction.swift`) を直した ( https://github.com/bannzai/poppo/issues/107 )。この文書は、直す前 (main の 2026-12-05 の結果。`2026-12-05-chat-reading-test-matrix.md`) と直した後の数、残った外れと原因の見当を置く。試すケースの録画の既知の不一致 (`PoppoTests/CaptureVideoSamples/capture-video-samples.json` の `knownIssues`・`knownIssuesWithIdealLines`) はこの文書を指す。

## 結論

- 正解と合ったケースは、本物の Vision の経路で 51 本中 2 本から 14 本、文字の行の正解の経路で 3 本から 18 本になった
- 5 つの外れの数の合計は、どちらの経路でも減った。合計が増えたケースは無い

| 外れ | vision 直す前 | vision 直した後 | ideal 直す前 | ideal 直した後 |
| --- | --- | --- | --- | --- |
| 正解の発言が渡らない | 51 | 39 | 13 | 8 |
| 発言でない文が渡る | 212 | 143 | 155 | 104 |
| 画面の端で切れた・覆われた発言が渡る | 40 | 8 | 31 | 11 |
| 1 つの発言が分かれて渡る | 37 | 0 | 28 | 1 |
| 発言した人の違う発言が 1 つにつながって渡る | 78 | 2 | 109 | 2 |

## 直したこと

- 全員の発言が左に並ぶ画面 (名前と時刻の見出しが 2 つ以上ある画面) では、見出しの前で発言を分ける。見出しの見えない一番上の本文と、本文の見えない一番下の見出し、リアクションの数、発言の下の返信の数を渡さない
- 上のバーから行の高さの半分より近い発言は、端で切れているかもしれないため渡さない (下の入力欄の側は、一番新しい発言を落とさないため帯に収まるかだけを見る)
- 時刻のすぐ上に積まれた既読の印 (どの言語でも)、アイコンの丸、グループの吹き出しの上の名前を、位置と大きさで見分ける
- 同じ発言の続きとみなす行間を、高い方の行の高さより小さい時にした (低く読まれた吹き出しの短い 2 行目で、吹き出しが分かれていたため)

## 残った外れ

| 外れ方 | 出たケース | 原因の見当 |
| --- | --- | --- |
| チャットでない画面の文字がすべて渡る | トークの一覧・ホーム画面 | 抜き出しの決まり (この issue の範囲外。直していない) |
| グループの吹き出しで、吹き出しの上の名前が発言の 1 行目として渡る | グループの LINE 風の 4 本 | 抜き出しの決まり (名前の前で発言を分けるが、名前を除いてはいない)。英語・スペイン語・フランス語は発言でない文に数えられ、日本語の名前 (「早瀬 陸」等) は比べ方が 4 文字未満の行を数えないため 0 になっている |
| 発言の間の要素 (引用・リンクの見出し・知らせ・「(edited)」) が渡る | 発言の間の要素を並べたケース | 抜き出しの決まり (この issue の範囲外。直していない) |
| 引用付きの返信の吹き出しで、引用と返信が 1 つの発言として渡り、引用した人の発言とつながって数えられる | LINE 風のスペイン語・フランス語の発言の間の要素のケース | 抜き出しの決まり (1 つの吹き出しを 1 つの発言として渡している) |
| キーボードを出した画面で、キーボードのキーの文字が渡る | キーボードを出したケース | 抜き出しの決まり (下の帯の位置は入力欄だけの画面の見積もり) |
| 上のバーのすぐ下 (行の高さの半分より近く) や上の帯にかかって全体が見えている発言が渡らない | スクロールの Discord 風のスペイン語・LINE 風のスペイン語とフランス語・続けて届く発言 | 抜き出しの決まり (端で切れた発言を渡さない方を優先した) |
| 文字の読み違えで発言の全体が渡らない | Discord 風・Slack 風の日本語、知らせの文字が重なった行、Simulator の吹き出しの形 (ナビゲーションバーの下にぼけて重なった行) | 文字の読み取り |

## ケースごとの数

数は「正解の発言が渡らなかった / 発言でない文が渡った / 端で切れた・覆われた発言が渡った / 分かれて渡った / つながって渡った」。ケースの名前は録画のファイル名から `capture-video-` と `.mp4` を除いたもの。`sim-scroll-*` は Simulator でスクロールしながら録った録画で、慣性で動いている間の映像を含む (`PoppoTests/CaptureVideoSamples/README.md`「Simulator で描いた画面の録画」。数は run 47611092604)。直す前の数は `2026-12-05-chat-reading-test-matrix.md` の表。

| ケース | vision | ideal | 原因の見当 |
| --- | --- | --- | --- |
| scroll-bubble-green-english | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う |
| scroll-bubble-green-french | 0 / 0 / 0 / 0 / 0 | 1 / 1 / 1 / 0 / 0 | 抜き出しの決まり |
| scroll-bubble-green-japanese | 2 / 2 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 文字の読み取り |
| scroll-bubble-green-spanish | 1 / 0 / 0 / 0 / 0 | 1 / 1 / 0 / 0 / 0 | 抜き出しの決まり |
| scroll-thread-dark-english | 1 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 文字の読み取り |
| scroll-thread-dark-french | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 1 / 0 / 0 | 抜き出しの決まり |
| scroll-thread-dark-japanese | 4 / 4 / 1 / 0 / 0 | 0 / 0 / 1 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| scroll-thread-dark-spanish | 3 / 0 / 0 / 0 / 0 | 2 / 0 / 0 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| scroll-thread-light-english | 1 / 1 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 文字の読み取り |
| scroll-thread-light-french | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う |
| scroll-thread-light-japanese | 6 / 12 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 文字の読み取り |
| scroll-thread-light-spanish | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う |
| case-banner-thread-light-english | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う |
| case-burst-bubble-green-english | 0 / 2 / 1 / 0 / 0 | 1 / 1 / 1 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-burst-thread-dark-english | 0 / 1 / 1 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-burst-thread-light-english | 2 / 3 / 1 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-chat-list-english | 0 / 17 / 0 / 0 / 0 | 0 / 17 / 0 / 0 / 0 | 抜き出しの決まり |
| case-draft-bubble-green-english | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う |
| case-draft-thread-dark-english | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う |
| case-draft-thread-light-english | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う |
| case-group-bubble-group-english | 0 / 2 / 0 / 0 / 0 | 0 / 2 / 0 / 0 / 0 | 抜き出しの決まり |
| case-group-bubble-group-french | 0 / 3 / 0 / 0 / 0 | 0 / 2 / 0 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-group-bubble-group-japanese | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う |
| case-group-bubble-group-spanish | 0 / 2 / 0 / 0 / 0 | 0 / 2 / 0 / 0 / 0 | 抜き出しの決まり |
| case-home-english | 0 / 12 / 0 / 0 / 0 | 0 / 12 / 0 / 0 / 0 | 抜き出しの決まり |
| case-inserted-reply-bubble-green-japanese | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う |
| case-keyboard-scroll-bubble-green-english | 1 / 3 / 1 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-keyboard-scroll-bubble-green-japanese | 0 / 4 / 0 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-keyboard-scroll-thread-dark-english | 0 / 3 / 0 / 0 / 0 | 0 / 2 / 0 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-keyboard-scroll-thread-light-english | 0 / 4 / 1 / 0 / 0 | 0 / 2 / 1 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-large-text-bubble-green-english | 1 / 1 / 0 / 0 / 0 | 1 / 1 / 0 / 1 / 0 | 抜き出しの決まり |
| case-large-text-thread-dark-english | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う |
| case-large-text-thread-light-english | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う |
| case-midway-bubble-green-english | 2 / 1 / 0 / 0 / 0 | 0 / 0 / 1 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-midway-thread-dark-english | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 3 / 0 / 0 | 抜き出しの決まり |
| case-midway-thread-light-english | 2 / 1 / 0 / 0 / 0 | 0 / 0 / 2 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-pill-bubble-green-english | 0 / 1 / 1 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 文字の読み取り |
| case-pill-thread-dark-english | 1 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 文字の読み取り |
| case-pill-thread-light-english | 1 / 2 / 1 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 文字の読み取り |
| case-rich-bubble-green-english | 0 / 2 / 0 / 0 / 0 | 0 / 2 / 0 / 0 / 0 | 抜き出しの決まり |
| case-rich-bubble-green-french | 0 / 3 / 0 / 0 / 1 | 0 / 3 / 0 / 0 / 1 | 抜き出しの決まり |
| case-rich-bubble-green-japanese | 0 / 3 / 0 / 0 / 0 | 0 / 3 / 0 / 0 / 0 | 抜き出しの決まり |
| case-rich-bubble-green-spanish | 0 / 3 / 0 / 0 / 1 | 0 / 3 / 0 / 0 / 1 | 抜き出しの決まり |
| case-rich-thread-dark-english | 1 / 5 / 0 / 0 / 0 | 0 / 5 / 0 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-rich-thread-dark-french | 1 / 6 / 0 / 0 / 0 | 0 / 6 / 0 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-rich-thread-dark-japanese | 3 / 9 / 0 / 0 / 0 | 0 / 6 / 0 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-rich-thread-dark-spanish | 1 / 6 / 0 / 0 / 0 | 1 / 6 / 0 / 0 / 0 | 抜き出しの決まり |
| case-rich-thread-light-english | 1 / 5 / 0 / 0 / 0 | 0 / 5 / 0 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-rich-thread-light-french | 0 / 6 / 0 / 0 / 0 | 0 / 6 / 0 / 0 / 0 | 抜き出しの決まり |
| case-rich-thread-light-japanese | 3 / 8 / 0 / 0 / 0 | 0 / 6 / 0 / 0 / 0 | 抜き出しの決まり・文字の読み取り |
| case-rich-thread-light-spanish | 1 / 6 / 0 / 0 / 0 | 1 / 6 / 0 / 0 / 0 | 抜き出しの決まり |
| sim-scroll-bubble-english | 0 / 1 / 1 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 文字の読み取り |
| sim-scroll-thread-english | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う |

## 残った外れの一部を続けて直した後 (issue #105)

上の「残った外れ」のうち、チャットでない画面・キーボード・グループの名前・「(edited)」を続けて直した ( https://github.com/bannzai/poppo/issues/105 、 https://github.com/bannzai/poppo/pull/115 )。決めた振る舞いは `documents/DIRECTION.md`「決めたこと」の 2026-12-06 の行にある。上の節の「直した後」(commit `25582c4`) と、続けて直した後 (commit `6bfaeec`) を比べる。ケースは 2 本増えて 53 本 (Simulator の録画の 2 本。上の節の数は 51 本ぶん) で、下の表はどちらも 53 本ぶんの数。

| 外れ | vision 前 | vision 後 | ideal 前 | ideal 後 |
| --- | --- | --- | --- | --- |
| 正解の発言が渡らない | 40 | 39 | 8 | 8 |
| 発言でない文が渡る | 144 | 82 | 104 | 47 |
| 画面の端で切れた・覆われた発言が渡る | 9 | 8 | 11 | 6 |
| 1 つの発言が分かれて渡る | 0 | 0 | 1 | 1 |
| 発言した人の違う発言が 1 つにつながって渡る | 2 | 2 | 2 | 2 |

正解と合ったケースは、本物の Vision の経路で 53 本中 14 本から 20 本、文字の行の正解の経路で 20 本から 32 本になった。どの項目も、数が増えたケースは無い。

続けて直したこと:

- アプリのアイコンの名前が格子に並ぶ画面 (ホーム画面) と、トークの一覧の画面からは、発言を 1 つも渡さない
- キーボードが映っている時は、キーと、その上の変換の候補・入力欄の文を渡さない
- グループの吹き出しの上の名前だけの行は、同じ左端に 2 つ以上ある時に渡さない
- 行の末尾の「(edited)」の類と、スレッドの返信の数のスペイン語・フランス語の書き方を渡さない
- 見出しで発言が始まる画面で、本文の無い見出し (絵文字だけの発言の見出し) は、同じ名前の見出しが本文付きで画面にある時に渡さない

今も残る外れ: 引用・リンクの見出し (題と配信元)・参加や取り消しの知らせ・入力中の知らせ、引用付きの返信の吹き出し、上のバーのすぐ下で全体が見えている発言が渡らないこと、文字の読み違え。

数が変わったケース (数は「正解の発言が渡らなかった / 発言でない文が渡った / 端で切れた・覆われた発言が渡った / 分かれて渡った / つながって渡った」):

| ケース | vision 前 | vision 後 | ideal 前 | ideal 後 |
| --- | --- | --- | --- | --- |
| scroll-thread-dark-japanese | 4 / 4 / 1 / 0 / 0 | 4 / 4 / 0 / 0 / 0 | 0 / 0 / 1 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| scroll-thread-dark-french | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 1 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| scroll-thread-light-japanese | 6 / 12 / 0 / 0 / 0 | 6 / 11 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-rich-thread-light-english | 1 / 5 / 0 / 0 / 0 | 1 / 3 / 0 / 0 / 0 | 0 / 5 / 0 / 0 / 0 | 0 / 3 / 0 / 0 / 0 |
| case-home-english | 0 / 12 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 12 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-keyboard-scroll-bubble-green-english | 1 / 3 / 1 / 0 / 0 | 1 / 1 / 1 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-rich-thread-dark-english | 1 / 5 / 0 / 0 / 0 | 1 / 3 / 0 / 0 / 0 | 0 / 5 / 0 / 0 / 0 | 0 / 3 / 0 / 0 / 0 |
| case-rich-thread-dark-japanese | 3 / 9 / 0 / 0 / 0 | 3 / 7 / 0 / 0 / 0 | 0 / 6 / 0 / 0 / 0 | 0 / 4 / 0 / 0 / 0 |
| case-rich-thread-dark-spanish | 1 / 6 / 0 / 0 / 0 | 1 / 5 / 0 / 0 / 0 | 1 / 6 / 0 / 0 / 0 | 1 / 4 / 0 / 0 / 0 |
| case-rich-thread-dark-french | 1 / 6 / 0 / 0 / 0 | 1 / 4 / 0 / 0 / 0 | 0 / 6 / 0 / 0 / 0 | 0 / 4 / 0 / 0 / 0 |
| case-rich-thread-light-japanese | 3 / 8 / 0 / 0 / 0 | 3 / 6 / 0 / 0 / 0 | 0 / 6 / 0 / 0 / 0 | 0 / 4 / 0 / 0 / 0 |
| case-rich-thread-light-spanish | 1 / 6 / 0 / 0 / 0 | 1 / 4 / 0 / 0 / 0 | 1 / 6 / 0 / 0 / 0 | 1 / 4 / 0 / 0 / 0 |
| case-rich-thread-light-french | 0 / 6 / 0 / 0 / 0 | 0 / 4 / 0 / 0 / 0 | 0 / 6 / 0 / 0 / 0 | 0 / 4 / 0 / 0 / 0 |
| case-group-bubble-group-english | 0 / 2 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 2 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-group-bubble-group-spanish | 0 / 2 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 2 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-group-bubble-group-french | 0 / 3 / 0 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 0 / 2 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-chat-list-english | 0 / 17 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 17 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-keyboard-scroll-thread-dark-english | 0 / 3 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 2 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-keyboard-scroll-thread-light-english | 0 / 4 / 1 / 0 / 0 | 0 / 1 / 1 / 0 / 0 | 0 / 2 / 1 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-keyboard-scroll-bubble-green-japanese | 0 / 4 / 0 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-midway-thread-light-english | 2 / 1 / 0 / 0 / 0 | 2 / 1 / 0 / 0 / 0 | 0 / 0 / 2 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| sim-scroll-thread-english | 1 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |

数は、前が https://github.com/bannzai/poppo/actions/runs/47559320145 、後が https://github.com/bannzai/poppo/actions/runs/47643170541 のログの、ケースごとの結果の行から数えた。

## 発言の間の要素を除いた後 (issue #105)

上の節で「今も残る外れ」とした発言の間の要素を除いた ( https://github.com/bannzai/poppo/issues/105 )。決めた振る舞いと受け入れた副作用は `documents/DIRECTION.md`「決めたこと」の 2026-12-06 の「発言の間の要素を発言から除く」の行にある。上の節の「後」(commit `d07b8a8`) と比べる。

| 外れ | vision 前 | vision 後 | ideal 前 | ideal 後 |
| --- | --- | --- | --- | --- |
| 正解の発言が渡らない | 39 | 33 | 8 | 6 |
| 発言でない文が渡る | 82 | 40 | 47 | 4 |
| 画面の端で切れた・覆われた発言が渡る | 8 | 6 | 6 | 6 |
| 1 つの発言が分かれて渡る | 0 | 0 | 1 | 1 |
| 発言した人の違う発言が 1 つにつながって渡る | 2 | 0 | 2 | 0 |

正解と合ったケースは、本物の Vision の経路で 53 本中 20 本から 29 本、文字の行の正解の経路で 32 本から 45 本になった。どの項目も、数が増えたケースは無い。

除いたもの:

- リンクの見出し: URL の行のすぐ下に続く、少し右から始まる行 (リンク先の題と配信元)
- 返信先の発言の引用: 見出しのある画面では見出しのすぐ下の「名前:」で始まる行と字下げされた行、吹き出しの画面では吹き出しの頭の字下げされた行。引用付きの返信の吹き出しが、引用した人の発言とつながって数えられていた外れも、これで無くなった
- 参加・取り消しの知らせ: 画面の中央にある 1 行だけの発言 (吹き出しの画面では、左端が画面の幅の 20% より右のものだけ)
- 入力中の知らせ: 一番下の「...」で終わる、左端がほかの行より左にある行

今も残る外れ: 吹き出しの画面で、左端が左寄せの吹き出しに近い長い知らせ (LINE 風の日本語の取り消しの知らせ。幅の広い 1 行の吹き出しと見分けられないため除いていない)、文字の読み違え (日本語の名前・見出しの読み違えで、見出しが見出しと分からず発言が渡らない)、上のバーのすぐ下で全体が見えている発言が渡らないこと、新しい発言の知らせ (「1 new message」) に覆われた行、知らせの文字が重なった行。

数が変わったケース (数は「正解の発言が渡らなかった / 発言でない文が渡った / 端で切れた・覆われた発言が渡った / 分かれて渡った / つながって渡った」):

| ケース | vision 前 | vision 後 | ideal 前 | ideal 後 |
| --- | --- | --- | --- | --- |
| case-rich-thread-light-english | 1 / 3 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 3 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-burst-thread-dark-english | 0 / 1 / 1 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-rich-thread-dark-english | 1 / 3 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 3 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-rich-thread-dark-japanese | 3 / 7 / 0 / 0 / 0 | 3 / 4 / 0 / 0 / 0 | 0 / 4 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-rich-thread-dark-spanish | 1 / 5 / 0 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 1 / 4 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-rich-thread-dark-french | 1 / 4 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 4 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-rich-thread-light-japanese | 3 / 6 / 0 / 0 / 0 | 2 / 2 / 0 / 0 / 0 | 0 / 4 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-rich-thread-light-spanish | 1 / 4 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 1 / 4 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-rich-thread-light-french | 0 / 4 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 4 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-rich-bubble-green-english | 0 / 2 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 0 / 2 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-rich-bubble-green-japanese | 0 / 3 / 0 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 0 / 3 / 0 / 0 / 0 | 0 / 1 / 0 / 0 / 0 |
| case-rich-bubble-green-spanish | 0 / 3 / 0 / 0 / 1 | 0 / 0 / 0 / 0 / 0 | 0 / 3 / 0 / 0 / 1 | 0 / 0 / 0 / 0 / 0 |
| case-rich-bubble-green-french | 0 / 3 / 0 / 0 / 1 | 0 / 0 / 0 / 0 / 0 | 0 / 3 / 0 / 0 / 1 | 0 / 0 / 0 / 0 / 0 |
| case-burst-thread-light-english | 2 / 3 / 1 / 0 / 0 | 2 / 2 / 0 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 |
| case-burst-bubble-green-english | 0 / 2 / 1 / 0 / 0 | 0 / 1 / 1 / 0 / 0 | 1 / 1 / 1 / 0 / 0 | 1 / 0 / 1 / 0 / 0 |

数は、前が https://github.com/bannzai/poppo/actions/runs/47653360792 、後が https://github.com/bannzai/poppo/actions/runs/47675281328 のログの、ケースごとの結果の行から数えた。

## 測り方

- 直す前: https://github.com/bannzai/poppo/actions/runs/47532299160 (main の commit `7b3ac41`)。直した後: https://github.com/bannzai/poppo/actions/runs/47559320145 (commit `25582c4`)。表は `python3 documents/design/chat-scroll-video-samples/report.py <ログ>` で作った
- 上の外れの合計は、直す前の 51 本 (Simulator の 2 本を除く) で数えた
