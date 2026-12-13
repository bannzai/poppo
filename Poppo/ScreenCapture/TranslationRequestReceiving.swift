import Foundation
import notify

/// キーボードの「翻訳」の頼み (translationRequestDarwinNotificationName) の受け取りを始め、届くたびに、状態の値に載った頼みの番号を onRequest に渡す。
/// 受け取りは main queue で行う。登録できた時は登録の token を返し (受け取りをやめる時に notify_cancel に渡す)、登録できなかった時は nil を返す。
/// 状態の値を読めなかった時と、値が 0 (キーボードが番号を載せる前の値) の時は onRequest を呼ばない。
/// 呼ぶたびに新しく登録するため、同じ頼みを 2 回受け取らないよう、アプリで 1 回だけ呼ぶ
@discardableResult
func startReceivingTranslationRequests(onRequest: @escaping @MainActor (UInt64) -> Void) -> Int32? {
    var notifyToken: Int32 = 0
    return notify_register_dispatch(translationRequestDarwinNotificationName, &notifyToken, DispatchQueue.main) { notifyToken in
        var state: UInt64 = 0
        // UInt32(...): notify_get_state は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
        guard notify_get_state(notifyToken, &state) == UInt32(NOTIFY_STATUS_OK), state != 0 else {
            return
        }
        MainActor.assumeIsolated {
            onRequest(state)
        }
    } == UInt32(NOTIFY_STATUS_OK) ? notifyToken : nil
}
