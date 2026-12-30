import Foundation
import notify

/// キーボードの「返信を書く」の頼み (translationRequestDarwinNotificationName) と、キーボードが頼みの結果として見たものの知らせ
/// (keyboardTranslationOutcomeDarwinNotificationName) を受け取る登録。本体アプリで 1 つ持つ
@MainActor final class TranslationRequestReceiver {
    /// 受け取りの登録の token。まだ登録していない時と、登録できなかった時は nil
    private var notifyToken: Int32?
    /// キーボードで選ばれているチャットの状態の値を読むための token。まだ登録していない時と、登録できなかった時は nil
    private var selectedChatNotifyToken: Int32?
    /// キーボードで選ばれている画面の状態の値を読むための token。まだ登録していない時と、登録できなかった時は nil
    private var selectedScreensNotifyToken: Int32?
    /// キーボードが頼みの結果として見たものの知らせの、受け取りの登録の token。まだ登録していない時と、登録できなかった時は nil
    private var outcomeNotifyToken: Int32?

    /// 頼みの受け取りを始め、届くたびに、状態の値に載った頼みの番号と、キーボードで選ばれているチャットを表す値
    /// (keyboardSelectedChatDarwinNotificationName の状態。chatSelectionState(chatID:)) と、キーボードで選ばれている画面を表す値
    /// (keyboardSelectedScreensDarwinNotificationName の状態。keyboardScreenSelectionState(screens:selectedNumbers:)) を onRequest に渡す。受け取りは main queue で行う。
    /// 既に始めている時は何もしない (1 回押しただけで画面を 2 回読まないため)。登録できなかった時は受け取らず、エラーにもしない。
    /// 状態の値の読み方と、onRequest を呼ばない時は readTranslationRequestStates のとおり。
    /// キーボードが頼みの結果として見たものの知らせの受け取りも始め、届くたびに、状態の値に載った頼みの番号と見たもの
    /// (keyboardTranslationOutcome(state:)) を onOutcome に渡す。状態の値を読めない時と、見たものが載っていない値の時は呼ばない。
    /// こちらも登録できなかった時は受け取らず、エラーにもしない (診断の記録に残らないだけで、翻訳の頼みは受け取る)
    func start(
        onRequest: @escaping @MainActor (_ requestNumber: UInt64, _ chatSelectionState: UInt64, _ screenSelectionState: UInt64) -> Void,
        onOutcome: @escaping @MainActor (_ requestNumber: UInt64, _ outcome: KeyboardTranslationOutcome) -> Void
    ) {
        guard notifyToken == nil else {
            return
        }
        if outcomeNotifyToken == nil {
            var registeredOutcomeNotifyToken: Int32 = 0
            // UInt32(...): notify_register_dispatch は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
            if notify_register_dispatch(
                keyboardTranslationOutcomeDarwinNotificationName,
                &registeredOutcomeNotifyToken,
                DispatchQueue.main,
                { notifyToken in
                    guard let outcome = darwinNotificationState(notifyToken: notifyToken).flatMap({ keyboardTranslationOutcome(state: $0) }) else {
                        return
                    }
                    MainActor.assumeIsolated {
                        onOutcome(outcome.requestNumber, outcome.outcome)
                    }
                }
            ) == UInt32(NOTIFY_STATUS_OK) {
                outcomeNotifyToken = registeredOutcomeNotifyToken
            }
        }
        // 登録できなかった時は nil のまま: 選ばれているチャットを読めないだけで、翻訳の頼みは受け取る
        if selectedChatNotifyToken == nil {
            selectedChatNotifyToken = registerDarwinNotificationStateToken(notificationName: keyboardSelectedChatDarwinNotificationName)
        }
        // 登録できなかった時は nil のまま: 選ばれている画面を読めないだけで、翻訳の頼みは受け取る
        if selectedScreensNotifyToken == nil {
            selectedScreensNotifyToken = registerDarwinNotificationStateToken(notificationName: keyboardSelectedScreensDarwinNotificationName)
        }
        var registeredNotifyToken: Int32 = 0
        // UInt32(...): notify_register_dispatch は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
        if notify_register_dispatch(
            translationRequestDarwinNotificationName,
            &registeredNotifyToken,
            DispatchQueue.main,
            { [selectedChatNotifyToken, selectedScreensNotifyToken] notifyToken in
                guard
                    let translationRequestStates = readTranslationRequestStates(
                        readRequestNumber: { darwinNotificationState(notifyToken: notifyToken) },
                        readChatSelectionState: { darwinNotificationState(notifyToken: selectedChatNotifyToken) },
                        readScreenSelectionState: { darwinNotificationState(notifyToken: selectedScreensNotifyToken) }
                    )
                else {
                    return
                }
                MainActor.assumeIsolated {
                    onRequest(translationRequestStates.requestNumber, translationRequestStates.chatSelectionState, translationRequestStates.screenSelectionState)
                }
            }
        ) == UInt32(NOTIFY_STATUS_OK) {
            notifyToken = registeredNotifyToken
        }
    }
}

