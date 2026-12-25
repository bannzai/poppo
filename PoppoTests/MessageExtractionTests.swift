import CoreGraphics
import Testing

@testable import Poppo

/// テスト用に、文字と位置 (左上が原点。画像の幅と高さを 1 とした値) から、読み取った 1 行を作る
private func textLine(text: String, minX: Double, minY: Double, width: Double, height: Double = 0.02) -> RecognizedTextLine {
    // 高さ 0.02: iPhone の画面 (高さ約 870pt) で、本文の 1 行 (約 17pt) にあたる値
    RecognizedTextLine(text: text, boundingBox: CGRect(x: minX, y: minY, width: width, height: height))
}

/// 吹き出しで並ぶチャット (相手は左、利用者は右) から、発言を 1 つずつ抜き出し、利用者自身の発言を見分けること。
/// 複数行の発言は 1 つにまとめ、行を改行でつなぐ
@Test func bubbleChatIsSplitIntoMessagesWithUserMessagesMarked() {
    let messages = extractMessages(lines: [
        textLine(text: "Are you free today?", minX: 0.08, minY: 0.2, width: 0.5),
        textLine(text: "I need help with the report", minX: 0.08, minY: 0.224, width: 0.6),
        textLine(text: "Sure, what do you need?", minX: 0.55, minY: 0.28, width: 0.37),
        textLine(text: "Thanks!", minX: 0.08, minY: 0.34, width: 0.2),
    ])

    #expect(
        messages.map(\.text) == [
            "Are you free today?\nI need help with the report",
            "Sure, what do you need?",
            "Thanks!",
        ])
    #expect(messages.map(\.isFromUser) == [false, true, false])
}

/// 相手の発言のすぐ下に利用者の発言が続いていても (行間が発言の中の行間と同じでも)、左右の位置が違えば別の発言にすること。
/// 自分の発言と相手の発言を 1 つに混ぜない
@Test func adjacentLinesOnDifferentSidesAreSeparateMessages() {
    let messages = extractMessages(lines: [
        textLine(text: "Did you see my message?", minX: 0.08, minY: 0.3, width: 0.5),
        textLine(text: "Yes, I did", minX: 0.6, minY: 0.324, width: 0.32),
    ])

    #expect(messages.map(\.text) == ["Did you see my message?", "Yes, I did"])
    #expect(messages.map(\.isFromUser) == [false, true])
}

/// 行間が行の高さの半分で、左端のずれが画面の幅の 3% の行は、同じ発言の続きにすること (行間・左端のどちらも境界の内側)
@Test func closeLinesWithAlmostAlignedLeftEdgesAreOneMessage() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Good morning", minX: 0.08, minY: 0.3, width: 0.3),
            textLine(text: "Are you there?", minX: 0.11, minY: 0.33, width: 0.3),
        ]).map(\.text) == ["Good morning\nAre you there?"]
    )
}

/// 行間が行の高さと同じだけ空いた行は、左端がそろっていても別の発言にすること (行間が境界の外側)
@Test func linesOneLineHeightApartAreSeparateMessages() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Good morning", minX: 0.08, minY: 0.3, width: 0.3),
            textLine(text: "Are you there?", minX: 0.08, minY: 0.34, width: 0.3),
        ]).map(\.text) == ["Good morning", "Are you there?"]
    )
}

/// 左端が画面の幅の 6% ずれた行は、行間が狭くても別の発言にすること (左端が境界の外側)
@Test func closeLinesWithShiftedLeftEdgesAreSeparateMessages() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Good morning", minX: 0.08, minY: 0.3, width: 0.3),
            textLine(text: "Are you there?", minX: 0.14, minY: 0.33, width: 0.3),
        ]).map(\.text) == ["Good morning", "Are you there?"]
    )
}

/// 利用者の複数行の発言は、最後の行が短くても (右の余白が広くても) 全体で 1 つの利用者の発言にすること
@Test func multiLineUserMessageWithShortLastLineIsUserMessage() {
    let messages = extractMessages(lines: [
        textLine(text: "I will send the report by tomorrow", minX: 0.3, minY: 0.3, width: 0.62),
        textLine(text: "morning", minX: 0.3, minY: 0.324, width: 0.12),
    ])

    #expect(messages.map(\.text) == ["I will send the report by tomorrow\nmorning"])
    #expect(messages.map(\.isFromUser) == [true])
}

/// 右端まで届く発言でも、左の余白が画面の幅の 2 割に届かなければ相手の発言、2 割を超えれば利用者の発言にすること
/// (左の余白の境界の両側。0.19 と 0.21)
@Test func userMessageNeedsLeftMarginOfTwentyPercent() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Left margin is 19 percent", minX: 0.19, minY: 0.3, width: 0.73),
            textLine(text: "Left margin is 21 percent", minX: 0.21, minY: 0.5, width: 0.71),
        ]).map(\.isFromUser) == [false, true]
    )
}

/// 左の余白が 2 割を超えていても、右の余白との差が画面の幅の 1 割に届かなければ相手の発言、1 割を超えれば利用者の発言にすること
/// (左右の余白の差の境界の両側。0.05 と 0.15)
@Test func userMessageNeedsLeftMarginLargerThanRightMargin() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Margins differ by 5 percent", minX: 0.3, minY: 0.3, width: 0.45),
            textLine(text: "Margins differ by 15 percent", minX: 0.3, minY: 0.5, width: 0.55),
        ]).map(\.isFromUser) == [false, true]
    )
}

/// 全員の発言が左に並ぶチャット (Slack・Discord の形。名前と時刻の行の下に本文が続く) では、
/// 発言ごとにまとめ、画面の幅いっぱいの行があっても、すべて相手の発言として返すこと。名前と時刻の行は発言の先頭に残す
@Test func leftAlignedChatReturnsEveryMessageAsFromOthers() {
    let messages = extractMessages(lines: [
        textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
        textLine(text: "Can you review my PR?", minX: 0.15, minY: 0.224, width: 0.45),
        textLine(text: "It changes the login screen and the settings screen", minX: 0.15, minY: 0.248, width: 0.81),
        textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.31, width: 0.28),
        textLine(text: "Sure, I'll take a look", minX: 0.15, minY: 0.334, width: 0.4),
    ])

    #expect(
        messages.map(\.text) == [
            "Alice 10:42 AM\nCan you review my PR?\nIt changes the login screen and the settings screen",
            "Bob 10:45 AM\nSure, I'll take a look",
        ])
    #expect(messages.map(\.isFromUser) == [false, false])
}

/// 画面の中央にある行 (日付の区切り) は発言に含めず、上下の発言はそのまま残すこと。区切りの文字が何語でも位置で除く
@Test func centeredLinesAreExcluded() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Today", minX: 0.44, minY: 0.2, width: 0.12),
            textLine(text: "Good morning", minX: 0.08, minY: 0.3, width: 0.3),
            textLine(text: "今日", minX: 0.46, minY: 0.4, width: 0.08),
            textLine(text: "Are you there?", minX: 0.08, minY: 0.5, width: 0.3),
        ]).map(\.text) == ["Good morning", "Are you there?"]
    )
}

/// 中心が画面の中央から幅の 1% ずれた行は中央の行として除き、3% ずれた行は発言として残すこと (中心のずれの境界 0.02 の両側)
@Test func centeredLineNeedsCenterWithinTwoPercent() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Center is off by 1 percent", minX: 0.36, minY: 0.3, width: 0.3),
            textLine(text: "Center is off by 3 percent", minX: 0.38, minY: 0.5, width: 0.3),
        ]).map(\.text) == ["Center is off by 3 percent"]
    )
}

/// 中心が画面の中央にあっても、左の余白が画面の幅の 24% の行 (幅いっぱいに近い発言) は残し、26% の行は除くこと
/// (左の余白の境界 0.25 の両側)
@Test func centeredLineNeedsLeftMarginOfTwentyFivePercent() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Left margin is 24 percent", minX: 0.24, minY: 0.3, width: 0.52),
            textLine(text: "Left margin is 26 percent", minX: 0.26, minY: 0.5, width: 0.48),
        ]).map(\.text) == ["Left margin is 24 percent"]
    )
}

/// 名前の右の時刻の行が、その行だけを見ると画面の中央にあっても、名前とつないだ見出しの行として発言に残すこと
/// (見本の Discord に似た画面の 4 つ目の発言の配置。CI の実測: https://github.com/bannzai/poppo/actions/runs/45587820896 )
@Test func timeInSameRowAsNameIsKeptEvenWhenCentered() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Marisol77", minX: 0.17, minY: 0.3, width: 0.2),
            RecognizedTextLine(text: "hoy a las 18:15", boundingBox: CGRect(x: 0.385, y: 0.304, width: 0.23, height: 0.015)),
            textLine(text: "Contad conmigo también.", minX: 0.17, minY: 0.324, width: 0.5),
        ]).map(\.text) == ["Marisol77 hoy a las 18:15\nContad conmigo también."]
    )
}

/// 右に寄った吹き出しの短い 2 行目が、その行だけを見ると画面の中央にあっても、発言の続きの行として残すこと
@Test func centeredLineContinuingMessageIsKept() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Then I will come by tomorrow", minX: 0.33, minY: 0.3, width: 0.6),
            textLine(text: "after work and dinner", minX: 0.33, minY: 0.324, width: 0.34),
        ]).map(\.text) == ["Then I will come by tomorrow\nafter work and dinner"]
    )
}

/// 「既読」だけの行 (利用者の吹き出しの横の印。人数が付く形を含む) は発言に含めず、「既読」を含む文は発言として残すこと
@Test func readReceiptLinesAreExcludedButSentencesWithReadAreKept() {
    #expect(
        extractMessages(lines: [
            textLine(text: "既読", minX: 0.3, minY: 0.2, width: 0.06),
            textLine(text: "既読 2", minX: 0.3, minY: 0.3, width: 0.09),
            textLine(text: "既読になりました", minX: 0.08, minY: 0.4, width: 0.3),
            textLine(text: "既読スルーしないで", minX: 0.08, minY: 0.5, width: 0.3),
        ]).map(\.text) == ["既読になりました", "既読スルーしないで"]
    )
}

/// スレッドの返信の数だけの行は発言の最後の行にせず、返信の数を含む文は発言として残すこと。
/// 返信の数の書き方 (英語の単数と複数、スペイン語、フランス語、日本語) ごとに、除く行と、似ているが残す文を並べる
@Test func threadReplyCountLinesAreExcludedButSentencesWithReplyCountAreKept() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Any ideas would help a lot.", minX: 0.15, minY: 0.2, width: 0.5),
            textLine(text: "3 replies", minX: 0.15, minY: 0.224, width: 0.15),
            textLine(text: "1 reply", minX: 0.15, minY: 0.3, width: 0.12),
            textLine(text: "3件の返信", minX: 0.15, minY: 0.4, width: 0.15),
            textLine(text: "3 respuestas", minX: 0.15, minY: 0.44, width: 0.15),
            textLine(text: "1 réponse", minX: 0.15, minY: 0.47, width: 0.15),
            textLine(text: "3 replies so far, thanks", minX: 0.15, minY: 0.5, width: 0.5),
            textLine(text: "1 reply is enough", minX: 0.15, minY: 0.6, width: 0.4),
            textLine(text: "3件の返信がありました", minX: 0.15, minY: 0.7, width: 0.4),
        ]).map(\.text) == [
            "Any ideas would help a lot.",
            "3 replies so far, thanks",
            "1 reply is enough",
            "3件の返信がありました",
        ]
    )
}

/// 名前の行と、同じ段のすぐ右にある時刻の行 (Discord の形。Vision が別の行として返す) は、空白でつないだ見出しの 1 行にし、
/// 下に続く本文と 1 つの発言にすること。時刻の行が名前の行より先に渡されても、左から順につなぐ
@Test func nameAndTimeInSameRowAreJoinedWithBodyIntoOneMessage() {
    let messages = extractMessages(lines: [
        RecognizedTextLine(text: "hoy a las 18:05", boundingBox: CGRect(x: 0.42, y: 0.204, width: 0.22, height: 0.015)),
        textLine(text: "luna_verde", minX: 0.17, minY: 0.2, width: 0.22),
        textLine(text: "¿Alguien quiere jugar esta noche?", minX: 0.17, minY: 0.224, width: 0.6),
        RecognizedTextLine(text: "hoy a las 18:07", boundingBox: CGRect(x: 0.44, y: 0.304, width: 0.22, height: 0.015)),
        textLine(text: "ElZorroAzul", minX: 0.17, minY: 0.3, width: 0.24),
        textLine(text: "Yo puedo después de las nueve.", minX: 0.17, minY: 0.324, width: 0.55),
    ])

    #expect(
        messages.map(\.text) == [
            "luna_verde hoy a las 18:05\n¿Alguien quiere jugar esta noche?",
            "ElZorroAzul hoy a las 18:07\nYo puedo después de las nueve.",
        ])
    #expect(messages.map(\.isFromUser) == [false, false])
}

/// 名前の右の時刻が時刻だけの形 (「10:42 AM」) で別の行として渡された時は、名前と時刻を 1 行の見出しにつなぎ、本文と 1 つの発言にすること。
/// 名前の段に並ばない時刻だけの行 (吹き出しの横に出る送信時刻) は除くこと
@Test func timeOnlyLineInSameRowAsNameIsJoinedIntoHeaderAndStandaloneTimeIsExcluded() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice", minX: 0.15, minY: 0.2, width: 0.12),
            RecognizedTextLine(text: "10:42 AM", boundingBox: CGRect(x: 0.29, y: 0.204, width: 0.14, height: 0.015)),
            textLine(text: "Hello", minX: 0.15, minY: 0.224, width: 0.15),
            textLine(text: "See you", minX: 0.08, minY: 0.4, width: 0.2),
            RecognizedTextLine(text: "10:45", boundingBox: CGRect(x: 0.4, y: 0.41, width: 0.08, height: 0.012)),
        ]).map(\.text) == ["Alice 10:42 AM\nHello", "See you"]
    )
}

/// 同じ発言の続きとみなす行間は高い方の行の高さより小さいこと: 高さ 0.02 どうしで行間 0.018 (0.9 倍) の 2 行は 1 つの発言にし、
/// 低く読まれた短い 2 行目 (高さ 0.012) も、上の行 (高さ 0.02) との行間 0.015 なら同じ発言にする (低い方の高さと比べると分かれる)
@Test func linesWithinTallerLineHeightContinueMessage() {
    #expect(
        extractMessages(lines: [
            textLine(text: "There is a market", minX: 0.08, minY: 0.3, width: 0.4),
            textLine(text: "near the river", minX: 0.08, minY: 0.338, width: 0.3),
            textLine(text: "They have bread and", minX: 0.08, minY: 0.5, width: 0.4),
            textLine(text: "coffee.", minX: 0.08, minY: 0.535, width: 0.1, height: 0.012),
        ]).map(\.text) == ["There is a market\nnear the river", "They have bread and\ncoffee."]
    )
}

/// 見出しのある画面で、見出しのすぐ下でない行は、数字を含み空白を除いて 4 文字以下 (「Rm12」) ならリアクションとして除き、
/// 5 文字 (「Gate5」) なら本文として残すこと (4 文字の境界の両側)
@Test func reactionCountBoundaryIsFourCharacters() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "Meet me at", minX: 0.15, minY: 0.224, width: 0.3),
            textLine(text: "Gate5", minX: 0.15, minY: 0.248, width: 0.1),
            textLine(text: "Rm12", minX: 0.15, minY: 0.272, width: 0.1),
            textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.4, width: 0.3),
            textLine(text: "OK", minX: 0.15, minY: 0.424, width: 0.1),
        ]).map(\.text) == ["Alice 10:42 AM\nMeet me at\nGate5", "Bob 10:45 AM\nOK"]
    )
}

/// グループのチャットで、吹き出しの上に出る小さな字の名前は、すぐ上の別の人の吹き出しとの行間が行の高さより狭くても、前の吹き出しにつながないこと。
/// 同じ左端に 2 つ以上ある名前の行は発言に含めず、名前の下の吹き出しだけを発言にすること (1 つだけの時は、名前の下の吹き出しと 1 つの発言にする)。
/// 吹き出しの中で低く読まれた短い行 (左端が下の行とそろう) は前の行の続きのままにする
@Test func groupSpeakerNameStartsNewMessage() {
    #expect(
        extractMessages(lines: [
            textLine(text: "早瀬 陸", minX: 0.143, minY: 0.24, width: 0.1, height: 0.0164),
            textLine(text: "コテージを予約するか、テント", minX: 0.163, minY: 0.274, width: 0.57, height: 0.0253),
            textLine(text: "にするか決めよう。", minX: 0.163, minY: 0.299, width: 0.37, height: 0.0253),
            textLine(text: "小野 蒼", minX: 0.143, minY: 0.3365, width: 0.1, height: 0.0164),
            textLine(text: "テントの方が楽しそうだと思い", minX: 0.163, minY: 0.3702, width: 0.57, height: 0.0253),
            textLine(text: "¿Probamos la panadería", minX: 0.158, minY: 0.6, width: 0.47, height: 0.0223),
            textLine(text: "nueva", minX: 0.164, minY: 0.631, width: 0.12, height: 0.0131),
            textLine(text: "cerca de la estación?", minX: 0.164, minY: 0.649, width: 0.41, height: 0.023),
        ]).map(\.text) == [
            "コテージを予約するか、テント\nにするか決めよう。", "テントの方が楽しそうだと思い",
            "¿Probamos la panadería\nnueva\ncerca de la estación?",
        ]
    )
    // 境界の外側: 下の本文が名前より 0.045 右から始まる行 (0.04 を超える) と、高さが前の行の 0.87 倍の行 (0.85 以上) は名前とみなさず、前の吹き出しの続きにする。
    // 内側の 0.035 右・0.84 倍の行は名前とみなして分ける
    #expect(
        extractMessages(lines: [
            textLine(text: "First bubble line", minX: 0.1, minY: 0.2, width: 0.5, height: 0.025),
            textLine(text: "Far name", minX: 0.1, minY: 0.236, width: 0.1, height: 0.0164),
            textLine(text: "body far right", minX: 0.145, minY: 0.264, width: 0.5, height: 0.025),
            textLine(text: "Second bubble line", minX: 0.1, minY: 0.4, width: 0.5, height: 0.025),
            textLine(text: "Tall name", minX: 0.1, minY: 0.436, width: 0.1, height: 0.02175),
            textLine(text: "body below tall", minX: 0.12, minY: 0.468, width: 0.5, height: 0.025),
            textLine(text: "Third bubble line", minX: 0.1, minY: 0.6, width: 0.5, height: 0.025),
            textLine(text: "Near name", minX: 0.1, minY: 0.636, width: 0.1, height: 0.021),
            textLine(text: "body near right", minX: 0.135, minY: 0.666, width: 0.5, height: 0.025),
        ]).map(\.text) == [
            "First bubble line\nFar name", "body far right", "Second bubble line\nTall name\nbody below tall", "Third bubble line",
            "Near name\nbody near right",
        ]
    )
}

