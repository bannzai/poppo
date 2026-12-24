#if DEBUG
import AVFoundation
import CoreGraphics
import Foundation
import Testing
import UIKit

@testable import Poppo

// 試すケースの録画 (CaptureVideoSamples/ の、記録に checkpoints がある録画) を使い、画面から読んで翻訳に渡す発言が正解と合うかを確かめるテスト。
// ケースの作り方・数え方・結果の読み方は CaptureVideoSamples/README.md「試すケース」

/// 試すケースの録画のファイル名。記録に checkpoints があるもの。
/// テストの引数を決める時に読むため、読めない時は空を返し、chatReadingCaseSamplesExist が失敗して知らせる
private nonisolated func chatReadingCaseFileNames() -> [String] {
    ((try? captureVideoSamples()) ?? []).filter { $0.checkpoints != nil }.map(\.videoFileName)
}

/// 試すケースの録画の記録が読めること。読めないと、録画を流して比べるテストの引数が空になり、何も確かめずに通るため
@Test func chatReadingCaseSamplesExist() {
    #expect(!chatReadingCaseFileNames().isEmpty)
}

/// 1 回の読み取りで翻訳に渡された原文と、その時の正解
struct ChatReadingCaseReading {
    /// 読んだ映像の正解
    let checkpoint: CaptureVideoSampleCheckpoint
    /// 発言の翻訳に渡された原文。翻訳へ進まなかった読み取り (発言が無い・前と同じ) は nil
    let passedTexts: [String]?
}

/// 翻訳に渡された原文を、ケースの正解と比べた結果。数え方は CaptureVideoSamples/README.md「比べ方」。
/// どの項目も、同じ文は 1 つにして、見つけた順に並べる
struct ChatReadingCaseComparison {
    /// 読んだ時に全体が映っていた発言の文のうち、その読み取りで全体が翻訳に渡らず、分かれて渡ってもいないもの
    /// (翻訳へ進まなかった読み取りでは、前に翻訳した時に全体が映っていなかった発言)
    let missingMessageTexts: [String]
    /// 翻訳に渡された原文の行のうち、発言でない文を含むもの・どの発言の一部でもない 4 文字以上のもの
    let nonMessageTextLines: [String]
    /// 読んだ時に一部だけが映っていた (端で切れた・知らせに覆われた) 発言のうち、一部が翻訳に渡ったもの
    let cutMessageTexts: [String]
    /// 読んだ時に全体が映っていた発言のうち、1 つの原文に全体が入らず、複数の原文に分かれて渡ったもの (分かれた原文をつなぐと全体になる)
    let splitMessageTexts: [String]
    /// 翻訳に渡された原文のうち、発言した人の違う 2 つ以上の発言の全体が 1 つに入っていたもの
    let mergedOriginalTexts: [String]

    /// 5 つの項目がすべて空か
    var matches: Bool {
        missingMessageTexts.isEmpty && nonMessageTextLines.isEmpty && cutMessageTexts.isEmpty && splitMessageTexts.isEmpty && mergedOriginalTexts.isEmpty
    }
}

