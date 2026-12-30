#if DEBUG
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// 録画を流す間の時計。動画の中の時刻で進み、取り込みの controller に今の時刻として渡す。
/// controller が動画に書く間隔 (前に書いてから 2 秒) と読み取った時点の時刻を、実時間ではなく録画の中の時刻で決めるため
final class CaptureVideoReplayClock {
    /// 今の時刻。最後に渡した映像の時刻
    private(set) var now: Date

    // 録画を流し始める時刻を渡して作るため。class は memberwise initializer が作られない
    init(now: Date) {
        self.now = now
    }

    /// 時刻を date まで進める。date が今の時刻より前の時は時刻を戻さない
    func advance(date: Date) {
        now = max(now, date)
    }
}

/// 録画した動画のファイルを、画面の取り込みの代わりに、映像として 1 枚ずつ渡す取り込みの実体。
/// simulator では画面の取り込み (ScreenCaptureKit) が始まらないため、取り込みの後段 (動画への書き込み・キーボードの判定・発言の抜き出し・翻訳) を、
/// 録画で通して確かめるために使う。映像の時刻は、録画の始まりからの時刻を clock の時刻に足したものにする
final class VideoFileScreenCaptureSource: ScreenCaptureSource {
    /// 出来事を渡して呼ぶ処理
    var onEvent: ((ScreenCaptureEvent) -> Void)?
    /// 映像を 1 枚渡すたびに呼ぶ処理
    var onFrameImage: ((_ receivedAt: Date, _ makeImage: @escaping () throws -> CGImage) -> Void)?
    /// 映像を 1 枚渡す前に、その映像の時刻を渡して呼ぶ処理。時計はまだその映像の時刻まで進めていない。
    /// 録画の中で、その映像より前に起きた出来事 (キーボードの「返信を書く」の頼み) を先に渡すのに使う。start() を呼ぶ前に設定する
    var beforeFrame: ((_ receivedAt: Date) async -> Void)?
    /// 最後の映像を渡した後に呼ぶ処理。動画を読めなかった時と、途中で止めた時は呼ばない。start() を呼ぶ前に設定する
    var afterLastFrame: (() async -> Void)?
    /// 流している途中の処理。始めていない時は nil。流し終えたことを知るのに待つ
    private(set) var replayTask: Task<Void, Never>?
    /// 最後に画像にした映像の時刻。まだ画像にしていない時は nil。
    /// controller は持っておいた映像を後で (翻訳を頼まれた時に) 画像にするため、画像にした時の時計の時刻が、その映像の時刻とは限らないため控える
    private(set) var lastImageFrameDate: Date?

    /// 流す動画のファイルの場所
    private let videoFileURL: URL
    /// 録画を流す間の時計。映像を渡すたびに、その映像の時刻まで進める
    private let clock: CaptureVideoReplayClock

    // 流す動画と時計を渡して作るため。class は memberwise initializer が作られない
    init(videoFileURL: URL, clock: CaptureVideoReplayClock) {
        self.videoFileURL = videoFileURL
        self.clock = clock
    }

    /// 映像の受け取りが始まったことを知らせ、動画の映像を先頭から順に渡し始める。流している途中と流し終えた後に呼んでも何もしない
    func start() {
        guard replayTask == nil else {
            return
        }
        onEvent?(.started)
        replayTask = Task {
            await replay()
        }
    }

    /// 流すのを止め、止まったことを知らせる。始めていない時は何もしない
    func stop() {
        guard let replayTask else {
            return
        }
        replayTask.cancel()
        onEvent?(.stoppedByApp)
    }

