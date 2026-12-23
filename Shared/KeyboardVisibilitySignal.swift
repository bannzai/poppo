import Foundation
import notify

/// Poppo のキーボードが出た・出ている・引っ込んだことの合図の種類。
/// キーボード拡張が Darwin notification で送り、本体アプリが受け取って開発者メニューの診断の記録に残す (実機でキーボードの出入りが本体アプリに届くかを確かめるため)。
/// この合図は通知の名前だけで、画面から読んだ文字や入力欄の内容は載せない (覆う範囲の数は KeyboardCoverage で別に送る)
enum KeyboardVisibilityEvent: String, CaseIterable, Codable {
    /// キーボードが出た (キーボードの viewDidAppear か、その後のレイアウト・出ている合図の時点のうち、view が画面に出ていると分かった最初の時点。
    /// 引っ込まないまま次の表示が始まった時は、その表示の viewDidAppear より前のレイアウトの時点もあり、
    /// appeared を送った表示が viewDidDisappear 無しのまま次の表示が始まった時は、その表示でもう一度送る)
    case appeared
    /// キーボードが出ている。出ている間、keyboardShownSignalInterval 秒ごとに送る。
    /// 引っ込んだ合図を本体アプリが取りこぼした時も、この合図が途絶えたことで、キーボードが引っ込んだと診断の記録から分かるようにするため
    case shown
    /// キーボードが引っ込んだ (キーボードの viewDidDisappear か、appeared を送った後の viewDidAppear で view が画面に出ていないと分かった時点。
    /// appeared を送った表示が viewDidDisappear 無しのまま次の表示が始まった時は、その表示の viewDidAppear の時点を含む。どれも appeared を送った後の時だけ)
    case disappeared

    /// この合図を送る Darwin notification の名前。本体アプリとキーボード拡張の bundle identifier の前に付く部分 (com.bannzai.poppo) で始め、
    /// ほかのアプリの通知と名前が重ならないようにする
    var darwinNotificationName: String {
        "com.bannzai.poppo.keyboard-visibility.\(rawValue)"
    }
}

/// キーボードが出ている間に、出ている合図 (KeyboardVisibilityEvent.shown) を送る間隔 (秒)。
/// 2: 自動で画面を読んでいた時に、引っ込んだ合図を取りこぼした後の読み取りの再開を数秒に収めるために選んだ値。
/// 今は診断の記録にだけ使い、送る回数を変える理由が無いため、そのままにしている (見積もりで、実機では測っていない)
let keyboardShownSignalInterval: TimeInterval = 2

/// notificationName の Darwin notification を送る。端末内の、その名前を受け取る登録をしたプロセスに届く。
/// 送れたかどうか (notify_post の結果) を返し、送れなかった時も例外は投げない
@discardableResult
func postDarwinNotification(notificationName: String) -> Bool {
    // UInt32(...): notify_post は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
    notify_post(notificationName) == UInt32(NOTIFY_STATUS_OK)
}

/// Poppo のキーボードが画面を覆う範囲を測った値。キーボード拡張が測り、Darwin notification の状態の値 (64 bit) に詰めて本体アプリへ渡す。
/// どの測り方が画面の画像のキーボードの上端と合うかを確かめるため、測り方の候補ごとの値を並べて持つ。値はすべて point で、
/// 測れなかった値と、詰められる範囲 (±3276.7) を超えた値は nil。位置と大きさの数だけを載せ、画面から読んだ文字や入力欄の内容は載せない
struct KeyboardCoverage: Codable, Equatable {
    /// キーボードの view の上端の、画面の上端からの距離 (view の範囲を画面の座標に変換した値)
    var keyboardTopY: Double?
    /// キーボードの view の高さ
    var viewHeight: Double?
    /// キーボードの view を載せている window の高さ
    var windowHeight: Double?
    /// 画面の高さ
    var screenHeight: Double?

    /// 0.1 point を 1 とする 16 bit の符号付きの整数 4 つに丸め、上位から keyboardTopY・viewHeight・windowHeight・screenHeight の順に 64 bit へ詰めた値。
    /// nil の値は Int16.min (詰められる数の外) にする
    var packedState: UInt64 {
        [keyboardTopY, viewHeight, windowHeight, screenHeight].reduce(0) { packed, value in
            (packed << 16) | UInt64(UInt16(bitPattern: packedKeyboardCoverageComponent(value: value)))
        }
    }

    /// 測った値から作る。memberwise initializer を使わずに定義するのは、どの値も詰められる精度 (0.1 point) に丸め、
    /// 詰められない値を nil にしておくため (packedState に詰めて取り出した値と、詰める前の値を同じにする)
    init(keyboardTopY: Double?, viewHeight: Double?, windowHeight: Double?, screenHeight: Double?) {
        self.keyboardTopY = keyboardTopY.flatMap(roundedKeyboardCoverageComponent(value:))
        self.viewHeight = viewHeight.flatMap(roundedKeyboardCoverageComponent(value:))
        self.windowHeight = windowHeight.flatMap(roundedKeyboardCoverageComponent(value:))
        self.screenHeight = screenHeight.flatMap(roundedKeyboardCoverageComponent(value:))
    }

