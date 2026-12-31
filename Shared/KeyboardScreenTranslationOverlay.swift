import Foundation
import UIKit
import notify

/// directoryURL (キーボードと共有する場所の、残した画面を置くディレクトリ) の、番号 number の画面の、
/// 大きく出す画像の文字に訳文を重ねた画像 (JPEG) のファイル。本体アプリが、キーボードに頼まれた時に作る
nonisolated func keyboardScreenTranslatedImageFileURL(directoryURL: URL, number: UInt32) -> URL {
    directoryURL.appendingPathComponent("\(number)-translated.jpg")
}

/// directoryURL から、番号 number の画面の、訳文を重ねた画像と、それが書かれた時刻 (ファイルを最後に書き換えた時刻) を読み込む。
/// ファイルが無い・画像にできない・時刻が分からない時は nil
@MainActor func loadKeyboardScreenTranslatedImage(directoryURL: URL, number: UInt32) -> (image: UIImage, writtenAt: Date)? {
    guard let image = UIImage(contentsOfFile: keyboardScreenTranslatedImageFileURL(directoryURL: directoryURL, number: number).path),
        let writtenAt = try? keyboardScreenTranslatedImageFileURL(directoryURL: directoryURL, number: number)
            .resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    else {
        return nil
    }
    return (image, writtenAt)
}

/// directoryURL (キーボードと共有する場所の、残した画面を置くディレクトリ) の、番号 number の画面の、訳文を重ねた画像を作れなかった理由
/// (KeyboardTranslationFailure の rawValue の文字) を置くファイル。本体アプリが、作れなかった時に書く
nonisolated func keyboardScreenTranslationFailureFileURL(directoryURL: URL, number: UInt32) -> URL {
    directoryURL.appendingPathComponent("\(number)-translation-failure.txt")
}

/// directoryURL から、番号 number の画面の、訳文を重ねた画像を作れなかった理由と、その理由が書かれた時刻 (ファイルを最後に書き換えた時刻) を読み込む。
/// ファイルが無い・読めない・時刻が分からない時は nil
nonisolated func loadKeyboardScreenTranslationFailure(directoryURL: URL, number: UInt32) -> (reason: KeyboardTranslationFailure, writtenAt: Date)? {
    guard
        let reason = (try? String(contentsOf: keyboardScreenTranslationFailureFileURL(directoryURL: directoryURL, number: number), encoding: .utf8))
            .flatMap({ KeyboardTranslationFailure(rawValue: $0) }),
        let writtenAt = try? keyboardScreenTranslationFailureFileURL(directoryURL: directoryURL, number: number)
            .resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    else {
        return nil
    }
    return (reason, writtenAt)
}

/// キーボードが、見ている画面の文字に訳文を重ねた画像を本体アプリに頼む Darwin notification の名前。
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
/// 「返信を書く」の頼みを待つ上限 (keyboardTranslationRequestTimeout。複数の画面の読み取りと返信案の生成を含む) より短くした
nonisolated let keyboardScreenTranslationOverlayRequestTimeout: TimeInterval = 20

/// キーボードの、画面に訳文を重ねる表示の状態
nonisolated enum KeyboardScreenTranslationOverlayState: Equatable {
    /// 訳文を重ねていない (元の画面を出している)
    case hidden
    /// キーボードがフルアクセスを許可されていないため、訳文を重ねた画像を本体アプリに頼めない (設定で許可する案内を出す)
    case fullAccessRequired
    /// 取り込みが止まっているため、訳文を重ねた画像を本体アプリに頼めない (取り込みを始める案内を出す)
    case notCapturing
    /// 訳文を重ねた画像を待っている (頼んでから、まだ画像も作れなかった理由も届いていない)
    case waiting
    /// 訳文を重ねた画像を出している
    case shown
    /// 訳文を重ねた画像を出せない。理由が分かる時はその理由、頼みを送れなかった時と、待つ上限を過ぎても何も届かない時は nil
    case failed(KeyboardTranslationFailure?)
}

/// 画面に訳文を重ねる表示の状態を返す。requestedAt は利用者が訳文を重ねるよう求めた時刻 (求めていない時と、元の画面に戻した時は nil)、
/// isCapturing は本体アプリが取り込み中か、canRequest はキーボードが本体アプリに頼めるか (フルアクセスを許可されているか)、isRequestSent は本体アプリに頼みを知らせられたか、hasTranslatedImage は訳文を重ねた画像を読み込めたか、
/// failure は本体アプリが書いた作れなかった理由と、それが書かれた時刻 (無い時は nil)、now は今の時刻。
/// 画像がある時は、作れなかった理由が残っていても、頼めなくても、画像を出す (取り込みが止まった後も、止まる前に作ってあった画像は出す)。画像が無く、取り込みが止まっている時は notCapturing、頼めない時は fullAccessRequired。求めた時刻より前に書かれた理由は、前に求めた時の結果なので使わない
/// (本体アプリが前の理由を消すのは、頼みを受け取った後のため。頼みが届かない時に、前の理由を今の結果として出さない)
nonisolated func keyboardScreenTranslationOverlayState(
    requestedAt: Date?, isCapturing: Bool, canRequest: Bool, isRequestSent: Bool, hasTranslatedImage: Bool, failure: (reason: KeyboardTranslationFailure, writtenAt: Date)?, now: Date
) -> KeyboardScreenTranslationOverlayState {
    guard let requestedAt else {
        return .hidden
    }
    if hasTranslatedImage {
        return .shown
    }
    guard isCapturing else {
        return .notCapturing
    }
    guard canRequest else {
        return .fullAccessRequired
    }
    if let failure, failure.writtenAt >= requestedAt {
        return .failed(failure.reason)
    }
    return isRequestSent && now.timeIntervalSince(requestedAt) <= keyboardScreenTranslationOverlayRequestTimeout ? .waiting : .failed(nil)
}