    /// 動画の映像を先頭から順に、時計をその映像の時刻まで進めてから渡す。渡し終えたら afterLastFrame を呼ぶ。
    /// 動画を読めなかった時は failed を知らせる
    private func replay() async {
        do {
            let asset = AVURLAsset(url: videoFileURL)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(
                track: track,
                // BGRA: 取り込みの実体 (SystemScreenCaptureSource) が受け取る映像と同じ形式にし、画像にする処理 (makeCGImage) をそのまま使うため
                outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            )
            reader.add(output)
            guard reader.startReading() else {
                throw reader.error ?? CocoaError(.fileReadUnknown)
            }
            let startedAt = clock.now
            while !Task.isCancelled, let sampleBuffer = output.copyNextSampleBuffer() {
                guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                    continue
                }
                let receivedAt = startedAt.addingTimeInterval(CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds)
                await beforeFrame?(receivedAt)
                clock.advance(date: receivedAt)
                onEvent?(.frameReceived(receivedAt))
                onFrameImage?(receivedAt) { [weak self] in
                    self?.lastImageFrameDate = receivedAt
                    return try makeCGImage(pixelBuffer: pixelBuffer)
                }
            }
            if reader.status == .failed {
                throw reader.error ?? CocoaError(.fileReadUnknown)
            }
            if !Task.isCancelled {
                await afterLastFrame?()
            }
        } catch {
            onEvent?(.failed(screenCaptureFailureDescription(error: error)))
        }
    }
}

/// 録画を流している間に変わる値を控える入れ物。偽物の翻訳と返信案に渡された値と、録画と一緒に渡す翻訳の頼みの進み具合
private final class CaptureVideoReplayRecorder {
    /// 発言の翻訳として渡された原文の配列。渡された順
    var translatedMessageTexts: [[String]] = []
    /// 発言の翻訳に原文を渡した読み取りの、読んだ映像の時刻 (録画の先頭からの秒)。translatedMessageTexts と同じ順
    var translatedFrameSeconds: [Double] = []
    /// 発言の訳文がそろった読み取りごとの、画面から抜き出したすべての発言 (前に訳して翻訳に渡らなかった発言も入る)。読んだ順
    var translatedReadingMessages: [[ExtractedMessage]] = []
    /// translatedReadingMessages のそれぞれを読んだ映像の時刻 (録画の先頭からの秒)。translatedReadingMessages と同じ順
    var translatedReadingFrameSeconds: [Double] = []
    /// 文字を読んだ映像の時刻 (録画の先頭からの秒)。読んだ順
    var readingFrameSeconds: [Double] = []
    /// 偽物の返信案が返した返信の文。この後の翻訳は返信案の意味を作る翻訳で、発言の翻訳として控えない。返信案を返していない時は nil
    var replyTextsWaitingForMeanings: [String]?
    /// 録画と一緒に渡す翻訳の頼みのうち、controller に渡し終えた数 (録画の中の時刻の順に数える)
    var deliveredTranslationRequestCount = 0
}

/// 録画を流した結果
struct CaptureVideoReplayResult {
    /// 発言の翻訳として翻訳に渡された原文の配列。渡された順で、1 つの配列が 1 回の画面の読み取りの発言のうち、前に訳していなかったもの
    let translatedMessageTexts: [[String]]
    /// translatedMessageTexts のそれぞれを読んだ映像の時刻 (録画の先頭からの秒)。translatedMessageTexts と同じ順
    let translatedFrameSeconds: [Double]
    /// 発言の訳文がそろった (キーボードに出る読み取り結果を作った) 読み取りごとの、画面から抜き出したすべての発言。読んだ順。
    /// 前に訳した発言を訳し直さない (translatedMessageTexts に入らない) 読み取りでも、画面の発言のすべてが入る
    let translatedReadingMessages: [[ExtractedMessage]]
    /// translatedReadingMessages のそれぞれを読んだ映像の時刻 (録画の先頭からの秒)。translatedReadingMessages と同じ順
    let translatedReadingFrameSeconds: [Double]
    /// 文字を読んだすべての映像の時刻 (録画の先頭からの秒)。読んだ順。翻訳へ進まなかった読み取り (発言が無い) も入る
    let readingFrameSeconds: [Double]
    /// 流し終えた時の診断の記録 (各段の成功と失敗の数)
    let diagnostics: ScreenCaptureDiagnostics?
    /// 流し終えた時に保存されていた読み取り結果。保存されていなかった時は nil
    let latestReading: LatestReading?
}

