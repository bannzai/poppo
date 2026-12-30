import Foundation
import Testing

@testable import Poppo

/// テストごとに別の UserDefaults の suite の名前を作って返す。アプリの UserDefaults (standard) と、ほかのテストの値を混ぜないため
private func makeSuiteName() -> String {
    "ReadingPreferencesTests-\(UUID().uuidString)"
}

/// 訳す先の言語を選んだ時に読み取りの画面 (@AppStorage) が書くのと同じ形 (maximalIdentifier の文字列) で、userDefaults に保存する
private func save(selectedTargetLanguage: Locale.Language, userDefaults: UserDefaults) {
    userDefaults.set(selectedTargetLanguage.maximalIdentifier, forKey: selectedTargetLanguageUserDefaultsKey)
}

/// 相手との関係を選んだ時に読み取りの画面 (@AppStorage) が書くのと同じ形 (生の値の文字列。nil は消す) で、userDefaults に保存する
private func save(selectedChatPartnerRelationship: ChatPartnerRelationship?, userDefaults: UserDefaults) {
    userDefaults.set(selectedChatPartnerRelationship?.rawValue, forKey: selectedChatPartnerRelationshipUserDefaultsKey)
}

/// 訳す先の言語を選んでいない時は、端末の言語 (利用者が端末で選んだ言語の並びの先頭) が選ばれていること (選べるようにする前の動きを変えない)
@Test func selectedTargetLanguageIsPreferredLanguageWhenNothingIsSelected() throws {
    let suiteName = makeSuiteName()

    #expect(
        selectedTargetLanguage(userDefaults: try #require(UserDefaults(suiteName: suiteName)), preferredLanguages: ["ko-KR", "en-US"])
            .languageCode == Locale.LanguageCode("ko")
    )
    try #require(UserDefaults(suiteName: suiteName)).removePersistentDomain(forName: suiteName)
}

/// 選んだ言語は、同じ保存先を読み直しても (アプリを開き直した後も) 選ばれたままで、端末の言語より優先されること。
/// 選び直すと、後から選んだ言語だけが選ばれていること
@Test func selectedTargetLanguageIsKeptAfterSavingAndReplacedBySavingAgain() throws {
    let suiteName = makeSuiteName()
    save(selectedTargetLanguage: Locale.Language(identifier: "es"), userDefaults: try #require(UserDefaults(suiteName: suiteName)))

    #expect(
        selectedTargetLanguage(userDefaults: try #require(UserDefaults(suiteName: suiteName)), preferredLanguages: ["ja-JP"])
            .languageCode == Locale.LanguageCode("es")
    )

    save(selectedTargetLanguage: Locale.Language(identifier: "zh-Hant"), userDefaults: try #require(UserDefaults(suiteName: suiteName)))

    #expect(
        selectedTargetLanguage(userDefaults: try #require(UserDefaults(suiteName: suiteName)), preferredLanguages: ["ja-JP"])
            .maximalIdentifier == Locale.Language(identifier: "zh-Hant").maximalIdentifier
    )
    try #require(UserDefaults(suiteName: suiteName)).removePersistentDomain(forName: suiteName)
}

/// 保存した値が無い (nil) 時と空文字の時は、端末の言語 (利用者が端末で選んだ言語の並びの先頭) になること。
/// 読み取りの画面は保存した値 (@AppStorage の既定は空文字) をこの関数で言語に直すため、開いただけでは端末の言語に従う
@Test(arguments: [String?.none, ""])
func targetLanguageIsPreferredLanguageWhenNothingIsSaved(savedIdentifier: String?) {
    #expect(targetLanguage(savedIdentifier: savedIdentifier, preferredLanguages: ["ko-KR"]).languageCode == Locale.LanguageCode("ko"))
}

/// 保存した値がある時は、端末の言語にかかわらず保存した言語になること
@Test func targetLanguageIsSavedLanguageWhenSaved() {
    #expect(
        targetLanguage(savedIdentifier: Locale.Language(identifier: "fr").maximalIdentifier, preferredLanguages: ["ko-KR"])
            .languageCode == Locale.LanguageCode("fr")
    )
}

/// 保存してある訳す先の言語が空文字の時は、何も選んでいない時と同じく端末の言語になること
@Test func selectedTargetLanguageIsPreferredLanguageWhenSavedValueIsEmpty() throws {
    let suiteName = makeSuiteName()
    let userDefaults = try #require(UserDefaults(suiteName: suiteName))
    userDefaults.set("", forKey: selectedTargetLanguageUserDefaultsKey)

    #expect(selectedTargetLanguage(userDefaults: userDefaults, preferredLanguages: ["ko-KR"]).languageCode == Locale.LanguageCode("ko"))
    userDefaults.removePersistentDomain(forName: suiteName)
}

/// 読み取りのタスクの id は、アプリ全体の言語だけ・関係だけ・読み直しを頼んだ回数だけが変わった時のどれでも変わり、
/// どれも変わらなければ同じであること (id が変わった時だけ読み直すため)
@Test func chatReadingTaskIDChangesWhenAnyOfLanguageRelationshipOrReadRequestChanges() {
    let base = chatReadingTaskID(
        chatTitleReadFromScreen: nil, chats: [], appTargetLanguage: Locale.Language(identifier: "ja"), appChatPartnerRelationship: nil, readRequestCount: 0
    )

    #expect(
        chatReadingTaskID(
            chatTitleReadFromScreen: nil, chats: [], appTargetLanguage: Locale.Language(identifier: "ja"), appChatPartnerRelationship: nil, readRequestCount: 0
        ) == base
    )
    #expect(
        chatReadingTaskID(
            chatTitleReadFromScreen: nil, chats: [], appTargetLanguage: Locale.Language(identifier: "en"), appChatPartnerRelationship: nil, readRequestCount: 0
        ) != base
    )
    #expect(
        chatReadingTaskID(
            chatTitleReadFromScreen: nil, chats: [], appTargetLanguage: Locale.Language(identifier: "ja"), appChatPartnerRelationship: .coworker, readRequestCount: 0
        ) != base
    )
    #expect(
        chatReadingTaskID(
            chatTitleReadFromScreen: nil, chats: [], appTargetLanguage: Locale.Language(identifier: "ja"), appChatPartnerRelationship: nil, readRequestCount: 1
        ) != base
    )
}

