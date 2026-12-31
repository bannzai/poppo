import CoreGraphics
import Foundation
import FoundationModels
import Testing

@testable import Poppo

/// テストごとに別の、空の UserDefaults を作って返す。アプリの UserDefaults (standard) と、ほかのテストの値を混ぜないため
private func makeEmptyUserDefaults() throws -> UserDefaults {
    let suiteName = "ImageChatReadingTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults(suiteName: suiteName))
    userDefaults.removePersistentDomain(forName: suiteName)
    return userDefaults
}

/// 1 ピクセルの画像を返す。画像の中身を見ない処理に渡すためのもの
private func makeImage() throws -> CGImage {
    try #require(
        CGContext(
            data: nil,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        )?
        .makeImage()
    )
}

/// 発言の組 (messages。原文と訳文の組) と返信の文 (replies) を、画面の画像を渡したモデルが返す値の形 (GeneratedChatReading) にして返す
private func makeGeneratedChatReadingContent(messages: [(text: String, translatedText: String)], replies: [String]) -> GeneratedContent {
    GeneratedContent(properties: [
        "messages": messages.map { GeneratedContent(properties: ["text": $0.text, "translatedText": $0.translatedText]) },
        "replies": GeneratedContent(properties: ["texts": replies]),
    ])
}

/// 選べる読み取りの方法は、Vision で文字を読む方法と画像をモデルに渡す方法の 2 つで、保存と診断の記録に書く生の値がこの 2 つの文字列であること
/// (生の値を変えると、保存してある選択と診断の記録を読めなくなる)
@Test func chatReadingMethodsAreTextRecognitionAndImageInput() {
    #expect(ChatReadingMethod.allCases.map(\.rawValue) == ["textRecognition", "imageInput"])
}

/// 何も選んでいない時は Vision で文字を読む方法になること (方法を選べるようにする前の動きを変えないため)
@Test func selectedChatReadingMethodIsTextRecognitionWhenNothingIsSelected() throws {
    #expect(selectedChatReadingMethod(userDefaults: try makeEmptyUserDefaults(), hasDeveloperMenu: true) == .textRecognition)
}

/// 保存してある値が今の一覧に無い時は Vision で文字を読む方法になること
@Test func selectedChatReadingMethodIsTextRecognitionWhenSavedValueIsUnknown() throws {
    let userDefaults = try makeEmptyUserDefaults()
    userDefaults.set("unknownMethod", forKey: selectedChatReadingMethodUserDefaultsKey)
    #expect(selectedChatReadingMethod(userDefaults: userDefaults, hasDeveloperMenu: true) == .textRecognition)
}

/// 開発者メニューのあるビルドでは、保存した方法がそのまま選ばれていること
@Test(arguments: ChatReadingMethod.allCases) func selectedChatReadingMethodIsKeptAfterSaving(chatReadingMethod: ChatReadingMethod) throws {
    let userDefaults = try makeEmptyUserDefaults()
    save(selectedChatReadingMethod: chatReadingMethod, userDefaults: userDefaults)
    #expect(selectedChatReadingMethod(userDefaults: userDefaults, hasDeveloperMenu: true) == chatReadingMethod)
}

/// 開発者メニューの無いビルドでは、画像を渡す方法を保存してあっても Vision で文字を読む方法になること
/// (選び直す手段の無いビルドで、画面の画像をモデルに渡し続けないため)
@Test func selectedChatReadingMethodIsTextRecognitionWithoutDeveloperMenu() throws {
    let userDefaults = try makeEmptyUserDefaults()
    save(selectedChatReadingMethod: .imageInput, userDefaults: userDefaults)
    #expect(selectedChatReadingMethod(userDefaults: userDefaults, hasDeveloperMenu: false) == .textRecognition)
}