/// 吹き出しのすぐ右に同じ段で並ぶ送信時刻は、1 行の吹き出しでも複数行の吹き出しの最後の行でも、本文につながず除くこと
/// (下に本文が続く行の右の時刻だけを見出しにつなぐため)
@Test func timeBesideBubbleIsNotJoinedIntoBody() {
    #expect(
        extractMessages(lines: [
            textLine(text: "See you", minX: 0.08, minY: 0.4, width: 0.2),
            RecognizedTextLine(text: "10:45", boundingBox: CGRect(x: 0.3, y: 0.404, width: 0.08, height: 0.012)),
            textLine(text: "Let's meet", minX: 0.08, minY: 0.5, width: 0.2),
            textLine(text: "at noon", minX: 0.08, minY: 0.524, width: 0.2),
            RecognizedTextLine(text: "10:46", boundingBox: CGRect(x: 0.3, y: 0.528, width: 0.08, height: 0.012)),
        ]).map(\.text) == ["See you", "Let's meet\nat noon"]
    )
    // 左の吹き出しのすぐ下に右の吹き出し (6% より右の 0.07 から始まる行) が続いても、左の吹き出しを見出しとみなさず時刻をつながない
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "Meet me at the station", boundingBox: CGRect(x: 0.08, y: 0.3, width: 0.52, height: 0.02)),
            RecognizedTextLine(text: "10:45", boundingBox: CGRect(x: 0.62, y: 0.304, width: 0.08, height: 0.012)),
            RecognizedTextLine(text: "Sure", boundingBox: CGRect(x: 0.15, y: 0.335, width: 0.5, height: 0.02)),
        ]).map(\.text) == ["Meet me at the station", "Sure"]
    )
    // 6% 以内の右 (0.05) から始まる行が続く時は見出しとみなし、時刻をつなぐ
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "Alice", boundingBox: CGRect(x: 0.1, y: 0.6, width: 0.12, height: 0.02)),
            RecognizedTextLine(text: "10:47", boundingBox: CGRect(x: 0.24, y: 0.604, width: 0.08, height: 0.012)),
            RecognizedTextLine(text: "Hello", boundingBox: CGRect(x: 0.15, y: 0.624, width: 0.15, height: 0.02)),
            RecognizedTextLine(text: "Bob", boundingBox: CGRect(x: 0.1, y: 0.7, width: 0.12, height: 0.02)),
            RecognizedTextLine(text: "10:48", boundingBox: CGRect(x: 0.24, y: 0.704, width: 0.08, height: 0.012)),
            RecognizedTextLine(text: "Hi", boundingBox: CGRect(x: 0.1, y: 0.724, width: 0.1, height: 0.02)),
        ]).map(\.text) == ["Alice 10:47\nHello", "Bob 10:48\nHi"]
    )
}

/// 同じ段にあっても、間が画面の幅の 5% の行はつなぎ、7% 離れた行はつながず別の発言にすること (間の境界 0.06 の両側)
@Test func linesInSameRowAreJoinedOnlyWhenGapIsWithinSixPercent() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Gap is", minX: 0.08, minY: 0.3, width: 0.2),
            textLine(text: "5 percent", minX: 0.33, minY: 0.3, width: 0.2),
            textLine(text: "Gap is", minX: 0.08, minY: 0.5, width: 0.2),
            textLine(text: "7 percent", minX: 0.35, minY: 0.502, width: 0.2),
        ]).map(\.text) == ["Gap is 5 percent", "Gap is", "7 percent"]
    )
}

/// 同じ段にあっても、左の行と画面の幅の 1% 重なる行はつなぎ、3% 重なる行はつながず別の発言にすること (重なりの境界 -0.02 の両側)
@Test func linesInSameRowAreJoinedOnlyWhenOverlapIsWithinTwoPercent() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Overlap is", minX: 0.08, minY: 0.3, width: 0.2),
            textLine(text: "1 percent", minX: 0.27, minY: 0.3, width: 0.2),
            textLine(text: "Overlap is", minX: 0.08, minY: 0.5, width: 0.2),
            textLine(text: "3 percent", minX: 0.25, minY: 0.502, width: 0.2),
        ]).map(\.text) == ["Overlap is 1 percent", "Overlap is", "3 percent"]
    )
}

/// 返信の数の英語の形は、大文字で始まっていても (「3 Replies」「1 Reply」) 発言に含めないこと
@Test func threadReplyCountLinesAreExcludedWhenCapitalized() {
    #expect(
        extractMessages(lines: [
            textLine(text: "3 Replies", minX: 0.15, minY: 0.2, width: 0.15),
            textLine(text: "1 Reply", minX: 0.15, minY: 0.3, width: 0.12),
            textLine(text: "3 Replies would be nice", minX: 0.15, minY: 0.4, width: 0.5),
        ]).map(\.text) == ["3 Replies would be nice"]
    )
}

/// すぐ右にあっても、上下の中心が行の高さの 4 割ずれた行はつなぎ、6 割ずれた行はつながず別の発言にすること
/// (上下の中心のずれの境界 0.5 の両側。行の高さは 0.02)
@Test func adjacentLinesAreJoinedOnlyWhenVerticalCentersAreWithinHalfLineHeight() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Offset is", minX: 0.08, minY: 0.3, width: 0.2),
            textLine(text: "40 percent", minX: 0.3, minY: 0.308, width: 0.2),
            textLine(text: "Offset is", minX: 0.08, minY: 0.5, width: 0.2),
            textLine(text: "60 percent", minX: 0.3, minY: 0.512, width: 0.2),
        ]).map(\.text) == ["Offset is 40 percent", "Offset is", "60 percent"]
    )
}

/// 時刻だけの行 (発言の横や下に出る送信時刻) は発言に含めず、時刻を含む文は発言として残すこと
@Test func timeOnlyLinesAreExcludedButSentencesWithTimeAreKept() {
    #expect(
        extractMessages(lines: [
            textLine(text: "10:42", minX: 0.08, minY: 0.2, width: 0.1),
            textLine(text: "See you at 10:30", minX: 0.08, minY: 0.3, width: 0.4),
            textLine(text: "10:42 AM", minX: 0.08, minY: 0.4, width: 0.15),
            textLine(text: "10:42 is fine", minX: 0.08, minY: 0.5, width: 0.3),
            textLine(text: "午後3:41", minX: 0.08, minY: 0.6, width: 0.15),
        ]).map(\.text) == ["See you at 10:30", "10:42 is fine"]
    )
}

/// 画面の上のバー (相手やチャンネルの名前) と下の入力欄にあたる帯にかかる行は発言に含めないこと。
/// 上は 0.12 より上の 0.11 の行を除き、帯から行の高さの半分 (0.01) 離れた 0.13 の行は残す。下は 0.9 にかかる 0.885 の行を除き、帯に収まる下端 0.885 の行は残す
@Test func linesInTopAndBottomBarsAreExcluded() {
    #expect(
        extractMessages(lines: [
            textLine(text: "#general", minX: 0.4, minY: 0.11, width: 0.2),
            textLine(text: "First message", minX: 0.08, minY: 0.13, width: 0.3),
            textLine(text: "Last message", minX: 0.08, minY: 0.865, width: 0.3),
            textLine(text: "Message #general", minX: 0.5, minY: 0.885, width: 0.4),
        ]).map(\.text) == ["First message", "Last message"]
    )
}

/// 上の帯から行の高さの半分 (0.01) より近い発言は、端で切れているかもしれないため返さないこと (帯から 0.009 の行を除き、0.011 の行は残す)。
/// 下は入力欄の帯に収まっていれば、帯のすぐ際 (帯まで 0.001) の一番新しい発言も返すこと
@Test func messagesTouchingTopEdgeAreExcludedButLatestMessageAtBottomIsKept() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Cut at top", minX: 0.08, minY: 0.129, width: 0.3),
            textLine(text: "Kept near top", minX: 0.6, minY: 0.131, width: 0.3),
            textLine(text: "Middle", minX: 0.08, minY: 0.5, width: 0.2),
            textLine(text: "Latest at bottom", minX: 0.08, minY: 0.879, width: 0.3),
        ]).map(\.text) == ["Kept near top", "Middle", "Latest at bottom"]
    )
}

/// 複数行の発言は、一番上の行が帯に近ければ、下の行が帯から離れていても発言ごと返さないこと (見えている下の行だけを渡さないため)
@Test func multiLineMessageWhoseFirstLineTouchesTopEdgeIsExcluded() {
    #expect(
        extractMessages(lines: [
            textLine(text: "beginning is hidden", minX: 0.08, minY: 0.125, width: 0.4),
            textLine(text: "and this line is visible", minX: 0.08, minY: 0.149, width: 0.4),
            textLine(text: "Next message", minX: 0.6, minY: 0.3, width: 0.3),
        ]).map(\.text) == ["Next message"]
    )
}

/// 名前と時刻の見出しが 2 つ以上ある画面で、行間が詰まって左端がそろっていても、見出しの前で別の発言に分けること。
/// 見出しが 1 つだけの画面では分けない (吹き出しの画面で、時刻で終わる本文を見出しとして扱わないため)
@Test func headersSplitMessagesOnlyWhenTwoOrMoreHeadersAreShown() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "Can you review my PR?", minX: 0.15, minY: 0.224, width: 0.45),
            textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.248, width: 0.28),
            textLine(text: "Sure", minX: 0.15, minY: 0.272, width: 0.1),
        ]).map(\.text) == ["Alice 10:42 AM\nCan you review my PR?", "Bob 10:45 AM\nSure"]
    )
    #expect(
        extractMessages(lines: [
            textLine(text: "Let's meet", minX: 0.08, minY: 0.2, width: 0.3),
            textLine(text: "at the station at 10:45", minX: 0.08, minY: 0.224, width: 0.4),
            textLine(text: "after lunch", minX: 0.08, minY: 0.248, width: 0.2),
        ]).map(\.text) == ["Let's meet\nat the station at 10:45\nafter lunch"]
    )
}

/// 見出しのある画面で、時刻で終わる本文の行 (「See you at 10:45」) のすぐ下に次の人の見出しが来ても、別の人の発言を 1 つにつながないこと
/// (時刻で終わる本文の行は見出しとみなされ、発言が分かれて渡る。つながるより外れが軽い側に倒す)
@Test func bodyLineEndingWithTimeDoesNotJoinNextSpeaker() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "See you at 10:45", minX: 0.15, minY: 0.224, width: 0.3),
            textLine(text: "Bob 10:50 AM", minX: 0.15, minY: 0.248, width: 0.3),
            textLine(text: "Sure", minX: 0.15, minY: 0.272, width: 0.1),
            textLine(text: "Carol 10:52 AM", minX: 0.15, minY: 0.4, width: 0.3),
            textLine(text: "OK", minX: 0.15, minY: 0.424, width: 0.1),
        ]).map(\.text) == ["Alice 10:42 AM", "See you at 10:45", "Bob 10:50 AM\nSure", "Carol 10:52 AM\nOK"]
    )
}

/// 見出しのある画面で、見出しのすぐ下の本文は、左端が 4% 以上 (0.05) ずれていても見出しの続きにすること
/// (アイコンの読み方で見出しの左端がずれるため)。見出しの無い画面では、左端のずれた行は別の発言のまま
@Test func bodyBelowHeaderContinuesEvenWithShiftedLeftEdge() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.1, minY: 0.2, width: 0.3),
            textLine(text: "Hello", minX: 0.15, minY: 0.224, width: 0.15),
            textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.3, width: 0.28),
            textLine(text: "Hi", minX: 0.15, minY: 0.324, width: 0.1),
        ]).map(\.text) == ["Alice 10:42 AM\nHello", "Bob 10:45 AM\nHi"]
    )
}

/// 見出しのある画面で、見出しの見えない一番上の本文 (見出しが上の帯に隠れた発言) と、本文の見えない一番下の見出しを返さないこと。
/// 見出しの無い画面の一番上の発言は返す
@Test func topBodyWithoutHeaderAndBottomHeaderWithoutBodyAreExcludedInHeadedChat() {
    #expect(
        extractMessages(lines: [
            textLine(text: "rest of an earlier message", minX: 0.15, minY: 0.15, width: 0.5),
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.3, width: 0.3),
            textLine(text: "Hello", minX: 0.15, minY: 0.324, width: 0.15),
            textLine(text: "Carol 10:44 AM", minX: 0.15, minY: 0.5, width: 0.3),
            textLine(text: "Hi", minX: 0.15, minY: 0.524, width: 0.1),
            textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.84, width: 0.28),
        ]).map(\.text) == ["Alice 10:42 AM\nHello", "Carol 10:44 AM\nHi"]
    )
    #expect(
        extractMessages(lines: [
            textLine(text: "rest of an earlier message", minX: 0.15, minY: 0.15, width: 0.5),
            textLine(text: "Hello", minX: 0.15, minY: 0.3, width: 0.15),
        ]).map(\.text) == ["rest of an earlier message", "Hello"]
    )
}

/// 見出しのある画面で、リアクションの数 (数字を含む 4 文字以下の行) と、発言の最後の行の返信の数 (数と 1 語) を発言に含めないこと。
/// 5 文字以上の数字を含む行 (「Room 12」) と、数と 2 語以上の行 (「5 more minutes」) は本文として残す
@Test func reactionsAndReplyCountsAreExcludedInHeadedChat() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "Bring 3 tents", minX: 0.15, minY: 0.224, width: 0.3),
            textLine(text: "3 respuestas", minX: 0.15, minY: 0.248, width: 0.2),
            textLine(text: "•2", minX: 0.15, minY: 0.3, width: 0.05),
            textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.4, width: 0.28),
            textLine(text: "Room 12", minX: 0.15, minY: 0.424, width: 0.15),
            textLine(text: "5 more minutes", minX: 0.15, minY: 0.448, width: 0.25),
        ]).map(\.text) == ["Alice 10:42 AM\nBring 3 tents", "Bob 10:45 AM\nRoom 12\n5 more minutes"]
    )
}

/// 吹き出しの中で時刻で終わって折り返した行 (「Meet at 10:45」の下に「near the gate」) が 1 つと、時刻で終わる 1 行の発言が一番下にある画面を、
/// 見出しのある画面として扱わず、一番上と一番下の発言を落とさないこと (見出しとみなす行が 1 つだけのため)
@Test func singleWrappedBubbleEndingWithTimeDoesNotMakeHeadedChat() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Hi there", minX: 0.08, minY: 0.2, width: 0.3),
            textLine(text: "Meet at 10:45", minX: 0.08, minY: 0.3, width: 0.3),
            textLine(text: "near the gate", minX: 0.08, minY: 0.324, width: 0.3),
            textLine(text: "See you at 11:00", minX: 0.08, minY: 0.5, width: 0.3),
        ]).map(\.text) == ["Hi there", "Meet at 10:45\nnear the gate", "See you at 11:00"]
    )
}

/// 入力欄の段に丸ごと入る文言は、左端が最後の発言とそろっていても発言にまとめず、最後の発言を落とさないこと
@Test func inputFieldTextAlignedWithLastMessageDoesNotDropIt() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Last message", minX: 0.08, minY: 0.865, width: 0.3),
            textLine(text: "Message #general", minX: 0.08, minY: 0.901, width: 0.4),
        ]).map(\.text) == ["Last message"]
    )
}

/// 入力欄の文言が下の帯 (0.9) にかかり、左端も行間も最後の発言の続きに見える時も、除くのは帯にかかる行だけで、最後の発言を落とさないこと。
/// 帯にちょうど収まる行 (下端 0.9) は発言に残し、少しでも帯にかかる行 (下端 0.901) は除く
@Test(arguments: [(0.88, "Last message\nMessage #general"), (0.881, "Last message"), (0.89, "Last message"), (0.899, "Last message")])
func inputFieldTextStraddlingBottomEdgeDoesNotDropLastMessage(inputFieldTextMinY: Double, expectedText: String) {
    #expect(
        extractMessages(lines: [
            textLine(text: "First message", minX: 0.08, minY: 0.5, width: 0.3),
            textLine(text: "Last message", minX: 0.08, minY: inputFieldTextMinY - 0.025, width: 0.3),
            textLine(text: "Message #general", minX: 0.08, minY: inputFieldTextMinY, width: 0.4),
        ]).map(\.text) == ["First message", expectedText]
    )
}

/// 下の帯にかかる入力欄の文言と同じ高さに、帯の中から始まる送るボタンの名前が並ぶ時も、最後の発言を落とさないこと
@Test func inputFieldTextStraddlingBottomEdgeBesideSendButtonDoesNotDropLastMessage() {
    #expect(
        extractMessages(lines: [
            textLine(text: "First message", minX: 0.08, minY: 0.5, width: 0.3),
            textLine(text: "Last message", minX: 0.08, minY: 0.865, width: 0.3),
            textLine(text: "Message #general", minX: 0.08, minY: 0.89, width: 0.4),
            textLine(text: "Send", minX: 0.8, minY: 0.901, width: 0.1),
        ]).map(\.text) == ["First message", "Last message"]
    )
}

/// 複数行の発言の一番下の行が下の帯にかかる時、その下に入力欄の文言が別にあれば、端で切れた発言として返さないこと。
/// 入力欄の文言が別に無ければ、帯にかかる行が入力欄の文言かもしれないため、発言ごとは落とさず、見えている上の行だけを返すこと
@Test func multiLineMessageStraddlingBottomEdgeIsDroppedOnlyWhenInputFieldTextIsBelow() {
    let firstMessageLine = textLine(text: "First message", minX: 0.08, minY: 0.5, width: 0.3)
    let bottomMessageLines = [
        textLine(text: "Are we still on for dinner", minX: 0.08, minY: 0.841, width: 0.5),
        textLine(text: "on Friday, or should we", minX: 0.08, minY: 0.865, width: 0.45),
        textLine(text: "move it to Saturday?", minX: 0.08, minY: 0.889, width: 0.4),
    ]
    #expect(
        extractMessages(lines: [firstMessageLine] + bottomMessageLines + [textLine(text: "Message #general", minX: 0.066, minY: 0.93, width: 0.4)]).map(\.text)
            == ["First message"]
    )
    #expect(
        extractMessages(lines: [firstMessageLine] + bottomMessageLines).map(\.text)
            == ["First message", "Are we still on for dinner\non Friday, or should we"]
    )
}

/// 時刻で終わる最後の発言のすぐ下に、下の帯にかかる入力欄の文言が来ても、最後の発言を見出しとみなさずに残すこと (吹き出しの画面と、見出しのある画面)
@Test func lastMessageEndingWithTimeAboveStraddlingInputFieldTextIsKept() {
    let bottomLines = [
        textLine(text: "See you at 11:00", minX: 0.15, minY: 0.865, width: 0.4),
        textLine(text: "Message #general", minX: 0.15, minY: 0.889, width: 0.4),
    ]
    #expect(
        extractMessages(lines: [textLine(text: "Hi there", minX: 0.15, minY: 0.5, width: 0.3)] + bottomLines).map(\.text) == ["Hi there", "See you at 11:00"]
    )
    #expect(
        extractMessages(
            lines: [
                textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.5, width: 0.3),
                textLine(text: "Can you review my PR?", minX: 0.15, minY: 0.524, width: 0.45),
                textLine(text: "Bob 10:52 AM", minX: 0.15, minY: 0.841, width: 0.28),
            ] + bottomLines
        ).map(\.text) == ["Alice 10:42 AM\nCan you review my PR?", "Bob 10:52 AM\nSee you at 11:00"]
    )
}

