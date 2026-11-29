import Foundation

/// 初回の案内を最後まで見たか飛ばしたかを保存する UserDefaults のキー。true の時は、案内を出さない
let hasFinishedOnboardingUserDefaultsKey = "hasFinishedOnboarding"

/// 初回の案内の 1 枚の画面。並びの順に出す
enum OnboardingPage: Int, CaseIterable {
    /// 何ができるアプリか
    case introduction
    /// スクリーンショットから読む使い方
    case screenshot
    /// キーボードの追加の仕方
    case keyboard
    /// 取り込みで読む使い方 (短く触れるだけ)
    case screenCapture
}

/// currentPage の次に出す画面を返す。currentPage が最後の画面の時は nil を返す (案内を終える)
func nextOnboardingPage(currentPage: OnboardingPage) -> OnboardingPage? {
    OnboardingPage(rawValue: currentPage.rawValue + 1)
}

/// 初回の案内を出すかを返す。最後まで見たか飛ばした (finishOnboarding を呼んだ) 後は false を返す
func shouldShowOnboarding(userDefaults: UserDefaults) -> Bool {
    !userDefaults.bool(forKey: hasFinishedOnboardingUserDefaultsKey)
}

/// 初回の案内を終えたこと (最後まで見たか、途中で飛ばした) を保存する。何度呼んでも同じ状態になる
func finishOnboarding(userDefaults: UserDefaults) {
    userDefaults.set(true, forKey: hasFinishedOnboardingUserDefaultsKey)
}
