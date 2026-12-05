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

/// 録画を流して翻訳に渡された原文を、録画の正解の記録と比べた結果。数え方は CaptureVideoSamples/README.md「比べ方」
private struct ScrollCaptureVideoComparison {
    /// 正解の発言 (画面が止まっている間に全体が映る発言) の文のうち、翻訳に渡されたどの原文にも入っていなかったもの。正解の順
    let missingMessageTexts: [String]
    /// 翻訳に渡された原文の行のうち、発言でない文 (日付の区切り・既読・リアクション・返信の数) が入っていたもの。渡された順
    let nonMessageTextLines: [String]
    /// 翻訳に渡された原文のうち、どの発言の全体も含まず、発言の一部だけを含むもの (画面の端で切れた発言を読んだもの)。渡された順
    let cutMessageTexts: [String]
}

/// 翻訳に渡された原文 (translatedMessageTexts) を、チャットをスクロールする録画の正解の記録 (sample) と比べる
private func compareScrollCaptureVideoReplay(translatedMessageTexts: [[String]], sample: CaptureVideoSample) -> ScrollCaptureVideoComparison {
    let originalTexts = translatedMessageTexts.flatMap { $0 }
    let strippedOriginalTexts = originalTexts.map { textWithoutWhitespaces(text: $0) }
    let allMessageTexts = (sample.messages + (sample.partlyShownMessages ?? [])).map { textWithoutWhitespaces(text: $0.text) }
    let nonMessageTexts = sample.nonMessageTexts ?? []
    return ScrollCaptureVideoComparison(
        missingMessageTexts: sample.messages.map(\.text).filter { messageText in
            !strippedOriginalTexts.contains { $0.contains(textWithoutWhitespaces(text: messageText)) }
        },
        nonMessageTextLines: originalTexts.flatMap { $0.split(separator: "\n").map(String.init) }.filter { line in
            nonMessageTexts.contains { nonMessageText in
                // 4 文字より短い文 (既読・Lu など) は、発言の語の一部に一致しないよう、空白で区切った語の全体と一致した時だけ数える
                textWithoutWhitespaces(text: nonMessageText).count >= 4
                    ? textWithoutWhitespaces(text: line).contains(textWithoutWhitespaces(text: nonMessageText))
                    : line.split(separator: " ").contains { $0 == nonMessageText }
            }
        },
        cutMessageTexts: originalTexts.filter { originalText in
            let strippedOriginalText = textWithoutWhitespaces(text: originalText)
            // 4 文字: 短い行 (時刻・数字) がたまたま発言の一部に一致したものを数えないため
            return !allMessageTexts.contains { strippedOriginalText.contains($0) }
                && originalText.split(separator: "\n").contains { line in
                    let strippedLine = textWithoutWhitespaces(text: String(line))
                    return strippedLine.count >= 4 && allMessageTexts.contains { $0.contains(strippedLine) }
                }
        }
    )
}

/// チャットをスクロールする録画 (Discord 風・Slack 風・LINE 風の画面 × 4 つの言語) を取り込みの代わりに流し、翻訳に渡された原文を正解と比べる。
/// 正解の発言が渡らなかった・発言でない文が渡った・画面の端で切れた発言が渡った、のどれも 0 であること。
/// 今の作りで合わない録画は、記録の knownIssues に合わない内容を書き、既知の不一致として扱う (発言の抜き出しは直さず、直し方は owner が決める。
/// https://github.com/bannzai/poppo/issues/105 )。
/// 流した結果は、合う録画でも標準出力に出す (CI のログから、形と言語ごとの合わない内容の一覧を作るため)。
/// 5 分で打ち切る: 録画は 12 秒で、読むのは 2 秒ごとの映像だけのため、simulator で Vision が固まった時に CI の制限時間まで待たない
@Test(.timeLimit(.minutes(5)), arguments: scrollCaptureVideoSampleFileNames())
func scrollCaptureVideoPassesShownMessagesToTranslation(videoFileName: String) async throws {
    let sample = try #require(try captureVideoSamples().first { $0.videoFileName == videoFileName })
    let result = try await replayCaptureVideo(videoFileURL: try captureVideoSampleFileURL(fileName: videoFileName), latestReadingFileURL: temporaryFileURL())
    let comparison = compareScrollCaptureVideoReplay(translatedMessageTexts: result.translatedMessageTexts, sample: sample)
    let report = """
        [scroll-capture-video] \(videoFileName)
        読み取りの回数: \(result.translatedMessageTexts.count)、キーボードの判定で止めた回数: \(result.diagnostics?.reading.shownLatestReadingCount ?? -1)
        正解の発言が渡らなかった: \(comparison.missingMessageTexts.count) \(comparison.missingMessageTexts)
        発言でない文が渡った: \(comparison.nonMessageTextLines.count) \(comparison.nonMessageTextLines)
        画面の端で切れた発言が渡った: \(comparison.cutMessageTexts.count) \(comparison.cutMessageTexts)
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
    }
    if let knownIssues = sample.knownIssues {
        withKnownIssue(Comment(rawValue: "\(knownIssues) (https://github.com/bannzai/poppo/issues/105)"), isIntermittent: false, expectMatches)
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