/// 文を、文字の読み取りの揺れをそろえた形にして返す。空白と改行と、絵文字・記号 (Unicode の分類が So・Sk の文字と、絵文字を組み立てる異体字セレクタ・ゼロ幅接合子) を除き、
/// 大文字と小文字・アクセント記号・全角と半角の違いを無くす。文字の読み取りは折り返しと空白を変え、アクセント記号を落とすこと (「Inès」を「Ines」) があり、
/// 絵文字と記号を文字として読まないため (文字の行の正解も render.py の without_symbols で同じ文字を除く)。発言の抜き出しの外れと分けて数える
private func comparableText(text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter { character in
        !character.isWhitespace
            && !character.unicodeScalars.allSatisfy {
                [.otherSymbol, .modifierSymbol].contains($0.properties.generalCategory) || $0.properties.isVariationSelector || $0 == "\u{200D}"
            }
    }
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

/// 原文の行 (line) から、発言でない文 (nonMessageTexts) を取り除いて返す。既読・編集済みの印・引用のように発言の行につながって読まれた文を除いて、発言の一部かを見るため。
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

/// 原文 (passedText) の行ごとに発言でない文を取り除いてつなぎ、読み取りの揺れをそろえた形にして返す。発言の全体が入っているかを見るために使う
private func comparablePassedText(passedText: String, nonMessageTexts: [String]) -> String {
    comparableText(text: passedText.split(separator: "\n").map { removingNonMessageTexts(line: String($0), nonMessageTexts: nonMessageTexts) }.joined())
}

/// 翻訳に渡された原文 (readings。読んだ順) を、ケースの正解の記録 (sample) と比べる
func compareChatReadingCase(readings: [ChatReadingCaseReading], sample: CaptureVideoSample) -> ChatReadingCaseComparison {
    // 絵文字と記号を除くと文字 (Letter) が残らない発言でない文 (リアクションの「👍 2」は「2」になる) は使わない。
    // 数字だけの文は発言の中の数字 (「6:02」「2 pm」) にも一致し、発言の一部を消したり、発言の行を発言でない文と数えたりするため。
    // 読み違えたリアクションの行 (「哈2」) は、4 文字より短い行を数えない決まりで数えない
    let nonMessageTexts = (sample.nonMessageTexts ?? []).filter { comparableText(text: $0).contains(where: \.isLetter) }
    let comparableMessageTexts = sample.messages.map { comparableText(text: $0.text) }
    let comparableNonMessageTexts = Set(nonMessageTexts.map { comparableText(text: $0) })
    /// 発言の全体と、発言の 1 行ずつを、読み取りの揺れをそろえた形にしたもの
    let comparableMessageLines = Set(comparableMessageTexts + sample.messages.flatMap { $0.text.split(separator: "\n").map { comparableText(text: String($0)) } })
    /// 原文 (passedText) に、発言 (messageIndex) の全体が入っているか。発言でない文を除く前と除いた後のどちらかに入っていれば入っているとみなす
    /// (引用の文が前の発言と同じ文の時、除いた後だけで見ると、その発言を渡した原文まで渡らなかったと数えるため)
    func containsWhole(passedText: String, messageIndex: Int) -> Bool {
        comparableText(text: passedText).contains(comparableMessageTexts[messageIndex])
            || comparablePassedText(passedText: passedText, nonMessageTexts: nonMessageTexts).contains(comparableMessageTexts[messageIndex])
    }
    /// 原文 (passedText) の行のうち、発言でない文を除いて 4 文字以上残り、発言 (messageIndex) の一部になっているものがあるか。
    /// 4 文字: 短い行 (時刻・数字) がたまたま発言の一部に一致したものを数えないため。
    /// 同じ原文に全体が入っている別の発言の一部でもある行は数えない (同じ人が同じ時刻に書いた 2 つの発言は見出し行が同じで、
    /// 一方の全体が渡った時に、もう一方の見出し行だけが渡ったと数えないため)
    func containsPart(passedText: String, messageIndex: Int) -> Bool {
        let wholeMessageTexts = comparableMessageTexts.indices.filter { containsWhole(passedText: passedText, messageIndex: $0) }.map { comparableMessageTexts[$0] }
        // 発言でない文を除く前と除いた後のどちらかが発言の一部なら、発言の一部とみなす (発言の中の語が発言でない文 (New) と同じ時、除いた後だけで見ると一部にならないため)
        return passedText.split(separator: "\n").contains { line in
            [comparableText(text: String(line)), comparableText(text: removingNonMessageTexts(line: String(line), nonMessageTexts: nonMessageTexts))].contains { part in
                part.count >= 4 && comparableMessageTexts[messageIndex].contains(part) && !wholeMessageTexts.contains { $0.contains(part) }
            }
        }
    }
    /// 原文の行 (line) が発言でない文の行か。発言の全体か 1 行と同じ行は数えない。どれかの発言の一部と同じ行は、発言でない文そのものと同じでない限り数えない
    /// (折り返した発言の行 (「Did you see the new bakery's」) が「New」を含んでいても、引用の文が前の発言と同じ文でも、発言の行を数えないため。
    /// 発言でない文そのものの行 (発言の「bread」の中に「Read」があっても、1 行で渡った「Read」) は数える)。
    /// それ以外で、発言でない文を含む行と、発言でない文を除いて 4 文字以上残り、どの発言の一部でもない行
    func isNonMessageLine(line: String) -> Bool {
        let comparableLine = comparableText(text: line)
        // 発言の全体か発言の 1 行と同じ行は、発言でない文と同じでも数えない (前の発言を引用した文が、その発言と同じ文の時)
        guard !comparableMessageLines.contains(comparableLine),
            !comparableMessageTexts.contains(where: { $0.contains(comparableLine) }) || comparableNonMessageTexts.contains(comparableLine)
        else {
            return false
        }
        let part = comparableText(text: removingNonMessageTexts(line: line, nonMessageTexts: nonMessageTexts))
        return containsNonMessageText(line: line, nonMessageTexts: nonMessageTexts) || (part.count >= 4 && !comparableMessageTexts.contains { $0.contains(part) })
    }
    var missing: [String] = []
    var nonMessageLines: [String] = []
    var cut: [String] = []
    var split: [String] = []
    var merged: [String] = []
    for (index, reading) in readings.enumerated() {
        let fully = reading.checkpoint.fullyShownMessageIndices
        guard let passedTexts = reading.passedTexts else {
            // 翻訳へ進まなかった読み取りは、キーボードに前の読み取り結果が残る。前に翻訳した時に全体が映っていた発言は出ているため数えない
            // 前に翻訳した読み取りが無い時は、キーボードに何も出ていないため、映っている発言をすべて数える
            missing += fully.filter { messageIndex in
                !(readings[..<index].last { $0.passedTexts != nil }?.checkpoint.fullyShownMessageIndices ?? []).contains(messageIndex)
            }.map { sample.messages[$0].text }
            continue
        }
        nonMessageLines += passedTexts.flatMap { $0.split(separator: "\n").map(String.init) }.filter { isNonMessageLine(line: $0) }
        cut += reading.checkpoint.partlyShownMessageIndices.filter { messageIndex in
            !passedTexts.contains { containsWhole(passedText: $0, messageIndex: messageIndex) }
                && passedTexts.contains { containsPart(passedText: $0, messageIndex: messageIndex) }
        }.map { sample.messages[$0].text }
        // 全体が 1 つの原文に入らなかった発言は、分かれた原文をつなぐと全体になる時は分かれた発言、ならない時は渡らなかった発言に数える
        for messageIndex in fully where !passedTexts.contains(where: { containsWhole(passedText: $0, messageIndex: messageIndex) }) {
            let relatedTexts = passedTexts.filter { containsPart(passedText: $0, messageIndex: messageIndex) }
            // つなぐ時も、発言でない文を除く前と除いた後のどちらかで全体になれば分かれた発言とみなす (containsWhole と同じ理由)
            if relatedTexts.map({ comparableText(text: $0) }).joined().contains(comparableMessageTexts[messageIndex])
                || relatedTexts.map({ comparablePassedText(passedText: $0, nonMessageTexts: nonMessageTexts) }).joined().contains(comparableMessageTexts[messageIndex])
            {
                split.append(sample.messages[messageIndex].text)
            } else {
                missing.append(sample.messages[messageIndex].text)
            }
        }
        // 話し手は、発言でない文を除いた後の原文に全体が入っている発言で数える (前の発言を引用した返信の吹き出しを、引用した発言とつながったと数えないため)
        merged += passedTexts.filter { passedText in
            Set(
                sample.messages.indices.filter { comparablePassedText(passedText: passedText, nonMessageTexts: nonMessageTexts).contains(comparableMessageTexts[$0]) }
                    .map { sample.messages[$0].speakerName }
            ).count >= 2
        }
    }
    /// 同じ文を 1 つにして、見つけた順に返す
    func unique(texts: [String]) -> [String] {
        texts.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
    return ChatReadingCaseComparison(
        missingMessageTexts: unique(texts: missing),
        nonMessageTextLines: unique(texts: nonMessageLines),
        cutMessageTexts: unique(texts: cut),
        splitMessageTexts: unique(texts: split),
        mergedOriginalTexts: unique(texts: merged)
    )
}

/// 比べた結果を、CI のログから結果の表を作れる形の文にして返す。1 行目は `[reading-case] ` で始まる機械で読む行
/// (documents/design/chat-scroll-video-samples/report.py が読む)、2 行目からは合わない内容の詳しい文と、翻訳に渡された原文
private func chatReadingCaseReport(path: String, videoFileName: String, readings: [ChatReadingCaseReading], comparison: ChatReadingCaseComparison, extra: String) -> String {
    """
    [reading-case] path=\(path) file=\(videoFileName) readings=\(readings.count) translated=\(readings.filter { $0.passedTexts != nil }.count) \
    missing=\(comparison.missingMessageTexts.count) nonMessage=\(comparison.nonMessageTextLines.count) cut=\(comparison.cutMessageTexts.count) \
    split=\(comparison.splitMessageTexts.count) merged=\(comparison.mergedOriginalTexts.count) \(extra)
      正解の発言が渡らなかった: \(comparison.missingMessageTexts)
      発言でない文が渡った: \(comparison.nonMessageTextLines)
      画面の端で切れた・覆われた発言が渡った: \(comparison.cutMessageTexts)
      1 つの発言が分かれて渡った: \(comparison.splitMessageTexts)
      発言した人の違う発言が 1 つにつながって渡った: \(comparison.mergedOriginalTexts)
    \(readings.map { "  \($0.checkpoint.seconds) 秒: \($0.passedTexts.map { "\($0)" } ?? "(翻訳へ進まなかった)")" }.joined(separator: "\n"))
    """
}

/// 比べた結果が合うこと。knownIssues がある時は既知の不一致として扱う (合うようになった時に失敗して、記録の直し忘れを知らせる)
private func expectMatches(comparison: ChatReadingCaseComparison, knownIssues: String?, report: String) {
    let expectations = {
        #expect(comparison.missingMessageTexts.isEmpty, Comment(rawValue: report))
        #expect(comparison.nonMessageTextLines.isEmpty, Comment(rawValue: report))
        #expect(comparison.cutMessageTexts.isEmpty, Comment(rawValue: report))
        #expect(comparison.splitMessageTexts.isEmpty, Comment(rawValue: report))
        #expect(comparison.mergedOriginalTexts.isEmpty, Comment(rawValue: report))
    }
    if let knownIssues {
        withKnownIssue(Comment(rawValue: "\(knownIssues) (https://github.com/bannzai/poppo/issues/105)"), isIntermittent: false, expectations)
    } else {
        expectations()
    }
}

/// 録画の映像の時刻 (seconds) に一番近い映像の正解
private func nearestCheckpoint(seconds: Double, checkpoints: [CaptureVideoSampleCheckpoint]) -> CaptureVideoSampleCheckpoint? {
    checkpoints.min { abs($0.seconds - seconds) < abs($1.seconds - seconds) }
}

/// 試すケースの録画を取り込みの代わりに流し (文字の読み取りは本物の Vision)、読み取りごとに翻訳に渡された原文を、その映像の正解と比べる。
/// 5 つの項目 (渡らなかった・発言でない文・切れた発言・分かれた発言・つながった発言) がどれも 0 であること。
/// 今の作りで合わないケースは、記録の knownIssues に合わない内容を書き、既知の不一致として扱う (残っている外れ方は
/// documents/evaluation/2026-12-06-message-extraction-after-issue-107.md 。 https://github.com/bannzai/poppo/issues/105 )。結果は合うケースでも標準出力に出す (CI のログから結果の表を作るため)。
/// 5 分で打ち切る: 録画は長くても 12 秒で、読むのは 2 秒ごとに「翻訳」を頼んだ時の映像だけのため、simulator で Vision が固まった時に CI の制限時間まで待たない
@Test(.timeLimit(.minutes(5)), arguments: chatReadingCaseFileNames())
func chatReadingCaseVideoPassesShownMessagesToTranslation(videoFileName: String) async throws {
    let sample = try #require(try captureVideoSamples().first { $0.videoFileName == videoFileName })
    let checkpoints = try #require(sample.checkpoints)
    let videoFileURL = try captureVideoSampleFileURL(fileName: videoFileName)
    let result = try await replayCaptureVideo(
        videoFileURL: videoFileURL,
        latestReadingFileURL: temporaryFileURL(),
        translationRequestSeconds: try await captureVideoReplayTranslationRequestSeconds(videoFileURL: videoFileURL),
        startedAt: Date(timeIntervalSinceReferenceDate: 0),
        readingHistoryDirectoryURL: nil
    )
    let readings = try result.readingFrameSeconds.map { seconds in
        ChatReadingCaseReading(
            checkpoint: try #require(nearestCheckpoint(seconds: seconds, checkpoints: checkpoints)),
            // 前に訳した発言は翻訳に渡らないため、翻訳に渡った原文ではなく、訳文がそろった読み取りの画面のすべての発言と比べる
            // (キーボードに出る読み取り結果の発言はこちら。 https://github.com/bannzai/poppo/issues/126 )
            passedTexts: result.translatedReadingFrameSeconds.firstIndex(of: seconds).map { result.translatedReadingMessages[$0].map(\.text) }
        )
    }
    let comparison = compareChatReadingCase(readings: readings, sample: sample)
    let speakerNameMismatches = speakerNameMismatches(readingMessages: result.translatedReadingMessages.flatMap { $0 }, sample: sample)
    let report = chatReadingCaseReport(
        path: "vision",
        videoFileName: videoFileName,
        readings: readings,
        comparison: comparison,
        extra: "shownLatestReading=\(result.diagnostics.map { String($0.reading.shownLatestReadingCount) } ?? "診断の記録が無い")"
    )
    print(report)

    // 録画を流す仕組みが正しく動いたかは、既知の不一致に含めない
    #expect(result.diagnostics?.stopReason == nil, Comment(rawValue: report))
    // 開発用のチャットの画面の読み取り結果 (流し始める前に置くもの) の文がケースの画面に無いため、キーボードの判定で読み取りを止めないはず
    #expect(result.diagnostics?.reading.shownLatestReadingCount == 0, Comment(rawValue: report))
    #expect(!readings.isEmpty, Comment(rawValue: report))
    expectMatches(comparison: comparison, knownIssues: sample.knownIssues, report: report)
    print("[reading-case-speaker-name] file=\(videoFileName) mismatches=\(speakerNameMismatches.count)\n\(speakerNameMismatches.joined(separator: "\n"))")
    withKnownIssue(sample.speakerNameKnownIssue.map { Comment(rawValue: $0) }) {
        #expect(speakerNameMismatches.isEmpty, Comment(rawValue: speakerNameMismatches.joined(separator: "\n")))
    } when: {
        sample.speakerNameKnownIssue != nil
    }
}

/// 名前と時刻の見出しで始まる正解の発言 (sample の発言のうち、1 行目が「記録の名前 + 空白」で始まるもの) ごとに、その発言の全体と同じ文に抜き出した
/// 発言 (readingMessages) の発言した人の名前が、記録の名前と同じ人を指さないものを、「正解の名前 / 読んだ名前: 発言の 1 行目」の形で返す。
/// 名前は Vision の空白とアクセント記号の読み違いをそろえるため comparableSpeakerName(text:) の形で比べる。
/// 発言の全体と同じ文に抜き出せなかった発言 (切れた・つながった発言) は、発言の抜き出しの項目で数えるため、ここでは比べない。
/// 見出しの無い発言 (吹き出しのチャット) は、記録の名前が画面に名前として出ていないため比べない
func speakerNameMismatches(readingMessages: [ExtractedMessage], sample: CaptureVideoSample) -> [String] {
    sample.messages.filter { $0.text.hasPrefix("\($0.speakerName) ") }.flatMap { sampleMessage in
        readingMessages.filter { comparableText(text: $0.text) == comparableText(text: sampleMessage.text) }
            .filter { readingMessage in readingMessage.speakerName.map { comparableSpeakerName(text: $0) } != comparableSpeakerName(text: sampleMessage.speakerName) }
            .map { "\(sampleMessage.speakerName) / \($0.speakerName ?? "nil"): \(sampleMessage.text.split(separator: "\n").first ?? "")" }
    }
}

/// 試すケースの録画の、controller が読む時刻の見当の映像ごとに、文字の行の正解 (文字の読み取りが正しく読めた時に返す行) から発言を抜き出し、正解と比べる。
/// 本物の Vision で外れたケースが、この経路でも外れるなら、外れの原因は文字の読み取りではなく発言の抜き出しの決まりにある (この画面の配置では、文字の読み取りの精度によらず外れる)。
/// 合わないケースの扱いは chatReadingCaseVideoPassesShownMessagesToTranslation と同じで、記録の knownIssuesWithIdealLines を使う
@Test(arguments: chatReadingCaseFileNames())
func chatReadingCaseIdealLinesPassShownMessages(videoFileName: String) throws {
    let sample = try #require(try captureVideoSamples().first { $0.videoFileName == videoFileName })
    let readings = try #require(sample.checkpoints).filter { $0.idealLines != nil }.map { checkpoint in
        ChatReadingCaseReading(
            checkpoint: checkpoint,
            passedTexts: extractMessages(
                // filter で idealLines のある映像だけにしているため、空になることは無い
                lines: (checkpoint.idealLines ?? []).map {
                    RecognizedTextLine(text: $0.text, boundingBox: CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height))
                }
            ).map(\.text)
        )
    }
    let comparison = compareChatReadingCase(readings: readings, sample: sample)
    let report = chatReadingCaseReport(path: "ideal", videoFileName: videoFileName, readings: readings, comparison: comparison, extra: "")
    print(report)

    #expect(!readings.isEmpty, Comment(rawValue: report))
    expectMatches(comparison: comparison, knownIssues: sample.knownIssuesWithIdealLines, report: report)
}

