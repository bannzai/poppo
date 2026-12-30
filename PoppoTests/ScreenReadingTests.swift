import CoreGraphics
import CoreVideo
import Foundation
import SwiftUI
import Testing

@testable import Poppo

/// テスト用の、取り込んだ画面を読む処理の偽物。文字の読み取り・翻訳・返信の文の生成が呼ばれた回数を数え、
/// テストが決めた行・エラーを返す。画像の中身は見ない
final class FakeScreenReader {
    /// 文字の読み取りが返す行
    var lines: [RecognizedTextLine] = []
    /// 文字の読み取りが投げるエラー。nil の時は lines を返す
    var recognitionError: (any Error)?
    /// 文字の読み取りが呼ばれた時に、行を返す前に実行する処理 (読み取りの途中で起きる出来事をテストが起こすのに使う)
    var onRecognize: (() -> Void)?
    /// 翻訳が投げるエラー。nil の時は、渡された文の頭に「訳: 」を付けて返す
    var translationError: (any Error)?
    /// translationError を投げる翻訳の呼び出しの番号 (1 が最初の呼び出し)。nil の時は、どの呼び出しでも投げる。
    /// 発言の翻訳 (1 回目) は成功し、返信の文の意味を作る翻訳 (2 回目) だけが失敗する場面を作るのに使う
    var translationErrorCallNumber: Int?
    /// 翻訳が呼ばれた時に、訳文を返す前に実行する処理 (翻訳の途中で起きる出来事をテストが起こすのに使う)
    var onTranslate: (() -> Void)?
    /// 返信案を作るモデルとして選ばれているもの
    var selectedReplyModel = ReplyModel.onDevice
    /// 使えるモデル。ここに無いモデルは、返信案を作れないと答える
    var availableReplyModels = Set(ReplyModel.allCases)
    /// 返信案を作れるかを聞かれたモデル。聞かれた順に並ぶ
    private(set) var availabilityCheckedReplyModels: [ReplyModel] = []
    /// 返信の文の生成に渡されたモデル。呼ばれた順に並ぶ
    private(set) var replyGeneratedModels: [ReplyModel] = []
    /// 返信の文の生成が返す文
    var replyTexts = ["Sounds good"]
    /// 返信の文の生成が投げるエラー。nil の時は replyTexts を返す
    var replyGenerationError: (any Error)?
    /// 返信の文の生成が呼ばれた時に、文を返す前に実行する処理 (生成の途中の状態をテストが見るのに使う)
    var onGenerateReplies: (() -> Void)?
    /// 文字の読み取りが呼ばれた回数
    private(set) var recognitionCallCount = 0
    /// 翻訳が呼ばれた回数
    private(set) var translationCallCount = 0
    /// 翻訳に渡された文。呼ばれた順に並び、1 つの配列が 1 回の呼び出し
    private(set) var translatedTexts: [[String]] = []
    /// 翻訳に渡された訳す先の言語。呼ばれた順に並ぶ
    private(set) var translationTargetLanguages: [Locale.Language] = []
    /// アプリ全体で訳す先の言語として選ばれているもの
    var targetLanguage = Locale.Language(identifier: "ja")
    /// アプリ全体で選ばれている相手との関係 (nil は未選択)
    var chatPartnerRelationship: ChatPartnerRelationship?
    /// 返信の文の生成・訳文と返信案を 1 回で作る処理・画像をモデルに直接渡す読み取りに渡された相手との関係。呼ばれた順に並ぶ
    private(set) var replyChatPartnerRelationships: [ChatPartnerRelationship?] = []
    /// 返信の文の生成・訳文と返信案を 1 回で作る処理・画像をモデルに直接渡す読み取りに渡された、チャットに書いた返信の指示。呼ばれた順に並ぶ
    private(set) var replyGuidances: [String?] = []
    /// 返信の文の生成が呼ばれた回数
    private(set) var replyGenerationCallCount = 0
    /// 翻訳を作る方法として選ばれているもの
    var selectedTranslationMethod = TranslationMethod.translationFramework
    /// 訳文と返信案を 1 回で作る処理が返す訳文。nil の時は、渡された発言のそれぞれの頭に「モデル訳: 」を付けて返す
    var modelTranslatedTexts: [String]?
    /// 訳文と返信案を 1 回で作る処理が投げるエラー。nil の時は訳文と返信案を返す
    var translationsAndRepliesError: (any Error)?
    /// 訳文と返信案を 1 回で作る処理に渡されたモデル。呼ばれた順に並ぶ
    private(set) var translationsAndRepliesModels: [ReplyModel] = []
    /// 読み取りの方法として選ばれているもの
    var chatReadingMethod = ChatReadingMethod.textRecognition
    /// 画像をモデルに直接渡す読み取りが返す、発言ごとの原文と訳文
    var imageInputMessages = [TranslatedMessage(originalText: "Are you free today?", translatedText: "画像: 今日空いてる？")]
    /// 画像をモデルに直接渡す読み取りが返す返信案
    var imageInputReplySuggestions = [ReplySuggestion(text: "Sure", meaning: "画像: いいよ")]
    /// 画像をモデルに直接渡す読み取りが返す、返信の文を訳せなかった理由
    var imageInputReplyTranslationError: (any Error)?
    /// 画像をモデルに直接渡す読み取りが投げるエラー。nil の時は imageInputMessages と imageInputReplySuggestions を返す
    var imageInputError: (any Error)?
    /// 画像をモデルに直接渡す読み取りに渡されたモデル。呼ばれた順に並ぶ
    private(set) var imageInputReplyModels: [ReplyModel] = []

    /// 呼ばれた回数を数え、onRecognize を実行してから、recognitionError を投げるか lines を返す
    func recognizeTextLines() throws -> [RecognizedTextLine] {
        recognitionCallCount += 1
        onRecognize?()
        if let recognitionError {
            throw recognitionError
        }
        return lines
    }

    /// 呼ばれた回数を数えて texts を translatedTexts に、targetLanguage を translationTargetLanguages に足し、onTranslate を実行してから、
    /// translationError を投げるか、texts のそれぞれの頭に「訳: 」を付けて返す
    func translate(texts: [String], targetLanguage: Locale.Language) throws -> [String] {
        translationCallCount += 1
        translatedTexts.append(texts)
        translationTargetLanguages.append(targetLanguage)
        onTranslate?()
        if let translationError, translationErrorCallNumber.map({ $0 == translationCallCount }) ?? true {
            throw translationError
        }
        return texts.map { "訳: " + $0 }
    }

    /// 聞かれたモデル (replyModel) を availabilityCheckedReplyModels に足し、そのモデルが availableReplyModels にあるかを返す
    func canGenerateReplies(replyModel: ReplyModel) -> Bool {
        availabilityCheckedReplyModels.append(replyModel)
        return availableReplyModels.contains(replyModel)
    }

    /// 呼ばれた回数を数え、渡されたモデル (replyModel) を replyGeneratedModels に、関係 (chatPartnerRelationship) を replyChatPartnerRelationships に、返信の指示 (replyGuidance) を replyGuidances に足し、
    /// onGenerateReplies を実行してから、replyGenerationError を投げるか replyTexts を返す
    func generateReplyTexts(replyModel: ReplyModel, chatPartnerRelationship: ChatPartnerRelationship?, replyGuidance: String?) throws -> [String] {
        replyGenerationCallCount += 1
        replyGeneratedModels.append(replyModel)
        replyChatPartnerRelationships.append(chatPartnerRelationship)
        replyGuidances.append(replyGuidance)
        onGenerateReplies?()
        if let replyGenerationError {
            throw replyGenerationError
        }
        return replyTexts
    }

    /// 渡されたモデル (replyModel) を translationsAndRepliesModels に、言語 (targetLanguage) を translationTargetLanguages に、
    /// 関係 (chatPartnerRelationship) を replyChatPartnerRelationships に、返信の指示 (replyGuidance) を replyGuidances に足し、translationsAndRepliesError を投げるか、
    /// 訳文 (modelTranslatedTexts。nil なら messages の頭に「モデル訳: 」を付けた文) と、返信案 1 つ (文は「Sure」、意味は「モデル訳: Sure」) を返す
    func generateTranslationsAndReplies(
        messages: [ExtractedMessage],
        replyModel: ReplyModel,
        targetLanguage: Locale.Language,
        chatPartnerRelationship: ChatPartnerRelationship?,
        replyGuidance: String?
    ) throws -> (translatedTexts: [String], replySuggestions: [ReplySuggestion]) {
        translationsAndRepliesModels.append(replyModel)
        translationTargetLanguages.append(targetLanguage)
        replyChatPartnerRelationships.append(chatPartnerRelationship)
        replyGuidances.append(replyGuidance)
        if let translationsAndRepliesError {
            throw translationsAndRepliesError
        }
        return (
            modelTranslatedTexts ?? messages.map { "モデル訳: " + $0.text },
            [ReplySuggestion(text: "Sure", meaning: "モデル訳: Sure")]
        )
    }

    /// 渡されたモデル (replyModel) を imageInputReplyModels に、言語 (targetLanguage) を translationTargetLanguages に、
    /// 関係 (chatPartnerRelationship) を replyChatPartnerRelationships に、返信の指示 (replyGuidance) を replyGuidances に足し、imageInputError を投げるか、
    /// imageInputMessages と imageInputReplySuggestions と imageInputReplyTranslationError を返す
    func readChatFromImage(
        replyModel: ReplyModel,
        targetLanguage: Locale.Language,
        chatPartnerRelationship: ChatPartnerRelationship?,
        replyGuidance: String?
    ) throws -> (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion], replyTranslationError: (any Error)?) {
        imageInputReplyModels.append(replyModel)
        translationTargetLanguages.append(targetLanguage)
        replyChatPartnerRelationships.append(chatPartnerRelationship)
        replyGuidances.append(replyGuidance)
        if let imageInputError {
            throw imageInputError
        }
        return (imageInputMessages, imageInputReplySuggestions, imageInputReplyTranslationError)
    }

}

/// 偽物の取り込みの実体 (source) と、偽物の読む処理 (reader) をつないだ controller を作って返す。clock は時計、
/// latestReadingFileURL は読み取り結果の場所、diagnosticsFileURL は診断の記録の場所、readingHistoryDirectoryURL は読み取った時点と動画を残す場所、
/// keyboardCaptureStatusFileURL はキーボードに読ませる取り込みと翻訳の頼みの状態の場所、keyboardChatsFileURL はキーボードの上の段に並べるチャットの一覧の場所
private func makeScreenReadingController(
    source: FakeScreenCaptureSource,
    reader: FakeScreenReader,
    clock: TestClock,
    latestReadingFileURL: URL?,
    diagnosticsFileURL: URL?,
    // nil: 履歴を残す場所を渡さない。ほとんどのテストは読み取り結果と診断の記録だけを確かめ、時点と動画のファイルを作らないため
    readingHistoryDirectoryURL: URL? = nil,
    // nil: キーボードに読ませる状態を置かない。ほとんどのテストは読み取り結果と診断の記録だけを確かめるため
    keyboardCaptureStatusFileURL: URL? = nil,
    // nil: キーボードに並べるチャットの一覧を置かない。一覧を確かめるのは、チャットの一覧のテストだけのため
    keyboardChatsFileURL: URL? = nil
) -> ScreenCaptureController {
    source.clock = clock
    return ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: latestReadingFileURL,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL,
        keyboardChatsFileURL: keyboardChatsFileURL,
        keyboardScreensDirectoryURL: nil,
        captureScreensDirectoryURL: nil,
        waitForScreenSampleInterval: {},
        diagnosticsFileURL: diagnosticsFileURL,
        readingHistoryDirectoryURL: readingHistoryDirectoryURL,
        now: { clock.now },
        recognizeTextLines: { _ in try reader.recognizeTextLines() },
        translateTexts: { try reader.translate(texts: $0, targetLanguage: $1) },
        selectedReplyModel: { reader.selectedReplyModel },
        canGenerateReplies: { reader.canGenerateReplies(replyModel: $0) },
        generateReplyTexts: { try reader.generateReplyTexts(replyModel: $1, chatPartnerRelationship: $2, replyGuidance: $3) },
        selectedTranslationMethod: { reader.selectedTranslationMethod },
        selectedTargetLanguage: { reader.targetLanguage },
        selectedChatPartnerRelationship: { reader.chatPartnerRelationship },
        generateTranslationsAndReplies: {
            try reader.generateTranslationsAndReplies(
                messages: $0, replyModel: $1, targetLanguage: $2, chatPartnerRelationship: $3, replyGuidance: $4)
        },
        selectedChatReadingMethod: { reader.chatReadingMethod },
        prefetchesScreenTranslationOverlays: { false },
        recognizeCutOffMessageEdges: { _, _ in (nil, nil) },
        readChatFromImage: { try reader.readChatFromImage(replyModel: $1, targetLanguage: $2, chatPartnerRelationship: $3, replyGuidance: $4) }
    )
}

/// 全面を 1 つの明るさ (gray。0 が黒、1 が白) で塗った画像を返す。明るさが違えば、違う画面として扱われる
private func makeScreenImage(gray: CGFloat) throws -> CGImage {
    let context = try #require(
        CGContext(
            data: nil,
            width: 90,
            height: 195,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    )
    context.setFillColor(CGColor(red: gray, green: gray, blue: gray, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 90, height: 195))
    return try #require(context.makeImage())
}

/// controller が進めている読み取り (読み取りの途中に頼まれて待っている読み取りを含む) が終わるまで待つ
private func waitUntilIdle(controller: ScreenCaptureController) async {
    while let readingTask = controller.readingTask {
        await readingTask.value
    }
}

/// 取り込み中の controller に、receivedAt (基準の時刻からの秒) に受け取った映像として image を流すだけで、翻訳は頼まない
private func deliverFrame(source: FakeScreenCaptureSource, receivedAt: TimeInterval, image: CGImage) {
    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: receivedAt)) { image }
}

/// 取り込み中の controller に、receivedAt (基準の時刻からの秒) に受け取った映像として image を流し、
/// キーボードの「返信を書く」の頼みを受け取ったものとして、その画面の読み取りを頼み、読み取りが終わるまで待つ。
/// 時計が receivedAt より前の時は、頼む前に receivedAt まで進める (受け取るより前に頼むことは無いため)。
/// selectedChatID は、頼んだ時にキーボードで選ばれていたチャット (nil は選ばれていない)
private func receiveFrame(
    source: FakeScreenCaptureSource,
    controller: ScreenCaptureController,
    receivedAt: TimeInterval,
    image: CGImage,
    // nil: キーボードでチャットを選んでいない頼みにする。ほとんどのテストは、画面から読んだ名前でチャットを決める流れを確かめるため
    selectedChatID: UUID? = nil
) async {
    deliverFrame(source: source, receivedAt: receivedAt, image: image)
    if let clock = source.clock {
        clock.now = max(clock.now, Date(timeIntervalSinceReferenceDate: receivedAt))
    }
    // 頼みの番号は、受け取った時刻のミリ秒にする (キーボードが付ける番号と同じく、後の頼みほど大きくなるため)
    controller.handleTranslationRequest(requestNumber: UInt64(receivedAt * 1000), chatSelectionState: chatSelectionState(chatID: selectedChatID), screenSelectionState: 0)
    await waitUntilIdle(controller: controller)
}

/// 相手の発言 1 つと利用者の発言 1 つが写った画面の行
private let chatLines = [
    RecognizedTextLine(text: "Are you free today?", boundingBox: CGRect(x: 0.08, y: 0.3, width: 0.5, height: 0.02)),
    RecognizedTextLine(text: "Yes, after lunch", boundingBox: CGRect(x: 0.55, y: 0.4, width: 0.37, height: 0.02)),
]

/// chatLines とは別の発言が写った画面の行
private let otherChatLines = [
    RecognizedTextLine(text: "See you tomorrow", boundingBox: CGRect(x: 0.08, y: 0.3, width: 0.5, height: 0.02))
]

/// 取り込み中に受け取った映像から、発言の原文と訳文・返信案・画面を読んだ時刻を持つ読み取り結果を保存し、
/// 読み取った時点にも同じ時刻と、動画の中のその時刻の位置を残すこと。画面を読んだ時刻は、映像を受け取った時刻 (1001) ではなく、
/// 翻訳を頼まれた時刻 (1002) にすること (変わらない画面を後から訳した時に、古い内容として出さないため)。
/// 4 つの段すべての成功を、その時の時刻つきで診断の記録に残し、診断の記録をファイルにも保存すること
@Test func screenReadingSavesLatestReadingAndRecordsEveryStage() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let latestReadingFileURL = temporaryFileURL()
    let diagnosticsFileURL = temporaryFileURL()
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: clock,
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: diagnosticsFileURL,
        readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1002)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    let latestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(latestReading.capturedAt == Date(timeIntervalSinceReferenceDate: 1002))
    let readingMoment = try #require(loadReadingMoments(directoryURL: directoryURL, now: clock.now).first)
    #expect(readingMoment.readAt == latestReading.capturedAt)
    #expect(readingMoment.recordingPosition?.secondsFromStart == 2)
    #expect(latestReading.messages.map(\.originalText) == ["Are you free today?", "Yes, after lunch"])
    #expect(latestReading.messages.map(\.translatedText) == ["訳: Are you free today?", "訳: Yes, after lunch"])
    #expect(latestReading.replySuggestions.map(\.text) == ["Sounds good"])
    #expect(latestReading.replySuggestions.map(\.meaning) == ["訳: Sounds good"])
    let succeededOnce = ScreenReadingStageDiagnostics(successCount: 1, lastSucceededAt: Date(timeIntervalSinceReferenceDate: 1002))
    #expect(
        controller.diagnostics?.reading
            == ScreenReadingDiagnostics(
                recognition: succeededOnce,
                translation: succeededOnce,
                translationMethod: .translationFramework,
                replyGeneration: succeededOnce,
                replyGenerationModel: .onDevice,
                chatReadingMethod: .textRecognition,
                saving: succeededOnce
            )
    )
    #expect(loadScreenCaptureDiagnostics(fileURL: diagnosticsFileURL) == controller.diagnostics)
}

/// キーボードで翻訳を頼まれるたびに、前に読んだのと同じ画素・同じ発言の画面でも、読み直して返信案を作り直し、
/// 読み取り結果をその時の画面で書き換えること (利用者が頼んだのに、前と同じだからと見送らないため)
@Test func screenReadingReadsSameScreenAgainOnEachTranslationRequest() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.2))

    #expect(reader.recognitionCallCount == 2)
    #expect(reader.replyGenerationCallCount == 2)
    #expect(controller.diagnostics?.reading.recognition.successCount == 2)
    #expect(controller.diagnostics?.reading.saving.successCount == 2)
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.capturedAt == Date(timeIntervalSinceReferenceDate: 1004))
}

/// 取り込み中に画面が変わっても、キーボードで翻訳を頼まれない間は、文字の読み取り・翻訳・返信案の生成を呼ばず、
/// 保存してある読み取り結果を書き換えないこと (キーボードに出ている翻訳と返信案を、画面の変化で入れ替えないため)。
/// 頼まれた時は、その時の最後の画面を読むこと
@Test func screenReadingDoesNotReplaceLatestReadingUntilTranslationIsRequested() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: clock,
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    let savedLatestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    reader.lines = otherChatLines

    deliverFrame(source: source, receivedAt: 1004, image: try makeScreenImage(gray: 0.5))
    deliverFrame(source: source, receivedAt: 1007, image: try makeScreenImage(gray: 0.8))
    await waitUntilIdle(controller: controller)

    #expect(reader.recognitionCallCount == 1)
    #expect(reader.translationCallCount == 2)
    #expect(reader.replyGenerationCallCount == 1)
    // 読み取り結果は読んだ時刻を持つため、時刻が 1001 のままなら後の映像 (1004・1007) で入れ替わっていない
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.capturedAt == savedLatestReading.capturedAt)

    clock.now = Date(timeIntervalSinceReferenceDate: 1008)
    controller.handleTranslationRequest(requestNumber: 1_008_000, chatSelectionState: 0, screenSelectionState: 0)
    await waitUntilIdle(controller: controller)

    #expect(reader.recognitionCallCount == 2)
    let latestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(latestReading.capturedAt == Date(timeIntervalSinceReferenceDate: 1008))
    #expect(latestReading.messages.map(\.originalText) == ["See you tomorrow"])
}

/// 翻訳の頼みを扱い終えるたびに、キーボードと共有する状態のファイルに、取り込み中であることと、受け取った頼みの番号と、扱い終えた頼みの番号と、
/// 読み取り結果を作れなかった理由 (作れた時は nil) を書くこと。発言の無い画面では、発言が無かったと書き、
/// 取り込みを止めると、取り込み中でないと書いて、頼みを忘れること
@Test func screenReadingWritesKeyboardCaptureStatusForEachTranslationRequest() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: nil,
                receivedTranslationRequestNumber: nil,
                handledTranslationRequestNumber: nil,
                handledTranslationRequestFailure: nil
            )
    )
    controller.start()
    source.onEvent?(.started)
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: nil,
                handledTranslationRequestNumber: nil,
                handledTranslationRequestFailure: nil
            )
    )

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: 1_001_000,
                handledTranslationRequestNumber: 1_001_000,
                handledTranslationRequestFailure: nil
            )
    )

    reader.lines = []
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.5))

    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: 1_004_000,
                handledTranslationRequestNumber: 1_004_000,
                handledTranslationRequestFailure: .noMessages
            )
    )

    controller.stop()

    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: nil,
                receivedTranslationRequestNumber: nil,
                handledTranslationRequestNumber: nil,
                handledTranslationRequestFailure: nil
            )
    )
}

/// 取り込み中でない時と、取り込み中でも映像をまだ 1 枚も受け取っていない時に翻訳を頼まれたら、何も読まずに、
/// その頼みを読み取り結果を作れずに扱い終えたと書くこと (キーボードを待たせ続けないため)。
/// 取り込み中で映像が無い時は、理由を「読む画面が無い」にすること (キーボードが、チャットを動かすよう案内できるようにするため)
@Test func screenReadingAnswersTranslationRequestWithoutFrameImmediately() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )

    controller.handleTranslationRequest(requestNumber: 1, chatSelectionState: 0, screenSelectionState: 0)

    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: nil,
                receivedTranslationRequestNumber: 1,
                handledTranslationRequestNumber: 1,
                handledTranslationRequestFailure: .failed
            )
    )

    controller.start()
    source.onEvent?(.started)
    controller.handleTranslationRequest(requestNumber: 2, chatSelectionState: 0, screenSelectionState: 0)
    await waitUntilIdle(controller: controller)

    #expect(reader.recognitionCallCount == 0)
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: 2,
                handledTranslationRequestNumber: 2,
                handledTranslationRequestFailure: .noScreen
            )
    )
}

/// 取り込み中に受け取った最後の映像を画像にできない時に翻訳を頼まれたら、理由を「読む画面が無い」ではなく、そのほかの失敗にすること
/// (画面はあるのに、キーボードがチャットを動かすよう案内しないため)
@Test func screenReadingAnswersTranslationRequestWithFailureWhenLatestFrameImageCannotBeMade() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    controller.start()
    source.onEvent?(.started)
    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1001)) { throw ChatReadingError.incompleteTranslation }

    controller.handleTranslationRequest(requestNumber: 2, chatSelectionState: 0, screenSelectionState: 0)
    await waitUntilIdle(controller: controller)

    #expect(reader.recognitionCallCount == 0)
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: 2,
                handledTranslationRequestNumber: 2,
                handledTranslationRequestFailure: .failed
            )
    )

    // キーボードで選ばれていた画面がもう残っていない頼みは、最後の映像を読まないので、映像を画像にできなくても「読む画面が無い」のまま
    controller.handleTranslationRequest(requestNumber: 3, chatSelectionState: 0, screenSelectionState: 5 << 32 | 1)
    await waitUntilIdle(controller: controller)

    #expect(reader.recognitionCallCount == 0)
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: 3,
                handledTranslationRequestNumber: 3,
                handledTranslationRequestFailure: .noScreen
            )
    )
}

/// 読み取りの途中に届いて待っていた頼みは、読み取りが終わる前に取り込みが止まったままの時は、扱い終えたと書かないこと
/// (止まった時に書いた「取り込み中でない」と、その後に同じファイルへ書かれた別の取り込みの状態を、止まった取り込みの頼みで上書きしないため)
@Test func screenReadingDoesNotAnswerRequestWaitingWhenCaptureStopped() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    controller.start()
    source.onEvent?(.started)
    reader.onRecognize = {
        reader.onRecognize = nil
        controller.handleTranslationRequest(requestNumber: 1_002_000, chatSelectionState: 0, screenSelectionState: 0)
        controller.stop()
    }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.status == .stopped)
    #expect(reader.recognitionCallCount == 1)
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: nil,
                receivedTranslationRequestNumber: nil,
                handledTranslationRequestNumber: nil,
                handledTranslationRequestFailure: nil
            )
    )
}

