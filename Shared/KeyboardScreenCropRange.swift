import Foundation
import notify

/// 残した画面 (KeyboardScreen) のうち、訳す範囲として残す縦の範囲。位置はどれも、画面の高さを 1 とした上からの位置。
/// 本体アプリが画面を残す時に、途切れた発言を切り落とす位置から決め、利用者がキーボードで範囲を動かした時に書き換える。
/// キーボードに出す画像と、「返信を書く」で読む発言の両方に使う (キーボードが暗く見せる範囲の外は、訳さない)
nonisolated struct KeyboardScreenCropRange: Codable, Equatable, Sendable {
    /// 範囲の上の端 (これより上を切り落とす)
    let topEdge: Double
    /// 範囲の下の端 (これより下を切り落とす)
    let bottomEdge: Double
    /// 拡大して見る画像に映っている範囲の下の端 (Poppo のキーボードが映った画面ではキーボードの板の上の端、映っていない画面では 1)。
    /// 拡大して見る画像は、画面の 0 からこの位置までを映す
    let visibleBottomEdge: Double
}

/// directoryURL (キーボードと共有する場所の、残した画面を置くディレクトリ) の、番号 number の画面の、訳す範囲 (KeyboardScreenCropRange の JSON) を置くファイル
nonisolated func keyboardScreenCropRangeFileURL(directoryURL: URL, number: UInt32) -> URL {
    directoryURL.appendingPathComponent("\(number)-crop-range.json")
}

/// directoryURL から、番号 number の画面の訳す範囲を読み込む。ファイルが無い・読めない時は nil
nonisolated func loadKeyboardScreenCropRange(directoryURL: URL, number: UInt32) -> KeyboardScreenCropRange? {
    (try? Data(contentsOf: keyboardScreenCropRangeFileURL(directoryURL: directoryURL, number: number)))
        .flatMap { try? JSONDecoder().decode(KeyboardScreenCropRange.self, from: $0) }
}

/// 訳す範囲として残す高さの下限 (画面の高さを 1 とした値)
// 0.05: 1 行の発言が入る高さ (1 行の吹き出しは画面の高さの約 5%)。これより狭い範囲には発言が入らない
nonisolated let keyboardScreenCropRangeMinimumHeight = 0.05

/// 利用者が動かした範囲の端 (topEdge・bottomEdge。画面の高さを 1 とした位置) を、cropRange の画面で選べる範囲に収めて返す。
/// 上の端は 0 から、下の端は拡大して見る画像に映っている範囲の下の端 (visibleBottomEdge) までに収め、高さが下限 (keyboardScreenCropRangeMinimumHeight) より
/// 小さくなる時は、上の端を下の端から下限ぶん上へ置く。下の端が、映っている範囲の下の端から状態の値の 1 刻み以内の時は、その下の端にそろえる
nonisolated func keyboardScreenCropRangeSetByUser(cropRange: KeyboardScreenCropRange, topEdge: Double, bottomEdge: Double) -> KeyboardScreenCropRange {
    // 映っている範囲の下の端まで動かした下の端は、状態の値に載せる時の丸め (1 刻み) で少し手前の値になって届くため、1 刻み以内なら下の端にそろえる
    // (そろえないと、画面の全体に戻した範囲が、画面を切り落としている範囲として扱われる)
    let clampedBottomEdge =
        bottomEdge >= cropRange.visibleBottomEdge - 1 / keyboardScreenCropRangeEdgeScale
        ? cropRange.visibleBottomEdge : max(bottomEdge, keyboardScreenCropRangeMinimumHeight)
    return KeyboardScreenCropRange(
        topEdge: max(0, min(topEdge, clampedBottomEdge - keyboardScreenCropRangeMinimumHeight)),
        bottomEdge: clampedBottomEdge,
        visibleBottomEdge: cropRange.visibleBottomEdge
    )
}

/// キーボードが、拡大して見ている画面の訳す範囲を利用者が動かしたことを本体アプリに知らせる Darwin notification の名前。
/// 状態の値 (64 ビット) に、画面の番号と範囲の端 (keyboardScreenCropRangeRequestState(screenNumber:topEdge:bottomEdge:)) を載せてから知らせる
let keyboardScreenCropRangeRequestDarwinNotificationName = "com.bannzai.poppo.keyboard-screen-crop-range-request"

/// 範囲の端の位置 (0〜1) を、状態の値に載せる時の刻みの数
// 65535: 16 ビットに収まる最大の値。画面の高さの 0.002% の刻みで、画素より細かい
nonisolated let keyboardScreenCropRangeEdgeScale = 65535.0

/// 番号 screenNumber の画面の訳す範囲の端 (topEdge・bottomEdge。0〜1 に収めて載せる) を、Darwin notification の状態の値にして返す。
/// 上の 32 ビットに画面の番号、その下の 16 ビットに上の端、下の 16 ビットに下の端を載せる
nonisolated func keyboardScreenCropRangeRequestState(screenNumber: UInt32, topEdge: Double, bottomEdge: Double) -> UInt64 {
    UInt64(screenNumber) << 32
        | UInt64((min(max(topEdge, 0), 1) * keyboardScreenCropRangeEdgeScale).rounded()) << 16
        | UInt64((min(max(bottomEdge, 0), 1) * keyboardScreenCropRangeEdgeScale).rounded())
}

/// Darwin notification の状態の値 (keyboardScreenCropRangeRequestState(screenNumber:topEdge:bottomEdge:)) から、画面の番号と範囲の端を取り出して返す
nonisolated func keyboardScreenCropRangeRequest(state: UInt64) -> (screenNumber: UInt32, topEdge: Double, bottomEdge: Double) {
    (
        UInt32(truncatingIfNeeded: state >> 32),
        Double((state >> 16) & 0xFFFF) / keyboardScreenCropRangeEdgeScale,
        Double(state & 0xFFFF) / keyboardScreenCropRangeEdgeScale
    )
}

/// 番号 screenNumber の画面の訳す範囲を、利用者が動かした端 (topEdge・bottomEdge) にするよう本体アプリに頼み、知らせられた時に true を返す。
/// notifyToken は keyboardScreenCropRangeRequestDarwinNotificationName の状態の値を置くための token
/// (registerDarwinNotificationStateToken(notificationName:)。登録できなかった時は nil)。
/// token が無い時と、状態の値を置けなかった時は、知らせず false を返す (知らせると、本体アプリが前に頼まれた範囲を書くため)
func postKeyboardScreenCropRangeRequest(screenNumber: UInt32, topEdge: Double, bottomEdge: Double, notifyToken: Int32?) -> Bool {
    // UInt32(...): notify_set_state は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
    guard let notifyToken,
        setDarwinNotificationState(
            notifyToken: notifyToken, state: keyboardScreenCropRangeRequestState(screenNumber: screenNumber, topEdge: topEdge, bottomEdge: bottomEdge))
            == UInt32(NOTIFY_STATUS_OK)
    else {
        return false
    }
    return postDarwinNotification(notificationName: keyboardScreenCropRangeRequestDarwinNotificationName)
}