// MARK: - 比べ方のテスト

/// 比べ方のテストに使う発言 (相手の 2 人と利用者)
private let comparisonTestMessages = [
    CaptureVideoSampleMessage(speakerName: "Inès Garnier", text: "Inès Garnier 18:01\nJe pense que oui !", isFromUser: false),
    CaptureVideoSampleMessage(speakerName: "Nora", text: "Sure, I heard their bread is great.", isFromUser: false),
    CaptureVideoSampleMessage(speakerName: "Me", text: "I saw a long line there on Monday.", isFromUser: true),
]

/// 比べ方のテストに使う、ケースの正解の記録。録画のファイルは無い
private func comparisonTestSample(messages: [CaptureVideoSampleMessage] = comparisonTestMessages, nonMessageTexts: [String] = []) -> CaptureVideoSample {
    CaptureVideoSample(
        videoFileName: "capture-video-case-comparison-test.mp4",
        recording: "比べ方のテストのための記録",
        messages: messages,
        nonMessageTexts: nonMessageTexts,
        checkpoints: [],
        knownIssues: nil,
        knownIssuesWithIdealLines: nil,
        speakerNameKnownIssue: nil,
        keyboardEvents: nil,
        poppoKeyboardFirstShownSeconds: nil
    )
}

/// 比べ方のテストに使う、1 回の読み取り。fully と partly は全体が映る発言と一部だけが映る発言の添字、passedTexts は翻訳に渡された原文
private func comparisonTestReading(fully: [Int], partly: [Int] = [], passedTexts: [String]?) -> ChatReadingCaseReading {
    ChatReadingCaseReading(
        checkpoint: CaptureVideoSampleCheckpoint(seconds: 0, fullyShownMessageIndices: fully, partlyShownMessageIndices: partly, idealLines: nil),
        passedTexts: passedTexts
    )
}

