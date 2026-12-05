#if DEBUG
import Foundation
import Testing

@testable import Poppo

/// テストのバンドル (録画の見本が入っている) を `Bundle(for:)` で引くための型。
/// テストは本体アプリの中で動き、`Bundle.main` は本体アプリを指すため、テストのバンドルにある class が要る
private nonisolated final class CaptureVideoSampleBundleLocator {}

/// 録画の見本の置き場 (CaptureVideoSamples/) にあるファイル (fileName) の、テストのバンドルの中の場所。無い時はテストを失敗にする。
/// 録り方と記録の書き方は CaptureVideoSamples/README.md
private nonisolated func captureVideoSampleFileURL(fileName: String) throws -> URL {
    try #require(
        Bundle(for: CaptureVideoSampleBundleLocator.self).url(forResource: fileName, withExtension: nil),
        "テストのバンドルに \(fileName) がありません"
    )
}

/// 録画の見本ごとの記録 (CaptureVideoSamples/capture-video-samples.json の 1 要素)
private nonisolated struct CaptureVideoSample: Decodable {
    /// 録画のファイル名
    let videoFileName: String
    /// 録った時の画面と手順
    let recording: String
    /// 録画の画面に映っている発言。画面の上から下の順。
    /// チャットをスクロールする録画では、画面が止まっている間に全体が映る発言 (書き方は CaptureVideoSamples/README.md)
    let messages: [CaptureVideoSampleMessage]
    /// 録画のどこかで画面に映るが、全体が映ったまま止まることが無い (画面の端で切れたままの) 発言。画面の上から下の順。
    /// チャットをスクロールする録画だけに書く
    let partlyShownMessages: [CaptureVideoSampleMessage]?
    /// 画面が止まっている間に全体が映る、発言でない文 (日付の区切り・既読・リアクション・返信の数)。チャットをスクロールする録画だけに書く
    let nonMessageTexts: [String]?
    /// 今の作りで正解と合わない内容。合わない所が無い録画と、チャットをスクロールする録画でない録画は書かない。
    /// 書いた録画は、比べるテストが既知の不一致として扱う
    let knownIssues: String?
}

/// 録画の画面に映っている 1 つの発言
private nonisolated struct CaptureVideoSampleMessage: Decodable, Equatable {
    /// 発言した人の名前
    let speakerName: String
    /// 発言の文
    let text: String
    /// 利用者自身の発言 (右に寄った吹き出し) か
    let isFromUser: Bool
}

/// 録画の見本の記録 (CaptureVideoSamples/capture-video-samples.json) をすべて読んで返す
private nonisolated func captureVideoSamples() throws -> [CaptureVideoSample] {
    try JSONDecoder().decode([CaptureVideoSample].self, from: Data(contentsOf: try captureVideoSampleFileURL(fileName: "capture-video-samples.json")))
}

/// 録画の見本の記録が、開発用のチャットの画面に出す発言 (debugChatScreenMessages) と一致すること。
/// 画面の発言を変えた時に、録画を録り直す必要があることを知らせるため (録画には変える前の発言が映っている)
@Test func captureVideoSampleRecordMatchesDevChatScreenMessages() throws {
    #expect(
        try #require(try captureVideoSamples().first { $0.videoFileName == "capture-video-dev-chat-with-keyboard.mp4" }).messages
            == debugChatScreenMessages.map { CaptureVideoSampleMessage(speakerName: $0.speakerName, text: $0.text, isFromUser: $0.isFromUser) },
        "開発用のチャットの画面の発言を変えた時は、録画を録り直して記録を直す (手順は CaptureVideoSamples/README.md)"
    )
}

/// Simulator で描いた画面のスクロールの録画の記録が、その画面に出す発言 (debugChatScrollThreadMessages・debugChatScrollBubbleMessages) と一致すること。
/// 画面の発言を変えた時に、録画を撮り直す必要があることを知らせるため (録画には変える前の発言が映っている)
@Test(arguments: [
    ("capture-video-scroll-sim-thread-english.mp4", debugChatScrollThreadMessages),
    ("capture-video-scroll-sim-bubble-english.mp4", debugChatScrollBubbleMessages),
])
func simulatorScrollCaptureVideoSampleRecordMatchesScreenMessages(videoFileName: String, screenMessages: [DebugChatScreenMessage]) throws {
    #expect(
        try #require(try captureVideoSamples().first { $0.videoFileName == videoFileName }).messages
            == screenMessages.map { CaptureVideoSampleMessage(speakerName: $0.speakerName, text: $0.text, isFromUser: $0.isFromUser) },
        "スクロールを録る画面の発言を変えた時は、録画を撮り直して記録を直す (手順は CaptureVideoSamples/README.md)"
    )
}

