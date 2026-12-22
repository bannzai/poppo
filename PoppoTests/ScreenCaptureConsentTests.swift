import Foundation
import Testing

@testable import Poppo

/// テストごとに別の UserDefaults を作って返す。アプリの UserDefaults (standard) と、ほかのテストの値を混ぜないため
private func makeUserDefaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "ScreenCaptureConsentTests-\(UUID().uuidString)"))
}

/// 一度も同意していない (初めて取り込みを始める) 時は、同意のアラートを出すこと
@Test func screenCaptureConsentIsAskedOnFirstStart() throws {
    #expect(shouldAskScreenCaptureConsent(userDefaults: try makeUserDefaults()))
}

/// 同意した後の 2 回目からは、同意のアラートを出さないこと。もう一度同意しても出さないままであること
@Test func screenCaptureConsentIsNotAskedAfterAgreeing() throws {
    let userDefaults = try makeUserDefaults()

    agreeToScreenCapture(userDefaults: userDefaults)
    #expect(!shouldAskScreenCaptureConsent(userDefaults: userDefaults))

    agreeToScreenCapture(userDefaults: userDefaults)
    #expect(!shouldAskScreenCaptureConsent(userDefaults: userDefaults))
}

/// 同意の保存を消した後 (開発者メニューの操作) は、同意のアラートをもう一度出すこと。もう一度消しても出すままであること
@Test func screenCaptureConsentIsAskedAgainAfterForgetting() throws {
    let userDefaults = try makeUserDefaults()
    agreeToScreenCapture(userDefaults: userDefaults)

    forgetScreenCaptureConsent(userDefaults: userDefaults)
    #expect(shouldAskScreenCaptureConsent(userDefaults: userDefaults))

    forgetScreenCaptureConsent(userDefaults: userDefaults)
    #expect(shouldAskScreenCaptureConsent(userDefaults: userDefaults))
}

/// 偽物の取り込みの実体をつないだ controller を作って返す。source の start の回数で、取り込みを始めたかを確かめるため
private func makeController(source: FakeScreenCaptureSource) -> ScreenCaptureController {
    makeScreenCaptureController(
        source: source, clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)), latestReadingFileURL: nil, diagnosticsFileURL: nil
    )
}

/// まだ同意していない時に入口を押すと、アラートを出し、取り込みを始めないこと。
/// アラートで同意せずに (キャンセルして) もう一度入口を押しても、同意した扱いにならず同じ結果になること
@Test func screenCaptureEntryAsksConsentWithoutStartingBeforeAgreeing() throws {
    let userDefaults = try makeUserDefaults()
    let source = FakeScreenCaptureSource()
    let controller = makeController(source: source)

    #expect(startScreenCaptureUnlessConsentNeeded(controller: controller, userDefaults: userDefaults))
    #expect(source.startCallCount == 0)

    #expect(startScreenCaptureUnlessConsentNeeded(controller: controller, userDefaults: userDefaults))
    #expect(source.startCallCount == 0)
}

/// 同意済みの時に入口を押すと、アラートを出さずに取り込みを 1 回始めること
@Test func screenCaptureEntryStartsOnceWithoutAskingAfterAgreeing() throws {
    let userDefaults = try makeUserDefaults()
    agreeToScreenCapture(userDefaults: userDefaults)
    let source = FakeScreenCaptureSource()

    #expect(!startScreenCaptureUnlessConsentNeeded(controller: makeController(source: source), userDefaults: userDefaults))
    #expect(source.startCallCount == 1)
}

/// 「同意して始める」を押すと、取り込みを 1 回始め、同意が保存されて次からアラートを出さないこと
@Test func agreeingToScreenCaptureStartsOnceAndSavesConsent() throws {
    let userDefaults = try makeUserDefaults()
    let source = FakeScreenCaptureSource()

    agreeAndStartScreenCapture(controller: makeController(source: source), userDefaults: userDefaults)

    #expect(source.startCallCount == 1)
    #expect(!shouldAskScreenCaptureConsent(userDefaults: userDefaults))
}