/// 録画 (videoFileURL) を、取り込みの代わりに取り込みの controller (ScreenCaptureController) へ流し、翻訳に渡された原文を返す。
/// 文字の読み取りは本物の Vision を使う。翻訳と返信案は偽物で、開発用のチャットの画面の正解の訳 (debugChatScreenTranslatedText) と返信案を返す。
/// 読み取り結果は latestReadingFileURL に置く。流し始める前に、開発用のチャットの画面の読み取り結果 (録画の時にキーボードに出していたもの) を置き、
/// 流し終えて結果を取った後に controller が消す。キーボードが読む場所 (App Group) は渡さない (キーボードの表示を書き換えないため)。
/// translationRequestSeconds は、キーボードの「返信を書く」を押したことにする時刻 (録画の先頭からの秒)。録画の中の時刻の順に、その時刻より後の映像を渡す前に
/// controller に頼み、その時までに渡した最後の映像の読み取りが終わるまで待つ (最後の映像より後の頼みは、最後の映像の後に頼む)。
/// 頼まれない映像は読まれない (翻訳のためには頼まれた時だけ画面を読み、この流し方は画面を残す場所を渡さないため、残す時の読み取りも行われない)。
/// startedAt は録画の先頭を取り込んだことにする時刻 (動画に書く間隔には録画の中の時刻の差だけが効く)。
/// readingHistoryDirectoryURL は、流した取り込みの読み取った時点と動画を残す場所 (nil なら残さない)。
/// 残す時は、読み取った時点の時刻が startedAt からの時刻になるため、一覧に出すには今の時刻を渡す (14 日より前の時刻は消される)
func replayCaptureVideo(
    videoFileURL: URL,
    latestReadingFileURL: URL,
    translationRequestSeconds: [Double],
    startedAt: Date,
    readingHistoryDirectoryURL: URL?
) async throws -> CaptureVideoReplayResult {
    let clock = CaptureVideoReplayClock(now: startedAt)
    let recorder = CaptureVideoReplayRecorder()
    let source = VideoFileScreenCaptureSource(videoFileURL: videoFileURL, clock: clock)
    let controller = ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: latestReadingFileURL,
        keyboardCaptureStatusFileURL: nil,
        keyboardChatsFileURL: nil,
        keyboardScreensDirectoryURL: nil,
        captureScreensDirectoryURL: nil,
        waitForScreenSampleInterval: {},
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: readingHistoryDirectoryURL,
        now: { clock.now },
        recognizeTextLines: { image in
            // controller は映像を画像にしてすぐに文字を読むため、最後に画像にした映像が読んでいる映像。
            // 画像にした映像が無いのに文字を読むことは今の controller では無い。もし起きた時は、時計 (最後に渡した映像の時刻) を読んだ映像の時刻の見当にする
            recorder.readingFrameSeconds.append((source.lastImageFrameDate ?? clock.now).timeIntervalSince(startedAt))
            return try await recognizeTextLines(image: image)
        },
        translateTexts: { texts, _ in
            guard texts != recorder.replyTextsWaitingForMeanings else {
                recorder.replyTextsWaitingForMeanings = nil
                // 正解の返信案に無い文は、偽物の返信案 (generateReplyTexts) が正解の返信案だけを返すため来ない。来た時も、発言の翻訳として数えず読み取りを続けるため、原文をそのまま意味として返す
                return texts.map { replyText in debugChatScreenReplySuggestions.first { $0.text == replyText }?.meaning ?? replyText }
            }
            recorder.translatedMessageTexts.append(texts)
            // 翻訳は、その読み取りで文字を読んだすぐ後に呼ばれるため、最後に文字を読んだ映像の時刻がこの原文の映像の時刻。
            // 文字を読む前に翻訳が呼ばれることは今の controller では無い。もし起きた時は、時計 (最後に渡した映像の時刻) を見当にする
            recorder.translatedFrameSeconds.append(recorder.readingFrameSeconds.last ?? clock.now.timeIntervalSince(startedAt))
            return texts.map { debugChatScreenTranslatedText(originalText: $0) }
        },
        selectedReplyModel: { .onDevice },
        canGenerateReplies: { _ in true },
        // 返信案は、発言の訳文がそろった後に、画面のすべての発言を受けて作られるため、ここで読み取りごとの発言を控える
        generateReplyTexts: { messages, _, _, _ in
            recorder.translatedReadingMessages.append(messages)
            recorder.translatedReadingFrameSeconds.append(recorder.readingFrameSeconds.last ?? clock.now.timeIntervalSince(startedAt))
            recorder.replyTextsWaitingForMeanings = debugChatScreenReplySuggestions.map(\.text)
            return debugChatScreenReplySuggestions.map(\.text)
        },
        // 翻訳に渡す原文を偽物の Translation (translateTexts) で集めるため、翻訳を作る方法は Translation にする
        selectedTranslationMethod: { .translationFramework },
        selectedTargetLanguage: { Locale.Language(identifier: "ja") },
        // 返信案は偽物 (generateReplyTexts) が関係に関わらず正解の返信案を返すため、関係は使わない
        selectedChatPartnerRelationship: { nil },
        generateTranslationsAndReplies: { _, _, _, _, _ in throw CocoaError(.featureUnsupported) },
        // 文字の読み取りから翻訳に渡す原文を確かめるため、画像をモデルに直接渡す方法は使わない
        selectedChatReadingMethod: { .textRecognition },
        // false: この経路は画面を残す場所を渡さず、キーボードに並べる画面を残さないため、先に作る画面が無い
        prefetchesScreenTranslationOverlays: { false },
        recognizeCutOffMessageEdges: { await recognizeCutOffMessageEdges(image: $0, keyboardTopEdge: $1) },
        readChatFromImage: { _, _, _, _, _ in throw CocoaError(.featureUnsupported) }
    )
    /// 今の controller と控えから、録画を流した結果を作って返す
    func replayResult() -> CaptureVideoReplayResult {
        CaptureVideoReplayResult(
            translatedMessageTexts: recorder.translatedMessageTexts,
            translatedFrameSeconds: recorder.translatedFrameSeconds,
            translatedReadingMessages: recorder.translatedReadingMessages,
            translatedReadingFrameSeconds: recorder.translatedReadingFrameSeconds,
            readingFrameSeconds: recorder.readingFrameSeconds,
            diagnostics: controller.diagnostics,
            latestReading: loadLatestReading(fileURL: latestReadingFileURL)
        )
    }
    let sortedTranslationRequestSeconds = translationRequestSeconds.sorted()
    /// まだ頼んでいない翻訳の頼みのうち、録画の中の時刻が date より前のもの (date が nil の時は残りすべて) を、時計をその時刻まで進めてから controller に頼み、
    /// 頼みごとに読み取りが終わるまで待つ
    func deliverTranslationRequests(date: Date?) async {
        while recorder.deliveredTranslationRequestCount < sortedTranslationRequestSeconds.count,
            case let seconds = sortedTranslationRequestSeconds[recorder.deliveredTranslationRequestCount],
            date.map({ startedAt.addingTimeInterval(seconds) < $0 }) ?? true
        {
            recorder.deliveredTranslationRequestCount += 1
            clock.advance(date: startedAt.addingTimeInterval(seconds))
            controller.handleTranslationRequest(
                requestNumber: UInt64(recorder.deliveredTranslationRequestCount),
                chatSelectionState: chatSelectionState(chatID: nil),
                screenSelectionState: keyboardScreenSelectionState(screens: [], selectedNumbers: [])
            )
            while let readingTask = controller.readingTask {
                await readingTask.value
            }
        }
    }
    source.beforeFrame = { await deliverTranslationRequests(date: $0) }
    source.afterLastFrame = { await deliverTranslationRequests(date: nil) }
    defer {
        // source は controller が持ち、渡した処理は controller を持つため、流し終えたら外して、互いに持ち合ったまま残らないようにする
        source.beforeFrame = nil
        source.afterLastFrame = nil
    }
    // controller は作った時に読み取り結果を消すため、作った後に置く
    try save(latestReading: debugChatScreenLatestReading(capturedAt: clock.now), fileURL: latestReadingFileURL)
    controller.start()
    await source.replayTask?.value
    // 止めると controller が読み取り結果を消すため、結果を取った後に止める
    let result = replayResult()
    controller.stop()
    // 止めた時に閉じ始めた動画を、閉じ終えるまで待つ (流し終えた後に動画のファイルを読めるようにするため)
    await controller.captureVideoFinishTask?.value
    return result
}