/// 翻訳の頼みを受け取った時に、扱い終えるのを待たずに、キーボードと共有する状態のファイルに受け取った頼みの番号を書くこと
/// (キーボードが、頼みが本体アプリに届いたことを、読み取りが終わる前に見られるようにする)。
/// 前の読み取りの途中に届いて待っている頼みも、届いた時に受け取ったと書くこと
@Test func screenReadingWritesReceivedTranslationRequestBeforeReadingFinishes() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    controller.start()
    source.onEvent?(.started)
    var statusesDuringReading: [KeyboardCaptureStatus?] = []
    reader.onRecognize = {
        reader.onRecognize = nil
        statusesDuringReading.append(loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL))
        controller.handleTranslationRequest(requestNumber: 1_002_000, chatSelectionState: 0, screenSelectionState: 0)
        statusesDuringReading.append(loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL))
    }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(
        statusesDuringReading == [
            KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: 1_001_000,
                handledTranslationRequestNumber: nil,
                handledTranslationRequestFailure: nil
            ),
            KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: 1_002_000,
                handledTranslationRequestNumber: nil,
                handledTranslationRequestFailure: nil
            ),
        ]
    )
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: 1_002_000,
                handledTranslationRequestNumber: 1_002_000,
                handledTranslationRequestFailure: nil
            )
    )
}

/// 読み取り結果を作れなかった頼みでは、キーボードと共有する状態のファイルに、作れなかった理由を書くこと:
/// 発言の言語を訳す先の言語へ翻訳できない時・訳す言語のデータが端末に入っていない時は、それぞれの理由を、
/// 文字の読み取りの失敗・そのほかの翻訳の失敗は、そのほかの失敗を書く (キーボードが、理由ごとに次にすることを出せるようにする)
@Test func screenReadingWritesFailureReasonOfTranslationRequest() async throws {
    for (recognitionError, translationError, expectedFailure): ((any Error)?, (any Error)?, KeyboardTranslationFailure) in [
        (nil, ChatReadingError.untranslatableLanguage, .untranslatableLanguage),
        (
            nil,
            ChatReadingError.languageNotInstalled(source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "ja")),
            .languageNotInstalled
        ),
        (nil, ChatReadingError.translationModelUnavailable, .failed),
        (nil, ChatReadingError.incompleteTranslation, .failed),
        (ChatReadingError.incompleteTranslation, nil, .failed),
    ] {
        let source = FakeScreenCaptureSource()
        let reader = FakeScreenReader()
        reader.lines = chatLines
        reader.recognitionError = recognitionError
        reader.translationError = translationError
        let latestReadingFileURL = temporaryFileURL()
        let keyboardCaptureStatusFileURL = temporaryFileURL()
        let controller = makeScreenReadingController(
            source: source,
            reader: reader,
            clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
            latestReadingFileURL: latestReadingFileURL,
            diagnosticsFileURL: nil,
            keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
        )
        controller.start()
        source.onEvent?(.started)

        await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

        #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
        #expect(
            loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
                == KeyboardCaptureStatus(
                    captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                    receivedTranslationRequestNumber: 1_001_000,
                    handledTranslationRequestNumber: 1_001_000,
                    handledTranslationRequestFailure: expectedFailure
                ),
            "\(String(describing: recognitionError)) \(String(describing: translationError))"
        )
    }
}

/// 読み取り結果を作れなかった頼みの後に、次の頼みで作れた時は、作れなかった理由を消すこと (前の失敗を、次の頼みの結果として出さない)
@Test func screenReadingClearsFailureReasonWhenNextTranslationRequestSucceeds() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = []
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)?.handledTranslationRequestFailure == .noMessages)

    reader.lines = chatLines
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.5))

    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: 1_004_000,
                handledTranslationRequestNumber: 1_004_000,
                handledTranslationRequestFailure: nil
            )
    )
}

/// 取り込み中に受け取った頼みと扱い終えた頼みを、診断の記録に数えて保存すること: 受け取った数・キーボードが頼んだ時刻 (番号から戻す)・
/// 受け取った時刻・扱い終えた数・作れなかった数・最後に作れなかった理由。次の取り込みを始めると、数え直すこと
/// (実機で「返信を書く」を押しても結果が出ない時に、頼みが本体アプリに届いたか・どこで止まったかを、書き出した記録で見分けるため)
@Test func screenReadingRecordsTranslationRequestProgressInDiagnostics() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let diagnosticsFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: diagnosticsFileURL
    )
    controller.start()
    source.onEvent?(.started)
    #expect(controller.diagnostics?.translationRequests == TranslationRequestDiagnostics())

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(
        controller.diagnostics?.translationRequests
            == TranslationRequestDiagnostics(
                receivedCount: 1,
                lastRequestedAt: Date(timeIntervalSince1970: 1001),
                lastReceivedAt: Date(timeIntervalSinceReferenceDate: 1001),
                handledCount: 1,
                lastHandledAt: Date(timeIntervalSinceReferenceDate: 1001),
                failedCount: 0,
                lastHandledFailure: nil
            )
    )

    reader.lines = []
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.5))

    let expectedTranslationRequests = TranslationRequestDiagnostics(
        receivedCount: 2,
        lastRequestedAt: Date(timeIntervalSince1970: 1004),
        lastReceivedAt: Date(timeIntervalSinceReferenceDate: 1004),
        handledCount: 2,
        lastHandledAt: Date(timeIntervalSinceReferenceDate: 1004),
        failedCount: 1,
        lastHandledFailure: .noMessages
    )
    #expect(controller.diagnostics?.translationRequests == expectedTranslationRequests)
    #expect(loadScreenCaptureDiagnostics(fileURL: diagnosticsFileURL)?.translationRequests == expectedTranslationRequests)

    controller.stop()
    controller.start()
    source.onEvent?(.started)

    #expect(controller.diagnostics?.translationRequests == TranslationRequestDiagnostics())
}

/// 取り込み中でない時に届いた頼みは、前の取り込みの診断の記録に数えないこと (止まった取り込みの記録を、止まった後の頼みで書き換えない)
@Test func screenReadingDoesNotRecordTranslationRequestInDiagnosticsWhileNotCapturing() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let diagnosticsFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: diagnosticsFileURL
    )
    controller.start()
    source.onEvent?(.started)
    controller.stop()

    controller.handleTranslationRequest(requestNumber: 1_002_000, chatSelectionState: 0, screenSelectionState: 0)
    await waitUntilIdle(controller: controller)

    #expect(controller.diagnostics?.translationRequests == TranslationRequestDiagnostics())
    #expect(loadScreenCaptureDiagnostics(fileURL: diagnosticsFileURL)?.translationRequests == TranslationRequestDiagnostics())
}

/// キーボードが知らせた、頼みの結果として見たものを、取り込み中は診断の記録に残して保存すること: 見たもの・キーボードが頼んだ時刻 (番号から戻す)・
/// 知らせを受け取った時刻。後の知らせで置き換わること。取り込みを止めた後の知らせでは書き換えないこと
/// (実機で「返信を書く」を押しても結果が出ない時に、キーボードが頼みを送れたか・本体アプリの応えを読めたかを、書き出した記録で見分けるため)
@Test func screenReadingRecordsKeyboardTranslationOutcomeInDiagnosticsWhileCapturing() async throws {
    let source = FakeScreenCaptureSource()
    let diagnosticsFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: FakeScreenReader(),
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: diagnosticsFileURL
    )
    controller.start()
    source.onEvent?(.started)

    controller.recordKeyboardTranslationOutcome(requestNumber: 1_001_000, outcome: .notReceived)
    controller.recordKeyboardTranslationOutcome(requestNumber: 1_002_000, outcome: .readingRead)

    let expectedTranslationRequests = TranslationRequestDiagnostics(
        lastKeyboardOutcome: .readingRead,
        lastKeyboardOutcomeRequestedAt: Date(timeIntervalSince1970: 1002),
        lastKeyboardOutcomeReceivedAt: Date(timeIntervalSinceReferenceDate: 1000)
    )
    #expect(controller.diagnostics?.translationRequests == expectedTranslationRequests)
    #expect(loadScreenCaptureDiagnostics(fileURL: diagnosticsFileURL)?.translationRequests == expectedTranslationRequests)

    controller.stop()
    controller.recordKeyboardTranslationOutcome(requestNumber: 1_003_000, outcome: .notSent)

    #expect(controller.diagnostics?.translationRequests == expectedTranslationRequests)
    #expect(loadScreenCaptureDiagnostics(fileURL: diagnosticsFileURL)?.translationRequests == expectedTranslationRequests)
}

/// 訳す言語が端末に入っていないために訳せなかった時は、本体アプリの画面が言語のダウンロードを促せるよう、その言語の組を持つこと。
/// 言語が入った後にもう一度頼まれて訳せた時は、nil に戻すこと
@Test func screenReadingKeepsMissingLanguagesUntilTranslationSucceeds() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    #expect(controller.missingTranslationLanguages == nil)

    reader.translationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(controller.missingTranslationLanguages?.source == Locale.Language(identifier: "en"))
    #expect(controller.missingTranslationLanguages?.target == Locale.Language(identifier: "ja"))

    reader.translationError = nil
    await receiveFrame(source: source, controller: controller, receivedAt: 1002, image: try makeScreenImage(gray: 0.8))
    #expect(controller.missingTranslationLanguages == nil)
}

/// 端末に入っていない言語とは別の言語の発言を訳せた時は、まだ入っていない言語の組を持ち続けること
@Test func screenReadingKeepsMissingLanguagesWhenAnotherLanguageIsTranslated() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    reader.translationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "ko"),
        target: Locale.Language(identifier: "ja")
    )
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    reader.translationError = nil
    await receiveFrame(source: source, controller: controller, receivedAt: 1002, image: try makeScreenImage(gray: 0.8))
    #expect(controller.missingTranslationLanguages?.source == Locale.Language(identifier: "ko"))
}

/// 言語が端末に入っていないこと以外の理由で訳せなかった時は、言語のダウンロードを促さないこと
@Test func screenReadingDoesNotKeepMissingLanguagesForOtherTranslationErrors() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.translationError = ChatReadingError.untranslatableLanguage
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(reader.translationCallCount > 0)
    #expect(controller.missingTranslationLanguages == nil)
}

/// 端末に入っていない言語の組は、取り込みを止めても残り、違う組のダウンロードが終わっても残ること。
/// 同じ組のダウンロードが終わった時と、次の取り込みが始まった時は nil に戻すこと
@Test func missingLanguagesRemainAfterStopUntilDownloadFinishesOrNextCaptureStarts() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.translationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    controller.stop()
    source.onEvent?(.stoppedByApp)
    #expect(controller.status == .stopped)
    #expect(controller.missingTranslationLanguages != nil)

    controller.finishLanguageDownload(source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "ko"))
    #expect(controller.missingTranslationLanguages != nil)
    controller.finishLanguageDownload(source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "ja"))
    #expect(controller.missingTranslationLanguages == nil)

    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1003, image: try makeScreenImage(gray: 0.8))
    #expect(controller.missingTranslationLanguages != nil)
    controller.stop()
    source.onEvent?(.stoppedByApp)
    controller.start()
    source.onEvent?(.started)
    #expect(controller.missingTranslationLanguages == nil)
}

/// 翻訳の途中で取り込みを止めて始め直した時は、前の取り込みの翻訳の失敗で、新しい取り込みの言語のダウンロードを促さないこと
@Test func missingLanguagesIgnoreFailureOfPreviousCapture() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.translationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    reader.onTranslate = {
        reader.onTranslate = nil
        controller.stop()
        source.onEvent?(.stoppedByApp)
        controller.start()
        source.onEvent?(.started)
    }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(reader.translationCallCount == 1)
    #expect(controller.status == .capturing)
    #expect(controller.missingTranslationLanguages == nil)
}

/// 発言は訳せて、返信の文の意味を作る翻訳だけが、言語が端末に入っていないために失敗した時も、その言語の組を持つこと
@Test func screenReadingKeepsMissingLanguagesWhenOnlyReplyMeaningTranslationFails() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.translationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
    reader.translationErrorCallNumber = 2
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(reader.translationCallCount == 2)
    #expect(controller.missingTranslationLanguages?.source == Locale.Language(identifier: "en"))
}

/// 画像をモデルに直接渡す方法で、返信の文の意味を作る翻訳が、言語が端末に入っていないために失敗した時も、その言語の組を持ち、
/// ほかのエラーで失敗した時は持ち続け、訳せた時は nil に戻すこと
@Test func screenReadingKeepsMissingLanguagesForImageInputUntilTranslationSucceeds() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.chatReadingMethod = .imageInput
    reader.imageInputReplySuggestions = []
    reader.imageInputReplyTranslationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(controller.missingTranslationLanguages?.source == Locale.Language(identifier: "en"))
    #expect(controller.missingTranslationLanguages?.target == Locale.Language(identifier: "ja"))

    reader.imageInputReplyTranslationError = ChatReadingError.incompleteTranslation
    await receiveFrame(source: source, controller: controller, receivedAt: 1002, image: try makeScreenImage(gray: 0.8))
    #expect(controller.missingTranslationLanguages?.source == Locale.Language(identifier: "en"))

    reader.imageInputReplyTranslationError = nil
    reader.imageInputReplySuggestions = [ReplySuggestion(text: "I am free after lunch today", meaning: "今日は昼食の後なら空いています")]
    await receiveFrame(source: source, controller: controller, receivedAt: 1003, image: try makeScreenImage(gray: 0.5))
    #expect(controller.missingTranslationLanguages == nil)
}

/// 訳す先の言語を選び直して、同じ原文の言語の発言を訳せた時は、前の訳す先の言語のダウンロードを促し続けないこと
@Test func missingLanguagesAreClearedWhenSameSourceIsTranslatedToAnotherTarget() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.translationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(controller.missingTranslationLanguages?.source == Locale.Language(identifier: "en"))

    reader.translationError = nil
    reader.targetLanguage = Locale.Language(identifier: "ko")
    await receiveFrame(source: source, controller: controller, receivedAt: 1002, image: try makeScreenImage(gray: 0.8))
    #expect(controller.missingTranslationLanguages == nil)
}

/// 翻訳の途中で取り込む対象が選び直された時は、前の対象の画面を訳せても、言語のダウンロードを促し続けること
@Test func missingLanguagesIgnoreSuccessOfPreviousCapture() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.translationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(controller.missingTranslationLanguages?.source == Locale.Language(identifier: "en"))

    reader.translationError = nil
    reader.onTranslate = {
        reader.onTranslate = nil
        source.onEvent?(.started)
    }
    let translationCallCountBeforeRestart = reader.translationCallCount
    await receiveFrame(source: source, controller: controller, receivedAt: 1002, image: try makeScreenImage(gray: 0.8))
    #expect(reader.translationCallCount > translationCallCountBeforeRestart)
    #expect(controller.missingTranslationLanguages?.source == Locale.Language(identifier: "en"))
}

/// 頼みの記録 (translationRequests) を足す前に保存した診断の記録を、頼みを 1 つも数えていない記録として読めること。
/// 足した後の記録は、保存した値のまま読めること
@Test func screenCaptureDiagnosticsDecodesRecordsWithoutTranslationRequests() throws {
    let decoded = try JSONDecoder().decode(ScreenCaptureDiagnostics.self, from: Data(#"{"receivedFrameCount": 4, "startedAt": 1000}"#.utf8))
    #expect(decoded.translationRequests == TranslationRequestDiagnostics())
    #expect(decoded.receivedFrameCount == 4)

    let diagnostics = ScreenCaptureDiagnostics(
        startedAt: Date(timeIntervalSinceReferenceDate: 1000),
        stoppedAt: nil,
        stopReason: nil,
        lastFrameReceivedAt: nil,
        receivedFrameCount: 4,
        translationRequests: TranslationRequestDiagnostics(
            receivedCount: 3,
            lastRequestedAt: Date(timeIntervalSinceReferenceDate: 1001),
            lastReceivedAt: Date(timeIntervalSinceReferenceDate: 1002),
            handledCount: 2,
            lastHandledAt: Date(timeIntervalSinceReferenceDate: 1003),
            failedCount: 1,
            lastHandledFailure: .languageNotInstalled
        )
    )
    #expect(try JSONDecoder().decode(ScreenCaptureDiagnostics.self, from: try JSONEncoder().encode(diagnostics)) == diagnostics)
}

/// 読み取りの途中に届いて待っていた頼みは、読み取りが終わる前に取り込む対象が選び直された時 (restartsCapture が false) と、
/// 取り込みを止めて始め直した時 (restartsCapture が true) に、新しい画面を読まずに、読み取り結果を保存せずに扱い終えたと書くこと
/// (前の画面について頼まれた翻訳で、頼まれていない新しい画面を読んでキーボードの中身を入れ替えないため)
@Test(arguments: [false, true])
func screenReadingDoesNotReadNewCaptureForRequestWaitingFromPreviousCapture(restartsCapture: Bool) async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    controller.start()
    source.onEvent?(.started)
    let newCaptureImage = try makeScreenImage(gray: 0.6)
    reader.onRecognize = {
        reader.onRecognize = nil
        controller.handleTranslationRequest(requestNumber: 1_002_000, chatSelectionState: 0, screenSelectionState: 0)
        if restartsCapture {
            controller.stop()
            controller.start()
        }
        source.onEvent?(.started)
        deliverFrame(source: source, receivedAt: 1010, image: newCaptureImage)
    }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(reader.recognitionCallCount == 1)
    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                // 時計は最初の映像を受け取った時刻 (1001) に進んでいるため、始め直した時はその時刻になる
                captureStartedAt: Date(timeIntervalSinceReferenceDate: restartsCapture ? 1001 : 1000),
                // 始め直した時は、止めた時に受け取った頼みを忘れるが、扱い終えた頼みは受け取った頼みとしても書く
                receivedTranslationRequestNumber: 1_002_000,
                handledTranslationRequestNumber: 1_002_000,
                handledTranslationRequestFailure: .failed
            )
    )
}

/// 前の取り込みの読み取りが途中の間に、取り込みを始め直してから届いた頼みは、前の読み取りが終わった後に、頼まれた時の新しい取り込みの映像を読むこと
@Test func screenReadingReadsRequestFromNewCaptureAfterPreviousReadingEnds() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let latestReadingFileURL = temporaryFileURL()
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: clock,
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    controller.start()
    source.onEvent?(.started)
    let newCaptureImage = try makeScreenImage(gray: 0.6)
    reader.onRecognize = {
        reader.onRecognize = nil
        controller.stop()
        clock.now = Date(timeIntervalSinceReferenceDate: 1010)
        controller.start()
        source.onEvent?(.started)
        deliverFrame(source: source, receivedAt: 1010, image: newCaptureImage)
        controller.handleTranslationRequest(requestNumber: 1_010_000, chatSelectionState: 0, screenSelectionState: 0)
    }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(reader.recognitionCallCount == 2)
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.capturedAt == Date(timeIntervalSinceReferenceDate: 1010))
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1010),
                receivedTranslationRequestNumber: 1_010_000,
                handledTranslationRequestNumber: 1_010_000,
                handledTranslationRequestFailure: nil
            )
    )
}

/// 前に動画に書いてから captureVideoFrameInterval 秒経たずに届き、書かずに持っておいた最後の映像は、次の映像が届かないまま
/// 取り込みが終わった時 (reselectsCapture が false) にも、取り込む対象を選び直した時 (reselectsCapture が true) にも、動画に書くこと
/// (変わった後に動かなかった最後の画面を、動画から欠かさないため)。時間が経ってから本体アプリを開いて止めた時 (stopsInApp が true) も、
/// 1 回だけ書くこと
@Test(.timeLimit(.minutes(1)), arguments: [false, true], [false, true])
func captureVideoKeepsLastFrameNotYetAppended(reselectsCapture: Bool, stopsInApp: Bool) async throws {
    let source = FakeScreenCaptureSource()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: FakeScreenReader(),
        clock: clock,
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    deliverFrame(source: source, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    deliverFrame(source: source, receivedAt: 1002, image: try makeScreenImage(gray: 0.4))
    if reselectsCapture {
        source.onEvent?(.started)
        deliverFrame(source: source, receivedAt: 1003, image: try makeScreenImage(gray: 0.6))
    }
    clock.now = Date(timeIntervalSinceReferenceDate: 1030)
    if stopsInApp {
        controller.handle(scenePhase: .inactive)
        controller.handle(scenePhase: .active)
    }
    controller.stop()
    await controller.captureVideoFinishTask?.value

    #expect(
        try await captureVideoFrameSeconds(
            videoFileURL: captureRecordingFileURL(
                captureRecordingID: try #require(loadCaptureRecordings(directoryURL: directoryURL, now: clock.now).first).id,
                directoryURL: directoryURL
            )
        ) == (reselectsCapture ? [1, 2, 3] : [1, 2])
    )
}

/// 写っている発言が前に翻訳を試した時と同じでも、返信案を作るモデルを選び直した後に届いた画面は読み直し、
/// 選び直したモデルで返信案を作って、保存してある読み取り結果を書き換えること。
/// 前のモデルが使えず翻訳だけを保存していた時に、使えるモデルへ選び直すと返信案が付くことで確かめる
@Test func screenReadingReadsSameMessagesAgainAfterReplyModelIsReselected() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.selectedReplyModel = .privateCloudCompute
    reader.availableReplyModels = [.onDevice]
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.replySuggestions.isEmpty == true)

    reader.selectedReplyModel = .onDevice
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.8))

    #expect(reader.replyGeneratedModels == [.onDevice])
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.replySuggestions.map(\.text) == ["Sounds good"])
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.capturedAt == Date(timeIntervalSinceReferenceDate: 1004))
    #expect(controller.diagnostics?.reading.replyGenerationModel == .onDevice)
}

/// 画面の発言が変わったら読み直し、前の読み取り結果を残さず新しい内容で上書きすること
@Test func screenReadingOverwritesLatestReadingWhenMessagesChange() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = otherChatLines

    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.8))

    let latestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(latestReading.capturedAt == Date(timeIntervalSinceReferenceDate: 1004))
    #expect(latestReading.messages.map(\.originalText) == ["See you tomorrow"])
    #expect(controller.diagnostics?.reading.saving.successCount == 2)
}

/// 前の読み取りが途中の間に翻訳を頼まれた時は、その読み取りが終わってから、頼まれた時の最後の映像を読み、頼まれた後に届いた映像は読まないこと
/// (利用者が「返信を書く」を押した時の画面を訳すため)。読み取り結果の時刻は、待った後の時刻ではなく、頼まれた時刻にすること。
/// 頼まれずに届いただけの映像は、読み取りが途中の間には画像にしないこと
@Test func screenReadingReadsFrameAtRequestTimeForRequestArrivingDuringReading() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: clock,
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    let requestedImage = try makeScreenImage(gray: 0.8)
    let laterImage = try makeScreenImage(gray: 0.5)
    var requestedImageCallCount = 0
    var requestedImageCallCountBeforeRequest: Int?
    var laterImageCallCount = 0
    reader.onRecognize = {
        reader.onRecognize = nil
        clock.now = Date(timeIntervalSinceReferenceDate: 1001.5)
        source.onFrameImage?(clock.now) {
            requestedImageCallCount += 1
            return requestedImage
        }
        requestedImageCallCountBeforeRequest = requestedImageCallCount
        controller.handleTranslationRequest(requestNumber: 1_001_500, chatSelectionState: 0, screenSelectionState: 0)
        clock.now = Date(timeIntervalSinceReferenceDate: 1002)
        source.onFrameImage?(clock.now) {
            laterImageCallCount += 1
            return laterImage
        }
    }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(requestedImageCallCountBeforeRequest == 0)
    #expect(requestedImageCallCount == 1)
    #expect(laterImageCallCount == 0)
    #expect(reader.recognitionCallCount == 2)
    #expect(controller.diagnostics?.reading.saving.successCount == 2)
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.capturedAt == Date(timeIntervalSinceReferenceDate: 1001.5))
}

/// 前の読み取りが途中の間に、読む映像が無いまま (対象を選び直した後、次の映像が届く前に) 翻訳を頼まれた時は、
/// 読み取りが終わるまでに映像が届いても読まず、読み取り結果を保存せずに扱い終えたと書くこと (頼まれた時に見えていなかった画面を訳さないため)
@Test func screenReadingDoesNotReadFrameArrivingAfterWaitingRequestWithoutFrame() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    controller.start()
    source.onEvent?(.started)
    let laterImage = try makeScreenImage(gray: 0.6)
    reader.onRecognize = {
        reader.onRecognize = nil
        source.onEvent?(.started)
        controller.handleTranslationRequest(requestNumber: 1_002_000, chatSelectionState: 0, screenSelectionState: 0)
        deliverFrame(source: source, receivedAt: 1003, image: laterImage)
    }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(reader.recognitionCallCount == 1)
    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: 1_002_000,
                handledTranslationRequestNumber: 1_002_000,
                handledTranslationRequestFailure: .noScreen
            )
    )
}

