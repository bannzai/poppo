import CoreGraphics
import Foundation
import FoundationModels

/// 画面の画像から発言・訳文・返信案を作る方法。選べる方法の一覧は、この enum の case だけに置く。
/// 生の値は、選んだ方法の保存 (selectedChatReadingMethodUserDefaultsKey) と診断の記録に書くため、変えない
nonisolated enum ChatReadingMethod: String, CaseIterable, Codable {
    /// Vision で画像の文字を行ごとに読み、行の位置で発言を抜き出し (extractMessages(lines:))、翻訳を作る方法 (TranslationMethod) で訳文と返信案を作る
    /// (Translation で訳して返信案を作るモデルで返信の文を作るか、返信案を作るモデルで訳文と返信案を 1 回で作る)
    case textRecognition
    /// 画面の画像を、返信案を作るモデル (ReplyModel) に直接渡し、発言・訳文・返信の文をまとめて作らせる。開発者メニューのあるビルドでだけ選べる
    case imageInput
}

/// 選んだ読み取りの方法 (ChatReadingMethod の生の値) を保存する、UserDefaults のキー
let selectedChatReadingMethodUserDefaultsKey = "selectedChatReadingMethod"

/// 読み取りの方法として選ばれているものを返す。userDefaults は選んだ方法を保存してある場所
func selectedChatReadingMethod(userDefaults: UserDefaults) -> ChatReadingMethod {
    selectedChatReadingMethod(userDefaults: userDefaults, hasDeveloperMenu: hasDeveloperMenu)
}

/// 読み取りの方法として選ばれているものを返す。userDefaults は選んだ方法を保存してある場所。
/// hasDeveloperMenu が false の時 (開発者メニューの無いビルド) は、保存してある値を見ずに textRecognition を返す
/// (開発者メニューのあるビルドで画像を渡す方法を選んだ端末に、開発者メニューの無いビルドを上書きで入れた時に、選び直す手段が無いまま画像を渡し続けないようにする)
func selectedChatReadingMethod(userDefaults: UserDefaults, hasDeveloperMenu: Bool) -> ChatReadingMethod {
    guard hasDeveloperMenu else {
        return .textRecognition
    }
    // 何も選んでいない時と、保存してある値が今の一覧に無い時は textRecognition: 方法を選べるようにする前の動き (Vision で文字を読む) を変えないため
    return userDefaults.string(forKey: selectedChatReadingMethodUserDefaultsKey).flatMap { ChatReadingMethod(rawValue: $0) } ?? .textRecognition
}

/// 読み取りの方法として selectedChatReadingMethod を選んだことを、userDefaults に保存する。前に選んだ方法は上書きされる
func save(selectedChatReadingMethod: ChatReadingMethod, userDefaults: UserDefaults) {
    userDefaults.set(selectedChatReadingMethod.rawValue, forKey: selectedChatReadingMethodUserDefaultsKey)
}

/// 開発者メニューで読み取りの方法として selectingChatReadingMethod を選ぶ操作の前に、画面の画像を端末の外へ送ることの確認が要るかを返す。
/// currentChatReadingMethod は今選ばれている方法、replyModel は今選ばれている返信案を作るモデル。
/// 要るのは、端末の外へ送るモデル (sendsMessagesOutsideDevice(replyModel:)) を選んでいる時に、画像を渡す方法へほかの方法から切り替える時だけ
/// (画像を渡す方法を選び直す操作は送る内容を変えず、Vision で読む方法を選ぶ操作は画像を送るのをやめるため)
func needsSendingConfirmation(
    selectingChatReadingMethod: ChatReadingMethod,
    currentChatReadingMethod: ChatReadingMethod,
    replyModel: ReplyModel
) -> Bool {
    selectingChatReadingMethod == .imageInput && currentChatReadingMethod != .imageInput && sendsMessagesOutsideDevice(replyModel: replyModel)
}

/// 画面の画像を渡したモデルに書かせる、発言・訳文・返信の文の組。モデルの出力をこの形に絞るために使う
@Generable
nonisolated struct GeneratedChatReading {
    /// 画面に見えている発言。画面の上から下の順
    @Guide(
        description:
            "Every chat message visible in the screenshot, from top to bottom. Leave out names, times, dates, read receipts, reply counts, buttons, the input field and other app text"
    )
    var messages: [GeneratedChatMessage]
    /// 返信の文。会話の文から作る時と同じ形 (GeneratedReplyTexts) にして、数と書かせ方をそろえる
    var replies: GeneratedReplyTexts
}