/// 正解の発言がすべて 1 つずつ渡り、発言でない文が渡らない時は、どの項目も空になること。
/// 文字の読み取りの揺れ (折り返し・空白・アクセント記号の脱落・大文字と小文字) は同じ文とみなすこと
@Test func chatReadingCaseComparisonIgnoresRecognitionVariations() {
    #expect(
        compareChatReadingCase(
            readings: [
                comparisonTestReading(
                    fully: [0, 1, 2],
                    passedTexts: ["Ines Garnier 18:01\nJe pense que oui!", "Sure, I heard their\nbread is great.", "i saw a long line there on Monday."]
                )
            ],
            sample: comparisonTestSample(nonMessageTexts: ["Read"])
        ).matches
    )
}

/// 読んだ時に全体が映っていた発言だけを、渡らなかった発言として数えること。映っていなかった発言は数えないこと。
/// 翻訳へ進まなかった読み取りでは、前に翻訳した時に全体が映っていなかった発言だけを数えること
@Test func chatReadingCaseComparisonFindsMissingMessagesPerReading() {
    #expect(
        compareChatReadingCase(
            readings: [
                comparisonTestReading(fully: [0, 1], passedTexts: [comparisonTestMessages[0].text]),
                comparisonTestReading(fully: [0, 1], passedTexts: nil),
                comparisonTestReading(fully: [0, 1, 2], passedTexts: nil),
            ],
            sample: comparisonTestSample()
        ).missingMessageTexts == [comparisonTestMessages[1].text, comparisonTestMessages[2].text]
    )
    // 最初の読み取りで翻訳へ進まなかった時は、映っていた発言をすべて数える
    #expect(
        compareChatReadingCase(readings: [comparisonTestReading(fully: [1], passedTexts: nil)], sample: comparisonTestSample()).missingMessageTexts
            == [comparisonTestMessages[1].text]
    )
}