/// 録画 (videoFileURL) を流す時に、キーボードの「返信を書く」を押したことにする時刻 (録画の先頭からの秒) を返す。
/// 録画の先頭から captureVideoReplayTranslationRequestInterval 秒ごとと、録画の終わり。
/// 録画のどの画面も読まれるようにして、読み取り (キーボードの部分を除く処理・発言の抜き出し) を録画の全体で確かめるため
func captureVideoReplayTranslationRequestSeconds(videoFileURL: URL) async throws -> [Double] {
    let duration = try await AVURLAsset(url: videoFileURL).load(.duration).seconds
    return Array(Set(Array(stride(from: 0, through: duration, by: captureVideoReplayTranslationRequestInterval)) + [duration])).sorted()
}

/// 録画を流す時に、キーボードの「返信を書く」を押したことにする間隔 (秒)。
/// 2 秒: 取り込みが画面を自動で読んでいた時の読む間隔と同じにし、録画の見本の確かめ方 (どの画面が読まれるか) を変えないため
let captureVideoReplayTranslationRequestInterval: TimeInterval = 2

/// 読み取った発言の原文 (originalText) に当たる、開発用のチャットの画面の正解の訳を返す。
/// 文字の読み取りは行の折り返しや空白を変えることがあるため、空白と改行を除いた形で、正解の発言の文を含む原文をその発言とみなす。
/// どの正解の発言も含まない原文 (入力欄の文字や、キーボードの文を読んだもの) は、正解のデータに無いことが分かる印を付けて返す
nonisolated func debugChatScreenTranslatedText(originalText: String) -> String {
    debugChatScreenMessages.first { textWithoutWhitespaces(text: originalText).contains(textWithoutWhitespaces(text: $0.text)) }?.translatedText
        ?? "(正解に無い発言) \(originalText)"
}