/// 開発用のチャットの画面を録画した動画を取り込みの代わりに流すと、画面の正解の発言がすべて翻訳に渡されること。
/// 翻訳に渡された原文に、キーボードの文 (訳文・返信案の文・返信案の意味) が入らないことも確かめる。
/// simulator で Vision が固まった時に CI の制限時間まで待たないよう、5 分で打ち切る (録画は数十秒で、読むのは 2 秒ごとの映像だけのため)
@Test(.timeLimit(.minutes(5)))
func devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation() async throws {
    let result = try await replayCaptureVideo(videoFileURL: try captureVideoSampleFileURL(fileName: "capture-video-dev-chat-with-keyboard.mp4"), latestReadingFileURL: temporaryFileURL())
    let comparison = compareCaptureVideoReplay(
        translatedMessageTexts: result.translatedMessageTexts,
        messages: debugChatScreenMessages,
        keyboardReading: debugChatScreenLatestReading(capturedAt: Date())
    )
    // 失敗した時に、翻訳に渡された原文と、流し終えた時に保存されていた読み取り結果を出す (どの読み取りで何が渡されたかを確かめるため)
    let replayedText = Comment(
        rawValue: result.translatedMessageTexts.map { $0.joined(separator: " / ") }.joined(separator: "\n")
            + "\n保存されていた読み取り結果: \(result.latestReading.map { String(describing: $0.messages) } ?? "なし")"
    )

    #expect(result.diagnostics?.stopReason == nil, replayedText)
    #expect(comparison.missingMessageTexts.isEmpty, replayedText)
    #expect(comparison.keyboardTextLines.isEmpty, replayedText)
}

/// チャットをスクロールする録画の見本のファイル名。ファイル名が capture-video-scroll- で始まる記録 (作り方は CaptureVideoSamples/README.md)。
/// テストの引数を決める時に読むため、読めない時は空を返し、scrollCaptureVideoSamplesExist が失敗して知らせる
private nonisolated func scrollCaptureVideoSampleFileNames() -> [String] {
    ((try? captureVideoSamples()) ?? []).map(\.videoFileName).filter { $0.hasPrefix("capture-video-scroll-") }
}

/// チャットをスクロールする録画の見本の記録が読めること。読めないと、録画を流して比べるテストの引数が空になり、何も確かめずに通るため
@Test func scrollCaptureVideoSamplesExist() {
    #expect(!scrollCaptureVideoSampleFileNames().isEmpty)
}

/// 録画を流して翻訳に渡された原文を、録画の正解の記録と比べた結果。数え方は CaptureVideoSamples/README.md「比べ方」。
/// どの項目も、同じ文は 1 つにして、見つけた順に並べる
private struct ScrollCaptureVideoComparison {
    /// 正解の発言 (画面が止まっている間に全体が映る発言) の文のうち、翻訳に渡されたどの原文にも全体が入っていなかったもの
    let missingMessageTexts: [String]
    /// 翻訳に渡された原文の行のうち、発言でない文 (日付の区切り・既読・リアクション・返信の数) が入っていたもの
    let nonMessageTextLines: [String]
    /// 発言の文のうち、ある読み取りで、一部だけが翻訳に渡され、その読み取りの原文をつないでも全体にならなかったもの (画面の端で切れた発言を読んだもの)
    let cutMessageTexts: [String]
    /// 発言の文のうち、ある読み取りで、複数の原文に分かれて翻訳に渡されたもの (分かれた原文をつなぐと全体になる)
    let splitMessageTexts: [String]
    /// 翻訳に渡された原文のうち、発言した人の違う 2 つ以上の発言の全体が 1 つに入っていたもの
    let mergedOriginalTexts: [String]
}

/// 文を、文字の読み取りの揺れをそろえた形にして返す。空白と改行を除き、大文字と小文字・アクセント記号・全角と半角の違いを無くす。
/// 文字の読み取りは折り返しと空白を変え、アクセント記号を落とすこと (「Inès」を「Ines」) があるため。発言の抜き出しの外れと分けて数える
private func comparableText(text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter { !$0.isWhitespace }
}

/// 原文の行を空白で区切った語 (word) が、空白を含まない発言でない文 (nonMessageText) と、読み取りの揺れをそろえた形で一致するか
private func isNonMessageWord(word: Substring, nonMessageText: String) -> Bool {
    !nonMessageText.contains(" ") && comparableText(text: String(word)) == comparableText(text: nonMessageText)
}

/// 原文の行 (line) が、発言でない文 (nonMessageTexts) を含むかを返す。どれも読み取りの揺れをそろえた形 (comparableText) で比べる。
/// 空白を含む文 (「3 respuestas」等) は行の一部に含まれれば、空白を含まない文 (Read・既読・Lu 等) は行を空白で区切った語と一致すれば含むとみなす
/// (「Read」が「bread」の一部に一致したものを数えないため)
private func containsNonMessageText(line: String, nonMessageTexts: [String]) -> Bool {
    nonMessageTexts.contains { nonMessageText in
        nonMessageText.contains(" ")
            ? comparableText(text: line).contains(comparableText(text: nonMessageText))
            : line.split(separator: " ").contains { isNonMessageWord(word: $0, nonMessageText: nonMessageText) }
    }
}

/// 原文の行 (line) から、発言でない文 (nonMessageTexts) を取り除いて返す。既読のように発言の行につながって読まれた文を除いて、発言の一部かを見るため。
/// 語の境界と照合の仕方は containsNonMessageText と同じで、大文字と小文字・アクセント記号・全角と半角の違いを無視し、空白を含む文は空白の有無も無視する
/// (「3 replies」が「3replies」と読まれても取り除くため)。返す文は大文字と小文字・アクセント記号・全角と半角をそろえた形で、comparableText に通して使う
private func removingNonMessageTexts(line: String, nonMessageTexts: [String]) -> String {
    nonMessageTexts.filter { $0.contains(" ") }.reduce(
        line.split(separator: " ").filter { word in !nonMessageTexts.contains { isNonMessageWord(word: word, nonMessageText: $0) } }.joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    ) { text, nonMessageText in
        text.replacingOccurrences(
            of: comparableText(text: nonMessageText).map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s*"),
            with: "",
            options: .regularExpression
        )
    }
}

