import CoreGraphics
import Observation

/// キーボード拡張がシステムから読む、キーボードの画面 (KeyboardView) の見た目を決める値。KeyboardView が監視し、値が変わった時だけ描き直す。
/// class にするのは、Observation の監視の対象が class に限られるため
@MainActor
@Observable
final class KeyboardSystemState {
    /// システムが「次のキーボードへ切り替えるキー」の表示をキーボード側に求めているか
    // 既定の false: 表示の前 (viewWillAppear) に必ず読んだ値を渡すため、使われない
    private(set) var needsInputModeSwitchKey = false
    /// キーボードを出している画面の高さ (pt)。まだ一度も測れていない時は nil
    private(set) var screenHeight: CGFloat?

    /// 今読んだ値に置き換える。変わっていない値は書かず、描き直しを起こさない (レイアウトのたびに呼ばれ、描き直しがまたレイアウトを起こすため)。
    /// measuredScreenHeight は今測った画面の高さ (pt)。nil (キーボードが引っ込む時など、画面が取れない) の時は、最後に測れた高さを残す
    func update(needsInputModeSwitchKey: Bool, measuredScreenHeight: CGFloat?) {
        if self.needsInputModeSwitchKey != needsInputModeSwitchKey {
            self.needsInputModeSwitchKey = needsInputModeSwitchKey
        }
        if let measuredScreenHeight, screenHeight != measuredScreenHeight {
            screenHeight = measuredScreenHeight
        }
    }
}
