import CoreGraphics
import Foundation
import Testing

@testable import Poppo

// 入力欄に打っている文と、システムのキーボードを、発言として読まないことを、読んだ行の位置を直に渡して確かめる
// (描いた画面を通した確認は PoppoTests/ClosedLoopKeyboardSessionTests.swift の longDraftWithPoppo と typeWithSystemQwerty)

/// 文字と位置 (左上が原点。画像の幅と高さを 1 とした値) から、読み取った 1 行を作る
private func inputBarTestLine(text: String, minX: Double, minY: Double, width: Double, height: Double = 0.02) -> RecognizedTextLine {
    // 高さ 0.02: iPhone の画面 (高さ約 870pt) で、本文の 1 行 (約 17pt) にあたる値
    RecognizedTextLine(text: text, boundingBox: CGRect(x: minX, y: minY, width: width, height: height))
}

/// 最後の発言。入力欄の文との間は 0.03 (行の高さより広い)
private let inputBarTestLastMessageLine = inputBarTestLine(text: "We could move the settings link.", minX: 0.15, minY: 0.36, width: 0.6)

/// 3 行に伸びた入力欄の文。行の間は 0.005 (行の高さの 4 分の 1)。一番下の行だけが、入力欄が 1 行の時の高さ (0.42〜0.5) の中にある
private let inputBarTestDraftLines = [
    inputBarTestLine(text: "That sounds like a good plan to me. I", minX: 0.15, minY: 0.41, width: 0.6),
    inputBarTestLine(text: "can review the onboarding flow this", minX: 0.15, minY: 0.435, width: 0.6),
    inputBarTestLine(text: "afternoon and send you my notes.", minX: 0.15, minY: 0.46, width: 0.6),
]

/// 入力欄が上に伸びたぶんの行 (入力欄の行のすぐ上に、行の間を詰めて続く行) を除き、間の空いた最後の発言は残すこと
@Test func linesAboveInputBarRemovesDraftLinesGrownUpward() {
    #expect(
        linesAboveInputBar(lines: [inputBarTestLastMessageLine] + inputBarTestDraftLines, inputBarBottomEdge: 0.5, inputBarTopEdge: 0.42).map(\.text)
            == [inputBarTestLastMessageLine.text]
    )
}

/// 入力欄の行のすぐ上にあっても、行の間が行の高さの 0.45 倍 (0.009) 以上空いた行は、発言として残すこと (ここでは 0.010)。0.006 の間の行は除くこと
@Test func linesAboveInputBarKeepsLineSeparatedByGap() {
    let draftLine = inputBarTestLine(text: "Sounds good to me.", minX: 0.15, minY: 0.445, width: 0.4)
    #expect(
        linesAboveInputBar(lines: [inputBarTestLine(text: "See you tomorrow.", minX: 0.15, minY: 0.415, width: 0.4), draftLine], inputBarBottomEdge: 0.5, inputBarTopEdge: 0.44)
            .map(\.text) == ["See you tomorrow."]
    )
    #expect(
        linesAboveInputBar(lines: [inputBarTestLine(text: "See you tomorrow.", minX: 0.15, minY: 0.419, width: 0.4), draftLine], inputBarBottomEdge: 0.5, inputBarTopEdge: 0.44)
            .isEmpty
    )
}

/// 入力欄の行と枠が重なる上の行は、重なりが行の高さの半分 (0.01) までなら続きの行として除き (ここでは 0.009)、半分より深ければ残すこと (ここでは 0.011)
@Test func linesAboveInputBarFollowsLineOverlappingUpToHalfOfLineHeight() {
    let draftLine = inputBarTestLine(text: "Sounds good to me.", minX: 0.15, minY: 0.445, width: 0.4)
    #expect(
        linesAboveInputBar(lines: [inputBarTestLine(text: "That sounds fine and", minX: 0.15, minY: 0.434, width: 0.4), draftLine], inputBarBottomEdge: 0.5, inputBarTopEdge: 0.457)
            .isEmpty
    )
    #expect(
        linesAboveInputBar(lines: [inputBarTestLine(text: "That sounds fine and", minX: 0.15, minY: 0.437, width: 0.4, height: 0.019), draftLine], inputBarBottomEdge: 0.5, inputBarTopEdge: 0.457)
            .map(\.text) == ["That sounds fine and"]
    )
}

