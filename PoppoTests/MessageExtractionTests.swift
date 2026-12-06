import CoreGraphics
import Testing

@testable import Poppo

/// テスト用に、文字と位置 (左上が原点。画像の幅と高さを 1 とした値) から、読み取った 1 行を作る
private func textLine(text: String, minX: Double, minY: Double, width: Double) -> RecognizedTextLine {
    // 高さ 0.02: iPhone の画面 (高さ約 870pt) で、本文の 1 行 (約 17pt) にあたる値
    RecognizedTextLine(text: text, boundingBox: CGRect(x: minX, y: minY, width: width, height: 0.02))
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

/// 名前の右の時刻が時刻だけの形 (「10:42 AM」) で別の行として渡された時は、時刻を除き、名前と本文を 1 つの発言にすること。
/// 時刻だけの行は、吹き出しの横に出る送信時刻と位置で分けられないため、名前の段にあっても除く
@Test func timeOnlyLineInSameRowAsNameIsExcludedAndNameStaysWithBody() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice", minX: 0.15, minY: 0.2, width: 0.12),
            RecognizedTextLine(text: "10:42 AM", boundingBox: CGRect(x: 0.29, y: 0.204, width: 0.14, height: 0.015)),
            textLine(text: "Hello", minX: 0.15, minY: 0.224, width: 0.15),
        ]).map(\.text) == ["Alice\nHello"]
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

/// 画面の上のバー (相手やチャンネルの名前) と下の入力欄にあたる帯の行は発言に含めず、帯のすぐ内側の行は残すこと
/// (上は 0.12 の両側の 0.11 と 0.125、下は 0.9 の両側の 0.895 と 0.905)
@Test func linesInTopAndBottomBarsAreExcluded() {
    #expect(
        extractMessages(lines: [
            textLine(text: "#general", minX: 0.4, minY: 0.11, width: 0.2),
            textLine(text: "First message", minX: 0.08, minY: 0.125, width: 0.3),
            textLine(text: "Last message", minX: 0.08, minY: 0.875, width: 0.3),
            textLine(text: "Message #general", minX: 0.5, minY: 0.885, width: 0.4),
        ]).map(\.text) == ["First message", "Last message"]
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

/// 名前と時刻の見出しで発言が始まる画面では、行間が詰まっていても (本文と次の見出しの間が、同じ発言の続きとみなす間より狭くても)、見出しごとに発言を分けること
@Test func speakerHeadingsSplitTightlyStackedMessages() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "Can you review my PR?", minX: 0.15, minY: 0.224, width: 0.45),
            textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.256, width: 0.28),
            textLine(text: "Sure, I'll take a look", minX: 0.15, minY: 0.28, width: 0.4),
        ]).map(\.text) == ["Alice 10:42 AM\nCan you review my PR?", "Bob 10:45 AM\nSure, I'll take a look"]
    )
}

/// 時刻で終わる行が 1 つあるだけの吹き出しの画面では、その行を見出しとして扱わず、行で発言を分けないこと
@Test func bubbleLineEndingWithTimeDoesNotSplitMessage() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Let's meet at 10:30", minX: 0.08, minY: 0.2, width: 0.4),
            textLine(text: "in front of the station", minX: 0.08, minY: 0.224, width: 0.45),
            textLine(text: "Sounds good", minX: 0.55, minY: 0.3, width: 0.37),
        ]).map(\.text) == ["Let's meet at 10:30\nin front of the station", "Sounds good"]
    )
}

/// 見出しで発言が始まる画面では、上のバーのすぐ下にある見出しの無い行 (始まりが隠れた発言) と、本文の無い見出し (同じ名前の本文付きの見出しが画面にあるもの) を返さず、
/// 画面の途中にある見出しの無い発言は残すこと
@Test func headingChatExcludesCutOffFirstMessageAndHeadingWithoutBody() {
    #expect(
        extractMessages(lines: [
            textLine(text: "and bring the tent", minX: 0.15, minY: 0.125, width: 0.4),
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.17, width: 0.3),
            textLine(text: "Count me in", minX: 0.15, minY: 0.194, width: 0.3),
            textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.24, width: 0.28),
            textLine(text: "Me too", minX: 0.15, minY: 0.264, width: 0.2),
            textLine(text: "See you there", minX: 0.15, minY: 0.4, width: 0.3),
            textLine(text: "Alice 10:50 AM", minX: 0.15, minY: 0.6, width: 0.3),
        ]).map(\.text) == ["Alice 10:42 AM\nCount me in", "Bob 10:45 AM\nMe too", "See you there"]
    )
}