/// 文から空白と改行を取り除いて返す。文字の読み取りの折り返しと空白の揺れをそろえて比べるために使う
private nonisolated func textWithoutWhitespaces(text: String) -> String {
    text.filter { !$0.isWhitespace }
}

/// 録画を流した結果を、画面の正解と比べた結果
nonisolated struct CaptureVideoReplayComparison: Equatable {
    /// 正解の発言の文のうち、翻訳に渡されたどの原文にも入っていなかったもの。正解の順
    let missingMessageTexts: [String]
    /// 翻訳に渡された原文の行のうち、キーボードに出ていた文 (訳文・返信案の文・返信案の意味) の一部だったもの。渡された順
    let keyboardTextLines: [String]
}

/// 翻訳に渡された原文 (translatedMessageTexts) を、画面の正解の発言 (messages) と、キーボードに出ていた読み取り結果 (keyboardReading) と比べる。
/// 発言は、空白と改行を除いた形で、正解の文を含む原文があれば入っていたとみなす。
/// キーボードの文は、原文を行に分け、正解の発言の一部でない行が、キーボードの文の一部になっていれば、キーボードの文が渡されたとみなす。
/// 行の全体がそうでない時は、行を空白で区切った部分ごとに同じように見る
nonisolated func compareCaptureVideoReplay(
    translatedMessageTexts: [[String]],
    messages: [DebugChatScreenMessage],
    keyboardReading: LatestReading
) -> CaptureVideoReplayComparison {
    let originalTexts = translatedMessageTexts.flatMap { $0 }
    let chatTexts = messages.map { textWithoutWhitespaces(text: $0.text) }
    let keyboardTexts = (keyboardReading.messages.map(\.translatedText) + keyboardReading.replySuggestions.flatMap { [$0.text, $0.meaning] })
        .map { textWithoutWhitespaces(text: $0) }
    return CaptureVideoReplayComparison(
        missingMessageTexts: messages.map(\.text).filter { messageText in
            !originalTexts.contains { textWithoutWhitespaces(text: $0).contains(textWithoutWhitespaces(text: messageText)) }
        },
        keyboardTextLines: originalTexts.flatMap { $0.split(separator: "\n").map(String.init) }.flatMap { line in
            // 行の全体がキーボードの文でない時も、空白で区切った部分を見る。文字の読み取りは同じ高さの行を空白でつなぐ (linesJoinedInSameRow) ため、
            // 発言とキーボードの文が 1 つの行につながることがある
            isKeyboardText(text: line, chatTexts: chatTexts, keyboardTexts: keyboardTexts)
                ? [line] : line.split(separator: " ").map(String.init).filter { isKeyboardText(text: $0, chatTexts: chatTexts, keyboardTexts: keyboardTexts) }
        }
    )
}

