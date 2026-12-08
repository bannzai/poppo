import CoreGraphics

/// キーボード拡張の view の出入りの各時点。どの時点の値を信じて合図を送るかが時点で違うため、合図を決める時に渡す
enum KeyboardViewLifecycleMoment: Equatable {
    /// viewWillAppear。view の大きさと余白はまだ画面に出る前の値 (画面いっぱいの大きさ・余白 0) で、画面に出るかを見分けられない
    case willAppear
    /// viewDidAppear。ここから view の大きさと余白が、画面に出たか出ていないかの値に落ち着く
    case didAppear
    /// viewDidLayoutSubviews
    case layout
    /// viewWillAppear から viewDidDisappear までの間、keyboardShownSignalInterval 秒ごとに呼ぶ timer。画面に出ない表示の間も呼ぶ
    case tick
    /// viewDidDisappear
    case didDisappear
}

/// キーボード拡張の view が、利用者に見えるキーボードとして画面に出ているかを、拡張から測れる値で判定する。
/// simulator (iPhone 17 / iOS 27.2、縦) で測った値で決めた ( https://github.com/bannzai/poppo/issues/118 ):
/// 入力欄をタップしてもキーボードが画面に出ない時、viewDidAppear と、その後のレイアウト・2 秒ごとの時点で、view の下の安全域の余白
/// (safeAreaInsets.bottom) が 34 pt だった (8 回すべて)。画面に出た時は、同じ時点で 0 pt だった (6 回すべて)。
/// 入力欄が離れた後は view が window から外れた (window が nil)
func isKeyboardViewOnScreen(isInWindow: Bool, safeAreaBottomInset: CGFloat) -> Bool {
    isInWindow && safeAreaBottomInset == 0
}

/// キーボード拡張が本体アプリへ送る出入りの合図 (KeyboardVisibilityEvent) を、view の出入りの時点ごとに決める状態。
/// 画面に出ていない間は appeared・shown を送らないために持つ
struct KeyboardVisibilitySignalGate: Equatable {
    /// viewDidDisappear の後に viewDidAppear を過ぎたか。過ぎる前の値では画面に出るかを見分けられないため、過ぎるまで合図を送らない。
    /// 引っ込まないまま次の viewWillAppear が来た時は持ち越し、その表示の viewDidAppear より前のレイアウトでも appeared を送る。
    /// 1 回目のタップで出ず 2 回目で出た時 (issue #118 の 17:19:15 の測定)、viewWillAppear から viewDidAppear までが 0.5 秒あり、
    /// 待つとキーボードが出ている間に本体アプリが画面を読むため。この時点の値が誤っていた時は、viewDidAppear で disappeared を送って取り消す
    private(set) var hasPassedDidAppear = false
    /// 今の表示で appeared を送ったか。送っていない時は shown と disappeared も送らない
    /// (appeared の無い disappeared は、本体アプリには出ていないキーボードが引っ込んだことになるため)
    private(set) var hasSentAppeared = false
    /// 前の表示で appeared を送ったまま viewDidDisappear 無しで次の表示 (今の表示) が始まり、今の表示ではまだ appeared を送っていないか。
    /// この間は hasSentAppeared を残し、本体アプリの読み取りを止めたままにする
    private(set) var needsAppearedResend = false

    /// 時点 (moment) で、view が画面に出ているか (isOnScreen) を受け取り、送る合図を返す。送らない時は nil
    mutating func signal(moment: KeyboardViewLifecycleMoment, isOnScreen: Bool) -> KeyboardVisibilityEvent? {
        switch moment {
        case .willAppear:
            // 前の表示で appeared を送ったまま viewDidDisappear 無しで次の表示が始まった時は、ここでは何も送らず、
            // この表示が画面に出ていると分かった時点で appeared を送り直し、viewDidAppear で出ていなければ disappeared を送る。
            // ここで disappeared を送ると、キーボードが出たままの時に次の appeared まで本体アプリがキーボードの映った画面を読み、
            // 送り直さないと、この表示の最初の合図が keyboardShownSignalInterval 秒後の shown になり、その間に本体アプリが読み取りを再開し得るため
            needsAppearedResend = hasSentAppeared
            return nil
        case .didAppear:
            hasPassedDidAppear = true
            guard hasSentAppeared, !isOnScreen else {
                return appearedIfOnScreen(isOnScreen: isOnScreen)
            }
            hasSentAppeared = false
            needsAppearedResend = false
            return .disappeared
        case .layout:
            guard hasPassedDidAppear else {
                return nil
            }
            return appearedIfOnScreen(isOnScreen: isOnScreen)
        case .tick:
            guard hasPassedDidAppear, isOnScreen else {
                return nil
            }
            return hasSentAppeared && !needsAppearedResend ? .shown : appearedIfOnScreen(isOnScreen: isOnScreen)
        case .didDisappear:
            defer { self = KeyboardVisibilitySignalGate() }
            return hasSentAppeared ? .disappeared : nil
        }
    }

    /// 今の表示でまだ appeared を送っておらず、画面に出ている時だけ appeared を返し、送ったことを覚える
    private mutating func appearedIfOnScreen(isOnScreen: Bool) -> KeyboardVisibilityEvent? {
        guard isOnScreen, !hasSentAppeared || needsAppearedResend else {
            return nil
        }
        hasSentAppeared = true
        needsAppearedResend = false
        return .appeared
    }
}
