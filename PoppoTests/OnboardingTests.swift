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
    while let nextPage = nextOnboardingPage(after: seenPages[seenPages.count - 1]) {
        seenPages.append(nextPage)
    }
    #expect(seenPages == OnboardingPage.allCases)

    finishOnboarding(userDefaults: userDefaults)

    #expect(!shouldShowOnboarding(userDefaults: userDefaults))
}

/// 最後の画面まで進まずに「スキップ」で飛ばした後も、案内を出さないこと。もう一度終えても出さないままであること
@Test func onboardingIsNotShownAfterSkipping() throws {
    let userDefaults = try makeUserDefaults()
    #expect(nextOnboardingPage(after: .introduction) != nil)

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
