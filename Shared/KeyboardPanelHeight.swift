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

/// 開発者メニューで選んだキーボードの板の高さ (height) を fileURL に書く。何度呼んでも、最後に渡した値が残る。書けない時はエラーを投げる
nonisolated func saveKeyboardPanelHeight(height: CGFloat, fileURL: URL) throws {
    try JSONEncoder().encode(Double(height)).write(to: fileURL, options: .atomic)
}