/// 発言でない文を含む行と、どの発言の一部でもない 4 文字以上の行 (キーボードのキー・入力欄の文・通知のバナー等) を、発言でない文の行として返すこと。
/// 空白を含まない文 (Read) は語の全体と一致した時だけ数え、3 文字以下で発言の一部でない行は数えないこと。同じ行は 1 つにすること
@Test func chatReadingCaseComparisonFindsNonMessageLines() {
    // 発言の一部と同じなだけの短い行 (発言の「bread」の中の「Read」) は、1 行で渡った時に発言でない文として数える (CodeRabbit の代わりのレビューの指摘で足した確認)
    #expect(
        compareChatReadingCase(
            readings: [comparisonTestReading(fully: [1], passedTexts: ["Sure, I heard their bread is great.\nRead"])],
            sample: comparisonTestSample(nonMessageTexts: ["Read"])
        ).nonMessageTextLines == ["Read"]
    )
    #expect(
        compareChatReadingCase(
            readings: [
                comparisonTestReading(
                    fully: [1, 2],
                    passedTexts: [
                        "Sure, I heard their bread is great.", "I saw a long line there on\nRead Monday.", "Q W E R T Y", "Aa", "Draft reply text",
                    ]
                ),
                comparisonTestReading(fully: [2], passedTexts: ["I saw a long line there on\nRead Monday."]),
            ],
            sample: comparisonTestSample(nonMessageTexts: ["Read"])
        ).nonMessageTextLines == ["Read Monday.", "Q W E R T Y", "Draft reply text"]
    )
}

/// 読んだ時に一部だけが映っていた発言の一部が渡ったものを、切れた発言として返すこと。全体が映っていた発言が分かれて渡ったものは、分かれた発言として返すこと。
/// 間に入った発言でない文 (Read・空白を落として読まれた 3 replies) は除いてつなぐこと
@Test func chatReadingCaseComparisonSeparatesCutAndSplitMessages() {
    let comparison = compareChatReadingCase(
        readings: [
            comparisonTestReading(
                fully: [2],
                partly: [1],
                passedTexts: ["Sure, I heard their", "I saw a long line there on", "Read 3replies Monday."]
            )
        ],
        sample: comparisonTestSample(nonMessageTexts: ["Read", "3 replies"])
    )

    #expect(comparison.cutMessageTexts == [comparisonTestMessages[1].text])
    #expect(comparison.splitMessageTexts == [comparisonTestMessages[2].text])
    #expect(comparison.missingMessageTexts.isEmpty)
}

/// 同じ人が同じ時刻に書いた 2 つの発言 (見出し行が同じ) の一方の全体だけが渡った時は、もう一方を切れた発言として返さないこと。
/// 4 文字より短い行は発言の一部とみなさないこと
@Test func chatReadingCaseComparisonIgnoresSharedHeadingAndShortLines() {
    let messages = [
        CaptureVideoSampleMessage(speakerName: "Jonas Pike", text: "Jonas Pike 6:01 PM\nIs everyone still in for the lake trip?", isFromUser: false),
        CaptureVideoSampleMessage(speakerName: "Jonas Pike", text: "Jonas Pike 6:01 PM\nThe second weekend of June.", isFromUser: false),
    ]

    #expect(
        compareChatReadingCase(
            readings: [comparisonTestReading(fully: [1], partly: [0], passedTexts: [messages[1].text, "Is"])],
            sample: comparisonTestSample(messages: messages)
        ).cutMessageTexts.isEmpty
    )
    #expect(
        compareChatReadingCase(
            readings: [comparisonTestReading(fully: [1], partly: [0], passedTexts: [messages[1].text, "Is everyone still in"])],
            sample: comparisonTestSample(messages: messages)
        ).cutMessageTexts == [messages[0].text]
    )
}

/// 編集済みの印や引用のように発言につながって読まれた発言でない文を除いて、発言の全体が入っているかを見ること (渡らなかった発言として数えないこと)
@Test func chatReadingCaseComparisonRemovesNonMessageTextsBeforeWholeCheck() {
    let comparison = compareChatReadingCase(
        readings: [comparisonTestReading(fully: [1], passedTexts: ["Nora: Did you see it?\nSure, I heard their bread is great. (EDITED)"])],
        sample: comparisonTestSample(nonMessageTexts: ["Nora: Did you see it?", "(edited)"])
    )

    #expect(comparison.missingMessageTexts.isEmpty)
    #expect(comparison.nonMessageTextLines == ["Nora: Did you see it?", "Sure, I heard their bread is great. (EDITED)"])
}

/// 引用の文が前の発言と同じ文の時 (吹き出しの画面で前の発言を引用した時)、その発言の全体だけを渡した原文は、渡らなかった発言にも発言でない文の行にも数えないこと。
/// 引用を含む吹き出しの原文は、引用を除いて全体が入っていれば渡らなかった発言に数えないこと (Codex のレビューの指摘で足したテスト)
@Test func chatReadingCaseComparisonKeepsMessageEqualToQuote() {
    let comparison = compareChatReadingCase(
        readings: [
            comparisonTestReading(
                fully: [1, 2],
                passedTexts: [comparisonTestMessages[1].text, "\(comparisonTestMessages[1].text)\n\(comparisonTestMessages[2].text)"]
            )
        ],
        sample: comparisonTestSample(nonMessageTexts: [comparisonTestMessages[1].text])
    )

    #expect(comparison.missingMessageTexts.isEmpty)
    #expect(comparison.nonMessageTextLines.isEmpty)
    // 引用と返信が 1 つの原文に入っても、話し手の違う発言がつながったとは数えない (CodeRabbit の代わりのレビューの指摘で足した確認)
    #expect(comparison.mergedOriginalTexts.isEmpty)
}

/// 発言の中の語が発言でない文 (New) と同じでも、その発言の一部が渡れば、切れた発言・分かれた発言として数えること (CodeRabbit の代わりのレビューの指摘で足したテスト)
@Test func chatReadingCaseComparisonCountsPartsContainingNonMessageWord() {
    let message = CaptureVideoSampleMessage(speakerName: "Nora", text: "Did you see the new bakery's website?", isFromUser: false)

    #expect(
        compareChatReadingCase(
            readings: [comparisonTestReading(fully: [], partly: [0], passedTexts: ["Did you see the new bakery's"])],
            sample: comparisonTestSample(messages: [message], nonMessageTexts: ["New"])
        ).cutMessageTexts == [message.text]
    )
    #expect(
        compareChatReadingCase(
            readings: [comparisonTestReading(fully: [0], passedTexts: ["Did you see the new bakery's", "website?"])],
            sample: comparisonTestSample(messages: [message], nonMessageTexts: ["New"])
        ).splitMessageTexts == [message.text]
    )
}