    /// packedState で詰めた 64 bit の値から取り出す。0 (一度も値を置いていない Darwin notification の状態) の時は nil を返す
    init?(packedState: UInt64) {
        guard packedState != 0 else {
            return nil
        }
        // 上位から 16 bit ずつ取り出す。48・32・16・0 は packedState で詰めた順の位置
        let components = [48, 32, 16, 0].map { shift in
            unpackedKeyboardCoverageComponent(packed: Int16(bitPattern: UInt16(truncatingIfNeeded: packedState >> UInt64(shift))))
        }
        keyboardTopY = components[0]
        viewHeight = components[1]
        windowHeight = components[2]
        screenHeight = components[3]
    }
}

/// 16 bit に詰める時の単位 (0.1 point) で 1 point を表す数
private let keyboardCoverageUnitsPerPoint = 10.0

/// 測れなかった値を表す、16 bit に詰めた値。0.1 point 単位では -3276.8 point に当たり、画面の位置と大きさには出てこない
private let missingKeyboardCoverageComponent = Int16.min

/// value を 0.1 point 単位に丸めて返す。有限でない値と、16 bit に詰められない値 (±3276.7 point の外) は nil を返す
private func roundedKeyboardCoverageComponent(value: Double) -> Double? {
    let scaled = (value * keyboardCoverageUnitsPerPoint).rounded()
    guard scaled.isFinite, scaled > Double(missingKeyboardCoverageComponent), scaled <= Double(Int16.max) else {
        return nil
    }
    return scaled / keyboardCoverageUnitsPerPoint
}

/// value を 0.1 point を 1 とする 16 bit の整数にして返す。nil と詰められない値は missingKeyboardCoverageComponent にする
private func packedKeyboardCoverageComponent(value: Double?) -> Int16 {
    value.flatMap(roundedKeyboardCoverageComponent(value:)).map { Int16(($0 * keyboardCoverageUnitsPerPoint).rounded()) } ?? missingKeyboardCoverageComponent
}

/// 16 bit に詰めた値を point に戻して返す。missingKeyboardCoverageComponent の時は nil を返す
private func unpackedKeyboardCoverageComponent(packed: Int16) -> Double? {
    packed == missingKeyboardCoverageComponent ? nil : Double(packed) / keyboardCoverageUnitsPerPoint
}

/// キーボードが画面を覆う範囲を渡す Darwin notification の名前。値は通知の状態の値 (notify_set_state) に置く。
/// 出入りの合図 (KeyboardVisibilityEvent) と別の名前にするのは、キーボード拡張の viewWillAppear の時点で測ると、キーボードの大きさではなく画面全体の大きさが返るため (simtunnel の Simulator での実測)
let keyboardCoverageDarwinNotificationName = "com.bannzai.poppo.keyboard-coverage"

/// キーボードが覆う範囲を測ったが、Darwin notification の状態の値に置けなかった時に送る Darwin notification の名前。
/// 置けなかった時に keyboardCoverageDarwinNotificationName で送ると、本体アプリは前に置けた古い値を今回の値として読むため、別の名前で送る
let keyboardCoverageStateNotSetDarwinNotificationName = "com.bannzai.poppo.keyboard-coverage-state-not-set"

/// キーボードが覆う範囲を本体アプリへ送る合図の名前を返す。stateSetStatus は状態の値を置いた notify_set_state の結果の status で、
/// token を登録できず置かなかった時は nil。置けた時だけ keyboardCoverageDarwinNotificationName を返す
func keyboardCoverageNotificationName(stateSetStatus: UInt32?) -> String {
    stateSetStatus == UInt32(NOTIFY_STATUS_OK) ? keyboardCoverageDarwinNotificationName : keyboardCoverageStateNotSetDarwinNotificationName
}

/// notificationName の Darwin notification の状態の値を置くための登録をして、その token を返す。登録できなかった時は nil を返す
func registerDarwinNotificationStateToken(notificationName: String) -> Int32? {
    var notifyToken: Int32 = 0
    // UInt32(...): notify_register_check は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
    guard notify_register_check(notificationName, &notifyToken) == UInt32(NOTIFY_STATUS_OK) else {
        return nil
    }
    return notifyToken
}

/// notifyToken の Darwin notification の状態の値に state を置き、notify_set_state の結果の status を返す。失敗しても例外は投げない
@discardableResult
func setDarwinNotificationState(notifyToken: Int32, state: UInt64) -> UInt32 {
    notify_set_state(notifyToken, state)
}

/// notifyToken の Darwin notification の状態の値を読み、notify_get_state の結果の status と、読んだ値を返す。
/// 読めなかった時の値は nil (0 を返すと、一度も値を置いていない状態と見分けられないため)
func readDarwinNotificationState(notifyToken: Int32) -> (status: UInt32, state: UInt64?) {
    var state: UInt64 = 0
    let status = notify_get_state(notifyToken, &state)
    // UInt32(...): notify_get_state は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
    return (status: status, state: status == UInt32(NOTIFY_STATUS_OK) ? state : nil)
}