/// 見出しのある画面で、一番下の見出しの本文が下の帯にかかる時は、残った見出しだけを発言として返さないこと
@Test func headerWhoseBodyStraddlesBottomEdgeIsNotReturnedAlone() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.3, width: 0.3),
            textLine(text: "Can you review my PR?", minX: 0.15, minY: 0.324, width: 0.45),
            textLine(text: "Carol 10:45 AM", minX: 0.15, minY: 0.5, width: 0.3),
            textLine(text: "I can do it", minX: 0.15, minY: 0.524, width: 0.3),
            textLine(text: "Bob 10:52 AM", minX: 0.15, minY: 0.865, width: 0.28),
            textLine(text: "Sure", minX: 0.15, minY: 0.889, width: 0.1),
        ]).map(\.text) == ["Alice 10:42 AM\nCan you review my PR?", "Carol 10:45 AM\nI can do it"]
    )
}

/// 本文の見えている見出しが 1 つだけの画面で、一番下の見出しの本文が下の帯にかかる時も、上の発言の名前を失わないこと。
/// 見出しの名前と時刻が別々の行に読まれた時 (readsTimeSeparately) も同じにする
@Test(arguments: [false, true]) func headerNameIsKeptWhenLowerHeaderBodyStraddlesBottomEdge(readsTimeSeparately: Bool) {
    let messages = extractMessages(
        lines: [
            textLine(text: "Can you review my PR?", minX: 0.15, minY: 0.324, width: 0.45),
            textLine(text: "Sure", minX: 0.15, minY: 0.889, width: 0.1),
        ]
            + (readsTimeSeparately
                ? [
                    textLine(text: "Alice", minX: 0.15, minY: 0.3, width: 0.1),
                    textLine(text: "10:42 AM", minX: 0.27, minY: 0.3, width: 0.12),
                    textLine(text: "Bob", minX: 0.15, minY: 0.865, width: 0.08),
                    textLine(text: "10:52 AM", minX: 0.25, minY: 0.865, width: 0.12),
                ]
                : [
                    textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.3, width: 0.3),
                    textLine(text: "Bob 10:52 AM", minX: 0.15, minY: 0.865, width: 0.28),
                ]))
    #expect(messages.map(\.text) == ["Alice 10:42 AM\nCan you review my PR?", readsTimeSeparately ? "Bob" : "Bob 10:52 AM"])
    #expect(messages.map(\.speakerName) == ["Alice", nil])
}

/// グループのチャットで、一番下の吹き出しの本文が下の帯にかかる時も、その上の名前の行を前の発言に混ぜず、上の発言の名前も失わないこと。
/// 帯にかかるアイコンの頭文字 (「早」) が名前と本文の間に読まれた時 (showsIcon) も同じにする
@Test(arguments: [false, true]) func groupSpeakerNameAboveBodyStraddlingBottomEdgeIsNotJoinedIntoPreviousMessage(showsIcon: Bool) {
    let messages = extractMessages(
        lines: [
            textLine(text: "森川 遥", minX: 0.143, minY: 0.3, width: 0.1, height: 0.0164),
            textLine(text: "駅で待ち合わせよう。", minX: 0.163, minY: 0.335, width: 0.4, height: 0.022),
            textLine(text: "切符は買っておくね。", minX: 0.163, minY: 0.825, width: 0.4, height: 0.022),
            textLine(text: "早瀬 陸", minX: 0.143, minY: 0.855, width: 0.1, height: 0.0164),
            textLine(text: "ありがとう。", minX: 0.163, minY: 0.893, width: 0.3, height: 0.022),
        ] + (showsIcon ? [textLine(text: "早", minX: 0.04, minY: 0.865, width: 0.07, height: 0.04)] : []))
    #expect(messages.map(\.text) == ["駅で待ち合わせよう。", "切符は買っておくね。"])
    #expect(messages.map(\.speakerName) == ["森川 遥", nil])
}

/// 時刻で終わる 1 行の発言 (「Let's meet at 10:45」) は、すぐ下に本文が続かないため見出しとみなさないこと。
/// 吹き出しの画面にそうした発言が 2 つあっても、見出しのある画面として一番上の発言を落とさない
@Test func messagesEndingWithTimeAreNotHeadersWithoutBodyBelow() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Let's meet at 10:45", minX: 0.08, minY: 0.3, width: 0.4),
            textLine(text: "See you at 11:00", minX: 0.08, minY: 0.5, width: 0.4),
            textLine(text: "Bye", minX: 0.08, minY: 0.6, width: 0.2),
        ]).map(\.text) == ["Let's meet at 10:45", "See you at 11:00", "Bye"]
    )
}

/// 見出しのある画面で、見出しのすぐ下の短い本文 (「10分」「5 minutes」) は、リアクションの数や返信の数に似ていても本文として残すこと
@Test func shortBodyRightBelowHeaderIsKeptInHeadedChat() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "10分", minX: 0.15, minY: 0.224, width: 0.1),
            textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.3, width: 0.3),
            textLine(text: "5 minutes", minX: 0.15, minY: 0.324, width: 0.2),
            textLine(text: "Carol 10:46 AM", minX: 0.15, minY: 0.4, width: 0.3),
            textLine(text: "Sure", minX: 0.15, minY: 0.424, width: 0.1),
            textLine(text: "•2", minX: 0.15, minY: 0.45, width: 0.05),
        ]).map(\.text) == ["Alice 10:42 AM\n10分", "Bob 10:45 AM\n5 minutes", "Carol 10:46 AM\nSure"]
    )
}

/// 吹き出しの画面 (見出しが無い) では、数字を含む短い発言 (「10分」) と数と 1 語の発言 (「5 minutes」) を残すこと
@Test func shortMessagesWithNumbersAreKeptInBubbleChat() {
    #expect(
        extractMessages(lines: [
            textLine(text: "10分", minX: 0.08, minY: 0.2, width: 0.1),
            textLine(text: "5 minutes", minX: 0.6, minY: 0.3, width: 0.2),
        ]).map(\.text) == ["10分", "5 minutes"]
    )
}

/// 時刻だけの行のすぐ上に右端をそろえて積まれた短い印 (吹き出しの横の既読の印) は、どの言語でも発言に含めないこと。
/// 横に吹き出しの行が並ぶ印でも、右端が 1.5% より大きくずれた行 (「Read」は 1.6%、「Done」は 1.4% で境界の両側)、
/// 時刻の上端との間が 0.02 より大きい行 (「Nope」は 0.021、「Seen」は 0.019 で境界の両側) は残す。
/// 横に吹き出しの行が並んでも時刻の幅の 2 倍より広い行 (「Long mark」は 2.1 倍) と、横に吹き出しの行が並ばない行
/// (吹き出しの中の右下に時刻がある画面の本文「Bonjour, …」「Merci」) も残す
@Test func marksStackedOnTimeAreExcludedInAnyLanguage() {
    /// 左端 minX・上端 minY の位置に、時刻だけの行「9:07」を作る
    func time(minX: Double, minY: Double) -> RecognizedTextLine {
        RecognizedTextLine(text: "9:07", boundingBox: CGRect(x: minX, y: minY, width: 0.065, height: 0.013))
    }
    /// 右端 maxX・上端 minY の位置に、既読の印の行 (text) を作る
    func mark(text: String, maxX: Double, minY: Double) -> RecognizedTextLine {
        RecognizedTextLine(text: text, boundingBox: CGRect(x: maxX - 0.06, y: minY, width: 0.06, height: 0.017))
    }
    #expect(
        extractMessages(lines: [
            mark(text: "Leído", maxX: 0.3, minY: 0.2), time(minX: 0.235, minY: 0.219),
            textLine(text: "Vale", minX: 0.35, minY: 0.205, width: 0.1),
            mark(text: "Lu", maxX: 0.3, minY: 0.4), time(minX: 0.235, minY: 0.419),
            textLine(text: "OK", minX: 0.35, minY: 0.405, width: 0.1),
            mark(text: "Read", maxX: 0.316, minY: 0.6), time(minX: 0.235, minY: 0.619),
            textLine(text: "Yes", minX: 0.35, minY: 0.605, width: 0.1),
            mark(text: "Done", maxX: 0.314, minY: 0.65), time(minX: 0.235, minY: 0.669),
            textLine(text: "Fine", minX: 0.35, minY: 0.655, width: 0.1),
            mark(text: "Nope", maxX: 0.3, minY: 0.7), time(minX: 0.235, minY: 0.738),
            textLine(text: "Wait", minX: 0.35, minY: 0.705, width: 0.1),
            mark(text: "Seen", maxX: 0.3, minY: 0.75), time(minX: 0.235, minY: 0.786),
            textLine(text: "Go", minX: 0.35, minY: 0.755, width: 0.1),
            RecognizedTextLine(text: "Long mark", boundingBox: CGRect(x: 0.163, y: 0.55, width: 0.137, height: 0.017)),
            time(minX: 0.235, minY: 0.569),
            textLine(text: "Next", minX: 0.33, minY: 0.555, width: 0.1),
            RecognizedTextLine(text: "Bonjour, votre vélo est réparé.", boundingBox: CGRect(x: 0.169, y: 0.8, width: 0.131, height: 0.017)),
            time(minX: 0.235, minY: 0.819),
            RecognizedTextLine(text: "Merci", boundingBox: CGRect(x: 0.171, y: 0.85, width: 0.129, height: 0.017)),
            time(minX: 0.235, minY: 0.869),
        ]).map(\.text) == ["Vale", "OK", "Long mark Next", "Read Yes", "Fine", "Nope Wait", "Go", "Bonjour, votre vélo est réparé.", "Merci"]
    )
}

/// アイコンの丸を読んだ大きな 1〜2 文字の行 (行の高さの中央値の 1.5 倍以上で、すぐ横に名前の行が並ぶ) は発言に含めないこと。
/// 同じ大きさでも 3 文字以上の行と、1.5 倍より低い 1〜2 文字の行は残す (本文の行の高さ 0.02 に対し、0.031 と 0.029 で境界の両側を置く)。
/// 横に何も並ばない大きな 1〜2 文字 (絵文字 1 つの発言)、横に既読の印と時刻だけが並ぶ大きな絵文字 (利用者の発言) と、
/// 横の行から画面の幅の 6% より離れた行も残す (間 0.05 と 0.07 で境界の両側を置く)
@Test func iconMarksAreExcluded() {
    /// 左端 minX・上端 minY・幅 width・高さ height の位置に、読み取った 1 行 (text) を作る
    func line(text: String, minX: Double = 0.08, minY: Double, width: Double = 0.1, height: Double) -> RecognizedTextLine {
        RecognizedTextLine(text: text, boundingBox: CGRect(x: minX, y: minY, width: width, height: height))
    }
    #expect(
        extractMessages(lines: [
            line(text: "First", minY: 0.15, height: 0.02),
            line(text: "Second", minY: 0.2, height: 0.02),
            line(text: "Third", minY: 0.25, height: 0.02),
            line(text: "●", minY: 0.3, height: 0.031), line(text: "Alice", minX: 0.23, minY: 0.305, height: 0.02),
            line(text: "Big", minY: 0.4, height: 0.031), line(text: "Bob", minX: 0.23, minY: 0.405, height: 0.02),
            line(text: "OK", minY: 0.5, height: 0.029), line(text: "Carol", minX: 0.23, minY: 0.505, height: 0.02),
            line(text: "👍", minY: 0.6, height: 0.031),
            line(text: "❤️", minX: 0.35, minY: 0.65, height: 0.031),
            RecognizedTextLine(text: "既読", boundingBox: CGRect(x: 0.27, y: 0.65, width: 0.05, height: 0.012)),
            RecognizedTextLine(text: "10:45", boundingBox: CGRect(x: 0.25, y: 0.664, width: 0.07, height: 0.012)),
            line(text: "■", minY: 0.7, height: 0.031), line(text: "Dave", minX: 0.25, minY: 0.705, height: 0.02),
            line(text: "Last", minY: 0.8, height: 0.02),
        ]).map(\.text) == ["First", "Second", "Third", "Alice", "Big Bob", "OK Carol", "👍", "❤️", "■", "Dave", "Last"]
    )
}

/// 渡した行の順に関係なく、発言を画面の上から下の順に返すこと
@Test func messagesAreReturnedFromTopToBottom() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Third", minX: 0.08, minY: 0.6, width: 0.2),
            textLine(text: "First", minX: 0.08, minY: 0.2, width: 0.2),
            textLine(text: "Second", minX: 0.08, minY: 0.4, width: 0.2),
        ]).map(\.text) == ["First", "Second", "Third"]
    )
}

/// 読み取れた行が無い時は、発言を 1 つも返さないこと
@Test func noLinesGiveNoMessages() {
    #expect(extractMessages(lines: []).isEmpty)
}

/// トークの一覧の画面 (名前の行の右端に日付があり、下に最後の発言が続く項目が 3 つ以上並ぶ) からは発言を 1 つも返さないこと。
/// 項目が 2 つだけの時は、行を発言として返すこと
@Test func conversationListScreenGivesNoMessagesButTwoEntriesAreKept() {
    let entries = { (minYs: [Double]) in
        minYs.flatMap {
            [
                textLine(text: "Nora Whitfield", minX: 0.2, minY: $0, width: 0.25),
                textLine(text: "Yesterday", minX: 0.83, minY: $0, width: 0.13),
                textLine(text: "Can you review the mockups?", minX: 0.2, minY: $0 + 0.024, width: 0.6),
            ]
        }
    }
    #expect(extractMessages(lines: entries([0.19, 0.28, 0.37])).isEmpty)
    #expect(!extractMessages(lines: entries([0.19, 0.28])).isEmpty)
}

/// 行の末尾の編集済みの印 (英語・日本語・スペイン語・フランス語。半角と全角の括弧) は発言の文から除き、印だけの行は発言に含めず、文の途中の「(edited)」は残すこと
@Test func editedMarksAreRemovedFromLineEndsButKeptInsideSentences() {
    #expect(
        extractMessages(lines: [
            textLine(text: "I moved the meeting point. (edited)", minX: 0.08, minY: 0.2, width: 0.6),
            textLine(text: "(edited)", minX: 0.08, minY: 0.3, width: 0.1),
            textLine(text: "集合場所を変えました。（編集済み）", minX: 0.08, minY: 0.4, width: 0.6),
            textLine(text: "I (edited) the doc yesterday", minX: 0.08, minY: 0.5, width: 0.5),
            textLine(text: "Cambié el punto de encuentro. (editado)", minX: 0.08, minY: 0.6, width: 0.6),
            textLine(text: "J'ai changé le point de rendez-vous. (modifié)", minX: 0.08, minY: 0.7, width: 0.6),
        ]).map(\.text) == [
            "I moved the meeting point.", "集合場所を変えました。", "I (edited) the doc yesterday", "Cambié el punto de encuentro.",
            "J'ai changé le point de rendez-vous.",
        ]
    )
}

/// 名前の行と同じ段に行があり下に発言が続く項目が 3 つあっても、同じ段の行の右端が画面の右端に寄っていない時、同じ段の行が名前のすぐ右から始まる時、
/// 名前の行の上に続く行がある時は、トークの一覧の画面とみなさず行を発言として返すこと
@Test func entriesAreNotConversationListWhenDateIsNotAtRightEdgeOrAdjacentOrNameIsNotFirstLine() {
    let entries = { (minYs: [Double], nameWidth: Double, dateMinX: Double, dateWidth: Double, hasLineAbove: Bool) in
        minYs.flatMap { minY in
            (hasLineAbove ? [textLine(text: "Pinned", minX: 0.2, minY: minY - 0.024, width: 0.2)] : []) + [
                textLine(text: "Nora Whitfield", minX: 0.2, minY: minY, width: nameWidth),
                textLine(text: "12/1/26", minX: dateMinX, minY: minY, width: dateWidth),
                textLine(text: "Can you review the mockups?", minX: 0.2, minY: minY + 0.024, width: 0.6),
            ]
        }
    }
    #expect(extractMessages(lines: entries([0.19, 0.28, 0.37], 0.25, 0.7, 0.13, false)).count == 9)
    #expect(
        extractMessages(lines: entries([0.19, 0.28, 0.37], 0.65, 0.87, 0.1, false)).map(\.text)
            == Array(repeating: "Nora Whitfield 12/1/26\nCan you review the mockups?", count: 3)
    )
    #expect(extractMessages(lines: entries([0.19, 0.29, 0.39], 0.25, 0.83, 0.13, true)).count == 9)
}

/// 名前の右端に日付があり下に発言が続く項目が 3 つあっても、名前の左端がそろわない時と、日付の右端がそろわない時は、
/// トークの一覧の画面とみなさず行を発言として返すこと
@Test func entriesWithMisalignedNamesOrDatesAreNotConversationList() {
    let entries = { (nameMinXs: [Double], dateMinXs: [Double]) in
        zip([0.19, 0.28, 0.37], zip(nameMinXs, dateMinXs)).flatMap { minY, minXs in
            [
                textLine(text: "Nora Whitfield", minX: minXs.0, minY: minY, width: 0.25),
                textLine(text: "12/1/26", minX: minXs.1, minY: minY, width: 0.13),
                textLine(text: "Can you review the mockups?", minX: minXs.0, minY: minY + 0.024, width: 0.6),
            ]
        }
    }
    #expect(extractMessages(lines: entries([0.2, 0.25, 0.3], [0.83, 0.83, 0.83])).count == 9)
    #expect(extractMessages(lines: entries([0.2, 0.2, 0.2], [0.83, 0.8, 0.77])).count == 9)
}

/// アプリのアイコンの名前が格子に並ぶ画面 (4 つ以上の離れた行が並ぶ段が 2 つ以上あり、列の位置がそろう) からは発言を 1 つも返さないこと。
/// 離れた行が並ぶ段が 1 つだけの時は、行を発言として返すこと
@Test func iconGridScreenGivesNoMessagesButSingleRowIsKept() {
    let iconNameRow = { (minY: Double, names: [String]) in
        zip(names, [0.09, 0.33, 0.56, 0.78]).map { textLine(text: $0, minX: $1, minY: minY, width: 0.12) }
    }
    #expect(
        extractMessages(
            lines: iconNameRow(0.37, ["Messages", "Calendar", "Photos", "Camera"]) + iconNameRow(0.5, ["Mail", "Clock", "Maps", "Weather"])
        ).isEmpty
    )
    #expect(
        Set(extractMessages(lines: iconNameRow(0.37, ["Messages", "Calendar", "Photos", "Camera"])).map(\.text))
            == ["Messages", "Calendar", "Photos", "Camera"]
    )
}

/// キーボードが映っている時 (1 文字の語が並ぶ段が 2 つ以上ある) は、キーと、その上の変換の候補・入力欄の文を発言に含めないこと。
/// 1 文字の語が並ぶ段が 1 つだけの時は、キーボードとみなさず発言として残すこと
@Test func keyboardAndComposerAboveItAreExcludedOnlyWhenKeyRowsRepeat() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Sounds good", minX: 0.08, minY: 0.5, width: 0.3),
            textLine(text: "Message #general", minX: 0.07, minY: 0.569, width: 0.37),
            textLine(text: "The", minX: 0.45, minY: 0.623, width: 0.08),
            textLine(text: "Q W E R T Y U I O P", minX: 0.03, minY: 0.688, width: 0.93),
            textLine(text: "A S D F G H J K L", minX: 0.08, minY: 0.75, width: 0.85),
            textLine(text: "Z X C V B N M", minX: 0.18, minY: 0.813, width: 0.65),
            textLine(text: "space", minX: 0.44, minY: 0.87, width: 0.12),
        ]).map(\.text) == ["Sounds good"]
    )
    #expect(
        extractMessages(lines: [
            textLine(text: "A B C", minX: 0.08, minY: 0.3, width: 0.15),
            textLine(text: "Message me later", minX: 0.08, minY: 0.5, width: 0.4),
        ]).map(\.text) == ["A B C", "Message me later"]
    )
}