/// 折り返した発言の行が発言でない文 (New) を語として含んでも、発言でない文の行に数えないこと (CodeRabbit の指摘で足したテスト)
@Test func chatReadingCaseComparisonKeepsWrappedMessageLineWithNonMessageWord() {
    #expect(
        compareChatReadingCase(
            readings: [comparisonTestReading(fully: [0], passedTexts: ["Did you see the new bakery's\nwebsite?"])],
            sample: comparisonTestSample(
                messages: [CaptureVideoSampleMessage(speakerName: "Nora", text: "Did you see the new bakery's website?", isFromUser: false)],
                nonMessageTexts: ["New"]
            )
        ).matches
    )
}

/// 絵文字を含む発言は、絵文字を読まなかった原文でも全体が渡ったとみなすこと (文字の読み取りは絵文字を読まないため。CodeRabbit の指摘で足したテスト)
@Test func chatReadingCaseComparisonIgnoresEmojiInMessages() {
    #expect(
        compareChatReadingCase(
            readings: [comparisonTestReading(fully: [0], passedTexts: ["Bonjour tout le monde"])],
            sample: comparisonTestSample(messages: [CaptureVideoSampleMessage(speakerName: "Nora", text: "Bonjour 🙂 tout le monde 👍🏽", isFromUser: false)])
        ).matches
    )
}

/// リアクション (「👍 2」) のように、絵文字を除くと数字だけになる発言でない文は使わないこと。
/// 発言の中の数字が消えて、分かれた発言・切れた発言を数え落とさないこと。数字だけの短い行を発言でない文の行に数えないこと (総合レビューの上限の後のレビューの指摘で足したテスト)
@Test func chatReadingCaseComparisonIgnoresDigitOnlyNonMessageTexts() {
    let messages = [
        CaptureVideoSampleMessage(speakerName: "Sam Rivera", text: "Sam Rivera 6:02 PM\nNice, I'll bring the snacks.", isFromUser: false),
        CaptureVideoSampleMessage(speakerName: "Nora", text: "Let's meet at 2 pm near the lake house.", isFromUser: false),
    ]
    let comparison = compareChatReadingCase(
        readings: [comparisonTestReading(fully: [0], partly: [1], passedTexts: ["Sam Rivera 6:02 PM", "Nice, I'll bring the snacks.", "Let's meet at 2 pm", "12", "2"])],
        sample: comparisonTestSample(messages: messages, nonMessageTexts: ["👍 2", "🎉 3"])
    )

    #expect(comparison.splitMessageTexts == [messages[0].text])
    #expect(comparison.missingMessageTexts.isEmpty)
    #expect(comparison.cutMessageTexts == [messages[1].text])
    #expect(comparison.nonMessageTextLines.isEmpty)
}

/// 発言した人の違う 2 つ以上の発言の全体が入った原文を、つながって渡った原文として返すこと。同じ人の 2 つの発言が入った原文は返さないこと
@Test func chatReadingCaseComparisonFindsMergedMessagesOfDifferentSpeakers() {
    let secondNoraMessage = CaptureVideoSampleMessage(speakerName: "Nora", text: "They also sell coffee beans.", isFromUser: false)
    let mergedText = "\(comparisonTestMessages[1].text)\n\(comparisonTestMessages[2].text)"

    #expect(
        compareChatReadingCase(
            readings: [
                comparisonTestReading(
                    fully: [0, 1, 2, 3],
                    passedTexts: [comparisonTestMessages[0].text, mergedText, "\(comparisonTestMessages[1].text)\n\(secondNoraMessage.text)"]
                )
            ],
            sample: comparisonTestSample(messages: comparisonTestMessages + [secondNoraMessage])
        ).mergedOriginalTexts == [mergedText]
    )
}

// MARK: - キーボードに並べる画像から、途切れた発言を切り落とす位置

/// 1 つの映像で、キーボードに並べる画像に切り出す範囲を、その時の正解 (全体が映っていた発言・一部だけが映っていた発言) と比べた結果
struct CutOffCropComparison {
    /// 全体が映っていた発言の行のうち、切り出す範囲の外に出た (切り落とされた) 行の文
    let lostWholeMessageLineTexts: [String]
    /// 一部だけが映っていた発言の行のうち、切り出す範囲の中に残った行の文
    let keptCutOffMessageLineTexts: [String]
}

/// 画面から読んだ行 (lines) と、キーボードに並べる画像に切り出す縦の範囲 (verticalRange) を、その映像の正解 (checkpoint) と比べる。
/// 行がどの発言のものかは、行の文が発言の文に入っているかで決める (comparableText でそろえた 4 文字以上の行だけを見る。
/// 全体が映っていた発言と一部だけが映っていた発言の両方に入る文の行は、どちらのものか決められないため数えない)
private func compareCutOffCrop(
    lines: [RecognizedTextLine], verticalRange: ClosedRange<CGFloat>, checkpoint: CaptureVideoSampleCheckpoint, sample: CaptureVideoSample
) -> CutOffCropComparison {
    let wholeMessageTexts = checkpoint.fullyShownMessageIndices.map { comparableText(text: sample.messages[$0].text) }
    let cutOffMessageTexts = checkpoint.partlyShownMessageIndices.map { comparableText(text: sample.messages[$0].text) }
    /// 行の文が、発言の文 (texts) のどれかに入っているか
    func belongs(line: RecognizedTextLine, texts: [String]) -> Bool {
        // 4: 短い行 (「OK」・時刻) は、別の発言の文にもたまたま入るため見ない
        comparableText(text: line.text).count >= 4 && texts.contains { $0.contains(comparableText(text: line.text)) }
    }
    return CutOffCropComparison(
        lostWholeMessageLineTexts: lines.filter {
            belongs(line: $0, texts: wholeMessageTexts) && !belongs(line: $0, texts: cutOffMessageTexts)
                && ($0.boundingBox.minY < verticalRange.lowerBound || $0.boundingBox.maxY > verticalRange.upperBound)
        }.map(\.text),
        keptCutOffMessageLineTexts: lines.filter {
            belongs(line: $0, texts: cutOffMessageTexts) && !belongs(line: $0, texts: wholeMessageTexts)
                && verticalRange.contains($0.boundingBox.midY)
        }.map(\.text)
    )
}