/// キーボードが、見ている画面の文字に訳文を重ねた画像を頼んだ知らせを受け取る
/// (Darwin notification の keyboardScreenTranslationOverlayRequestDarwinNotificationName)。
/// 登録の token を持ち続けるため class にしている
@MainActor final class ScreenTranslationOverlayRequestReceiver {
    /// 知らせを受け取る登録の token。登録していない間は nil
    private var notifyToken: Int32?

    /// 知らせを受け取る登録をする。onRequest は、頼まれた画面の番号 (KeyboardScreen.number) を渡して main で呼ぶ処理。
    /// 何度呼んでも登録は 1 回で、2 回目からの処理は使わない。登録できなかった時は、次に呼ばれた時に登録し直す
    func start(onRequest: @escaping @MainActor (_ screenNumber: UInt32) -> Void) {
        guard notifyToken == nil else {
            return
        }
        var registeredNotifyToken: Int32 = 0
        // UInt32(...): notify_register_dispatch は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
        if notify_register_dispatch(
            keyboardScreenTranslationOverlayRequestDarwinNotificationName,
            &registeredNotifyToken,
            DispatchQueue.main,
            { notifyToken in
                // 番号は 32 ビットに収まる値で載せてある。収まらない値 (ほかの書き手の値) は捨てる
                guard let screenNumber = darwinNotificationState(notifyToken: notifyToken).flatMap({ UInt32(exactly: $0) }) else {
                    return
                }
                MainActor.assumeIsolated {
                    onRequest(screenNumber)
                }
            }
        ) == UInt32(NOTIFY_STATUS_OK) {
            notifyToken = registeredNotifyToken
        }
    }
}

/// キーボードが、見ている画面の訳す範囲を利用者が動かした知らせを受け取る
/// (Darwin notification の keyboardScreenCropRangeRequestDarwinNotificationName)。
/// 登録の token を持ち続けるため class にしている
@MainActor final class ScreenCropRangeRequestReceiver {
    /// 知らせを受け取る登録の token。登録していない間は nil
    private var notifyToken: Int32?

    /// 知らせを受け取る登録をする。onRequest は、動かされた画面の番号 (KeyboardScreen.number) と範囲の端 (画面の高さを 1 とした位置) を渡して main で呼ぶ処理。
    /// 何度呼んでも登録は 1 回で、2 回目からの処理は使わない。登録できなかった時は、次に呼ばれた時に登録し直す
    func start(onRequest: @escaping @MainActor (_ screenNumber: UInt32, _ topEdge: Double, _ bottomEdge: Double) -> Void) {
        guard notifyToken == nil else {
            return
        }
        var registeredNotifyToken: Int32 = 0
        // UInt32(...): notify_register_dispatch は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
        if notify_register_dispatch(
            keyboardScreenCropRangeRequestDarwinNotificationName,
            &registeredNotifyToken,
            DispatchQueue.main,
            { notifyToken in
                guard let request = darwinNotificationState(notifyToken: notifyToken).map({ keyboardScreenCropRangeRequest(state: $0) }) else {
                    return
                }
                MainActor.assumeIsolated {
                    onRequest(request.screenNumber, request.topEdge, request.bottomEdge)
                }
            }
        ) == UInt32(NOTIFY_STATUS_OK) {
            notifyToken = registeredNotifyToken
        }
    }
}