/// 画面の画像を渡したモデルが書く、1 つの発言の原文と訳文
@Generable
nonisolated struct GeneratedChatMessage {
    /// 画面に見えている発言の文
    @Guide(description: "The message text exactly as shown in the screenshot")
    var text: String
    /// 発言を、指示の文で示した言語へ訳した文
    @Guide(description: "The message translated into the target language")
    var translatedText: String
}

/// 画面の画像を渡したモデルが返した値 (generatedContent) から、発言ごとの原文と訳文と、返信の文を取り出して返す。
/// GeneratedChatReading の形でない値と、原文か訳文が空 (空白だけを含む) の発言がある値は ChatReadingError.unreadableModelOutput を、
/// 発言が 1 つも無い値は ChatReadingError.noMessages を投げる。空の返信の文は取り除く (返信案だけが作れなかった時に、できている翻訳まで失わないため)
func imageChatReadingContent(generatedContent: GeneratedContent) throws -> (messages: [TranslatedMessage], replyTexts: [String]) {
    guard let generatedChatReading = try? GeneratedChatReading(generatedContent) else {
        throw ChatReadingError.unreadableModelOutput
    }
    guard !generatedChatReading.messages.isEmpty else {
        throw ChatReadingError.noMessages
    }
    guard
        generatedChatReading.messages.allSatisfy({
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !$0.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })
    else {
        throw ChatReadingError.unreadableModelOutput
    }
    return (
        generatedChatReading.messages.map { TranslatedMessage(originalText: $0.text, translatedText: $0.translatedText) },
        generatedChatReading.replies.texts.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    )
}

/// 画面の画像 (image) を replyModel のモデルに直接渡し、写っている発言ごとの原文と訳文と、返信案を作る。
/// canReadImage に replyModel を渡して false が返った時は、モデルを呼ばずに ChatReadingError.modelCannotReadImage を投げる
/// (Vision で読む方法へ切り替えると、どちらの方法の結果かが分からなくなるため)。
/// generateChatReading は画像とモデルを受け取ってモデルが返した値を返す処理 (本物は generateChatReadingForSelectedChoices(image:replyModel:))、
/// translateTexts は返信の文を訳す処理。返信案の意味は、モデルに書かせず返信の文そのものを訳して作る
/// (送る前に確かめる文が、送る文の訳であるようにするため。readChat(lines:...) と同じ)。返信の文を訳せなかった時は、返信案を空にして翻訳だけを返し、
/// 訳せなかった理由を replyTranslationError に入れる (訳す処理が投げたエラー。訳文の数が返信の文と合わない時は ChatReadingError.incompleteTranslation)。
/// 返信案を作れた時と、モデルが返信の文を返さなかった時の replyTranslationError は nil。
/// モデルが返した値から発言を取り出せない時は imageChatReadingContent(generatedContent:) と同じエラーを、ほかは引数の処理が投げたエラーを投げる
func readChat(
    image: CGImage,
    replyModel: ReplyModel,
    canReadImage: @MainActor (ReplyModel) -> Bool,
    generateChatReading: @MainActor (CGImage, ReplyModel) async throws -> GeneratedContent,
    translateTexts: @MainActor ([String]) async throws -> [String]
) async throws -> (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion], replyTranslationError: (any Error)?) {
    guard canReadImage(replyModel) else {
        throw ChatReadingError.modelCannotReadImage
    }
    let content = try imageChatReadingContent(generatedContent: try await generateChatReading(image, replyModel))
    guard !content.replyTexts.isEmpty else {
        return (content.messages, [], nil)
    }
    do {
        let replyMeanings = try await translateTexts(content.replyTexts)
        guard replyMeanings.count == content.replyTexts.count else {
            return (content.messages, [], ChatReadingError.incompleteTranslation)
        }
        return (content.messages, zip(content.replyTexts, replyMeanings).map { ReplySuggestion(text: $0, meaning: $1) }, nil)
    } catch {
        return (content.messages, [], error)
    }
}