/// 翻訳に渡された原文 (translatedMessageTexts。1 つの配列が 1 回の読み取り) を、チャットをスクロールする録画の正解の記録 (sample) と比べる
private func compareScrollCaptureVideoReplay(translatedMessageTexts: [[String]], sample: CaptureVideoSample) -> ScrollCaptureVideoComparison {
    let nonMessageTexts = sample.nonMessageTexts ?? []
    let allMessages = sample.messages + (sample.partlyShownMessages ?? [])
    /// 原文 (originalText) の行のうち、発言でない文を除いて 4 文字以上残り、message の一部になっているものがあるか。
    /// 4 文字: 短い行 (時刻・数字) がたまたま発言の一部に一致したものを数えないため。
    /// 同じ原文に全体が入っている別の発言の一部でもある行は数えない (同じ人が同じ時刻に書いた 2 つの発言は見出し行が同じで、
    /// 一方の全体が渡った時に、もう一方の見出し行だけが渡ったと数えないため)
    func containsPart(originalText: String, message: CaptureVideoSampleMessage) -> Bool {
        let fullyContainedMessageTexts = allMessages.map { comparableText(text: $0.text) }.filter { comparableText(text: originalText).contains($0) }
        return originalText.split(separator: "\n").contains { line in
            let part = comparableText(text: removingNonMessageTexts(line: String(line), nonMessageTexts: nonMessageTexts))
            return part.count >= 4 && comparableText(text: message.text).contains(part) && !fullyContainedMessageTexts.contains { $0.contains(part) }
        }
    }
    /// 1 回の読み取りの原文 (texts) に、一部だけが渡された発言と、その原文をつないだ形に発言の全体が入るか
    func partlyPassedMessages(texts: [String]) -> [(message: CaptureVideoSampleMessage, isCoveredByJoinedTexts: Bool)] {
        allMessages.compactMap { message in
            let relatedTexts = texts.filter { containsPart(originalText: $0, message: message) }
            guard !texts.contains(where: { comparableText(text: $0).contains(comparableText(text: message.text)) }), !relatedTexts.isEmpty else { return nil }
            return (
                message,
                relatedTexts.map { text in
                    comparableText(text: text.split(separator: "\n").map { removingNonMessageTexts(line: String($0), nonMessageTexts: nonMessageTexts) }.joined())
                }.joined().contains(comparableText(text: message.text))
            )
        }
    }
    let originalTexts = translatedMessageTexts.flatMap { $0 }
    let partlyPassed = translatedMessageTexts.flatMap { partlyPassedMessages(texts: $0) }
    /// 同じ文を 1 つにして、見つけた順に返す
    func unique(texts: [String]) -> [String] {
        texts.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
    return ScrollCaptureVideoComparison(
        missingMessageTexts: sample.messages.map(\.text).filter { messageText in
            !originalTexts.contains { comparableText(text: $0).contains(comparableText(text: messageText)) }
        },
        nonMessageTextLines: unique(
            texts: originalTexts.flatMap { $0.split(separator: "\n").map(String.init) }.filter { containsNonMessageText(line: $0, nonMessageTexts: nonMessageTexts) }
        ),
        cutMessageTexts: unique(texts: partlyPassed.filter { !$0.isCoveredByJoinedTexts }.map(\.message.text)),
        splitMessageTexts: unique(texts: partlyPassed.filter(\.isCoveredByJoinedTexts).map(\.message.text)),
        mergedOriginalTexts: unique(
            texts: originalTexts.filter { originalText in
                Set(allMessages.filter { comparableText(text: originalText).contains(comparableText(text: $0.text)) }.map(\.speakerName)).count >= 2
            }
        )
    )
}

/// 比べ方のテストに使う、チャットをスクロールする録画の正解の記録。録画のファイルは無い
private func comparisonTestSample(messages: [CaptureVideoSampleMessage], partlyShownMessages: [CaptureVideoSampleMessage] = [], nonMessageTexts: [String] = []) -> CaptureVideoSample {
    CaptureVideoSample(
        videoFileName: "capture-video-scroll-comparison-test.mp4",
        recording: "比べ方のテストのための記録",
        messages: messages,
        partlyShownMessages: partlyShownMessages,
        nonMessageTexts: nonMessageTexts,
        knownIssues: nil
    )
}

/// 比べ方のテストに使う発言 (相手の 2 人と利用者)
private let comparisonTestMessages = [
    CaptureVideoSampleMessage(speakerName: "Inès Garnier", text: "Inès Garnier 18:01\nJe pense que oui !", isFromUser: false),
    CaptureVideoSampleMessage(speakerName: "Nora", text: "Sure, I heard their bread is great.", isFromUser: false),
    CaptureVideoSampleMessage(speakerName: "Me", text: "I saw a long line there on Monday.", isFromUser: true),
]

/// 正解の発言がすべて 1 つずつ渡り、発言でない文が渡らない時は、どの項目も空になること。
/// 文字の読み取りの揺れ (折り返し・空白・アクセント記号の脱落・大文字と小文字) は同じ文とみなすこと
@Test func scrollCaptureVideoComparisonIgnoresRecognitionVariations() {
    let comparison = compareScrollCaptureVideoReplay(
        translatedMessageTexts: [["Ines Garnier 18:01\nJe pense que oui!", "Sure, I heard their\nbread is great.", "i saw a long line there on Monday."]],
        sample: comparisonTestSample(messages: comparisonTestMessages, nonMessageTexts: ["Read"])
    )

    #expect(comparison.missingMessageTexts.isEmpty)
    #expect(comparison.nonMessageTextLines.isEmpty)
    #expect(comparison.cutMessageTexts.isEmpty)
    #expect(comparison.splitMessageTexts.isEmpty)
    #expect(comparison.mergedOriginalTexts.isEmpty)
}

/// どの原文にも全体が入っていない正解の発言を、渡らなかった発言として返すこと。録画のどこかで端が切れたままの発言 (partlyShownMessages) は返さないこと
@Test func scrollCaptureVideoComparisonFindsMissingMessages() {
    #expect(
        compareScrollCaptureVideoReplay(
            translatedMessageTexts: [[comparisonTestMessages[0].text], [comparisonTestMessages[2].text]],
            sample: comparisonTestSample(
                messages: comparisonTestMessages,
                partlyShownMessages: [CaptureVideoSampleMessage(speakerName: "Nora", text: "See you then.", isFromUser: false)]
            )
        ).missingMessageTexts
            == [comparisonTestMessages[1].text]
    )
}

