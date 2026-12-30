import CoreGraphics
import Foundation

/// 開発者メニューで選んだキーボードの板の高さ (pt) を置くファイルの場所を返す。本体アプリが書き、キーボードが読む App Group の共有コンテナの中にある。
/// App Group を使えない時 (署名していないビルド等) は nil を返す
func keyboardPanelHeightFileURL() -> URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?
        .appendingPathComponent("keyboard-panel-height.json")
}

/// 開発者メニューで選べるキーボードの板の高さの範囲 (pt)
// 280: 返信案が 2 つ見える高さ。600: 高さ 874pt の画面 (iPhone 17) で、上に入力欄と発言が 2 つほど残る高さ。実機で見比べるための幅で、どちらも見積もり
nonisolated let keyboardPanelHeightRange: ClosedRange<CGFloat> = 280...600

/// fileURL から、開発者メニューで選んだキーボードの板の高さを読み込み、選べる範囲 (keyboardPanelHeightRange) に収めて返す。ファイルが無い・読めない時は nil
nonisolated func loadKeyboardPanelHeight(fileURL: URL) -> CGFloat? {
    (try? Data(contentsOf: fileURL))
        .flatMap { try? JSONDecoder().decode(Double.self, from: $0) }
        .map { min(max(CGFloat($0), keyboardPanelHeightRange.lowerBound), keyboardPanelHeightRange.upperBound) }
}

/// fileURL の、開発者メニューで選んだキーボードの板の高さを消す (選んでいない状態に戻す)。ファイルが無い時は何もしない。消せない時はエラーを投げる
nonisolated func removeKeyboardPanelHeight(fileURL: URL) throws {
    if FileManager.default.fileExists(atPath: fileURL.path) {
        try FileManager.default.removeItem(at: fileURL)
    }
}

/// 画面の高さのうち、キーボードの板に使わずに残す高さ (pt)。システムがキーボードの板の上下に置く余白と帯、チャットアプリの上のバー、入力欄が入る。
/// 244: 板の高さの上限が 600pt だった時に、高さ 844pt の画面 (iPhone 16e) で板が 600pt のままになる、いちばん大きい値として決めた
/// (上限の keyboardPanelHeight を下げた後は、上限にこの値を足した高さより低い画面で板が下がる)。高さ 844pt の画面では、システムの余白と帯 (93pt。iPhone 17 の simulator での実測:
/// https://github.com/bannzai/poppo/pull/93 ) を引いた 151pt に、上のバー (ステータスバーと合わせて約 91pt) と 1 行の入力欄 (約 50pt) が収まる見積もり。
/// 高さ 667pt の画面 (iPhone SE) では板が 423pt になり、入力欄が見えると分かっている 440pt ( https://github.com/bannzai/poppo/issues/265 ) より低い
nonisolated let keyboardPanelReservedScreenHeight: CGFloat = 244

/// 高さ screenHeight (pt) の画面で、入力欄がキーボードの上に見えるように決めた板の高さ (pt) を返す。上限は、isExpanded (利用者が板を高くしているか) が
/// false の時は keyboardPanelHeight、true の時は keyboardPanelExpandedHeight。画面の高さが足りない時は keyboardPanelReservedScreenHeight を残した高さまで下げ、
/// 選べる範囲の下の端 (keyboardPanelHeightRange) より低くはしない (横向きのように画面がとても低い時も、返信案を選べる高さを残すため)。
/// screenHeight が nil (画面がまだ分からない) の時は上限を返す
func keyboardPanelHeightLimitedByScreen(screenHeight: CGFloat?, isExpanded: Bool) -> CGFloat {
    // nil の時は .infinity: 画面が分からない間は、下げる根拠が無いため、上限のままにする
    min(
        max((screenHeight ?? .infinity) - keyboardPanelReservedScreenHeight, keyboardPanelHeightRange.lowerBound),
        isExpanded ? keyboardPanelExpandedHeight : keyboardPanelHeight)
}

/// 高さ screenHeight (pt。分からない時は nil) の画面で、利用者が板の高さを切り替えられるか (高くした時と、していない時で、板に使う高さが違うか) を返す。
/// 画面が低くてどちらも同じ高さまで下がる時と、開発者メニューで高さを選んでいる時 (fileURL に高さがある) は false (切り替えるボタンを出さない)
func canToggleKeyboardPanelHeight(fileURL: URL?, screenHeight: CGFloat?) -> Bool {
    keyboardPanelHeightInUse(fileURL: fileURL, screenHeight: screenHeight, isExpanded: true)
        != keyboardPanelHeightInUse(fileURL: fileURL, screenHeight: screenHeight, isExpanded: false)
}

/// 利用者が板を高くしている時の、板の高さの上限 (pt)。
/// 600: owner が実機 (ビルド 30) で見て、画面を読むのにちょうどよいとした高さ。入力欄がほとんど隠れてキーボードを閉じにくいため、ふだんは keyboardPanelHeight にし、
/// 高くした時は、上の段の閉じるボタンで閉じる
nonisolated let keyboardPanelExpandedHeight: CGFloat = 600

/// 高さ screenHeight (pt。分からない時は nil) の画面で、キーボードの板に使う高さ (pt) を返す。isExpanded は利用者が板を高くしているか。開発者メニューのあるビルドで、fileURL に開発者メニューで選んだ高さが
/// ある時はその高さ (見比べるために選んだ値のため、画面の高さでは下げない)、ほか (選んでいない・fileURL が nil (App Group を使えない)・開発者メニューの無いビルド) は、
/// 画面の高さと isExpanded から決めた高さ (keyboardPanelHeightLimitedByScreen(screenHeight:isExpanded:))。
/// 開発者メニューの無いビルドでは、前のビルドで選んだ高さが端末に残っていても読まない (直す画面が無いため)
func keyboardPanelHeightInUse(fileURL: URL?, screenHeight: CGFloat?, isExpanded: Bool) -> CGFloat {
    #if DEBUG
    fileURL.flatMap { loadKeyboardPanelHeight(fileURL: $0) } ?? keyboardPanelHeightLimitedByScreen(screenHeight: screenHeight, isExpanded: isExpanded)
    #else
    keyboardPanelHeightLimitedByScreen(screenHeight: screenHeight, isExpanded: isExpanded)
    #endif
}

/// 開発者メニューで選んだキーボードの板の高さ (height) を fileURL に書く。何度呼んでも、最後に渡した値が残る。書けない時はエラーを投げる
nonisolated func saveKeyboardPanelHeight(height: CGFloat, fileURL: URL) throws {
    try JSONEncoder().encode(Double(height)).write(to: fileURL, options: .atomic)
}
