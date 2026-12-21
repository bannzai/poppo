import Foundation
import notify

/// directoryURL (キーボードと共有する場所の、残した画面を置くディレクトリ) の、番号 number の画面の、
/// 拡大して見る画像の文字に訳文を重ねた画像 (JPEG) のファイル。本体アプリが、キーボードに頼まれた時に作る
nonisolated func keyboardScreenTranslatedImageFileURL(directoryURL: URL, number: UInt32) -> URL {
    directoryURL.appendingPathComponent("\(number)-translated.jpg")
}

/// directoryURL (キーボードと共有する場所の、残した画面を置くディレクトリ) の、番号 number の画面の、訳文を重ねた画像を作れなかった理由
/// (KeyboardTranslationFailure の rawValue の文字) を置くファイル。本体アプリが、作れなかった時に書く
nonisolated func keyboardScreenTranslationFailureFileURL(directoryURL: URL, number: UInt32) -> URL {
    directoryURL.appendingPathComponent("\(number)-translation-failure.txt")
}

/// directoryURL から、番号 number の画面の、訳文を重ねた画像を作れなかった理由を読み込む。ファイルが無い・読めない時は nil
nonisolated func loadKeyboardScreenTranslationFailure(directoryURL: URL, number: UInt32) -> KeyboardTranslationFailure? {
    (try? String(contentsOf: keyboardScreenTranslationFailureFileURL(directoryURL: directoryURL, number: number), encoding: .utf8))
        .flatMap { KeyboardTranslationFailure(rawValue: $0) }
}

/// キーボードが、拡大して見ている画面の文字に訳文を重ねた画像を本体アプリに頼む Darwin notification の名前。
/// 状態の値 (64 ビット) に、頼む画面の番号 (KeyboardScreen.number) を載せてから知らせる
let keyboardScreenTranslationOverlayRequestDarwinNotificationName = "com.bannzai.poppo.keyboard-screen-translation-overlay-request"

/// 番号 screenNumber の画面の、訳文を重ねた画像を本体アプリに頼み、知らせられた時に true を返す。
/// notifyToken は keyboardScreenTranslationOverlayRequestDarwinNotificationName の状態の値を置くための token
/// (registerDarwinNotificationStateToken(notificationName:)。登録できなかった時は nil)。
/// token が無い時と、状態の値を置けなかった時は、知らせず false を返す (知らせると、本体アプリが前に頼まれた画面の画像を作るため)
func postKeyboardScreenTranslationOverlayRequest(screenNumber: UInt32, notifyToken: Int32?) -> Bool {
    // UInt32(...): notify_set_state は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
    guard let notifyToken, setDarwinNotificationState(notifyToken: notifyToken, state: UInt64(screenNumber)) == UInt32(NOTIFY_STATUS_OK) else {
        return false
    }
    return postDarwinNotification(notificationName: keyboardScreenTranslationOverlayRequestDarwinNotificationName)
}

/// キーボードが、訳文を重ねた画像を頼んでから、画像も作れなかった理由も届かない時に、待つのをやめるまでの秒数。
/// 20 秒: 1 枚の画面の文字の読み取りと翻訳にかかる時間の見積もり (測っていない) より長くし、
/// 「翻訳」の頼みを待つ上限 (keyboardTranslationRequestTimeout。複数の画面の読み取りと返信案の生成を含む) より短くした
nonisolated let keyboardScreenTranslationOverlayRequestTimeout: TimeInterval = 20

/// キーボードの、拡大した画面に訳文を重ねる表示の状態
nonisolated enum KeyboardScreenTranslationOverlayState: Equatable {
    /// 訳文を重ねていない (元の画面を出している)
    case hidden
    /// 訳文を重ねた画像を待っている (頼んでから、まだ画像も作れなかった理由も届いていない)
    case waiting
    /// 訳文を重ねた画像を出している
    case shown
    /// 訳文を重ねた画像を出せない。理由が分かる時はその理由、頼みを送れなかった時と、待つ上限を過ぎても何も届かない時は nil
    case failed(KeyboardTranslationFailure?)
}

/// 拡大した画面に訳文を重ねる表示の状態を返す。requestedAt は利用者が訳文を重ねるよう求めた時刻 (求めていない時と、元の画面に戻した時は nil)、
/// isRequestSent は本体アプリに頼みを知らせられたか (画像が既にあって頼まなかった時は true)、hasTranslatedImage は訳文を重ねた画像を読み込めたか、
/// failure は本体アプリが書いた作れなかった理由 (無い時は nil)、now は今の時刻。
/// 画像がある時は、作れなかった理由が残っていても画像を出す
nonisolated func keyboardScreenTranslationOverlayState(
    requestedAt: Date?, isRequestSent: Bool, hasTranslatedImage: Bool, failure: KeyboardTranslationFailure?, now: Date
) -> KeyboardScreenTranslationOverlayState {
    guard let requestedAt else {
        return .hidden
    }
    if hasTranslatedImage {
        return .shown
    }
    if let failure {
        return .failed(failure)
    }
    return isRequestSent && now.timeIntervalSince(requestedAt) <= keyboardScreenTranslationOverlayRequestTimeout ? .waiting : .failed(nil)
}