/// 入力欄の行のすぐ上に行の間を詰めてあっても、横に重ならない行 (入力欄の文の右の外・左の外にある行) は残すこと
@Test func linesAboveInputBarKeepsLineNotOverlappingHorizontally() {
    // 上の行の下の端は 0.439 で、入力欄の高さ (0.44 から) の外。入力欄の行 (0.445 から) との間は 0.006 で、横に重なっていれば除かれる近さ
    #expect(
        linesAboveInputBar(
            lines: [inputBarTestLine(text: "11:02", minX: 0.8, minY: 0.419, width: 0.1), inputBarTestLine(text: "Sounds good to me.", minX: 0.15, minY: 0.445, width: 0.4)],
            inputBarBottomEdge: 0.5,
            inputBarTopEdge: 0.44
        ).map(\.text) == ["11:02"]
    )
    #expect(
        linesAboveInputBar(
            lines: [inputBarTestLine(text: "Add", minX: 0.02, minY: 0.419, width: 0.1), inputBarTestLine(text: "Sounds good to me.", minX: 0.15, minY: 0.445, width: 0.4)],
            inputBarBottomEdge: 0.5,
            inputBarTopEdge: 0.44
        ).map(\.text) == ["Add"]
    )
}

/// 入力欄の高さの中に行が無い時 (何も打っていない入力欄の薄い文字が読めなかった時) は、上の行を除かないこと
@Test func linesAboveInputBarKeepsLinesWithoutDraft() {
    #expect(linesAboveInputBar(lines: [inputBarTestLastMessageLine], inputBarBottomEdge: 0.5, inputBarTopEdge: 0.42).map(\.text) == [inputBarTestLastMessageLine.text])
}

/// 全員の発言が左に並ぶ画面の、見出し (名前と時刻) と発言 1 つ
private let inputBarTestChatLines = [
    inputBarTestLine(text: "Priya Nakamoto 11:02 AM", minX: 0.15, minY: 0.30, width: 0.45),
    inputBarTestLine(text: "We could move the settings link.", minX: 0.15, minY: 0.325, width: 0.6),
]

/// 英語のキーボードの、キーの段として読める 2 つの段 (2 段目と 3 段目。段の間隔は 0.0625) と、その下の段
private let inputBarTestKeyRowLines = [
    inputBarTestLine(text: "a s d f g h j k l", minX: 0.05, minY: 0.7525, width: 0.9),
    inputBarTestLine(text: "z x c v b n m", minX: 0.15, minY: 0.815, width: 0.7),
    inputBarTestLine(text: "space", minX: 0.43, minY: 0.8775, width: 0.14),
]

/// キーの 1 段目で読めた文字が 2 つだけ (キーの段とみなされない) の時も、1 段目をキーの段として数え、入力欄の文を発言として読まないこと。
/// 入力欄の文は 1 段目から段の間隔の 1.8 倍上にある (2 段目から数えると 2.8 倍上で、除く範囲の外になる)
@Test func extractMessagesRemovesDraftWhenTopKeyRowIsReadAsTwoLetters() {
    #expect(
        extractMessages(
            lines: inputBarTestChatLines
                + [
                    inputBarTestLine(text: "Sounds good to me, let us do that.", minX: 0.15, minY: 0.58, width: 0.62),
                    inputBarTestLine(text: "t", minX: 0.44, minY: 0.69, width: 0.02),
                    // 暗い外観では「q」を「9」と読んだ
                    inputBarTestLine(text: "9", minX: 0.04, minY: 0.69, width: 0.02),
                ] + inputBarTestKeyRowLines
        ).map(\.text) == ["Priya Nakamoto 11:02 AM\nWe could move the settings link."]
    )
}

/// キーの段として読めた一番上の段の 1 段ぶん上に、1 文字の語だけの段が無い時は、読めた段を 1 段目として数え、その 2 段ぶんより上の発言を残すこと
/// (1 段目の位置を画面の下の端から決めつけない: ホームへ戻る印の帯が無い端末では、下の端からの段の数が違う)
@Test func extractMessagesKeepsLastMessageWhenNoSingleLetterRowIsAboveKeyRows() {
    #expect(
        extractMessages(
            lines: [
                inputBarTestLine(text: "Priya Nakamoto 11:02 AM", minX: 0.15, minY: 0.555, width: 0.45),
                inputBarTestLine(text: "We could move the settings link.", minX: 0.15, minY: 0.58, width: 0.6),
                inputBarTestLine(text: "q w e r t y u i o p", minX: 0.02, minY: 0.75, width: 0.96),
                inputBarTestLine(text: "a s d f g h j k l", minX: 0.05, minY: 0.8125, width: 0.9),
            ]
        ).map(\.text) == ["Priya Nakamoto 11:02 AM\nWe could move the settings link."]
    )
}