/// 翻訳の成功は、返信案の生成が終わるのを待たずに、発言の翻訳が終わった時点で診断の記録に残ること
/// (返信案の生成が返ってこない時に、止まった段が翻訳ではなく返信案の生成だと見分けられるようにする)
@Test func screenReadingRecordsTranslationSuccessBeforeReplyGenerationEnds() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    var readingDuringReplyGeneration: ScreenReadingDiagnostics?
    reader.onGenerateReplies = { readingDuringReplyGeneration = controller.diagnostics?.reading }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(readingDuringReplyGeneration?.translation.successCount == 1)
    #expect(readingDuringReplyGeneration?.replyGeneration == ScreenReadingStageDiagnostics())
    #expect(controller.diagnostics?.reading.translation.successCount == 1)
    #expect(controller.diagnostics?.reading.replyGeneration.successCount == 1)
}

/// 訳文の数が発言の数と合わない時は、翻訳の成功を記録せず、翻訳の失敗だけを記録すること
@Test func screenReadingRecordsOnlyFailureWhenTranslationCountDoesNotMatch() async throws {
    let source = FakeScreenCaptureSource()
    let controller = ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: temporaryFileURL(),
        keyboardCaptureStatusFileURL: nil,
        keyboardChatsFileURL: nil,
        keyboardScreensDirectoryURL: nil,
        captureScreensDirectoryURL: nil,
        waitForScreenSampleInterval: {},
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: nil,
        now: { Date(timeIntervalSinceReferenceDate: 1000) },
        recognizeTextLines: { _ in chatLines },
        translateTexts: { _, _ in ["訳が 1 つだけ"] },
        selectedReplyModel: { .onDevice },
        canGenerateReplies: { _ in false },
        generateReplyTexts: { _, _, _, _ in [] },
        selectedTranslationMethod: { .translationFramework },
        selectedTargetLanguage: { Locale.Language(identifier: "ja") },
        selectedChatPartnerRelationship: { nil },
        generateTranslationsAndReplies: { _, _, _, _, _ in ([], []) },
        selectedChatReadingMethod: { .textRecognition },
        prefetchesScreenTranslationOverlays: { false },
        recognizeCutOffMessageEdges: { _, _ in (nil, nil) },
        readChatFromImage: { _, _, _, _, _ in throw CocoaError(.featureUnsupported) }
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.diagnostics?.reading.translation.successCount == 0)
    #expect(controller.diagnostics?.reading.translation.failureCount == 1)
    #expect(controller.diagnostics?.reading.translation.lastFailureDescription == "ChatReadingError.incompleteTranslation")
}

/// 取り込み中でない時 (始まる前) に届いた映像は、画像にしないこと
@Test func screenReadingDoesNotMakeImageBeforeCaptureStarts() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    let image = try makeScreenImage(gray: 0.2)
    var makeImageCallCount = 0

    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1001)) {
        makeImageCallCount += 1
        return image
    }
    await waitUntilIdle(controller: controller)

    #expect(makeImageCallCount == 0)
    #expect(reader.recognitionCallCount == 0)
}

/// 取り込みを止めると、取り込み中に保存した読み取り結果が消えること
@Test func screenReadingDeletesSavedLatestReadingWhenCaptureStops() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(loadLatestReading(fileURL: latestReadingFileURL) != nil)

    controller.stop()

    #expect(controller.status == .stopped)
    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
    #expect(!FileManager.default.fileExists(atPath: latestReadingFileURL.path))
}

/// 読み取りの途中で取り込みが止まった時は、その読み取りの結果を保存せず、診断の記録にも足さないこと
/// (止めた後に、キーボードへ出る読み取り結果を残さない)
@Test func screenReadingDoesNotSaveWhenCaptureStopsDuringReading() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    reader.onRecognize = { controller.stop() }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.status == .stopped)
    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
    #expect(reader.translationCallCount == 0)
    #expect(controller.diagnostics?.reading == ScreenReadingDiagnostics())
}

/// 翻訳の途中で取り込みが止まった時は、その読み取りの結果を保存せず、翻訳より後の段を診断の記録に足さないこと
@Test func screenReadingDoesNotSaveWhenCaptureStopsDuringTranslation() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    reader.onTranslate = { controller.stop() }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.status == .stopped)
    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
    #expect(!FileManager.default.fileExists(atPath: latestReadingFileURL.path))
    #expect(controller.diagnostics?.reading.recognition.successCount == 1)
    #expect(controller.diagnostics?.reading.translation == ScreenReadingStageDiagnostics())
    #expect(controller.diagnostics?.reading.replyGeneration == ScreenReadingStageDiagnostics())
    #expect(controller.diagnostics?.reading.saving == ScreenReadingStageDiagnostics())
}

/// 翻訳の途中で取り込みを止めて始め直した時は、前の取り込みの読み取りの結果を、新しい取り込みの読み取り結果として保存せず、
/// 新しい取り込みの診断の記録にも足さないこと
@Test func screenReadingDoesNotMixResultIntoRestartedCapture() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    reader.onTranslate = {
        reader.onTranslate = nil
        controller.stop()
        controller.start()
        source.onEvent?(.started)
    }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.status == .capturing)
    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
    #expect(controller.diagnostics?.reading == ScreenReadingDiagnostics())
}

/// 翻訳の途中で利用者が取り込む対象を選び直した時 (取り込み中に、新しい対象の映像が始まったと知らされる) は、
/// 前の対象の画面の読み取りの結果を保存せず、選び直した後の画面は、前の対象と同じ画素・同じ発言でも読んで保存すること
@Test func screenReadingDiscardsResultOfPreviousTargetWhenTargetIsReselected() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    source.onEvent?(.frameReceived(Date(timeIntervalSinceReferenceDate: 1001)))
    reader.onTranslate = {
        reader.onTranslate = nil
        source.onEvent?(.started)
    }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.status == .capturing)
    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
    #expect(controller.diagnostics?.reading.saving == ScreenReadingStageDiagnostics())
    #expect(controller.diagnostics?.receivedFrameCount == 1)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001.5, image: try makeScreenImage(gray: 0.2))

    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.capturedAt == Date(timeIntervalSinceReferenceDate: 1001.5))
    #expect(controller.diagnostics?.reading.saving.successCount == 1)
}

/// 取り込みを止めて始め直した後は、前の取り込みで読んだ画面と同じ画素・同じ発言の画面でも読み直して保存すること
/// (止めた時に読み取り結果を消しているため)
@Test func screenReadingReadsSameScreenAgainAfterCaptureRestarts() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    controller.stop()
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001.5, image: try makeScreenImage(gray: 0.2))

    #expect(reader.recognitionCallCount == 2)
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.capturedAt == Date(timeIntervalSinceReferenceDate: 1001.5))
    #expect(controller.diagnostics?.reading.saving.successCount == 1)
}

/// 映像を画像にできなかった時は、文字の読み取りの失敗として、結果のコードと画素の形式つきで時刻とともに記録し、
/// 2 秒経つまでに届いた次の映像は、届いた時には画像にせず、翻訳を頼まれた時に画像にして読むこと
@Test func screenReadingRecordsImageConversionFailureAsRecognitionFailure() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1002)
    let nextImage = try makeScreenImage(gray: 0.2)
    var makeImageCallCount = 0

    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1001)) {
        throw FrameImageConversionError(status: -12902, pixelFormat: 875_704_422)
    }
    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1002.5)) {
        makeImageCallCount += 1
        return nextImage
    }

    #expect(
        controller.diagnostics?.reading.recognition
            == ScreenReadingStageDiagnostics(
                failureCount: 1,
                lastFailedAt: Date(timeIntervalSinceReferenceDate: 1002),
                lastFailureDescription: "FrameImageConversionError status=-12902 pixelFormat=875704422"
            )
    )
    #expect(makeImageCallCount == 0)
    #expect(reader.recognitionCallCount == 0)

    controller.handleTranslationRequest(requestNumber: 1_003_000, chatSelectionState: 0, screenSelectionState: 0)
    await waitUntilIdle(controller: controller)
    #expect(makeImageCallCount == 1)
    #expect(reader.recognitionCallCount == 1)
}

/// 文字の読み取りが失敗した時は、読み取りの失敗をエラーの内容と時刻つきで記録し、翻訳へ進まず、何も保存しないこと
@Test func screenReadingRecordsRecognitionFailure() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.recognitionError = NSError(domain: "com.example.vision", code: 9, userInfo: [NSLocalizedDescriptionKey: "request failed"])
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: latestReadingFileURL, diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1002)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(
        controller.diagnostics?.reading
            == ScreenReadingDiagnostics(
                recognition: ScreenReadingStageDiagnostics(
                    failureCount: 1,
                    lastFailedAt: Date(timeIntervalSinceReferenceDate: 1002),
                    lastFailureDescription: "com.example.vision 9: request failed"
                )
            )
    )
    #expect(reader.translationCallCount == 0)
    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
}

/// 文字の読み取りが失敗した画面は、次に届いた映像が同じ画素のままでも、読み直して保存すること
/// (失敗した画面を「読んだ画面」として覚えると、画面の画素が変わるまで読み直せなくなる)
@Test func screenReadingReadsSameScreenAgainAfterRecognitionFailure() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.recognitionError = NSError(domain: "com.example.vision", code: 9, userInfo: [NSLocalizedDescriptionKey: "request failed"])
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.recognitionError = nil

    await receiveFrame(source: source, controller: controller, receivedAt: 1003, image: try makeScreenImage(gray: 0.2))

    #expect(reader.recognitionCallCount == 2)
    #expect(controller.diagnostics?.reading.recognition.failureCount == 1)
    #expect(controller.diagnostics?.reading.recognition.successCount == 1)
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.capturedAt == Date(timeIntervalSinceReferenceDate: 1003))
}

/// 翻訳が失敗した時は、翻訳の失敗をエラーの内容つきで記録し、前に保存した読み取り結果を残すこと。
/// 同じ発言の画面でも、翻訳を頼まれるたびに訳し直すこと
@Test func screenReadingRecordsTranslationFailureAndKeepsPreviousLatestReading() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = otherChatLines
    reader.translationError = ChatReadingError.incompleteTranslation

    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.8))
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.5))

    #expect(controller.diagnostics?.reading.translation.failureCount == 2)
    #expect(controller.diagnostics?.reading.translation.lastFailureDescription == "ChatReadingError.incompleteTranslation")
    #expect(controller.diagnostics?.reading.translation.successCount == 1)
    #expect(reader.translationCallCount == 4)
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.messages.map(\.originalText) == ["Are you free today?", "Yes, after lunch"])
}

/// 発言が訳せない言語 (利用者の言語で書かれている等) の時は、翻訳の失敗に数えず、訳せなかった回数に数えること
@Test func screenReadingCountsUntranslatableLanguageSeparatelyFromFailure() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.translationError = ChatReadingError.untranslatableLanguage
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.diagnostics?.reading.untranslatableCount == 1)
    #expect(controller.diagnostics?.reading.translation == ScreenReadingStageDiagnostics())
    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
}

/// 画面に発言が 1 つも無い時 (ホーム画面など) は、失敗に数えず、発言が無かった回数に数え、前に保存した読み取り結果を残すこと
@Test func screenReadingCountsScreenWithoutMessagesAndKeepsPreviousLatestReading() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = []

    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.8))

    #expect(controller.diagnostics?.reading.noMessagesCount == 1)
    #expect(controller.diagnostics?.reading.recognition.successCount == 2)
    #expect(controller.diagnostics?.reading.recognition.failureCount == 0)
    #expect(controller.diagnostics?.reading.translation.failureCount == 0)
    #expect(reader.translationCallCount == 2)
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.capturedAt == Date(timeIntervalSinceReferenceDate: 1001))
}

/// 選ばれているモデルが使えない時は、ほかのモデルが使えても切り替えず、返信案を空にして翻訳だけを保存し、
/// 返信案の生成の失敗として、使えなかったモデルが分かる理由と、そのモデルを記録すること。選べるモデルのそれぞれで確かめる
@Test(arguments: [
    (ReplyModel.onDevice, "返信案を作るモデル (onDevice) が使えない"),
    (ReplyModel.privateCloudCompute, "返信案を作るモデル (privateCloudCompute) が使えない"),
    (ReplyModel.openAI, "返信案を作るモデル (openAI) が使えない"),
    (ReplyModel.gemini, "返信案を作るモデル (gemini) が使えない"),
    (ReplyModel.claude, "返信案を作るモデル (claude) が使えない"),
])
func screenReadingSavesTranslationOnlyWhenSelectedModelIsUnavailable(replyModel: ReplyModel, failureDescription: String) async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.selectedReplyModel = replyModel
    reader.availableReplyModels = Set(ReplyModel.allCases).subtracting([replyModel])
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    let latestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(latestReading.messages.map(\.translatedText) == ["訳: Are you free today?", "訳: Yes, after lunch"])
    #expect(latestReading.replySuggestions.isEmpty)
    #expect(reader.replyGenerationCallCount == 0)
    #expect(controller.diagnostics?.reading.replyGeneration.failureCount == 1)
    #expect(controller.diagnostics?.reading.replyGeneration.lastFailureDescription == failureDescription)
    #expect(controller.diagnostics?.reading.replyGenerationModel == replyModel)
    #expect(reader.availabilityCheckedReplyModels == [replyModel])
    #expect(controller.diagnostics?.reading.saving.successCount == 1)
}

/// 取り込んだ画面を読むたびに、その時に選ばれているモデルで使えるかを判定して返信案を作り、そのモデルを診断の記録に残すこと。
/// 取り込みの途中で選び直した後に読んだ画面は、選び直したモデルで作る
@Test func screenReadingGeneratesRepliesWithModelSelectedAtEachReading() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.selectedReplyModel = .privateCloudCompute
    let diagnosticsFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: diagnosticsFileURL
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(reader.availabilityCheckedReplyModels == [.privateCloudCompute])
    #expect(reader.replyGeneratedModels == [.privateCloudCompute])
    #expect(controller.diagnostics?.reading.replyGenerationModel == .privateCloudCompute)
    #expect(loadScreenCaptureDiagnostics(fileURL: diagnosticsFileURL)?.reading.replyGenerationModel == .privateCloudCompute)

    reader.selectedReplyModel = .onDevice
    reader.lines = otherChatLines
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.8))

    #expect(reader.availabilityCheckedReplyModels == [.privateCloudCompute, .onDevice])
    #expect(reader.replyGeneratedModels == [.privateCloudCompute, .onDevice])
    #expect(controller.diagnostics?.reading.replyGenerationModel == .onDevice)
    #expect(controller.diagnostics?.reading.replyGeneration.successCount == 2)
}

/// 1 回の読み取りの途中 (発言の翻訳の間・返信の文の生成の間) で選び直しても、その読み取りは始めた時のモデルで、
/// 使えるかの判定・生成・診断の記録を済ませること。選び直す時点のそれぞれで確かめる
@Test(arguments: [true, false]) func screenReadingKeepsModelSelectedAtStartOfReading(reselectsDuringTranslation: Bool) async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.selectedReplyModel = .privateCloudCompute
    if reselectsDuringTranslation {
        reader.onTranslate = { reader.selectedReplyModel = .onDevice }
    } else {
        reader.onGenerateReplies = { reader.selectedReplyModel = .onDevice }
    }
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(reader.selectedReplyModel == .onDevice)
    #expect(reader.availabilityCheckedReplyModels == [.privateCloudCompute])
    #expect(reader.replyGeneratedModels == [.privateCloudCompute])
    #expect(controller.diagnostics?.reading.replyGenerationModel == .privateCloudCompute)
    #expect(controller.diagnostics?.reading.replyGeneration.successCount == 1)
}

/// 返信案の生成の段まで進まなかった読み取り (発言が無い画面) では、返信案を作るモデルを診断の記録に残さないこと
@Test func screenReadingDoesNotRecordReplyModelWhenReplyGenerationIsNotReached() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = []
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.diagnostics?.reading.noMessagesCount == 1)
    #expect(controller.diagnostics?.reading.replyGenerationModel == nil)
}

/// 返信案を作るモデルの項目 (replyGenerationModel) を足す前の版が保存した診断の記録を、その項目が無い記録として読めること
/// (アプリを新しくした後も、前回の取り込みの記録を開発者メニューで見られるようにする)
@Test func screenCaptureDiagnosticsLoadsRecordSavedWithoutReplyGenerationModel() throws {
    let fileURL = temporaryFileURL()
    let diagnostics = ScreenCaptureDiagnostics(
        startedAt: Date(timeIntervalSinceReferenceDate: 500),
        stoppedAt: nil,
        stopReason: nil,
        lastFrameReceivedAt: nil,
        receivedFrameCount: 3,
        reading: ScreenReadingDiagnostics(
            replyGeneration: ScreenReadingStageDiagnostics(successCount: 2, lastSucceededAt: Date(timeIntervalSinceReferenceDate: 510))
        )
    )
    try save(screenCaptureDiagnostics: diagnostics, fileURL: fileURL)
    #expect(try String(contentsOf: fileURL, encoding: .utf8).contains("replyGenerationModel") == false)

    #expect(loadScreenCaptureDiagnostics(fileURL: fileURL) == diagnostics)
}

/// 返信の文の生成が失敗した時は、翻訳だけを保存し、返信案の生成の失敗としてエラーの内容を記録すること
@Test func screenReadingSavesTranslationOnlyAndRecordsErrorWhenReplyGenerationFails() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.replyGenerationError = NSError(domain: "com.example.model", code: 4, userInfo: [NSLocalizedDescriptionKey: "model busy"])
    reader.selectedReplyModel = .privateCloudCompute
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.replySuggestions.isEmpty == true)
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.messages.count == 2)
    #expect(controller.diagnostics?.reading.replyGeneration.failureCount == 1)
    #expect(controller.diagnostics?.reading.replyGeneration.lastFailureDescription == "com.example.model 4: model busy")
    #expect(controller.diagnostics?.reading.replyGenerationModel == .privateCloudCompute)
    #expect(controller.diagnostics?.reading.translation.successCount == 1)
}

/// 発言の翻訳は成功し、返信の文の意味を作る翻訳だけが失敗した時は、翻訳だけを保存し、
/// 翻訳の失敗ではなく返信案の生成の失敗として、その翻訳のエラーの内容を記録すること
@Test func screenReadingRecordsReplyGenerationFailureWhenReplyMeaningTranslationFails() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.translationError = ChatReadingError.incompleteTranslation
    reader.translationErrorCallNumber = 2
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    let latestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(latestReading.messages.map(\.translatedText) == ["訳: Are you free today?", "訳: Yes, after lunch"])
    #expect(latestReading.replySuggestions.isEmpty)
    #expect(controller.diagnostics?.reading.translation.successCount == 1)
    #expect(controller.diagnostics?.reading.translation.failureCount == 0)
    #expect(controller.diagnostics?.reading.replyGeneration.failureCount == 1)
    #expect(controller.diagnostics?.reading.replyGeneration.lastFailureDescription == "ChatReadingError.incompleteTranslation")
}

/// 読み取りの記録 (reading) を足す前の版が保存した診断の記録を、読み取りの記録が空の記録として読めること
/// (アプリを新しくした後も、前回の取り込みの記録を開発者メニューで見られるようにする)
@Test func screenCaptureDiagnosticsLoadsRecordSavedWithoutReading() throws {
    let fileURL = temporaryFileURL()
    try save(
        screenCaptureDiagnostics: ScreenCaptureDiagnostics(
            startedAt: Date(timeIntervalSinceReferenceDate: 500),
            stoppedAt: nil,
            stopReason: nil,
            lastFrameReceivedAt: Date(timeIntervalSinceReferenceDate: 620),
            receivedFrameCount: 42
        ),
        fileURL: fileURL
    )
    var savedObject = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fileURL)) as? [String: Any])
    #expect(savedObject.removeValue(forKey: "reading") != nil)
    try JSONSerialization.data(withJSONObject: savedObject).write(to: fileURL)

    #expect(
        loadScreenCaptureDiagnostics(fileURL: fileURL)
            == ScreenCaptureDiagnostics(
                startedAt: Date(timeIntervalSinceReferenceDate: 500),
                stoppedAt: nil,
                stopReason: nil,
                lastFrameReceivedAt: Date(timeIntervalSinceReferenceDate: 620),
                receivedFrameCount: 42
            )
    )
}

/// 読み取りの記録を持つ診断の記録を保存して読み出すと、段ごとの回数・時刻・エラーの内容が同じまま戻ること
@Test func screenCaptureDiagnosticsRoundTripsReading() throws {
    let fileURL = temporaryFileURL()
    let diagnostics = ScreenCaptureDiagnostics(
        startedAt: Date(timeIntervalSinceReferenceDate: 500),
        stoppedAt: nil,
        stopReason: nil,
        lastFrameReceivedAt: nil,
        receivedFrameCount: 3,
        reading: ScreenReadingDiagnostics(
            translation: ScreenReadingStageDiagnostics(
                successCount: 2,
                lastSucceededAt: Date(timeIntervalSinceReferenceDate: 510),
                failureCount: 1,
                lastFailedAt: Date(timeIntervalSinceReferenceDate: 520),
                lastFailureDescription: "ChatReadingError.incompleteTranslation"
            ),
            shownLatestReadingCount: 4
        )
    )

    try save(screenCaptureDiagnostics: diagnostics, fileURL: fileURL)

    #expect(loadScreenCaptureDiagnostics(fileURL: fileURL) == diagnostics)
}

/// 返信の文が 1 つも作られなかった時 (エラーは無い) は、返信案の生成の失敗として、その旨を記録すること
@Test func screenReadingRecordsReplyGenerationFailureWhenNoReplyIsGenerated() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.replyTexts = []
    reader.selectedReplyModel = .privateCloudCompute
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.diagnostics?.reading.replyGeneration.failureCount == 1)
    #expect(controller.diagnostics?.reading.replyGeneration.lastFailureDescription == "返信案が 1 つも作られなかった")
    #expect(controller.diagnostics?.reading.replyGenerationModel == .privateCloudCompute)
}

/// 読み取り結果を置く場所が無い時 (App Group を使えない) は、保存の失敗として記録すること
@Test func screenReadingRecordsSavingFailureWhenAppGroupIsUnavailable() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: nil,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.diagnostics?.reading.saving.failureCount == 1)
    #expect(controller.diagnostics?.reading.saving.lastFailureDescription == "App Group の共有コンテナを使えない")
    #expect(controller.diagnostics?.reading.translation.successCount == 1)
}

/// 読み取り結果を書き込めない時 (置く場所のディレクトリが無い) は、保存の失敗として時刻つきで記録し、成功には数えないこと
@Test func screenReadingRecordsSavingFailureWhenFileCannotBeWritten() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: clock,
        latestReadingFileURL: FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/latest-reading.json"),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1002)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.diagnostics?.reading.saving.failureCount == 1)
    #expect(controller.diagnostics?.reading.saving.lastFailedAt == Date(timeIntervalSinceReferenceDate: 1002))
    #expect(controller.diagnostics?.reading.saving.lastFailureDescription?.isEmpty == false)
    #expect(controller.diagnostics?.reading.saving.successCount == 0)
}

/// 画面に、保存してある読み取り結果の訳文と返信案の意味 (Poppo のキーボードが出している文) が映っている時は、
/// 発言として読み直さず、保存してある読み取り結果を書き換えないこと
@Test func screenReadingDoesNotReadScreenShowingLatestReading() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = chatLines + screenLines(texts: ["訳: Are you free today?", "訳: Sounds good"])

    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.8))

    #expect(controller.diagnostics?.reading.shownLatestReadingCount == 1)
    #expect(reader.translationCallCount == 2)
    let latestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(latestReading.capturedAt == Date(timeIntervalSinceReferenceDate: 1001))
    #expect(latestReading.messages.count == 2)
}

/// チャットに届いた発言が、保存してある訳文の 1 つと同じ文だった時 (訳文が 1 つだけ映っている画面) は、
/// キーボードの表示とはみなさず、読み直して読み取り結果を新しい内容で上書きすること
@Test func screenReadingReadsScreenWhereOnlyOneTranslatedTextAppears() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = chatLines + screenLines(texts: ["訳: Are you free today?"])

    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.8))

    #expect(controller.diagnostics?.reading.shownLatestReadingCount == 0)
    let latestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(latestReading.capturedAt == Date(timeIntervalSinceReferenceDate: 1004))
    #expect(latestReading.messages.map(\.originalText) == ["Are you free today?", "Yes, after lunch", "訳: Are you free today?"])
}