/// 端末の外へ送るモデルを選んでいる時に、画像を渡す方法へほかの方法から切り替える時だけ、画像を送ることの確認が要ること
@Test(arguments: ReplyModel.allCases) func imageSendingConfirmationIsNeededOnlyWhenSwitchingToImageInputWithOffDeviceModel(
    replyModel: ReplyModel
) {
    #expect(
        needsSendingConfirmation(selectingChatReadingMethod: .imageInput, currentChatReadingMethod: .textRecognition, replyModel: replyModel)
            == sendsMessagesOutsideDevice(replyModel: replyModel)
    )
    // 画像を渡す方法を選び直す操作は、送る内容を変えない
    #expect(!needsSendingConfirmation(selectingChatReadingMethod: .imageInput, currentChatReadingMethod: .imageInput, replyModel: replyModel))
    // Vision で読む方法を選ぶ操作は、画像を送るのをやめる
    #expect(
        !needsSendingConfirmation(selectingChatReadingMethod: .textRecognition, currentChatReadingMethod: .imageInput, replyModel: replyModel)
    )
    // Vision で読む方法を選び直す操作は、画像を送らない
    #expect(
        !needsSendingConfirmation(
            selectingChatReadingMethod: .textRecognition,
            currentChatReadingMethod: .textRecognition,
            replyModel: replyModel
        )
    )
}

/// 画像から読めるのは、モデルが今使え、かつ画像を受け付ける時だけで、どちらか一方が欠ければ読めないこと。
/// 判定には渡したモデルがそのまま渡ること
@Test(arguments: [(true, true, true), (true, false, false), (false, true, false), (false, false, false)])
func canReadImageNeedsBothAvailabilityAndImageAcceptance(isAvailable: Bool, acceptsImage: Bool, expected: Bool) {
    var checkedReplyModels: [ReplyModel] = []
    #expect(
        canReadImage(
            replyModel: .claude,
            canGenerateReplies: {
                checkedReplyModels.append($0)
                return isAvailable
            },
            acceptsImages: {
                checkedReplyModels.append($0)
                return acceptsImage
            }
        )
            == expected
    )
    #expect(checkedReplyModels.allSatisfy { $0 == .claude })
}

/// Vision で読む方法では、読んだ行を Vision の読み取りに渡し、画像を読み出さないこと
@Test func readChatWithTextRecognitionUsesLinesWithoutLoadingImage() async throws {
    var loadImageCallCount = 0
    var passedLines: [[RecognizedTextLine]] = []
    let lines = [RecognizedTextLine(text: "Hi", boundingBox: CGRect(x: 0.1, y: 0.5, width: 0.3, height: 0.05))]
    let reading = try await readChat(
        lines: lines,
        chatReadingMethod: .textRecognition,
        loadImage: {
            loadImageCallCount += 1
            return try makeImage()
        },
        readChatByTextRecognition: {
            passedLines.append($0)
            return ([TranslatedMessage(originalText: "Hi", translatedText: "文字: やあ")], [])
        },
        readChatFromImage: { _ in ([TranslatedMessage(originalText: "Hi", translatedText: "画像: やあ")], []) }
    )
    #expect(loadImageCallCount == 0)
    #expect(passedLines.map { $0.map(\.text) } == [["Hi"]])
    #expect(reading.messages.map(\.translatedText) == ["文字: やあ"])
}

/// 画像をモデルに渡す方法では、画像を 1 回読み出してその画像を画像の読み取りに渡し、Vision の読み取りは呼ばないこと
@Test func readChatWithImageInputLoadsImageAndPassesIt() async throws {
    let image = try makeImage()
    var passedImageWidths: [Int] = []
    var textRecognitionCallCount = 0
    let reading = try await readChat(
        lines: [],
        chatReadingMethod: .imageInput,
        loadImage: { image },
        readChatByTextRecognition: { _ in
            textRecognitionCallCount += 1
            return ([], [])
        },
        readChatFromImage: {
            passedImageWidths.append($0.width)
            return ([TranslatedMessage(originalText: "Hi", translatedText: "画像: やあ")], [])
        }
    )
    #expect(passedImageWidths == [image.width])
    #expect(textRecognitionCallCount == 0)
    #expect(reading.messages.map(\.translatedText) == ["画像: やあ"])
}

/// 画像をモデルに渡す方法で画像を読み出せない時は、その失敗を投げ、画像の読み取りを呼ばないこと
@Test func readChatWithImageInputThrowsWhenImageCannotBeLoaded() async throws {
    var imageReadingCallCount = 0
    await #expect(throws: ChatReadingError.imageUnavailable) {
        try await readChat(
            lines: [],
            chatReadingMethod: .imageInput,
            loadImage: { throw ChatReadingError.imageUnavailable },
            readChatByTextRecognition: { _ in ([], []) },
            readChatFromImage: { _ in
                imageReadingCallCount += 1
                return ([], [])
            }
        )
    }
    #expect(imageReadingCallCount == 0)
}