/// 発言でない文を含む行を返すこと。空白を含まない文 (Read) は語の全体と一致した時だけ、空白を含む文 (3 replies) は行の一部に含まれれば数えること。
/// 同じ行は 1 つにすること
@Test func scrollCaptureVideoComparisonFindsNonMessageTextLines() {
    #expect(
        compareScrollCaptureVideoReplay(
            translatedMessageTexts: [
                ["Sure, I heard their bread is great.", "I saw a long line there on\nRead Monday."],
                ["Ines Garnier 18:01\nJe pense que oui !\n3 replies", "I saw a long line there on\nRead Monday."],
            ],
            sample: comparisonTestSample(messages: comparisonTestMessages, nonMessageTexts: ["Read", "3 replies"])
        ).nonMessageTextLines
            == ["Read Monday.", "3 replies"]
    )
}

/// 1 回の読み取りで発言の一部だけが渡り、その読み取りの原文をつないでも全体にならない発言を、画面の端で切れた発言として返すこと。
/// 分かれた原文をつなぐと全体になる発言 (間に入った発言でない文を除く) は、分かれて渡った発言として返し、切れた発言として返さないこと。
/// 4 文字より短い行は発言の一部とみなさないこと
@Test func scrollCaptureVideoComparisonSeparatesCutAndSplitMessages() {
    let comparison = compareScrollCaptureVideoReplay(
        translatedMessageTexts: [
            // 発言の後半が画面の下端で切れた
            ["Sure, I heard their"],
            // 1 つの吹き出しの行が 2 つの原文に分かれ、後の行に既読がつながった。「•2」はリアクションを読んだ短い行
            ["I saw a long line there on", "Read Monday.", "•2"],
        ],
        sample: comparisonTestSample(messages: comparisonTestMessages, nonMessageTexts: ["Read"])
    )

    #expect(comparison.cutMessageTexts == [comparisonTestMessages[1].text])
    #expect(comparison.splitMessageTexts == [comparisonTestMessages[2].text])
}

/// 同じ人が同じ時刻に書いた 2 つの発言 (見出し行が同じ) の一方の全体だけが渡った時は、もう一方を切れた発言として返さないこと。
/// もう一方の本文の一部が渡った時は、切れた発言として返すこと
@Test func scrollCaptureVideoComparisonIgnoresSharedHeadingLine() {
    let messages = [
        CaptureVideoSampleMessage(speakerName: "Jonas Pike", text: "Jonas Pike 6:01 PM\nIs everyone still in for the lake trip?", isFromUser: false),
        CaptureVideoSampleMessage(speakerName: "Jonas Pike", text: "Jonas Pike 6:01 PM\nThe second weekend of June.", isFromUser: false),
    ]

    #expect(
        compareScrollCaptureVideoReplay(translatedMessageTexts: [[messages[1].text]], sample: comparisonTestSample(messages: messages)).cutMessageTexts.isEmpty
    )
    #expect(
        compareScrollCaptureVideoReplay(
            translatedMessageTexts: [[messages[1].text, "Is everyone still in"]],
            sample: comparisonTestSample(messages: messages)
        ).cutMessageTexts == [messages[0].text]
    )
}

/// 4 文字以上の行は発言の一部とみなし、3 文字以下の行は発言の一部に一致しても切れた発言と数えないこと (時刻・数字の短い行を数えないため)
@Test func scrollCaptureVideoComparisonCountsOnlyLinesOfFourOrMoreCharactersAsParts() {
    let messages = [CaptureVideoSampleMessage(speakerName: "Nora", text: "See you at noon.", isFromUser: false)]

    #expect(
        compareScrollCaptureVideoReplay(translatedMessageTexts: [["See"]], sample: comparisonTestSample(messages: messages)).cutMessageTexts.isEmpty
    )
    #expect(
        compareScrollCaptureVideoReplay(translatedMessageTexts: [["Seey"]], sample: comparisonTestSample(messages: messages)).cutMessageTexts
            == [messages[0].text]
    )
}