/// 吹き出しの上の名前だけの行の候補にならない形 (下の発言の左端が画面の幅の 4% を超えて右・下の発言との間が行の高さの 2 倍を超える) は、
/// 同じ左端に 2 つあっても発言として残すこと
@Test func linesAboveBubblesAreKeptWhenNotSpeakerNameLabelCandidates() {
    let lines = { (names: [[String]], bubbleMinX: Double, bubbleOffset: Double) in
        zip(names, [0.2, 0.3]).flatMap { nameLines, minY in
            nameLines.enumerated().map {
                RecognizedTextLine(text: $1, boundingBox: CGRect(x: 0.14, y: minY + 0.016 * Double($0), width: 0.18, height: 0.013))
            } + [textLine(text: "Camping sounds fun", minX: bubbleMinX, minY: minY + bubbleOffset, width: 0.4)]
        }
    }
    #expect(
        extractMessages(lines: lines([["Aiko Brandt"], ["Sam Rivera"]], 0.19, 0.034)).map(\.text)
            == ["Aiko Brandt", "Camping sounds fun", "Sam Rivera", "Camping sounds fun"]
    )
    #expect(
        extractMessages(lines: lines([["Aiko Brandt"], ["Sam Rivera"]], 0.16, 0.045)).map(\.text)
            == ["Aiko Brandt", "Camping sounds fun", "Sam Rivera", "Camping sounds fun"]
    )
}

/// 1 文字の語が 3 つあっても段の語の半分以下の時と、段の語がすべて 1 文字でも 2 つだけの時は、段が 2 つあってもキーボードとみなさず発言として残すこと
@Test func rowsAreNotKeyRowsWhenSingleLettersAreHalfOrFewerOrOnlyTwo() {
    #expect(
        extractMessages(lines: [
            textLine(text: "A B C one two three", minX: 0.08, minY: 0.3, width: 0.6),
            textLine(text: "D E F four five six", minX: 0.08, minY: 0.4, width: 0.6),
        ]).map(\.text) == ["A B C one two three", "D E F four five six"]
    )
    #expect(
        extractMessages(lines: [
            textLine(text: "A B", minX: 0.08, minY: 0.3, width: 0.1),
            textLine(text: "C D", minX: 0.08, minY: 0.4, width: 0.1),
        ]).map(\.text) == ["A B", "C D"]
    )
}

/// 4 つの行が並ぶ段が 2 つあり列の位置がそろっていても、行がすぐ右の行に続いている時 (1 つの文が分かれて読まれた行) は、
/// アプリのアイコンの画面とみなさず、段ごとに 1 つの発言として返すこと
@Test func rowsOfAdjacentWordsAreNotIconGrid() {
    #expect(
        extractMessages(
            lines: [0.37, 0.5].flatMap { minY in
                zip(["Are", "you", "free", "today"], [0.05, 0.27, 0.49, 0.71]).map { textLine(text: $0, minX: $1, minY: minY, width: 0.2) }
            }
        ).map(\.text) == ["Are you free today", "Are you free today"]
    )
}

/// 4 つの離れた行が並ぶ段が 2 つあっても、列の位置がそろわない時は、アプリのアイコンの画面とみなさず行を発言として返すこと
@Test func rowsWithMisalignedColumnsAreNotIconGrid() {
    #expect(
        extractMessages(
            lines: zip(["Messages", "Calendar", "Photos", "Camera"], [0.09, 0.33, 0.56, 0.78]).map { textLine(text: $0, minX: $1, minY: 0.37, width: 0.12) }
                + zip(["Mail", "Clock", "Maps", "Weather"], [0.03, 0.25, 0.47, 0.69]).map { textLine(text: $0, minX: $1, minY: 0.5, width: 0.12) }
        ).count == 8
    )
}

/// キーボードより上に 1 文字の語が並んだ発言 (「A B C」) があっても、キーの段として数えず、その発言とキーボードより上の発言を残すこと
@Test func singleLetterMessageAboveKeyboardIsKept() {
    #expect(
        extractMessages(lines: [
            textLine(text: "A B C", minX: 0.08, minY: 0.3, width: 0.15),
            textLine(text: "Sounds good", minX: 0.08, minY: 0.5, width: 0.3),
            textLine(text: "Message #general", minX: 0.07, minY: 0.569, width: 0.37),
            textLine(text: "Q W E R T Y U I O P", minX: 0.03, minY: 0.688, width: 0.93),
            textLine(text: "A S D F G H J K L", minX: 0.08, minY: 0.75, width: 0.85),
            textLine(text: "Z X C V B N M", minX: 0.18, minY: 0.813, width: 0.65),
        ]).map(\.text) == ["A B C", "Sounds good"]
    )
}

/// 吹き出しの上の名前だけの行 (1 行だけで、すぐ下の発言が少し右から始まる) は、同じ左端に 2 つ以上ある時は発言に含めず、1 つだけの時は残すこと
@Test func speakerNameLabelsAboveBubblesAreExcludedOnlyWhenRepeated() {
    let labeledBubbles = [
        RecognizedTextLine(text: "Aiko Brandt", boundingBox: CGRect(x: 0.14, y: 0.2, width: 0.18, height: 0.013)),
        textLine(text: "Should we book the cabin?", minX: 0.16, minY: 0.234, width: 0.5),
        RecognizedTextLine(text: "Sam Rivera", boundingBox: CGRect(x: 0.14, y: 0.3, width: 0.17, height: 0.013)),
        textLine(text: "Camping sounds fun", minX: 0.16, minY: 0.334, width: 0.4),
    ]
    #expect(extractMessages(lines: labeledBubbles).map(\.text) == ["Should we book the cabin?", "Camping sounds fun"])
    #expect(extractMessages(lines: Array(labeledBubbles.prefix(2))).map(\.text) == ["Aiko Brandt", "Should we book the cabin?"])
}

/// 吹き出しの上の名前だけの行の候補が 2 つあっても、左端が画面の幅の 1% を超えてずれている時は、発言として残すこと
@Test func speakerNameLabelsWithDifferentLeftEdgesAreKept() {
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "Aiko Brandt", boundingBox: CGRect(x: 0.14, y: 0.2, width: 0.18, height: 0.013)),
            textLine(text: "Should we book the cabin?", minX: 0.16, minY: 0.234, width: 0.5),
            RecognizedTextLine(text: "Sam Rivera", boundingBox: CGRect(x: 0.155, y: 0.3, width: 0.17, height: 0.013)),
            textLine(text: "Camping sounds fun", minX: 0.175, minY: 0.334, width: 0.4),
        ]).map(\.text) == ["Aiko Brandt", "Should we book the cabin?", "Sam Rivera", "Camping sounds fun"]
    )
}

/// 見出しで発言が始まる画面で、本文の無い見出し (リアクションだけの発言の見出し) は、同じ名前の見出しが本文付きで画面にある時は発言に含めないこと。
/// 時刻で終わる本文の最後の行 (時刻より前の文字が、本文付きの見出しのどれとも違う行) は、発言に残すこと
@Test func headedChatExcludesBodylessHeaderOnlyWhenNameMatchesHeaderWithBody() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "Count me in", minX: 0.15, minY: 0.224, width: 0.3),
            textLine(text: "Alice 10:44 AM", minX: 0.15, minY: 0.27, width: 0.3),
            textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.36, width: 0.28),
            textLine(text: "Me too", minX: 0.15, minY: 0.384, width: 0.2),
        ]).map(\.text) == ["Alice 10:42 AM\nCount me in", "Bob 10:45 AM\nMe too"]
    )
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "Can we meet", minX: 0.15, minY: 0.224, width: 0.3),
            textLine(text: "tomorrow at 10:30", minX: 0.15, minY: 0.248, width: 0.35),
            textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.3, width: 0.28),
            textLine(text: "Sure", minX: 0.15, minY: 0.324, width: 0.1),
        ]).map(\.text) == ["Alice 10:42 AM\nCan we meet\ntomorrow at 10:30", "Bob 10:45 AM\nSure"]
    )
}

/// 名前だけの行を除いても、名前を挟んで並ぶ別の人の吹き出しを 1 つの発言につながないこと
/// (名前の行を挟んだ吹き出しどうしの間は 0.018 で、行の高さ 0.03 より狭い)
@Test func bubblesAroundExcludedSpeakerNameLabelStaySeparate() {
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "Aiko Brandt", boundingBox: CGRect(x: 0.14, y: 0.2, width: 0.18, height: 0.01)),
            RecognizedTextLine(text: "Should we book the cabin?", boundingBox: CGRect(x: 0.16, y: 0.214, width: 0.5, height: 0.03)),
            RecognizedTextLine(text: "Sam Rivera", boundingBox: CGRect(x: 0.14, y: 0.248, width: 0.17, height: 0.01)),
            RecognizedTextLine(text: "Camping sounds fun", boundingBox: CGRect(x: 0.16, y: 0.262, width: 0.4, height: 0.03)),
        ]).map(\.text) == ["Should we book the cabin?", "Camping sounds fun"]
    )
}

/// キーボードの間の段を読み落として、キーの段が 2 段ぶん離れた 2 つだけの時も、キーボードより上の発言を除かず、入力欄の文と変換の候補は除くこと
@Test func messageAboveKeyboardIsKeptWhenMiddleKeyRowIsNotRead() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Sounds good", minX: 0.08, minY: 0.5, width: 0.3),
            textLine(text: "Message #general", minX: 0.07, minY: 0.569, width: 0.37),
            textLine(text: "The", minX: 0.45, minY: 0.623, width: 0.08),
            textLine(text: "Q W E R T Y U I O P", minX: 0.03, minY: 0.688, width: 0.93),
            textLine(text: "Z X C V B N M", minX: 0.18, minY: 0.813, width: 0.65),
        ]).map(\.text) == ["Sounds good"]
    )
}

/// 1 つの行が 2 つに分かれて読まれた時、段をつないだ後の行の途中になる「(edited)」は残すこと
@Test func editedMarkInsideSentenceIsKeptWhenLineIsReadInTwoParts() {
    #expect(
        extractMessages(lines: [
            textLine(text: "I (edited)", minX: 0.08, minY: 0.3, width: 0.2),
            textLine(text: "the doc yesterday", minX: 0.3, minY: 0.3, width: 0.35),
        ]).map(\.text) == ["I (edited) the doc yesterday"]
    )
}

/// 本文の無い見出しは、時刻が「a.m.」の書き方でも、同じ名前の見出しが本文付きで画面にある時は発言に含めないこと
@Test func headedChatExcludesBodylessHeaderWithDottedMeridiem() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 a.m.", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "Count me in", minX: 0.15, minY: 0.224, width: 0.3),
            textLine(text: "Alice 10:44 a.m.", minX: 0.15, minY: 0.27, width: 0.3),
            textLine(text: "Bob 10:45 a.m.", minX: 0.15, minY: 0.36, width: 0.28),
            textLine(text: "Me too", minX: 0.15, minY: 0.384, width: 0.2),
        ]).map(\.text) == ["Alice 10:42 a.m.\nCount me in", "Bob 10:45 a.m.\nMe too"]
    )
}

/// 左の吹き出しと同じ段に右の吹き出しの長い文が 3 組並んでいても (右の行が日付の幅より広い)、トークの一覧の画面とみなさず発言を返すこと
@Test func alignedBubbleRowsWithWideRightLinesAreNotConversationList() {
    #expect(
        !extractMessages(
            lines: [0.2, 0.35, 0.5].flatMap { minY in
                [
                    textLine(text: "Are you coming", minX: 0.15, minY: minY, width: 0.3),
                    textLine(text: "to the party tonight?", minX: 0.15, minY: minY + 0.024, width: 0.4),
                    textLine(text: "Yes, I will be there", minX: 0.61, minY: minY, width: 0.35),
                ]
            }
        ).isEmpty
    )
}

/// 左の 2 行の吹き出しの 1 行目と同じ段に、右に寄った短い吹き出し (日付の幅以下の行。数字だけの返事を含む) が 3 組並んでいても、
/// トークの一覧の画面とみなさず、すべての行を発言として返し、右の吹き出しを利用者の発言とすること
@Test(arguments: [("OK", 0.85), ("OK", 0.86), ("10", 0.85)])
func alignedBubbleRowsWithNarrowRightLinesAreNotConversationList(replyText: String, replyMinX: Double) {
    let messages = extractMessages(
        lines: [0.2, 0.35, 0.5].flatMap { minY in
            [
                textLine(text: "Are you coming", minX: 0.15, minY: minY, width: 0.3),
                textLine(text: "to the party tonight?", minX: 0.15, minY: minY + 0.024, width: 0.4),
                textLine(text: replyText, minX: replyMinX, minY: minY, width: 0.08),
            ]
        }
    )
    #expect(
        messages.flatMap { $0.text.split(separator: "\n").map(String.init) }.sorted()
            == ["Are you coming", "to the party tonight?", replyText].flatMap { Array(repeating: $0, count: 3) }.sorted()
    )
    #expect(messages.filter(\.isFromUser).map(\.text) == Array(repeating: replyText, count: 3))
}

/// 左の吹き出しと同じ段の右の短い吹き出しに、日付の語 (「Today」) が混ざる時と、すべての短い吹き出しが文の一部に日付の語を含む (「OK Friday」) 時と、小数 (「1.5」) が混ざる時と、右端の一部だけが画面の端に近い時も、
/// トークの一覧の画面とみなさず、すべての行を発言として返すこと
@Test(arguments: [(["OK", "Today", "OK"], [0.85, 0.85, 0.85]), (["OK", "OK", "OK"], [0.86, 0.875, 0.875]), (["OK Friday", "OK Monday", "OK Sunday"], [0.85, 0.85, 0.85]), (["OK", "1.5", "OK"], [0.85, 0.85, 0.85])])
func bubbleRowsWithOneDateWordOrOneEdgeRightLineAreNotConversationList(replyTexts: [String], replyMinXs: [Double]) {
    let messages = extractMessages(
        lines: zip([0.2, 0.35, 0.5], zip(replyTexts, replyMinXs)).flatMap { minY, reply in
            [
                textLine(text: "Are you coming", minX: 0.15, minY: minY, width: 0.3),
                textLine(text: "to the party tonight?", minX: 0.15, minY: minY + 0.024, width: 0.4),
                textLine(text: reply.0, minX: reply.1, minY: minY, width: 0.08),
            ]
        }
    )
    #expect(messages.filter(\.isFromUser).map(\.text) == replyTexts)
    #expect(
        messages.filter { !$0.isFromUser }.flatMap { $0.text.split(separator: "\n").map(String.init) }.sorted()
            == ["Are you coming", "to the party tonight?"].flatMap { Array(repeating: $0, count: 3) }.sorted()
    )
}

/// 左の吹き出しと同じ段の右の短い吹き出しの返事に、日付の語 (「昨日」) と経った時間 (「2d」) のほかに日付と読めない返事が 1 つ混ざる時は、
/// それが経った時間の形で始まるだけの文 (「2 dogs」)・終わるだけの文 (「Not now」)・1 文字の曜日 (「月」)・「ago」「前」などの無い期間 (「5 min」「2時間」) でも、
/// トークの一覧の画面とみなさず、すべての返事を利用者の発言として返すこと
@Test(arguments: [
    "了解", "10", "2 dogs", "3h OK", "5 days", "Not now", "I have 2d", "OK 5m", "30s later", "月", "5 min", "1 hr", "2 sem",
    "30秒", "5分", "2時間", "3日", "2週間", "1か月", "1年", "3日前から", "たった今着いた", "Just now home", "3 days ago OK",
    "ahora mismo voy", "à l'instant même", "hace mucho", "il y a 2 ans déjà",
    "long ago", "apago", "a Santiago", "a mago", "hace un frío", "il y a un souci",
])
func bubbleRowsWithDateLikeReplyAreNotConversationList(replyText: String) {
    #expect(
        extractMessages(
            lines: zip([0.2, 0.35, 0.5], ["昨日", replyText, "2d"]).flatMap { minY, rowReplyText in
                [
                    textLine(text: "Are you coming", minX: 0.15, minY: minY, width: 0.3),
                    textLine(text: "to the party tonight?", minX: 0.15, minY: minY + 0.024, width: 0.4),
                    textLine(text: rowReplyText, minX: 0.85, minY: minY, width: 0.08),
                ]
            }
        ).filter(\.isFromUser).map(\.text) == ["昨日", replyText, "2d"]
    )
}

/// 左の吹き出しと同じ段の右の返事がすべて日付と読めても、右に寄った吹き出しの返事がほかに 1 つあれば (同じ段に左の吹き出しが無い時、続きの行の無い左の吹き出しがある時、1 文字で幅の狭い時、幅の広い時、右端が画面の幅のちょうど 90% の時)、
/// トークの一覧の画面とみなさず、すべての返事を利用者の発言として返すこと
@Test(arguments: [("OK", 0.85, 0.08, false), ("OK", 0.85, 0.08, true), ("I", 0.915, 0.015, false), ("See you at the station", 0.5, 0.43, false), ("See you at the station", 0.5, 0.4, false)])
func bubbleRowsWithAnotherRightReplyAreNotConversationList(replyText: String, replyMinX: Double, replyWidth: Double, hasLeftBubbleBeside: Bool) {
    #expect(
        extractMessages(
            lines: zip([0.2, 0.35, 0.5], ["2d", "3d", "5d"]).flatMap { minY, rowReplyText in
                [
                    textLine(text: "Are you coming", minX: 0.15, minY: minY, width: 0.3),
                    textLine(text: "to the party tonight?", minX: 0.15, minY: minY + 0.024, width: 0.4),
                    textLine(text: rowReplyText, minX: 0.85, minY: minY, width: 0.08),
                ]
            } + [textLine(text: replyText, minX: replyMinX, minY: 0.65, width: replyWidth)]
                + (hasLeftBubbleBeside ? [textLine(text: "Great", minX: 0.15, minY: 0.65, width: 0.1)] : [])
        ).filter(\.isFromUser).map(\.text) == ["2d", "3d", "5d", replyText]
    )
}

/// 日付の右端が画面の端から少し離れている一覧で、日付の下に未読の数が出ている時と、最後の発言が画面の右の端まで伸びる時と、最後の発言の右の部分が分かれて読まれた時も、発言を 1 つも返さないこと
@Test(arguments: [("Can you review", 0.4, "3", 0.88, 0.04), ("Can you review", 0.4, "99+", 0.86, 0.06), ("Can you review the mockups before Friday", 0.71, "3", 0.92, 0.015), ("Can you review the mockups", 0.4, "before Friday?", 0.62, 0.3)])
func conversationListWithTextBelowDatesGivesNoMessages(previewText: String, previewWidth: Double, rightText: String, rightMinX: Double, rightWidth: Double) {
    #expect(
        extractMessages(
            lines: zip([0.19, 0.28, 0.37], ["2d", "昨日", "Mon"]).flatMap { minY, dateText in
                [
                    textLine(text: "Nora Whitfield", minX: 0.2, minY: minY, width: 0.25),
                    textLine(text: dateText, minX: 0.79, minY: minY, width: 0.13),
                    textLine(text: previewText, minX: 0.2, minY: minY + 0.024, width: previewWidth),
                    textLine(text: rightText, minX: rightMinX, minY: minY + 0.024, width: rightWidth),
                ]
            }
        ).isEmpty
    )
}