/// 見出しで発言が始まる画面で、上のバーのすぐ下にある見出しの無い行は、同じ名前の見出しが 2 つ以上あり、左端が見出しとそろい、
/// 発言の並ぶ範囲の上端から行の高さの 1.5 倍以内にある時だけ除くこと。3 つの条件のどれか 1 つだけが外れる時は、発言として残すこと
@Test func headingChatExcludesFirstMessageOnlyWhenNameRepeatsAndLeftEdgeMatchesAndNearTopEdge() {
    let headingMessages = [
        textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
        textLine(text: "Count me in", minX: 0.15, minY: 0.224, width: 0.3),
        textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.27, width: 0.28),
        textLine(text: "Me too", minX: 0.15, minY: 0.294, width: 0.2),
        textLine(text: "Alice 10:50 AM", minX: 0.15, minY: 0.34, width: 0.3),
        textLine(text: "See you there", minX: 0.15, minY: 0.364, width: 0.3),
    ]
    let headingMessageTexts = ["Alice 10:42 AM\nCount me in", "Bob 10:45 AM\nMe too", "Alice 10:50 AM\nSee you there"]
    #expect(
        extractMessages(lines: [textLine(text: "and bring the tent", minX: 0.15, minY: 0.125, width: 0.4)] + headingMessages).map(\.text)
            == headingMessageTexts
    )
    #expect(
        extractMessages(lines: [textLine(text: "and bring the tent", minX: 0.22, minY: 0.125, width: 0.4)] + headingMessages).map(\.text)
            == ["and bring the tent"] + headingMessageTexts
    )
    #expect(
        extractMessages(lines: [textLine(text: "and bring the tent", minX: 0.15, minY: 0.155, width: 0.4)] + headingMessages).map(\.text)
            == ["and bring the tent"] + headingMessageTexts
    )
    #expect(
        extractMessages(lines: [textLine(text: "and bring the tent", minX: 0.15, minY: 0.125, width: 0.4)] + headingMessages.prefix(4)).map(\.text)
            == ["and bring the tent"] + headingMessageTexts.prefix(2)
    )
    // 本文の無い見出しは、左端が見出しとそろわない時は残す
    #expect(
        extractMessages(lines: headingMessages + [textLine(text: "Alice 10:55 AM", minX: 0.25, minY: 0.6, width: 0.3)]).map(\.text)
            == headingMessageTexts + ["Alice 10:55 AM"]
    )
}

/// 左に並ぶ吹き出しの画面で、時刻で終わる 1 行目を持つ発言が 2 つあっても (見出しの形の行が同じ左端に 2 つある)、
/// 上のバーのすぐ下にある全体が見えている吹き出しを除かないこと
@Test func bubblesWithTimeEndingFirstLinesDoNotDropTopBubble() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Good morning", minX: 0.08, minY: 0.125, width: 0.3),
            textLine(text: "Lets meet at 10:30", minX: 0.08, minY: 0.2, width: 0.4),
            textLine(text: "in front of the station", minX: 0.08, minY: 0.224, width: 0.45),
            textLine(text: "Lunch at 12:00", minX: 0.08, minY: 0.3, width: 0.3),
            textLine(text: "at the cafe", minX: 0.08, minY: 0.324, width: 0.3),
        ]).map(\.text) == ["Good morning", "Lets meet at 10:30\nin front of the station", "Lunch at 12:00\nat the cafe"]
    )
}