/// 1 段ぶん上にある段でも、1 文字でない語が入った段 (変換の候補の段「I Thanks The」) は、キーの段として数えないこと:
/// 数えると、除く範囲が 1 段ぶん上に広がり、入力欄の上の最後の発言を除く
@Test func extractMessagesDoesNotCountCandidateRowAsKeyRow() {
    #expect(
        extractMessages(
            lines: [
                inputBarTestLine(text: "Priya Nakamoto 11:02 AM", minX: 0.15, minY: 0.455, width: 0.45),
                inputBarTestLine(text: "We could move the settings link.", minX: 0.15, minY: 0.48, width: 0.6),
                inputBarTestLine(text: "I", minX: 0.16, minY: 0.63, width: 0.01),
                inputBarTestLine(text: "Thanks", minX: 0.43, minY: 0.63, width: 0.14),
                inputBarTestLine(text: "The", minX: 0.79, minY: 0.63, width: 0.08),
                inputBarTestLine(text: "q w e r t y u i o p", minX: 0.02, minY: 0.6925, width: 0.96),
                inputBarTestLine(text: "a s d f g h j k l", minX: 0.05, minY: 0.755, width: 0.9),
            ]
        ).map(\.text) == ["Priya Nakamoto 11:02 AM\nWe could move the settings link."]
    )
}

/// キーボードが出ていない画面で、書きかけの文で入力欄が 3 行に伸びている時も、伸びたぶんの行を発言として読まないこと
/// (一番下の行だけが入力欄の段 (画面の下の 10%) の中にある)
@Test func extractMessagesRemovesGrownDraftWithoutKeyboard() {
    #expect(
        extractMessages(
            lines: [
                inputBarTestLine(text: "Priya Nakamoto 11:02 AM", minX: 0.15, minY: 0.75, width: 0.45),
                inputBarTestLine(text: "We could move the settings link.", minX: 0.15, minY: 0.775, width: 0.6),
                inputBarTestLine(text: "That sounds like a good plan to me. I", minX: 0.15, minY: 0.855, width: 0.6),
                inputBarTestLine(text: "can review the onboarding flow this", minX: 0.15, minY: 0.88, width: 0.6),
                inputBarTestLine(text: "afternoon and send you my notes.", minX: 0.15, minY: 0.905, width: 0.6),
            ]
        ).map(\.text) == ["Priya Nakamoto 11:02 AM\nWe could move the settings link."]
    )
}

/// キーボードが出す「何分前の内容か」の文は、渡した今の時刻から数え、渡した locale の言葉で返すこと。
/// 読んだ時刻が今の時刻より後 (時計が戻った時) でも、先の時刻の文 (「in 2 minutes」) にしないこと
@Test func keyboardReadingAgeTextCountsFromGivenNow() {
    let now = Date(timeIntervalSinceReferenceDate: 10_000)
    #expect(keyboardReadingAgeText(capturedAt: now.addingTimeInterval(-120), now: now, locale: Locale(identifier: "en_US")) == "2 minutes ago")
    #expect(keyboardReadingAgeText(capturedAt: now.addingTimeInterval(-120), now: now, locale: Locale(identifier: "ja_JP")) == "2 分前")
    #expect(keyboardReadingAgeText(capturedAt: now, now: now, locale: Locale(identifier: "en_US")) == "now")
    #expect(keyboardReadingAgeText(capturedAt: now.addingTimeInterval(120), now: now, locale: Locale(identifier: "en_US")) == "now")
}

