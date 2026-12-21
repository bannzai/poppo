#if DEBUG
import Foundation

/// キーボード拡張が、スクリーンショットを撮った知らせ (UIApplication.userDidTakeScreenshotNotification) を受け取った時に、
/// 本体アプリへ送る Darwin notification の名前。キーボードを出している状態で撮ったスクリーンショットを検知できるかを実機で測るためのもので
/// ( https://github.com/bannzai/poppo/issues/159#issuecomment-7884434187 )、本体アプリは受け取ったことを控えるだけ (DebugScreenshotDetectionLogger)
let debugKeyboardScreenshotDarwinNotificationName = "com.bannzai.poppo.debug-keyboard-screenshot"

/// キーボード拡張が、スクリーンショットを撮った知らせを受け取った時刻を残す、App Group の共有の設定 (UserDefaults) のキー。値は Date の配列 (受け取った順)
let debugKeyboardScreenshotNotificationTimesDefaultsKey = "debugKeyboardScreenshotNotificationTimes"

/// キーボード拡張がスクリーンショットを撮った知らせを受け取った時刻 (receivedAt) を、defaults (App Group の共有の設定) の、今までの時刻の後ろに足して残す。
/// キーボードの画面の表示では確かめられないため (実機で、スクリーンショットを撮るとキーボードが引っ込んだ。owner の 2026-12-21 の報告)、
/// 本体アプリの開発者メニューで後から読めるように残す。フルアクセスの無いキーボードは共有の設定に書けず、その時は何も残らない。
/// 呼ぶたびに 1 件増える (知らせ 1 回につき 1 回呼ぶ)
func appendDebugKeyboardScreenshotNotificationTime(defaults: UserDefaults, receivedAt: Date) {
    defaults.set(
        debugKeyboardScreenshotNotificationTimes(defaults: defaults) + [receivedAt],
        forKey: debugKeyboardScreenshotNotificationTimesDefaultsKey
    )
}

/// defaults (App Group の共有の設定) に残してある、キーボード拡張がスクリーンショットを撮った知らせを受け取った時刻を、受け取った順に返す。1 つも無い時は空
func debugKeyboardScreenshotNotificationTimes(defaults: UserDefaults) -> [Date] {
    defaults.array(forKey: debugKeyboardScreenshotNotificationTimesDefaultsKey) as? [Date] ?? []
}

/// defaults (App Group の共有の設定) に残してある、キーボード拡張が知らせを受け取った時刻をすべて消す。残っていない時に実行しても何も起きない
func removeDebugKeyboardScreenshotNotificationTimes(defaults: UserDefaults) {
    defaults.removeObject(forKey: debugKeyboardScreenshotNotificationTimesDefaultsKey)
}
#endif
