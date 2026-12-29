#if DEBUG
import AVFoundation
import Foundation
import Testing

@testable import Poppo

/// テストのバンドル (録画の見本が入っている) を `Bundle(for:)` で引くための型。
/// テストは本体アプリの中で動き、`Bundle.main` は本体アプリを指すため、テストのバンドルにある class が要る
private nonisolated final class CaptureVideoSampleBundleLocator {}

/// 録画の見本の置き場 (CaptureVideoSamples/) にあるファイル (fileName) の、テストのバンドルの中の場所。無い時はテストを失敗にする。
/// 録り方と記録の書き方は CaptureVideoSamples/README.md
nonisolated func captureVideoSampleFileURL(fileName: String) throws -> URL {
    try #require(
        Bundle(for: CaptureVideoSampleBundleLocator.self).url(forResource: fileName, withExtension: nil),
        "テストのバンドルに \(fileName) がありません"
    )
}

/// 録画の見本ごとの記録 (CaptureVideoSamples/capture-video-samples.json の 1 要素)
nonisolated struct CaptureVideoSample: Decodable {
    /// 録画のファイル名
    let videoFileName: String
    /// 録った時の画面と手順
    let recording: String
    /// 録画の画面に映る発言。画面の上から下の順。
    /// 試すケースの録画 (checkpoints がある録画) では、録画のどこかで一部でも映る発言 (書き方は CaptureVideoSamples/README.md)
    let messages: [CaptureVideoSampleMessage]
    /// 録画のどこかで全体が映る、発言でない文 (日付や未読の区切り・既読・リアクション・返信の数・引用・リンクの見出し・知らせ)。試すケースの録画だけに書く
    let nonMessageTexts: [String]?
    /// 映像 1 枚ごとの、映っている発言と文字の行の正解。映像の順。試すケースの録画だけに書く
    let checkpoints: [CaptureVideoSampleCheckpoint]?
    /// 録画を流した時 (文字の読み取りは本物の Vision) に、今の作りで正解と合わない内容。合わない所が無い録画と、試すケースでない録画は書かない。
    /// 書いた録画は、比べるテストが既知の不一致として扱う
    let knownIssues: String?
    /// 文字の行の正解 (checkpoints の idealLines) から発言を抜き出した時に、今の作りで正解と合わない内容。書き方と扱いは knownIssues と同じ
    let knownIssuesWithIdealLines: String?
    /// 名前と時刻の見出しで始まる発言の、発言した人の名前 (speakerNameMismatches(readingMessages:sample:)) が今の作りで正解と合わない内容。
    /// 合う録画には書かない。書き方と扱いは knownIssues と同じ
    let speakerNameKnownIssue: String?
    /// 録った時に本体アプリが受け取ったキーボードの出入りの出来事。録画の中の時刻の順。キーボードを出し入れした録画だけに書く (録画と一緒に流すテストは無い。CaptureVideoSamples/README.md)
    let keyboardEvents: [CaptureVideoSampleKeyboardEvent]?
    /// Poppo のキーボードが映っている最初の映像の時刻 (録画の先頭からの秒。映像を目で見て決めた)。
    /// キーボードを出し入れした録画だけに書く (録画と一緒に流すテストは無い。CaptureVideoSamples/README.md)
    let poppoKeyboardFirstShownSeconds: Double?
}

/// 録画を録った時に本体アプリが受け取った、キーボードの出入りの 1 つの出来事 (開発者メニューの「キーボードの出来事の控え」の 1 行)
nonisolated struct CaptureVideoSampleKeyboardEvent: Decodable {
    /// 受け取った時刻 (録画の先頭からの秒。時刻の合わせ方は CaptureVideoSamples/README.md)
    let seconds: Double
    /// 出来事の名前。Poppo のキーボードの合図は KeyboardVisibilityEvent の rawValue、本体アプリが UIKit から受け取ったキーボードの知らせは host-keyboard- で始まる名前
    let name: String
}

/// 録画の映像 1 枚の、映っている発言と文字の行の正解
nonisolated struct CaptureVideoSampleCheckpoint: Decodable {
    /// 映像の時刻 (秒)
    let seconds: Double
    /// 全体が映り、ほかのものに覆われていない発言 (CaptureVideoSample の messages の添字)
    let fullyShownMessageIndices: [Int]
    /// 一部だけが映る (画面の端で切れる・知らせに覆われる) 発言 (CaptureVideoSample の messages の添字)
    let partlyShownMessageIndices: [Int]
    /// 映像の文字の行の正解 (文字の読み取りが正しく読めた時に返す行)。画面の上から下の順。controller が読む時刻の見当の映像だけに書く
    let idealLines: [CaptureVideoSampleLine]?
}