/// 日付の右端が画面の端から少し離れている一覧に、右の端 (画面の幅の 90%) に届かない右寄りの文字 (タブなど) がある時と、右の端に届くが画面の左の半分から始まる文字がある時は、
/// その文字を右の吹き出しの返事とみなさず、発言を 1 つも返さないこと
@Test(arguments: [("Unread", 0.6, 0.15), ("Unread", 0.6, 0.29), ("Archived conversations", 0.49, 0.43)])
func conversationListWithTextOutsideRightReplyAreaGivesNoMessages(otherText: String, otherMinX: Double, otherWidth: Double) {
    #expect(
        extractMessages(
            lines: zip([0.19, 0.28, 0.37], ["2d", "昨日", "Mon"]).flatMap { minY, dateText in
                [
                    textLine(text: "Nora Whitfield", minX: 0.2, minY: minY, width: 0.25),
                    textLine(text: dateText, minX: 0.79, minY: minY, width: 0.13),
                    textLine(text: "Can you review the mockups?", minX: 0.2, minY: minY + 0.024, width: 0.6),
                ]
            } + [textLine(text: otherText, minX: otherMinX, minY: 0.5, width: otherWidth)]
        ).isEmpty
    )
}

/// 日付の右端がすべて画面の端に寄っている一覧 (右端 0.955) は、日付と読める行が 1 つも無くても、トークの一覧の画面とみなして発言を 1 つも返さないこと
@Test func conversationListWithUnreadableDatesAtScreenEdgeGivesNoMessages() {
    #expect(
        extractMessages(
            lines: [0.19, 0.28, 0.37].flatMap { minY in
                [
                    textLine(text: "Nora Whitfield", minX: 0.2, minY: minY, width: 0.25),
                    textLine(text: "Yesterdav", minX: 0.825, minY: minY, width: 0.13),
                    textLine(text: "Can you review the mockups?", minX: 0.2, minY: minY + 0.024, width: 0.6),
                ]
            }
        ).isEmpty
    )
}

/// 日付の右端が画面の端から少し離れている一覧 (日付の右に山形の印が並ぶ画面) でも、時刻か日付の形の行が 1 つある (読み違えて日付と読めない行が混ざっていてよい) か、
/// すべての行が日付と読めれば、トークの一覧の画面とみなして発言を 1 つも返さないこと
@Test(arguments: [
    ["9:18 AM", "Yesterday", "Yesterdav"], ["12/1/26", "Yesterday", "Yesterdav"], ["1.12.26", "Yesterday", "Yesterdav"], ["12月1日", "昨日", "Yesterdav"],
    ["Yesterday", "Tuesday", "Monday"], ["Dec 1", "Nov 30", "Nov 29"],
    ["昨日", "昨日", "昨日"], ["今日", "一昨日", "月曜日"], ["2d", "3d", "5d"], ["5m", "2h", "1w"], ["1y", "2 j", "now"],
    ["Just now", "5 min ago", "1 hr ago"], ["2h ago", "3d ago", "1w ago"], ["30m ago", "1y ago", "2D"],
    ["たった今", "3時間前", "2日前"], ["5分前", "2週間前", "1か月前"], ["1年前", "昨日", "2 日前"], ["1ヶ月前", "1カ月前", "1ヵ月前"],
    ["Yesterday", "Mon", "SAT"], ["Ayer", "lunes", "mié."], ["Hier", "lundi", "mar."], ["Aujourd'hui", "Aujourd’hui", "il y a 2 j"],
    ["il y a 5 min", "il y a 3 h", "il y a 1 sem."], ["hoy", "hace 2 d", "hace 1 sem"],
    ["ahora", "ahora mismo", "ayer"], ["maintenant", "à l'instant", "à l’instant"],
    ["1mo", "1mo ago", "an hour ago"], ["3 days ago", "2 hours ago", "a week ago"], ["30秒前", "1時間前", "3日前"],
    ["hace 3 días", "hace 2 meses", "hace una hora"], ["il y a 3 jours", "il y a 2 ans", "il y a une heure"],
    ["30 seconds ago", "a minute ago", "5 mins ago"], ["2 months ago", "a year ago", "2 yrs ago"], ["30 secs ago", "2 wks ago", "3 hrs ago"],
    ["1 second ago", "5 minutes ago", "a day ago"], ["2 weeks ago", "a month ago", "3 years ago"], ["5s ago", "1 yr ago", "1 sec ago"],
    ["30s", "45 s", "1ケ月前"], ["hace 5 s", "hace 5 m", "hace 5 h"], ["hace 5 seg", "hace 5 min", "hace 10 segundos"],
    ["hace 5 minutos", "hace 2 semanas", "hace un año"], ["il y a 5 s", "il y a 5 m", "il y a 10 secondes"],
    ["il y a 5 minutes", "il y a 2 semaines", "il y a 2 mois"], ["il y a un an", "il y a une seconde", "il y a 1 heure"],
])
func conversationListWithInsetDatesGivesNoMessages(dateTexts: [String]) {
    #expect(
        extractMessages(
            lines: zip([0.19, 0.28, 0.37], dateTexts).flatMap { minY, dateText in
                [
                    textLine(text: "Nora Whitfield", minX: 0.2, minY: minY, width: 0.25),
                    textLine(text: dateText, minX: 0.79, minY: minY, width: 0.13),
                    textLine(text: "Can you review the mockups?", minX: 0.2, minY: minY + 0.024, width: 0.6),
                ]
            }
        ).isEmpty
    )
}

/// 1 文字の語が並んだ短い行 (横幅が画面の幅の 40% 未満) は、キーの段と同じ間隔で 3 つ並んでいてもキーボードとみなさず、上の発言と一緒に残すこと
@Test func narrowSingleLetterRowsAreNotKeyboard() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Sounds good", minX: 0.08, minY: 0.5, width: 0.15),
            textLine(text: "A B C", minX: 0.08, minY: 0.625, width: 0.15),
            textLine(text: "D E F", minX: 0.08, minY: 0.75, width: 0.15),
            textLine(text: "G H I", minX: 0.08, minY: 0.813, width: 0.15),
        ]).map(\.text) == ["Sounds good", "A B C", "D E F", "G H I"]
    )
}

/// URL の行のすぐ下の、少し右から始まる行 (リンク先の題と配信元) は発言に含めないこと。
/// URL の行と左端がそろう行、URL の行より画面の幅の 4.5% を超えて右から始まる行、右端が URL の行とそろう行 (右寄せの次の吹き出し)、
/// URL の無い発言の字下げされた行、URL の行から離れた行は残すこと
@Test func linkPreviewLinesBelowURLAreExcludedOnlyWhenIndentedAndClose() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Here it is: https://lake-trip.example/list", minX: 0.16, minY: 0.2, width: 0.7),
            textLine(text: "Lake trip packing list", minX: 0.188, minY: 0.236, width: 0.36),
            textLine(text: "lake-trip.example", minX: 0.188, minY: 0.262, width: 0.25),
        ]).map(\.text) == ["Here it is: https://lake-trip.example/list"]
    )
    #expect(
        extractMessages(lines: [
            textLine(text: "Here it is: https://lake-trip.example/list", minX: 0.16, minY: 0.2, width: 0.7),
            textLine(text: "Please read it tonight", minX: 0.16, minY: 0.224, width: 0.36),
        ]).map(\.text) == ["Here it is: https://lake-trip.example/list\nPlease read it tonight"]
    )
    #expect(
        extractMessages(lines: [
            textLine(text: "Here it is: https://lake-trip.example/list", minX: 0.16, minY: 0.2, width: 0.7),
            textLine(text: "Lake trip packing list", minX: 0.21, minY: 0.236, width: 0.36),
        ]).map(\.text) == ["Here it is: https://lake-trip.example/list", "Lake trip packing list"]
    )
    #expect(
        extractMessages(lines: [
            textLine(text: "See you at the gate", minX: 0.16, minY: 0.2, width: 0.4),
            textLine(text: "https://lake-trip.example/list", minX: 0.55, minY: 0.4, width: 0.35),
            textLine(text: "Check the second page too", minX: 0.57, minY: 0.45, width: 0.33),
        ]).map(\.text) == ["See you at the gate", "https://lake-trip.example/list", "Check the second page too"]
    )
    #expect(
        extractMessages(lines: [
            textLine(text: "Here is the list", minX: 0.16, minY: 0.2, width: 0.7),
            textLine(text: "Lake trip packing list", minX: 0.188, minY: 0.224, width: 0.36),
        ]).map(\.text) == ["Here is the list\nLake trip packing list"]
    )
    #expect(
        extractMessages(lines: [
            textLine(text: "Here it is: https://lake-trip.example/list", minX: 0.16, minY: 0.2, width: 0.7),
            textLine(text: "Lake trip packing list", minX: 0.188, minY: 0.3, width: 0.36),
        ]).map(\.text) == ["Here it is: https://lake-trip.example/list", "Lake trip packing list"]
    )
}

/// 見出しのある画面で、見出しのすぐ下の「名前:」で始まる行 (返信先の発言の引用。行の頭の縦の線を読んだ「|」を含む) と、下に続く字下げされた行は発言に含めず、
/// 見出しと本文を 1 つの発言にすること。名前が画面の見出しのどれとも合わない時と、引用の下に本文が無い時は残し、字下げの無い続きの行は本文として残すこと
@Test func quoteBelowHeaderIsExcludedOnlyWhenNameMatchesHeaderAndBodyFollows() {
    let lines = { (quoteText: String, hasBody: Bool, secondLineMinX: Double) in
        [
            textLine(text: "Lucia 6:01 PM", minX: 0.16, minY: 0.2, width: 0.4),
            textLine(text: "We are planning the trip to the lake.", minX: 0.16, minY: 0.224, width: 0.7),
            textLine(text: "Clara 6:03 PM", minX: 0.16, minY: 0.27, width: 0.4),
            textLine(text: quoteText, minX: 0.152, minY: 0.3, width: 0.7),
            textLine(text: "to the lake.", minX: secondLineMinX, minY: 0.324, width: 0.2),
        ] + (hasBody ? [textLine(text: "Thanks! Is there a list?", minX: 0.16, minY: 0.352, width: 0.5)] : [])
    }
    #expect(
        extractMessages(lines: lines("| Lucia: We are planning the trip", true, 0.188)).map(\.text)
            == ["Lucia 6:01 PM\nWe are planning the trip to the lake.", "Clara 6:03 PM\nThanks! Is there a list?"]
    )
    #expect(
        extractMessages(lines: lines("Note: We are planning the trip", true, 0.188)).map(\.text)
            == [
                "Lucia 6:01 PM\nWe are planning the trip to the lake.",
                "Clara 6:03 PM\nNote: We are planning the trip\nto the lake.\nThanks! Is there a list?",
            ]
    )
    #expect(
        extractMessages(lines: lines("Lucia: We are planning the trip", false, 0.188)).map(\.text)
            == ["Lucia 6:01 PM\nWe are planning the trip to the lake.", "Clara 6:03 PM\nLucia: We are planning the trip\nto the lake."]
    )
    // 引用の行のすぐ下の、見出しと左端がそろう行は引用に含めず、本文として残す
    #expect(
        extractMessages(lines: lines("| Lucia: We are planning the trip", true, 0.16)).map(\.text)
            == ["Lucia 6:01 PM\nWe are planning the trip to the lake.", "Clara 6:03 PM\nto the lake.\nThanks! Is there a list?"]
    )
}

/// 吹き出しの頭の、返信の文より少し右から始まる行 (返信先の発言の引用) は発言に含めないこと。
/// 字下げが画面の幅の 2% に満たない時と、残りの行の左端がそろわない時は残すこと
@Test func quoteAboveReplyInBubbleIsExcludedOnlyWhenIndentedAndReplyLinesAlign() {
    let lines = { (quoteMinX: Double, lastMinX: Double) in
        [
            textLine(text: "Did you see the new bakery's", minX: quoteMinX, minY: 0.2, width: 0.5),
            textLine(text: "website?", minX: quoteMinX, minY: 0.224, width: 0.15),
            textLine(text: "Yes! The cinnamon rolls look", minX: 0.364, minY: 0.25, width: 0.55),
            textLine(text: "amazing.", minX: lastMinX, minY: 0.274, width: 0.18),
        ]
    }
    #expect(extractMessages(lines: lines(0.392, 0.364)).map(\.text) == ["Yes! The cinnamon rolls look\namazing."])
    #expect(
        extractMessages(lines: lines(0.378, 0.364)).map(\.text) == ["Did you see the new bakery's\nwebsite?\nYes! The cinnamon rolls look\namazing."]
    )
    #expect(
        extractMessages(lines: lines(0.392, 0.39)).map(\.text) == ["Did you see the new bakery's\nwebsite?\nYes! The cinnamon rolls look\namazing."]
    )
}

/// 見出しのある画面で、画面の中央にある 1 行だけの見出しで始まらない発言 (参加の知らせ) は、左端が発言の左端の近くまで来ていても発言に含めないこと。
/// 中心が中央から外れている時と、左端が画面の幅の 15% より左から始まる時は残すこと
@Test func centeredNoticeInHeadedChatIsExcludedOnlyWhenCentered() {
    let lines = { (noticeMinX: Double, noticeWidth: Double) in
        [
            textLine(text: "Lucia 6:01 PM", minX: 0.16, minY: 0.2, width: 0.4),
            textLine(text: "Welcome to the channel", minX: 0.16, minY: 0.224, width: 0.5),
            textLine(text: "Clara joined the lake trip channel today now.", minX: noticeMinX, minY: 0.3, width: noticeWidth),
            textLine(text: "Clara 6:03 PM", minX: 0.16, minY: 0.4, width: 0.4),
            textLine(text: "Thanks", minX: 0.16, minY: 0.424, width: 0.2),
        ]
    }
    #expect(extractMessages(lines: lines(0.18, 0.64)).map(\.text) == ["Lucia 6:01 PM\nWelcome to the channel", "Clara 6:03 PM\nThanks"])
    // 中心が中央でも、左端が発言の左端 (0.15) より左から始まる行は残す
    #expect(
        extractMessages(lines: lines(0.1, 0.8)).map(\.text)
            == ["Lucia 6:01 PM\nWelcome to the channel", "Clara joined the lake trip channel today now.", "Clara 6:03 PM\nThanks"]
    )
    #expect(
        extractMessages(lines: lines(0.22, 0.64)).map(\.text)
            == ["Lucia 6:01 PM\nWelcome to the channel", "Clara joined the lake trip channel today now.", "Clara 6:03 PM\nThanks"]
    )
}

/// 吹き出しの画面で、画面の中央にある 1 行だけの発言 (取り消しの知らせ) は、吹き出しの横に送信時刻が出る画面で、横に時刻が無い時だけ発言に含めないこと。
/// 横に時刻がある時、時刻が 2 つ未満の画面、左端が画面の幅の 20% より左の時は残すこと
@Test func centeredNoticeInBubbleChatIsExcludedOnlyWithoutTimeBesideIt() {
    let lines = { (timeMinYs: [Double]) in
        [
            textLine(text: "See you at the gate", minX: 0.16, minY: 0.2, width: 0.4),
            textLine(text: "Diego unsent a message in this chat.", minX: 0.22, minY: 0.4, width: 0.56),
            textLine(text: "Bring an umbrella", minX: 0.16, minY: 0.6, width: 0.4),
        ] + timeMinYs.map { RecognizedTextLine(text: "9:05", boundingBox: CGRect(x: 0.84, y: $0, width: 0.07, height: 0.013)) }
    }
    #expect(extractMessages(lines: lines([0.21, 0.61])).map(\.text) == ["See you at the gate", "Bring an umbrella"])
    #expect(
        extractMessages(lines: lines([0.21, 0.41, 0.61])).map(\.text)
            == ["See you at the gate", "Diego unsent a message in this chat.", "Bring an umbrella"]
    )
    #expect(
        extractMessages(lines: lines([0.21])).map(\.text) == ["See you at the gate", "Diego unsent a message in this chat.", "Bring an umbrella"]
    )
    // 左寄せの吹き出しの左端 (画面の幅の 20% 未満) から始まる幅の広い 1 行の吹き出しは、中心が中央で横に時刻が無くても残す
    #expect(
        extractMessages(
            lines: [
                textLine(text: "See you at the gate", minX: 0.16, minY: 0.2, width: 0.4),
                textLine(text: "Sure, I will bring the big blue umbrella", minX: 0.16, minY: 0.4, width: 0.68),
                textLine(text: "Bring an umbrella", minX: 0.16, minY: 0.6, width: 0.4),
            ] + [0.21, 0.61].map { RecognizedTextLine(text: "9:05", boundingBox: CGRect(x: 0.84, y: $0, width: 0.07, height: 0.013)) }
        ).map(\.text) == ["See you at the gate", "Sure, I will bring the big blue umbrella", "Bring an umbrella"]
    )
}

/// 一番下の「...」で終わる行は、左端がほかのどの行より画面の幅の 5% 以上左にある時だけ、入力中の知らせとして発言に含めないこと。
/// 左端がそろう時、左端が画面の幅の 10% より右の時、「...」で終わらない時、一番下でない時は残すこと
@Test func typingNoticeAtBottomIsExcludedOnlyWhenOutdentedAndEndsWithEllipsis() {
    let lines = { (text: String, minX: Double, minY: Double) in
        [
            textLine(text: "See you at the gate", minX: 0.16, minY: 0.3, width: 0.4),
            textLine(text: "Bring an umbrella", minX: 0.16, minY: 0.5, width: 0.4),
            textLine(text: text, minX: minX, minY: minY, width: 0.4),
        ]
    }
    #expect(extractMessages(lines: lines("Nora is typing...", 0.04, 0.7)).map(\.text) == ["See you at the gate", "Bring an umbrella"])
    #expect(extractMessages(lines: lines("Nora is typing…", 0.04, 0.7)).map(\.text) == ["See you at the gate", "Bring an umbrella"])
    #expect(extractMessages(lines: lines("Let me think...", 0.16, 0.7)).map(\.text) == ["See you at the gate", "Bring an umbrella", "Let me think..."])
    #expect(extractMessages(lines: lines("Nora is typing", 0.04, 0.7)).map(\.text) == ["See you at the gate", "Bring an umbrella", "Nora is typing"])
    #expect(extractMessages(lines: lines("Nora is typing...", 0.04, 0.4)).map(\.text) == ["See you at the gate", "Nora is typing...", "Bring an umbrella"])
    // 左端が画面の端 (10% 以内) でも、ほかの行と左端がそろう (差が 5% 未満) 時は残す
    #expect(
        extractMessages(lines: [
            textLine(text: "See you at the gate", minX: 0.08, minY: 0.3, width: 0.4),
            textLine(text: "Bring an umbrella", minX: 0.08, minY: 0.5, width: 0.4),
            textLine(text: "Let me think...", minX: 0.08, minY: 0.7, width: 0.4),
        ]).map(\.text) == ["See you at the gate", "Bring an umbrella", "Let me think..."]
    )
    // 上に利用者の右寄せの吹き出しだけが並ぶ画面で、相手の左寄せの発言が「...」で終わっても、左端が画面の端 (10%) より右なら残す
    #expect(
        extractMessages(lines: [
            textLine(text: "Are you coming tonight?", minX: 0.45, minY: 0.3, width: 0.45),
            textLine(text: "Yes, leaving now", minX: 0.5, minY: 0.4, width: 0.4),
            textLine(text: "Okay, see you soon...", minX: 0.16, minY: 0.5, width: 0.4),
        ]).map(\.text) == ["Are you coming tonight?", "Yes, leaving now", "Okay, see you soon..."]
    )
}