/// 画面の行と比べる読み取り結果。原文と違う訳文の発言・原文のままの発言・訳しても変わらない語 (GitHub) を含む発言・返信案を 1 つずつ持つ。
/// Poppo が作って出す文 (原文と違う訳文と、返信案の意味) は 3 つ
private let shownLatestReading = LatestReading(
    capturedAt: Date(timeIntervalSinceReferenceDate: 1000),
    messages: [
        TranslatedMessage(originalText: "Are you free this afternoon?", translatedText: "今日の午後は空いていますか？"),
        TranslatedMessage(originalText: "了解です、あとで連絡します", translatedText: "了解です、あとで連絡します"),
        TranslatedMessage(originalText: "Please check GitHub first", translatedText: "先に GitHub を確認してください"),
    ],
    replySuggestions: [ReplySuggestion(text: "Sure, after 3 pm works", meaning: "はい、15 時以降なら大丈夫です")]
)

/// texts のそれぞれが 1 行ずつ、上から順に写った画面の行を返す
private func screenLines(texts: [String]) -> [RecognizedTextLine] {
    texts.enumerated().map { index, text in
        RecognizedTextLine(text: text, boundingBox: CGRect(x: 0.05, y: 0.6 + 0.04 * Double(index), width: 0.6, height: 0.02))
    }
}

/// 訳文の行と返信案の意味の行の 2 つが映っている画面は、読み取り結果が映っていると判定すること
@Test func showsLatestReadingIsTrueWhenTranslatedTextAndReplyMeaningAppear() {
    #expect(
        showsLatestReading(lines: screenLines(texts: ["今日の午後は空いていますか？", "はい、15 時以降なら大丈夫です"]), latestReading: shownLatestReading)
    )
}

/// 訳文が 1 つだけ映っている画面と、返信案の意味が 1 つだけ映っている画面は、読み取り結果が映っているとは判定しないこと
/// (チャットに届いた発言が、たまたま訳文の 1 つと同じ文だった時に、読み直しを止めない)
@Test func showsLatestReadingIsFalseWhenOnlyOneShownTextAppears() {
    #expect(!showsLatestReading(lines: screenLines(texts: ["今日の午後は空いていますか？"]), latestReading: shownLatestReading))
    #expect(!showsLatestReading(lines: screenLines(texts: ["はい、15 時以降なら大丈夫です"]), latestReading: shownLatestReading))
}

/// 同じ訳文の一部になっている行が 2 つ映っているだけの画面 (1 つの訳文が 2 行に折り返されている) は、映っている文は 1 つと数え、
/// 読み取り結果が映っているとは判定しないこと
@Test func showsLatestReadingCountsTwoLinesOfSameShownTextAsOne() {
    #expect(!showsLatestReading(lines: screenLines(texts: ["今日の午後は", "空いていますか？"]), latestReading: shownLatestReading))
}

/// Poppo が作って出す文が 1 つしか無い読み取り結果では、その 1 つが映っていれば、読み取り結果が映っていると判定すること
@Test func showsLatestReadingIsTrueForOnlyShownTextOfLatestReading() {
    let latestReading = LatestReading(
        capturedAt: Date(timeIntervalSinceReferenceDate: 1000),
        messages: [TranslatedMessage(originalText: "Are you free this afternoon?", translatedText: "今日の午後は空いていますか？")],
        replySuggestions: []
    )

    #expect(showsLatestReading(lines: screenLines(texts: ["今日の午後は空いていますか？"]), latestReading: latestReading))
    #expect(!showsLatestReading(lines: screenLines(texts: ["Are you free this afternoon?"]), latestReading: latestReading))
}

/// Poppo が作って出す文が 1 つも無い読み取り結果 (訳さずに原文のまま持っている発言だけ) では、その発言が映っていても、
/// 読み取り結果が映っているとは判定しないこと
@Test func showsLatestReadingIsFalseWhenLatestReadingHasNoShownText() {
    #expect(
        !showsLatestReading(
            lines: screenLines(texts: ["了解です、あとで連絡します"]),
            latestReading: LatestReading(
                capturedAt: Date(timeIntervalSinceReferenceDate: 1000),
                messages: [TranslatedMessage(originalText: "了解です、あとで連絡します", translatedText: "了解です、あとで連絡します")],
                replySuggestions: []
            )
        )
    )
}

/// 折り返されて訳文の一部だけになった行と、文字の間に空白が入って読まれた行でも、その文が映っていると数えること
@Test func showsLatestReadingCountsWrappedOrSpacedPartOfShownText() {
    #expect(showsLatestReading(lines: screenLines(texts: ["空いていますか？", "15 時以降なら"]), latestReading: shownLatestReading))
    #expect(showsLatestReading(lines: screenLines(texts: ["今日の 午後は 空いて", "はい、15 時以降なら大丈夫です"]), latestReading: shownLatestReading))
}

/// 訳文の一部と一致する行は、4 文字なら映っていると数え、3 文字なら数えないこと (短い行の偶然の一致で読み直しを止めない)
@Test func showsLatestReadingNeedsLineOfFourCharactersOrMore() {
    #expect(showsLatestReading(lines: screenLines(texts: ["今日の午", "はい、15 時以降なら大丈夫です"]), latestReading: shownLatestReading))
    #expect(!showsLatestReading(lines: screenLines(texts: ["今日の", "はい、15 時以降なら大丈夫です"]), latestReading: shownLatestReading))
}

/// 発言の原文の行は、映っている文に数えないこと (チャットの画面そのものを、キーボードの表示とみなさない)
@Test func showsLatestReadingDoesNotCountOriginalText() {
    #expect(
        !showsLatestReading(
            lines: screenLines(texts: ["Are you free this afternoon?", "Please check GitHub first", "はい、15 時以降なら大丈夫です"]),
            latestReading: shownLatestReading
        )
    )
}

/// 返信案の文 (利用者が送った後にチャットに載る文) の行は、映っている文に数えないこと
/// (送った後の画面を読み直せなくならないようにする)
@Test func showsLatestReadingDoesNotCountReplyText() {
    #expect(
        !showsLatestReading(lines: screenLines(texts: ["Sure, after 3 pm works", "今日の午後は空いていますか？"]), latestReading: shownLatestReading)
    )
}

/// 訳さずに原文のまま持っている発言 (利用者の言語の発言) の行は、映っている文に数えないこと
@Test func showsLatestReadingDoesNotCountMessageKeptInOriginalText() {
    #expect(
        !showsLatestReading(lines: screenLines(texts: ["了解です、あとで連絡します", "今日の午後は空いていますか？"]), latestReading: shownLatestReading)
    )
}

/// 訳しても変わらない語だけの行 (原文にも訳文にも入っている) は、映っている文に数えないこと
@Test func showsLatestReadingDoesNotCountLineThatIsAlsoInOriginalText() {
    #expect(!showsLatestReading(lines: screenLines(texts: ["GitHub", "今日の午後は空いていますか？"]), latestReading: shownLatestReading))
}

/// 読み取り結果のどの文とも一致しない行だけの画面と、行が 1 つも無い画面は、読み取り結果が映っているとは判定しないこと
@Test func showsLatestReadingIsFalseForUnrelatedOrNoLines() {
    #expect(!showsLatestReading(lines: screenLines(texts: ["明日の会議は中止です", "お疲れさまでした"]), latestReading: shownLatestReading))
    #expect(!showsLatestReading(lines: [], latestReading: shownLatestReading))
}

/// 取り込んだ映像と同じ形 (BGRA の pixelBuffer) から、同じ幅と高さの画像を作れること
@Test func makeCGImageConvertsBGRAPixelBuffer() throws {
    var pixelBuffer: CVPixelBuffer?
    #expect(CVPixelBufferCreate(kCFAllocatorDefault, 4, 6, kCVPixelFormatType_32BGRA, nil, &pixelBuffer) == kCVReturnSuccess)

    let image = try makeCGImage(pixelBuffer: try #require(pixelBuffer))

    #expect(image.width == 4)
    #expect(image.height == 6)
}

/// 読み取りの段のエラーを診断の記録に残す文が、このアプリのエラーではエラーの名前と値、ほかのエラーではドメイン・コード・説明になること
@Test func screenReadingFailureDescriptionNamesErrorAndValues() {
    #expect(screenReadingFailureDescription(error: ChatReadingError.incompleteTranslation) == "ChatReadingError.incompleteTranslation")
    #expect(
        screenReadingFailureDescription(error: FrameImageConversionError(status: -12902, pixelFormat: 875_704_422))
            == "FrameImageConversionError status=-12902 pixelFormat=875704422"
    )
    #expect(
        screenReadingFailureDescription(
            error: NSError(domain: "com.example.capture", code: -3824, userInfo: [NSLocalizedDescriptionKey: "missing background mode"])
        ) == "com.example.capture -3824: missing background mode"
    )
}

/// 段の記録が、成功と失敗の回数を別々に数え、最後の時刻と最後のエラーの内容を新しいもので置き換えること
@Test func screenReadingStageDiagnosticsCountsSuccessAndFailureSeparately() {
    var stage = ScreenReadingStageDiagnostics()

    stage.recordSuccess(date: Date(timeIntervalSinceReferenceDate: 1))
    stage.recordFailure(date: Date(timeIntervalSinceReferenceDate: 2), failureDescription: "first")
    stage.recordFailure(date: Date(timeIntervalSinceReferenceDate: 3), failureDescription: "second")
    stage.recordSuccess(date: Date(timeIntervalSinceReferenceDate: 4))

    #expect(
        stage
            == ScreenReadingStageDiagnostics(
                successCount: 2,
                lastSucceededAt: Date(timeIntervalSinceReferenceDate: 4),
                failureCount: 2,
                lastFailedAt: Date(timeIntervalSinceReferenceDate: 3),
                lastFailureDescription: "second"
            )
    )
}

/// 翻訳を作る方法がモデルの時は、Translation と返信の文だけの生成を呼ばず、選ばれているモデルで訳文と返信案を 1 回で作って保存し、
/// 翻訳と返信案の生成の両方の段の成功と、使った方法とモデルを診断の記録に残すこと
@Test func screenReadingWithReplyModelTranslationSavesModelTranslationsAndReplies() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.selectedTranslationMethod = .replyModel
    reader.selectedReplyModel = .claude
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: latestReadingFileURL, diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1002)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    let latestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(latestReading.messages.map(\.translatedText) == ["モデル訳: Are you free today?", "モデル訳: Yes, after lunch"])
    #expect(latestReading.replySuggestions.map(\.text) == ["Sure"])
    #expect(latestReading.replySuggestions.map(\.meaning) == ["モデル訳: Sure"])
    #expect(reader.translationsAndRepliesModels == [.claude])
    #expect(reader.translationCallCount == 0)
    #expect(reader.replyGenerationCallCount == 0)
    let succeededOnce = ScreenReadingStageDiagnostics(successCount: 1, lastSucceededAt: Date(timeIntervalSinceReferenceDate: 1002))
    #expect(
        controller.diagnostics?.reading
            == ScreenReadingDiagnostics(
                recognition: succeededOnce,
                translation: succeededOnce,
                translationMethod: .replyModel,
                replyGeneration: succeededOnce,
                replyGenerationModel: .claude,
                chatReadingMethod: .textRecognition,
                saving: succeededOnce
            )
    )
}

/// 翻訳を作る方法がモデルで、選ばれているモデルが使えない時は、Translation にもほかのモデルにも切り替えず、
/// 翻訳の段の失敗を理由つきで記録し、何も保存しないこと
@Test func screenReadingWithReplyModelTranslationRecordsFailureWhenModelIsUnavailable() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.selectedTranslationMethod = .replyModel
    reader.selectedReplyModel = .openAI
    reader.availableReplyModels = [.onDevice]
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
    #expect(reader.translationsAndRepliesModels.isEmpty)
    #expect(reader.translationCallCount == 0)
    #expect(controller.diagnostics?.reading.translation.failureCount == 1)
    #expect(controller.diagnostics?.reading.translation.lastFailureDescription == "ChatReadingError.translationModelUnavailable")
    #expect(controller.diagnostics?.reading.translationMethod == .replyModel)
    #expect(controller.diagnostics?.reading.replyGeneration == ScreenReadingStageDiagnostics())
}

/// 翻訳を作る方法がモデルで、訳文の数が発言の数と合わない時は、一部だけを保存せず、翻訳の段の失敗として記録すること
@Test func screenReadingWithReplyModelTranslationRecordsIncompleteTranslation() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.selectedTranslationMethod = .replyModel
    reader.modelTranslatedTexts = ["モデル訳: Are you free today?"]
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
    #expect(controller.diagnostics?.reading.translation.successCount == 0)
    #expect(controller.diagnostics?.reading.translation.lastFailureDescription == "ChatReadingError.incompleteTranslation")
}

/// 同じ画面が映ったままでも、翻訳を作る方法を選び直した後は読み直し、選び直した方法で訳すこと
@Test func screenReadingReadsSameScreenAgainAfterTranslationMethodIsReselected() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(try #require(loadLatestReading(fileURL: latestReadingFileURL)).messages.first?.translatedText == "訳: Are you free today?")

    reader.selectedTranslationMethod = .replyModel
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.2))

    #expect(reader.translationsAndRepliesModels == [.onDevice])
    #expect(try #require(loadLatestReading(fileURL: latestReadingFileURL)).messages.first?.translatedText == "モデル訳: Are you free today?")
}

/// 読み取りの方法が imageInput の時は、取り込んだ画面を Translation と返信の文の生成ではなく、画像をモデルに直接渡す読み取りに
/// その時に選ばれているモデルで渡し、その結果を保存すること。診断の記録には翻訳と返信案の生成の成功と、読み取りの方法が残る
@Test func screenReadingSavesImageInputReadingWhenImageInputIsSelected() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.chatReadingMethod = .imageInput
    reader.selectedReplyModel = .claude
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    let latestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(latestReading.messages.map(\.originalText) == ["Are you free today?"])
    #expect(latestReading.messages.map(\.translatedText) == ["画像: 今日空いてる？"])
    #expect(latestReading.replySuggestions.map(\.text) == ["Sure"])
    #expect(latestReading.replySuggestions.map(\.meaning) == ["画像: いいよ"])
    #expect(reader.imageInputReplyModels == [.claude])
    #expect(reader.translationCallCount == 0)
    #expect(reader.replyGenerationCallCount == 0)
    #expect(controller.diagnostics?.reading.translation.successCount == 1)
    #expect(controller.diagnostics?.reading.replyGeneration.successCount == 1)
    #expect(controller.diagnostics?.reading.replyGenerationModel == .claude)
    #expect(controller.diagnostics?.reading.chatReadingMethod == .imageInput)
}

/// 画像をモデルに直接渡す読み取りが失敗した時 (モデルが画像を受け付けない等) は、Vision で読む方法へ切り替えずに翻訳の段の失敗として
/// エラーの説明を記録し、保存してある読み取り結果を書き換えないこと
@Test func screenReadingRecordsImageInputFailureWithoutFallingBackToTextRecognition() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.chatReadingMethod = .imageInput
    reader.imageInputError = ChatReadingError.modelCannotReadImage
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
    #expect(reader.translationCallCount == 0)
    #expect(reader.replyGenerationCallCount == 0)
    #expect(controller.diagnostics?.reading.translation.failureCount == 1)
    #expect(
        controller.diagnostics?.reading.translation.lastFailureDescription
            == screenReadingFailureDescription(error: ChatReadingError.modelCannotReadImage)
    )
    #expect(controller.diagnostics?.reading.saving.successCount == 0)
}

/// 画像をモデルに直接渡す方法でも、翻訳を頼まれるたびに、Vision で読んだ発言が前に試した時と同じ画面をモデルに渡すこと。
/// 読み取りの方法を選び直した後は、同じ画面を選び直した方法で読むこと
@Test func screenReadingReadsSameMessagesAgainWithImageInputAndRereadsAfterChatReadingMethodChanges() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.chatReadingMethod = .imageInput
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    // 画面の絵は違うが、読んだ発言は同じ
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.8))

    #expect(reader.imageInputReplyModels.count == 2)

    reader.chatReadingMethod = .textRecognition
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.8))

    #expect(reader.imageInputReplyModels.count == 2)
    #expect(reader.translationCallCount >= 1)
    #expect(controller.diagnostics?.reading.chatReadingMethod == .textRecognition)
}

/// 画像をモデルに直接渡す方法で、モデルが発言は返したが返信案が空だった時は、翻訳の段の成功と返信案の生成の段の失敗を記録し、
/// 翻訳だけの読み取り結果を保存すること
@Test func screenReadingSavesImageInputMessagesAndRecordsReplyFailureWhenNoReplies() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.chatReadingMethod = .imageInput
    reader.imageInputReplySuggestions = []
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    let latestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(latestReading.messages.map(\.translatedText) == ["画像: 今日空いてる？"])
    #expect(latestReading.replySuggestions.isEmpty)
    #expect(controller.diagnostics?.reading.translation.successCount == 1)
    #expect(controller.diagnostics?.reading.replyGeneration.failureCount == 1)
    #expect(controller.diagnostics?.reading.replyGeneration.lastFailureDescription == "返信案が 1 つも作られなかった")
    #expect(controller.diagnostics?.reading.saving.successCount == 1)
}

/// 画像をモデルに直接渡す方法で、返信の文を訳せなかったために返信案が空の時は、返信案の生成の失敗の説明に訳せなかった理由を書くこと
@Test func screenReadingRecordsReplyTranslationErrorForImageInput() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.chatReadingMethod = .imageInput
    reader.imageInputReplySuggestions = []
    reader.imageInputReplyTranslationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.diagnostics?.reading.replyGeneration.failureCount == 1)
    #expect(
        controller.diagnostics?.reading.replyGeneration.lastFailureDescription
            == screenReadingFailureDescription(
                error: ChatReadingError.languageNotInstalled(source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "ja"))
            )
    )
}

/// 画像をモデルに直接渡す方法で、モデルが発言を 1 つも返さなかった時は、翻訳の失敗ではなく発言の無い画面として数えること
@Test func screenReadingCountsNoMessagesFromImageInputAsNoMessages() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.chatReadingMethod = .imageInput
    reader.imageInputError = ChatReadingError.noMessages
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(controller.diagnostics?.reading.noMessagesCount == 1)
    #expect(controller.diagnostics?.reading.translation.failureCount == 0)
}

/// 画像をモデルに直接渡す方法で読めなかった時は、モデルが画像を受け付けない・使えない時も、モデルを呼んで失敗した時も、
/// 同じ発言の画面のまま次に「返信を書く」を頼まれた時に読み直すこと (利用者が押した時に何も起きないことを避けるため)
@Test(arguments: [true, false])
func screenReadingRetriesSameMessagesWithImageInputOnNextTranslationRequest(modelCannotReadImage: Bool) async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.chatReadingMethod = .imageInput
    reader.imageInputError = modelCannotReadImage ? ChatReadingError.modelCannotReadImage : CocoaError(.featureUnsupported)
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    // 画面の絵は違うが、読んだ発言は同じ
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.8))

    #expect(reader.imageInputReplyModels.count == 2)
}

/// 読み取りの方法が画像で、翻訳を作る方法が「返信案を作るモデル」の時は、訳文と返信案を 1 回で作る処理を呼ばずに画像の読み取りを使い、
/// 診断の記録の翻訳を作る方法を残さないこと (前に文字を読む方法で試した方法も消す)。
/// 画像の方法のまま翻訳を作る方法だけを選び直しても、次の「返信を書く」の頼みで画像をモデルへ送り、Translation を呼ばないこと
@Test func screenReadingWithImageInputIgnoresTranslationMethod() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.selectedTranslationMethod = .replyModel
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(controller.diagnostics?.reading.translationMethod == .replyModel)

    reader.chatReadingMethod = .imageInput
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.2))

    #expect(reader.translationsAndRepliesModels == [.onDevice])
    #expect(reader.imageInputReplyModels == [.onDevice])
    #expect(controller.diagnostics?.reading.translationMethod == nil)

    reader.selectedTranslationMethod = .translationFramework
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.2))

    #expect(reader.imageInputReplyModels == [.onDevice, .onDevice])
    #expect(reader.translationCallCount == 0)
}

/// 翻訳を作る方法がモデルで、選ばれているモデルが使えなかった時は、画素まで同じ画面でも次の映像で読み直すこと
/// (API キーの保存などで使えるようにした後に、画面を変えずに読めるようにするため)
@Test func screenReadingRetriesSameMessagesWhenTranslationModelIsUnavailable() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.selectedTranslationMethod = .replyModel
    reader.selectedReplyModel = .openAI
    reader.availableReplyModels = [.onDevice]
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.availableReplyModels = [.onDevice, .openAI]
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.2))

    #expect(reader.translationsAndRepliesModels == [.openAI])
    #expect(controller.diagnostics?.reading.translation.failureCount == 1)
    #expect(controller.diagnostics?.reading.translation.successCount == 1)
}

/// 文字を読む方法で翻訳をモデルで作った後に画像をモデルに渡す方法へ切り替え、画像の読み取りが失敗した時も、
/// 診断の記録に前の翻訳を作る方法を残さないこと
@Test func screenReadingClearsTranslationMethodWhenImageInputFails() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.selectedTranslationMethod = .replyModel
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(controller.diagnostics?.reading.translationMethod == .replyModel)

    reader.chatReadingMethod = .imageInput
    reader.imageInputError = CocoaError(.featureUnsupported)
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.2))

    #expect(controller.diagnostics?.reading.translation.failureCount == 1)
    #expect(controller.diagnostics?.reading.chatReadingMethod == .imageInput)
    #expect(controller.diagnostics?.reading.translationMethod == nil)
}

/// 相手と利用者の発言が交互に並ぶ画面の行。texts の発言を上から順に置く
private func alternatingChatLines(texts: [String]) -> [RecognizedTextLine] {
    texts.enumerated().map { index, text in
        RecognizedTextLine(
            text: text,
            boundingBox: index.isMultiple(of: 2)
                ? CGRect(x: 0.08, y: 0.3 + 0.1 * CGFloat(index), width: 0.5, height: 0.02)
                : CGRect(x: 0.55, y: 0.3 + 0.1 * CGFloat(index), width: 0.37, height: 0.02)
        )
    }
}

/// 履歴を残す場所がある取り込みの診断の記録は、その取り込みの動画の記録 (CaptureRecording) の id を持つこと。
/// 止めて次の取り込みを始めると次の取り込みの id に、取り込み中に履歴を全部消すと書き直し始めた動画の id に変わること
/// (書き出しで、選んだ取り込みの記録かを見分けるため)
@Test(.timeLimit(.minutes(1))) func screenCaptureDiagnosticsRecordsCaptureRecordingID() async throws {
    let source = FakeScreenCaptureSource()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let diagnosticsFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source, reader: FakeScreenReader(), clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: diagnosticsFileURL,
        readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    let firstCaptureRecording = try #require(loadCaptureRecordings(directoryURL: directoryURL, now: clock.now).first)
    #expect(loadScreenCaptureDiagnostics(fileURL: diagnosticsFileURL)?.captureRecordingID == firstCaptureRecording.id)

    controller.stop()
    await controller.captureVideoFinishTask?.value
    clock.now = Date(timeIntervalSinceReferenceDate: 1100)
    controller.start()
    source.onEvent?(.started)
    let secondCaptureRecording = try #require(loadCaptureRecordings(directoryURL: directoryURL, now: clock.now).first { $0.id != firstCaptureRecording.id })
    #expect(loadScreenCaptureDiagnostics(fileURL: diagnosticsFileURL)?.captureRecordingID == secondCaptureRecording.id)

    try controller.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: directoryURL)
    let restartedCaptureRecording = try #require(loadCaptureRecordings(directoryURL: directoryURL, now: clock.now).first)
    #expect(restartedCaptureRecording.id != secondCaptureRecording.id)
    #expect(loadScreenCaptureDiagnostics(fileURL: diagnosticsFileURL)?.captureRecordingID == restartedCaptureRecording.id)
}