/// キーの段として読めた 2 つの段 (3 段目と、その下の段ではなく「z x c…」と「a s d…」) の上に、1 文字の語だけの段が 2 段続く時は、2 段ともキーの段として数えること。
/// 3 段続いても、数えるのは 2 段までであること (3 段目の 1 文字の語の段は、発言の行として残る)
@Test func extractMessagesCountsUpToTwoSingleLetterRowsAboveKeyRows() {
    /// 1 文字の語だけの段を、上端の位置 (minY) に置いた行
    func singleLetterRow(minY: Double) -> [RecognizedTextLine] {
        [inputBarTestLine(text: "t", minX: 0.44, minY: minY, width: 0.02), inputBarTestLine(text: "9", minX: 0.04, minY: minY, width: 0.02)]
    }
    let keyRows = [
        inputBarTestLine(text: "a s d f g h j k l", minX: 0.05, minY: 0.8125, width: 0.9),
        inputBarTestLine(text: "z x c v b n m", minX: 0.15, minY: 0.875, width: 0.7),
    ]
    // 入力欄の文は、2 段たどった先 (0.6875) から段の間隔の 1.8 倍上。1 段しかたどらないと、除く範囲の外になる
    #expect(
        extractMessages(
            lines: inputBarTestChatLines + [inputBarTestLine(text: "Sounds good to me, let us do that.", minX: 0.15, minY: 0.575, width: 0.62)] + singleLetterRow(minY: 0.6875)
                + singleLetterRow(minY: 0.75) + keyRows
        ).map(\.text) == ["Priya Nakamoto 11:02 AM\nWe could move the settings link."]
    )
    // 3 段続く時: 3 段目 (0.625) はキーの段に数えない。入力欄の文 (0.5125) は 2 段たどった先から 2.8 倍上で、除く範囲の外に残る
    #expect(
        extractMessages(
            lines: inputBarTestChatLines + [inputBarTestLine(text: "Sounds good to me, let us do that.", minX: 0.15, minY: 0.5125, width: 0.62)]
                + singleLetterRow(minY: 0.625) + singleLetterRow(minY: 0.6875) + singleLetterRow(minY: 0.75) + keyRows
        ).map(\.text).contains { $0.contains("Sounds good to me, let us do that.") }
    )
}

/// 1 段ぶん上にある 1 文字の語の段でも、記号だけの段 (「+」「>」) は、キーの段として数えないこと
@Test func extractMessagesDoesNotCountSymbolRowAsKeyRow() {
    #expect(
        extractMessages(
            lines: [
                inputBarTestLine(text: "Priya Nakamoto 11:02 AM", minX: 0.15, minY: 0.455, width: 0.45),
                inputBarTestLine(text: "We could move the settings link.", minX: 0.15, minY: 0.48, width: 0.6),
                inputBarTestLine(text: "+", minX: 0.05, minY: 0.63, width: 0.02),
                inputBarTestLine(text: ">", minX: 0.9, minY: 0.63, width: 0.02),
                inputBarTestLine(text: "q w e r t y u i o p", minX: 0.02, minY: 0.6925, width: 0.96),
                inputBarTestLine(text: "a s d f g h j k l", minX: 0.05, minY: 0.755, width: 0.9),
            ]
        ).map(\.text) == ["Priya Nakamoto 11:02 AM\nWe could move the settings link."]
    )
}

/// キーボードが出ていない画面で、入力欄の案内の文字 (「Message #design-team」) のすぐ上 (行の高さの半分の間) に最後の発言がある時は、その発言を残すこと
/// (案内の文字は書きかけの文ではないが、入力欄の段の行として、上へたどる元になる)
@Test func extractMessagesKeepsLastMessageJustAboveInputPlaceholder() {
    #expect(
        extractMessages(
            lines: [
                inputBarTestLine(text: "Priya Nakamoto 11:02 AM", minX: 0.15, minY: 0.82, width: 0.45),
                inputBarTestLine(text: "We could move the settings link.", minX: 0.15, minY: 0.845, width: 0.6),
                inputBarTestLine(text: "Sure, after lunch works.", minX: 0.15, minY: 0.87, width: 0.6),
                inputBarTestLine(text: "Message #design-team", minX: 0.15, minY: 0.9, width: 0.5),
            ]
        ).map(\.text) == ["Priya Nakamoto 11:02 AM\nWe could move the settings link.\nSure, after lunch works."]
    )
}

/// 案内の文字と最後の発言の間が、入力欄に打った文の行の間と同じくらい狭い時 (0.006。行の高さの 0.45 倍の 0.009 より狭い) も、名前と時刻の見出しのある発言は残すこと。
/// 見出しの名前と時刻が、1 行に読まれた時 (separateTimeMinY が nil) と、別々の行に読まれた時 (時刻の上端が名前と同じ 0.824 と、少し下の 0.826) のすべて
@Test(arguments: [nil, 0.824, 0.826])
func extractMessagesKeepsHeadedMessageTightlyAboveInputPlaceholder(separateTimeMinY: Double?) {
    #expect(
        extractMessages(
            lines: (separateTimeMinY.map {
                [
                    inputBarTestLine(text: "Alice", minX: 0.15, minY: 0.824, width: 0.28),
                    inputBarTestLine(text: "11:02 AM", minX: 0.45, minY: $0, width: 0.15),
                ]
            } ?? [inputBarTestLine(text: "Alice 11:02 AM", minX: 0.15, minY: 0.824, width: 0.45)]) + [
                inputBarTestLine(text: "We could move the settings link.", minX: 0.15, minY: 0.849, width: 0.6),
                inputBarTestLine(text: "Sure, after lunch works.", minX: 0.15, minY: 0.874, width: 0.6),
                inputBarTestLine(text: "Message #design-team", minX: 0.15, minY: 0.9, width: 0.5),
            ]
        ).map(\.text) == ["Alice 11:02 AM\nWe could move the settings link.\nSure, after lunch works."]
    )
}