/// 読み取りの画面で、文字を読む前 (チャットが分からない) と、文字を読んでチャットが分かった後の読み取りのタスクの id を比べ、
/// チャットで選んである言語か関係がアプリ全体の選択と違う時だけ id が変わること (変わった時は、読み取りを止めてそのチャットの選択で読み直す。
/// 変わらない時は止めずに読み進める。読み進めないと画面が読み取り中のまま止まる)。
/// 初めて読んだチャット (チャットがまだ無い) は関係を未選択にするため、アプリ全体で関係を選んでいると id が変わること
@Test func chatReadingTaskIDChangesAfterRecognizingOnlyWhenChatChoicesDiffer() {
    let appTargetLanguage = Locale.Language(identifier: "ja")
    let beforeRecognizing = chatReadingTaskID(
        chatTitleReadFromScreen: nil, chats: [], appTargetLanguage: appTargetLanguage, appChatPartnerRelationship: nil, readRequestCount: 0
    )

    #expect(
        chatReadingTaskID(
            chatTitleReadFromScreen: "Harbor Books",
            chats: [Chat(id: UUID(), title: "Harbor Books", titleReadFromScreen: "Harbor Books", sectionID: nil)],
            appTargetLanguage: appTargetLanguage,
            appChatPartnerRelationship: nil,
            readRequestCount: 0
        ) == beforeRecognizing
    )
    #expect(
        chatReadingTaskID(
            chatTitleReadFromScreen: "Harbor Books",
            chats: [Chat(id: UUID(), title: "Harbor Books", titleReadFromScreen: "Harbor Books", sectionID: nil, chatPartnerRelationship: .coworker)],
            appTargetLanguage: appTargetLanguage,
            appChatPartnerRelationship: nil,
            readRequestCount: 0
        ) != beforeRecognizing
    )
    #expect(
        chatReadingTaskID(
            chatTitleReadFromScreen: "Harbor Books",
            chats: [Chat(id: UUID(), title: "Harbor Books", titleReadFromScreen: "Harbor Books", sectionID: nil, targetLanguageIdentifier: "es")],
            appTargetLanguage: appTargetLanguage,
            appChatPartnerRelationship: nil,
            readRequestCount: 0
        ) != beforeRecognizing
    )
    #expect(
        chatReadingTaskID(
            chatTitleReadFromScreen: "Harbor Books", chats: [], appTargetLanguage: appTargetLanguage, appChatPartnerRelationship: .coworker, readRequestCount: 0
        )
            != chatReadingTaskID(
                chatTitleReadFromScreen: nil, chats: [], appTargetLanguage: appTargetLanguage, appChatPartnerRelationship: .coworker, readRequestCount: 0
            )
    )
}