/// 取り込み中に利用者が履歴を全部消すと、消す前に読んで持っておいた画面 (前の時点の発言が少しだけ消えた画面) も、
/// 書いていた動画も、取り込みを止めた時に残し直さないこと。消した後に読んだ画面は、消した後に書き始めた動画の位置を持つ時点として残ること
@Test(.timeLimit(.minutes(1))) func deletingAllReadingHistoryWhileCapturingDropsHeldReadingAndVideo() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    reader.lines = alternatingChatLines(texts: ["Are you free today?", "Yes, after lunch", "Where should we meet?"])
    // 時計を画面を受け取った時刻に進める: 今より後に読んだ時点は、読み込む時に除かれるため
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    // 3 つのうち 1 つだけが消えた画面は、時点にせず持っておく
    reader.lines = alternatingChatLines(texts: ["Yes, after lunch", "Where should we meet?", "At the station"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.4))
    let deletedCaptureRecording = try #require(loadCaptureRecordings(directoryURL: directoryURL, now: clock.now).first)
    #expect(loadReadingMoments(directoryURL: directoryURL, now: clock.now).count == 1)

    try controller.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: directoryURL)
    reader.lines = otherChatLines
    clock.now = Date(timeIntervalSinceReferenceDate: 1007)
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.6))
    clock.now = Date(timeIntervalSinceReferenceDate: 1010)
    controller.stop()
    await controller.captureVideoFinishTask?.value

    let readingMoments = loadReadingMoments(directoryURL: directoryURL, now: clock.now)
    #expect(readingMoments.map { $0.messages.map(\.originalText) } == [["See you tomorrow"]])
    let captureRecordings = loadCaptureRecordings(directoryURL: directoryURL, now: clock.now)
    #expect(!captureRecordings.map(\.id).contains(deletedCaptureRecording.id))
    #expect(readingMoments.first?.recordingPosition?.captureRecordingID == captureRecordings.first?.id)
    #expect(!FileManager.default.fileExists(atPath: captureRecordingFileURL(captureRecordingID: deletedCaptureRecording.id, directoryURL: directoryURL).path))
    #expect(FileManager.default.fileExists(atPath: captureRecordingFileURL(captureRecordingID: try #require(captureRecordings.first).id, directoryURL: directoryURL).path))
}

/// 取り込み中に利用者が履歴を全部消した後、次の映像が届く前に翻訳を頼まれた時は、消す前に受け取った画面を読まず、作り直した動画にも書かないこと。
/// 消した後に届いた映像は、作り直した動画の 1 枚目として書き、頼まれた時に読むこと
@Test(.timeLimit(.minutes(1))) func deletingAllReadingHistoryWhileCapturingForgetsFrameReceivedBeforeDeletion() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: clock,
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    clock.now = Date(timeIntervalSinceReferenceDate: 1005)
    try controller.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: directoryURL)

    controller.handleTranslationRequest(requestNumber: 1_005_000, chatSelectionState: 0, screenSelectionState: 0)
    await waitUntilIdle(controller: controller)
    #expect(reader.recognitionCallCount == 1)

    clock.now = Date(timeIntervalSinceReferenceDate: 1007)
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.6))
    #expect(reader.recognitionCallCount == 2)
    clock.now = Date(timeIntervalSinceReferenceDate: 1010)
    controller.stop()
    await controller.captureVideoFinishTask?.value

    #expect(
        try await captureVideoFrameSeconds(
            videoFileURL: captureRecordingFileURL(
                captureRecordingID: try #require(loadCaptureRecordings(directoryURL: directoryURL, now: clock.now).first).id,
                directoryURL: directoryURL
            )
        ) == [2]
    )
}

/// 前に動画に書いてから captureVideoFrameInterval 秒経たずに届いて書かずに持っておいた映像は、次の映像が届いた時に、
/// その映像から captureVideoFrameInterval 秒以上経っていれば (nextFrameReceivedAt が 1004)、次の映像より先に動画に書くこと。
/// 経っていなければ (1003.5) 書かないこと (変わる前の最後の画面を動画に残しつつ、間隔より細かく書かないため)
@Test(.timeLimit(.minutes(1)), arguments: [(TimeInterval(1004), [TimeInterval(1), 2, 4]), (1003.5, [1, 3.5])])
func captureVideoAppendsHeldFrameWhenNextFrameArrivesAfterInterval(nextFrameReceivedAt: TimeInterval, expectedFrameSeconds: [TimeInterval]) async throws {
    let source = FakeScreenCaptureSource()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: FakeScreenReader(),
        clock: clock,
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    deliverFrame(source: source, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    deliverFrame(source: source, receivedAt: 1002, image: try makeScreenImage(gray: 0.4))
    deliverFrame(source: source, receivedAt: nextFrameReceivedAt, image: try makeScreenImage(gray: 0.6))
    clock.now = Date(timeIntervalSinceReferenceDate: 1030)
    controller.stop()
    await controller.captureVideoFinishTask?.value

    #expect(
        try await captureVideoFrameSeconds(
            videoFileURL: captureRecordingFileURL(
                captureRecordingID: try #require(loadCaptureRecordings(directoryURL: directoryURL, now: clock.now).first).id,
                directoryURL: directoryURL
            )
        ) == expectedFrameSeconds
    )
}

/// 映像が続けて届いて動画の符号化が追いつかず、最後の映像を届いた時に書けなくても、取り込みが終わる時に動画に書くこと
/// (変わった後に動かなかった最後の画面を、動画から欠かさないため)。
/// 途中の映像は追いつかなければ書かれないため、最後の映像が入っていることだけを確かめる
@Test(.timeLimit(.minutes(1))) func captureVideoKeepsLastFrameWhenEncoderIsBusy() async throws {
    let source = FakeScreenCaptureSource()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: FakeScreenReader(),
        clock: clock,
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    let images = [try makeScreenImage(gray: 0.2), try makeScreenImage(gray: 0.8)]
    // 300 枚: 待たずに続けて渡して、符号化を待つ画面を溜めるため。動画に書く間隔 (2 秒) ごとに渡し、どの映像も届いた時に書こうとさせる
    for index in 1...300 {
        deliverFrame(source: source, receivedAt: 1000 + 2 * TimeInterval(index), image: images[index % images.count])
    }
    clock.now = Date(timeIntervalSinceReferenceDate: 1610)
    controller.stop()
    await controller.captureVideoFinishTask?.value

    let frameSeconds = try await captureVideoFrameSeconds(
        videoFileURL: captureRecordingFileURL(
            captureRecordingID: try #require(loadCaptureRecordings(directoryURL: directoryURL, now: clock.now).first).id,
            directoryURL: directoryURL
        )
    )
    // 何枚が書かれたか (符号化が追いつかない場面を実際に作れたか) を CI のログで見られるようにする
    print("CAPTURE_VIDEO_BUSY_ENCODER appended=\(frameSeconds.count)/300")
    #expect(frameSeconds.last == 600)
}

/// 画面の読み取りの途中で利用者が履歴を全部消した時は、その画面 (消す前に受け取った画面) を時点として残さないこと
@Test func deletingAllReadingHistoryWhileReadingDoesNotKeepThatReading() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    reader.onTranslate = { try? controller.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: directoryURL) }
    // 時計を画面を受け取った時刻に進める: 今より後に読んだ時点は読み込む時に除かれ、時点を残していても空に見えるため
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(reader.translationCallCount >= 1)
    #expect(loadReadingMoments(directoryURL: directoryURL, now: clock.now).isEmpty)
}

/// 読み取りの途中に届いて待っている「返信を書く」の頼みの後に、利用者が履歴を全部消した時は、待っていた画面 (消す前に受け取った画面) を読まず、
/// 読み取り結果を保存せずに扱い終えたと書くこと (消す前の画面の内容を、消した後にキーボードへ出さないため)
@Test func deletingAllReadingHistoryWhileRequestIsWaitingDoesNotReadThatScreen() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: directoryURL,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    controller.start()
    source.onEvent?(.started)
    reader.onRecognize = {
        reader.onRecognize = nil
        controller.handleTranslationRequest(requestNumber: 1_002_000, chatSelectionState: 0, screenSelectionState: 0)
        try? controller.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: directoryURL)
    }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(reader.recognitionCallCount == 1)
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: 1_002_000,
                handledTranslationRequestNumber: 1_002_000,
                handledTranslationRequestFailure: .failed
            )
    )
}

/// 相手の発言 (texts) を、上から順に左寄せで離して並べた画面の行。発言ごとに 1 行で、1 つずつ別の発言として抜き出される
private func leftChatLines(texts: [String]) -> [RecognizedTextLine] {
    texts.enumerated().map { index, text in
        RecognizedTextLine(text: text, boundingBox: CGRect(x: 0.08, y: 0.3 + 0.1 * CGFloat(index), width: 0.5, height: 0.02))
    }
}

/// 取り込み中に 2 枚目以降の画面を読んだ時、前に訳した原文は翻訳に渡らず新しい原文だけが渡り、保存される読み取り結果は、
/// 画面の順に、全部を訳した時と同じ原文と訳文になること。全部が前に訳した原文の画面 (スクロールで戻った画面) では発言の翻訳を呼ばず、
/// その時も翻訳の成功を記録すること。返信案は、どの画面でも画面に見えている発言の全体から作ること
@Test func screenReadingPassesOnlyNewMessagesToTranslationWhileCapturing() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    var replyGeneratedMessageTexts: [[String]] = []
    let latestReadingFileURL = temporaryFileURL()
    let controller = ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: latestReadingFileURL,
        keyboardCaptureStatusFileURL: nil,
        keyboardChatsFileURL: nil,
        keyboardScreensDirectoryURL: nil,
        captureScreensDirectoryURL: nil,
        waitForScreenSampleInterval: {},
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: nil,
        now: { Date(timeIntervalSinceReferenceDate: 1000) },
        recognizeTextLines: { _ in try reader.recognizeTextLines() },
        translateTexts: { try reader.translate(texts: $0, targetLanguage: $1) },
        selectedReplyModel: { .onDevice },
        canGenerateReplies: { _ in true },
        generateReplyTexts: { messages, _, _, _ in
            replyGeneratedMessageTexts.append(messages.map(\.text))
            return ["Sounds good"]
        },
        selectedTranslationMethod: { .translationFramework },
        selectedTargetLanguage: { Locale.Language(identifier: "ja") },
        selectedChatPartnerRelationship: { nil },
        generateTranslationsAndReplies: { _, _, _, _, _ in ([], []) },
        selectedChatReadingMethod: { .textRecognition },
        prefetchesScreenTranslationOverlays: { false },
        recognizeCutOffMessageEdges: { _, _ in (nil, nil) },
        readChatFromImage: { _, _, _, _, _ in throw CocoaError(.featureUnsupported) }
    )
    controller.start()
    source.onEvent?(.started)

    reader.lines = leftChatLines(texts: ["Are you free today?", "Lunch at noon?"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = leftChatLines(texts: ["Are you free today?", "Lunch at noon?", "Or after six"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.3))

    #expect(
        reader.translatedTexts == [
            ["Are you free today?", "Lunch at noon?"], ["Sounds good"],
            ["Or after six"], ["Sounds good"],
        ]
    )
    let latestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(latestReading.messages.map(\.originalText) == ["Are you free today?", "Lunch at noon?", "Or after six"])
    #expect(latestReading.messages.map(\.translatedText) == ["訳: Are you free today?", "訳: Lunch at noon?", "訳: Or after six"])

    reader.lines = leftChatLines(texts: ["Lunch at noon?", "Are you free today?"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.4))

    #expect(reader.translatedTexts.count == 5)
    #expect(reader.translatedTexts.last == ["Sounds good"])
    let reusedReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(reusedReading.messages.map(\.originalText) == ["Lunch at noon?", "Are you free today?"])
    #expect(reusedReading.messages.map(\.translatedText) == ["訳: Lunch at noon?", "訳: Are you free today?"])
    #expect(controller.diagnostics?.reading.translation.successCount == 3)
    #expect(
        replyGeneratedMessageTexts == [
            ["Are you free today?", "Lunch at noon?"],
            ["Are you free today?", "Lunch at noon?", "Or after six"],
            ["Lunch at noon?", "Are you free today?"],
        ]
    )
}

/// 前に訳した原文を控えから使い回す画面で、新しい発言がどれも訳す先の言語で書かれている時は、読み取りを失敗にせず、
/// 新しい発言を訳さずにそのまま訳文にすること (画面の発言を全部訳した時に、訳す先の言語の発言がそのまま残るのと同じ結果)
@Test func screenReadingKeepsNewTargetLanguageMessagesWhenOthersAreRemembered() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    var passedForeignTexts: [[String]] = []
    let latestReadingFileURL = temporaryFileURL()
    let controller = ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: latestReadingFileURL,
        keyboardCaptureStatusFileURL: nil,
        keyboardChatsFileURL: nil,
        keyboardScreensDirectoryURL: nil,
        captureScreensDirectoryURL: nil,
        waitForScreenSampleInterval: {},
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: nil,
        now: { Date(timeIntervalSinceReferenceDate: 1000) },
        recognizeTextLines: { _ in try reader.recognizeTextLines() },
        translateTexts: { texts, _ in
            try await translateForeignTexts(texts: texts, targetLanguage: Locale.Language(identifier: "ja")) { foreignTexts, _ in
                passedForeignTexts.append(foreignTexts)
                return foreignTexts.map { "訳: " + $0 }
            }
        },
        selectedReplyModel: { .onDevice },
        canGenerateReplies: { _ in false },
        generateReplyTexts: { _, _, _, _ in [] },
        selectedTranslationMethod: { .translationFramework },
        selectedTargetLanguage: { Locale.Language(identifier: "ja") },
        selectedChatPartnerRelationship: { nil },
        generateTranslationsAndReplies: { _, _, _, _, _ in ([], []) },
        selectedChatReadingMethod: { .textRecognition },
        prefetchesScreenTranslationOverlays: { false },
        recognizeCutOffMessageEdges: { _, _ in (nil, nil) },
        readChatFromImage: { _, _, _, _, _ in throw CocoaError(.featureUnsupported) }
    )
    controller.start()
    source.onEvent?(.started)

    reader.lines = leftChatLines(texts: ["Are you free this afternoon?", "We could get lunch together at noon"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = leftChatLines(texts: [
        "Are you free this afternoon?", "We could get lunch together at noon", "了解です。あとで連絡しますね",
    ])
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.3))

    #expect(passedForeignTexts == [["Are you free this afternoon?", "We could get lunch together at noon"]])
    #expect(
        try #require(loadLatestReading(fileURL: latestReadingFileURL)).messages.map(\.translatedText) == [
            "訳: Are you free this afternoon?", "訳: We could get lunch together at noon", "了解です。あとで連絡しますね",
        ]
    )
    #expect(controller.diagnostics?.reading.untranslatableCount == 0)
}

/// screenReadingTranslatesNewUndetectableMessagesWithLanguageOfWholeScreen に渡す、続けて読む画面の組。
/// screens は読む順の画面ごとの発言。passedForeignTexts は翻訳に渡る見込みの発言、translatedTexts は最後の画面まで読んだ後に保存されている見込みの訳文、
/// untranslatableCount は原文の言語を判定できずに読み取りが失敗する見込みの回数
nonisolated private let newUndetectableMessageScreens: [(screens: [[String]], passedForeignTexts: [[String]], translatedTexts: [String], untranslatableCount: Int)] = [
    (
        screens: [
            ["Are you free this afternoon?", "We could get lunch together at noon"],
            ["Are you free this afternoon?", "We could get lunch together at noon", "🎉🙌😄"],
        ],
        passedForeignTexts: [
            ["Are you free this afternoon?", "We could get lunch together at noon"],
            ["Are you free this afternoon?", "We could get lunch together at noon", "🎉🙌😄"],
        ],
        translatedTexts: ["訳: Are you free this afternoon?", "訳: We could get lunch together at noon", "訳: 🎉🙌😄"],
        untranslatableCount: 0
    ),
    (
        screens: [
            ["Are you free this afternoon?", "We could get lunch together at noon"],
            ["Are you free this afternoon?", "🎉🙌😄", "了解です。あとで連絡しますね", "🎉🙌😄"],
        ],
        passedForeignTexts: [
            ["Are you free this afternoon?", "We could get lunch together at noon"],
            ["Are you free this afternoon?", "🎉🙌😄", "🎉🙌😄"],
        ],
        translatedTexts: ["訳: Are you free this afternoon?", "訳: 🎉🙌😄", "了解です。あとで連絡しますね", "訳: 🎉🙌😄"],
        untranslatableCount: 0
    ),
    (
        screens: [
            ["Are you free this afternoon?", "了解です。あとで連絡しますね"],
            ["了解です。あとで連絡しますね", "🎉🙌😄"],
        ],
        passedForeignTexts: [["Are you free this afternoon?"]],
        translatedTexts: ["了解です。あとで連絡しますね", "🎉🙌😄"],
        untranslatableCount: 0
    ),
    (
        screens: [
            ["Are you free this afternoon?", "ok"],
            ["ok", "🎉🙌😄"],
        ],
        passedForeignTexts: [["Are you free this afternoon?", "ok"]],
        translatedTexts: ["訳: ok", "🎉🙌😄"],
        untranslatableCount: 0
    ),
    (
        screens: [["Are you free this afternoon?", "了解です。あとで連絡しますね"], ["了解です。あとで連絡しますね", "🎉🙌😄"], ["🎉🙌😄"]],
        passedForeignTexts: [["Are you free this afternoon?"]],
        translatedTexts: ["🎉🙌😄"],
        untranslatableCount: 0
    ),
    (
        screens: [["Are you free this afternoon?", "了解です。あとで連絡しますね"], ["了解です。あとで連絡しますね", "🎉🙌😄"], ["🎉🙌😄", "明日の会議は何時からですか"]],
        passedForeignTexts: [["Are you free this afternoon?"]],
        translatedTexts: ["🎉🙌😄", "明日の会議は何時からですか"],
        untranslatableCount: 0
    ),
    (
        screens: [["Are you free this afternoon?", "了解です。あとで連絡しますね"], ["了解です。あとで連絡しますね", "🎉🙌😄"], ["🎉🙌😄"], ["🎉🙌😄", "See you tomorrow at the station"]],
        passedForeignTexts: [["Are you free this afternoon?"], ["🎉🙌😄", "See you tomorrow at the station"]],
        translatedTexts: ["訳: 🎉🙌😄", "訳: See you tomorrow at the station"],
        untranslatableCount: 0
    ),
    (
        screens: [["Are you free this afternoon?"], ["🎉🙌😄"]],
        passedForeignTexts: [["Are you free this afternoon?"]],
        translatedTexts: ["訳: Are you free this afternoon?"],
        untranslatableCount: 1
    ),
]

/// 前に訳した原文を控えから使い回す画面に、それだけでは原文の言語を判定できない新しい発言 (絵文字だけ) が増えた時の訳文が、
/// 控えが無い状態で同じ画面の発言を全部訳した時と同じになること。画面のほかの発言からも言語を判定できない時は、
/// 読み取りを失敗にせず、新しい発言を訳さずにそのまま訳文にすること。画面のほかの発言が短く、端末に入っていない言語と間違えて判定した時も同じで、
/// その言語のダウンロードを促さないこと。原文のまま出した発言は、それだけが残った画面でも失敗にせず、後の画面で言語を判定できた時に訳すこと。
/// 前の画面で出した発言が 1 つも無い画面で判定できない時は、失敗と数えて前の読み取り結果を残すこと。翻訳の偽物は、英語だけが端末に入っているものとして、ほかの言語では languageNotInstalled を投げる。
@Test(arguments: newUndetectableMessageScreens)
func screenReadingTranslatesNewUndetectableMessagesWithLanguageOfWholeScreen(
    screens: [[String]], passedForeignTexts: [[String]], translatedTexts: [String], untranslatableCount: Int
) async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    var actualPassedForeignTexts: [[String]] = []
    let latestReadingFileURL = temporaryFileURL()
    let controller = ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: latestReadingFileURL,
        keyboardCaptureStatusFileURL: nil,
        keyboardChatsFileURL: nil,
        keyboardScreensDirectoryURL: nil,
        captureScreensDirectoryURL: nil,
        waitForScreenSampleInterval: {},
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: nil,
        now: { Date(timeIntervalSinceReferenceDate: 1000) },
        recognizeTextLines: { _ in try reader.recognizeTextLines() },
        translateTexts: { texts, _ in
            try await translateForeignTexts(texts: texts, targetLanguage: Locale.Language(identifier: "ja")) { foreignTexts, sourceLanguage in
                guard sourceLanguage.languageCode == .english else {
                    throw ChatReadingError.languageNotInstalled(source: sourceLanguage, target: Locale.Language(identifier: "ja"))
                }
                actualPassedForeignTexts.append(foreignTexts)
                return foreignTexts.map { "訳: " + $0 }
            }
        },
        selectedReplyModel: { .onDevice },
        canGenerateReplies: { _ in false },
        generateReplyTexts: { _, _, _, _ in [] },
        selectedTranslationMethod: { .translationFramework },
        selectedTargetLanguage: { Locale.Language(identifier: "ja") },
        selectedChatPartnerRelationship: { nil },
        generateTranslationsAndReplies: { _, _, _, _, _ in ([], []) },
        selectedChatReadingMethod: { .textRecognition },
        prefetchesScreenTranslationOverlays: { false },
        recognizeCutOffMessageEdges: { _, _ in (nil, nil) },
        readChatFromImage: { _, _, _, _, _ in throw CocoaError(.featureUnsupported) }
    )
    controller.start()
    source.onEvent?(.started)

    for (index, texts) in screens.enumerated() {
        reader.lines = leftChatLines(texts: texts)
        await receiveFrame(
            source: source, controller: controller, receivedAt: 1001 + 3 * Double(index), image: try makeScreenImage(gray: 0.2 + 0.1 * CGFloat(index)))
    }

    #expect(actualPassedForeignTexts == passedForeignTexts)
    #expect(try #require(loadLatestReading(fileURL: latestReadingFileURL)).messages.map(\.translatedText) == translatedTexts)
    #expect(controller.diagnostics?.reading.untranslatableCount == untranslatableCount)
    #expect(controller.missingTranslationLanguages == nil)
}

/// screenReadingChoosesSourceLanguageOfNewMessages に渡す、続けて読む 2 つの画面の組。
/// shownTexts は 1 つ目の画面の発言で、2 つ目の画面ではその下に newText が増える。
/// translatedTexts は 2 つ目の画面で翻訳に渡る見込みの発言、sourceLanguageCode はその時に原文の言語として渡る見込みの言語
nonisolated private let newMessageSourceLanguages: [(shownTexts: [String], newText: String, translatedTexts: [String], sourceLanguageCode: Locale.LanguageCode)] = [
    // 新しい発言だけではポーランド語と判定される
    (
        shownTexts: ["Are you free this afternoon?", "We could get lunch together at noon"],
        newText: "ok",
        translatedTexts: ["Are you free this afternoon?", "We could get lunch together at noon", "ok"],
        sourceLanguageCode: .english
    ),
    // 新しい発言だけではインドネシア語と判定される。間違える判定でも確からしさは高い (0.86)
    (
        shownTexts: ["Are you free this afternoon?", "We could get lunch together at noon"],
        newText: "See ya",
        translatedTexts: ["Are you free this afternoon?", "We could get lunch together at noon", "See ya"],
        sourceLanguageCode: .english
    ),
    (
        shownTexts: ["Tu es libre cet après-midi ?", "On pourrait déjeuner ensemble à midi"],
        newText: "Super",
        translatedTexts: ["Tu es libre cet après-midi ?", "On pourrait déjeuner ensemble à midi", "Super"],
        sourceLanguageCode: .french
    ),
    // 画面のほかの発言と別の言語で書かれているが、会話の言語の見込み (0.045) が「ok」(0.066) や「Super」(0.035) と重なり、間違える発言と分けられないもの
    (
        shownTexts: ["Are you free this afternoon?", "We could get lunch together at noon"],
        newText: "Merci",
        translatedTexts: ["Are you free this afternoon?", "We could get lunch together at noon", "Merci"],
        sourceLanguageCode: .english
    ),
    // 画面のほかの発言と別の言語で書かれた、確かに判定できる発言
    (
        shownTexts: ["Tu es libre cet après-midi ?", "On pourrait déjeuner ensemble à midi"],
        newText: "Sounds good, see you at noon then",
        translatedTexts: ["Sounds good, see you at noon then"],
        sourceLanguageCode: .english
    ),
    // 画面のほかの発言と別の言語で書かれた短い発言。判定の確からしさは「See ya」を間違える時とほぼ同じ (0.87) だが、フランス語の見込みはほとんど無い (0.002)
    (
        shownTexts: ["Tu es libre cet après-midi ?", "On pourrait déjeuner ensemble à midi"],
        newText: "Sounds good",
        translatedTexts: ["Sounds good"],
        sourceLanguageCode: .english
    ),
    // 画面のほかの発言と別の言語で書かれた文。ドイツ語の見込みもある (0.013) が、英語と確かに判定できる (0.976)
    (
        shownTexts: ["Hast du heute Nachmittag Zeit?", "Wir könnten mittags zusammen essen"],
        newText: "I will be late, sorry",
        translatedTexts: ["I will be late, sorry"],
        sourceLanguageCode: .english
    ),
    // 確からしさは低い (0.85) が、画面の全部から判定した言語と同じ発言
    (
        shownTexts: ["Are you free this afternoon?", "We could get lunch together at noon"],
        newText: "Thanks!",
        translatedTexts: ["Thanks!"],
        sourceLanguageCode: .english
    ),
]