/// 画面の画像を渡したモデルへの指示の文。targetLanguage は訳す先の言語、chatPartnerRelationship は利用者が選んだ相手との関係 (nil は未選択)。
/// 返信の文の書かせ方 (replySuggestionRules) と口調 (replyToneInstruction) は、会話の文から返信案を作る時と同じ文を使う
func imageChatReadingInstructions(targetLanguage: Locale.Language, chatPartnerRelationship: ChatPartnerRelationship?) -> String {
    [
        """
        You read a screenshot of a chat app for a person. \
        List every chat message visible in the screenshot, from top to bottom. \
        Translate each message into \(englishLanguageName(language: targetLanguage)) (\(targetLanguage.minimalIdentifier)). \
        Then write replies that the person could send next in response to the latest messages written by other people. \
        In chat bubbles, the messages on the right were written by the person. \
        Write every reply in the same language as the other people's messages.
        """,
        replySuggestionRules,
    ].joined(separator: " ")
        // 関係が未選択の時は何も足さない: 口調を指定する前の指示の文 (replyInstructions(chatPartnerRelationship:) の未選択の時) と同じにするため
        + (replyToneInstruction(chatPartnerRelationship: chatPartnerRelationship).map { "\n" + $0 } ?? "")
}

/// language の言語の英語の名前を返す (指示の文はほかの文と同じく英語で書くため)
func englishLanguageName(language: Locale.Language) -> String {
    // 名前を引けない言語は識別子をそのまま返す: BCP 47 の識別子はモデルも読めるため
    Locale(identifier: "en").localizedString(forIdentifier: language.minimalIdentifier) ?? language.minimalIdentifier
}

/// 画面の画像 (image) を replyModel のモデルに渡して、モデルが返した値を返す処理 (generate) を、訳す先の言語と相手との関係として
/// 選ばれているもの (selectedTargetLanguage(userDefaults:preferredLanguages:)・selectedChatPartnerRelationship(userDefaults:)) で呼ぶ。
/// preferredLanguages は利用者が端末で選んだ言語の並び
func generateChatReadingForSelectedChoices(
    image: CGImage,
    userDefaults: UserDefaults,
    preferredLanguages: [String],
    generate: (_ image: CGImage, _ targetLanguage: Locale.Language, _ chatPartnerRelationship: ChatPartnerRelationship?) async throws ->
        GeneratedContent
) async throws -> GeneratedContent {
    try await generate(
        image,
        selectedTargetLanguage(userDefaults: userDefaults, preferredLanguages: preferredLanguages),
        selectedChatPartnerRelationship(userDefaults: userDefaults)
    )
}

/// 画面の画像 (image) を replyModel のモデルに渡し、アプリに保存してある訳す先の言語と相手との関係で、発言・訳文・返信の文を作らせて返す。
/// 端末の外へ送るモデル (sendsMessagesOutsideDevice(replyModel:) が true) では、画面の画像がそのモデルの提供元のサーバーへ送られる
func generateChatReadingForSelectedChoices(image: CGImage, replyModel: ReplyModel) async throws -> GeneratedContent {
    try await generateChatReadingForSelectedChoices(
        image: image,
        userDefaults: .standard,
        preferredLanguages: Locale.preferredLanguages,
        generate: {
            try await generateChatReading(
                image: $0,
                replyModel: replyModel,
                targetLanguage: $1,
                chatPartnerRelationship: $2,
                apiKeyKeychainService: replyModelAPIKeyKeychainService
            )
        }
    )
}

/// 画面の画像 (image) を、replyModel のモデルに直接渡して、アプリに保存してある選択 (訳す先の言語・相手との関係・返信案を作るモデル) で、
/// 発言ごとの原文と訳文と、返信案を作る。readChat(image:...) と同じエラーを投げる
func readChatWithSelectedChoices(image: CGImage, replyModel: ReplyModel) async throws -> (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion], replyTranslationError: (any Error)?) {
    try await readChat(
        image: image,
        replyModel: replyModel,
        canReadImage: { canReadImage(replyModel: $0) },
        generateChatReading: { try await generateChatReadingForSelectedChoices(image: $0, replyModel: $1) },
        translateTexts: { try await translateIntoSelectedLanguageOnDevice(texts: $0) }
    )
}

/// replyModel のモデルで、今画面の画像から読み取れるか (モデルが今使え、画像を受け付けるか) を返す
func canReadImage(replyModel: ReplyModel) -> Bool {
    canReadImage(
        replyModel: replyModel,
        canGenerateReplies: { canGenerateReplies(replyModel: $0) },
        acceptsImages: { acceptsImages(replyModel: $0) }
    )
}