/// 選べる相手との関係は、友人・家族、仕事の仲間、目上・取引先、初めての相手の 4 つで、保存に書く生の値がこの 4 つの文字列であること
/// (生の値を変えると、保存してある選択を読めなくなる)
@Test func chatPartnerRelationshipsAreFriendOrFamilyCoworkerSuperiorOrClientAndStranger() {
    #expect(ChatPartnerRelationship.allCases.map(\.rawValue) == ["friendOrFamily", "coworker", "superiorOrClient", "stranger"])
}

/// 相手との関係を選んでいない時は、未選択 (nil) であること
@Test func selectedChatPartnerRelationshipIsNilWhenNothingIsSelected() throws {
    #expect(selectedChatPartnerRelationship(userDefaults: try #require(UserDefaults(suiteName: makeSuiteName()))) == nil)
}

/// 選んだ関係は、同じ保存先を読み直しても (アプリを開き直した後も) 選ばれたままであること。選べる関係のそれぞれで確かめる
@Test(arguments: ChatPartnerRelationship.allCases)
func selectedChatPartnerRelationshipIsKeptAfterSaving(chatPartnerRelationship: ChatPartnerRelationship) throws {
    let suiteName = makeSuiteName()
    save(selectedChatPartnerRelationship: chatPartnerRelationship, userDefaults: try #require(UserDefaults(suiteName: suiteName)))

    #expect(selectedChatPartnerRelationship(userDefaults: try #require(UserDefaults(suiteName: suiteName))) == chatPartnerRelationship)
    try #require(UserDefaults(suiteName: suiteName)).removePersistentDomain(forName: suiteName)
}

/// 関係を選んだ後に未選択を選び直すと、未選択に戻ること
@Test func selectedChatPartnerRelationshipReturnsToNilAfterSavingNil() throws {
    let suiteName = makeSuiteName()
    let userDefaults = try #require(UserDefaults(suiteName: suiteName))
    save(selectedChatPartnerRelationship: .coworker, userDefaults: userDefaults)
    save(selectedChatPartnerRelationship: nil, userDefaults: userDefaults)

    #expect(selectedChatPartnerRelationship(userDefaults: userDefaults) == nil)
    userDefaults.removePersistentDomain(forName: suiteName)
}

/// 保存してある値が選べる関係の一覧に無い時 (空文字・知らない名前・文字列でない値) は、未選択 (nil) であること
@Test func selectedChatPartnerRelationshipIsNilWhenSavedValueIsNotSelectable() throws {
    let suiteName = makeSuiteName()
    let userDefaults = try #require(UserDefaults(suiteName: suiteName))

    userDefaults.set("", forKey: selectedChatPartnerRelationshipUserDefaultsKey)
    #expect(selectedChatPartnerRelationship(userDefaults: userDefaults) == nil)
    userDefaults.set("family", forKey: selectedChatPartnerRelationshipUserDefaultsKey)
    #expect(selectedChatPartnerRelationship(userDefaults: userDefaults) == nil)
    userDefaults.set(["coworker"], forKey: selectedChatPartnerRelationshipUserDefaultsKey)
    #expect(selectedChatPartnerRelationship(userDefaults: userDefaults) == nil)
    userDefaults.removePersistentDomain(forName: suiteName)
}

/// 訳す先として選べる言語の一覧は、渡した順に関係なく、言語の名前の順に並ぶこと
@Test func targetLanguageOptionsAreSortedByLanguageName() {
    let names = targetLanguageOptions(
        supportedLanguages: [
            Locale.Language(identifier: "ko"), Locale.Language(identifier: "fr"), Locale.Language(identifier: "de"),
        ],
        selectedLanguage: Locale.Language(identifier: "es")
    ).map { languageName(language: $0) }

    #expect(names.count == 4)
    #expect(zip(names, names.dropFirst()).allSatisfy { $0.localizedStandardCompare($1) == .orderedAscending })
}

/// 端末で訳せる言語をまだ読み出していない時 (一覧が空) は、今選んでいる言語だけを並べること
@Test func targetLanguageOptionsContainOnlySelectedLanguageBeforeSupportedLanguagesAreLoaded() {
    #expect(
        targetLanguageOptions(supportedLanguages: [], selectedLanguage: Locale.Language(identifier: "ja-JP")).map(\.maximalIdentifier)
            == ["ja-Jpan-JP"]
    )
}