/// 映像の文字の 1 行の正解
nonisolated struct CaptureVideoSampleLine: Decodable {
    /// 行の文字
    let text: String
    // 枠の値は、映像の幅と高さをそれぞれ 1 とし、左上を原点にした値 (RecognizedTextLine の boundingBox と同じ形)
    /// 行の枠の左端
    let x: Double
    /// 行の枠の上端
    let y: Double
    /// 行の枠の幅
    let width: Double
    /// 行の枠の高さ
    let height: Double
}

/// 録画の画面に映っている 1 つの発言
nonisolated struct CaptureVideoSampleMessage: Decodable, Equatable {
    /// 発言した人の名前
    let speakerName: String
    /// 発言の文
    let text: String
    /// 利用者自身の発言 (右に寄った吹き出し) か
    let isFromUser: Bool
}

/// 録画の見本の記録 (CaptureVideoSamples/capture-video-samples.json) をすべて読んで返す
nonisolated func captureVideoSamples() throws -> [CaptureVideoSample] {
    try JSONDecoder().decode([CaptureVideoSample].self, from: Data(contentsOf: try captureVideoSampleFileURL(fileName: "capture-video-samples.json")))
}

/// Simulator で描いた画面のスクロールの録画の記録が、その画面に出す発言 (debugChatScrollThreadMessages・debugChatScrollBubbleMessages) と一致すること。
/// 全員の発言が左に並ぶ形の記録の文は、試すケースの書き方 (CaptureVideoSamples/README.md「記録の書き方」) に合わせて、名前と時刻の見出し行を先頭に入れる。
/// 画面の発言を変えた時に、録画を撮り直す必要があることを知らせるため (録画には変える前の発言が映っている)
@Test func simulatorScrollCaptureVideoSampleRecordMatchesScreenMessages() throws {
    let samples = try captureVideoSamples()
    #expect(
        try #require(samples.first { $0.videoFileName == "capture-video-sim-scroll-thread-english.mp4" }).messages
            == debugChatScrollThreadMessages.enumerated().map { index, message in
                CaptureVideoSampleMessage(
                    speakerName: message.speakerName,
                    text: "\(message.speakerName) \(debugChatThreadMessageTime(index: index))\n\(message.text)",
                    isFromUser: message.isFromUser
                )
            },
        "スクロールを録る画面の発言を変えた時は、録画を撮り直して記録を直す (手順は CaptureVideoSamples/README.md)"
    )
    #expect(
        try #require(samples.first { $0.videoFileName == "capture-video-sim-scroll-bubble-english.mp4" }).messages
            == debugChatScrollBubbleMessages.map { CaptureVideoSampleMessage(speakerName: $0.speakerName, text: $0.text, isFromUser: $0.isFromUser) },
        "スクロールを録る画面の発言を変えた時は、録画を撮り直して記録を直す (手順は CaptureVideoSamples/README.md)"
    )
}

/// 開発用のチャットの画面を録った録画の見本の記録が、どれも画面に出す発言 (debugChatScreenMessages) と一致すること。
/// 画面の発言を変えた時に、録画を録り直す必要があることを知らせるため (録画には変える前の発言が映っている)。
/// 開発用のチャットの画面を録った録画は、キーボードの合図を控えていない 1 本と、キーボードを出し入れした録画 (記録に keyboardEvents がある)
@Test func captureVideoSampleRecordsMatchDevChatScreenMessages() throws {
    let samples = try captureVideoSamples().filter { $0.videoFileName == "capture-video-dev-chat-with-keyboard.mp4" || $0.keyboardEvents != nil }

    // 6: 合図を控えていない 1 本と、CaptureVideoSamples/README.md「キーボードを出し入れした録画」の表の 5 本
    #expect(samples.count == 6)
    for sample in samples {
        #expect(
            sample.messages == debugChatScreenMessages.map { CaptureVideoSampleMessage(speakerName: $0.speakerName, text: $0.text, isFromUser: $0.isFromUser) },
            "\(sample.videoFileName): 開発用のチャットの画面の発言を変えた時は、録画を録り直して記録を直す (手順は CaptureVideoSamples/README.md)"
        )
    }
}