/// 試すケースの録画の、文字の行の正解がある映像ごとに、途切れた発言を切り落とす位置を求め、キーボードに並べる画像に切り出す範囲が、
/// 全体が映っていた発言の行を 1 つも切り落とさないこと。一部だけが映っていた発言の行が範囲に残った数は、出力に書くだけにする
/// (切り落とすのは、画面の端から続く行だけ。写真の下の行のように端から離れた行は残す決まりのため)。
/// 吹き出しの画面で、上の端のすぐ下 (行の高さの半分より近く) から始まる行が切り落とされた映像は、見分けられないと決めた形のため、上の端で失った行を数えない (下の端で失った行は数える)
/// (cutOffMessageEdges(lines:bottomEdge:) の document コメント。出力には ambiguousTop として書く)。
/// 既読の印 (「Read」) の行は、発言の文にたまたま入るため数えない
@Test(arguments: chatReadingCaseFileNames())
func chatReadingCaseIdealLinesCutOffCropKeepsWholeMessages(videoFileName: String) throws {
    let sample = try #require(try captureVideoSamples().first { $0.videoFileName == videoFileName })
    let reportLines = try #require(sample.checkpoints).filter { $0.idealLines != nil }.map { checkpoint in
        // filter で idealLines のある映像だけにしているため、空になることは無い
        let lines = (checkpoint.idealLines ?? []).map {
            RecognizedTextLine(text: $0.text, boundingBox: CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height))
        }
        let verticalRange = keyboardScreenImageVerticalRange(
            cutOffMessageEdges: cutOffMessageEdges(lines: lines, bottomEdge: chatAreaBottomEdge), keyboardTopEdge: nil)
        let comparison = compareCutOffCrop(lines: lines, verticalRange: verticalRange, checkpoint: checkpoint, sample: sample)
        /// 吹き出しの画面で、上の端のすぐ下から始まる行があるか (その発言が途切れているかは見分けない)
        let hasAmbiguousTopLine =
            videoFileName.contains("bubble")
            && lines.contains {
                // 0.5: 発言の抜き出しが、上の端で途切れた発言とみなす近さ (isAwayFromChatAreaEdges) と同じ
                $0.boundingBox.minY >= chatAreaTopEdge && $0.boundingBox.minY - chatAreaTopEdge < 0.5 * $0.boundingBox.height
                    && $0.boundingBox.maxY <= verticalRange.lowerBound
            }
        // 既読の印 (「Read」) は、発言の文 (「…already…」) にたまたま入る
        let lostLineTexts = comparison.lostWholeMessageLineTexts.filter { $0 != "Read" }
        return (
            // 上の端で見分けない形がある映像は、上を切り落とさなかったとして比べ直し、下の端で失った行だけを数える
            isLost: hasAmbiguousTopLine
                ? compareCutOffCrop(lines: lines, verticalRange: 0...verticalRange.upperBound, checkpoint: checkpoint, sample: sample)
                    .lostWholeMessageLineTexts.contains { $0 != "Read" }
                : !lostLineTexts.isEmpty,
            text:
                "[cut-off-crop] path=ideal file=\(videoFileName) seconds=\(checkpoint.seconds) range=\(verticalRange.lowerBound)...\(verticalRange.upperBound) ambiguousTop=\(hasAmbiguousTopLine) lost=\(lostLineTexts) keptCutOff=\(comparison.keptCutOffMessageLineTexts)"
        )
    }
    let report = reportLines.map(\.text).joined(separator: "\n")
    print(report)

    #expect(!reportLines.isEmpty)
    #expect(!reportLines.contains { $0.isLost }, Comment(rawValue: report))
}

/// 上の端で発言が途切れている録画の映像を本物の Vision で読み、キーボードに並べる画像の上の端が、途切れた発言の見えている最後の行 (cutOffLineText を含む行) より下で、
/// 次の発言の最初の行 (nextLineText を含む行) より上に来ること。
/// 映像は、既読の印が発言の行の間か先に来る吹き出しの画面と、見出しの時刻が上のバーに半分隠れて読み違えられる暗い画面 ( https://github.com/bannzai/poppo/issues/235 )
@Test(arguments: [
    (videoFileName: "capture-video-case-burst-thread-dark-english.mp4", seconds: 0.0, cutOffLineText: "check the parking too", nextLineText: "Aiko Brandt"),
    (videoFileName: "capture-video-case-burst-thread-dark-english.mp4", seconds: 1.0, cutOffLineText: "check the parking too", nextLineText: "Aiko Brandt"),
    (videoFileName: "capture-video-case-draft-thread-dark-english.mp4", seconds: 0.0, cutOffLineText: "check the parking too", nextLineText: "Aiko Brandt"),
    (videoFileName: "capture-video-case-group-bubble-group-english.mp4", seconds: 0.0, cutOffLineText: "then.", nextLineText: "bring snacks for the road"),
    (videoFileName: "capture-video-case-group-bubble-group-japanese.mp4", seconds: 0.0, cutOffLineText: "しょう。", nextLineText: "道中のおやつ"),
    (videoFileName: "capture-video-case-midway-bubble-green-english.mp4", seconds: 0.0, cutOffLineText: "about ten minutes on foot", nextLineText: "Sure, the ticket gate"),
])
func chatReadingCaseVideoCutOffCropStartsAtNextMessage(videoFileName: String, seconds: Double, cutOffLineText: String, nextLineText: String) async throws {
    let imageGenerator = AVAssetImageGenerator(asset: AVURLAsset(url: try captureVideoSampleFileURL(fileName: videoFileName)))
    imageGenerator.requestedTimeToleranceBefore = .zero
    imageGenerator.requestedTimeToleranceAfter = .zero
    imageGenerator.appliesPreferredTrackTransform = true
    // 600: 動画の時刻の刻みとして AVFoundation でよく使われる値 (24・30・60 コマのどれでも割り切れる)。同じファイルのほかの読み出しと同じ
    let image = try await imageGenerator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
    let lines = try await recognizeTextLines(image: image)
    /// text を含む行のうち、画面の一番上の行
    func topLine(text: String) -> RecognizedTextLine? {
        lines.filter { $0.text.contains(text) }.min { $0.boundingBox.minY < $1.boundingBox.minY }
    }
    let cutOffLine = try #require(topLine(text: cutOffLineText))
    let nextLine = try #require(topLine(text: nextLineText))
    let topEdge = try #require(await recognizeCutOffMessageEdges(image: image, keyboardTopEdge: nil).top)

    #expect(topEdge >= cutOffLine.boundingBox.maxY)
    #expect(topEdge <= nextLine.boundingBox.minY)
}

