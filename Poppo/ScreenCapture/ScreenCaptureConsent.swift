import Foundation

/// 取り込みを始める前の同意のアラートで、利用者が同意したかを保存する UserDefaults のキー。true の時は、アラートを出さずに取り込みを始める
let hasAgreedToScreenCaptureUserDefaultsKey = "hasAgreedToScreenCapture"

/// 取り込みの入口を押した時に、同意のアラートを出すかを返す。一度も同意していない時だけ true を返す
func shouldAskScreenCaptureConsent(userDefaults: UserDefaults) -> Bool {
    !userDefaults.bool(forKey: hasAgreedToScreenCaptureUserDefaultsKey)
}

/// 利用者が取り込みに同意したことを保存する。何度呼んでも同じ状態になる
func agreeToScreenCapture(userDefaults: UserDefaults) {
    userDefaults.set(true, forKey: hasAgreedToScreenCaptureUserDefaultsKey)
}

/// 取り込みに同意したことの保存を消す。次に入口を押した時に、同意のアラートをもう一度出す。何度呼んでも同じ状態になる
func forgetScreenCaptureConsent(userDefaults: UserDefaults) {
    userDefaults.removeObject(forKey: hasAgreedToScreenCaptureUserDefaultsKey)
}
