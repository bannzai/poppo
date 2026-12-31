import Foundation

/// 読み取った発言を書いた相手が、利用者にとってどういう相手か。返信案の口調を分けるためだけに使う (翻訳には使わない)。
/// 選べる関係の一覧は、この enum の case だけに置く。何も選んでいない状態は、この型の Optional の nil で表す。
/// 生の値は、アプリ全体で選んだ関係の保存 (selectedChatPartnerRelationshipUserDefaultsKey) とチャットの記録 (Chat) に書くため、変えない
nonisolated enum ChatPartnerRelationship: String, CaseIterable, Codable {
    /// 友人・家族
    case friendOrFamily
    /// 仕事の仲間
    case coworker
    /// 目上・取引先
    case superiorOrClient
    /// 初めての相手
    case stranger
}

/// アプリ全体で訳す先として選んだ言語 (Locale.Language の maximalIdentifier) を保存する、UserDefaults のキー。
/// チャットで言語を選んでいない時と、チャットが分からない読み取りで使う (readingTargetLanguage)
let selectedTargetLanguageUserDefaultsKey = "selectedTargetLanguage"

/// アプリ全体で選んだ相手との関係 (ChatPartnerRelationship の生の値) を保存する、UserDefaults のキー。
/// チャットが分からない読み取りでだけ使う (readingChatPartnerRelationship)
let selectedChatPartnerRelationshipUserDefaultsKey = "selectedChatPartnerRelationship"

/// キーボードに並ぶ画面の、訳文を重ねた画像を、利用者が画像をタップする前に作っておくか (Bool) を保存する、UserDefaults のキー。
/// 利用者が切り替えるまでは保存していない (prefetchesScreenTranslationOverlays(userDefaults:))
let prefetchesScreenTranslationOverlaysUserDefaultsKey = "prefetchesScreenTranslationOverlays"

/// 利用者が切り替えていない時に、訳文を重ねた画像を先に作っておくか。
/// true: owner が 2026-12-23 に決めた (タップした時の待ち時間を無くすのが既定。背面で先に訳されると困る利用者が、自分で止められるようにする)
let prefetchesScreenTranslationOverlaysByDefault = true

/// キーボードに並ぶ画面の、訳文を重ねた画像を、利用者が画像をタップする前に作っておくかを返す。userDefaults は選んだ値を保存してある場所。
/// 利用者が切り替えていない時は prefetchesScreenTranslationOverlaysByDefault
func prefetchesScreenTranslationOverlays(userDefaults: UserDefaults) -> Bool {
    userDefaults.object(forKey: prefetchesScreenTranslationOverlaysUserDefaultsKey) as? Bool ?? prefetchesScreenTranslationOverlaysByDefault
}

/// 訳す先の言語として選ばれているものを返す。userDefaults は選んだ言語を保存してある場所、
/// preferredLanguages は利用者が端末で選んだ言語の並び (Locale.preferredLanguages)
func selectedTargetLanguage(userDefaults: UserDefaults, preferredLanguages: [String]) -> Locale.Language {
    targetLanguage(
        savedIdentifier: userDefaults.string(forKey: selectedTargetLanguageUserDefaultsKey),
        preferredLanguages: preferredLanguages
    )
}

/// 保存してある訳す先の言語の識別子 (savedIdentifier。nil か空文字は未選択) から、訳す先の言語を返す。
/// preferredLanguages は利用者が端末で選んだ言語の並び
func targetLanguage(savedIdentifier: String?, preferredLanguages: [String]) -> Locale.Language {
    // 何も選んでいない時 (保存した値が無い・空文字) は端末の言語: 訳す先を選べるようにする前の動き (端末の言語へ訳す) を変えないため
    savedIdentifier.flatMap { $0.isEmpty ? nil : Locale.Language(identifier: $0) }
        ?? userLanguage(preferredLanguages: preferredLanguages)
}

/// 相手との関係として選ばれているものを返す。userDefaults は選んだ関係を保存してある場所。
/// 何も選んでいない時と、保存してある値が今の一覧に無い時は nil (未選択) を返す
func selectedChatPartnerRelationship(userDefaults: UserDefaults) -> ChatPartnerRelationship? {
    userDefaults.string(forKey: selectedChatPartnerRelationshipUserDefaultsKey).flatMap { ChatPartnerRelationship(rawValue: $0) }
}

/// 発言 (messages) の訳文と返信案を、訳す先の言語 (targetLanguage) で generate に作らせて返す。
/// generate は、発言を受け取って訳文と返信案を返す処理 (本物は generateTranslationsAndReplies(messages:targetLanguage:replyModel:chatPartnerRelationship:replyGuidance:apiKeyKeychainService:))。
/// 訳す文が無い (どの発言も訳す先の言語で書かれている)・原文の言語を判定できない時は、generate を呼ばずに
/// ChatReadingError.untranslatableLanguage を投げる (Translation で訳す時 (translateForeignTexts) と同じ時に訳さず、
/// 取り込みの間に利用者の言語のチャットを読むたびにモデルを呼ばないため)
func generateTranslationsAndRepliesIfTranslatable(
    messages: [ExtractedMessage],
    targetLanguage: Locale.Language,
    generate: (_ messages: [ExtractedMessage]) async throws -> (translatedTexts: [String], replySuggestions: [ReplySuggestion])
) async throws -> (translatedTexts: [String], replySuggestions: [ReplySuggestion]) {
    guard
        detectSourceLanguage(
            texts: messages.map(\.text).filter { !isWritten(text: $0, language: targetLanguage) },
            targetLanguage: targetLanguage
        ) != nil
    else {
        throw ChatReadingError.untranslatableLanguage
    }
    return try await generate(messages)
}

/// replyModel のモデルで、targetLanguage への訳文と、chatPartnerRelationship (nil は未選択) に合う口調で、replyGuidance (利用者がチャットに書いた返信の指示。nil は書いていない) に従う返信案を、1 回の呼び出しで作る。
/// apiKeyKeychainService は、API キーが要るモデルのキーを保存してある Keychain の service。
/// 訳せない時は generateTranslationsAndRepliesIfTranslatable(messages:targetLanguage:generate:) と同じくモデルを呼ばずにエラーを投げる
func generateTranslationsAndRepliesIfTranslatable(
    messages: [ExtractedMessage],
    targetLanguage: Locale.Language,
    chatPartnerRelationship: ChatPartnerRelationship?,
    replyGuidance: String?,
    replyModel: ReplyModel,
    // replyModelAPIKeyKeychainService: 開発者メニューで入力したキーの保存先。テストだけが、ほかの保存先を渡す
    apiKeyKeychainService: String = replyModelAPIKeyKeychainService
) async throws -> (translatedTexts: [String], replySuggestions: [ReplySuggestion]) {
    try await generateTranslationsAndRepliesIfTranslatable(
        messages: messages,
        targetLanguage: targetLanguage,
        generate: {
            try await generateTranslationsAndReplies(
                messages: $0,
                targetLanguage: targetLanguage,
                replyModel: replyModel,
                chatPartnerRelationship: chatPartnerRelationship,
                replyGuidance: replyGuidance,
                apiKeyKeychainService: apiKeyKeychainService
            )
        }
    )
}