/// モデルが返した値から、発言ごとの原文と訳文を画面の順のまま、返信の文を並びのまま取り出すこと
@Test func imageChatReadingContentReadsMessagesAndReplies() throws {
    let content = try imageChatReadingContent(
        generatedContent: makeGeneratedChatReadingContent(
            messages: [("Are you free today?", "今日空いてる？"), ("Yes, after lunch", "うん、昼の後なら")],
            replies: ["Sure", "Maybe later"]
        )
    )
    #expect(content.messages.map(\.originalText) == ["Are you free today?", "Yes, after lunch"])
    #expect(content.messages.map(\.translatedText) == ["今日空いてる？", "うん、昼の後なら"])
    #expect(content.replyTexts == ["Sure", "Maybe later"])
}

/// 空 (空白だけを含む) の返信の文は取り除き、発言は残すこと
@Test func imageChatReadingContentDropsBlankReplies() throws {
    let content = try imageChatReadingContent(
        generatedContent: makeGeneratedChatReadingContent(messages: [("Hi", "やあ")], replies: ["", " \n", "Hello"])
    )
    #expect(content.messages.map(\.originalText) == ["Hi"])
    #expect(content.replyTexts == ["Hello"])
}

/// 発言が 1 つも無い値は noMessages にすること
@Test func imageChatReadingContentThrowsNoMessagesForEmptyMessages() {
    #expect(throws: ChatReadingError.noMessages) {
        try imageChatReadingContent(generatedContent: makeGeneratedChatReadingContent(messages: [], replies: ["Hello"]))
    }
}

/// 原文か訳文が空 (空白だけを含む) の発言がある値は unreadableModelOutput にすること。両方に文がある発言は通る (上のテスト)
@Test(arguments: [("", "やあ"), ("Hi", ""), ("  ", "やあ"), ("Hi", "\n")])
func imageChatReadingContentThrowsForBlankMessageText(text: String, translatedText: String) {
    #expect(throws: ChatReadingError.unreadableModelOutput) {
        try imageChatReadingContent(
            generatedContent: makeGeneratedChatReadingContent(messages: [("Hello", "こんにちは"), (text, translatedText)], replies: ["Hey"])
        )
    }
}

/// GeneratedChatReading の形でない値は unreadableModelOutput にすること
@Test func imageChatReadingContentThrowsForUnexpectedShape() {
    #expect(throws: ChatReadingError.unreadableModelOutput) {
        try imageChatReadingContent(generatedContent: GeneratedContent(properties: ["text": "Hello"]))
    }
}

/// モデルが画像から読めるなら、渡した画像とモデルでモデルを呼び、返信の文を訳した文を返信案の意味にすること
@Test func readChatFromImageReturnsMessagesAndReplySuggestions() async throws {
    var generatingReplyModels: [ReplyModel] = []
    var translatedTexts: [[String]] = []
    let reading = try await readChat(
        image: try makeImage(),
        replyModel: .claude,
        canReadImage: { _ in true },
        generateChatReading: { _, replyModel in
            generatingReplyModels.append(replyModel)
            return makeGeneratedChatReadingContent(messages: [("Are you free today?", "今日空いてる？")], replies: ["Sure", "Sorry"])
        },
        translateTexts: { texts in
            translatedTexts.append(texts)
            return texts.map { "訳: " + $0 }
        }
    )
    #expect(generatingReplyModels == [.claude])
    #expect(translatedTexts == [["Sure", "Sorry"]])
    #expect(reading.messages.map(\.translatedText) == ["今日空いてる？"])
    #expect(reading.replySuggestions.map(\.text) == ["Sure", "Sorry"])
    #expect(reading.replySuggestions.map(\.meaning) == ["訳: Sure", "訳: Sorry"])
    #expect(reading.replyTranslationError == nil)
}

/// モデルが画像から読めない時は、モデルを呼ばずに modelCannotReadImage にすること
@Test func readChatFromImageThrowsWhenModelCannotReadImage() async throws {
    var generationCallCount = 0
    var checkedReplyModels: [ReplyModel] = []
    await #expect(throws: ChatReadingError.modelCannotReadImage) {
        try await readChat(
            image: try makeImage(),
            replyModel: .openAI,
            canReadImage: {
                checkedReplyModels.append($0)
                return false
            },
            generateChatReading: { _, _ in
                generationCallCount += 1
                return makeGeneratedChatReadingContent(messages: [("Hi", "やあ")], replies: ["Hello"])
            },
            translateTexts: { $0 }
        )
    }
    #expect(checkedReplyModels == [.openAI])
    #expect(generationCallCount == 0)
}