/// 試すケースの録画の映像を本物の Vision で読み、キーボードに並べる画像に切り出す範囲を画像に描いて、環境変数 POPPO_CUT_OFF_CROPS_DIR のディレクトリに書き出す
/// (切り落とす部分を赤く塗った、幅 480 画素の JPEG。ファイル名は 録画の名前-秒.jpg)。同じディレクトリの summary.txt に、映像ごとの範囲と、正解と比べた結果を 1 行ずつ足す。
/// 人か別のモデルが画像を見て、切り落とす位置が発言の区切りに合うかを確かめるための書き出しで、環境変数がある時だけ流す
/// (xcodebuild には TEST_RUNNER_POPPO_CUT_OFF_CROPS_DIR で渡す)。1 つの録画につき、一部だけが映っていた発言のある映像から、間を空けて 4 枚までを選ぶ
@Test(
    .enabled(if: ProcessInfo.processInfo.environment["POPPO_CUT_OFF_CROPS_DIR"] != nil),
    // 5 分: 1 つの録画で 4 枚の映像を読む。手元の Mac の simulator の実測 (2026-12-24) は、53 本の合計で 3 分ほど
    .timeLimit(.minutes(5)),
    arguments: chatReadingCaseFileNames()
)
func chatReadingCaseVideoWritesCutOffCropImages(videoFileName: String) async throws {
    let outputDirectoryURL = URL(filePath: try #require(ProcessInfo.processInfo.environment["POPPO_CUT_OFF_CROPS_DIR"]))
    try FileManager.default.createDirectory(at: outputDirectoryURL, withIntermediateDirectories: true)
    let sample = try #require(try captureVideoSamples().first { $0.videoFileName == videoFileName })
    let cutOffCheckpoints = try #require(sample.checkpoints).filter { !$0.partlyShownMessageIndices.isEmpty }
    let imageGenerator = AVAssetImageGenerator(asset: AVURLAsset(url: try captureVideoSampleFileURL(fileName: videoFileName)))
    imageGenerator.requestedTimeToleranceBefore = .zero
    imageGenerator.requestedTimeToleranceAfter = .zero
    imageGenerator.appliesPreferredTrackTransform = true
    // 4: 1 つの録画の中で、スクロールの位置の違う映像を見比べられる数。53 本で 200 枚ほどになり、1 枚ずつ目で見られる
    for checkpoint in stride(from: 0, to: cutOffCheckpoints.count, by: max(1, cutOffCheckpoints.count / 4)).prefix(4).map({ cutOffCheckpoints[$0] }) {
        // 600: 動画の時刻の刻みとして AVFoundation でよく使われる値 (24・30・60 コマのどれでも割り切れる)。同じファイルのほかの読み出しと同じ
        let image = try await imageGenerator.image(at: CMTime(seconds: checkpoint.seconds, preferredTimescale: 600)).image
        let keyboardTopEdge = poppoKeyboardTopEdge(image: image)
        let recognizedLines = try await recognizeTextLines(image: image)
        let verticalRange = keyboardScreenImageVerticalRange(
            cutOffMessageEdges: await recognizeCutOffMessageEdges(image: image, keyboardTopEdge: keyboardTopEdge), keyboardTopEdge: keyboardTopEdge)
        let comparison = compareCutOffCrop(
            // ?? recognizedLines: キーボードが映っていない画面は、読んだ行のすべて
            lines: keyboardTopEdge.map { linesAboveKeyboardTopEdge(lines: recognizedLines, keyboardTopEdge: $0) } ?? recognizedLines,
            verticalRange: verticalRange, checkpoint: checkpoint, sample: sample)
        let imageFileName = "\(videoFileName.replacing(".mp4", with: ""))-\(String(format: "%05.1f", checkpoint.seconds)).jpg"
        // 480: チャットの文字を目で読める大きさで、100 枚を超えても別のモデルに続けて見せられる軽さ (1 枚 50KB 前後)
        let outputSize = CGSize(width: 480, height: 480 * CGFloat(image.height) / CGFloat(image.width))
        let format = UIGraphicsImageRendererFormat()
        // 1: 出力の幅 480 を、端末の画面の倍率を掛けずにそのまま画素の数にする
        format.scale = 1
        // 0.7・0.45: 文字が読める画質と、塗った下の文字が透けて読める濃さ (書き出した画像を目で見て決めた)
        try UIGraphicsImageRenderer(size: outputSize, format: format).jpegData(withCompressionQuality: 0.7) { context in
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: outputSize))
            UIColor.systemRed.withAlphaComponent(0.45).setFill()
            context.fill(CGRect(x: 0, y: 0, width: outputSize.width, height: verticalRange.lowerBound * outputSize.height), blendMode: .normal)
            context.fill(
                CGRect(
                    x: 0, y: verticalRange.upperBound * outputSize.height, width: outputSize.width,
                    height: (1 - verticalRange.upperBound) * outputSize.height), blendMode: .normal)
        }.write(to: outputDirectoryURL.appending(path: imageFileName))
        let summaryLine =
            "\(imageFileName) range=\(String(format: "%.3f", verticalRange.lowerBound))...\(String(format: "%.3f", verticalRange.upperBound)) keyboardTopEdge=\(keyboardTopEdge.map { String(format: "%.3f", $0) } ?? "nil") lost=\(comparison.lostWholeMessageLineTexts) keptCutOff=\(comparison.keptCutOffMessageLineTexts)\n"
        print("[cut-off-crop] path=vision \(summaryLine)")
        print(
            recognizedLines.sorted { $0.boundingBox.minY < $1.boundingBox.minY }.map {
                "[cut-off-crop-line] \(imageFileName) y=\(String(format: "%.3f", $0.boundingBox.minY))-\(String(format: "%.3f", $0.boundingBox.maxY)) x=\(String(format: "%.3f", $0.boundingBox.minX)) w=\(String(format: "%.3f", $0.boundingBox.width)) \($0.text)"
            }.joined(separator: "\n"))
        let summaryFileURL = outputDirectoryURL.appending(path: "summary.txt")
        // ?? Data(): まだ無い時は、この行から始める
        try (((try? Data(contentsOf: summaryFileURL)) ?? Data()) + Data(summaryLine.utf8)).write(to: summaryFileURL)
    }
}
#endif

/// 発言した人の名前を比べる形。Vision の空白・記号・大文字小文字の読み違い (comparableClueText(text:)) に加え、アクセント記号の読み違いもそろえる。
/// 名前は読んだままの文字を出す (読み違いを直さない) 作りのため、テストでは読み違いを人の取り違えとして数えない
/// (CI の実測で「Lucía」を「Lucia」、「Inès」を「Inés」と読んだ。 https://github.com/bannzai/poppo/actions/runs/47912928619 )
func comparableSpeakerName(text: String) -> String {
    comparableClueText(text: text.folding(options: .diacriticInsensitive, locale: nil))
}
