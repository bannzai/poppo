/// キーボード拡張が本体アプリへ、キーボードが画面を覆う範囲 (KeyboardCoverage) の合図を送るかを、view の出入りの時点ごとに決める状態。
/// 1 回の表示の間に同じ値を送り直さず、出るたびに最低 1 回は送るために持つ
struct KeyboardCoverageSignalGate: Equatable {
    /// 今の表示で最後に送ると決めた覆う範囲。今の表示でまだ送っていない時と、引っ込んだ後は nil。
    /// viewDidDisappear 無しで次の表示が始まる並びは観測していないが、起きないと書いた一次情報も確かめていないため、
    /// KeyboardVisibilitySignalGate の出入りの合図と同じく、起きても次の表示を新しい表示として扱えるよう、viewWillAppear でも nil に戻す
    private(set) var lastPostedKeyboardCoverage: KeyboardCoverage?

    /// 時点 (moment) で、view が window に載っているか (isInWindow) と測った覆う範囲 (keyboardCoverage) を受け取り、送る覆う範囲を返して、
    /// 送ったことを覚える。送らない時は nil
    mutating func coverageToPost(moment: KeyboardViewLifecycleMoment, isInWindow: Bool, keyboardCoverage: KeyboardCoverage) -> KeyboardCoverage? {
        switch moment {
        case .didAppear:
            return changedCoverage(keyboardCoverage: keyboardCoverage)
        case .layout:
            // 出ている間にキーボードの高さが変わった時 (画面の向きの変更等) にも送る。
            // window に載っていない時と、今の表示でまだ送っていない時 (viewDidAppear より前) は、キーボードの大きさではない値が測れるため送らない
            guard isInWindow, lastPostedKeyboardCoverage != nil else {
                return nil
            }
            return changedCoverage(keyboardCoverage: keyboardCoverage)
        case .willAppear, .didDisappear:
            lastPostedKeyboardCoverage = nil
            return nil
        case .tick:
            return nil
        }
    }

    /// 最後に送った値と違う時だけ keyboardCoverage を返し、送ったことを覚える
    private mutating func changedCoverage(keyboardCoverage: KeyboardCoverage) -> KeyboardCoverage? {
        guard keyboardCoverage != lastPostedKeyboardCoverage else {
            return nil
        }
        lastPostedKeyboardCoverage = keyboardCoverage
        return keyboardCoverage
    }
}
