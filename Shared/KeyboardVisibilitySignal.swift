import Foundation
import notify

/// Poppo のキーボードが出た・引っ込んだことの合図の種類。
/// キーボード拡張が Darwin notification で送り、本体アプリが受け取る。合図は通知の名前だけで、画面から読んだ文字や入力欄の内容は載せない
enum KeyboardVisibilityEvent: String, CaseIterable, Codable {
    /// キーボードが出た (キーボードの viewWillAppear)
    case appeared
    /// キーボードが引っ込んだ (キーボードの viewDidDisappear)
    case disappeared

    /// この合図を送る Darwin notification の名前。本体アプリとキーボード拡張の bundle identifier の前に付く部分 (com.bannzai.poppo) で始め、
    /// ほかのアプリの通知と名前が重ならないようにする
    var darwinNotificationName: String {
        "com.bannzai.poppo.keyboard-visibility.\(rawValue)"
    }
}

/// notificationName の Darwin notification を送る。端末内の、その名前を受け取る登録をしたプロセスに届く。
/// 送れたかどうか (notify_post の結果) を返し、送れなかった時も例外は投げない
@discardableResult
func postDarwinNotification(notificationName: String) -> Bool {
    // UInt32(...): notify_post は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
    notify_post(notificationName) == UInt32(NOTIFY_STATUS_OK)
}
