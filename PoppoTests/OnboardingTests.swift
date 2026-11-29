import Foundation
import Testing

@testable import Poppo

/// テストごとに別の UserDefaults を作って返す。アプリの UserDefaults (standard) と、ほかのテストの値を混ぜないため
private func makeUserDefaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "OnboardingTests-\(UUID().uuidString)"))
}

/// 一度も案内を終えていない (初めて起動した) 時は、案内を出すこと
@Test func onboardingIsShownOnFirstLaunch() throws {
    #expect(shouldShowOnboarding(userDefaults: try makeUserDefaults()))
}

/// 最初の画面から「次へ」で最後の画面まで進み、「はじめる」で終えた後は、案内を出さないこと。
/// 「次へ」で進む画面は並びの順に 1 枚ずつで、最後の画面の次は無い (「はじめる」になる) こと
@Test func onboardingIsNotShownAfterSeeingAllPages() throws {
    let userDefaults = try makeUserDefaults()
    var seenPages: [OnboardingPage] = [.introduction]
    while let nextPage = nextOnboardingPage(currentPage: seenPages[seenPages.count - 1]) {
        seenPages.append(nextPage)
    }
    #expect(seenPages == OnboardingPage.allCases)

    finishOnboarding(userDefaults: userDefaults)

    #expect(!shouldShowOnboarding(userDefaults: userDefaults))
}

/// 最後の画面まで進まずに「スキップ」で飛ばした後も、案内を出さないこと。もう一度終えても出さないままであること
@Test func onboardingIsNotShownAfterSkipping() throws {
    let userDefaults = try makeUserDefaults()
    #expect(nextOnboardingPage(currentPage: .introduction) != nil)

    finishOnboarding(userDefaults: userDefaults)
    #expect(!shouldShowOnboarding(userDefaults: userDefaults))

    finishOnboarding(userDefaults: userDefaults)
    #expect(!shouldShowOnboarding(userDefaults: userDefaults))
}

/// 案内は 3〜5 枚で、何ができるか・スクリーンショットから読む使い方・キーボードの追加の仕方をこの順に含むこと (issue #76 の完了条件)
@Test func onboardingPagesCoverRequiredTopicsInOrder() {
    #expect((3...5).contains(OnboardingPage.allCases.count))
    #expect(Array(OnboardingPage.allCases.prefix(3)) == [.introduction, .screenshot, .keyboard])
}

/// 案内の英語の文言 (キー) と、要件の日本語訳の組。OnboardingView.swift の `// ja:` コメントと同じ訳。
/// @Test の arguments から読むため、既定の main actor から外す
nonisolated private let onboardingJapaneseTranslations: [(english: String, japanese: String)] = [
    ("Skip", "スキップ"),
    ("Next", "次へ"),
    ("Get started", "はじめる"),
    ("I help with chats in other languages", "外国語のチャットを手伝います"),
    ("Read from a screenshot", "スクリーンショットから読む"),
    ("Add the keyboard", "キーボードを追加する"),
    ("Or read with screen capture", "取り込みでも読めます"),
    ("I translate the chat on your screen\nand suggest replies", "画面のチャットを翻訳して\n返信案を出します"),
    ("Take a screenshot of a chat\nand pick it in this app\nto see translations and replies", "チャットのスクリーンショットを撮って\nこのアプリで選ぶと\n翻訳と返信案が出ます"),
    ("Open the Settings app and go to\nGeneral › Keyboard › Keyboards\n› Add New Keyboard › '%@'", "設定アプリを開いて\n一般 › キーボード › キーボード\n› 新しいキーボードを追加 › 「%@」"),
    ("Start screen capture in this app\nthen switch to the '%@' keyboard in a chat\nto see translations and replies", "このアプリで取り込みを始めて\nチャットの入力欄でキーボードを「%@」にすると\n翻訳と返信案が出ます"),
    ("See you at 3?", "3時に会える？"),
    ("Sounds good", "いいですね"),
    ("See you then", "ではその時に"),
    ("Poppo", "Poppo"),
]

/// 案内の各文言の日本語訳が、ビルドしたアプリの ja の文言の表に入っていること (issue #76 の完了条件「日本語と英語がある」)。
/// '%@' を含むキーは、Text の補間 (`Text(verbatim: "Poppo")`) から SwiftUI が作るキーと同じ形で引けること
@Test(arguments: onboardingJapaneseTranslations.map(\.english))
func onboardingTextHasJapaneseTranslation(english: String) throws {
    #expect(
        try #require(
            Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: "ja")
                .flatMap { NSDictionary(contentsOf: $0) as? [String: String] }
        )[english] == onboardingJapaneseTranslations.first { $0.english == english }?.japanese
    )
}