/// replyModel のモデルで、今画面の画像から読み取れるかを返す。canGenerateReplies (モデルが今使えるか) と
/// acceptsImages (モデルが画像を受け付けるか) の両方が true の時だけ true
func canReadImage(
    replyModel: ReplyModel,
    canGenerateReplies: (ReplyModel) -> Bool,
    acceptsImages: (ReplyModel) -> Bool
) -> Bool {
    canGenerateReplies(replyModel) && acceptsImages(replyModel)
}

/// replyModel のモデルが、画像を受け付けるかを返す (モデルが今使えるかは見ない。canGenerateReplies(replyModel:) が見る)
func acceptsImages(replyModel: ReplyModel) -> Bool {
    acceptsImages(replyModel: replyModel, apiKeyKeychainService: replyModelAPIKeyKeychainService)
}

// LanguageModel プロトコル・LanguageModelCapabilities・Attachment は iOS 27 の SDK (Xcode 27。Swift 6.4 以降) にしか無いため、コンパイラの版で分ける
// (理由は ReplyGeneration.swift の同じ分け方のコメント)
#if compiler(>=6.4)
/// replyModel のモデルが、画像を受け付けるかを返す。受け付けるかは、Foundation Models のモデルが宣言する能力 (capabilities) の vision で決める
/// (端末内のモデルと Private Cloud Compute は、端末とモデルの版によって変わり得るため、実行時に聞く)。
/// apiKeyKeychainService は、API キーが要るモデルのキーを保存してある Keychain の service (モデルを作るためだけに使い、キーは読まない)
func acceptsImages(replyModel: ReplyModel, apiKeyKeychainService: String) -> Bool {
    languageModel(replyModel: replyModel, apiKeyKeychainService: apiKeyKeychainService).capabilities.contains(.vision)
}

/// 画面の画像 (image) を replyModel のモデルに渡し、targetLanguage へ訳した発言と、chatPartnerRelationship (相手との関係。nil は未選択) に合う口調の
/// 返信の文を GeneratedChatReading の形で作らせ、モデルが返した値を返す。モデルが使えない時・画像を受け付けない時は失敗するため、
/// 呼ぶ前に canReadImage(replyModel:) を確かめる。apiKeyKeychainService は、API キーが要るモデルのキーを保存してある Keychain の service。
/// 端末の外へ送るモデルでは、画面の画像と指示の文がそのモデルの提供元のサーバーへ送られる
func generateChatReading(
    image: CGImage,
    replyModel: ReplyModel,
    targetLanguage: Locale.Language,
    chatPartnerRelationship: ChatPartnerRelationship?,
    apiKeyKeychainService: String
) async throws -> GeneratedContent {
    try await generateChatReading(
        image: image,
        model: languageModel(replyModel: replyModel, apiKeyKeychainService: apiKeyKeychainService),
        instructions: imageChatReadingInstructions(targetLanguage: targetLanguage, chatPartnerRelationship: chatPartnerRelationship)
    )
}

/// 画面の画像 (image) と指示の文 (instructions) を model に渡し、GeneratedChatReading の形で作らせた値を返す。
/// 画像は Attachment(image) で prompt に置く。Transcript.ImageAttachment は PromptRepresentable でなく prompt に直接置けないため、
/// prompt に置く入口の Attachment を使う。model が受け取る会話の記録 (Transcript) では、画像は
/// .attachment の segment の Transcript.ImageAttachment になる (PoppoTests/ImageChatReadingTests.swift の
/// generateChatReadingPassesImageAsTranscriptImageAttachment が確かめる)
func generateChatReading(image: CGImage, model: some LanguageModel, instructions: String) async throws -> GeneratedContent {
    try await LanguageModelSession(model: model, instructions: instructions)
        .respond(schema: GeneratedChatReading.generationSchema) {
            "Read the chat in this screenshot."
            Attachment(image)
        }
        .content
}
#else
/// replyModel のモデルが、画像を受け付けるかを返す。
/// この SDK には画像を渡す型 (Attachment) が無いため、どのモデルも受け付けないと答える
func acceptsImages(replyModel: ReplyModel, apiKeyKeychainService: String) -> Bool {
    false
}

/// 画面の画像をモデルに渡して発言・訳文・返信の文を作らせる。
/// この SDK には画像を渡す型 (Attachment) が無いため、どのモデルでも ReplyModelNotInSDKError を投げる
func generateChatReading(
    image: CGImage,
    replyModel: ReplyModel,
    targetLanguage: Locale.Language,
    chatPartnerRelationship: ChatPartnerRelationship?,
    apiKeyKeychainService: String
) async throws -> GeneratedContent {
    throw ReplyModelNotInSDKError()
}
#endif