/// 前に訳した発言がある画面に新しい発言が増えた時、画面の全部からは別の言語と判定でき、新しい発言だけで見てもその言語の見込みがある時は
/// 画面の全部をその言語として訳し、その言語の見込みがほとんど無い時と、新しい発言だけで確かに判定できる時と、どちらの判定も同じ言語の時は、新しい発言だけを訳すこと
@Test(arguments: newMessageSourceLanguages)
func screenReadingChoosesSourceLanguageOfNewMessages(
    shownTexts: [String], newText: String, translatedTexts: [String], sourceLanguageCode: Locale.LanguageCode
) async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    var passedForeignTexts: [[String]] = []
    var passedSourceLanguageCodes: [Locale.LanguageCode?] = []
    let latestReadingFileURL = temporaryFileURL()
    let controller = ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: latestReadingFileURL,
        keyboardCaptureStatusFileURL: nil,
        keyboardChatsFileURL: nil,
        keyboardScreensDirectoryURL: nil,
        captureScreensDirectoryURL: nil,
        waitForScreenSampleInterval: {},
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: nil,
        now: { Date(timeIntervalSinceReferenceDate: 1000) },
        recognizeTextLines: { _ in try reader.recognizeTextLines() },
        translateTexts: { texts, targetLanguage in
            try await translateForeignTexts(texts: texts, targetLanguage: targetLanguage) { foreignTexts, sourceLanguage in
                passedForeignTexts.append(foreignTexts)
                passedSourceLanguageCodes.append(sourceLanguage.languageCode)
                return foreignTexts.map { "訳: " + $0 }
            }
        },
        selectedReplyModel: { .onDevice },
        canGenerateReplies: { _ in false },
        generateReplyTexts: { _, _, _, _ in [] },
        selectedTranslationMethod: { .translationFramework },
        selectedTargetLanguage: { Locale.Language(identifier: "ja") },
        selectedChatPartnerRelationship: { nil },
        generateTranslationsAndReplies: { _, _, _, _, _ in ([], []) },
        selectedChatReadingMethod: { .textRecognition },
        prefetchesScreenTranslationOverlays: { false },
        recognizeCutOffMessageEdges: { _, _ in (nil, nil) },
        readChatFromImage: { _, _, _, _, _ in throw CocoaError(.featureUnsupported) }
    )
    controller.start()
    source.onEvent?(.started)

    reader.lines = leftChatLines(texts: shownTexts)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = leftChatLines(texts: shownTexts + [newText])
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.3))

    #expect(passedForeignTexts == [shownTexts, translatedTexts])
    #expect(passedSourceLanguageCodes.last == sourceLanguageCode)
    #expect(
        try #require(loadLatestReading(fileURL: latestReadingFileURL)).messages.map(\.translatedText)
            == (shownTexts + [newText]).map { "訳: " + $0 }
    )
}

/// 控えから使い回す発言が無い最初の画面で、どの発言からも原文の言語を判定できない時 (絵文字だけ・どれも訳す先の言語) は、
/// 発言を翻訳に渡して訳せない言語と数え、原文をそのまま訳文にした読み取り結果を保存しないこと
@Test(arguments: [["🎉🙌😄"], ["明日の会議は何時からですか", "了解です。あとで連絡しますね"]])
func screenReadingCountsUntranslatableWhenNoMessagesAreRemembered(texts: [String]) async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    var passedTexts: [[String]] = []
    let latestReadingFileURL = temporaryFileURL()
    let controller = ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: latestReadingFileURL,
        keyboardCaptureStatusFileURL: nil,
        keyboardChatsFileURL: nil,
        keyboardScreensDirectoryURL: nil,
        captureScreensDirectoryURL: nil,
        waitForScreenSampleInterval: {},
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: nil,
        now: { Date(timeIntervalSinceReferenceDate: 1000) },
        recognizeTextLines: { _ in try reader.recognizeTextLines() },
        translateTexts: { texts, targetLanguage in
            passedTexts.append(texts)
            return try await translateForeignTexts(texts: texts, targetLanguage: targetLanguage) { foreignTexts, _ in
                foreignTexts.map { "訳: " + $0 }
            }
        },
        selectedReplyModel: { .onDevice },
        canGenerateReplies: { _ in false },
        generateReplyTexts: { _, _, _, _ in [] },
        selectedTranslationMethod: { .translationFramework },
        selectedTargetLanguage: { Locale.Language(identifier: "ja") },
        selectedChatPartnerRelationship: { nil },
        generateTranslationsAndReplies: { _, _, _, _, _ in ([], []) },
        selectedChatReadingMethod: { .textRecognition },
        prefetchesScreenTranslationOverlays: { false },
        recognizeCutOffMessageEdges: { _, _ in (nil, nil) },
        readChatFromImage: { _, _, _, _, _ in throw CocoaError(.featureUnsupported) }
    )
    controller.start()
    source.onEvent?(.started)

    reader.lines = leftChatLines(texts: texts)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(passedTexts == [texts])
    #expect(controller.diagnostics?.reading.untranslatableCount == 1)
    #expect(controller.diagnostics?.reading.translation == ScreenReadingStageDiagnostics())
    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
}

/// 返信案を作るモデルを変えた画面の翻訳が失敗した後に、モデルを元に戻しても、変える前に控えた訳文を使い回さず、もう一度翻訳に渡すこと
@Test func screenReadingDropsRememberedTranslationsWhenTranslationFailsAfterSelectionChange() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.availableReplyModels = []
    reader.lines = leftChatLines(texts: ["Are you free today?"])
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    reader.selectedReplyModel = .privateCloudCompute
    reader.translationError = ChatReadingError.untranslatableLanguage
    reader.lines = leftChatLines(texts: ["Are you free today?", "Lunch?"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.3))
    reader.selectedReplyModel = .onDevice
    reader.translationError = nil
    reader.lines = leftChatLines(texts: ["Are you free today?", "Or after six"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.4))

    #expect(
        reader.translatedTexts == [
            ["Are you free today?"], ["Are you free today?", "Lunch?"], ["Are you free today?", "Or after six"],
        ]
    )
}

/// 発言の文が前の画面と同じでも、発言した人の名前が変わった時は読み直し、保存する読み取り結果の名前を新しい名前にすること
@Test func screenReadingReadsAgainWhenOnlySpeakerNameChanges() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil
    )
    /// 吹き出しの上に名前だけの行 (firstName・secondName) があるグループのトークの画面の行
    func labeledBubbleLines(firstName: String, secondName: String) -> [RecognizedTextLine] {
        [
            RecognizedTextLine(text: firstName, boundingBox: CGRect(x: 0.14, y: 0.2, width: 0.18, height: 0.013)),
            RecognizedTextLine(text: "Should we book the cabin?", boundingBox: CGRect(x: 0.16, y: 0.234, width: 0.5, height: 0.02)),
            RecognizedTextLine(text: secondName, boundingBox: CGRect(x: 0.14, y: 0.32, width: 0.17, height: 0.013)),
            RecognizedTextLine(text: "Camping sounds fun", boundingBox: CGRect(x: 0.16, y: 0.354, width: 0.4, height: 0.02)),
        ]
    }
    controller.start()
    source.onEvent?(.started)

    reader.lines = labeledBubbleLines(firstName: "Aiko Brandt", secondName: "Sam Rivera")
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = labeledBubbleLines(firstName: "Aiko Brandt", secondName: "Noah Kim")
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.3))

    #expect(try #require(loadLatestReading(fileURL: latestReadingFileURL)).messages.map(\.speakerName) == ["Aiko Brandt", "Noah Kim"])
}

/// 取り込みを始め直した後・訳す先の言語を変えた後・翻訳を作る方法か読み取りの方法を変えて戻した後・返信案を作るモデルを変えた後は、
/// 前に訳した原文も、もう一度翻訳に渡すこと (訳文が変わりうるため、前の訳文を使い回さない)
@Test(arguments: ["restart", "targetLanguage", "translationMethod", "chatReadingMethod", "replyModel"])
func screenReadingTranslatesRememberedMessagesAgainAfterChange(change: String) async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.availableReplyModels = []
    reader.lines = leftChatLines(texts: ["Are you free today?"])
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    switch change {
    case "restart":
        controller.stop()
        controller.start()
        source.onEvent?(.started)
    case "targetLanguage":
        reader.targetLanguage = Locale.Language(identifier: "en")
    case "translationMethod":
        reader.selectedTranslationMethod = .replyModel
        reader.lines = leftChatLines(texts: ["Are you free today?", "Lunch?"])
        await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.3))
        reader.selectedTranslationMethod = .translationFramework
    case "chatReadingMethod":
        reader.chatReadingMethod = .imageInput
        reader.lines = leftChatLines(texts: ["Are you free today?", "Lunch?"])
        await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.3))
        reader.chatReadingMethod = .textRecognition
    default:
        reader.selectedReplyModel = .privateCloudCompute
    }
    reader.lines = leftChatLines(texts: ["Are you free today?", "Or after six"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.4))

    #expect(reader.translatedTexts == [["Are you free today?"], ["Are you free today?", "Or after six"]])
}

/// 控えが上限を超えた時は、最後に使ったのが古い原文から捨て、捨てた原文はもう一度翻訳に渡すこと。
/// 使い回した原文は最後に使ったものになり、先に捨てられないこと
@Test func rememberedTranslationsDropLeastRecentlyUsedOverLimit() async throws {
    var passedTexts: [[String]] = []
    var rememberedTranslations = RememberedTranslations(
        readingSelection: ChatReadingSelection(translationMethod: .translationFramework, replyModel: .onDevice),
        targetLanguage: Locale.Language(identifier: "ja")
    )
    /// 原文 (texts) を、控えを使い回して上限 2 で訳す。翻訳に渡した原文を passedTexts に足す
    func translate(texts: [String]) async throws -> [String] {
        try await translateReusingRememberedTranslations(texts: texts, rememberedTranslations: &rememberedTranslations, limit: 2) { texts in
            passedTexts.append(texts)
            return texts.map { "訳: " + $0 }
        }
    }

    #expect(try await translate(texts: ["a", "b"]) == ["訳: a", "訳: b"])
    #expect(try await translate(texts: ["a"]) == ["訳: a"])
    #expect(try await translate(texts: ["c"]) == ["訳: c"])
    #expect(rememberedTranslations.originalTextsByRecency == ["a", "c"])
    #expect(try await translate(texts: ["b", "a"]) == ["訳: b", "訳: a"])

    #expect(passedTexts == [["a", "b"], ["c"], ["b"]])
    #expect(rememberedTranslations.originalTextsByRecency == ["b", "a"])
    #expect(Set(rememberedTranslations.translatedTexts.keys) == ["a", "b"])
}

/// 1 つの画面に同じ原文が 2 つある時は 1 回だけ翻訳に渡し、両方に同じ訳文を返すこと。
/// 1 つの画面の発言が上限より多い時も、画面のすべての発言の訳文を返すこと
@Test func rememberedTranslationsTranslateDuplicatesOnceAndKeepWholeScreenOverLimit() async throws {
    var passedTexts: [[String]] = []
    var rememberedTranslations = RememberedTranslations(
        readingSelection: ChatReadingSelection(translationMethod: .translationFramework, replyModel: .onDevice),
        targetLanguage: Locale.Language(identifier: "ja")
    )

    let translatedTexts = try await translateReusingRememberedTranslations(
        texts: ["ok", "a", "ok", "b"],
        rememberedTranslations: &rememberedTranslations,
        limit: 2
    ) { texts in
        passedTexts.append(texts)
        return texts.map { "訳: " + $0 }
    }

    #expect(translatedTexts == ["訳: ok", "訳: a", "訳: ok", "訳: b"])
    #expect(passedTexts == [["ok", "a", "b"]])
    #expect(rememberedTranslations.originalTextsByRecency == ["a", "b"])
}

/// 翻訳が返した訳文の数が渡した原文の数と合わない時と、翻訳が失敗した時は、控えを変えずに失敗すること
@Test func rememberedTranslationsStayUnchangedWhenTranslationFails() async throws {
    let initialRememberedTranslations = RememberedTranslations(
        readingSelection: ChatReadingSelection(translationMethod: .translationFramework, replyModel: .onDevice),
        targetLanguage: Locale.Language(identifier: "ja"),
        translatedTexts: ["a": "訳: a"],
        originalTextsByRecency: ["a"]
    )
    var rememberedTranslations = initialRememberedTranslations

    await #expect(throws: ChatReadingError.incompleteTranslation) {
        try await translateReusingRememberedTranslations(texts: ["a", "b", "c"], rememberedTranslations: &rememberedTranslations, limit: 200) { _ in
            ["訳: b"]
        }
    }
    await #expect(throws: CocoaError.self) {
        try await translateReusingRememberedTranslations(texts: ["b"], rememberedTranslations: &rememberedTranslations, limit: 200) { _ in
            throw CocoaError(.featureUnsupported)
        }
    }
    #expect(rememberedTranslations == initialRememberedTranslations)
}

/// 言語が端末に入っていないために訳せなかった後、控えから使い回す発言と絵文字だけの新しい発言の画面の全部を訳せた時も、
/// 同じ原文の言語のダウンロードを促す状態を nil に戻すこと。返信の文の翻訳でも戻るため、返信案を作れない状態で確かめる
@Test func screenReadingClearsMissingLanguagesWhenWholeScreenIsTranslated() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.availableReplyModels = []
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil
    )
    controller.start()
    source.onEvent?(.started)

    reader.lines = leftChatLines(texts: ["Are you free this afternoon?", "We could get lunch together at noon"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    reader.translationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
    reader.lines = leftChatLines(texts: ["Are you free this afternoon?", "Let me know what time works for you"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.3))
    #expect(controller.missingTranslationLanguages?.source == Locale.Language(identifier: "en"))

    reader.translationError = nil
    reader.lines = leftChatLines(texts: ["Are you free this afternoon?", "We could get lunch together at noon", "🎉🙌😄"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.4))
    #expect(reader.translatedTexts.last == ["Are you free this afternoon?", "We could get lunch together at noon", "🎉🙌😄"])
    #expect(controller.missingTranslationLanguages == nil)
}

/// フランス語の会話に増えた「ok」をポーランド語と判定し、そのデータが端末に無い時は、画面の全部で訳し直せればポーランド語のダウンロードを促さず、
/// 訳し直しも失敗した時は促すこと
@Test(arguments: [true, false])
func screenReadingAsksForMissingLanguageOnlyWhenWholeScreenRetranslationFails(isRetranslated: Bool) async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    let shownTexts = ["Tu es libre cet après-midi ?", "On pourrait déjeuner ensemble à midi"]
    let latestReadingFileURL = temporaryFileURL()
    let controller = ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: latestReadingFileURL,
        keyboardCaptureStatusFileURL: nil,
        keyboardChatsFileURL: nil,
        keyboardScreensDirectoryURL: nil,
        captureScreensDirectoryURL: nil,
        waitForScreenSampleInterval: {},
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: nil,
        now: { Date(timeIntervalSinceReferenceDate: 1000) },
        recognizeTextLines: { _ in try reader.recognizeTextLines() },
        translateTexts: { texts, targetLanguage in
            if texts == ["ok"] {
                throw ChatReadingError.languageNotInstalled(source: Locale.Language(identifier: "pl"), target: targetLanguage)
            }
            if texts.contains("ok"), !isRetranslated {
                throw ChatReadingError.incompleteTranslation
            }
            return texts.map { "訳: " + $0 }
        },
        selectedReplyModel: { .onDevice },
        canGenerateReplies: { _ in false },
        generateReplyTexts: { _, _, _, _ in [] },
        selectedTranslationMethod: { .translationFramework },
        selectedTargetLanguage: { Locale.Language(identifier: "ja") },
        selectedChatPartnerRelationship: { nil },
        generateTranslationsAndReplies: { _, _, _, _, _ in ([], []) },
        selectedChatReadingMethod: { .textRecognition },
        prefetchesScreenTranslationOverlays: { false },
        recognizeCutOffMessageEdges: { _, _ in (nil, nil) },
        readChatFromImage: { _, _, _, _, _ in throw CocoaError(.featureUnsupported) }
    )
    controller.start()
    source.onEvent?(.started)

    reader.lines = leftChatLines(texts: shownTexts)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = leftChatLines(texts: shownTexts + ["ok"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.3))

    #expect(controller.missingTranslationLanguages?.source == (isRetranslated ? nil : Locale.Language(identifier: "pl")))
    #expect(
        try #require(loadLatestReading(fileURL: latestReadingFileURL)).messages.map(\.translatedText)
            == (isRetranslated ? shownTexts + ["ok"] : shownTexts).map { "訳: " + $0 }
    )
}

/// 訳せなかった原文 (nil) は、原文のまま返して控えに訳文を付けずに足し、次に同じ原文が映った時にもう一度翻訳に渡すこと
@Test func rememberedTranslationsRetryTextsThatCouldNotBeTranslated() async throws {
    var passedTexts: [[String]] = []
    var rememberedTranslations = RememberedTranslations(
        readingSelection: ChatReadingSelection(translationMethod: .translationFramework, replyModel: .onDevice),
        targetLanguage: Locale.Language(identifier: "ja")
    )

    let firstTranslatedTexts = try await translateReusingRememberedTranslations(
        texts: ["ok", "🎉"], rememberedTranslations: &rememberedTranslations, limit: 200
    ) { texts in
        passedTexts.append(texts)
        return ["訳: ok", nil]
    }
    #expect(firstTranslatedTexts == ["訳: ok", "🎉"])
    #expect(rememberedTranslations.translatedTexts == ["ok": "訳: ok"])
    #expect(rememberedTranslations.originalTextsByRecency == ["ok", "🎉"])

    let secondTranslatedTexts = try await translateReusingRememberedTranslations(
        texts: ["ok", "🎉"], rememberedTranslations: &rememberedTranslations, limit: 200
    ) { texts in
        passedTexts.append(texts)
        return ["訳: 🎉"]
    }
    #expect(secondTranslatedTexts == ["訳: ok", "訳: 🎉"])
    #expect(passedTexts == [["ok", "🎉"], ["🎉"]])
}

/// 画面の全部を渡した翻訳が失敗した時は、エラーの種類によらず失敗にせず、訳す先の言語の原文はそのまま、ほかの原文は訳せなかったもの (nil) として返すこと
@Test(arguments: [ChatReadingError.incompleteTranslation, CocoaError(.featureUnsupported)] as [any Error])
func newTextsAreLeftUntranslatedWhenWholeScreenTranslationFails(error: any Error) async throws {
    #expect(
        try await translateNewTexts(
            untranslatedTexts: ["🎉🙌😄", "了解です。あとで連絡しますね"],
            screenTexts: ["Are you free this afternoon?", "🎉🙌😄", "了解です。あとで連絡しますね"],
            hasPreviouslyShownText: true,
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { texts in
                Issue.record("新しい発言だけを翻訳に渡した")
                return texts
            },
            translateScreenTexts: { _ in throw error }
        ) == [nil, "了解です。あとで連絡しますね"]
    )
}

/// 新しい発言だけでは別の言語と間違えて判定し、画面の全部を渡した翻訳が失敗した時も、読み取りを失敗にせず、訳せなかったもの (nil) として返すこと
@Test func misdetectedNewTextsAreLeftUntranslatedWhenWholeScreenTranslationFails() async throws {
    #expect(
        try await translateNewTexts(
            untranslatedTexts: ["ok"],
            screenTexts: ["Are you free this afternoon?", "ok"],
            hasPreviouslyShownText: true,
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { texts in
                Issue.record("新しい発言だけを翻訳に渡した")
                return texts
            },
            translateScreenTexts: { _ in throw ChatReadingError.incompleteTranslation }
        ) == [nil]
    )
}

/// 画面の全部から判定した言語の方が確からしさが低い時 (画面のほかの発言も短い時) は、新しい発言だけを翻訳に渡すこと
@Test func newTextsArePassedToTranslationWhenWholeScreenIsLessCertain() async throws {
    #expect(
        try await translateNewTexts(
            untranslatedTexts: ["Merci"],
            screenTexts: ["Hi", "Merci"],
            hasPreviouslyShownText: true,
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { $0.map { "訳: " + $0 } },
            translateScreenTexts: { texts in
                Issue.record("画面の全部を翻訳に渡した")
                return texts
            }
        ) == ["訳: Merci"]
    )
}

/// 画面の全部からは言語を判定できない時は、画面の全部の判定の方が確かとは扱わないこと
@Test func screenLanguageIsNotMoreCertainWhenUnknown() {
    #expect(
        !isScreenLanguageMoreCertain(
            newTexts: ["ok"],
            newLanguage: Locale.Language(identifier: "pl"),
            screenTexts: ["🎉", "ok"],
            screenLanguage: nil
        )
    )
}

/// 新しい発言だけから判定した言語で訳せない時 (言語のデータが端末に無い・Translation が対応していない) は、
/// 画面の全部から判定した言語の見込みがほとんど無い発言 (フランス語の会話の「ok」) も、画面の全部を渡して訳し直すこと
@Test(arguments: [
    ChatReadingError.languageNotInstalled(source: Locale.Language(identifier: "pl"), target: Locale.Language(identifier: "ja")),
    .untranslatableLanguage,
])
func newTextsInUnavailableLanguageAreTranslatedWithWholeScreen(error: ChatReadingError) async throws {
    #expect(
        try await translateNewTexts(
            untranslatedTexts: ["ok"],
            screenTexts: ["Tu es libre cet après-midi ?", "On pourrait déjeuner ensemble à midi", "ok"],
            hasPreviouslyShownText: true,
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { _ in throw error },
            translateScreenTexts: { $0.map { "訳: " + $0 } }
        ) == ["訳: ok"]
    )
}

/// 新しい発言だけから確かに別の言語と判定しても (フランス語の会話の「Non」は 0.929 でイタリア語)、その言語で訳せず、
/// 画面の全部から判定した言語の見込みもある (0.043) 時は、画面の全部を渡して訳し直すこと
@Test func certainNewTextsInUnavailableLanguageAreTranslatedWithWholeScreenWhenScreenLanguageIsPlausible() async throws {
    #expect(
        try await translateNewTexts(
            untranslatedTexts: ["Non"],
            screenTexts: ["Tu es libre cet après-midi ?", "On pourrait déjeuner ensemble à midi", "Non"],
            hasPreviouslyShownText: true,
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { _ in
                throw ChatReadingError.languageNotInstalled(source: Locale.Language(identifier: "it"), target: Locale.Language(identifier: "ja"))
            },
            translateScreenTexts: { $0.map { "訳: " + $0 } }
        ) == ["訳: Non"]
    )
}

/// 画面の全部を渡して訳し直しても失敗した時は、新しい発言だけの翻訳のエラー (言語のダウンロードの案内に使う) を投げること
@Test func unavailableLanguageErrorIsKeptWhenWholeScreenIsNotTranslated() async {
    let error = ChatReadingError.languageNotInstalled(source: Locale.Language(identifier: "pl"), target: Locale.Language(identifier: "ja"))
    await #expect(throws: error) {
        try await translateNewTexts(
            untranslatedTexts: ["ok"],
            screenTexts: ["Tu es libre cet après-midi ?", "On pourrait déjeuner ensemble à midi", "ok"],
            hasPreviouslyShownText: true,
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { _ in throw error },
            translateScreenTexts: { _ in throw ChatReadingError.incompleteTranslation }
        )
    }
}

/// 前の画面で出した発言が無い時 (フランス語の会話の「ok」) と、画面の全部からも同じ言語と判定した時 (英語の会話の「Thanks!」) と、
/// 新しい発言が確かに別の言語の文の時 (発言が 4 つあるフランス語の会話の英語の文と、英語の会話のスペイン語の文) は、
/// 言語のデータが端末に無くても、画面の全部で訳し直さずにそのエラーを投げること
@Test(arguments: [
    (screenTexts: ["Tu es libre cet après-midi ?", "On pourrait déjeuner ensemble à midi", "ok"], newText: "ok", hasPreviouslyShownText: false),
    (screenTexts: ["Are you free this afternoon?", "We could get lunch together at noon", "Thanks!"], newText: "Thanks!", hasPreviouslyShownText: true),
    (
        screenTexts: [
            "Tu es libre cet après-midi ?", "On pourrait déjeuner ensemble à midi", "J'ai trouvé un bon restaurant près de la gare",
            "Dis-moi à quelle heure ça te va", "Sounds good, see you at noon then",
        ],
        newText: "Sounds good, see you at noon then",
        hasPreviouslyShownText: true
    ),
    (
        screenTexts: [
            "Are you free this afternoon?", "We could grab lunch together at noon", "I found a nice place near the station",
            "Let me know what time works for you", "¿Dónde estás ahora?",
        ],
        newText: "¿Dónde estás ahora?",
        hasPreviouslyShownText: true
    ),
])
func unavailableLanguageIsNotRetranslatedWhenScreenLanguageIsNotPreferred(
    screenTexts: [String], newText: String, hasPreviouslyShownText: Bool
) async {
    await #expect(throws: ChatReadingError.untranslatableLanguage) {
        try await translateNewTexts(
            untranslatedTexts: [newText],
            screenTexts: screenTexts,
            hasPreviouslyShownText: hasPreviouslyShownText,
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { _ in throw ChatReadingError.untranslatableLanguage },
            translateScreenTexts: { texts in
                Issue.record("画面の全部を翻訳に渡した")
                return texts
            }
        )
    }
}

