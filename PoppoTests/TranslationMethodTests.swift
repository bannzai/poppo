import Foundation
import Testing

@testable import Poppo

/// テストごとに別の、空の UserDefaults を作って返す。アプリの UserDefaults (standard) と、ほかのテストの値を混ぜないため
private func makeEmptyUserDefaults() throws -> UserDefaults {
    let suiteName = "TranslationMethodTests-\(UUID().uuidString)"
    let userDefaults = try #require(UserDefaults(suiteName: suiteName))
    userDefaults.removePersistentDomain(forName: suiteName)
    return userDefaults
}

/// 選べる方法は Translation とモデルの 2 つで、保存と診断の記録に書く生の値がこの 2 つの文字列であること
/// (生の値を変えると、保存してある選択と診断の記録を読めなくなる)
@Test func translationMethodsAreTranslationFrameworkAndReplyModel() {
    #expect(TranslationMethod.allCases.map(\.rawValue) == ["translationFramework", "replyModel"])
}

/// 何も選んでいない時は、方法を選べるようにする前と同じ Translation であること
@Test func selectedTranslationMethodIsTranslationFrameworkWhenNothingIsSelected() throws {
    #expect(selectedTranslationMethod(userDefaults: try makeEmptyUserDefaults(), hasDeveloperMenu: true) == .translationFramework)
}

/// 保存した方法が選ばれ、保存し直すと置き換わること
@Test func selectedTranslationMethodIsKeptAfterSavingAndReplacedBySavingAgain() throws {
    let userDefaults = try makeEmptyUserDefaults()

    save(selectedTranslationMethod: .replyModel, userDefaults: userDefaults)
    #expect(selectedTranslationMethod(userDefaults: userDefaults, hasDeveloperMenu: true) == .replyModel)

    save(selectedTranslationMethod: .translationFramework, userDefaults: userDefaults)
    #expect(selectedTranslationMethod(userDefaults: userDefaults, hasDeveloperMenu: true) == .translationFramework)
}

/// 保存してある値が今の一覧に無い時は Translation であること (発言を端末の外へ送らない側にする)
@Test func selectedTranslationMethodIsTranslationFrameworkWhenSavedValueIsNotSelectable() throws {
    let userDefaults = try makeEmptyUserDefaults()
    userDefaults.set("removedMethod", forKey: selectedTranslationMethodUserDefaultsKey)

    #expect(selectedTranslationMethod(userDefaults: userDefaults, hasDeveloperMenu: true) == .translationFramework)
}

/// 開発者メニューの無いビルドでは、モデルを保存してあっても Translation であること
/// (選び直す手段の無いビルドで、翻訳のために発言を端末の外へ送り続けないため)
@Test func selectedTranslationMethodIsTranslationFrameworkWithoutDeveloperMenu() throws {
    let userDefaults = try makeEmptyUserDefaults()
    save(selectedTranslationMethod: .replyModel, userDefaults: userDefaults)

    #expect(selectedTranslationMethod(userDefaults: userDefaults, hasDeveloperMenu: false) == .translationFramework)
}

/// 端末内のモデルでは、どちらの方法でも発言を端末の外へ送らず、端末の外へ送るモデルでは、
/// Translation で訳す間は返信案のために、モデルで訳す間は翻訳と返信案のために送ること
@Test(arguments: ReplyModel.allCases) func outsideDeviceSendingPurposeFollowsTranslationMethodAndModel(replyModel: ReplyModel) {
    let sendsOutside = sendsMessagesOutsideDevice(replyModel: replyModel)
    #expect(
        outsideDeviceSendingPurpose(translationMethod: .translationFramework, replyModel: replyModel)
            == (sendsOutside ? .replySuggestions : nil)
    )
    #expect(
        outsideDeviceSendingPurpose(translationMethod: .replyModel, replyModel: replyModel)
            == (sendsOutside ? .translationsAndReplySuggestions : nil)
    )
}

/// 端末の外へ送るモデルを選んでいる時に、翻訳を作る方法を Translation からモデルへ変える操作は、送る目的が翻訳まで広がるため確認が要ること。
/// モデルから Translation へ戻す操作 (目的が狭まる) と、端末内のモデルを選んでいる時の操作には要らないこと
@Test func sendingConfirmationIsNeededWhenSwitchingTranslationMethodToModelSendingOutside() {
    #expect(
        needsSendingConfirmation(
            selectingTranslationMethod: .replyModel,
            selectingReplyModel: .claude,
            currentTranslationMethod: .translationFramework,
            currentReplyModel: .claude
        ) == true
    )
    #expect(
        needsSendingConfirmation(
            selectingTranslationMethod: .translationFramework,
            selectingReplyModel: .claude,
            currentTranslationMethod: .replyModel,
            currentReplyModel: .claude
        ) == false
    )
    #expect(
        needsSendingConfirmation(
            selectingTranslationMethod: .replyModel,
            selectingReplyModel: .onDevice,
            currentTranslationMethod: .translationFramework,
            currentReplyModel: .onDevice
        ) == false
    )
    #expect(
        needsSendingConfirmation(
            selectingTranslationMethod: .replyModel,
            selectingReplyModel: .claude,
            currentTranslationMethod: .replyModel,
            currentReplyModel: .claude
        ) == false
    )
}

/// 翻訳をモデルで作る間に、返信案を作るモデルを端末の外へ送るモデルへ切り替える操作 (送り先が変わる) には確認が要り、
/// 端末内のモデルへ切り替える操作には要らないこと
@Test func sendingConfirmationIsNeededWhenSwitchingModelWhileTranslatingWithModel() {
    #expect(
        needsSendingConfirmation(
            selectingTranslationMethod: .replyModel,
            selectingReplyModel: .openAI,
            currentTranslationMethod: .replyModel,
            currentReplyModel: .onDevice
        ) == true
    )
    #expect(
        needsSendingConfirmation(
            selectingTranslationMethod: .replyModel,
            selectingReplyModel: .gemini,
            currentTranslationMethod: .replyModel,
            currentReplyModel: .openAI
        ) == true
    )
    #expect(
        needsSendingConfirmation(
            selectingTranslationMethod: .replyModel,
            selectingReplyModel: .onDevice,
            currentTranslationMethod: .replyModel,
            currentReplyModel: .openAI
        ) == false
    )
}