/// モデルの呼び出しが失敗した時は、そのエラーを投げること
@Test func readChatFromImageThrowsGenerationError() async throws {
    await #expect(throws: CocoaError.self) {
        try await readChat(
            image: try makeImage(),
            replyModel: .onDevice,
            canReadImage: { _ in true },
            generateChatReading: { _, _ in throw CocoaError(.featureUnsupported) },
            translateTexts: { $0 }
        )
    }
}

/// 返信の文を訳せなかった時と、訳文の数が合わない時は、返信案を空にして翻訳だけを返し、訳せなかった理由を返すこと
/// (訳す処理が投げたエラー、数が合わない時は incompleteTranslation)
@Test(arguments: [true, false]) func readChatFromImageReturnsMessagesWithoutRepliesWhenReplyTranslationFails(throwsError: Bool) async throws {
    let reading = try await readChat(
        image: try makeImage(),
        replyModel: .onDevice,
        canReadImage: { _ in true },
        generateChatReading: { _, _ in makeGeneratedChatReadingContent(messages: [("Hi", "やあ")], replies: ["Hello", "Hey"]) },
        translateTexts: { texts in
            if throwsError {
                throw CocoaError(.featureUnsupported)
            }
            return Array(texts.dropLast())
        }
    )
    #expect(reading.messages.map(\.originalText) == ["Hi"])
    #expect(reading.replySuggestions.isEmpty)
    let replyTranslationError = try #require(reading.replyTranslationError)
    if throwsError {
        #expect((replyTranslationError as? CocoaError)?.code == .featureUnsupported)
    } else {
        #expect((replyTranslationError as? ChatReadingError) == .incompleteTranslation)
    }
}

/// 返信の文が無い時は、訳さずに返信案を空にして翻訳だけを返すこと
@Test func readChatFromImageDoesNotTranslateWhenNoReplies() async throws {
    var translationCallCount = 0
    let reading = try await readChat(
        image: try makeImage(),
        replyModel: .onDevice,
        canReadImage: { _ in true },
        generateChatReading: { _, _ in makeGeneratedChatReadingContent(messages: [("Hi", "やあ")], replies: []) },
        translateTexts: {
            translationCallCount += 1
            return $0
        }
    )
    #expect(translationCallCount == 0)
    #expect(reading.messages.map(\.translatedText) == ["やあ"])
    #expect(reading.replySuggestions.isEmpty)
    #expect(reading.replyTranslationError == nil)
}

/// 画像を渡したモデルへの指示の文は、訳す先の言語を英語の名前と識別子で名指しし、返信の文の書かせ方の文
/// (会話の文から返信案を作る時と同じ文) を含むこと
@Test func imageChatReadingInstructionsNameTargetLanguageAndIncludeReplyRules() {
    let instructions = imageChatReadingInstructions(targetLanguage: Locale.Language(identifier: "ja"), chatPartnerRelationship: nil, replyGuidance: nil)
    #expect(instructions.contains("Translate each message into Japanese (ja)."))
    #expect(instructions.contains(replySuggestionRules))
    #expect(replySuggestionRules.hasPrefix("The replies are suggestions on the person's keyboard"))
    #expect(replySuggestionRules.hasSuffix("so suggest replies that work without it."))
}

/// 相手との関係を選んだ時は、その関係の口調の文 (会話の文から返信案を作る時と同じ文) を指示の文の後ろに足し、未選択の時は足さないこと
@Test(arguments: ChatPartnerRelationship.allCases) func imageChatReadingInstructionsAppendToneForRelationship(
    chatPartnerRelationship: ChatPartnerRelationship
) throws {
    let language = Locale.Language(identifier: "ja")
    #expect(
        imageChatReadingInstructions(targetLanguage: language, chatPartnerRelationship: chatPartnerRelationship, replyGuidance: nil)
            == imageChatReadingInstructions(targetLanguage: language, chatPartnerRelationship: nil, replyGuidance: nil) + "\n"
            + (try #require(replyToneInstruction(chatPartnerRelationship: chatPartnerRelationship)))
    )
}

