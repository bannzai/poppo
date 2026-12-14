import Foundation
import notify

/// キーボードの「翻訳」の頼み (translationRequestDarwinNotificationName) を受け取る登録。本体アプリで 1 つ持つ
@MainActor final class TranslationRequestReceiver {
    /// 受け取りの登録の token。まだ登録していない時と、登録できなかった時は nil
    private var notifyToken: Int32?
    /// キーボードで選ばれているチャットの状態の値を読むための token。まだ登録していない時と、登録できなかった時は nil
    private var selectedChatNotifyToken: Int32?

    /// 頼みの受け取りを始め、届くたびに、状態の値に載った頼みの番号と、キーボードで選ばれているチャットを表す値
    /// (keyboardSelectedChatDarwinNotificationName の状態。chatSelectionState(chatID:)) を onRequest に渡す。受け取りは main queue で行う。
    /// 既に始めている時は何もしない (1 回押しただけで画面を 2 回読まないため)。登録できなかった時は受け取らず、エラーにもしない。
    /// 頼みの番号の状態の値を読めなかった時と、値が 0 (キーボードが番号を載せる前の値) の時は onRequest を呼ばない。
    /// 選ばれているチャットの状態の値を読めなかった時は、選ばれていないものとして 0 を渡す
    func start(onRequest: @escaping @MainActor (_ requestNumber: UInt64, _ chatSelectionState: UInt64) -> Void) {
        guard notifyToken == nil else {
            return
        }
        // 登録できなかった時は nil のまま: 選ばれているチャットを読めないだけで、翻訳の頼みは受け取る
        if selectedChatNotifyToken == nil {
            selectedChatNotifyToken = registerDarwinNotificationStateToken(notificationName: keyboardSelectedChatDarwinNotificationName)
        }
        var registeredNotifyToken: Int32 = 0
        // UInt32(...): notify_register_dispatch は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
        if notify_register_dispatch(
            translationRequestDarwinNotificationName,
            &registeredNotifyToken,
            DispatchQueue.main,
            { [selectedChatNotifyToken] notifyToken in
                var state: UInt64 = 0
                // UInt32(...): notify_get_state は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
                guard notify_get_state(notifyToken, &state) == UInt32(NOTIFY_STATUS_OK), state != 0 else {
                    return
                }
                var chatSelectionState: UInt64 = 0
                // 読めなかった時は 0 のまま: チャットが選ばれていないものとして、画面から読んだ名前でチャットを決める
                if let selectedChatNotifyToken {
                    notify_get_state(selectedChatNotifyToken, &chatSelectionState)
                }
                MainActor.assumeIsolated {
                    onRequest(state, chatSelectionState)
                }
            }
        ) == UInt32(NOTIFY_STATUS_OK) {
            notifyToken = registeredNotifyToken
        }
    }
}