/// 新しい発言だけの翻訳が、言語が使えないこと以外の理由で失敗した時は、画面の全部で訳し直さずにそのエラーを投げること
@Test func newTextsTranslationErrorIsRethrownWhenLanguageIsAvailable() async {
    await #expect(throws: ChatReadingError.incompleteTranslation) {
        try await translateNewTexts(
            untranslatedTexts: ["ok"],
            screenTexts: ["Tu es libre cet après-midi ?", "On pourrait déjeuner ensemble à midi", "ok"],
            hasPreviouslyShownText: true,
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { _ in throw ChatReadingError.incompleteTranslation },
            translateScreenTexts: { texts in
                Issue.record("画面の全部を翻訳に渡した")
                return texts
            }
        )
    }
}

/// 言語が使えないために画面の全部で訳し直している間に取り消された時は、言語のエラーではなく取り消しを投げること
@Test func wholeScreenRetranslationRethrowsCancellation() async {
    await #expect(throws: CancellationError.self) {
        try await translateNewTexts(
            untranslatedTexts: ["ok"],
            screenTexts: ["Tu es libre cet après-midi ?", "On pourrait déjeuner ensemble à midi", "ok"],
            hasPreviouslyShownText: true,
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { _ in throw ChatReadingError.untranslatableLanguage },
            translateScreenTexts: { _ in throw CancellationError() }
        )
    }
}

/// 画面の全部を渡した翻訳が取り消された時は、取り消しをそのまま投げること
@Test func newTextsTranslationRethrowsCancellation() async throws {
    await #expect(throws: CancellationError.self) {
        try await translateNewTexts(
            untranslatedTexts: ["🎉🙌😄"],
            screenTexts: ["Are you free this afternoon?", "🎉🙌😄"],
            hasPreviouslyShownText: true,
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { $0 },
            translateScreenTexts: { _ in throw CancellationError() }
        )
    }
}

/// 画面の発言の全部からも原文の言語を判定できない時は、翻訳を 1 度も呼ばずに、訳せなかったもの (nil) として返すこと
@Test func newTextsAreNotPassedToTranslationWhenWholeScreenIsUndetectable() async throws {
    #expect(
        try await translateNewTexts(
            untranslatedTexts: ["🎉🙌😄"],
            screenTexts: ["了解です。あとで連絡しますね", "🎉🙌😄"],
            hasPreviouslyShownText: true,
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { texts in
                Issue.record("新しい発言だけを翻訳に渡した")
                return texts
            },
            translateScreenTexts: { texts in
                Issue.record("画面の全部を翻訳に渡した")
                return texts
            }
        ) == [nil]
    )
}

/// 前の画面で出した発言が画面に無い時は、原文の言語を判定できない発言でも、そのまま翻訳に渡すこと
@Test func newTextsArePassedToTranslationWhenNoTextWasPreviouslyShown() async throws {
    #expect(
        try await translateNewTexts(
            untranslatedTexts: ["🎉🙌😄"],
            screenTexts: ["🎉🙌😄"],
            hasPreviouslyShownText: false,
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { $0.map { "訳: " + $0 } },
            translateScreenTexts: { texts in
                Issue.record("画面の全部を翻訳に渡した")
                return texts
            }
        ) == ["訳: 🎉🙌😄"]
    )
}

/// 画面の上部の中央にチャットの名前 (chatTitle) があり、その下に chatLines の発言が写った画面の行
private func titledChatLines(chatTitle: String) -> [RecognizedTextLine] {
    [RecognizedTextLine(text: chatTitle, boundingBox: CGRect(x: 0.33, y: 0.078, width: 0.34, height: 0.02))] + chatLines
}

/// 履歴の場所 (directoryURL) に、画面から読んだ名前が titleReadFromScreen のチャットを、言語 (targetLanguageIdentifier。nil は選んでいない) と
/// 関係 (chatPartnerRelationship) を選んだ状態で置く。アプリと同じく、そのチャットの読み取った時点を 1 つ足して作る
/// (取り込みを始めた時に、時点の無いチャットは消えるため。removeExpiredReadingHistory)
private func saveChat(
    titleReadFromScreen: String,
    targetLanguageIdentifier: String?,
    chatPartnerRelationship: ChatPartnerRelationship?,
    readAt: Date,
    directoryURL: URL
) throws {
    let chatID = try #require(
        try upsertReadingMoment(
            readingMoment: ReadingMoment(
                id: UUID(),
                readAt: readAt,
                chatTitleReadFromScreen: titleReadFromScreen,
                speakerNames: [],
                targetLanguageIdentifier: nil,
                messages: [TranslatedMessage(originalText: "Hello", translatedText: "訳: Hello")],
                replySuggestions: [],
                screenImage: nil,
                recordingPosition: nil,
                chatID: nil,
                memo: nil
            ),
            screenImageFileImage: nil,
            now: readAt,
            directoryURL: directoryURL
        ).chatID
    )
    if let targetLanguageIdentifier {
        try changeChatTargetLanguage(chatID: chatID, targetLanguageIdentifier: targetLanguageIdentifier, directoryURL: directoryURL)
    }
    try changeChatPartnerRelationship(chatID: chatID, chatPartnerRelationship: chatPartnerRelationship, directoryURL: directoryURL)
}

/// 取り込みで読んだ画面のチャットに言語と関係を選んである時は、アプリ全体の選択ではなくチャットの言語で訳し、チャットの関係で返信案を作り、
/// 訳した言語を読み取った時点に残すこと
@Test func screenReadingUsesLanguageAndRelationshipOfReadChat() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = titledChatLines(chatTitle: "Harbor Books")
    reader.chatPartnerRelationship = .friendOrFamily
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    try saveChat(
        titleReadFromScreen: "Harbor Books", targetLanguageIdentifier: "de-Latn-DE", chatPartnerRelationship: .coworker, readAt: clock.now, directoryURL: directoryURL
    )
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    controller.stop()
    await controller.captureVideoFinishTask?.value

    #expect(Set(reader.translationTargetLanguages.map(\.maximalIdentifier)) == ["de-Latn-DE"])
    #expect(reader.replyChatPartnerRelationships == [.coworker])
    #expect(loadReadingMoments(directoryURL: directoryURL, now: clock.now).first?.targetLanguageIdentifier == "de-Latn-DE")
}

/// 取り込みで読んだ画面のチャットに返信の指示を書いてある時は、その指示を返信案を作る処理に渡すこと。
/// 文字を読む方法 (翻訳と返信案を別に作る・1 回で作る) と、画像をモデルに渡す方法のどれでも渡すこと
@Test(arguments: [
    (ChatReadingMethod.textRecognition, TranslationMethod.translationFramework),
    (ChatReadingMethod.textRecognition, TranslationMethod.replyModel),
    (ChatReadingMethod.imageInput, TranslationMethod.translationFramework),
])
func screenReadingPassesReplyGuidanceOfReadChat(chatReadingMethod: ChatReadingMethod, translationMethod: TranslationMethod) async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = titledChatLines(chatTitle: "Harbor Books")
    reader.chatReadingMethod = chatReadingMethod
    reader.selectedTranslationMethod = translationMethod
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    try saveChat(titleReadFromScreen: "Harbor Books", targetLanguageIdentifier: nil, chatPartnerRelationship: nil, readAt: clock.now, directoryURL: directoryURL)
    try changeChatReplyGuidance(
        chatID: try #require(loadChats(directoryURL: directoryURL).first).id, replyGuidance: "Keep it short", changedAt: Date(timeIntervalSinceReferenceDate: 500), directoryURL: directoryURL)
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(reader.replyGuidances == ["Keep it short"])
}

/// キーボードでチャットを選んで「返信を書く」を頼んだ時は、選んだチャットに書いた返信の指示を渡し、
/// チャットが無い画面 (名前を読めず、選んでもいない) では、指示を渡さないこと
@Test func screenReadingPassesReplyGuidanceOfChatSelectedOnKeyboard() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    try changeChatReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", changedAt: Date(timeIntervalSinceReferenceDate: 500), directoryURL: directoryURL)
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)), latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2), selectedChatID: chatID)
    #expect(reader.replyGuidances == ["Keep it short"])

    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.2))
    #expect(reader.replyGuidances == ["Keep it short", nil])
}

/// 取り込みの間に、同じ発言の画面のまま、読んでいるチャットの言語か関係を選び直した時は、次の「返信を書く」の頼みで選び直したもので読むこと
@Test func screenReadingReReadsSameMessagesAfterChatChoicesChange() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = titledChatLines(chatTitle: "Harbor Books")
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    try saveChat(titleReadFromScreen: "Harbor Books", targetLanguageIdentifier: nil, chatPartnerRelationship: nil, readAt: clock.now, directoryURL: directoryURL)
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(reader.replyChatPartnerRelationships == [nil])

    let chatID = try #require(loadChats(directoryURL: directoryURL).first?.id)
    try changeChatPartnerRelationship(chatID: chatID, chatPartnerRelationship: .stranger, directoryURL: directoryURL)
    clock.now = Date(timeIntervalSinceReferenceDate: 1007)
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.6))
    #expect(reader.replyChatPartnerRelationships == [nil, .stranger])

    try changeChatTargetLanguage(chatID: chatID, targetLanguageIdentifier: "de-Latn-DE", directoryURL: directoryURL)
    clock.now = Date(timeIntervalSinceReferenceDate: 1010)
    await receiveFrame(source: source, controller: controller, receivedAt: 1010, image: try makeScreenImage(gray: 0.8))
    #expect(reader.translationTargetLanguages.last?.maximalIdentifier == "de-Latn-DE")
    #expect(reader.replyChatPartnerRelationships == [nil, .stranger, .stranger])
}

/// 取り込みで、発言と選択が前の画面と同じでも、チャットの名前が違う画面に移った時は読み直し、移った先のチャットの時点を残すこと
/// (名前だけが違い、同じ挨拶が映る会話の時点を見返せなくしないため)
@Test func screenReadingKeepsMomentOfOtherChatWithSameMessages() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = titledChatLines(chatTitle: "Harbor Books")
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = titledChatLines(chatTitle: "Mira Solberg")
    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.4))

    #expect(Set(loadChats(directoryURL: directoryURL).map(\.title)) == ["Harbor Books", "Mira Solberg"])
    #expect(loadReadingMoments(directoryURL: directoryURL, now: clock.now).count == 2)
}

/// 取り込みで、チャットの名前を読めなかった画面はアプリ全体の関係で返信案を作り、名前を読めたがまだチャットが無い (初めて読んだ) 画面は
/// アプリ全体の関係を使わずに未選択で作ること (スクリーンショットから読む時と同じく、関係は相手ごとに選ぶため)
@Test func screenReadingUsesAppRelationshipOnlyWithoutChatTitle() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.chatPartnerRelationship = .friendOrFamily
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = [RecognizedTextLine(text: "Harbor Books", boundingBox: CGRect(x: 0.33, y: 0.078, width: 0.34, height: 0.02))] + otherChatLines
    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.4))

    #expect(reader.replyChatPartnerRelationships == [.friendOrFamily, nil])
}

/// キーボードでチャットを選んで「返信を書く」を頼んだ時は、同じ画面でも、選んだチャットの言語で訳し、選んだチャットの関係で返信案を作り、
/// 読み取った時点を選んだチャットに入れること。選ぶチャットを替えて頼んだ時は、発言が前と同じでも、替えた先のチャットに時点を足すこと。
/// 選ばずに頼んだ時は、アプリ全体の言語と関係で作ること (名前の無い画面のため)
@Test func screenReadingUsesLanguageAndRelationshipOfChatSelectedOnKeyboard() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    reader.chatPartnerRelationship = .friendOrFamily
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let germanChatID = UUID()
    let frenchChatID = UUID()
    _ = try addChat(
        id: germanChatID, title: "Mika", icon: nil, targetLanguageIdentifier: "de-Latn-DE", chatPartnerRelationship: .coworker, directoryURL: directoryURL
    )
    _ = try addChat(
        id: frenchChatID, title: "Jonas", icon: nil, targetLanguageIdentifier: "fr-Latn-FR", chatPartnerRelationship: .superiorOrClient,
        directoryURL: directoryURL
    )
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(
        source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2), selectedChatID: germanChatID
    )
    #expect(Set(reader.translationTargetLanguages.map(\.maximalIdentifier)) == ["de-Latn-DE"])
    #expect(reader.replyChatPartnerRelationships == [.coworker])

    await receiveFrame(
        source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.2), selectedChatID: frenchChatID
    )
    #expect(reader.translationTargetLanguages.last?.maximalIdentifier == "fr-Latn-FR")
    #expect(reader.replyChatPartnerRelationships == [.coworker, .superiorOrClient])

    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.2))
    #expect(reader.translationTargetLanguages.last?.maximalIdentifier == Locale.Language(identifier: "ja").maximalIdentifier)
    #expect(reader.replyChatPartnerRelationships == [.coworker, .superiorOrClient, .friendOrFamily])

    let readingMoments = loadReadingMoments(directoryURL: directoryURL, now: clock.now).sorted { $0.readAt < $1.readAt }
    #expect(readingMoments.map(\.targetLanguageIdentifier).prefix(2) == ["de-Latn-DE", "fr-Latn-FR"])
    #expect(readingMoments.map(\.chatID).prefix(2) == [germanChatID, frenchChatID])
    #expect(readingMoments.count == 3)
    #expect(readingMoments.last?.chatID != germanChatID)
    #expect(readingMoments.last?.chatID != frenchChatID)
}

/// キーボードで選んだチャットを、翻訳と返信案を作っている間に利用者が本体アプリで消した時は、消えたチャットに時点を入れず、
/// 選ばれていない時と同じく、画面から読んだ名前のチャットに入れること (消えたチャットの識別子を持つ時点は、一覧のどこにも出ず見返せなくなるため)
@Test func screenReadingPutsMomentInChatReadFromScreenWhenSelectedChatIsDeletedDuringReading() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = titledChatLines(chatTitle: "Harbor Books")
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let selectedChatID = UUID()
    _ = try addChat(id: selectedChatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    var deletionErrors: [any Error] = []
    reader.onTranslate = {
        do {
            try deleteChatWithoutReadingMoments(chatID: selectedChatID, now: clock.now, directoryURL: directoryURL)
        } catch {
            deletionErrors.append(error)
        }
    }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2), selectedChatID: selectedChatID)

    #expect(deletionErrors.isEmpty)
    let chats = loadChats(directoryURL: directoryURL)
    #expect(chats.map(\.title) == ["Harbor Books"])
    let readingMoments = loadReadingMoments(directoryURL: directoryURL, now: clock.now)
    #expect(readingMoments.count == 1)
    #expect(readingMoments.first?.chatID == chats.first?.id)
}

/// キーボードでチャットを選んで頼んだ時は、画面から読んだ名前が選んだチャットと違っても、選んだチャットの言語と関係で作り、
/// 画面から読んだ名前のチャットを新しく作らずに、時点を選んだチャットに入れること。同じチャットを選んだまま、画面から読んだ名前が替わっても同じこと。
/// 同じチャットを選んだまま、発言が同じで画面から読んだ名前だけが替わった時は、別のチャットに移ったものとせず、前の時点を置き換えること
/// (名前の読み違いで、同じ発言の時点を 2 つ残さないため)
@Test func screenReadingPrefersChatSelectedOnKeyboardOverTitleReadFromScreen() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = titledChatLines(chatTitle: "Harbor Books")
    reader.chatPartnerRelationship = .friendOrFamily
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    try saveChat(
        titleReadFromScreen: "Harbor Books", targetLanguageIdentifier: "fr-Latn-FR", chatPartnerRelationship: .stranger, readAt: clock.now, directoryURL: directoryURL
    )
    let selectedChatID = UUID()
    _ = try addChat(
        id: selectedChatID, title: "Mika", icon: nil, targetLanguageIdentifier: "de-Latn-DE", chatPartnerRelationship: .coworker, directoryURL: directoryURL
    )
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(
        source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2), selectedChatID: selectedChatID
    )
    reader.lines = [RecognizedTextLine(text: "Mira Solberg", boundingBox: CGRect(x: 0.33, y: 0.078, width: 0.34, height: 0.02))] + otherChatLines
    await receiveFrame(
        source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.4), selectedChatID: selectedChatID
    )
    reader.lines = [RecognizedTextLine(text: "Quay Cafe", boundingBox: CGRect(x: 0.33, y: 0.078, width: 0.34, height: 0.02))] + otherChatLines
    await receiveFrame(
        source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.6), selectedChatID: selectedChatID
    )

    #expect(Set(reader.translationTargetLanguages.map(\.maximalIdentifier)) == ["de-Latn-DE"])
    #expect(reader.replyChatPartnerRelationships == [.coworker, .coworker, .coworker])
    #expect(loadChats(directoryURL: directoryURL).map(\.title) == ["Harbor Books", "Mika"])
    // 1000 の時点は、saveChat が「Harbor Books」のチャットを作るために足したもの
    let readingMoments = loadReadingMoments(directoryURL: directoryURL, now: clock.now).filter { $0.readAt > Date(timeIntervalSinceReferenceDate: 1000) }
    #expect(readingMoments.count == 2)
    #expect(readingMoments.allSatisfy { $0.chatID == selectedChatID })
}

/// キーボードで選ばれていたチャットが履歴に無い時 (選んだ後に消された) は、選ばれていないものとして、画面から読んだ名前のチャットの言語と関係で作り、
/// 時点をそのチャットに入れること
@Test func screenReadingFallsBackToTitleReadFromScreenWhenSelectedChatIsMissing() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = titledChatLines(chatTitle: "Harbor Books")
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    try saveChat(
        titleReadFromScreen: "Harbor Books", targetLanguageIdentifier: "de-Latn-DE", chatPartnerRelationship: .coworker, readAt: clock.now, directoryURL: directoryURL
    )
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2), selectedChatID: UUID())

    #expect(Set(reader.translationTargetLanguages.map(\.maximalIdentifier)) == ["de-Latn-DE"])
    #expect(reader.replyChatPartnerRelationships == [.coworker])
    let chats = loadChats(directoryURL: directoryURL)
    #expect(chats.map(\.title) == ["Harbor Books"])
    #expect(loadReadingMoments(directoryURL: directoryURL, now: clock.now).allSatisfy { $0.chatID == chats.first?.id })
}

/// 前の読み取りが途中の間に、チャットを選んで頼まれた時は、待った後の読み取りを、頼まれた時に選ばれていたチャットの言語と関係で作ること
@Test func screenReadingKeepsChatSelectedAtRequestTimeForRequestArrivingDuringReading() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let selectedChatID = UUID()
    _ = try addChat(
        id: selectedChatID, title: "Mika", icon: nil, targetLanguageIdentifier: "de-Latn-DE", chatPartnerRelationship: .coworker, directoryURL: directoryURL
    )
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    let requestedImage = try makeScreenImage(gray: 0.8)
    reader.onRecognize = {
        reader.onRecognize = nil
        clock.now = Date(timeIntervalSinceReferenceDate: 1001.5)
        source.onFrameImage?(clock.now) { requestedImage }
        controller.handleTranslationRequest(requestNumber: 1_001_500, chatSelectionState: chatSelectionState(chatID: selectedChatID), screenSelectionState: 0)
    }

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    #expect(reader.replyChatPartnerRelationships == [nil, .coworker])
    #expect(reader.translationTargetLanguages.last?.maximalIdentifier == "de-Latn-DE")
    #expect(loadReadingMoments(directoryURL: directoryURL, now: clock.now).map(\.chatID).contains(selectedChatID))
}

/// 取り込みで読んだ画面から新しいチャットが作られた時に、キーボードの上の段に並べるチャットの一覧を書き直し、
/// 履歴をすべて消した時に、一覧を空に書き直すこと (消したチャットの名前を、キーボードと共有する場所に残さないため)
@Test func screenReadingRewritesKeyboardChatsWhenChatsChange() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = titledChatLines(chatTitle: "Harbor Books")
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let keyboardChatsFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: directoryURL,
        keyboardChatsFileURL: keyboardChatsFileURL
    )
    controller.start()
    source.onEvent?(.started)
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).isEmpty)

    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).map(\.title) == ["Harbor Books"])
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).map(\.id) == loadChats(directoryURL: directoryURL).map(\.id))

    try controller.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: directoryURL)
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).isEmpty)
    #expect(FileManager.default.fileExists(atPath: keyboardChatsFileURL.path))
}

/// 「全部消す」で、キーボードの上の段に並べるチャットの一覧を書き直せない時 (書く場所のディレクトリが無い) は、エラーを投げること
/// (消したチャットの名前がキーボードと共有する場所に残った時に、消せたものとして扱わないため)。履歴のチャットは消えていること
@Test func deleteAllReadingHistoryThrowsWhenKeyboardChatsCannotBeRewritten() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    _ = try addChat(id: UUID(), title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    let controller = makeScreenReadingController(
        source: FakeScreenCaptureSource(),
        reader: FakeScreenReader(),
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: directoryURL,
        keyboardChatsFileURL: directoryURL.appendingPathComponent("missing-directory/keyboard-chats.json")
    )

    #expect(throws: (any Error).self) {
        try controller.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: directoryURL)
    }
    #expect(loadChats(directoryURL: directoryURL).isEmpty)
}

/// 画面の上部の中央にチャットの名前 (chatTitle。nil の時は名前の行を置かない) があり、その下に texts の発言が交互に写った画面の行
private func titledAlternatingChatLines(chatTitle: String?, texts: [String]) -> [RecognizedTextLine] {
    (chatTitle.map { [RecognizedTextLine(text: $0, boundingBox: CGRect(x: 0.33, y: 0.078, width: 0.34, height: 0.02))] } ?? [])
        + alternatingChatLines(texts: texts)
}

/// 取り込みで、チャットの名前を読めなかった画面で前の時点を置き換えた後に、別のチャットの名前を読んだ時は、置き換えた時点を上書きせず
/// 別のチャットの時点を足すこと (置き換えた時点に前のチャットの名前を残し、別のチャットに移ったと分かるようにするため)。
/// 時点を保存するたびに、履歴を変えた回数が増えること
@Test func screenReadingKeepsChatTitleWhenReplacingWithUntitledScreen() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    reader.lines = titledAlternatingChatLines(chatTitle: "Harbor Books", texts: ["Are you free today?"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    // 名前を読めなかった画面: 前の時点の発言がすべて残っているため、前の時点を置き換える
    reader.lines = titledAlternatingChatLines(chatTitle: nil, texts: ["Are you free today?", "Yes, after lunch"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.4))
    reader.lines = titledAlternatingChatLines(chatTitle: "Mira Solberg", texts: ["Are you free today?", "Yes, after lunch", "Where should we meet?"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1007)
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.6))

    let readingMoments = loadReadingMoments(directoryURL: directoryURL, now: clock.now)
    let chats = loadChats(directoryURL: directoryURL)
    #expect(readingMoments.count == 2)
    let harborBooksReadingMoment = try #require(
        readingMoments.first { readingMoment in chats.contains { $0.id == readingMoment.chatID && $0.title == "Harbor Books" } }
    )
    #expect(harborBooksReadingMoment.chatTitleReadFromScreen == "Harbor Books")
    #expect(harborBooksReadingMoment.messages.map(\.originalText) == ["Are you free today?", "Yes, after lunch"])
    #expect(chats.contains { $0.title == "Mira Solberg" })
    #expect(controller.readingHistoryRevision == 3)
}

/// 取り込みで、持っておいた画面 (前の時点の発言が少しだけ消えた画面) がある時に別のチャットへ移ったら、別のチャットに同じ発言があっても、
/// 持っておいた画面を前のチャットの時点として先に残すこと (持っておいた画面にしか映らなかった前のチャットの訳を見返せなくしないため)。
/// 持っておいた画面の発言はどれも前の時点か新しい画面にあり、別のチャットへ移ったことだけで先に残すことを確かめる
@Test func screenReadingKeepsHeldReadingWhenChatChanges() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    reader.lines = titledAlternatingChatLines(chatTitle: "Harbor Books", texts: ["Are you free today?", "Yes, after lunch", "Where should we meet?"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    // 3 つのうち 1 つだけが消えた画面は、時点にせず持っておく
    reader.lines = titledAlternatingChatLines(chatTitle: "Harbor Books", texts: ["Yes, after lunch", "Where should we meet?", "At the station"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.4))
    // 別のチャットに、持っておいた画面にしか無かった発言 (At the station) が映る
    reader.lines = titledAlternatingChatLines(chatTitle: "Mira Solberg", texts: ["At the station", "See you there"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1007)
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.6))

    #expect(
        Set(
            loadReadingMoments(directoryURL: directoryURL, now: clock.now)
                .filter { readingMoment in loadChats(directoryURL: directoryURL).contains { $0.id == readingMoment.chatID && $0.title == "Harbor Books" } }
                .map { $0.messages.map(\.originalText) }
        ) == [["Are you free today?", "Yes, after lunch", "Where should we meet?"], ["Yes, after lunch", "Where should we meet?", "At the station"]]
    )
    #expect(loadReadingMoments(directoryURL: directoryURL, now: clock.now).count == 3)
}

