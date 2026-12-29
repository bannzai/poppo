import CoreGraphics

/// キーボードの画面 (KeyboardView) を作る時に渡す、システムから読む値の組
struct KeyboardViewSystemValues: Equatable {
    /// システムが「次のキーボードへ切り替えるキー」の表示をキーボード側に求めているか
    let needsInputModeSwitchKey: Bool
    /// キーボードを出している画面の高さ (pt)。画面がまだ分からない時は nil
    let screenHeight: CGFloat?
}

/// キーボードの画面を、システムから読んだ値で作り直すかを決める状態。
/// 値が変わっていない時に作り直さないために持つ (レイアウトのたびに作り直すと、作り直しがまたレイアウトを起こす)
struct KeyboardViewUpdateGate {
    /// 最後に valuesToShow が返した値の組。まだ返していない時は nil
    private var shownValues: KeyboardViewSystemValues?

    /// 今読んだ値で画面を作り直す時は、画面に渡す値の組を返す。最後に返した組と同じ時は nil を返す。
    /// measuredScreenHeight は今測った画面の高さ (pt) で、nil (キーボードが引っ込む時など、画面が取れない) の時は、最後に返した組の高さを使う
    mutating func valuesToShow(needsInputModeSwitchKey: Bool, measuredScreenHeight: CGFloat?) -> KeyboardViewSystemValues? {
        let values = KeyboardViewSystemValues(
            needsInputModeSwitchKey: needsInputModeSwitchKey,
            // 最後に返した高さ: 引っ込む時に、板の高さを決めてある高さ (keyboardPanelHeight) へ戻さないため
            screenHeight: measuredScreenHeight ?? shownValues?.screenHeight
        )
        guard values != shownValues else {
            return nil
        }
        shownValues = values
        return values
    }
}