// LanguageModel プロトコルと Transcript の画像の部品は iOS 27 の SDK (Swift 6.4 以降) にしか無いため、コンパイラの版で分ける
// (理由は Poppo/ChatReading/ReplyGeneration.swift の同じ分け方のコメント)
/// 画像をモデルに渡す読み取りで、スクリーンショットと動画の場面の読み取りの処理 (makeReadChatContent) に渡した返信の指示が、モデルへ渡す指示の文に入ること
@Test func screenshotReadingFromImagePassesReplyGuidanceToModel() async throws {
    let userDefaults = try makeEmptyUserDefaults()
    save(selectedChatReadingMethod: .imageInput, userDefaults: userDefaults)
    save(selectedReplyModel: .claude, userDefaults: userDefaults)
    var passedInstructions: [String] = []

    #expect(
        try await makeReadChatContent(
            loadImage: { try makeImage() },
            userDefaults: userDefaults,
            canReadImage: { $0 == .claude },
            generateChatReading: { _, _, instructions in
                passedInstructions.append(instructions)
                // 返信の文は空にする: 返信の文があると、simulator で動かない Translation を呼ぶため
                return makeGeneratedChatReadingContent(messages: [("Hi", "やあ")], replies: [])
            }
        )([], Locale.Language(identifier: "ja"), .superiorOrClient, "Keep it short")
        .messages.map(\.translatedText) == ["やあ"]
    )
    #expect(passedInstructions.first?.contains("Note: Keep it short") == true)
    #expect(
        passedInstructions == [
            imageChatReadingInstructions(targetLanguage: Locale.Language(identifier: "ja"), chatPartnerRelationship: .superiorOrClient, replyGuidance: "Keep it short")
        ])
}

/// 本物の取り込みの状態 (makeOnDeviceScreenCaptureController) が持つ、画像をモデルに渡す読み取りの処理に渡した返信の指示が、モデルへ渡す指示の文に入ること
@Test func screenCaptureControllerPassesReplyGuidanceToImageModel() async throws {
    var passedInstructions: [String] = []
    #expect(
        try await makeOnDeviceScreenCaptureController(
            latestReadingFileURL: nil,
            keyboardCaptureStatusFileURL: nil,
            keyboardChatsFileURL: nil,
            keyboardScreensDirectoryURL: nil,
            captureScreensDirectoryURL: nil,
            diagnosticsFileURL: nil,
            readingHistoryDirectoryURL: nil,
            canReadImage: { $0 == .claude },
            generateChatReading: { _, _, instructions in
                passedInstructions.append(instructions)
                // 返信の文は空にする: 返信の文があると、simulator で動かない Translation を呼ぶため
                return makeGeneratedChatReadingContent(messages: [("Hi", "やあ")], replies: [])
            }
        )
        .readChatFromImage(try makeImage(), .claude, Locale.Language(identifier: "ja"), .superiorOrClient, "Keep it short")
        .messages.map(\.translatedText) == ["やあ"]
    )
    #expect(passedInstructions.first?.contains("Note: Keep it short") == true)
    #expect(
        passedInstructions == [
            imageChatReadingInstructions(targetLanguage: Locale.Language(identifier: "ja"), chatPartnerRelationship: .superiorOrClient, replyGuidance: "Keep it short")
        ])
}

#if compiler(>=6.4)
/// 偽物のモデルが受け取った会話の記録 (Transcript) を残しておく入れ物。偽物のモデルの実行側は要求のたびに作り直されるため、
/// モデルの設定に入れ物を持たせて、テストから読めるようにする
private nonisolated final class ReceivedTranscripts: @unchecked Sendable, Hashable {
    /// 受け取った会話の記録。受け取った順に並ぶ
    private(set) var transcripts: [Transcript] = []
    /// transcripts を書き換える時の鍵。実行側はテストと別の文脈で呼ばれるため
    private let lock = NSLock()

    /// transcript を受け取ったものとして transcripts の後ろに足す
    func append(transcript: Transcript) {
        lock.withLock { transcripts.append(transcript) }
    }

    /// 同じ入れ物かどうか (入れ物は中身ではなく、どのモデルに持たせたかで見分ける)
    static func == (lhs: ReceivedTranscripts, rhs: ReceivedTranscripts) -> Bool {
        lhs === rhs
    }

    /// 入れ物そのものから作るハッシュ値 (== と同じく中身を見ない)
    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}