/// 開発用のチャットの画面を録画した動画を取り込みの代わりに流すと、画面の正解の発言がすべて翻訳に渡されること。
/// 翻訳に渡された原文に、キーボードの文 (訳文・返信案の文・返信案の意味) が入らないことも確かめる。
/// simulator で Vision が固まった時に CI の制限時間まで待たないよう、5 分で打ち切る (録画は数十秒で、読むのは 2 秒ごとに「返信を書く」を頼んだ時の映像だけのため)
@Test(.timeLimit(.minutes(5)))
func devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation() async throws {
    let videoFileURL = try captureVideoSampleFileURL(fileName: "capture-video-dev-chat-with-keyboard.mp4")
    let result = try await replayCaptureVideo(
        videoFileURL: videoFileURL,
        latestReadingFileURL: temporaryFileURL(),
        translationRequestSeconds: try await captureVideoReplayTranslationRequestSeconds(videoFileURL: videoFileURL),
        startedAt: Date(timeIntervalSinceReferenceDate: 0),
        readingHistoryDirectoryURL: nil
    )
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

/// 開発用のチャットの画面の録画 (12 秒) を、「返信を書く」を押したことにする時刻を決めて流す。
/// 頼みを録画の時刻で渡す流し方 (replayCaptureVideo の translationRequestSeconds) を、録画の中身によらない時刻で確かめるために使う
private func replayedDevChatVideo(translationRequestSeconds: [Double]) async throws -> CaptureVideoReplayResult {
    try await replayCaptureVideo(
        videoFileURL: try captureVideoSampleFileURL(fileName: "capture-video-dev-chat-with-keyboard.mp4"),
        latestReadingFileURL: temporaryFileURL(),
        translationRequestSeconds: translationRequestSeconds,
        startedAt: Date(timeIntervalSinceReferenceDate: 0),
        readingHistoryDirectoryURL: nil
    )
}

/// 「返信を書く」を 1 度も頼まずに録画を流すと、映像が届き続けても画面を 1 度も読まず、翻訳にも何も渡さないこと
/// (取り込みが自分で画面を読み、キーボードの中身を入れ替えないこと)。
/// 5 分で打ち切る: 読まない時は録画を流すだけで終わるが、読んでしまう不具合で Vision が固まった時に CI の制限時間まで待たないため
@Test(.timeLimit(.minutes(5)))
func captureVideoReplayReadsNothingWithoutTranslationRequest() async throws {
    let result = try await replayedDevChatVideo(translationRequestSeconds: [])

    #expect(result.diagnostics?.stopReason == nil)
    #expect((result.diagnostics?.receivedFrameCount ?? 0) > 0)
    #expect(result.readingFrameSeconds.isEmpty, "\(result.readingFrameSeconds)")
    #expect(result.translatedMessageTexts.isEmpty)
}

/// 録画 (videoFileURL) のすべての映像の時刻 (録画の先頭からの秒)。映す順
func captureVideoFrameSeconds(videoFileURL: URL) async throws -> [Double] {
    let asset = AVURLAsset(url: videoFileURL)
    let reader: AVAssetReader
    let videoTracks: [AVAssetTrack]
    do {
        reader = try AVAssetReader(asset: asset)
        videoTracks = try await asset.loadTracks(withMediaType: .video)
    } catch {
        // 呼ぶ側は #expect の中で呼ぶため、投げたエラーの中身がテストの出力に出ない。録画を開けない理由とファイルの大きさを、ここで出力に残す
        Issue.record(
            "録画を開けない: \(error)。ファイルの大きさ: \(String(describing: try? FileManager.default.attributesOfItem(atPath: videoFileURL.path)[.size]))"
        )
        throw error
    }
    let output = AVAssetReaderTrackOutput(
        track: try #require(videoTracks.first),
        // nil: 画像にせずに読み、録画に書いた映像だけを得るため。画像にして読む (BGRA を渡す) と、最初の映像より前の空白の分として、
        // 書いていない時刻 0 の映像が先頭に足された (Mac での実測、2026-12-13: 1・2・4 秒に書いた動画が 0・1・2・4 秒)
        outputSettings: nil
    )
    reader.add(output)
    try #require(reader.startReading(), "読み始められない: \(String(describing: reader.error))")
    var frameSeconds: [Double] = []
    while let sampleBuffer = output.copyNextSampleBuffer() {
        if CMSampleBufferGetNumSamples(sampleBuffer) > 0 {
            // 録画の先頭からの秒は output の時刻で、PresentationTimeStamp は録画の edit list を当てる前の値になる
            // (同じ実測で、1・2・4 秒に書いた映像の PresentationTimeStamp は 0・1・3 秒、output の時刻は 1・2・4 秒)
            frameSeconds.append(CMSampleBufferGetOutputPresentationTimeStamp(sampleBuffer).seconds)
        }
    }
    // 途中で読めなくなった時も copyNextSampleBuffer は nil を返すため、最後まで読めたかを確かめる
    try #require(reader.status == .completed, "最後まで読めない: \(String(describing: reader.error))")
    return frameSeconds.sorted()
}

/// 「返信を書く」を録画の途中の時刻 (5 秒) と、録画の終わりより後の時刻 (100 秒) に頼んで流すと、頼みごとに 1 度ずつ画面を読むこと。
/// 途中の頼みはその時刻までに届いた最後の映像 (時刻が 5 秒以下の映像のうち最後のもの) を読み、終わりより後の頼みは録画の最後の映像を読むこと。
/// 5 分で打ち切る: 読むのは 2 回だけだが、simulator で Vision が固まった時に CI の制限時間まで待たないため
@Test(.timeLimit(.minutes(5)))
func captureVideoReplayReadsLatestFrameForEachTranslationRequest() async throws {
    let result = try await replayedDevChatVideo(translationRequestSeconds: [100, 5])
    let frameSeconds = try await captureVideoFrameSeconds(videoFileURL: try captureVideoSampleFileURL(fileName: "capture-video-dev-chat-with-keyboard.mp4"))

    #expect(result.diagnostics?.stopReason == nil)
    #expect(result.readingFrameSeconds == [try #require(frameSeconds.last { $0 <= 5 }), try #require(frameSeconds.last)], "\(frameSeconds)")
}

/// 見本のチャットの動画 (2 つのチャットの画面を 1 秒ずつ映す) を流すと、2 つの画面をそれぞれ 1 回ずつ読み、その画面の発言の本文が翻訳に渡されること。
/// 「返信を書く」は録画を流す時の既定の時刻 (先頭から 2 秒ごとと録画の終わり) に頼むため、先頭の頼みで前の画面を、録画の終わりの頼みで後の画面を読む
/// 1 分で打ち切る: CI の simulator で 2〜4 秒で終わる (CI の実測: run ID 46374307151) ため、Vision が固まった時に CI の制限時間まで待たないよう、十分な余裕を残して打ち切る
@Test(.timeLimit(.minutes(1)))
func sampleChatVideoReplayReadsEachScreenOnce() async throws {
    // 拡張子 mp4: json の拡張子 (temporaryFileURL) の動画は、AVURLAsset で読むと「AVFoundationErrorDomain -11828: Cannot Open」になったため (CI の実測: https://github.com/bannzai/poppo/actions/runs/46363751622 )
    let videoFileURL = FileManager.default.temporaryDirectory.appending(path: "capture-video-replay-\(UUID().uuidString).mp4")
    try await writeDebugSampleChatVideo(fileURL: videoFileURL)

    let result = try await replayCaptureVideo(
        videoFileURL: videoFileURL,
        latestReadingFileURL: temporaryFileURL(),
        translationRequestSeconds: try await captureVideoReplayTranslationRequestSeconds(videoFileURL: videoFileURL),
        startedAt: Date(timeIntervalSinceReferenceDate: 0),
        readingHistoryDirectoryURL: nil
    )

    #expect(result.diagnostics?.stopReason == nil)
    #expect(result.translatedReadingMessages.count == DebugSampleChat.allCases.count)
    for (texts, sampleChat) in zip(result.translatedReadingMessages.map { $0.map(\.text) }, DebugSampleChat.allCases) {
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
    let afterLastFrameCalls = CallCounter()
    // 1 枚目の映像を渡した時に止める (渡した後の処理を controller の代わりに受け取る場所が、映像を受け取る処理だけのため)
    source.onFrameImage = { _, _ in source.stop() }
    source.afterLastFrame = { afterLastFrameCalls.count += 1 }

    source.start()
    await source.replayTask?.value

    #expect(events.frameCount == 1)
    #expect(events.events.last == .stoppedByApp)
    #expect(afterLastFrameCalls.count == 0)
}

/// テストの中で、渡した処理が呼ばれた回数を控える入れ物
private final class CallCounter {
    /// 呼ばれた回数
    var count = 0
}

/// 動画を最後まで流すと、最後の映像を渡した後に afterLastFrame を 1 回呼ぶこと。読めない動画のファイルでは呼ばないこと
/// 1 分で打ち切る: videoFileScreenCaptureSourceStopsReplayingWhenStopped と同じ動画を流すため、同じ時間にする
@Test(.timeLimit(.minutes(1)))
func videoFileScreenCaptureSourceCallsAfterLastFrameOnlyWhenVideoIsReplayedToEnd() async throws {
    // 拡張子 mp4: 拡張子ではなく中身が動画でないことで開けないことを確かめるため
    let unreadableVideoFileURL = FileManager.default.temporaryDirectory.appending(path: "capture-video-replay-\(UUID().uuidString).mp4")
    try Data("not a video".utf8).write(to: unreadableVideoFileURL)
    for (videoFileURL, callCount) in [(try await writtenSampleChatVideoFileURL(), 1), (unreadableVideoFileURL, 0)] {
        let source = VideoFileScreenCaptureSource(videoFileURL: videoFileURL, clock: CaptureVideoReplayClock(now: Date(timeIntervalSinceReferenceDate: 0)))
        let events = recordedEvents(source: source)
        let afterLastFrameCalls = CallCounter()
        source.afterLastFrame = { afterLastFrameCalls.count += 1 }

        source.start()
        await source.replayTask?.value

        #expect(afterLastFrameCalls.count == callCount, "\(videoFileURL.lastPathComponent) frames=\(events.frameCount)")
    }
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

    let result = try await replayCaptureVideo(videoFileURL: videoFileURL, latestReadingFileURL: temporaryFileURL(), translationRequestSeconds: [0], startedAt: Date(timeIntervalSinceReferenceDate: 0), readingHistoryDirectoryURL: nil)

    #expect(result.translatedMessageTexts.isEmpty)
    guard case .error = result.diagnostics?.stopReason else {
        Issue.record("取り込みが失敗で止まった記録が無い: \(String(describing: result.diagnostics?.stopReason))")
        return
    }
}

/// 時計の時刻は、今より後の時刻を渡すとその時刻まで進むこと
@Test func captureVideoReplayClockAdvancesToLaterDate() {
    let clock = CaptureVideoReplayClock(now: Date(timeIntervalSinceReferenceDate: 5))

    clock.advance(date: Date(timeIntervalSinceReferenceDate: 7))

    #expect(clock.now == Date(timeIntervalSinceReferenceDate: 7))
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
/// Simulator でゆっくりスクロールした録画を、履歴を残す場所を渡して流すと、翻訳に渡した発言がすべて、どれかの読み取った時点に残ること
/// (時点を置き換える・持っておく扱いで、見返せない発言を作らないこと)。時点はどれも同じ取り込みの動画の位置を持ち、
/// 動画のファイルは再生できる長さで残ること。残った時点の数と動画の大きさを、残す量の見積もりのためにテストの出力に出す
@Test(.timeLimit(.minutes(5)))
func simulatorScrollCaptureVideoReplayKeepsEveryTranslatedMessageInReadingHistory() async throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let startedAt = Date(timeIntervalSinceReferenceDate: 0)
    let videoFileURL = try captureVideoSampleFileURL(fileName: "capture-video-sim-scroll-thread-english.mp4")
    let result = try await replayCaptureVideo(
        videoFileURL: videoFileURL,
        latestReadingFileURL: temporaryFileURL(),
        translationRequestSeconds: try await captureVideoReplayTranslationRequestSeconds(videoFileURL: videoFileURL),
        startedAt: startedAt,
        readingHistoryDirectoryURL: directoryURL
    )

    let readingMoments = loadReadingMoments(directoryURL: directoryURL, now: startedAt.addingTimeInterval(60 * 60))
    let keptTexts = Set(readingMoments.flatMap(\.messages).map { comparableClueText(text: $0.originalText) })
    let lostTexts = Set(result.translatedMessageTexts.flatMap { $0 }).filter { !keptTexts.contains(comparableClueText(text: $0)) }
    #expect(!result.translatedMessageTexts.isEmpty)
    #expect(lostTexts.isEmpty, "どの時点にも残っていない発言: \(lostTexts.sorted())")
    let captureRecording = try #require(loadCaptureRecordings(directoryURL: directoryURL, now: startedAt.addingTimeInterval(60 * 60)).first)
    #expect(readingMoments.allSatisfy { $0.recordingPosition?.captureRecordingID == captureRecording.id })
    #expect(readingMoments.allSatisfy { FileManager.default.fileExists(atPath: screenImageFileURL(readingMomentID: $0.id, directoryURL: directoryURL).path) })
    let captureRecordingVideoFileURL = captureRecordingFileURL(captureRecordingID: captureRecording.id, directoryURL: directoryURL)
    #expect(try await AVURLAsset(url: captureRecordingVideoFileURL).load(.duration).seconds > 0)
    print(
        "simulatorScrollReadingHistory: \(readingMoments.count) moments from \(result.translatedMessageTexts.count) translated readings, "
            + "video \(try #require(try FileManager.default.attributesOfItem(atPath: captureRecordingVideoFileURL.path)[.size] as? Int)) bytes"
    )
}
#endif