/// 空白を含む発言でない文 (3 replies) が発言の行につながって渡った時も (空白を落として読まれた時も)、取り除いて分かれた発言として返し、切れた発言として返さないこと
@Test func scrollCaptureVideoComparisonRemovesNonMessageTextsWithSpacesFromParts() {
    #expect(
        compareScrollCaptureVideoReplay(
            translatedMessageTexts: [["Sure, I heard their", "3 replies bread is great."]],
            sample: comparisonTestSample(messages: comparisonTestMessages, nonMessageTexts: ["3 replies"])
        ).splitMessageTexts == [comparisonTestMessages[1].text]
    )
    // 空白を落として読まれた時も取り除くこと
    #expect(
        compareScrollCaptureVideoReplay(
            translatedMessageTexts: [["Sure, I heard their", "3replies bread is great."]],
            sample: comparisonTestSample(messages: comparisonTestMessages, nonMessageTexts: ["3 replies"])
        ).splitMessageTexts == [comparisonTestMessages[1].text]
    )
}

/// 発言でない文がアクセント記号を落として・大文字と小文字を変えて読まれた時も (Leído を Leido、Read を READ)、発言でない文として数え、
/// 取り除いて分かれた発言として返すこと
@Test func scrollCaptureVideoComparisonMatchesNonMessageTextsWithRecognitionVariations() {
    let comparison = compareScrollCaptureVideoReplay(
        translatedMessageTexts: [["Sure, I heard their", "Leido bread is great.", "I saw a long line there on", "READ Monday."]],
        sample: comparisonTestSample(messages: comparisonTestMessages, nonMessageTexts: ["Leído", "Read"])
    )

    #expect(comparison.nonMessageTextLines == ["Leido bread is great.", "READ Monday."])
    #expect(comparison.splitMessageTexts == [comparisonTestMessages[1].text, comparisonTestMessages[2].text])
    #expect(comparison.cutMessageTexts.isEmpty)
}

/// 発言した人の違う 2 つ以上の発言の全体が入った原文を、つながって渡った原文として返すこと。同じ人の 2 つの発言が入った原文は返さないこと
@Test func scrollCaptureVideoComparisonFindsMergedMessagesOfDifferentSpeakers() {
    let secondNoraMessage = CaptureVideoSampleMessage(speakerName: "Nora", text: "They also sell coffee beans.", isFromUser: false)
    let mergedText = "\(comparisonTestMessages[1].text)\n\(comparisonTestMessages[2].text)"
    #expect(
        compareScrollCaptureVideoReplay(
            translatedMessageTexts: [[comparisonTestMessages[0].text, mergedText, "\(comparisonTestMessages[1].text)\n\(secondNoraMessage.text)"]],
            sample: comparisonTestSample(messages: comparisonTestMessages + [secondNoraMessage])
        ).mergedOriginalTexts
            == [mergedText]
    )
}

/// チャットをスクロールする録画 (HTML で描いた Discord 風・Slack 風・LINE 風の画面 × 4 つの言語と、Simulator で描いた全員の発言が左に並ぶ形・吹き出しの形の英語) を取り込みの代わりに流し、翻訳に渡された原文を正解と比べる。
/// 正解の発言が渡らなかった・発言でない文が渡った・画面の端で切れた発言が渡った・1 つの発言が分かれて渡った・発言した人の違う発言が 1 つにつながって渡った、のどれも 0 であること。
/// 合わない録画は、記録の knownIssues に合わない内容と理由を書き、既知の不一致として扱う (残っているのは、Vision の文字の読み違えと、
/// Simulator の吹き出しの形でナビゲーションバーの下にぼけて重なった行。理由は各記録の knownIssues。 https://github.com/bannzai/poppo/issues/107 )。
/// 流した結果は、合う録画でも標準出力に出す (CI のログから、形と言語ごとの合わない内容の一覧を作るため)。
/// 5 分で打ち切る: 録画は 12 秒で、読むのは 2 秒ごとの映像だけのため、simulator で Vision が固まった時に CI の制限時間まで待たない
@Test(.timeLimit(.minutes(5)), arguments: scrollCaptureVideoSampleFileNames())
func scrollCaptureVideoPassesShownMessagesToTranslation(videoFileName: String) async throws {
    let sample = try #require(try captureVideoSamples().first { $0.videoFileName == videoFileName })
    let result = try await replayCaptureVideo(videoFileURL: try captureVideoSampleFileURL(fileName: videoFileName), latestReadingFileURL: temporaryFileURL())
    let comparison = compareScrollCaptureVideoReplay(translatedMessageTexts: result.translatedMessageTexts, sample: sample)
    let report = """
        [scroll-capture-video] \(videoFileName)
        読み取りの回数: \(result.translatedMessageTexts.count)、キーボードの判定で止めた回数: \(result.diagnostics.map { String($0.reading.shownLatestReadingCount) } ?? "診断の記録が無い")
        正解の発言が渡らなかった: \(comparison.missingMessageTexts.count) \(comparison.missingMessageTexts)
        発言でない文が渡った: \(comparison.nonMessageTextLines.count) \(comparison.nonMessageTextLines)
        画面の端で切れた発言が渡った: \(comparison.cutMessageTexts.count) \(comparison.cutMessageTexts)
        1 つの発言が分かれて渡った: \(comparison.splitMessageTexts.count) \(comparison.splitMessageTexts)
        発言した人の違う発言が 1 つにつながって渡った: \(comparison.mergedOriginalTexts.count) \(comparison.mergedOriginalTexts)
        翻訳に渡された原文:
        \(result.translatedMessageTexts.enumerated().map { "  \($0.offset + 1) 回目: \($0.element)" }.joined(separator: "\n"))
        """
    print(report)

    // 録画を流す仕組みが正しく動いたかは、既知の不一致に含めない
    #expect(result.diagnostics?.stopReason == nil, Comment(rawValue: report))
    // 開発用のチャットの画面の読み取り結果 (流し始める前に置くもの) の文が見本の画面に無いため、キーボードの判定で読み取りを止めないはず
    #expect(result.diagnostics?.reading.shownLatestReadingCount == 0, Comment(rawValue: report))
    let expectMatches = {
        #expect(comparison.missingMessageTexts.isEmpty, Comment(rawValue: report))
        #expect(comparison.nonMessageTextLines.isEmpty, Comment(rawValue: report))
        #expect(comparison.cutMessageTexts.isEmpty, Comment(rawValue: report))
        #expect(comparison.splitMessageTexts.isEmpty, Comment(rawValue: report))
        #expect(comparison.mergedOriginalTexts.isEmpty, Comment(rawValue: report))
    }
    if let knownIssues = sample.knownIssues {
        withKnownIssue(Comment(rawValue: knownIssues), isIntermittent: false, expectMatches)
    } else {
        expectMatches()
    }
}

