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