/// 訳す先として選べる言語の一覧は、端末で訳せる言語に、今選んでいる言語を (一覧に無くても) 1 つだけ含めること
@Test func targetLanguageOptionsIncludeSelectedLanguageOnce() {
    #expect(
        Set(
            targetLanguageOptions(
                supportedLanguages: [Locale.Language(identifier: "en-US"), Locale.Language(identifier: "ja-JP")],
                selectedLanguage: Locale.Language(identifier: "ko-KR")
            ).map(\.maximalIdentifier)
        ) == Set(["en-Latn-US", "ja-Jpan-JP", "ko-Kore-KR"])
    )
    #expect(
        targetLanguageOptions(
            supportedLanguages: [Locale.Language(identifier: "en-US"), Locale.Language(identifier: "ja")],
            selectedLanguage: Locale.Language(identifier: "ja-JP")
        ).map(\.maximalIdentifier).sorted() == ["en-Latn-US", "ja-Jpan-JP"]
    )
}

/// 翻訳をモデルで作る時は、訳せる発言があれば発言をそのまま渡してモデルを呼ぶ処理を 1 回呼び、その結果を返すこと
@Test func generateTranslationsAndRepliesIfTranslatableCallsModelWhenAnyMessageIsForeign() async throws {
    let messages = [ExtractedMessage(text: "Are you free this afternoon?", isFromUser: false)]
    var receivedMessages: [[ExtractedMessage]] = []

    #expect(
        try await generateTranslationsAndRepliesIfTranslatable(
            messages: messages,
            targetLanguage: Locale.Language(identifier: "ja"),
            generate: {
                receivedMessages.append($0)
                return (["今日の午後空いてる?"], [])
            }
        ).translatedTexts == ["今日の午後空いてる?"]
    )
    #expect(receivedMessages == [messages])
}

/// 翻訳をモデルで作る時に、どの発言も訳す先の言語で書かれていれば、モデルを呼ばずに untranslatableLanguage を投げること
/// (Translation で訳す時と同じく訳さず、利用者の言語のチャットを読むたびにモデルを呼ばないため)
@Test func generateTranslationsAndRepliesDoesNotCallModelWhenEveryMessageIsInTargetLanguage() async throws {
    var generationCallCount = 0

    await #expect(throws: ChatReadingError.untranslatableLanguage) {
        _ = try await generateTranslationsAndRepliesIfTranslatable(
            messages: [
                ExtractedMessage(text: "Are you free this afternoon?", isFromUser: false),
                ExtractedMessage(text: "Yes, I will be at home after lunch", isFromUser: true),
            ],
            targetLanguage: Locale.Language(identifier: "en"),
            generate: { _ in
                generationCallCount += 1
                return ([], [])
            }
        )
    }
    #expect(generationCallCount == 0)
}

/// 訳文を重ねた画像を先に作っておくかは、利用者が切り替えていない時は既定 (先に作る)、切り替えた後は保存した値であること
@Test func prefetchesScreenTranslationOverlaysIsDefaultUntilSaved() throws {
    let suiteName = "ReadingPreferencesTests-\(UUID().uuidString)"
    #expect(prefetchesScreenTranslationOverlays(userDefaults: try #require(UserDefaults(suiteName: suiteName))) == prefetchesScreenTranslationOverlaysByDefault)
    #expect(prefetchesScreenTranslationOverlaysByDefault)

    try #require(UserDefaults(suiteName: suiteName)).set(false, forKey: prefetchesScreenTranslationOverlaysUserDefaultsKey)
    #expect(!prefetchesScreenTranslationOverlays(userDefaults: try #require(UserDefaults(suiteName: suiteName))))

    try #require(UserDefaults(suiteName: suiteName)).removePersistentDomain(forName: suiteName)
}

/// 読んだチャットに返信の指示を書くと、読み取りを動かすタスクの id が変わること (書いた指示で読み直すため)
@Test func chatReadingTaskIDChangesWhenReplyGuidanceOfReadChatChanges() {
    let taskID = { (replyGuidance: String?) in
        chatReadingTaskID(
            chatTitleReadFromScreen: "Harbor Books",
            chats: [Chat(id: UUID(), title: "Harbor Books", titleReadFromScreen: "Harbor Books", sectionID: nil, replyGuidance: replyGuidance)],
            appTargetLanguage: Locale.Language(identifier: "ja"),
            appChatPartnerRelationship: nil,
            readRequestCount: 0
        )
    }
    #expect(taskID(nil) != taskID("Keep it short"))
    #expect(taskID("Keep it short") == taskID("Keep it short"))
}