/// 高さのある 1〜2 文字の行でも、3 文字以上の時、右の行が離れている時、右の行が上下の範囲に無い時は、アイコンとみなさず発言に残すこと
@Test func tallShortLineIsKeptWhenLongerOrRightLineIsFarOrOnAnotherRow() {
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "●●●", boundingBox: CGRect(x: 0.04, y: 0.19, width: 0.1, height: 0.05)),
            textLine(text: "Hello there", minX: 0.15, minY: 0.2, width: 0.3),
        ]).map(\.text) == ["●●● Hello there"]
    )
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "●", boundingBox: CGRect(x: 0.04, y: 0.19, width: 0.03, height: 0.05)),
            textLine(text: "Hello there", minX: 0.2, minY: 0.2, width: 0.3),
        ]).map(\.text) == ["●", "Hello there"]
    )
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "●", boundingBox: CGRect(x: 0.04, y: 0.19, width: 0.1, height: 0.05)),
            textLine(text: "Hello there", minX: 0.15, minY: 0.26, width: 0.3),
        ]).map(\.text) == ["●", "Hello there"]
    )
}

/// 吹き出しの上の名前だけの行の候補にならない形 (2 行ある・下の発言の左端が画面の幅の 4% を超えて右・下の発言との間が行の高さの 2 倍を超える) は、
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
        extractMessages(lines: lines([["Aiko", "Brandt"], ["Sam", "Rivera"]], 0.16, 0.05)).map(\.text)
            == ["Aiko\nBrandt", "Camping sounds fun", "Sam\nRivera", "Camping sounds fun"]
    )
    #expect(
        extractMessages(lines: lines([["Aiko Brandt"], ["Sam Rivera"]], 0.19, 0.034)).map(\.text)
            == ["Aiko Brandt", "Camping sounds fun", "Sam Rivera", "Camping sounds fun"]
    )
    #expect(
        extractMessages(lines: lines([["Aiko Brandt"], ["Sam Rivera"]], 0.16, 0.045)).map(\.text)
            == ["Aiko Brandt", "Camping sounds fun", "Sam Rivera", "Camping sounds fun"]
    )
}

/// 見出しで発言が始まる画面で、時刻で終わる本文の最後の行 (時刻より前の文字が、本文付きの見出しのどれとも違う行) は、
/// 見出しとして切り離さず発言に残すこと。本文の無い見出しも、同じ名前の本文付きの見出しが画面に無い時は残すこと
@Test func headingChatKeepsTimeEndingLinesWhoseNameMatchesNoHeadingWithBody() {
    #expect(
        extractMessages(lines: [
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "Can we meet", minX: 0.15, minY: 0.224, width: 0.3),
            textLine(text: "tomorrow at 10:30", minX: 0.15, minY: 0.248, width: 0.35),
            textLine(text: "Bob 10:45 AM", minX: 0.15, minY: 0.3, width: 0.28),
            textLine(text: "Sure", minX: 0.15, minY: 0.324, width: 0.1),
            textLine(text: "Carol 10:55 AM", minX: 0.15, minY: 0.7, width: 0.3),
        ]).map(\.text) == ["Alice 10:42 AM\nCan we meet\ntomorrow at 10:30", "Bob 10:45 AM\nSure", "Carol 10:55 AM"]
    )
}

/// 既読の印の語 (「Read」) は、右により高い行があっても、左右の間が離れている時、右の行の上下の範囲から外れている時、右の行が時刻だけの時は、発言として残すこと
@Test func readReceiptWordIsKeptWhenTallerLineIsFarOrOnAnotherRowOrTimeOnly() {
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "Read", boundingBox: CGRect(x: 0.25, y: 0.207, width: 0.07, height: 0.012)),
            textLine(text: "10:42", minX: 0.36, minY: 0.2, width: 0.1),
        ]).map(\.text) == ["Read"]
    )
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "Read", boundingBox: CGRect(x: 0.1, y: 0.207, width: 0.07, height: 0.012)),
            textLine(text: "Sounds good to me", minX: 0.36, minY: 0.2, width: 0.5),
        ]).map(\.text) == ["Sounds good to me", "Read"]
    )
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "Read", boundingBox: CGRect(x: 0.25, y: 0.23, width: 0.07, height: 0.012)),
            textLine(text: "Sounds good to me", minX: 0.36, minY: 0.2, width: 0.5),
        ]).map(\.text) == ["Sounds good to me", "Read"]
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