/// 受け取った会話の記録を receivedTranscripts に残し、決まった発言と返信の文 (GeneratedChatReading の形の JSON) を返す偽物のモデル。
/// 提供元の API も端末内のモデルも呼ばない
private nonisolated struct FakeImageReadingLanguageModel: LanguageModel, Hashable {
    /// 受け取った会話の記録の入れ物
    let receivedTranscripts: ReceivedTranscripts

    /// このモデルでできること。画像を受け取り、出力の形の指定 (@Generable の型での生成) に従う
    var capabilities: LanguageModelCapabilities {
        LanguageModelCapabilities([.guidedGeneration, .vision])
    }

    /// 実行側を作る時に渡す設定。入れ物を実行側から読むため、自分自身を渡す
    var executorConfiguration: FakeImageReadingLanguageModel {
        self
    }

    /// 受け取った会話の記録を model の入れ物に残し、決まった値を返す実行側
    nonisolated struct Executor: LanguageModelExecutor {
        /// 実行側を作る。自動で作られる init は引数が無く、LanguageModelExecutor が求める init(configuration:) にならないため書く。
        /// 入れ物は respond の model から読むため、configuration は持たない
        init(configuration: FakeImageReadingLanguageModel) {}

        /// request の会話の記録を model の入れ物に残し、発言 1 つと返信の文 1 つの JSON を channel へ流す
        nonisolated(nonsending) func respond(
            to request: LanguageModelExecutorGenerationRequest,
            model: FakeImageReadingLanguageModel,
            streamingInto channel: LanguageModelExecutorGenerationChannel
        ) async throws {
            model.receivedTranscripts.append(transcript: request.transcript)
            // tokenCount は 0: 使ったトークンの数をこのテストは読まないため
            await channel.send(
                .response(
                    action: .appendText(
                        #"{"messages":[{"text":"Hi","translatedText":"やあ"}],"replies":{"texts":["Hello"]}}"#,
                        tokenCount: 0
                    )
                )
            )
        }
    }
}

/// 画面の画像は、モデルが受け取る会話の記録の prompt に、渡した画像そのものの Transcript.ImageAttachment として入り、
/// 指示の文は instructions に入ること (issue の「画像を Transcript.ImageAttachment で渡す」を確かめる)。
/// モデルが返した値は GeneratedChatReading の形のまま返ること
@Test func generateChatReadingPassesImageAsTranscriptImageAttachment() async throws {
    let receivedTranscripts = ReceivedTranscripts()
    let image = try makeImage()
    let content = try imageChatReadingContent(
        generatedContent: try await generateChatReading(
            image: image,
            model: FakeImageReadingLanguageModel(receivedTranscripts: receivedTranscripts),
            instructions: "Read the screenshot"
        )
    )
    #expect(content.messages.map(\.originalText) == ["Hi"])
    #expect(content.messages.map(\.translatedText) == ["やあ"])
    #expect(content.replyTexts == ["Hello"])

    let transcript = try #require(receivedTranscripts.transcripts.first)
    #expect(receivedTranscripts.transcripts.count == 1)
    let instructionTexts = transcript.compactMap { entry -> [Transcript.Segment]? in
        if case .instructions(let instructions) = entry { instructions.segments } else { nil }
    }
    .flatMap { $0 }
    .compactMap { segment -> String? in
        if case .text(let textSegment) = segment { textSegment.content } else { nil }
    }
    #expect(instructionTexts == ["Read the screenshot"])
    let imageAttachments = transcript.compactMap { entry -> [Transcript.Segment]? in
        if case .prompt(let prompt) = entry { prompt.segments } else { nil }
    }
    .flatMap { $0 }
    .compactMap { segment -> Transcript.ImageAttachment? in
        if case .attachment(let attachmentSegment) = segment, case .image(let imageAttachment) = attachmentSegment.content {
            imageAttachment
        } else {
            nil
        }
    }
    #expect(imageAttachments.count == 1)
    #expect(imageAttachments.first?.cgImage.width == image.width)
    #expect(imageAttachments.first?.cgImage.height == image.height)
}
#endif