/// 見出しのある画面で、本文の隠れた一番下の見出しのすぐ下に入力中の知らせが出ても、知らせを見出しの本文にまとめて渡さず、見出しも渡さないこと
@Test func typingNoticeBelowBodylessBottomHeaderIsExcludedWithHeader() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Lucia 6:01 PM", minX: 0.16, minY: 0.2, width: 0.4),
            textLine(text: "We are planning the trip", minX: 0.16, minY: 0.224, width: 0.5),
            textLine(text: "Clara 6:03 PM", minX: 0.16, minY: 0.27, width: 0.4),
            textLine(text: "Thanks", minX: 0.16, minY: 0.294, width: 0.2),
            textLine(text: "Lucia 6:05 PM", minX: 0.16, minY: 0.84, width: 0.4),
            textLine(text: "Clara is typing...", minX: 0.04, minY: 0.864, width: 0.36),
        ]).map(\.text) == ["Lucia 6:01 PM\nWe are planning the trip", "Clara 6:03 PM\nThanks"]
    )
}

/// 見出しと本文が URL の行より少し右から始まる画面で、URL の下の行が続いても、時刻で終わる行 (次の発言の見出し) から後はリンクの見出しとして除かないこと
@Test func linkPreviewRunStopsAtNextMessageHeader() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.16, minY: 0.176, width: 0.3),
            textLine(text: "https://lake-trip.example/list", minX: 0.16, minY: 0.2, width: 0.6),
            textLine(text: "Bob 10:45 AM", minX: 0.188, minY: 0.224, width: 0.25),
            textLine(text: "Thanks for the link", minX: 0.188, minY: 0.248, width: 0.4),
        ]).map(\.text) == ["Alice 10:42 AM\nhttps://lake-trip.example/list", "Bob 10:45 AM\nThanks for the link"]
    )
}

/// 見出しのある画面で、「名前:」で始まる唯一の本文の下に離れた別の発言しか無い時は、その本文を引用として除かないこと
@Test func quoteShapedOnlyBodyIsKeptWhenNextLineIsFarAway() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Lucia 6:01 PM", minX: 0.16, minY: 0.2, width: 0.4),
            textLine(text: "We are planning the trip", minX: 0.16, minY: 0.224, width: 0.5),
            textLine(text: "Clara 6:03 PM", minX: 0.16, minY: 0.27, width: 0.4),
            textLine(text: "| Lucia: Call me tomorrow.", minX: 0.152, minY: 0.3, width: 0.5),
            textLine(text: "Thanks!", minX: 0.16, minY: 0.6, width: 0.2),
        ]).map(\.text) == ["Lucia 6:01 PM\nWe are planning the trip", "Clara 6:03 PM\n| Lucia: Call me tomorrow.", "Thanks!"]
    )
}

/// 開発用のチャットの画面の 4 つの発言 (Poppo のキーボードを出した録画を Vision で読んだ行の位置:
/// https://github.com/bannzai/poppo/actions/runs/47844169072 の capture-video-keyboard-poppo-retranslate.mp4 の 20.1 秒)
private let autoFillSampleMessageLines = [
    textLine(text: "Are we still on for dinner on Friday?", minX: 0.0745, minY: 0.1640, width: 0.6407, height: 0.0214),
    textLine(text: "I booked a table at the Italian place.", minX: 0.0698, minY: 0.2243, width: 0.6549, height: 0.0219),
    textLine(text: "Yes! What time should we meet?", minX: 0.3178, minY: 0.2864, width: 0.6074, height: 0.0196),
    textLine(text: "Let's meet at the station at seven.", minX: 0.0745, minY: 0.3446, width: 0.6221, height: 0.0198),
]

/// autoFillSampleMessageLines の 4 つの発言の原文
private let autoFillSampleMessageTexts = [
    "Are we still on for dinner on Friday?", "I booked a table at the Italian place.", "Yes! What time should we meet?",
    "Let's meet at the station at seven.",
]

/// キーボードが引っ込んだ後の、入力欄のすぐ上の iOS の「AutoFill」のボタンの文字を、発言として返さないこと (issue #117)。
/// 行の位置は autoFillSampleMessageLines と同じ録画の 20.1 秒を読んだ値
@Test func autoFillButtonAboveInputFieldIsNotExtracted() {
    #expect(
        extractMessages(
            lines: autoFillSampleMessageLines + [
                textLine(text: "AutoFill", minX: 0.0888, minY: 0.8621, width: 0.1308, height: 0.0129),
                textLine(text: "Message", minX: 0.0462, minY: 0.9150, width: 0.1833, height: 0.0219),
            ]
        ).map(\.text) == autoFillSampleMessageTexts
    )
}

/// 標準のキーボードが出ている時の、入力欄のすぐ上の「AutoFill」のボタンの文字を、発言として返さないこと (issue #117)。
/// 行の位置は https://github.com/bannzai/poppo/actions/runs/47844169072 の capture-video-keyboard-poppo-switch.mp4 の 10.5 秒を読んだ値
/// (ボタンの下端 0.5716 は、キーボードとそのすぐ上の入力欄として除く範囲の上端 (約 0.573) より上にあり、キーボードの行としては除かれない)
@Test func autoFillButtonAboveStandardKeyboardIsNotExtracted() {
    #expect(
        extractMessages(
            lines: autoFillSampleMessageLines + [
                textLine(text: "AutoFill", minX: 0.0838, minY: 0.5534, width: 0.1361, height: 0.0182),
                textLine(text: "Message", minX: 0.0501, minY: 0.6096, width: 0.1753, height: 0.0204),
            ]
                // キーの段の上端は録画の実測。キーの左端の間隔 0.098 も実測 (Q 0.0374・W 0.1262・E 0.2336・R 0.3318)
                + [
                    (keys: ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"], minY: 0.6983),
                    (keys: ["A", "S", "D", "F", "G", "H", "J", "K", "L"], minY: 0.7608), (keys: ["Z", "X", "C", "V", "B", "N", "M"], minY: 0.8233),
                ].flatMap { row in
                    row.keys.enumerated().map { index, key in
                        textLine(text: key, minX: 0.0374 + 0.098 * Double(index), minY: row.minY, width: 0.04, height: 0.0216)
                    }
                }
        ).map(\.text) == autoFillSampleMessageTexts
    )
}

/// 「AutoFill」のボタンが最後の発言のすぐ下に詰まって出ても、最後の発言を「AutoFill」抜きで返すこと。
/// 入力欄の帯にかかって出ても、最後の発言ごと落とさないこと (issue #117)
@Test(arguments: [
    // 発言の中の行間 (約 0.026) で続く: ボタンを先に除かないと、最後の発言の 2 行目としてまとまる
    0.826,
    // 下端が入力欄の帯 (chatAreaBottomEdge) にかかる: 帯にかかる行としても除かれ、最後の発言は残る
    0.893,
])
func autoFillButtonRightBelowLastMessageIsExcludedFromLastMessage(autoFillMinY: Double) {
    #expect(
        extractMessages(lines: [
            textLine(text: "Are we still on for dinner on Friday?", minX: 0.0745, minY: autoFillMinY - 0.086, width: 0.6407),
            textLine(text: "Let's meet at the station at seven.", minX: 0.0745, minY: autoFillMinY - 0.026, width: 0.6221),
            textLine(text: "AutoFill", minX: 0.0888, minY: autoFillMinY, width: 0.1308, height: 0.0129),
        ]).map(\.text) == ["Are we still on for dinner on Friday?", "Let's meet at the station at seven."]
    )
}

/// 一番下でない「AutoFill」の行は、発言として残すこと (ボタンは入力欄のすぐ上の一番下の行だけ)
@Test func autoFillMessageAboveOtherMessagesIsExtracted() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Are we still on for dinner on Friday?", minX: 0.0745, minY: 0.3, width: 0.6407),
            textLine(text: "AutoFill", minX: 0.0745, minY: 0.36, width: 0.15),
            textLine(text: "Let's meet at the station at seven.", minX: 0.0745, minY: 0.42, width: 0.6221),
        ]).map(\.text) == ["Are we still on for dinner on Friday?", "AutoFill", "Let's meet at the station at seven."]
    )
}

/// 一番下の段で「AutoFill」と同じ段に別の行がある時は、ボタンとみなさず、段をつないだ発言として返すこと
@Test func autoFillSplitFromSameRowTextIsKeptInLastMessage() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Are we still on for dinner on Friday?", minX: 0.08, minY: 0.3, width: 0.6407),
            textLine(text: "AutoFill", minX: 0.08, minY: 0.36, width: 0.15),
            textLine(text: "is enabled", minX: 0.24, minY: 0.36, width: 0.25),
        ]).map(\.text) == ["Are we still on for dinner on Friday?", "AutoFill is enabled"]
    )
}

/// 「AutoFill」の行のすぐ下に、枠が少し重なって次の発言がある時は、一番下でないため発言として残すこと
@Test func autoFillMessageOverlappingNextMessageIsExtracted() {
    #expect(
        extractMessages(lines: [
            textLine(text: "AutoFill", minX: 0.0745, minY: 0.36, width: 0.15),
            textLine(text: "Let's meet at the station at seven.", minX: 0.3, minY: 0.379, width: 0.6),
        ]).map(\.text) == ["AutoFill", "Let's meet at the station at seven."]
    )
}

/// 名前と時刻の見出しが 2 つ以上ある画面では、発言ごとに見出しの名前を、空白を残した読んだままの形で発言した人の名前にし、
/// 見出しは発言の文にも残すこと。時刻の前の日の言葉 (「Today at」「hoy a las」「Aujourd'hui à」「今日」) は名前に入れず、
/// 日の言葉に似ていても時刻のすぐ前に無い語 (「Today Atkins」) は名前に残すこと
@Test(arguments: [
    ("Mira Solberg 10:42 AM", "Tobias Lindqvist 10:45 AM", "Mira Solberg", "Tobias Lindqvist"),
    ("Lena Hartmann Today at 5:44 PM", "Noah Kim Yesterday at 6:01 PM", "Lena Hartmann", "Noah Kim"),
    ("luna_verde hoy a las 18:05", "ElZorroAzul ayer a las 18:07", "luna_verde", "ElZorroAzul"),
    ("Inès Garnier Aujourd’hui à 18:01", "Paul Hier à 18:02", "Inès Garnier", "Paul"),
    ("水瀬 あおい 今日 14:05", "槙原 そうた 昨日 14:12", "水瀬 あおい", "槙原 そうた"),
    // 日の言葉に似ていても、時刻のすぐ前に無い語は名前に残す
    ("Today Atkins 9:15 AM", "Hoy Martinez 9:20 AM", "Today Atkins", "Hoy Martinez"),
])
func headedChatGivesHeaderNameAsSpeakerName(firstHeader: String, secondHeader: String, firstName: String, secondName: String) {
    let messages = extractMessages(lines: [
        textLine(text: firstHeader, minX: 0.15, minY: 0.2, width: 0.3),
        textLine(text: "Can you review my PR?", minX: 0.15, minY: 0.224, width: 0.45),
        textLine(text: secondHeader, minX: 0.15, minY: 0.248, width: 0.28),
        textLine(text: "Sure", minX: 0.15, minY: 0.272, width: 0.1),
    ])

    #expect(messages.map(\.speakerName) == [firstName, secondName])
    #expect(messages.map(\.text) == ["\(firstHeader)\nCan you review my PR?", "\(secondHeader)\nSure"])
}

/// 見出しの画面で、前後の発言から離れて読まれた、時刻で終わる本文の行 (すぐ下に行が無く見出しでない) から始まる発言には、
/// 時刻より前の文字 (「Meet at」) を名前として付けないこと。前後の見出しの発言には、見出しの名前を付けること
@Test func headedChatGivesNoSpeakerNameToBodyLineEndingWithTime() {
    let messages = extractMessages(lines: [
        textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
        textLine(text: "Can you review my PR?", minX: 0.15, minY: 0.224, width: 0.45),
        textLine(text: "Meet at 10:45", minX: 0.15, minY: 0.35, width: 0.2),
        textLine(text: "Bob 10:50 AM", minX: 0.15, minY: 0.5, width: 0.28),
        textLine(text: "Sure", minX: 0.15, minY: 0.524, width: 0.1),
    ])

    #expect(messages.map(\.text) == ["Alice 10:42 AM\nCan you review my PR?", "Meet at 10:45", "Bob 10:50 AM\nSure"])
    #expect(messages.map(\.speakerName) == ["Alice", nil, "Bob"])
}

/// 吹き出しの上の名前だけの行のすぐ下の吹き出しが引用 (返信先の発言の写し) で始まる時も、引用を除いた返信の発言に、その名前を付けること
@Test func speakerNameLabelGivesNameToReplyBelowQuote() {
    let messages = extractMessages(lines: [
        RecognizedTextLine(text: "Aiko Brandt", boundingBox: CGRect(x: 0.14, y: 0.2, width: 0.18, height: 0.013)),
        textLine(text: "Did you get the tickets?", minX: 0.177, minY: 0.234, width: 0.45),
        textLine(text: "Yes, two for Friday", minX: 0.156, minY: 0.258, width: 0.4),
        RecognizedTextLine(text: "Sam Rivera", boundingBox: CGRect(x: 0.14, y: 0.32, width: 0.17, height: 0.013)),
        textLine(text: "Camping sounds fun", minX: 0.156, minY: 0.354, width: 0.4),
    ])

    #expect(messages.map(\.text) == ["Yes, two for Friday", "Camping sounds fun"])
    #expect(messages.map(\.speakerName) == ["Aiko Brandt", "Sam Rivera"])
}

/// 時刻の前に日の言葉しか無い見出し (名前が空になる) と、時刻だけの見出しからは、発言した人の名前を返さないこと
@Test(arguments: ["Today at 5:44 PM", "hoy a las 18:15", "今日 14:05", "10:42 AM"])
func headerWithoutNameGivesNoSpeakerName(header: String) {
    #expect(messageHeaderSpeakerName(text: header) == nil)
}

/// 名前と時刻の見出しが 1 つだけの画面 (吹き出しの画面として扱う) と、見出しの無い吹き出しの画面では、発言した人の名前を付けないこと
@Test func chatWithoutRepeatedHeadersGivesNoSpeakerName() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "Can you review my PR?", minX: 0.15, minY: 0.224, width: 0.45),
        ]).map(\.speakerName) == [nil]
    )
    #expect(
        extractMessages(lines: [
            textLine(text: "Are you free today?", minX: 0.08, minY: 0.3, width: 0.5),
            textLine(text: "Yes, after lunch", minX: 0.55, minY: 0.4, width: 0.37),
        ]).map(\.speakerName) == [nil, nil]
    )
}

/// 吹き出しの上の名前だけの行が発言から除かれる時 (同じ左端に 2 つ以上ある時) は、その名前を、すぐ下の吹き出しの発言した人の名前にすること。
/// 名前の行が 1 つだけで吹き出しの 1 行目に残る時と、名前の行のすぐ下でない吹き出しには、名前を付けないこと
@Test func speakerNameLabelsGiveSpeakerNameOnlyToBubbleRightBelow() {
    let labeledBubbles = [
        RecognizedTextLine(text: "Aiko Brandt", boundingBox: CGRect(x: 0.14, y: 0.2, width: 0.18, height: 0.013)),
        textLine(text: "Should we book the cabin?", minX: 0.16, minY: 0.234, width: 0.5),
        textLine(text: "Yes, this weekend", minX: 0.55, minY: 0.27, width: 0.37),
        RecognizedTextLine(text: "Sam Rivera", boundingBox: CGRect(x: 0.14, y: 0.32, width: 0.17, height: 0.013)),
        textLine(text: "Camping sounds fun", minX: 0.16, minY: 0.354, width: 0.4),
    ]
    let messages = extractMessages(lines: labeledBubbles)

    #expect(messages.map(\.text) == ["Should we book the cabin?", "Yes, this weekend", "Camping sounds fun"])
    #expect(messages.map(\.speakerName) == ["Aiko Brandt", nil, "Sam Rivera"])
    #expect(extractMessages(lines: Array(labeledBubbles.prefix(2))).map(\.speakerName) == [nil, nil])
}

/// 上のバーのすぐ下で途切れた発言 (発言として返らない行) がある画面は、その行と、全体が見えている一番上の発言の間を、切り落とす位置 (top) として返すこと。
/// 並びの下に返らなかった行が無ければ、下 (bottom) は切り落とさないこと
@Test func cutOffMessageEdgesGivesTopEdgeBelowMessageCutOffAtTop() throws {
    let lines = [
        // 上のバー (chatAreaTopEdge 0.12) のすぐ下: 上端との間 0.004 が行の高さの半分 (0.01) より小さく、端で途切れた発言として返らない
        textLine(text: "and then we can talk", minX: 0.08, minY: 0.124, width: 0.5),
        textLine(text: "Are you free today?", minX: 0.08, minY: 0.2, width: 0.5),
        textLine(text: "Sure, what do you need?", minX: 0.55, minY: 0.28, width: 0.37),
    ]
    #expect(extractMessages(lines: lines).map(\.text) == ["Are you free today?", "Sure, what do you need?"])

    let edges = cutOffMessageEdges(lines: lines, bottomEdge: chatAreaBottomEdge)

    // 途切れた行の下端 0.144 と、全体が見えている一番上の発言の上端 0.2 の中間
    #expect(abs(try #require(edges.top) - 0.172) < 0.0001)
    #expect(edges.bottom == nil)
}

/// 全体が見えている発言の並びの下に、発言として返らなかった行 (見出しの画面で、本文が入力欄に隠れた一番下の見出し) がある画面は、
/// 一番下の発言とその行の間を、切り落とす位置 (bottom) として返すこと。上のバーの行 (チャットの名前) は途切れた発言とみなさず、上は切り落とさないこと
@Test func cutOffMessageEdgesGivesBottomEdgeAboveHeaderWithoutBody() throws {
    let lines = [
        // 上のバーの段の、中央でない行 (戻るボタンの横のチャットの名前)
        textLine(text: "general", minX: 0.12, minY: 0.06, width: 0.2),
        textLine(text: "Alice 10:42", minX: 0.15, minY: 0.2, width: 0.3),
        textLine(text: "Are you free today?", minX: 0.15, minY: 0.224, width: 0.5),
        textLine(text: "Bob 10:43", minX: 0.15, minY: 0.3, width: 0.3),
        textLine(text: "Sure, what do you need?", minX: 0.15, minY: 0.324, width: 0.5),
        textLine(text: "Alice 10:44", minX: 0.15, minY: 0.86, width: 0.3),
    ]
    #expect(extractMessages(lines: lines).map(\.text) == ["Alice 10:42\nAre you free today?", "Bob 10:43\nSure, what do you need?"])

    let edges = cutOffMessageEdges(lines: lines, bottomEdge: chatAreaBottomEdge)

    #expect(edges.top == nil)
    // 本文の隠れた見出しの上端 0.86 から、行の高さ 0.02 の 1.5 倍だけ上 (一番下の発言との中間 0.602 までは離さない)
    #expect(abs(try #require(edges.bottom) - 0.83) < 0.0001)
}