/// キーボードが、返信の指示の頼みを書いた知らせを受け取る (Darwin notification の keyboardReplyGuidanceRequestDarwinNotificationName)。
/// 登録の token を持ち続けるため class にしている
@MainActor final class KeyboardReplyGuidanceRequestReceiver {
    /// 知らせを受け取る登録の token。登録していない間は nil
    private var notifyToken: Int32?

    /// 知らせを受け取る登録をする。onRequest は、知らせが届いた時に main で呼ぶ処理 (頼みの中身はファイルにあり、知らせは書いたことだけを伝える)。
    /// 何度呼んでも登録は 1 回で、2 回目からの処理は使わない。登録できなかった時は、次に呼ばれた時に登録し直す
    func start(onRequest: @escaping @MainActor () -> Void) {
        guard notifyToken == nil else {
            return
        }
        var registeredNotifyToken: Int32 = 0
        // UInt32(...): notify_register_dispatch は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
        if notify_register_dispatch(
            keyboardReplyGuidanceRequestDarwinNotificationName,
            &registeredNotifyToken,
            DispatchQueue.main,
            { _ in
                MainActor.assumeIsolated {
                    onRequest()
                }
            }
        ) == UInt32(NOTIFY_STATUS_OK) {
            notifyToken = registeredNotifyToken
        }
    }
}

/// notifyToken の Darwin notification の状態の値を読んで返す。token が無い時 (登録できなかった) と、読めなかった時は nil
private nonisolated func darwinNotificationState(notifyToken: Int32?) -> UInt64? {
    var state: UInt64 = 0
    // UInt32(...): notify_get_state は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
    guard let notifyToken, notify_get_state(notifyToken, &state) == UInt32(NOTIFY_STATUS_OK) else {
        return nil
    }
    return state
}

/// キーボードの頼みの値の組 (番号・選ばれているチャットを表す値・選ばれている画面を表す値) を、状態の値を読む処理で読んで返す。
/// readRequestNumber・readChatSelectionState・readScreenSelectionState は、それぞれの状態の値を読んで返す処理 (読めない時は nil)。
/// 番号を先に読み、選ばれているチャットと画面を読んだ後に、もう一度番号を読む。次の時は nil を返す (頼みを扱わない):
/// 番号を読めない、番号が translationRequestNumberNotRequested (キーボードが番号を載せる前か、値の組を書いている途中)、
/// 前後で番号が違う (読んでいる間に、キーボードが次の頼みの値を書いた。前の頼みの番号と、次の頼みで選んだチャット・画面を組にして扱わないため)。
/// キーボードは値の組を書き終えた後に知らせる (postTranslationRequest) ので、nil を返した時の次の頼みは、その知らせで読む。
/// 選ばれているチャットを読めなかった時は、選ばれていないものとし、選ばれている画面を読めなかった時は、キーボードに画面が並んでいなかったものとする (最後に受け取った映像を読む)
nonisolated func readTranslationRequestStates(
    readRequestNumber: () -> UInt64?,
    readChatSelectionState: () -> UInt64?,
    readScreenSelectionState: () -> UInt64?
) -> (requestNumber: UInt64, chatSelectionState: UInt64, screenSelectionState: UInt64)? {
    guard let requestNumber = readRequestNumber(), requestNumber != translationRequestNumberNotRequested else {
        return nil
    }
    let translationRequestStates = (
        requestNumber: requestNumber,
        chatSelectionState: readChatSelectionState() ?? chatSelectionState(chatID: nil),
        screenSelectionState: readScreenSelectionState() ?? keyboardScreenSelectionState(screens: [], selectedNumbers: [])
    )
    guard readRequestNumber() == requestNumber else {
        return nil
    }
    return translationRequestStates
}