/// 見本のチャットの動画 (2 つのチャットの画面を 1 秒ずつ映す) を流すと、2 つの画面をそれぞれ 1 回ずつ読み、その画面の発言の本文が翻訳に渡されること。
/// 後の画面の映像は、前の画面を画像にしてから 2 秒経つ前に届くため見送られ、動画の終わりで読まれる (見送った映像を読む流れを通す)
/// 1 分で打ち切る: CI の simulator で 2〜4 秒で終わる (CI の実測: run ID 46374307151) ため、Vision が固まった時に CI の制限時間まで待たないよう、十分な余裕を残して打ち切る
@Test(.timeLimit(.minutes(1)))
func sampleChatVideoReplayReadsEachScreenOnce() async throws {
    // 拡張子 mp4: json の拡張子 (temporaryFileURL) の動画は、AVURLAsset で読むと「AVFoundationErrorDomain -11828: Cannot Open」になったため (CI の実測: https://github.com/bannzai/poppo/actions/runs/46363751622 )
    let videoFileURL = FileManager.default.temporaryDirectory.appending(path: "capture-video-replay-\(UUID().uuidString).mp4")
    try await writeDebugSampleChatVideo(fileURL: videoFileURL)

    let result = try await replayCaptureVideo(videoFileURL: videoFileURL, latestReadingFileURL: temporaryFileURL())

    #expect(result.diagnostics?.stopReason == nil)
    #expect(result.translatedMessageTexts.count == DebugSampleChat.allCases.count)
    for (texts, sampleChat) in zip(result.translatedMessageTexts, DebugSampleChat.allCases) {
        // 発言の分け方 (名前と時刻の見出しを別の発言にするか) は extractMessages(lines:) が決め、このテストの対象でないため、
        // 1 回の読み取りで翻訳に渡された原文のどれかに、その画面の発言の本文が入っていることだけを確かめる
        for message in sampleChat.messages {
            #expect(texts.contains { $0.contains(message.body) }, "\(texts)")
        }
    }
}

/// 見本のチャットの動画を書き出した一時ファイルの場所。拡張子 mp4 の理由は sampleChatVideoReplayReadsEachScreenOnce のコメント
private func writtenSampleChatVideoFileURL() async throws -> URL {
    let videoFileURL = FileManager.default.temporaryDirectory.appending(path: "capture-video-source-\(UUID().uuidString).mp4")
    try await writeDebugSampleChatVideo(fileURL: videoFileURL)
    return videoFileURL
}

/// 動画のファイルの取り込みの実体 (source) が知らせた出来事を、知らせた順に控える。映像を渡すたびに frameReceived が入る
private func recordedEvents(source: VideoFileScreenCaptureSource) -> CaptureVideoSourceEventRecorder {
    let recorder = CaptureVideoSourceEventRecorder()
    source.onEvent = { recorder.events.append($0) }
    return recorder
}

/// 動画のファイルの取り込みの実体が知らせた出来事の入れ物
private final class CaptureVideoSourceEventRecorder {
    /// 知らせた出来事。知らせた順
    var events: [ScreenCaptureEvent] = []
    /// 渡した映像の数
    var frameCount: Int {
        events.filter { if case .frameReceived = $0 { true } else { false } }.count
    }
}

