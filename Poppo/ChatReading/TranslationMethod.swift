import Foundation

/// 読み取った発言の翻訳を作る方法。選べる方法の一覧は、この enum の case だけに置く。
/// 生の値は、選んだ方法の保存 (selectedTranslationMethodUserDefaultsKey) と診断の記録に書くため、変えない
nonisolated enum TranslationMethod: String, CaseIterable, Codable {
    /// 端末内の Translation (Apple の翻訳機能) で訳し、返信案は返信案を作るモデル (ReplyModel) で別に作る
    case translationFramework
    /// 返信案を作るモデル (ReplyModel) に、翻訳と返信案を 1 回の呼び出しで作らせる。
    /// 端末の外へ送るモデルでは、翻訳のためにも画面から読んだ発言がそのモデルの提供元のサーバーへ送られる
    case replyModel
}

/// 選んだ翻訳を作る方法 (TranslationMethod の生の値) を保存する、UserDefaults のキー
let selectedTranslationMethodUserDefaultsKey = "selectedTranslationMethod"

/// 翻訳を作る方法として選ばれているものを返す。userDefaults は選んだ方法を保存してある場所
func selectedTranslationMethod(userDefaults: UserDefaults) -> TranslationMethod {
    selectedTranslationMethod(userDefaults: userDefaults, hasDeveloperMenu: hasDeveloperMenu)
}

/// 翻訳を作る方法として選ばれているものを返す。userDefaults は選んだ方法を保存してある場所。
/// hasDeveloperMenu が false の時 (開発者メニューの無いビルド) は、保存してある値を見ずに Translation を返す
/// (開発者メニューのあるビルドでモデルを選んだ端末に、開発者メニューの無いビルドを上書きで入れた時に、
/// 選び直す手段が無いまま発言を端末の外へ送り続けないようにする。selectedReplyModel(userDefaults:hasDeveloperMenu:) と同じ理由)
func selectedTranslationMethod(userDefaults: UserDefaults, hasDeveloperMenu: Bool) -> TranslationMethod {
    guard hasDeveloperMenu else {
        return .translationFramework
    }
    // 何も選んでいない時と、保存してある値が今の一覧に無い時は Translation: 方法を選べるようにする前の動きを変えないため
    return userDefaults.string(forKey: selectedTranslationMethodUserDefaultsKey).flatMap { TranslationMethod(rawValue: $0) }
        ?? .translationFramework
}

/// 翻訳を作る方法として selectedTranslationMethod を選んだことを、userDefaults に保存する。前に選んだ方法は上書きされる
func save(selectedTranslationMethod: TranslationMethod, userDefaults: UserDefaults) {
    userDefaults.set(selectedTranslationMethod.rawValue, forKey: selectedTranslationMethodUserDefaultsKey)
}

/// translationMethod の方法で訳し、replyModel のモデルで返信案を作る時に、画面から読んだ発言を何のために端末の外へ送るかを返す。
/// 端末の外へ送らない時は nil
func outsideDeviceSendingPurpose(translationMethod: TranslationMethod, replyModel: ReplyModel) -> OutsideDeviceSendingPurpose? {
    guard sendsMessagesOutsideDevice(replyModel: replyModel) else {
        return nil
    }
    switch translationMethod {
    case .translationFramework:
        return .replySuggestions
    case .replyModel:
        return .translationsAndReplySuggestions
    }
}

/// 画面から読んだ発言を端末の外へ送る目的。選ぶ時の確認に出す
nonisolated enum OutsideDeviceSendingPurpose: Equatable {
    /// 返信案を作るため
    case replySuggestions
    /// 翻訳と返信案を作るため
    case translationsAndReplySuggestions
}

/// 開発者メニューで翻訳を作る方法と返信案を作るモデルを currentTranslationMethod・currentReplyModel から
/// selectingTranslationMethod・selectingReplyModel に変える操作の前に、発言を端末の外へ送ることの確認が要るかを返す。
/// 要るのは、変えた後に発言を端末の外へ送り、送り先が変わるか、送る目的が翻訳まで広がる時だけ
/// (送り先も目的も変わらない操作、送る目的を返信案だけに狭める操作、送るのをやめる操作には要らない)
func needsSendingConfirmation(
    selectingTranslationMethod: TranslationMethod,
    selectingReplyModel: ReplyModel,
    currentTranslationMethod: TranslationMethod,
    currentReplyModel: ReplyModel
) -> Bool {
    guard
        let selectingPurpose = outsideDeviceSendingPurpose(translationMethod: selectingTranslationMethod, replyModel: selectingReplyModel)
    else {
        return false
    }
    return selectingReplyModel != currentReplyModel
        || (selectingPurpose == .translationsAndReplySuggestions
            && outsideDeviceSendingPurpose(translationMethod: currentTranslationMethod, replyModel: currentReplyModel)
                != .translationsAndReplySuggestions)
}

/// 読み取りに使う、翻訳を作る方法と返信案を作るモデルの組。
/// 取り込みでは、どちらかを選び直した後に同じ画面・同じ発言でも読み直すために、前に読んだ時の組と比べる。
/// 開発者メニューでは、送ることの確認の返事を待っている選択を表す
nonisolated struct ChatReadingSelection: Equatable {
    /// 翻訳を作る方法
    let translationMethod: TranslationMethod
    /// 返信案を作るモデル
    let replyModel: ReplyModel
}