/// text (原文の行か、その一部) が、キーボードの文 (keyboardTexts) の一部で、正解の発言 (chatTexts) の一部でないかを返す。
/// chatTexts と keyboardTexts は空白と改行を除いた形で渡す
private nonisolated func isKeyboardText(text: String, chatTexts: [String], keyboardTexts: [String]) -> Bool {
    // 4 文字: キーボードの判定 (showsLatestReading) と同じく、短い文字がたまたま文の一部に一致したものを数えないため
    textWithoutWhitespaces(text: text).count >= 4
        && !chatTexts.contains { $0.contains(textWithoutWhitespaces(text: text)) }
        && keyboardTexts.contains { $0.contains(textWithoutWhitespaces(text: text)) }
}

/// 写真で選んだ動画を、アプリの一時フォルダに写したファイルとして受け取るための型
nonisolated struct CaptureVideoFile: Transferable {
    /// 写したファイルの場所
    let fileURL: URL

    /// 動画のファイルを一時フォルダの決まった場所に写して受け取る。前に写したファイルは置き換える
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { receivedFile in
            let fileURL = FileManager.default.temporaryDirectory.appending(path: "capture-video-replay.\(receivedFile.file.pathExtension)")
            // 前に写したファイルが無い時は消せずに失敗するが、無ければ消す必要も無いため、失敗を無視する
            try? FileManager.default.removeItem(at: fileURL)
            try FileManager.default.copyItem(at: receivedFile.file, to: fileURL)
            return CaptureVideoFile(fileURL: fileURL)
        }
    }
}

/// 開発者メニューの、録画を取り込みの代わりに流す画面。写真から選んだ動画を replayCaptureVideo で流し、
/// 翻訳に渡された原文と、開発用のチャットの画面の正解と比べた結果を出す
struct DebugCaptureVideoReplayView: View {
    /// 写真で選んだ動画。選ぶたびに流し直し、流し始めたら nil に戻す
    @State private var selectedVideo: PhotosPickerItem?
    /// 流している間は true
    @State private var isReplaying = false
    /// 直前に流した結果と、正解と比べた結果。まだ流していない時と、流せなかった時は nil
    @State private var replayed: (result: CaptureVideoReplayResult, comparison: CaptureVideoReplayComparison)?
    /// 直前に流せなかった時のエラーの説明。流せた時と、まだ流していない時は nil
    @State private var replayError: String?