/// 動画のファイルの取り込みの実体を始めると、started の後に動画の映像をすべて渡し、流し終えても止まった出来事を知らせないこと。
/// 流している途中に start() をもう一度呼んでも、始め直さないこと (started を 1 回だけ知らせ、映像を 1 回分だけ渡す)
/// 1 分で打ち切る: 見本のチャットの動画 (2 秒) を流すだけで CI の simulator で 4〜5 秒で終わる (CI の実測: run ID 46390711568) ため、流すのが止まらない不具合で CI の制限時間まで待たないよう、十分な余裕を残して打ち切る
@Test(.timeLimit(.minutes(1)))
func videoFileScreenCaptureSourceIgnoresSecondStart() async throws {
    let videoFileURL = try await writtenSampleChatVideoFileURL()
    let singleStartSource = VideoFileScreenCaptureSource(videoFileURL: videoFileURL, clock: CaptureVideoReplayClock(now: Date(timeIntervalSinceReferenceDate: 0)))
    let singleStartEvents = recordedEvents(source: singleStartSource)
    singleStartSource.start()
    await singleStartSource.replayTask?.value
    let source = VideoFileScreenCaptureSource(videoFileURL: videoFileURL, clock: CaptureVideoReplayClock(now: Date(timeIntervalSinceReferenceDate: 0)))
    let events = recordedEvents(source: source)

    source.start()
    source.start()
    await source.replayTask?.value

    #expect(singleStartEvents.frameCount >= 2)
    #expect(events.events.first == .started)
    #expect(events.events.filter { $0 == .started }.count == 1)
    #expect(events.frameCount == singleStartEvents.frameCount)
    #expect(!events.events.contains(.stoppedByApp))
}

/// 流している途中に stop() を呼ぶと、残りの映像を渡さずに流すのをやめ、stoppedByApp を知らせること
/// 1 分で打ち切る: 見本のチャットの動画 (2 秒) を流すだけで CI の simulator で 4〜5 秒で終わる (CI の実測: run ID 46390711568) ため、流すのが止まらない不具合で CI の制限時間まで待たないよう、十分な余裕を残して打ち切る
@Test(.timeLimit(.minutes(1)))
func videoFileScreenCaptureSourceStopsReplayingWhenStopped() async throws {
    let source = VideoFileScreenCaptureSource(
        videoFileURL: try await writtenSampleChatVideoFileURL(),
        clock: CaptureVideoReplayClock(now: Date(timeIntervalSinceReferenceDate: 0))
    )
    let events = recordedEvents(source: source)
    source.afterFrame = { source.stop() }

    source.start()
    await source.replayTask?.value

    #expect(events.frameCount == 1)
    #expect(events.events.last == .stoppedByApp)
}

/// 始めていない動画のファイルの取り込みの実体に stop() を呼んでも、何も知らせないこと
@Test func videoFileScreenCaptureSourceStopBeforeStartDoesNothing() async throws {
    let source = VideoFileScreenCaptureSource(
        videoFileURL: try await writtenSampleChatVideoFileURL(),
        clock: CaptureVideoReplayClock(now: Date(timeIntervalSinceReferenceDate: 0))
    )
    let events = recordedEvents(source: source)

    source.stop()

    #expect(events.events.isEmpty)
    #expect(source.replayTask == nil)
}

/// 読めない動画のファイルを流すと、取り込みが失敗で止まった記録が残り、翻訳に何も渡されないこと
@Test func captureVideoReplayOfUnreadableFileRecordsFailure() async throws {
    // 拡張子 mp4: 拡張子ではなく中身が動画でないことで開けないことを確かめるため
    let videoFileURL = FileManager.default.temporaryDirectory.appending(path: "capture-video-replay-\(UUID().uuidString).mp4")
    try Data("not a video".utf8).write(to: videoFileURL)

    let result = try await replayCaptureVideo(videoFileURL: videoFileURL, latestReadingFileURL: temporaryFileURL())

    #expect(result.translatedMessageTexts.isEmpty)
    guard case .error = result.diagnostics?.stopReason else {
        Issue.record("取り込みが失敗で止まった記録が無い: \(String(describing: result.diagnostics?.stopReason))")
        return
    }
}

/// テストの中で、別の Task が処理を終えたかを控える入れ物
private final class FinishedFlag {
    /// 処理を終えたか
    var isFinished = false
}

/// 時計の wait は、時刻が待つ秒数ぶん進むまで待ち、進んだら待ち終えること。進んだ秒数が足りない間は待ち続けること
@Test func captureVideoReplayClockWaitsUntilAdvanced() async {
    let clock = CaptureVideoReplayClock(now: Date(timeIntervalSinceReferenceDate: 0))
    let finishedWaiting = FinishedFlag()
    let waitingTask = Task {
        await clock.wait(seconds: 2)
        finishedWaiting.isFinished = true
    }
    // wait は呼ばれた時の時刻から待つ秒数を数えるため、待ち始めてから時刻を進める
    while clock.waitingCount == 0 {
        await Task.yield()
    }

    clock.advance(date: Date(timeIntervalSinceReferenceDate: 1.9))
    await Task.yield()
    #expect(clock.waitingCount == 1)
    #expect(!finishedWaiting.isFinished)

    clock.advance(date: Date(timeIntervalSinceReferenceDate: 2))
    await waitingTask.value
    #expect(finishedWaiting.isFinished)
}

/// 流し終えた時計は、待っている処理を再開し、後から呼んだ wait も待たないこと (動画の終わりで、見送った最後の映像を読むため)
@Test func captureVideoReplayClockStopsWaitingWhenFinished() async {
    let clock = CaptureVideoReplayClock(now: Date(timeIntervalSinceReferenceDate: 0))
    let waitingTask = Task {
        await clock.wait(seconds: 2)
    }
    while clock.waitingCount == 0 {
        await Task.yield()
    }

    clock.finish()
    await waitingTask.value
    await clock.wait(seconds: 2)
    #expect(clock.now == Date(timeIntervalSinceReferenceDate: 0))
}

