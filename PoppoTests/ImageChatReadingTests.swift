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

/// 返信の文を訳せなかった時と、訳文の数が合わない時は、返信案を空にして翻訳だけを返すこと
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
}

/// モデルに渡す処理には、保存してある訳す先の言語と相手との関係が渡ること
@Test func generateChatReadingForSelectedChoicesPassesSavedLanguageAndRelationship() async throws {
    let userDefaults = try makeEmptyUserDefaults()
    userDefaults.set("es", forKey: selectedTargetLanguageUserDefaultsKey)
    userDefaults.set(ChatPartnerRelationship.coworker.rawValue, forKey: selectedChatPartnerRelationshipUserDefaultsKey)
    var passedTargetLanguages: [Locale.Language] = []
    var passedRelationships: [ChatPartnerRelationship?] = []
    _ = try await generateChatReadingForSelectedChoices(
        image: try makeImage(),
        userDefaults: userDefaults,
        preferredLanguages: ["ja-JP"],
        generate: { _, targetLanguage, chatPartnerRelationship in
            passedTargetLanguages.append(targetLanguage)
            passedRelationships.append(chatPartnerRelationship)
            return makeGeneratedChatReadingContent(messages: [], replies: [])
        }
    )
    #expect(passedTargetLanguages.map(\.minimalIdentifier) == ["es"])
    #expect(passedRelationships == [.coworker])
}

/// 何も選んでいない時は、端末の言語と未選択 (nil) の関係が渡ること
@Test func generateChatReadingForSelectedChoicesPassesDeviceLanguageWhenNothingIsSelected() async throws {
    var passedTargetLanguages: [Locale.Language] = []
    var passedRelationships: [ChatPartnerRelationship?] = []
    _ = try await generateChatReadingForSelectedChoices(
        image: try makeImage(),
        userDefaults: try makeEmptyUserDefaults(),
        preferredLanguages: ["ja-JP"],
        generate: { _, targetLanguage, chatPartnerRelationship in
            passedTargetLanguages.append(targetLanguage)
            passedRelationships.append(chatPartnerRelationship)
            return makeGeneratedChatReadingContent(messages: [], replies: [])
        }
    )
    #expect(passedTargetLanguages.map(\.minimalIdentifier) == ["ja"])
    #expect(passedRelationships == [nil])
}

/// 画像を渡したモデルへの指示の文は、訳す先の言語を英語の名前と識別子で名指しし、返信の文の書かせ方の文
/// (会話の文から返信案を作る時と同じ文) を含むこと
@Test func imageChatReadingInstructionsNameTargetLanguageAndIncludeReplyRules() {
    let instructions = imageChatReadingInstructions(targetLanguage: Locale.Language(identifier: "ja"), chatPartnerRelationship: nil)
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
        imageChatReadingInstructions(targetLanguage: language, chatPartnerRelationship: chatPartnerRelationship)
            == imageChatReadingInstructions(targetLanguage: language, chatPartnerRelationship: nil) + "\n"
            + (try #require(replyToneInstruction(chatPartnerRelationship: chatPartnerRelationship)))
    )
}