/// 発言がすべて全体まで見えている画面と、発言の無い画面は、どちらの側も切り落とさないこと。
/// 並びの上の中央の 1 行 (日付の区切り) は、途切れた発言とみなさないこと
@Test func cutOffMessageEdgesGivesNoEdgeWithoutCutOffMessage() {
    let edges = cutOffMessageEdges(
        lines: [
            textLine(text: "Today", minX: 0.45, minY: 0.14, width: 0.1),
            textLine(text: "Are you free today?", minX: 0.08, minY: 0.2, width: 0.5),
            textLine(text: "Sure, what do you need?", minX: 0.55, minY: 0.28, width: 0.37),
        ], bottomEdge: chatAreaBottomEdge)
    #expect(edges.top == nil)
    #expect(edges.bottom == nil)

    let emptyEdges = cutOffMessageEdges(lines: [], bottomEdge: chatAreaBottomEdge)
    #expect(emptyEdges.top == nil)
    #expect(emptyEdges.bottom == nil)
}

/// 途切れた発言と全体が見えている一番上の発言の間に、途切れた発言とみなさない行 (日付の区切り) がある時は、途切れた行とその行の間で切り落とすこと (区切りを残す)
@Test func cutOffMessageEdgesKeepsDateSeparatorBelowCutOffMessage() throws {
    let edges = cutOffMessageEdges(
        lines: [
            textLine(text: "and then we can talk", minX: 0.08, minY: 0.124, width: 0.5),
            textLine(text: "Today", minX: 0.45, minY: 0.18, width: 0.1),
            textLine(text: "Are you free today?", minX: 0.08, minY: 0.24, width: 0.5),
            textLine(text: "Sure, what do you need?", minX: 0.55, minY: 0.32, width: 0.37),
        ], bottomEdge: chatAreaBottomEdge)

    // 途切れた行の下端 0.144 と、日付の区切りの上端 0.18 の中間
    #expect(abs(try #require(edges.top) - 0.162) < 0.0001)
    #expect(edges.bottom == nil)
}

/// 吹き出しの上の名前だけの行から名前を付けた発言は、発言が占める行の先頭にその名前の行が入り、発言の文に含めない引用の行も入ること
/// (名前の行と引用を、途切れた発言として切り落とさないため)
@Test func extractMessageLinesIncludesSpeakerNameLabelLineAndQuote() {
    let messageLines = extractMessageLines(lines: [
        RecognizedTextLine(text: "Aiko Brandt", boundingBox: CGRect(x: 0.14, y: 0.2, width: 0.18, height: 0.013)),
        textLine(text: "Did you get the tickets?", minX: 0.177, minY: 0.234, width: 0.45),
        textLine(text: "Yes, two for Friday", minX: 0.156, minY: 0.258, width: 0.4),
        RecognizedTextLine(text: "Sam Rivera", boundingBox: CGRect(x: 0.14, y: 0.32, width: 0.17, height: 0.013)),
        textLine(text: "Camping sounds fun", minX: 0.156, minY: 0.354, width: 0.4),
    ])

    #expect(messageLines.map(\.message.text) == ["Yes, two for Friday", "Camping sounds fun"])
    #expect(
        messageLines.map { $0.lines.map(\.text) }
            == [["Aiko Brandt", "Did you get the tickets?", "Yes, two for Friday"], ["Sam Rivera", "Camping sounds fun"]])
}

/// 全体が見えている発言のリンクの見出し (URL のすぐ下の題と配信元) と、返信先の引用は、途切れた発言とみなさず、切り落とさないこと
@Test func cutOffMessageEdgesKeepsLinkPreviewAndQuoteOfWholeMessages() {
    let linkPreviewEdges = cutOffMessageEdges(
        lines: [
            textLine(text: "Are you free today?", minX: 0.08, minY: 0.2, width: 0.5),
            textLine(text: "https://example.com/plan", minX: 0.08, minY: 0.3, width: 0.6),
            textLine(text: "Trip plan", minX: 0.105, minY: 0.33, width: 0.4),
            textLine(text: "example.com", minX: 0.105, minY: 0.355, width: 0.3),
        ], bottomEdge: chatAreaBottomEdge)
    #expect(linkPreviewEdges.top == nil)
    #expect(linkPreviewEdges.bottom == nil)

    let quoteEdges = cutOffMessageEdges(
        lines: [
            textLine(text: "Shall we meet at noon", minX: 0.105, minY: 0.2, width: 0.4),
            textLine(text: "Yes that works for me", minX: 0.08, minY: 0.23, width: 0.5),
            textLine(text: "Sure, what do you need?", minX: 0.55, minY: 0.32, width: 0.37),
        ], bottomEdge: chatAreaBottomEdge)
    #expect(quoteEdges.top == nil)
    #expect(quoteEdges.bottom == nil)
}

/// 入力欄の段に丸ごと入る行 (入力欄の文言) と、並びの外の時刻だけの行は、途切れた発言とみなさないこと
@Test func cutOffMessageEdgesIgnoresInputBarLineAndTimeOnlyLine() {
    let edges = cutOffMessageEdges(
        lines: [
            textLine(text: "10:41", minX: 0.8, minY: 0.15, width: 0.08),
            textLine(text: "Are you free today?", minX: 0.08, minY: 0.2, width: 0.5),
            textLine(text: "Sure, what do you need?", minX: 0.55, minY: 0.28, width: 0.37),
            textLine(text: "10:43", minX: 0.8, minY: 0.34, width: 0.08),
            textLine(text: "Message", minX: 0.1, minY: 0.93, width: 0.2),
        ], bottomEdge: chatAreaBottomEdge)

    #expect(edges.top == nil)
    #expect(edges.bottom == nil)
}

/// 上と下の両方に途切れた発言がある画面は、両方の位置を返すこと。下は、途切れた行のすぐ上の行 (途切れた発言とみなさない時刻だけの行) より下で切り落とすこと
@Test func cutOffMessageEdgesGivesBothEdgesAndKeepsTimeLineAboveCutOffMessage() throws {
    let edges = cutOffMessageEdges(
        lines: [
            textLine(text: "and then we can talk", minX: 0.08, minY: 0.124, width: 0.5),
            textLine(text: "Alice 10:42", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "Are you free today?", minX: 0.15, minY: 0.224, width: 0.5),
            textLine(text: "Bob 10:43", minX: 0.15, minY: 0.3, width: 0.3),
            textLine(text: "Sure, what do you need?", minX: 0.15, minY: 0.324, width: 0.5),
            textLine(text: "10:44", minX: 0.8, minY: 0.5, width: 0.08),
            textLine(text: "Alice 10:45", minX: 0.15, minY: 0.86, width: 0.3),
        ], bottomEdge: chatAreaBottomEdge)

    // 途切れた行の下端 0.144 と、一番上の発言の上端 0.2 の中間
    #expect(abs(try #require(edges.top) - 0.172) < 0.0001)
    // 本文の隠れた見出しの上端 0.86 から、行の高さ 0.02 の 1.5 倍だけ上 (時刻だけの行より下)
    #expect(abs(try #require(edges.bottom) - 0.83) < 0.0001)
}

/// 並びより下の、発言として返らなかった行 (本文の無い見出し) が、発言の並ぶ範囲の下の端から離れている時は、下を切り落とさないこと
/// (見出しの下に、全体が見えている写真だけの発言がある)。同じ行でも、下の端がその行のすぐ下にある時 (Poppo のキーボードが出ている) は切り落とすこと
@Test func cutOffMessageEdgesKeepsHeaderAwayFromBottomEdge() throws {
    let lines = [
        textLine(text: "Alice 10:42", minX: 0.15, minY: 0.2, width: 0.3),
        textLine(text: "Are you free today?", minX: 0.15, minY: 0.224, width: 0.5),
        textLine(text: "Bob 10:43", minX: 0.15, minY: 0.3, width: 0.3),
        textLine(text: "Sure, what do you need?", minX: 0.15, minY: 0.324, width: 0.5),
        textLine(text: "Alice 10:44", minX: 0.15, minY: 0.5, width: 0.3),
    ]

    #expect(cutOffMessageEdges(lines: lines, bottomEdge: chatAreaBottomEdge).bottom == nil)
    // 見出しの下端 0.52 から下の端 0.57 までは、行の高さ 0.02 の 3 倍より近い
    #expect(abs(try #require(cutOffMessageEdges(lines: lines, bottomEdge: 0.57).bottom) - 0.47) < 0.0001)
    #expect(cutOffMessageEdges(lines: lines, bottomEdge: 0.6).bottom == nil)
}

/// 並びの一番上の、全体が見えている写真だけの発言の見出し (上の端から離れている) は、途切れた発言とみなさず、上を切り落とさないこと
@Test func cutOffMessageEdgesKeepsWholePhotoMessageAtTop() {
    #expect(
        cutOffMessageEdges(
            lines: [
                textLine(text: "Alice 10:40", minX: 0.15, minY: 0.2, width: 0.3),
                textLine(text: "Bob 10:43", minX: 0.15, minY: 0.55, width: 0.3),
                textLine(text: "Are you free today?", minX: 0.15, minY: 0.574, width: 0.5),
                textLine(text: "Alice 10:44", minX: 0.15, minY: 0.65, width: 0.3),
                textLine(text: "Sure, what do you need?", minX: 0.15, minY: 0.674, width: 0.5),
            ], bottomEdge: chatAreaBottomEdge
        ).top == nil)
}

/// 下の端で途切れた発言 (本文の隠れた見出し) の上に、全体が見えている写真だけの発言 (見出しと、その下の文字の無い部分) がある時は、
/// 途切れた見出しのすぐ上で切り落とし、写真だけの発言を残すこと
@Test func cutOffMessageEdgesKeepsWholePhotoMessageAboveCutOffHeader() throws {
    #expect(
        abs(
            try #require(
                cutOffMessageEdges(
                    lines: [
                        textLine(text: "Alice 10:42", minX: 0.15, minY: 0.2, width: 0.3),
                        textLine(text: "Are you free today?", minX: 0.15, minY: 0.224, width: 0.5),
                        textLine(text: "Bob 10:43", minX: 0.15, minY: 0.3, width: 0.3),
                        textLine(text: "Sure, what do you need?", minX: 0.15, minY: 0.324, width: 0.5),
                        textLine(text: "Alice 10:44", minX: 0.15, minY: 0.45, width: 0.3),
                        textLine(text: "Bob 10:45", minX: 0.15, minY: 0.86, width: 0.3),
                    ], bottomEdge: chatAreaBottomEdge
                ).bottom) - 0.83) < 0.0001)
}

/// 見出しの画面で、全体が見えている一番下の発言の最後の短い行 (リアクションの数に似た「5pm」) は、途切れた発言とみなさず、下を切り落とさないこと
@Test func cutOffMessageEdgesKeepsShortLastLineOfWholeMessage() {
    #expect(
        cutOffMessageEdges(
            lines: [
                textLine(text: "Alice 10:42", minX: 0.15, minY: 0.2, width: 0.3),
                textLine(text: "Are you free today?", minX: 0.15, minY: 0.224, width: 0.5),
                textLine(text: "Bob 10:43", minX: 0.15, minY: 0.8, width: 0.3),
                textLine(text: "We can meet at the station at", minX: 0.15, minY: 0.824, width: 0.7),
                textLine(text: "5pm", minX: 0.15, minY: 0.848, width: 0.1),
            ], bottomEdge: chatAreaBottomEdge
        ).bottom == nil)
}

/// 上の端から途切れた発言の行が続く時 (2 行目からは 1 つ前の行との間を見る) は、続く行の一番下の行の下で切り落とし、
/// すぐ下の行が離れている時は、途切れた行から行の高さの 1.5 倍より遠くへ置かないこと
@Test func cutOffMessageEdgesCutsBelowLinesContinuingFromTopEdge() throws {
    // 4 行目の下端 0.222 から、行の高さ 0.02 の 1.5 倍だけ下 (一番上の見出しとの中間 0.261 までは離さない)
    #expect(
        abs(
            try #require(
                cutOffMessageEdges(
                    lines: [
                        // 見出しが上のバーに隠れた本文の 4 行。4 行目の上端 0.202 は、上の端 0.12 から行の高さ 0.02 の 3 倍より離れている
                        textLine(text: "and then we can talk about", minX: 0.15, minY: 0.124, width: 0.6),
                        textLine(text: "the plan for next week and", minX: 0.15, minY: 0.15, width: 0.6),
                        textLine(text: "the trip to the mountains", minX: 0.15, minY: 0.176, width: 0.6),
                        textLine(text: "with everyone else", minX: 0.15, minY: 0.202, width: 0.4),
                        textLine(text: "Alice 10:42", minX: 0.15, minY: 0.3, width: 0.3),
                        textLine(text: "Are you free today?", minX: 0.15, minY: 0.324, width: 0.5),
                        textLine(text: "Bob 10:43", minX: 0.15, minY: 0.4, width: 0.3),
                        textLine(text: "Sure, what do you need?", minX: 0.15, minY: 0.424, width: 0.5),
                    ], bottomEdge: chatAreaBottomEdge
                ).top) - 0.252) < 0.0001)
}

/// 下の端で途切れた発言の行のすぐ上に、全体が見えている発言の行が近くにある時は、その 2 つの行の間で切り落とすこと
@Test func cutOffMessageEdgesCutsBetweenCutOffLineAndCloseMessageAbove() throws {
    // 一番下の発言の下端 0.84 と、本文の隠れた見出しの上端 0.86 の中間
    #expect(
        abs(
            try #require(
                cutOffMessageEdges(
                    lines: [
                        textLine(text: "Alice 10:42", minX: 0.15, minY: 0.2, width: 0.3),
                        textLine(text: "Are you free today?", minX: 0.15, minY: 0.224, width: 0.5),
                        textLine(text: "Bob 10:43", minX: 0.15, minY: 0.796, width: 0.3),
                        textLine(text: "Sure, what do you need?", minX: 0.15, minY: 0.82, width: 0.5),
                        textLine(text: "Alice 10:44", minX: 0.15, minY: 0.86, width: 0.3),
                    ], bottomEdge: chatAreaBottomEdge
                ).bottom) - 0.85) < 0.0001)
}

/// 上の端で途切れた発言の、折り返して中央に来た短い行 (左端が上の行とそろっている) は、日付の区切りとみなさず、途切れた発言と一緒に切り落とすこと
@Test func cutOffMessageEdgesCutsCenteredWrappedLineOfCutOffMessage() throws {
    #expect(
        abs(
            try #require(
                cutOffMessageEdges(
                    lines: [
                        textLine(text: "and then we can talk about the plan", minX: 0.3, minY: 0.124, width: 0.6),
                        // 中心が 0.5 の行
                        textLine(text: "for next week", minX: 0.3, minY: 0.15, width: 0.4),
                        textLine(text: "Are you free today?", minX: 0.08, minY: 0.24, width: 0.5),
                        textLine(text: "Sure, what do you need?", minX: 0.55, minY: 0.32, width: 0.37),
                    ], bottomEdge: chatAreaBottomEdge
                ).top) - 0.2) < 0.0001)
}

/// 上の端で途切れた URL の発言のリンクの見出しは、すぐ下の発言の行に数えないこと (切り落とすのは、途切れた URL の行まで。
/// 見出しは URL の行から行の高さより離れていて、同じ発言の続きかを行の位置からは決められないため残る)
@Test func cutOffMessageEdgesKeepsLinkPreviewOfCutOffURLMessage() throws {
    #expect(
        abs(
            try #require(
                cutOffMessageEdges(
                    lines: [
                        textLine(text: "https://example.com/plan", minX: 0.08, minY: 0.124, width: 0.6),
                        textLine(text: "Trip plan", minX: 0.105, minY: 0.174, width: 0.4),
                        textLine(text: "Sure, what do you need?", minX: 0.55, minY: 0.24, width: 0.37),
                    ], bottomEdge: chatAreaBottomEdge
                ).top) - 0.159) < 0.0001)
}

/// 見出しの画面で、上の端のすぐ下が見出しから始まる発言 (発言の抜き出しが、端に近いため返さなかった全体の発言) は、途切れた発言とみなさず、上を切り落とさないこと
@Test func cutOffMessageEdgesKeepsHeadedMessageStartingAtTopEdge() {
    #expect(
        cutOffMessageEdges(
            lines: [
                textLine(text: "Mateo Ruiz 18:02", minX: 0.173, minY: 0.118, width: 0.469),
                textLine(text: "Ya tengo la tienda preparada.", minX: 0.173, minY: 0.145, width: 0.635),
                textLine(text: "Clara Vidal 18:04", minX: 0.173, minY: 0.215, width: 0.465),
                textLine(text: "Contad conmigo.", minX: 0.173, minY: 0.242, width: 0.328),
                textLine(text: "Lucia Ferrer 18:05", minX: 0.173, minY: 0.302, width: 0.488),
                textLine(text: "Genial, quedamos a las ocho entonces.", minX: 0.173, minY: 0.329, width: 0.75),
            ], bottomEdge: chatAreaBottomEdge
        ).top == nil)
}

/// 見出しの画面で、下の端で途切れた見出しのすぐ上に、発言として返らなかった全体の発言 (見出しと本文) がある時は、途切れた見出しだけを切り落とすこと。
/// 下の端に隠れかけて低く読まれた行 (すぐ上の行の高さの 0.7 倍より低い) も、その行だけを切り落とすこと
@Test func cutOffMessageEdgesCutsOnlyOneMessageAtBottomEdge() throws {
    let wholeMessageLines = [
        textLine(text: "Jonas Pike 6:05 PM", minX: 0.173, minY: 0.2, width: 0.5),
        textLine(text: "Great, let us meet at eight then.", minX: 0.173, minY: 0.226, width: 0.59),
        textLine(text: "Aiko Brandt 6:07 PM", minX: 0.173, minY: 0.3, width: 0.5),
        textLine(text: "Should we book the cabin or camp?", minX: 0.173, minY: 0.326, width: 0.69),
        // 下の帯にかかる行のすぐ上のため、発言の抜き出しが返さない全体の発言
        textLine(text: "Sam Rivera 6:09 PM", minX: 0.173, minY: 0.823, width: 0.5),
        textLine(text: "Camping sounds more fun to me.", minX: 0.173, minY: 0.849, width: 0.65),
    ]
    let inputBarLine = textLine(text: "Message #lake-trip", minX: 0.061, minY: 0.924, width: 0.38)

    // 全体の発言の本文の下端 0.869 と、途切れた見出しの上端 0.886 の中間
    #expect(
        abs(
            try #require(
                cutOffMessageEdges(
                    lines: wholeMessageLines + [textLine(text: "Jonas Pike 6:10 PM", minX: 0.173, minY: 0.886, width: 0.5, height: 0.016), inputBarLine],
                    bottomEdge: chatAreaBottomEdge
                ).bottom) - 0.8775) < 0.0001)
    // 全体の発言の本文の下端 0.869 と、低く読まれた行の上端 0.892 の中間
    #expect(
        abs(
            try #require(
                cutOffMessageEdges(
                    lines: wholeMessageLines + [textLine(text: "lanne Dilen", minX: 0.168, minY: 0.892, width: 0.2, height: 0.011), inputBarLine],
                    bottomEdge: chatAreaBottomEdge
                ).bottom) - 0.8805) < 0.0001)
}