/// 案内の文字と最後の発言の間が狭い時 (0.006) に、見出しと本文の間が、入力欄に打った文の行の間 (行の高さの 0.45 倍) より広く (0.010。0.5 倍) ても、
/// 見出しのある発言を残すこと
@Test func extractMessagesKeepsMessageWithLooseHeaderTightlyAboveInputPlaceholder() {
    #expect(
        extractMessages(
            lines: [
                inputBarTestLine(text: "Alice 11:02 AM", minX: 0.15, minY: 0.844, width: 0.45),
                inputBarTestLine(text: "Sure, after lunch works.", minX: 0.15, minY: 0.874, width: 0.6),
                inputBarTestLine(text: "Message #design-team", minX: 0.15, minY: 0.9, width: 0.5),
            ]
        ).map(\.text) == ["Alice 11:02 AM\nSure, after lunch works."]
    )
}

/// 入力欄に打った 2 行の文の上の行が時刻で終わっていても、見出しとみなさずに除くこと (見出しの下には本文の行がある)
@Test func linesAboveInputBarRemovesTwoLineDraftWhoseFirstLineEndsWithTime() {
    #expect(
        linesAboveInputBar(
            lines: [
                inputBarTestLastMessageLine,
                inputBarTestLine(text: "Let's meet at the station at 10:45", minX: 0.15, minY: 0.435, width: 0.6),
                inputBarTestLine(text: "and walk together.", minX: 0.15, minY: 0.46, width: 0.4),
            ],
            inputBarBottomEdge: 0.5,
            inputBarTopEdge: 0.458
        ).map(\.text) == [inputBarTestLastMessageLine.text]
    )
}

/// 入力欄に打った文の行と違う段に時刻だけの行 (吹き出しの送信時刻) がある時と、同じ段のすぐ右に時刻でない文字がある時は、
/// 打った文の行を見出しとみなさずに除くこと
@Test(arguments: [("11:02 AM", 0.3), ("Edit", 0.41)])
func linesAboveInputBarRemovesDraftNextToTextThatIsNotHeaderTime(otherText: String, otherTextMinY: Double) {
    #expect(
        linesAboveInputBar(
            lines: [
                inputBarTestLine(text: otherText, minX: 0.78, minY: otherTextMinY, width: 0.1),
                inputBarTestLine(text: "Let's meet at the station", minX: 0.15, minY: 0.41, width: 0.6),
                inputBarTestLine(text: "and walk together", minX: 0.15, minY: 0.435, width: 0.4),
                inputBarTestLine(text: "to the lake.", minX: 0.15, minY: 0.46, width: 0.3),
            ],
            inputBarBottomEdge: 0.5,
            inputBarTopEdge: 0.458
        ).map(\.text) == [otherText]
    )
}

/// 見出しのある最後の発言の下に、行の高さの 0.8 倍より少し広い間 (0.017。0.85 倍) で打った文がある時は、発言だけを残し、打った文の伸びたぶんの行を除くこと
@Test func linesAboveInputBarRemovesDraftJustBeyondHeaderSearchGapBelowHeadedMessage() {
    #expect(
        linesAboveInputBar(
            lines: [
                inputBarTestLine(text: "Alice 11:02 AM", minX: 0.15, minY: 0.35, width: 0.45),
                inputBarTestLine(text: "We could move the settings link.", minX: 0.15, minY: 0.375, width: 0.6),
                inputBarTestLine(text: "That sounds like a good plan to me. I", minX: 0.15, minY: 0.412, width: 0.6),
                inputBarTestLine(text: "can review the onboarding flow this", minX: 0.15, minY: 0.437, width: 0.6),
                inputBarTestLine(text: "afternoon and send you my notes.", minX: 0.15, minY: 0.462, width: 0.6),
            ],
            inputBarBottomEdge: 0.5,
            inputBarTopEdge: 0.458
        ).map(\.text) == ["Alice 11:02 AM", "We could move the settings link."]
    )
}