/// 時計の wait は、待つ秒数が 0 以下の時は時刻を進めなくても待たずに戻ること (待っている処理の一覧に積まないこと)
/// 1 分で打ち切る: 待ってしまう不具合では wait が戻らないため、CI の制限時間まで待たずに失敗にする (待たない時はすぐ戻る)
@Test(.timeLimit(.minutes(1)), arguments: [0.0, -1.0])
func captureVideoReplayClockDoesNotWaitForZeroOrNegativeSeconds(seconds: TimeInterval) async {
    let clock = CaptureVideoReplayClock(now: Date(timeIntervalSinceReferenceDate: 0))

    await clock.wait(seconds: seconds)

    #expect(clock.waitingCount == 0)
}

/// 時計の時刻は、前より前の時刻を渡しても戻らないこと
@Test func captureVideoReplayClockDoesNotGoBack() {
    let clock = CaptureVideoReplayClock(now: Date(timeIntervalSinceReferenceDate: 5))

    clock.advance(date: Date(timeIntervalSinceReferenceDate: 3))

    #expect(clock.now == Date(timeIntervalSinceReferenceDate: 5))
}

/// 正解の発言の訳は、読み取りで改行と空白が変わった原文 (前後に別の行が付いたものを含む) にも返すこと
@Test func debugChatScreenTranslatedTextMatchesMessageWithChangedLineBreaks() {
    #expect(
        debugChatScreenTranslatedText(originalText: "Are we still on\nfor dinner on Friday?")
            == debugChatScreenMessages[0].translatedText
    )
    #expect(
        debugChatScreenTranslatedText(originalText: "Lena Hartmann\nAre we still on for dinner on Friday?")
            == debugChatScreenMessages[0].translatedText
    )
}

/// 正解のどの発言も含まない原文 (正解の発言の一部だけの原文を含む) には、正解の訳を返さず、正解に無いことが分かる印を付けて返すこと
@Test func debugChatScreenTranslatedTextMarksTextNotInMessages() {
    #expect(debugChatScreenTranslatedText(originalText: "Message") == "(正解に無い発言) Message")
    #expect(debugChatScreenTranslatedText(originalText: "Are we still on") == "(正解に無い発言) Are we still on")
}

/// 発言とキーボードの文が空白で 1 つの行につながった原文 (文字の読み取りが同じ高さの行をつないだもの) からも、
/// キーボードの文の部分を、キーボードの文として返すこと。発言の部分は返さないこと
@Test func compareCaptureVideoReplayFindsKeyboardTextMergedIntoChatLine() {
    // 「Thanks for booking the table.」の、4 文字以上で発言に無い語
    #expect(
        compareCaptureVideoReplay(
            translatedMessageTexts: [["\(debugChatScreenMessages[3].text) \(debugChatScreenReplySuggestions[2].text)"]],
            messages: debugChatScreenMessages,
            keyboardReading: debugChatScreenLatestReading(capturedAt: Date())
        ).keyboardTextLines == ["Thanks", "booking", "table."]
    )
}

/// 正解の発言を含む原文が無い発言だけを、入っていない発言として返すこと。改行と空白の違いは同じ発言とみなすこと
@Test func compareCaptureVideoReplayFindsMissingMessages() {
    let comparison = compareCaptureVideoReplay(
        translatedMessageTexts: [
            [debugChatScreenMessages[0].text.replacingOccurrences(of: " for ", with: "\nfor ")],
            [debugChatScreenMessages[1].text, debugChatScreenMessages[2].text],
        ],
        messages: debugChatScreenMessages,
        keyboardReading: debugChatScreenLatestReading(capturedAt: Date())
    )

    #expect(comparison.missingMessageTexts == [debugChatScreenMessages[3].text])
    #expect(comparison.keyboardTextLines.isEmpty)
}

/// 原文の行のうち、キーボードの文 (訳文・返信案の文・返信案の意味) の一部になっている行を、キーボードの文として返すこと。
/// 正解の発言の一部でもある行と、4 文字より短い行は返さないこと
@Test func compareCaptureVideoReplayFindsKeyboardTextLines() {
    let comparison = compareCaptureVideoReplay(
        translatedMessageTexts: [
            debugChatScreenMessages.map(\.text) + [
                // 訳文の一部 (キーボードは長い文を折り返して出す)
                "金曜日の夕食の予定は",
                // 返信案の文
                debugChatScreenReplySuggestions[0].text,
                // 返信案の意味を 2 行に折り返したもの
                "席を予約してくれて\nありがとうございます。",
                // 正解の発言の一部でもある行 (キーボードの文ではない)
                "at the station",
                // 4 文字より短い行
                "駅で",
                // 4 文字以上で正解の発言にも無いが、キーボードの文でもない行 (入力欄の文字)
                "Message",
            ]
        ],
        messages: debugChatScreenMessages,
        keyboardReading: debugChatScreenLatestReading(capturedAt: Date())
    )

    #expect(comparison.missingMessageTexts.isEmpty)
    #expect(
        comparison.keyboardTextLines
            == ["金曜日の夕食の予定は", debugChatScreenReplySuggestions[0].text, "席を予約してくれて", "ありがとうございます。"]
    )
}
#endif