/// 見出しの画面で、全体が見えている一番下の発言の、短い最後の行が低く読まれていても (小文字だけの短い行は、隠れていなくても低く読まれる)、
/// その発言を切り落とさないこと
@Test func cutOffMessageEdgesKeepsWholeHeadedMessageWithLowShortLastLine() {
    #expect(
        cutOffMessageEdges(
            lines: [
                textLine(text: "Jonas Pike 6:05 PM", minX: 0.173, minY: 0.2, width: 0.5),
                textLine(text: "Great, let us meet at eight then.", minX: 0.173, minY: 0.226, width: 0.59),
                textLine(text: "Aiko Brandt 6:07 PM", minX: 0.173, minY: 0.3, width: 0.5),
                textLine(text: "Should we book the cabin or camp?", minX: 0.173, minY: 0.326, width: 0.69),
                textLine(text: "Sam Rivera 6:09 PM", minX: 0.173, minY: 0.794, width: 0.5),
                textLine(text: "Camping sounds more fun, see you", minX: 0.173, minY: 0.82, width: 0.69, height: 0.022),
                textLine(text: "soon", minX: 0.173, minY: 0.85, width: 0.1, height: 0.013),
                textLine(text: "Message #lake-trip", minX: 0.061, minY: 0.924, width: 0.38),
            ], bottomEdge: chatAreaBottomEdge
        ).bottom == nil)
}

/// 見出しの画面で、下の端をまたぐ普通の高さの本文の行で終わる発言は、切り落とさないこと
/// (全体が見えている一番新しい発言の最後の行と見分けられないため、途切れた発言が残る方を選ぶ)
@Test func cutOffMessageEdgesKeepsBodyLineAtBottomEdge() {
    #expect(
        cutOffMessageEdges(
            lines: [
                textLine(text: "Jonas Pike 6:05 PM", minX: 0.173, minY: 0.2, width: 0.5),
                textLine(text: "Great, let us meet at eight then.", minX: 0.173, minY: 0.226, width: 0.59),
                textLine(text: "Aiko Brandt 6:07 PM", minX: 0.173, minY: 0.3, width: 0.5),
                textLine(text: "Should we book the cabin or camp?", minX: 0.173, minY: 0.326, width: 0.69),
                textLine(text: "Sam Rivera 6:09 PM", minX: 0.173, minY: 0.81, width: 0.5),
                textLine(text: "Let us do a final check on Friday at", minX: 0.173, minY: 0.836, width: 0.7),
                textLine(text: "nine in the evening to confirm the", minX: 0.173, minY: 0.862, width: 0.7),
                textLine(text: "time, the shopping, and who brings", minX: 0.173, minY: 0.888, width: 0.7),
                textLine(text: "Message #lake-trip", minX: 0.061, minY: 0.93, width: 0.38),
            ], bottomEdge: chatAreaBottomEdge
        ).bottom == nil)
}

/// 見出しの画面で、上のバーに隠れかけて低く読まれた見出しから始まる発言は、途切れた発言として、次の見出しの手前まで切り落とすこと
@Test func cutOffMessageEdgesCutsHeadedMessageWithClippedHeaderAtTop() throws {
    #expect(
        abs(
            try #require(
                cutOffMessageEdges(
                    lines: [
                        textLine(text: "Sam Rivera 6:02 PM", minX: 0.159, minY: 0.114, width: 0.364, height: 0.013),
                        textLine(text: "Nice, I will check the parking too.", minX: 0.159, minY: 0.138, width: 0.561),
                        textLine(text: "Aiko Brandt 6:02 PM", minX: 0.159, minY: 0.2, width: 0.37),
                        textLine(text: "Yes! I already packed the tent.", minX: 0.159, minY: 0.226, width: 0.55),
                        textLine(text: "Jonas Pike 6:05 PM", minX: 0.159, minY: 0.3, width: 0.36),
                        textLine(text: "Great, let us meet at eight then.", minX: 0.159, minY: 0.326, width: 0.59),
                    ], bottomEdge: chatAreaBottomEdge
                ).top) - 0.179) < 0.0001)
}

/// 見出しの画面で、上のバーに半分隠れて読み違えられた見出しの時刻 (上の端をまたぎ、本文より右から始まる行) のすぐ下の本文は、
/// 左端がそろわなくても同じ発言の行として、次の見出しの手前まで切り落とすこと。
/// 上の端をまたがない行と、またぐ行より右から始まる行は、左端がそろわなければ続きとみなさず、残すこと
@Test func cutOffMessageEdgesCutsBodyBelowMisreadHeaderTimeAtTop() throws {
    /// 一番上の行の位置だけを変えた画面の、上を切り落とす位置
    func topEdge(topLineMinX: CGFloat, topLineMinY: CGFloat) -> CGFloat? {
        cutOffMessageEdges(
            lines: [
                textLine(text: "louay at u•u2 rIV", minX: topLineMinX, minY: topLineMinY, width: 0.249, height: 0.015),
                textLine(text: "Nice, I'll check the parking too.", minX: 0.173, minY: 0.142, width: 0.598),
                textLine(text: "Aiko Brandt", minX: 0.173, minY: 0.18, width: 0.238),
                textLine(text: "Today at 6:02 PM", minX: 0.434, minY: 0.18, width: 0.258),
                textLine(text: "Yes! I already packed the tent.", minX: 0.173, minY: 0.205, width: 0.585),
                textLine(text: "Sam Rivera Today at 6:04 PM", minX: 0.168, minY: 0.3, width: 0.52),
                textLine(text: "Count me in.", minX: 0.173, minY: 0.325, width: 0.248),
            ], bottomEdge: chatAreaBottomEdge
        ).top
    }

    // 本文の下端 0.162 と、次の見出しの上端 0.18 の中間
    #expect(abs(try #require(topEdge(topLineMinX: 0.43, topLineMinY: 0.115)) - 0.171) < 0.0001)
    // 上の端 0.12 をまたがない: 一番上の行の下端 0.137 と、すぐ下の行の上端 0.142 の中間
    #expect(abs(try #require(topEdge(topLineMinX: 0.43, topLineMinY: 0.122)) - 0.1395) < 0.0001)
    // すぐ下の行の方が右から始まる: 一番上の行の下端 0.13 と、すぐ下の行の上端 0.142 の中間
    #expect(abs(try #require(topEdge(topLineMinX: 0.1, topLineMinY: 0.115)) - 0.136) < 0.0001)
}

/// 見出しの画面で、上のバーに半分隠れた見出しの名前と時刻が別々の行に読まれても (時刻を読み違えた時も正しく読んだ時も、読み違えた時刻だけが上の端 0.12 をまたがない時も)、本文を次の見出しの手前まで切り落とすこと
@Test(arguments: [
    (timeText: "louay at u•u2 rIV", nameMinY: 0.114, timeMinY: 0.115),
    (timeText: "Today at 6:02 PM", nameMinY: 0.114, timeMinY: 0.115),
    (timeText: "louay at u•u2 rIV", nameMinY: 0.118, timeMinY: 0.121),
])
func cutOffMessageEdgesCutsBodyBelowClippedNameAndTimeAtTop(timeText: String, nameMinY: CGFloat, timeMinY: CGFloat) throws {
    // 本文の下端 0.162 と、次の見出しの上端 0.18 の中間
    #expect(
        abs(
            try #require(
                cutOffMessageEdges(
                    lines: [
                        textLine(text: "Sam Rivera", minX: 0.173, minY: nameMinY, width: 0.22, height: 0.013),
                        textLine(text: timeText, minX: 0.43, minY: timeMinY, width: 0.249, height: 0.013),
                        textLine(text: "Nice, I'll check the parking too.", minX: 0.173, minY: 0.142, width: 0.598),
                        textLine(text: "Aiko Brandt", minX: 0.173, minY: 0.18, width: 0.238),
                        textLine(text: "Today at 6:02 PM", minX: 0.434, minY: 0.18, width: 0.258),
                        textLine(text: "Yes! I already packed the tent.", minX: 0.173, minY: 0.205, width: 0.585),
                        textLine(text: "Sam Rivera Today at 6:04 PM", minX: 0.168, minY: 0.3, width: 0.52),
                        textLine(text: "Count me in.", minX: 0.173, minY: 0.325, width: 0.248),
                    ], bottomEdge: chatAreaBottomEdge
                ).top) - 0.171) < 0.0001)
}

/// 見出しの画面で、見出しの右に、見出しより少し上から始まる別の文字があっても、その見出しから始まる発言の本文を残すこと
@Test func cutOffMessageEdgesKeepsBodyBelowHeaderBesideOtherTextAtTop() throws {
    // 見出しの右の文字の下端 0.133 と、本文の上端 0.146 の中間
    #expect(
        abs(
            try #require(
                cutOffMessageEdges(
                    lines: [
                        textLine(text: "NEW", minX: 0.88, minY: 0.119, width: 0.07, height: 0.014),
                        textLine(text: "Aiko Brandt 6:02 PM", minX: 0.173, minY: 0.121, width: 0.5),
                        textLine(text: "Yes! I already packed the tent.", minX: 0.173, minY: 0.146, width: 0.585),
                        textLine(text: "Sam Rivera 6:04 PM", minX: 0.173, minY: 0.2, width: 0.5),
                        textLine(text: "Count me in.", minX: 0.173, minY: 0.225, width: 0.248),
                    ], bottomEdge: chatAreaBottomEdge
                ).top) - 0.1395) < 0.0001)
}

/// 吹き出しの画面で、上の端をまたぐ右の吹き出しの行のすぐ下から始まる左の吹き出しの行は、見出しの画面と違い、同じ発言の続きとみなさないこと
@Test func cutOffMessageEdgesKeepsOtherBubbleBelowLineAcrossTopEdge() throws {
    // またぐ行の下端 0.124 と、すぐ下の吹き出しの上端 0.127 の中間
    #expect(
        abs(
            try #require(
                cutOffMessageEdges(
                    lines: [
                        textLine(text: "at the gate then.", minX: 0.55, minY: 0.104, width: 0.37),
                        textLine(text: "Okay", minX: 0.08, minY: 0.127, width: 0.1),
                        textLine(text: "Are you free today?", minX: 0.08, minY: 0.3, width: 0.5),
                    ], bottomEdge: chatAreaBottomEdge
                ).top) - 0.1255) < 0.0001)
}

/// 吹き出しの画面で、上の端をまたぐ右の吹き出しの行と同じ段にある左の吹き出しの行は、見出しの画面と違い、同じ発言の行とみなさず、その吹き出しの続きの行を残すこと
@Test func cutOffMessageEdgesKeepsOtherBubbleInSameRowAcrossTopEdge() throws {
    // またぐ行の下端 0.124 と、左の吹き出しの 2 行目の上端 0.127 の中間
    #expect(
        abs(
            try #require(
                cutOffMessageEdges(
                    lines: [
                        textLine(text: "at the gate then.", minX: 0.55, minY: 0.104, width: 0.37),
                        textLine(text: "Okay, I will bring", minX: 0.08, minY: 0.105, width: 0.35, height: 0.019),
                        textLine(text: "the tickets.", minX: 0.08, minY: 0.127, width: 0.25),
                        textLine(text: "Are you free today?", minX: 0.08, minY: 0.3, width: 0.5),
                    ], bottomEdge: chatAreaBottomEdge
                ).top) - 0.1255) < 0.0001)
}

/// 途切れた発言の行 (cutOffLines) の下に、全体が見えている 2 つの吹き出しが続く画面の、上を切り落とす位置
private func cutOffTopEdge(cutOffLines: [RecognizedTextLine]) -> CGFloat? {
    cutOffMessageEdges(
        lines: cutOffLines + [
            textLine(text: "Sure, the ticket gate works", minX: 0.164, minY: 0.26, width: 0.514),
            textLine(text: "Great, see you there", minX: 0.5, minY: 0.36, width: 0.42),
        ], bottomEdge: chatAreaBottomEdge
    ).top
}

/// 吹き出しの横の既読の印が、上の端で途切れた発言の行の間か、行より先に来ても、その発言の見えている行をすべて切り落とすこと。
/// 吹き出しの文がバーに隠れて印だけが見えている時は、印を切り落とすこと
@Test(arguments: ["Read", "既読"])
func cutOffMessageEdgesCutsMessageLinesAroundReadReceiptAtTop(readReceiptText: String) throws {
    // 印が行の間に挟まる: 最後の行の下端 0.222 と、次の吹き出しの上端 0.26 の中間
    #expect(
        abs(
            try #require(
                cutOffTopEdge(cutOffLines: [
                    textLine(text: "sister is visiting. Could we", minX: 0.364, minY: 0.124, width: 0.5),
                    textLine(text: "meet at the ticket gate and", minX: 0.364, minY: 0.15, width: 0.514),
                    textLine(text: "walk there together? It is only", minX: 0.364, minY: 0.176, width: 0.571),
                    textLine(text: readReceiptText, minX: 0.248, minY: 0.2, width: 0.075, height: 0.011),
                    textLine(text: "about ten minutes on foot.", minX: 0.364, minY: 0.202, width: 0.509),
                    textLine(text: "8:45 AM", minX: 0.206, minY: 0.216, width: 0.117, height: 0.012),
                ])) - 0.241) < 0.0001)
    // 印が行より先に来る: 行の下端 0.136 から、行の高さ 0.02 の 1.5 倍だけ下 (次の吹き出しとの中間 0.198 までは離さない)
    #expect(
        abs(
            try #require(
                cutOffTopEdge(cutOffLines: [
                    textLine(text: readReceiptText, minX: 0.248, minY: 0.114, width: 0.075, height: 0.011),
                    textLine(text: "then.", minX: 0.355, minY: 0.116, width: 0.112),
                    textLine(text: "6:05 PM", minX: 0.205, minY: 0.129, width: 0.117, height: 0.013),
                ])) - 0.166) < 0.0001)
    // 印だけが見えている: 印の下端 0.135 と、時刻の上端 0.139 の中間
    #expect(
        abs(
            try #require(
                cutOffTopEdge(cutOffLines: [
                    textLine(text: readReceiptText, minX: 0.248, minY: 0.124, width: 0.075, height: 0.011),
                    textLine(text: "6:05 PM", minX: 0.205, minY: 0.139, width: 0.117, height: 0.013),
                ])) - 0.137) < 0.0001)
}

/// 時刻と並んで読まれなかった既読の印と、吹き出しの左のアイコンを読んだ文字が、上の端で途切れた発言の行の間か先に来ても、その発言の見えている行をすべて切り落とすこと
@Test func cutOffMessageEdgesCutsMessageLinesAroundReadReceiptWithoutTimeAndIconMarkAtTop() throws {
    // 時刻の無い既読の印が行の間に挟まる: 最後の行の下端 0.222 と、次の吹き出しの上端 0.26 の中間
    #expect(
        abs(
            try #require(
                cutOffTopEdge(cutOffLines: [
                    textLine(text: "sister is visiting. Could we", minX: 0.364, minY: 0.124, width: 0.5),
                    textLine(text: "meet at the ticket gate and", minX: 0.364, minY: 0.15, width: 0.514),
                    textLine(text: "walk there together? It is only", minX: 0.364, minY: 0.176, width: 0.571),
                    textLine(text: "既読", minX: 0.248, minY: 0.2, width: 0.075, height: 0.011),
                    textLine(text: "about ten minutes on foot.", minX: 0.364, minY: 0.202, width: 0.509),
                ])) - 0.241) < 0.0001)
    // アイコンが行より先に来る: 最後の行の下端 0.192 から、行の高さ 0.022 の 1.5 倍だけ下 (次の吹き出しとの中間 0.226 までは離さない)
    #expect(
        abs(
            try #require(
                cutOffTopEdge(cutOffLines: [
                    textLine(text: "早", minX: 0.04, minY: 0.115, width: 0.07, height: 0.04),
                    textLine(text: "meet at the ticket gate and", minX: 0.163, minY: 0.118, width: 0.514, height: 0.022),
                    textLine(text: "walk there together? It is only", minX: 0.163, minY: 0.144, width: 0.571, height: 0.022),
                    textLine(text: "about ten minutes on foot.", minX: 0.163, minY: 0.17, width: 0.509, height: 0.022),
                ])) - 0.225) < 0.0001)
}

/// 上の端で途切れた発言の最後の行のすぐ下にある中央の知らせが、最後の行とは左端がそろわず、その 1 つ上の段の行とだけそろう時は、途切れた発言の続きとみなさず残すこと
@Test func cutOffMessageEdgesKeepsLineContinuingOnlyFromUpperRowAtTop() throws {
    // 途切れた発言の最後の行の下端 0.159 と、知らせの上端 0.161 の中間
    #expect(
        abs(
            try #require(
                cutOffTopEdge(cutOffLines: [
                    textLine(text: "I will wait near the ticket gate", minX: 0.29, minY: 0.124, width: 0.6),
                    textLine(text: "then.", minX: 0.32, minY: 0.145, width: 0.12, height: 0.014),
                    textLine(text: "Nora changed the group photo", minX: 0.26, minY: 0.161, width: 0.48),
                ])) - 0.16) < 0.0001)
}

/// 見出しの画面で、全体が見えている発言として返るのが 1 つだけの時 (一番上は上の端に近く、一番下は本文の隠れた見出し) も、
/// 上の端の見出しから始まる発言を切り落とさず、本文の隠れた一番下の見出しは切り落とすこと
@Test func cutOffMessageEdgesTreatsScreenWithOneReturnedHeadedMessageAsHeaded() throws {
    let edges = cutOffMessageEdges(
        lines: [
            textLine(text: "Alice 10:42", minX: 0.15, minY: 0.125, width: 0.3),
            textLine(text: "Are you free today?", minX: 0.15, minY: 0.149, width: 0.5),
            textLine(text: "Bob 10:43", minX: 0.15, minY: 0.3, width: 0.3),
            textLine(text: "Sure, what do you need?", minX: 0.15, minY: 0.324, width: 0.5),
            textLine(text: "Carol 10:44", minX: 0.15, minY: 0.86, width: 0.3),
        ], bottomEdge: chatAreaBottomEdge)

    #expect(edges.top == nil)
    // 本文の隠れた見出しの上端 0.86 から、行の高さ 0.02 の 1.5 倍だけ上
    #expect(abs(try #require(edges.bottom) - 0.83) < 0.0001)
}

/// 見出しの画面で、見出しのすぐ下の、時刻で終わる本文の行 (見出しと同じ形の文) で終わる一番下の発言は、本文の隠れた見出しとみなさず、切り落とさないこと
@Test func cutOffMessageEdgesKeepsBodyLineEndingWithTimeAtBottomEdge() {
    #expect(
        cutOffMessageEdges(
            lines: [
                textLine(text: "Jonas Pike 6:05 PM", minX: 0.173, minY: 0.2, width: 0.5),
                textLine(text: "Great, let us meet at eight then.", minX: 0.173, minY: 0.226, width: 0.59),
                textLine(text: "Aiko Brandt 6:07 PM", minX: 0.173, minY: 0.3, width: 0.5),
                textLine(text: "Should we book the cabin or camp?", minX: 0.173, minY: 0.326, width: 0.69),
                textLine(text: "Sam Rivera 6:09 PM", minX: 0.173, minY: 0.862, width: 0.5),
                textLine(text: "See you at 11:00", minX: 0.173, minY: 0.888, width: 0.4),
                textLine(text: "Message #lake-trip", minX: 0.061, minY: 0.93, width: 0.38),
            ], bottomEdge: chatAreaBottomEdge
        ).bottom == nil)
}
