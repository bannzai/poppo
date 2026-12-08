import CoreGraphics
import Testing

@testable import Poppo

// キーボード拡張が送る出入りの合図を、simtunnel の iPhone 17 / iOS 27.2 で測った view の出入りの並び
// ( https://github.com/bannzai/poppo/issues/118 ) に沿って流し、送る合図を確かめる。
// 各時点の isOnScreen は、測った window の有無と safeAreaInsets.bottom を isKeyboardViewOnScreen に通した値

/// 時点と、その時点で view が画面に出ているかの組を、新しい状態に順に流し、送った合図を順に返す
private func signals(moments: [(KeyboardViewLifecycleMoment, Bool)]) -> [KeyboardVisibilityEvent] {
    var gate = KeyboardVisibilitySignalGate()
    return moments.compactMap { gate.signal(moment: $0.0, isOnScreen: $0.1) }
}

@Test func 余白が0でwindowに載っている時だけ画面に出ているとする() {
    #expect(isKeyboardViewOnScreen(isInWindow: true, safeAreaBottomInset: 0))
    #expect(!isKeyboardViewOnScreen(isInWindow: true, safeAreaBottomInset: 34))
    #expect(!isKeyboardViewOnScreen(isInWindow: false, safeAreaBottomInset: 0))
}

@Test func 入力欄をタップしてキーボードが出た時は出た合図と出ている合図と引っ込んだ合図を送る() {
    // 17:19:37 の並び: viewWillAppear (874 pt・余白 0) → レイアウト → viewDidAppear (374 pt・余白 0) → 2 秒ごと → viewDidDisappear
    #expect(
        signals(moments: [
            (.layout, true), (.willAppear, true), (.layout, true), (.didAppear, true), (.layout, true),
            (.tick, true), (.tick, true), (.didDisappear, false),
        ]) == [.appeared, .shown, .shown, .disappeared]
    )
}

@Test func viewDidAppearより前のレイアウトでは出た合図を送らない() {
    // 17:07:01 の並び: キーボードが出ないのに、viewDidAppear の前のレイアウトで一度だけ余白が 0 だった
    #expect(signals(moments: [(.willAppear, true), (.layout, true)]).isEmpty)
}

@Test func キーボードが画面に出ない時は出た合図も出ている合図も引っ込んだ合図も送らない() {
    // 17:13:27 の並び: viewDidAppear から余白が 34 pt のまま 2 秒ごとの時点が続き、入力欄が離れた後は window から外れた
    #expect(
        signals(moments: [
            (.willAppear, true), (.layout, true), (.didAppear, false), (.layout, false),
            (.tick, false), (.tick, false), (.tick, false), (.didDisappear, false),
        ]).isEmpty
    )
}

@Test func 画面に出ない表示の後にもう一度タップして出た時は出た時点から合図を送る() {
    // 17:19:10 〜 17:19:16 の並び: 1 回目のタップで出ず (余白 34 pt)、引っ込まないまま 2 回目のタップで viewWillAppear が呼ばれ、レイアウトで余白が 0 になった
    #expect(
        signals(moments: [
            (.willAppear, true), (.didAppear, false), (.tick, false),
            (.willAppear, false), (.layout, true), (.layout, true), (.didAppear, true), (.tick, true),
        ]) == [.appeared, .shown]
    )
}

@Test func 画面に出ない表示の後にもう一度タップしても出なかった時は送った出た合図をviewDidAppearで取り消す() {
    // 2 回目のタップの viewDidAppear より前のレイアウトで余白が 0 になり、viewDidAppear で 34 pt だった並び (simulator では起きていない)
    #expect(
        signals(moments: [
            (.willAppear, true), (.didAppear, false), (.tick, false),
            (.willAppear, false), (.layout, true), (.didAppear, false), (.tick, false), (.didDisappear, false),
        ]) == [.appeared, .disappeared]
    )
}

@Test func viewDidAppearより前の出ている合図の時点では出た合図を送らない() {
    #expect(signals(moments: [(.willAppear, true), (.tick, true)]).isEmpty)
}

@Test func viewDidAppearの後に出ている合図の時点で初めて画面に出たと分かった時はその時点で出た合図を送る() {
    #expect(signals(moments: [(.willAppear, true), (.didAppear, false), (.tick, true), (.tick, true)]) == [.appeared, .shown])
}

@Test func 出ている間にwindowから外れた時は出ている合図を止める() {
    #expect(signals(moments: [(.willAppear, true), (.didAppear, true), (.tick, true), (.tick, false)]) == [.appeared, .shown])
}

@Test func 引っ込んだ後の表示ではviewDidAppearをもう一度待つ() {
    #expect(
        signals(moments: [
            (.willAppear, true), (.didAppear, true), (.didDisappear, false),
            (.willAppear, true), (.layout, true), (.tick, true), (.didAppear, true),
        ]) == [.appeared, .disappeared, .appeared]
    )
}

@Test func 出た合図を送った表示がviewDidDisappear無しで終わった後の次の表示でも出た合図を送る() {
    // simulator では起きていない並び (PR #121 のレビューの指摘): 出た表示の後に viewDidDisappear が来ないまま次の viewWillAppear が来る。
    // 前の表示の出た合図を取り消さずに、次の表示で画面に出ていると分かった最初の時点で出た合図を送り直す
    #expect(
        signals(moments: [
            (.willAppear, true), (.didAppear, true), (.tick, true),
            (.willAppear, true), (.layout, true), (.didAppear, true),
        ]) == [.appeared, .shown, .appeared]
    )
}

@Test func 出た合図を送った表示がviewDidDisappear無しで終わった後の次のviewWillAppearでは引っ込んだ合図を送らない() {
    // simulator では起きていない並び (PR #121 のレビューの指摘): キーボードが出たまま viewWillAppear が来た時に引っ込んだ合図を送ると、
    // 次の出た合図まで本体アプリがキーボードの映った画面を読む
    #expect(
        signals(moments: [
            (.willAppear, true), (.didAppear, true), (.tick, true),
            (.willAppear, true),
        ]) == [.appeared, .shown]
    )
}

@Test func 出た合図を送った表示がviewDidDisappear無しで終わった後の次の表示では2秒ごとの時点でも出た合図を送り直す() {
    // simulator では起きていない並び: 次の表示の viewDidAppear より前のレイアウトが無く、最初に画面に出ていると分かるのが 2 秒ごとの時点の時
    #expect(
        signals(moments: [
            (.willAppear, true), (.didAppear, true), (.tick, true),
            (.willAppear, true), (.tick, true), (.tick, true),
        ]) == [.appeared, .shown, .appeared, .shown]
    )
}

@Test func 出た合図を送った表示がviewDidDisappear無しで終わった後の次の表示が出なかった時は前の表示を閉じたまま何も送らない() {
    // simulator では起きていない並び (PR #121 のレビューの指摘): 次の表示の viewDidAppear で出ていないと分かった時点で引っ込んだ合図を送る。
    // 送らないと、本体アプリは出ていないキーボードのために読み取りを止めたままになる
    #expect(
        signals(moments: [
            (.willAppear, true), (.didAppear, true), (.tick, true),
            (.willAppear, true), (.layout, false), (.didAppear, false), (.tick, false), (.didDisappear, false),
        ]) == [.appeared, .shown, .disappeared]
    )
}
