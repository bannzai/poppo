import Testing

@testable import Poppo

/// 縦の画面でキーボードが出ている時の覆う範囲の見本 (simtunnel の iPhone 17 で測った値: https://github.com/bannzai/poppo/pull/93 )
private let portraitKeyboardCoverage = KeyboardCoverage(keyboardTopY: 0, viewHeight: 340, windowHeight: 340, screenHeight: 874)

/// 出ている間にキーボードの高さが変わった後の覆う範囲の見本
private let resizedKeyboardCoverage = KeyboardCoverage(keyboardTopY: 0, viewHeight: 250, windowHeight: 250, screenHeight: 874)

/// 時点・window に載っているか・測った覆う範囲の組を、新しい状態に順に流し、時点ごとに送ると決めた覆う範囲 (送らない時は nil) を順に返す
private func postedCoverages(moments: [(KeyboardViewLifecycleMoment, Bool, KeyboardCoverage)]) -> [KeyboardCoverage?] {
    var gate = KeyboardCoverageSignalGate()
    return moments.map { gate.coverageToPost(moment: $0.0, isInWindow: $0.1, keyboardCoverage: $0.2) }
}

@Test func 出た時に覆う範囲を送り同じ値のレイアウトでは送り直さない() {
    #expect(
        postedCoverages(moments: [
            (.didAppear, true, portraitKeyboardCoverage), (.layout, true, portraitKeyboardCoverage), (.didAppear, true, portraitKeyboardCoverage),
        ]) == [portraitKeyboardCoverage, nil, nil]
    )
}

@Test func 出ている間に高さが変わったレイアウトでは変わった値を1回だけ送る() {
    #expect(
        postedCoverages(moments: [
            (.didAppear, true, portraitKeyboardCoverage), (.layout, true, resizedKeyboardCoverage), (.layout, true, resizedKeyboardCoverage),
            (.layout, true, portraitKeyboardCoverage),
        ]) == [portraitKeyboardCoverage, resizedKeyboardCoverage, nil, portraitKeyboardCoverage]
    )
}

@Test func windowに載っていてもまだ一度も送っていないレイアウトでは送らない() {
    #expect(
        postedCoverages(moments: [(.layout, true, resizedKeyboardCoverage), (.didAppear, true, portraitKeyboardCoverage)])
            == [nil, portraitKeyboardCoverage]
    )
}

@Test func 一度送っていてもwindowに載っていないレイアウトでは送らず最後に送った値も変えない() {
    #expect(
        postedCoverages(moments: [
            (.didAppear, true, portraitKeyboardCoverage), (.layout, false, resizedKeyboardCoverage), (.layout, true, portraitKeyboardCoverage),
            (.layout, true, resizedKeyboardCoverage),
        ]) == [portraitKeyboardCoverage, nil, nil, resizedKeyboardCoverage]
    )
}

@Test func 引っ込んだ後は次に出るまでレイアウトで送らず出た時は同じ値でももう一度送る() {
    #expect(
        postedCoverages(moments: [
            (.didAppear, true, portraitKeyboardCoverage), (.didDisappear, false, portraitKeyboardCoverage), (.layout, true, resizedKeyboardCoverage),
            (.didAppear, true, portraitKeyboardCoverage),
        ]) == [portraitKeyboardCoverage, nil, nil, portraitKeyboardCoverage]
    )
}

@Test func 出る前の時点と一定間隔の時点では値が変わっていても送らない() {
    #expect(
        postedCoverages(moments: [
            (.willAppear, true, resizedKeyboardCoverage), (.didAppear, true, portraitKeyboardCoverage), (.tick, true, resizedKeyboardCoverage),
            (.willAppear, true, resizedKeyboardCoverage),
        ]) == [nil, portraitKeyboardCoverage, nil, nil]
    )
}