/// 入力欄に打った 3 行の文の一番上の行が時刻で終わる時は、名前と時刻の見出しと本文に見えて見分けられず、入力欄の高さより上の行が残ること (分かっている限界)
@Test func linesAboveInputBarKeepsThreeLineDraftWhoseFirstLineEndsWithTime() {
    #expect(
        linesAboveInputBar(
            lines: [
                inputBarTestLine(text: "Let's meet at the station at 10:45", minX: 0.15, minY: 0.41, width: 0.6),
                inputBarTestLine(text: "and walk together", minX: 0.15, minY: 0.435, width: 0.4),
                inputBarTestLine(text: "to the lake.", minX: 0.15, minY: 0.46, width: 0.3),
            ],
            inputBarBottomEdge: 0.5,
            inputBarTopEdge: 0.458
        ).map(\.text) == ["Let's meet at the station at 10:45", "and walk together"]
    )
}

/// 入力欄の高さの中に、打った文のほかに送るボタンの名前 (文より少し上に読まれた行) がある時も、打った文の行から上へたどって、伸びたぶんの行を除くこと。
/// 伸びたぶんの行の間に、横に重ならない別の文字があっても、その上の続きの行を除くこと
@Test func linesAboveInputBarFollowsDraftPastControlLabels() {
    #expect(
        linesAboveInputBar(
            lines: [
                inputBarTestLastMessageLine,
                inputBarTestDraftLines[0],
                // 伸びたぶんの 2 つの行の間の高さにある、入力欄の文の左の外の文字
                inputBarTestLine(text: "Aa", minX: 0.02, minY: 0.42, width: 0.05),
                inputBarTestDraftLines[1],
                inputBarTestDraftLines[2],
                inputBarTestLine(text: "Send", minX: 0.8, minY: 0.457, width: 0.15),
            ],
            inputBarBottomEdge: 0.5,
            inputBarTopEdge: 0.458
        ).map(\.text) == [inputBarTestLastMessageLine.text, "Aa"]
    )
}

/// キーの段の 1 段ぶん上に、1 文字の語が 1 つだけの段 (予測の候補の列で「I」だけが読めた時) があっても、キーの段として数えないこと:
/// 数えると、除く範囲が 1 段ぶん上に広がり、入力欄の上の最後の発言を除く
@Test func extractMessagesDoesNotCountLoneSingleLetterAsKeyRow() {
    #expect(
        extractMessages(
            lines: [
                inputBarTestLine(text: "Priya Nakamoto 11:02 AM", minX: 0.15, minY: 0.49, width: 0.45),
                inputBarTestLine(text: "We could move the settings link.", minX: 0.15, minY: 0.515, width: 0.6),
                inputBarTestLine(text: "I", minX: 0.16, minY: 0.63, width: 0.01),
                inputBarTestLine(text: "q w e r t y u i o p", minX: 0.02, minY: 0.6925, width: 0.96),
                inputBarTestLine(text: "a s d f g h j k l", minX: 0.05, minY: 0.755, width: 0.9),
            ]
        ).map(\.text) == ["Priya Nakamoto 11:02 AM\nWe could move the settings link."]
    )
}

/// キーの段の 1 段ぶん上に、1 文字の漢字やかなが 2 つ以上並ぶ段 (日本語の変換の候補の列) があっても、キーの段として数えず、最後の発言を残すこと
@Test func extractMessagesDoesNotCountSingleKanjiCandidatesAsKeyRow() {
    #expect(
        extractMessages(
            lines: [
                inputBarTestLine(text: "Priya Nakamoto 11:02 AM", minX: 0.15, minY: 0.49, width: 0.45),
                inputBarTestLine(text: "We could move the settings link.", minX: 0.15, minY: 0.515, width: 0.6),
                inputBarTestLine(text: "き", minX: 0.16, minY: 0.63, width: 0.03),
                inputBarTestLine(text: "木", minX: 0.3, minY: 0.63, width: 0.03),
                inputBarTestLine(text: "q w e r t y u i o p", minX: 0.02, minY: 0.6925, width: 0.96),
                inputBarTestLine(text: "a s d f g h j k l", minX: 0.05, minY: 0.755, width: 0.9),
            ]
        ).map(\.text) == ["Priya Nakamoto 11:02 AM\nWe could move the settings link."]
    )
}