    var body: some View {
        List {
            Section {
                PhotosPicker(selection: $selectedVideo, matching: .videos) {
                    Text(verbatim: "写真から録画を選んで流す")
                }
                .disabled(isReplaying)
                .accessibilityIdentifier("debug_pick_capture_video")
                if isReplaying {
                    ProgressView()
                        .accessibilityIdentifier("debug_capture_video_replaying")
                }
                if let replayError {
                    Text(verbatim: replayError)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("debug_capture_video_replay_error")
                }
            } footer: {
                Text(verbatim: "開発用のチャットの画面を録画した動画を選ぶ。ほかの動画を選ぶと、正解の発言はすべて「入っていない」になる")
            }
            if let replayed {
                Section {
                    LabeledContent {
                        Text(verbatim: "\(debugChatScreenMessages.count - replayed.comparison.missingMessageTexts.count) / \(debugChatScreenMessages.count)")
                    } label: {
                        Text(verbatim: "翻訳に渡された正解の発言")
                    }
                    .accessibilityIdentifier("debug_capture_video_included_message_count")
                    ForEach(Array(replayed.comparison.missingMessageTexts.enumerated()), id: \.offset) { _, missingMessageText in
                        Text(verbatim: "入っていない: \(missingMessageText)")
                    }
                    LabeledContent {
                        Text(verbatim: "\(replayed.comparison.keyboardTextLines.count) 行")
                    } label: {
                        Text(verbatim: "翻訳に渡されたキーボードの文")
                    }
                    .accessibilityIdentifier("debug_capture_video_keyboard_text_line_count")
                    ForEach(Array(replayed.comparison.keyboardTextLines.enumerated()), id: \.offset) { _, keyboardTextLine in
                        Text(verbatim: "キーボードの文: \(keyboardTextLine)")
                    }
                } header: {
                    Text(verbatim: "正解と比べた結果")
                }
                Section {
                    ForEach(Array(replayed.result.translatedMessageTexts.enumerated()), id: \.offset) { index, texts in
                        Text(verbatim: "\(index + 1) 回目: \(texts.joined(separator: " / "))")
                    }
                } header: {
                    Text(verbatim: "翻訳に渡された原文 (\(replayed.result.translatedMessageTexts.count) 回)")
                }
                if let diagnostics = replayed.result.diagnostics {
                    Section {
                        DebugScreenCaptureDiagnosticsRows(diagnostics: diagnostics)
                    } header: {
                        Text(verbatim: "流した間の診断の記録")
                    }
                }
            }
        }
        .navigationTitle(Text(verbatim: "録画を流す"))
        .onChange(of: selectedVideo) {
            guard let video = selectedVideo else {
                return
            }
            // 同じ動画をもう一度選んだ時も onChange が動くよう、選んだ動画を戻す (同じ動画を選び直しても値が変わらないため)
            selectedVideo = nil
            Task {
                await replay(video: video)
            }
        }
    }

    /// 選んだ動画 (video) を一時フォルダに写して流し、結果を replayed に入れる。流せなかった時はエラーの説明を replayError に入れる。
    /// 流している途中に呼ばれた時は何もしない
    private func replay(video: PhotosPickerItem) async {
        guard !isReplaying else {
            return
        }
        isReplaying = true
        defer {
            isReplaying = false
        }
        do {
            guard let videoFile = try await video.loadTransferable(type: CaptureVideoFile.self) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            // 今の時刻から始めたことにする: 流した取り込みの読み取った時点を、本物の取り込みと同じく今の履歴として一覧に出すため。
            // 今より前から始めたことにすると、controller の時計が今より前になり、直前に残した本物の時点が「今より後の時点」として履歴から消されるため
            let startedAt = Date()
            let result = try await replayCaptureVideo(
                videoFileURL: videoFile.fileURL,
                // 流すたびに別のファイルにする: controller は作った時と止めた時に読み取り結果を消すため、前の画面で流している途中の録画と同じファイルを使うと、
                // その録画のキーボードの判定が読み取り結果を見失う
                latestReadingFileURL: FileManager.default.temporaryDirectory.appending(path: "capture-video-replay-latest-reading-\(UUID().uuidString).json"),
                translationRequestSeconds: try await captureVideoReplayTranslationRequestSeconds(videoFileURL: videoFile.fileURL),
                startedAt: startedAt,
                readingHistoryDirectoryURL: readingHistoryDirectoryURL()
            )
            // 実際の時間より速く流した時は、録画の長さの分の時刻が今に追いつくまで待ってから終える。
            // 流した取り込みの読み取った時点の時刻は今より後になり、追いつく前に一覧を開き直すと「今より後の時点」として消されるため
            try await Task.sleep(
                for: .seconds(max(0, startedAt.addingTimeInterval(try await AVURLAsset(url: videoFile.fileURL).load(.duration).seconds).timeIntervalSinceNow))
            )
            replayed = (
                result: result,
                comparison: compareCaptureVideoReplay(
                    translatedMessageTexts: result.translatedMessageTexts,
                    messages: debugChatScreenMessages,
                    keyboardReading: debugChatScreenLatestReading(capturedAt: Date())
                )
            )
            replayError = nil
        } catch {
            replayed = nil
            replayError = error.localizedDescription
        }
    }
}

#endif
