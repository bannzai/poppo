# チャットの画面の読み取りを試すケース 51 本の結果 (2026-12-05)

取り込みで読む使い方で、チャットアプリの画面から翻訳に渡す発言が正しいかを、画面の形・言語・動き・画面の要素を広げた 51 本のケースで確かめた ( https://github.com/bannzai/poppo/issues/105 )。この文書は、外れ方の種類と原因の見当、ケースごとの数、測り方を置く。発言の抜き出し (`Poppo/ChatReading/MessageExtraction.swift`) は直していない。直すかと直し方は owner が決める。

## 結論

- 正解と合ったのは、本物の Vision の経路で 51 本中 2 本 (グループの LINE 風の日本語・返信案を入れた直後の LINE 風の日本語)、文字の行の正解の経路で 3 本 (その 2 本と、LINE 風の日本語のスクロール)。外れの大半は、文字の正解の行を渡しても同じに外れるため、文字の読み取り (Vision) ではなく発言の抜き出しの決まりが原因と見られる。決まりが原因の外れは、実機でも同じに起きる見込み
- 外れ方は下の 8 種類。数が多く、利用者に見える影響が大きいのは、Discord 風・Slack 風の画面で別の人の発言が 1 つにつながること (翻訳が誰の発言か分からなくなる) と、トークの一覧・ホーム画面で画面の文字がすべて翻訳に渡ること (チャットでない画面の文字がキーボードに出る) の 2 つ
- 同じ commit で CI を 2 回流し、51 本すべてで本物の Vision の経路の 5 つの数が同じだった (回によって変わるケースは無い)

## 外れ方の種類

原因の見当の「抜き出しの決まり」は、文字の行の正解 (Chrome で描いた画面の、文字を直接持つ要素ごとの見た目の 1 行) を `extractMessages(lines:)` に渡しても外れたもの。「文字の読み取り」は、正解の行では合い、本物の Vision でだけ外れたもの。

| 外れ方 | 出たケース | 原因の見当 | 例 |
| --- | --- | --- | --- |
| 全員の発言が左に並ぶ画面で、続けて並ぶ別の人の発言が 1 つにつながる | Discord 風・Slack 風のほぼすべて (スクロール・キーボード・続けて届く発言・新しい発言の知らせ・途中で止まる・大きな文字・書きかけの文・通知のバナー) | 抜き出しの決まり | 「Sam Rivera 6:04 PM / Count me in. … / Jonas Pike 6:05 PM / Great, let's meet at eight then.」が 1 つの原文になる |
| 吹き出しの画面で、日本語以外の既読 (Read・Leído・Lu) が吹き出しの行の頭につながって渡り、その行で吹き出しが 2 つに分かれる | LINE 風とグループの LINE 風の英語・スペイン語・フランス語のすべて | 抜き出しの決まり | 「Read Monday.」が発言として渡り、「I saw a long line there on」と別の原文になる。日本語の「既読」は除かれる |
| チャットでない画面の文字がすべて渡る | トークの一覧 (17 行)・ホーム画面 (13 行) | 抜き出しの決まり | 「Search」「Yesterday」「Messages」「Partly Cloudy · H:16 L:9」 |
| キーボードと入力欄の文字が渡る | キーボードを出した 4 本 | 抜き出しの決まり | 「Message #lake-trip」(入力欄の文字)・「return」・「V B N M」 |
| 発言の間の要素が渡る | 発言の間の要素を並べた 12 本 | 抜き出しの決まり | 引用「Jonas Pike: We're planning the lake trip.」・リンクの見出し「Lake trip packing list」「lake-trip.example」・「(edited)」・参加の知らせ・絵文字だけの発言の見出し |
| 画面の上端・下端で切れた発言や、知らせに覆われた発言の一部が渡る | スクロールの途中の映像と、途中で止まる画面のすべて | 抜き出しの決まり | 長い発言の後半だけが渡る |
| グループの吹き出しで、吹き出しの上の名前だけが 1 つの発言として渡る | グループの LINE 風の英語・スペイン語・フランス語 | 抜き出しの決まり | 「Aiko Brandt」「Mateo Ruiz」 |
| 文字の読み違えで発言の全体が渡らない | Discord 風・Slack 風の日本語、知らせの文字が重なった行など | 文字の読み取り | 「森川遥」を「森川選」、「改札の前で待ち合わせしよう。」を「改札の前で待ち合わせしょう。」、「Camping」と知らせの「↓ 1 new message」が重なって「Campir J 1 new message」 |

合っていたもの: 書きかけの文と返信案を入れた直後の入力欄の文 (どのケースでも渡らなかった)、通知のバナーの文、入力中の知らせ (Discord 風の 1 本だけ「Aiko Brandt is typing...」が渡った)、新しい発言の知らせ (知らせの文だけでは渡らず、重なった発言の行と一緒に読まれた時だけ渡った)。

## simulator で確かめられないこと

外れの原因が「抜き出しの決まり」の外れ方は、画面の文字の並びだけで決まるため、実機でも同じに起きる見込み。実機でしか確かめられないのは次の 2 つで、どちらも上の外れ方の有無を変えない。

- 本物のチャットアプリの画面の文字の並び (このケースは Chrome で描いた似せた画面で、行の間隔・名前と時刻の並び・既読の位置が本物と違い得る)
- 実機の Vision の読み違えの度合い (CI の simulator の Vision と同じかは確かめていない)

## ケースごとの数

数は「正解の発言が渡らなかった / 発言でない文が渡った / 端で切れた・覆われた発言が渡った / 分かれて渡った / つながって渡った」。vision は本物の Vision の経路、ideal は文字の行の正解の経路、2 回目の vision は同じ commit で流した 2 回目の結果。ケースの中身は `PoppoTests/CaptureVideoSamples/README.md`「試すケース」。

| ケース | vision | ideal | 原因の見当 | 2 回目の vision |
| --- | --- | --- | --- | --- |
| scroll-bubble-green-english | 1 / 7 / 0 / 2 / 0 | 1 / 6 / 0 / 2 / 0 | 抜き出しの決まり | 1 / 7 / 0 / 2 / 0 |
| scroll-bubble-green-french | 1 / 7 / 2 / 4 / 0 | 1 / 5 / 2 / 4 / 0 | 抜き出しの決まり | 1 / 7 / 2 / 4 / 0 |
| scroll-bubble-green-japanese | 2 / 2 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 文字の読み取り | 2 / 2 / 0 / 0 / 0 |
| scroll-bubble-green-spanish | 0 / 10 / 0 / 7 / 0 | 0 / 6 / 0 / 5 / 0 | 抜き出しの決まり | 0 / 10 / 0 / 7 / 0 |
| scroll-thread-dark-english | 0 / 0 / 2 / 0 / 8 | 0 / 0 / 1 / 0 / 6 | 抜き出しの決まり | 0 / 0 / 2 / 0 / 8 |
| scroll-thread-dark-french | 0 / 0 / 0 / 0 / 5 | 0 / 0 / 1 / 0 / 6 | 抜き出しの決まり | 0 / 0 / 0 / 0 / 5 |
| scroll-thread-dark-japanese | 10 / 14 / 1 / 0 / 6 | 0 / 0 / 1 / 0 / 6 | 抜き出しの決まり | 10 / 14 / 1 / 0 / 6 |
| scroll-thread-dark-spanish | 2 / 0 / 0 / 0 / 11 | 2 / 0 / 0 / 0 / 6 | 抜き出しの決まり | 2 / 0 / 0 / 0 / 11 |
| scroll-thread-light-english | 2 / 1 / 2 / 0 / 2 | 0 / 0 / 1 / 0 / 6 | 抜き出しの決まり | 2 / 1 / 2 / 0 / 2 |
| scroll-thread-light-french | 0 / 1 / 0 / 0 / 2 | 0 / 1 / 0 / 0 / 6 | 抜き出しの決まり | 0 / 1 / 0 / 0 / 2 |
| scroll-thread-light-japanese | 7 / 13 / 0 / 0 / 10 | 0 / 0 / 1 / 0 / 6 | 抜き出しの決まり | 7 / 13 / 0 / 0 / 10 |
| scroll-thread-light-spanish | 0 / 1 / 2 / 0 / 5 | 0 / 1 / 1 / 0 / 6 | 抜き出しの決まり | 0 / 1 / 2 / 0 / 5 |
| case-banner-thread-light-english | 0 / 0 / 1 / 0 / 0 | 0 / 0 / 1 / 0 / 3 | 抜き出しの決まり | 0 / 0 / 1 / 0 / 0 |
| case-burst-bubble-green-english | 1 / 6 / 1 / 1 / 0 | 1 / 5 / 1 / 1 / 0 | 抜き出しの決まり | 1 / 6 / 1 / 1 / 0 |
| case-burst-thread-dark-english | 0 / 1 / 2 / 0 / 7 | 0 / 1 / 1 / 0 / 5 | 抜き出しの決まり | 0 / 1 / 2 / 0 / 7 |
| case-burst-thread-light-english | 2 / 3 / 2 / 1 / 2 | 0 / 1 / 1 / 0 / 6 | 抜き出しの決まり | 2 / 3 / 2 / 1 / 2 |
| case-chat-list-english | 0 / 17 / 0 / 0 / 0 | 0 / 17 / 0 / 0 / 0 | 抜き出しの決まり | 0 / 17 / 0 / 0 / 0 |
| case-draft-bubble-green-english | 1 / 4 / 0 / 1 / 0 | 1 / 4 / 0 / 1 / 0 | 抜き出しの決まり | 1 / 4 / 0 / 1 / 0 |
| case-draft-thread-dark-english | 0 / 1 / 0 / 0 / 3 | 0 / 0 / 1 / 0 / 2 | 抜き出しの決まり | 0 / 1 / 0 / 0 / 3 |
| case-draft-thread-light-english | 0 / 0 / 1 / 0 / 1 | 0 / 0 / 1 / 0 / 3 | 抜き出しの決まり | 0 / 0 / 1 / 0 / 1 |
| case-group-bubble-group-english | 0 / 5 / 0 / 2 / 0 | 0 / 5 / 0 / 2 / 0 | 抜き出しの決まり | 0 / 5 / 0 / 2 / 0 |
| case-group-bubble-group-french | 0 / 6 / 0 / 2 / 0 | 0 / 5 / 0 / 2 / 0 | 抜き出しの決まり | 0 / 6 / 0 / 2 / 0 |
| case-group-bubble-group-japanese | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う | 0 / 0 / 0 / 0 / 0 |
| case-group-bubble-group-spanish | 0 / 5 / 0 / 3 / 0 | 0 / 5 / 0 / 3 / 0 | 抜き出しの決まり | 0 / 5 / 0 / 3 / 0 |
| case-home-english | 0 / 13 / 0 / 0 / 0 | 0 / 13 / 0 / 0 / 0 | 抜き出しの決まり | 0 / 13 / 0 / 0 / 0 |
| case-inserted-reply-bubble-green-japanese | 0 / 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 / 0 | 合う | 0 / 0 / 0 / 0 / 0 |
| case-keyboard-scroll-bubble-green-english | 2 / 8 / 0 / 1 / 0 | 1 / 7 / 0 / 2 / 0 | 抜き出しの決まり | 2 / 8 / 0 / 1 / 0 |
| case-keyboard-scroll-bubble-green-japanese | 0 / 4 / 0 / 0 / 0 | 0 / 1 / 0 / 0 / 0 | 抜き出しの決まり | 0 / 4 / 0 / 0 / 0 |
| case-keyboard-scroll-thread-dark-english | 0 / 3 / 0 / 0 / 5 | 0 / 2 / 0 / 0 / 4 | 抜き出しの決まり | 0 / 3 / 0 / 0 / 5 |
| case-keyboard-scroll-thread-light-english | 0 / 4 / 1 / 0 / 0 | 0 / 2 / 1 / 0 / 4 | 抜き出しの決まり | 0 / 4 / 1 / 0 / 0 |
| case-large-text-bubble-green-english | 2 / 4 / 0 / 1 / 0 | 1 / 1 / 0 / 1 / 0 | 抜き出しの決まり | 2 / 4 / 0 / 1 / 0 |
| case-large-text-thread-dark-english | 0 / 0 / 1 / 0 / 1 | 0 / 0 / 1 / 0 / 2 | 抜き出しの決まり | 0 / 0 / 1 / 0 / 1 |
| case-large-text-thread-light-english | 0 / 0 / 1 / 0 / 0 | 0 / 0 / 1 / 0 / 2 | 抜き出しの決まり | 0 / 0 / 1 / 0 / 0 |
| case-midway-bubble-green-english | 3 / 4 / 3 / 2 / 0 | 1 / 2 / 3 / 1 / 0 | 抜き出しの決まり | 3 / 4 / 3 / 2 / 0 |
| case-midway-thread-dark-english | 0 / 0 / 6 / 0 / 2 | 0 / 0 / 6 / 0 / 3 | 抜き出しの決まり | 0 / 0 / 6 / 0 / 2 |
| case-midway-thread-light-english | 1 / 2 / 5 / 0 / 1 | 0 / 0 / 5 / 0 / 3 | 抜き出しの決まり | 1 / 2 / 5 / 0 / 1 |
| case-pill-bubble-green-english | 1 / 7 / 1 / 2 / 0 | 1 / 6 / 0 / 2 / 0 | 抜き出しの決まり | 1 / 7 / 1 / 2 / 0 |
| case-pill-thread-dark-english | 0 / 1 / 1 / 0 / 6 | 0 / 0 / 0 / 0 / 5 | 抜き出しの決まり | 0 / 1 / 1 / 0 / 6 |
| case-pill-thread-light-english | 2 / 2 / 2 / 0 / 1 | 0 / 0 / 0 / 0 / 4 | 抜き出しの決まり | 2 / 2 / 2 / 0 / 1 |
| case-rich-bubble-green-english | 1 / 4 / 0 / 1 / 0 | 1 / 4 / 0 / 1 / 0 | 抜き出しの決まり | 1 / 4 / 0 / 1 / 0 |
| case-rich-bubble-green-french | 1 / 3 / 0 / 0 / 0 | 1 / 3 / 0 / 0 / 0 | 抜き出しの決まり | 1 / 3 / 0 / 0 / 0 |
| case-rich-bubble-green-japanese | 0 / 4 / 0 / 0 / 0 | 0 / 4 / 0 / 0 / 0 | 抜き出しの決まり | 0 / 4 / 0 / 0 / 0 |
| case-rich-bubble-green-spanish | 0 / 4 / 0 / 1 / 0 | 0 / 4 / 0 / 1 / 0 | 抜き出しの決まり | 0 / 4 / 0 / 1 / 0 |
| case-rich-thread-dark-english | 1 / 5 / 0 / 0 / 0 | 0 / 5 / 0 / 0 / 2 | 抜き出しの決まり | 1 / 5 / 0 / 0 / 0 |
| case-rich-thread-dark-french | 1 / 6 / 0 / 0 / 0 | 0 / 6 / 0 / 0 / 2 | 抜き出しの決まり | 1 / 6 / 0 / 0 / 0 |
| case-rich-thread-dark-japanese | 3 / 9 / 0 / 0 / 0 | 0 / 6 / 0 / 0 / 2 | 抜き出しの決まり | 3 / 9 / 0 / 0 / 0 |
| case-rich-thread-dark-spanish | 1 / 6 / 0 / 0 / 0 | 1 / 6 / 0 / 0 / 2 | 抜き出しの決まり | 1 / 6 / 0 / 0 / 0 |
| case-rich-thread-light-english | 1 / 5 / 0 / 0 / 0 | 0 / 5 / 0 / 0 / 1 | 抜き出しの決まり | 1 / 5 / 0 / 0 / 0 |
| case-rich-thread-light-french | 0 / 6 / 0 / 1 / 0 | 0 / 6 / 0 / 0 / 2 | 抜き出しの決まり | 0 / 6 / 0 / 1 / 0 |
| case-rich-thread-light-japanese | 3 / 8 / 0 / 0 / 0 | 0 / 6 / 0 / 0 / 2 | 抜き出しの決まり | 3 / 8 / 0 / 0 / 0 |
| case-rich-thread-light-spanish | 1 / 6 / 0 / 0 / 0 | 1 / 6 / 0 / 0 / 2 | 抜き出しの決まり | 1 / 6 / 0 / 0 / 0 |

## 測り方

- ケースは `documents/design/chat-scroll-video-samples/render.py` が作る (51 本の録画と正解の記録。作り方は `PoppoTests/CaptureVideoSamples/README.md`「試すケース」)
- テストは `PoppoTests/ChatReadingCaseTests.swift` の 2 つ (本物の Vision の経路と文字の行の正解の経路)。数え方は同じ README の「比べ方」
- CI: https://github.com/bannzai/poppo/actions/runs/47490308592 と https://github.com/bannzai/poppo/actions/runs/47490335125 (どちらも commit `28d3715`)。表は `python3 documents/design/chat-scroll-video-samples/report.py <1 回目のログ> <2 回目のログ>` で作った
- 51 本を流すテストは、本物の Vision の経路が合計約 250〜310 秒 (3 回の実行)、文字の行の正解の経路が約 11〜16 秒だった