/// 4 つの離れた行が並ぶ段が 2 つあっても、列の位置がそろわない時は、アプリのアイコンの画面とみなさず行を発言として返すこと
@Test func rowsWithMisalignedColumnsAreNotIconGrid() {
    #expect(
        extractMessages(
            lines: zip(["Messages", "Calendar", "Photos", "Camera"], [0.09, 0.33, 0.56, 0.78]).map { textLine(text: $0, minX: $1, minY: 0.37, width: 0.12) }
                + zip(["Mail", "Clock", "Maps", "Weather"], [0.03, 0.25, 0.47, 0.69]).map { textLine(text: $0, minX: $1, minY: 0.5, width: 0.12) }
        ).count == 8
    )
}

/// 名前の右端に日付があり下に発言が続く項目が 3 つあっても、名前の左端がそろわない時と、日付の右端がそろわない時は、
/// トークの一覧の画面とみなさず行を発言として返すこと
@Test func entriesWithMisalignedNamesOrDatesAreNotConversationList() {
    let entries = { (nameMinXs: [Double], dateMinXs: [Double]) in
        zip([0.19, 0.28, 0.37], zip(nameMinXs, dateMinXs)).flatMap { minY, minXs in
            [
                textLine(text: "Nora Whitfield", minX: minXs.0, minY: minY, width: 0.25),
                textLine(text: "Yesterday", minX: minXs.1, minY: minY, width: 0.13),
                textLine(text: "Can you review the mockups?", minX: minXs.0, minY: minY + 0.024, width: 0.6),
            ]
        }
    }
    #expect(extractMessages(lines: entries([0.2, 0.25, 0.3], [0.83, 0.83, 0.83])).count == 9)
    #expect(extractMessages(lines: entries([0.2, 0.2, 0.2], [0.83, 0.8, 0.77])).count == 9)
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

/// 見出しで発言が始まる画面では、見出しの枠が低く、本文との間が同じ発言の続きとみなす間 (低い方の行の高さの 0.75 倍) を超えても、
/// 低い方の行の高さ以内なら見出しと本文を 1 つの発言にすること (間は見出しの高さ 0.015 の 0.87 倍)。
/// 見出しで始まる画面でない時は、同じ間でも別の発言にすること
@Test func bodyRightBelowLowSpeakerHeadingJoinsOnlyInHeadingChat() {
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "Alice 10:42 AM", boundingBox: CGRect(x: 0.15, y: 0.2, width: 0.3, height: 0.015)),
            textLine(text: "Hello", minX: 0.15, minY: 0.228, width: 0.15),
            RecognizedTextLine(text: "Bob 10:45 AM", boundingBox: CGRect(x: 0.15, y: 0.3, width: 0.28, height: 0.015)),
            textLine(text: "Hi", minX: 0.15, minY: 0.328, width: 0.1),
        ]).map(\.text) == ["Alice 10:42 AM\nHello", "Bob 10:45 AM\nHi"]
    )
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "See you at 10:30", boundingBox: CGRect(x: 0.08, y: 0.2, width: 0.3, height: 0.015)),
            textLine(text: "Thanks", minX: 0.08, minY: 0.228, width: 0.15),
        ]).map(\.text) == ["See you at 10:30", "Thanks"]
    )
}