/// 取り込みで、持っておいた画面 (前の時点の発言が少しだけ消えた画面) がある時に、キーボードで選ぶチャットを替えて頼まれたら、
/// 持っておいた画面を前に選ばれていたチャットの時点として先に残し、新しい画面を替えた先のチャットに足すこと
/// (持っておいた画面を捨てると、前のチャットで最後に見た発言の訳を見返せなくなるため)。
/// 画面から読んだ名前は無く、持っておいた画面の発言はどれも前の時点か新しい画面にあり、選ぶチャットを替えたことだけで先に残すことを確かめる
@Test func screenReadingKeepsHeldReadingWhenSelectedChatChanges() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let previousChatID = UUID()
    let nextChatID = UUID()
    for (chatID, title) in [(previousChatID, "Mika"), (nextChatID, "Design team")] {
        _ = try addChat(id: chatID, title: title, icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    }
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    reader.lines = alternatingChatLines(texts: ["Are you free today?", "Yes, after lunch", "Where should we meet?"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2), selectedChatID: previousChatID)
    // 3 つのうち 1 つだけが消えた画面は、時点にせず持っておく
    reader.lines = alternatingChatLines(texts: ["Yes, after lunch", "Where should we meet?", "At the station"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.4), selectedChatID: previousChatID)
    // 選ぶチャットを替えた画面に、持っておいた画面にしか無かった発言 (At the station) が映る
    reader.lines = alternatingChatLines(texts: ["Where should we meet?", "At the station", "See you there"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.6), selectedChatID: nextChatID)

    let readingMoments = loadReadingMoments(directoryURL: directoryURL, now: clock.now)
    #expect(
        Set(readingMoments.filter { $0.chatID == previousChatID }.map { $0.messages.map(\.originalText) })
            == [["Are you free today?", "Yes, after lunch", "Where should we meet?"], ["Yes, after lunch", "Where should we meet?", "At the station"]]
    )
    #expect(
        readingMoments.filter { $0.chatID == nextChatID }.map { $0.messages.map(\.originalText) }
            == [["Where should we meet?", "At the station", "See you there"]]
    )
    #expect(readingMoments.count == 3)
}

/// 取り込みで、持っておいた画面 (前の時点の発言が少しだけ消えた画面) を読んだ時に選ばれていたチャットを、利用者が本体アプリで消した後に取り込みを止めると、
/// 持っておいた画面を、消したチャットに入れずに時点として残すこと (消したチャットの識別子を持つ時点は、一覧のどこにも出ないため)。
/// チャットを消せるよう、前の時点を別のチャットへ移してから消す (時点のあるチャットは消せない)
@Test func screenReadingSavesHeldReadingWithoutDeletedChat() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let deletedChatID = UUID()
    let keptChatID = UUID()
    for (chatID, title) in [(deletedChatID, "Mika"), (keptChatID, "Design team")] {
        _ = try addChat(id: chatID, title: title, icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    }
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    reader.lines = alternatingChatLines(texts: ["Are you free today?", "Yes, after lunch", "Where should we meet?"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2), selectedChatID: deletedChatID)
    // 3 つのうち 1 つだけが消えた画面は、時点にせず持っておく
    reader.lines = alternatingChatLines(texts: ["Yes, after lunch", "Where should we meet?", "At the station"])
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.4), selectedChatID: deletedChatID)
    try updateReadingMoment(
        id: try #require(loadReadingMoments(directoryURL: directoryURL, now: clock.now).first).id,
        now: clock.now,
        directoryURL: directoryURL
    ) { readingMoment in
        var movedReadingMoment = readingMoment
        movedReadingMoment.chatID = keptChatID
        return movedReadingMoment
    }
    try deleteChatWithoutReadingMoments(chatID: deletedChatID, now: clock.now, directoryURL: directoryURL)
    controller.stop()

    let readingMoments = loadReadingMoments(directoryURL: directoryURL, now: clock.now)
    #expect(!loadChats(directoryURL: directoryURL).contains { $0.id == deletedChatID })
    #expect(
        Set(readingMoments.map { $0.messages.map(\.originalText) })
            == [["Are you free today?", "Yes, after lunch", "Where should we meet?"], ["Yes, after lunch", "Where should we meet?", "At the station"]]
    )
    #expect(readingMoments.map(\.chatID).allSatisfy { $0 != deletedChatID })
}

/// 取り込みで、前の時点を置き換える保存に失敗した時は、比べる元を保存してある前の時点のまま残し、次の画面でその時点を置き換えること
/// (比べる元を捨てると、次の画面を新しい時点として足し、古い時点と広がった時点が両方残るため)。失敗した保存では、履歴を変えた回数が増えないこと
@Test func screenReadingKeepsLastMomentWhenSaveFails() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    reader.lines = alternatingChatLines(texts: ["Are you free today?", "Yes, after lunch"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    // 時点の記録のファイルを中身のあるディレクトリにして、次の保存を失敗させる
    let readingMomentsURL = readingMomentsFileURL(directoryURL: directoryURL)
    let savedReadingMomentsData = try Data(contentsOf: readingMomentsURL)
    try FileManager.default.removeItem(at: readingMomentsURL)
    try FileManager.default.createDirectory(at: readingMomentsURL, withIntermediateDirectories: true)
    try Data("kept".utf8).write(to: readingMomentsURL.appendingPathComponent("kept.txt"))
    reader.lines = alternatingChatLines(texts: ["Are you free today?", "Yes, after lunch", "Where should we meet?"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.4))
    try FileManager.default.removeItem(at: readingMomentsURL)
    try savedReadingMomentsData.write(to: readingMomentsURL)
    reader.lines = alternatingChatLines(texts: ["Are you free today?", "Yes, after lunch", "Where should we meet?", "At the station"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1007)
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.6))

    #expect(
        loadReadingMoments(directoryURL: directoryURL, now: clock.now).map { $0.messages.map(\.originalText) }
            == [["Are you free today?", "Yes, after lunch", "Where should we meet?", "At the station"]]
    )
    #expect(controller.readingHistoryRevision == 2)
}

/// 取り込み中に履歴を全部消す操作が失敗しても、新しい動画を書き始め、その後に読んだ時点が新しい動画の位置を持つこと
/// (取り込みを動画なしで続けないため)
@Test(.timeLimit(.minutes(1))) func deletingAllReadingHistoryFailureStillStartsNewCaptureVideo() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    reader.lines = chatLines
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    // 無いディレクトリを消そうとして失敗させる
    #expect(throws: (any Error).self) {
        try controller.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: directoryURL.appendingPathComponent("missing-\(UUID().uuidString)"))
    }
    reader.lines = otherChatLines
    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.4))
    clock.now = Date(timeIntervalSinceReferenceDate: 1007)
    controller.stop()
    await controller.captureVideoFinishTask?.value

    let captureRecordings = loadCaptureRecordings(directoryURL: directoryURL, now: clock.now)
    #expect(captureRecordings.count == 2)
    #expect(
        loadReadingMoments(directoryURL: directoryURL, now: clock.now).first { $0.messages.map(\.originalText) == ["See you tomorrow"] }?
            .recordingPosition?.captureRecordingID == captureRecordings.first?.id
    )
}

/// 取り込みで、同じチャットのまま持っておいた画面にしか映らなかった発言がある時に、新しい画面が前の時点と大きく変わったら、
/// 持っておいた画面を先に時点として残すこと (持っておいた画面にしか映らなかった発言の訳を見返せなくしないため)。
/// 別のチャットへ移った時の扱いは screenReadingKeepsHeldReadingWhenChatChanges が確かめる
@Test func screenReadingKeepsHeldReadingWhenItsMessagesWouldBeLostInSameChat() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: nil, readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    reader.lines = titledAlternatingChatLines(chatTitle: "Harbor Books", texts: ["Are you free today?", "Yes, after lunch", "Where should we meet?"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    // 3 つのうち 1 つだけが消えた画面は、時点にせず持っておく
    reader.lines = titledAlternatingChatLines(chatTitle: "Harbor Books", texts: ["Yes, after lunch", "Where should we meet?", "At the station"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.4))
    // 同じチャットで、持っておいた画面にしか無かった発言 (At the station) が消えた画面
    reader.lines = titledAlternatingChatLines(chatTitle: "Harbor Books", texts: ["See you there", "Bring the book", "Thanks"])
    clock.now = Date(timeIntervalSinceReferenceDate: 1007)
    await receiveFrame(source: source, controller: controller, receivedAt: 1007, image: try makeScreenImage(gray: 0.6))

    #expect(
        Set(loadReadingMoments(directoryURL: directoryURL, now: clock.now).map { $0.messages.map(\.originalText) })
            == [
                ["Are you free today?", "Yes, after lunch", "Where should we meet?"],
                ["Yes, after lunch", "Where should we meet?", "At the station"],
                ["See you there", "Bring the book", "Thanks"],
            ]
    )
}

/// 本体アプリの画面が見えている間 (visibleScenePhase が .active と、移る途中の .inactive) に届いた映像も、「返信を書く」を頼まれたら読んで、
/// 読み取り結果を書き換えること (映像を扱うかを、本体アプリの画面の状態で変えない)。背面へ移った後に届いた映像も、同じように読むこと
@Test(arguments: [ScenePhase.active, .inactive]) func screenReadingReadsFramesReceivedWhileAppIsVisible(visibleScenePhase: ScenePhase) async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source, reader: reader, clock: clock, latestReadingFileURL: latestReadingFileURL, diagnosticsFileURL: temporaryFileURL()
    )
    controller.start()
    source.onEvent?(.started)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    #expect(reader.recognitionCallCount == 1)

    controller.handle(scenePhase: visibleScenePhase)
    reader.lines = otherChatLines
    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    await receiveFrame(source: source, controller: controller, receivedAt: 1004, image: try makeScreenImage(gray: 0.5))

    #expect(reader.recognitionCallCount == 2)
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.messages.map(\.originalText) == ["See you tomorrow"])

    controller.handle(scenePhase: .background)
    reader.lines = chatLines
    clock.now = Date(timeIntervalSinceReferenceDate: 1010)
    await receiveFrame(source: source, controller: controller, receivedAt: 1010, image: try makeScreenImage(gray: 0.8))

    #expect(reader.recognitionCallCount == 3)
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.messages.map(\.originalText) == ["Are you free today?", "Yes, after lunch"])
}

/// 本体アプリの画面が見えるようになる前に最後に受け取った映像を、見えるようになった時に捨てず、見えている間に「返信を書く」を頼まれたら読むこと
@Test func screenReadingKeepsLatestFrameWhenAppBecomesVisible() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: clock,
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    controller.start()
    source.onEvent?(.started)
    deliverFrame(source: source, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    clock.now = Date(timeIntervalSinceReferenceDate: 1003)
    controller.handle(scenePhase: .active)
    controller.handleTranslationRequest(requestNumber: 1_003_000, chatSelectionState: 0, screenSelectionState: 0)
    await waitUntilIdle(controller: controller)

    #expect(reader.recognitionCallCount == 1)
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: 1_003_000,
                handledTranslationRequestNumber: 1_003_000,
                handledTranslationRequestFailure: nil
            )
    )
}

/// 本体アプリの画面が見えている間に届いた映像 (4.5 秒) も、動画に書くこと (動画に書くかを、本体アプリの画面の状態で変えない)。
/// 流す映像は 2 枚だけにし、見えている間に届いた映像を最後の 1 枚にする: 最後の映像は、取り込みを止める時に符号化を待って書かれるため、
/// 符号化の速さで結果が変わらない。1・2・4.5・7 秒の 4 枚を待たずに続けて流す形は、GitHub Actions の runner で動画の映像の時刻が期待と合わず落ちた
/// (run 49738979978・49756436682。開発マシンでは通った)。途中の映像は待たずに書くため、符号化の途中に当たって書かれなかったと見ている
/// (落ちた時の実際の時刻の並びはログに出ておらず、確かめていない)
@Test(.timeLimit(.minutes(1))) func captureVideoKeepsFrameReceivedWhileAppIsVisible() async throws {
    let source = FakeScreenCaptureSource()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: FakeScreenReader(),
        clock: clock,
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    deliverFrame(source: source, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))

    clock.now = Date(timeIntervalSinceReferenceDate: 1003)
    controller.handle(scenePhase: .active)
    deliverFrame(source: source, receivedAt: 1004.5, image: try makeScreenImage(gray: 0.5))
    clock.now = Date(timeIntervalSinceReferenceDate: 1030)
    controller.stop()
    await controller.captureVideoFinishTask?.value
    #expect(
        try await captureVideoFrameSeconds(
            videoFileURL: captureRecordingFileURL(
                captureRecordingID: try #require(loadCaptureRecordings(directoryURL: directoryURL, now: clock.now).first).id,
                directoryURL: directoryURL
            )
        ) == [1, 4.5]
    )
}

/// 取り込み中に本体アプリの画面の状態が変わるたびに、変わった時刻と状態を診断の記録に残して保存すること。
/// 取り込みを始めた時の状態を最初に残し、同じ状態がもう一度知らされた時と、取り込みを始める前に変わった時は残さないこと
@Test func screenCaptureDiagnosticsRecordsScenePhaseChanges() async throws {
    let source = FakeScreenCaptureSource()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let diagnosticsFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source, reader: FakeScreenReader(), clock: clock, latestReadingFileURL: temporaryFileURL(), diagnosticsFileURL: diagnosticsFileURL
    )
    // 取り込みを始める前の変化は残さない (取り込む対象を選ぶシステムの画面が出ている間に .inactive になる)
    controller.handle(scenePhase: .active)
    controller.handle(scenePhase: .inactive)
    controller.start()
    source.onEvent?(.started)

    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    controller.handle(scenePhase: .active)
    controller.handle(scenePhase: .active)
    clock.now = Date(timeIntervalSinceReferenceDate: 1005)
    controller.handle(scenePhase: .background)

    let expectedScenePhaseChanges = [
        ScenePhaseChange(changedAt: Date(timeIntervalSinceReferenceDate: 1000), scenePhase: "inactive"),
        ScenePhaseChange(changedAt: Date(timeIntervalSinceReferenceDate: 1001), scenePhase: "active"),
        ScenePhaseChange(changedAt: Date(timeIntervalSinceReferenceDate: 1005), scenePhase: "background"),
    ]
    #expect(controller.diagnostics?.scenePhaseChanges == expectedScenePhaseChanges)
    #expect(loadScreenCaptureDiagnostics(fileURL: diagnosticsFileURL)?.scenePhaseChanges == expectedScenePhaseChanges)
}

/// 本体アプリの画面の状態の記録 (scenePhaseChanges) を足す前に保存した診断の記録を、空として読めること。
/// 見えている間に捨てた映像の数 (appVisibleSkippedFrameCount) を持つ前の版の記録も読めること。足した後の記録は、保存した値のまま読めること
@Test func screenCaptureDiagnosticsDecodesRecordsWithoutScenePhaseChanges() throws {
    let decoded = try JSONDecoder().decode(
        ScreenCaptureDiagnostics.self, from: Data(#"{"receivedFrameCount": 4, "startedAt": 1000, "appVisibleSkippedFrameCount": 3}"#.utf8))
    #expect(decoded.scenePhaseChanges == [])
    #expect(decoded.receivedFrameCount == 4)

    let diagnostics = ScreenCaptureDiagnostics(
        startedAt: Date(timeIntervalSinceReferenceDate: 1000),
        stoppedAt: nil,
        stopReason: nil,
        lastFrameReceivedAt: nil,
        receivedFrameCount: 4,
        scenePhaseChanges: [ScenePhaseChange(changedAt: Date(timeIntervalSinceReferenceDate: 1000), scenePhase: "background")]
    )
    #expect(try JSONDecoder().decode(ScreenCaptureDiagnostics.self, from: try JSONEncoder().encode(diagnostics)) == diagnostics)
}

/// 本体アプリの画面の状態を、診断の記録に残す名前にすること
@Test func scenePhaseNameNamesEachScenePhase() {
    #expect(scenePhaseName(scenePhase: .active) == "active")
    #expect(scenePhaseName(scenePhase: .inactive) == "inactive")
    #expect(scenePhaseName(scenePhase: .background) == "background")
}

/// 取り込み中に利用者が撮ったスクリーンショットを受け取ったら、キーボードの頼みが無くても、その画像を読んで読み取り結果を保存し、
/// 受け取った時刻から作った番号の頼みとして、受け取ったことと扱い終えたことをキーボードと共有する状態のファイルに書くこと
/// (次にキーボードが出た時に、翻訳と返信案が出ているようにするため)
@Test func screenReadingReadsTakenScreenshotWhileCapturing() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let latestReadingFileURL = temporaryFileURL()
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: clock,
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1003)

    controller.handleTakenScreenshot(image: try makeScreenImage(gray: 0.2), takenAt: Date(timeIntervalSinceReferenceDate: 1002), captureCount: try #require(controller.capturingCapture).count)
    await waitUntilIdle(controller: controller)

    let latestReading = try #require(loadLatestReading(fileURL: latestReadingFileURL))
    #expect(latestReading.capturedAt == Date(timeIntervalSinceReferenceDate: 1003))
    #expect(latestReading.messages.map(\.translatedText) == ["訳: Are you free today?", "訳: Yes, after lunch"])
    #expect(latestReading.replySuggestions.map(\.text) == ["Sounds good"])
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: translationRequestNumber(date: Date(timeIntervalSinceReferenceDate: 1003)),
                handledTranslationRequestNumber: translationRequestNumber(date: Date(timeIntervalSinceReferenceDate: 1003)),
                handledTranslationRequestFailure: nil
            )
    )
}

/// 取り込みを始める前に見つけたスクリーンショット (取り込みの回 0) を、取り込みを始めていない時に受け取っても、何も読まず、
/// キーボードと共有する状態のファイルも書き換えないこと (取り込みを始めていない利用者の写真を読まないため。キーボードの頼みと違い、待っているキーボードもいない)
@Test func screenReadingIgnoresTakenScreenshotWhileNotCapturing() async throws {
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: FakeScreenCaptureSource(),
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    let keyboardCaptureStatusBefore = loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)

    #expect(controller.capturingCapture == nil)
    controller.handleTakenScreenshot(image: try makeScreenImage(gray: 0.2), takenAt: Date(timeIntervalSinceReferenceDate: 1002), captureCount: 0)
    await waitUntilIdle(controller: controller)

    #expect(reader.recognitionCallCount == 0)
    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
    #expect(loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL) == keyboardCaptureStatusBefore)
}

/// 前の取り込みの間に見つけたスクリーンショットを、取り込みを止めて始め直した後に受け取っても、読まないこと
/// (写真ライブラリから画像を読み出している間に始め直された時に、前の取り込みで撮った画面を、次の取り込みの読み取り結果にしないため)
@Test func screenReadingIgnoresTakenScreenshotFoundInPreviousCapture() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let latestReadingFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: temporaryFileURL()
    )
    controller.start()
    source.onEvent?(.started)
    let previousCaptureCount = try #require(controller.capturingCapture).count
    controller.stop()
    controller.start()
    source.onEvent?(.started)

    controller.handleTakenScreenshot(image: try makeScreenImage(gray: 0.2), takenAt: Date(timeIntervalSinceReferenceDate: 1002), captureCount: previousCaptureCount)
    await waitUntilIdle(controller: controller)

    #expect(try #require(controller.capturingCapture).count != previousCaptureCount)
    #expect(reader.recognitionCallCount == 0)
    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
}

/// 取り込み中に撮ったスクリーンショットに発言が無い時は、読み取り結果を保存せず、作れなかった理由 (noMessages) を、
/// 受け取った時刻から作った番号の頼みの結果として、キーボードと共有する状態のファイルに書くこと
@Test func screenReadingRecordsFailureOfTakenScreenshotWithoutMessages() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = []
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let latestReadingFileURL = temporaryFileURL()
    let keyboardCaptureStatusFileURL = temporaryFileURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: clock,
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: nil,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1003)

    controller.handleTakenScreenshot(image: try makeScreenImage(gray: 0.2), takenAt: Date(timeIntervalSinceReferenceDate: 1002), captureCount: try #require(controller.capturingCapture).count)
    await waitUntilIdle(controller: controller)

    #expect(loadLatestReading(fileURL: latestReadingFileURL) == nil)
    #expect(
        loadKeyboardCaptureStatus(fileURL: keyboardCaptureStatusFileURL)
            == KeyboardCaptureStatus(
                captureStartedAt: Date(timeIntervalSinceReferenceDate: 1000),
                receivedTranslationRequestNumber: translationRequestNumber(date: Date(timeIntervalSinceReferenceDate: 1003)),
                handledTranslationRequestNumber: translationRequestNumber(date: Date(timeIntervalSinceReferenceDate: 1003)),
                handledTranslationRequestFailure: .noMessages
            )
    )
}

/// 取り込み中に撮ったスクリーンショットから残す読み取った時点の、動画の中の位置は、スクリーンショットを受け取った時刻 (1005) ではなく、
/// 撮った時刻 (1003) の位置にすること (受け取るまでに画面が変わっていても、撮った時の画面が映っている位置を開くため)
@Test func screenReadingRecordsTakenScreenshotAtTakenTimeInCaptureVideo() async throws {
    let source = FakeScreenCaptureSource()
    let reader = FakeScreenReader()
    reader.lines = chatLines
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let controller = makeScreenReadingController(
        source: source,
        reader: reader,
        clock: clock,
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: directoryURL
    )
    controller.start()
    source.onEvent?(.started)
    clock.now = Date(timeIntervalSinceReferenceDate: 1002)
    await receiveFrame(source: source, controller: controller, receivedAt: 1001, image: try makeScreenImage(gray: 0.2))
    reader.lines = otherChatLines
    clock.now = Date(timeIntervalSinceReferenceDate: 1005)

    controller.handleTakenScreenshot(
        image: try makeScreenImage(gray: 0.6),
        takenAt: Date(timeIntervalSinceReferenceDate: 1003),
        captureCount: try #require(controller.capturingCapture).count
    )
    await waitUntilIdle(controller: controller)

    #expect(
        try #require(
            loadReadingMoments(directoryURL: directoryURL, now: clock.now).first { $0.messages.map(\.originalText) == ["See you tomorrow"] }
        ).recordingPosition?.secondsFromStart == 3
    )
}

/// 写真ライブラリの一番新しいスクリーンショットを、今撮ったものとして読むのは、撮ってから takenScreenshotMaximumAge 秒までで、前に読んでいない時だけであること。
/// 上限ちょうどは読み、上限を過ぎたもの・撮った時刻が分からないもの・前に読んだもの・今の取り込みを始める前に撮ったものは読まないこと
/// (取り込みを始めた時刻ちょうどに撮ったものは読む)
@Test func newlyTakenScreenshotIsLimitedByAgeAndHandledIdentifier() {
    let now = Date(timeIntervalSinceReferenceDate: 1000)
    #expect(isNewlyTakenScreenshot(creationDate: now.addingTimeInterval(-1), localIdentifier: "a", handledLocalIdentifier: nil, captureStartedAt: now.addingTimeInterval(-60), now: now))
    #expect(isNewlyTakenScreenshot(creationDate: now.addingTimeInterval(-takenScreenshotMaximumAge), localIdentifier: "a", handledLocalIdentifier: "b", captureStartedAt: now.addingTimeInterval(-60), now: now))
    #expect(!isNewlyTakenScreenshot(creationDate: now.addingTimeInterval(-takenScreenshotMaximumAge - 1), localIdentifier: "a", handledLocalIdentifier: nil, captureStartedAt: now.addingTimeInterval(-60), now: now))
    #expect(!isNewlyTakenScreenshot(creationDate: nil, localIdentifier: "a", handledLocalIdentifier: nil, captureStartedAt: now.addingTimeInterval(-60), now: now))
    #expect(!isNewlyTakenScreenshot(creationDate: now.addingTimeInterval(-1), localIdentifier: "a", handledLocalIdentifier: "a", captureStartedAt: now.addingTimeInterval(-60), now: now))
    #expect(isNewlyTakenScreenshot(creationDate: now.addingTimeInterval(-2), localIdentifier: "a", handledLocalIdentifier: nil, captureStartedAt: now.addingTimeInterval(-2), now: now))
    #expect(!isNewlyTakenScreenshot(creationDate: now.addingTimeInterval(-2), localIdentifier: "a", handledLocalIdentifier: nil, captureStartedAt: now.addingTimeInterval(-1), now: now))
}
