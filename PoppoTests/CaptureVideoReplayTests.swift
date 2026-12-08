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
    /// 録った時に本体アプリが受け取ったキーボードの出入りの出来事。録画の中の時刻の順。キーボードを出し入れした録画 (KeyboardSignalReplayTests.swift が流す) だけに書く
    let keyboardEvents: [CaptureVideoSampleKeyboardEvent]?
    /// Poppo のキーボードが映っている最初の映像の時刻 (録画の先頭からの秒。映像を目で見て決めた)。
    /// キーボードが映った映像を読んでいないことを、合図の時刻と録画の時刻の合わせ方によらずに確かめるために書く。Poppo のキーボードが出始める前後の読み取りを確かめる録画だけに書く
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
/// simulator で Vision が固まった時に CI の制限時間まで待たないよう、5 分で打ち切る (録画は数十秒で、読むのは 2 秒ごとの映像だけのため)
@Test(.timeLimit(.minutes(5)))
func devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation() async throws {
    let result = try await replayCaptureVideo(
        videoFileURL: try captureVideoSampleFileURL(fileName: "capture-video-dev-chat-with-keyboard.mp4"), latestReadingFileURL: temporaryFileURL(), keyboardVisibilityEvents: [], startedAt: Date(timeIntervalSinceReferenceDate: 0), readingHistoryDirectoryURL: nil)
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

/// 開発用のチャットの画面の録画 (12 秒。キーボードの合図は控えていない) に、時刻を決めて作った合図を付けて流す。
/// 合図を録画の時刻で渡す流し方 (replayCaptureVideo の keyboardVisibilityEvents) を、録画の中身によらない時刻で確かめるために使う。
/// 録った時の本物の合図を付けた録画は KeyboardSignalReplayTests.swift が流す
private func replayedDevChatVideo(
    keyboardVisibilityEvents: [(seconds: Double, keyboardVisibilityEvent: KeyboardVisibilityEvent)]
) async throws -> CaptureVideoReplayResult {
    try await replayCaptureVideo(
        videoFileURL: try captureVideoSampleFileURL(fileName: "capture-video-dev-chat-with-keyboard.mp4"),
        latestReadingFileURL: temporaryFileURL(),
        keyboardVisibilityEvents: keyboardVisibilityEvents,
        startedAt: Date(timeIntervalSinceReferenceDate: 0),
        readingHistoryDirectoryURL: nil
    )
}

/// 録画の最初から最後まで、出た合図と 2 秒ごとの出ている合図を付けて流すと、映像を 1 枚も読まないこと。
/// 録画の終わりでキーボードが出ている時に、見送った最後の映像を読まずに終えることも確かめる (最後の映像より後の合図も渡す)
/// 5 分で打ち切る: devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation と同じ録画を流すため、同じ時間にする
@Test(.timeLimit(.minutes(5)))
func captureVideoReplayReadsNothingWhileKeyboardShownSignalsKeepArriving() async throws {
    let result = try await replayedDevChatVideo(
        keyboardVisibilityEvents: [(seconds: 0, keyboardVisibilityEvent: KeyboardVisibilityEvent.appeared)]
            + stride(from: 2.0, through: 12.0, by: keyboardShownSignalInterval).map { (seconds: $0, keyboardVisibilityEvent: KeyboardVisibilityEvent.shown) }
    )

    #expect(result.readingFrameSeconds.isEmpty)
    #expect(result.translatedMessageTexts.isEmpty)
    #expect(result.diagnostics?.stopReason == nil)
    #expect((result.diagnostics?.receivedFrameCount ?? 0) > 0)
}

/// 出た・出ている合図の後に引っ込んだ合図 (5 秒) を付けて流すと、引っ込んだ合図より後の映像だけを読むこと。
/// 引っ込んだ合図のすぐ後の映像 (映像は 0.2 秒ごと) から読み始めることも確かめる。
/// 合図は時刻の順に並べずに渡す (引っ込んだ合図を先頭に置く)。渡した順ではなく録画の中の時刻の順に controller に渡ることを確かめるため
/// (渡した順のまま渡ると、引っ込んだ合図の後に出た・出ている合図が届き、4 秒の出ている合図から止める時間が終わる 10 秒まで読まない)
/// 5 分で打ち切る: devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation と同じ録画を流すため、同じ時間にする
@Test(.timeLimit(.minutes(5)))
func captureVideoReplayReadsOnlyFramesAfterKeyboardDisappearedSignal() async throws {
    let result = try await replayedDevChatVideo(keyboardVisibilityEvents: [(5, .disappeared), (0, .appeared), (2, .shown), (4, .shown)])

    #expect(result.readingFrameSeconds.allSatisfy { $0 >= 5 }, "\(result.readingFrameSeconds)")
    // 5.2: 引っ込んだ合図 (5 秒) の後の最初の映像。映像は 0.2 秒ごと (ffprobe で確かめた録画の映像の間隔は 0.197 秒)
    #expect(try #require(result.readingFrameSeconds.first) <= 5.2, "\(result.readingFrameSeconds)")
    #expect(result.diagnostics?.stopReason == nil)
}

/// 出た合図 (0 秒) と出ている合図 (2 秒) の後、合図が途絶えると、最後の合図から keyboardShownSignalTimeout 秒経つまで読まず、経った後に読み始めること
/// 5 分で打ち切る: devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation と同じ録画を流すため、同じ時間にする
@Test(.timeLimit(.minutes(5)))
func captureVideoReplayResumesReadingAfterKeyboardShownSignalsStop() async throws {
    let result = try await replayedDevChatVideo(keyboardVisibilityEvents: [(0, .appeared), (2, .shown)])

    // 0.2: 止める時間が終わった時に読むのは、持っていた最後の映像か、その時に届いた映像で、持っていた映像は 1 枚分 (0.2 秒) 前のことがあるため
    #expect(result.readingFrameSeconds.allSatisfy { $0 >= 2 + keyboardShownSignalTimeout - 0.2 }, "\(result.readingFrameSeconds)")
    #expect(try #require(result.readingFrameSeconds.first) <= 2 + keyboardShownSignalTimeout + 0.2, "\(result.readingFrameSeconds)")
    #expect(result.diagnostics?.stopReason == nil)
}

/// 録画の途中 (10 秒) で出た合図を付けて流すと、その前の映像は読み、出た合図より後の映像は、録画の終わりで見送ったものも含めて読まないこと
/// 5 分で打ち切る: devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation と同じ録画を流すため、同じ時間にする
@Test(.timeLimit(.minutes(5)))
func captureVideoReplayDoesNotReadSkippedFrameWhenVideoEndsWithKeyboardShown() async throws {
    let result = try await replayedDevChatVideo(keyboardVisibilityEvents: [(10, .appeared)])

    #expect(!result.readingFrameSeconds.isEmpty)
    #expect(result.readingFrameSeconds.allSatisfy { $0 < 10 }, "\(result.readingFrameSeconds)")
    #expect(result.diagnostics?.stopReason == nil)
}

/// 見送った映像を読める時刻 (前の読み取りから画像にする間隔が空いた時刻) の後、次の映像が届く前に出た合図が届く録画では、
/// 見送った映像を、合図より前に読むこと (実際の取り込みでは、その読み取りは合図が届く前に始まる。合図を先に controller に渡すと読まない)。
/// 標準のキーボードを出し入れした録画を使う: 画面が変わらない間は映像が無く、10.20 秒の映像の次が 10.78 秒で、合図 (10.5 秒) をその間に置ける。
/// 合図なしで流すと 8.28 秒の次に読むのは 10.78 秒の映像 (CI の実測: https://github.com/bannzai/poppo/actions/runs/47798172904 ) で、
/// 8.28 秒から画像にする間隔 (2 秒) が空く 10.28 秒には、10.20 秒の映像を見送って持っている
/// 5 分で打ち切る: devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation と同じ長さの録画を流すため、同じ時間にする
@Test(.timeLimit(.minutes(5)))
func captureVideoReplayReadsSkippedFrameBeforeKeyboardSignalThatArrivesAfterReadingInterval() async throws {
    let result = try await replayCaptureVideo(
        videoFileURL: try captureVideoSampleFileURL(fileName: "capture-video-keyboard-standard.mp4"),
        latestReadingFileURL: temporaryFileURL(),
        keyboardVisibilityEvents: [(10.5, .appeared)],
        startedAt: Date(timeIntervalSinceReferenceDate: 0),
        readingHistoryDirectoryURL: nil
    )

    // 10.2: 合図の前に最後に届いた映像の時刻 (ffprobe で確かめた 10.2045 秒)
    #expect(try #require(result.readingFrameSeconds.last) >= 10.2, "\(result.readingFrameSeconds)")
    #expect(result.readingFrameSeconds.allSatisfy { $0 < 10.5 }, "\(result.readingFrameSeconds)")
}

/// 出た合図 (0 秒) と出ている合図 (2 秒) の後に合図が途絶えた録画では、流し終えた時に、見送っていた最後の映像を読むこと (止める時間が終わっているため)。
/// 同じ合図に、最後の映像 (12.42 秒) より後の出ている合図 (13 秒) を足すと、最後の映像だけを読まなくなること (最後の映像より後の合図も controller に渡し、録画の終わりでキーボードが出ている時は見送った映像を読まない)。
/// 標準のキーボードを出し入れした録画を使う: 最後の映像でキーボードが引っ込み切り、前に読んだ画面から変わるため、最後の映像を読んだかが読み取りの記録で分かる
/// (録った時に Poppo のキーボードの合図は届いておらず、合図はこのテストが時刻を決めて作る)
/// 5 分で打ち切る: devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation と同じ長さの録画を 2 回流すため、同じ時間にする
@Test(.timeLimit(.minutes(5)))
func captureVideoReplayDeliversKeyboardSignalAfterLastFrameAndSkipsLastFrameOnlyWhileKeyboardIsShown() async throws {
    let videoFileURL = try captureVideoSampleFileURL(fileName: "capture-video-keyboard-standard.mp4")
    let readingFrameSecondsWithExpiredSignal = try await replayCaptureVideo(
        videoFileURL: videoFileURL,
        latestReadingFileURL: temporaryFileURL(),
        keyboardVisibilityEvents: [(0, .appeared), (2, .shown)],
        startedAt: Date(timeIntervalSinceReferenceDate: 0),
        readingHistoryDirectoryURL: nil
    ).readingFrameSeconds
    let readingFrameSecondsWithSignalAfterLastFrame = try await replayCaptureVideo(
        videoFileURL: videoFileURL,
        latestReadingFileURL: temporaryFileURL(),
        keyboardVisibilityEvents: [(0, .appeared), (2, .shown), (13, .shown)],
        startedAt: Date(timeIntervalSinceReferenceDate: 0),
        readingHistoryDirectoryURL: nil
    ).readingFrameSeconds

    // 12.4: 録画の最後の映像の時刻 (12.419 秒。合図なしで流した CI の実測で、最後に読んだ映像の時刻)
    #expect(try #require(readingFrameSecondsWithExpiredSignal.last) >= 12.4, "\(readingFrameSecondsWithExpiredSignal)")
    #expect(
        readingFrameSecondsWithSignalAfterLastFrame == Array(readingFrameSecondsWithExpiredSignal.dropLast()),
        "\(readingFrameSecondsWithSignalAfterLastFrame) / \(readingFrameSecondsWithExpiredSignal)"
    )
}