/// 日本語以外の既読の印 (「Read」「Leido 2」。文字の読み取りがアクセント記号を落とした形を含む) は、すぐ右により高い行 (吹き出しの文) がある時だけ発言に含めず、
/// 1 語だけの発言の「Read」と、同じ高さの語が右に続く「Lu」は発言として残すこと
@Test func readReceiptWordsAreExcludedOnlyBesideTallerBubbleLine() {
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "Read", boundingBox: CGRect(x: 0.25, y: 0.207, width: 0.07, height: 0.012)),
            textLine(text: "Sounds good to me", minX: 0.36, minY: 0.2, width: 0.5),
            RecognizedTextLine(text: "Leido 2", boundingBox: CGRect(x: 0.23, y: 0.307, width: 0.09, height: 0.012)),
            textLine(text: "Hasta luego", minX: 0.36, minY: 0.3, width: 0.5),
            textLine(text: "Read", minX: 0.08, minY: 0.5, width: 0.08),
            textLine(text: "Lu", minX: 0.08, minY: 0.6, width: 0.03),
            textLine(text: "et approuvé", minX: 0.14, minY: 0.6, width: 0.2),
        ]).map(\.text) == ["Sounds good to me", "Hasta luego", "Read", "Lu et approuvé"]
    )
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

/// 文字として読まれたアイコン (名前の行のすぐ左の、高さが名前の行の 1.8 倍以上ある 1〜2 文字の行) は発言に含めず、名前の行につながないこと。
/// 同じ高さで横に並ぶ 2 文字の語は残すこと
@Test func iconReadAsTextIsExcludedButShortWordOfSameHeightIsKept() {
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "●", boundingBox: CGRect(x: 0.04, y: 0.19, width: 0.1, height: 0.05)),
            textLine(text: "Alice 10:42 AM", minX: 0.15, minY: 0.2, width: 0.3),
            textLine(text: "Hello", minX: 0.15, minY: 0.224, width: 0.2),
            textLine(text: "OK", minX: 0.08, minY: 0.4, width: 0.05),
            textLine(text: "then", minX: 0.14, minY: 0.4, width: 0.08),
        ]).map(\.text) == ["Alice 10:42 AM\nHello", "OK then"]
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

/// 名前の行と同じ段に行があり下に発言が続く項目が 3 つあっても、同じ段の行の右端が画面の右端に寄っていない時、同じ段の行が名前のすぐ右から始まる時、
/// 名前の行の上に続く行がある時は、トークの一覧の画面とみなさず行を発言として返すこと
@Test func entriesAreNotConversationListWhenDateIsNotAtRightEdgeOrAdjacentOrNameIsNotFirstLine() {
    let entries = { (minYs: [Double], nameWidth: Double, dateMinX: Double, dateWidth: Double, hasLineAbove: Bool) in
        minYs.flatMap { minY in
            (hasLineAbove ? [textLine(text: "Pinned", minX: 0.2, minY: minY - 0.024, width: 0.2)] : []) + [
                textLine(text: "Nora Whitfield", minX: 0.2, minY: minY, width: nameWidth),
                textLine(text: "Yesterday", minX: dateMinX, minY: minY, width: dateWidth),
                textLine(text: "Can you review the mockups?", minX: 0.2, minY: minY + 0.024, width: 0.6),
            ]
        }
    }
    #expect(extractMessages(lines: entries([0.19, 0.28, 0.37], 0.25, 0.7, 0.13, false)).count == 9)
    #expect(
        extractMessages(lines: entries([0.19, 0.28, 0.37], 0.65, 0.87, 0.1, false)).map(\.text)
            == Array(repeating: "Nora Whitfield Yesterday\nCan you review the mockups?", count: 3)
    )
    #expect(extractMessages(lines: entries([0.19, 0.29, 0.39], 0.25, 0.83, 0.13, true)).count == 9)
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

/// 短い吹き出しの文 (「Hi」) は、すぐ右に小さな送信時刻があっても、アイコンとみなさず発言として残すこと
@Test func shortBubbleBesideSmallTimeIsKept() {
    #expect(
        extractMessages(lines: [
            RecognizedTextLine(text: "Hi", boundingBox: CGRect(x: 0.08, y: 0.3, width: 0.05, height: 0.025)),
            RecognizedTextLine(text: "10:42", boundingBox: CGRect(x: 0.17, y: 0.31, width: 0.08, height: 0.012)),
        ]).map(\.text) == ["Hi"]
    )
}