/// 見本のチャットの動画 (2 つのチャットの画面を 1 秒ずつ映す) を流すと、2 つの画面をそれぞれ 1 回ずつ読み、その画面の発言の本文が翻訳に渡されること。
/// 後の画面の映像は、前の画面を画像にしてから 2 秒経つ前に届くため見送られ、動画の終わりで読まれる (見送った映像を読む流れを通す)
/// 1 分で打ち切る: CI の simulator で 2〜4 秒で終わる (CI の実測: run ID 46374307151) ため、Vision が固まった時に CI の制限時間まで待たないよう、十分な余裕を残して打ち切る
@Test(.timeLimit(.minutes(1)))
func sampleChatVideoReplayReadsEachScreenOnce() async throws {
    // 拡張子 mp4: json の拡張子 (temporaryFileURL) の動画は、AVURLAsset で読むと「AVFoundationErrorDomain -11828: Cannot Open」になったため (CI の実測: https://github.com/bannzai/poppo/actions/runs/46363751622 )
    let videoFileURL = FileManager.default.temporaryDirectory.appending(path: "capture-video-replay-\(UUID().uuidString).mp4")
    try await writeDebugSampleChatVideo(fileURL: videoFileURL)

    let result = try await replayCaptureVideo(videoFileURL: videoFileURL, latestReadingFileURL: temporaryFileURL(), keyboardVisibilityEvents: [], startedAt: Date(timeIntervalSinceReferenceDate: 0), readingHistoryDirectoryURL: nil)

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
    source.afterFrame = { source.stop() }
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

    let result = try await replayCaptureVideo(videoFileURL: videoFileURL, latestReadingFileURL: temporaryFileURL(), keyboardVisibilityEvents: [], startedAt: Date(timeIntervalSinceReferenceDate: 0), readingHistoryDirectoryURL: nil)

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
/// Simulator でゆっくりスクロールした録画を、履歴を残す場所を渡して流すと、翻訳に渡した発言がすべて、どれかの読み取った時点に残ること
/// (時点を置き換える・持っておく扱いで、見返せない発言を作らないこと)。時点はどれも同じ取り込みの動画の位置を持ち、
/// 動画のファイルは再生できる長さで残ること。残った時点の数と動画の大きさを、残す量の見積もりのためにテストの出力に出す
@Test(.timeLimit(.minutes(5)))
func simulatorScrollCaptureVideoReplayKeepsEveryTranslatedMessageInReadingHistory() async throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let startedAt = Date(timeIntervalSinceReferenceDate: 0)
    let result = try await replayCaptureVideo(
        videoFileURL: try captureVideoSampleFileURL(fileName: "capture-video-sim-scroll-thread-english.mp4"),
        latestReadingFileURL: temporaryFileURL(),
        keyboardVisibilityEvents: [],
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
    let videoFileURL = captureRecordingFileURL(captureRecordingID: captureRecording.id, directoryURL: directoryURL)
    #expect(try await AVURLAsset(url: videoFileURL).load(.duration).seconds > 0)
    print(
        "simulatorScrollReadingHistory: \(readingMoments.count) moments from \(result.translatedMessageTexts.count) translated readings, "
            + "video \(try #require(try FileManager.default.attributesOfItem(atPath: videoFileURL.path)[.size] as? Int)) bytes"
    )
}
#endif
