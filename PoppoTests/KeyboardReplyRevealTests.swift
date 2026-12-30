import SwiftUI
import Testing
import UIKit

@testable import Poppo

// キーボードの画面 (KeyboardView) で「返信を書く」を押し、頼みの結果とボタンが見える所まで自動で送られることを確かめる

/// view とその中の view から、向きの合う UIScrollView をすべて返す。isVertical が true の時は中身が上下に、false の時は左右に収まらないもの
private func scrollViews(view: UIView, isVertical: Bool) -> [UIScrollView] {
    let descendantScrollViews = view.subviews.flatMap { scrollViews(view: $0, isVertical: isVertical) }
    guard let scrollView = view as? UIScrollView,
        isVertical ? scrollView.contentSize.height > scrollView.bounds.height : scrollView.contentSize.width > scrollView.bounds.width
    else {
        return descendantScrollViews
    }
    return [scrollView] + descendantScrollViews
}

/// keyboardView で今見えている 1 枚の画面の、上下に送る UIScrollView を返す。無い時は nil
private func shownPageScrollView(keyboardView: UIView) -> UIScrollView? {
    scrollViews(view: keyboardView, isVertical: true).first {
        // 1: 横に送り終えた位置の端数の誤差
        abs($0.convert($0.bounds, to: keyboardView).midX - keyboardView.bounds.midX) < 1
    }
}

/// scrollView が下の端まで送られているかを返す
private func isScrolledToBottom(scrollView: UIScrollView) -> Bool {
    // 1: 送り終えた位置の端数の誤差
    scrollView.contentOffset.y >= scrollView.contentSize.height - scrollView.bounds.height - 1
}

/// element とその中の読み上げの要素から、accessibilityIdentifier が identifier のものをすべて返す
private func accessibilityElements(element: NSObject, identifier: String) -> [NSObject] {
    // ?? []: 中に要素の無いものは、自分だけを調べる
    ((element as? UIAccessibilityIdentification)?.accessibilityIdentifier == identifier ? [element] : [])
        + ((element.accessibilityElements ?? []).compactMap { $0 as? NSObject } + ((element as? UIView)?.subviews ?? []))
        .flatMap { accessibilityElements(element: $0, identifier: identifier) }
}

/// condition が true になるまで待つ。ならないままの時は、呼び出し側のテストの制限時間で落ちる
private func wait(condition: () -> Bool) async throws {
    while !condition() {
        // 20 ミリ秒: 画面の更新に main thread を空ける間隔
        try await Task.sleep(for: .milliseconds(20))
    }
}

/// keyboardView で今見えている画面の「返信を書く」を押す
private func pressWriteReply(keyboardView: UIView) throws {
    #expect(
        try #require(
            accessibilityElements(element: keyboardView, identifier: "keyboard_write_reply").first {
                // 1: 横に送り終えた位置の端数の誤差
                abs($0.accessibilityFrame.midX - UIAccessibility.convertToScreenCoordinates(keyboardView.bounds, in: keyboardView).midX) < 1
            }
        ).accessibilityActivate())
}

/// 画面 A で「返信を書く」を押して頼みを送れなかった後、画面 B に移ってもう一度押して同じく送れなかった時に、画面 B が下の端まで自動で送られること。
/// 画面 B に移っただけでは送られないこと
@Test(.timeLimit(.minutes(1))) func keyboardScreenIsScrolledToReplyResultWhenRequestIsNotSentAgainOnAnotherScreen() async throws {
    let directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directoryURL) }
    try JSONEncoder().encode([KeyboardScreen(number: 1, capturedAt: Date()), KeyboardScreen(number: 2, capturedAt: Date())])
        .write(to: keyboardScreensListFileURL(directoryURL: directoryURL))
    let keyboardCaptureStatusFileURL = directoryURL.appendingPathComponent("keyboard-capture-status.json")
    try save(
        keyboardCaptureStatus: KeyboardCaptureStatus(
            captureStartedAt: Date(),
            receivedTranslationRequestNumber: nil,
            handledTranslationRequestNumber: nil,
            handledTranslationRequestFailure: nil
        ),
        fileURL: keyboardCaptureStatusFileURL
    )
    var requestCount = 0
    try await withDisplayedView(
        rootView: KeyboardView(
            systemState: KeyboardSystemState(),
            onSwitchKeyboard: {},
            latestReadingFileURL: nil,
            keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL,
            keyboardChatsFileURL: nil,
            keyboardScreensDirectoryURL: directoryURL,
            hasFullAccess: { true },
            onInsertText: { _ in },
            onRequestTranslation: { _, _, _ in
                requestCount += 1
                return false
            },
            onRequestScreenTranslationOverlay: { _ in false },
            onRequestScreenCropRange: { _, _, _ in false },
            onTranslationOutcome: { _ in }
        ),
        size: CGSize(width: 393, height: keyboardPanelHeight)
    ) { view in
        try await wait { shownPageScrollView(keyboardView: view) != nil }
        let firstPageScrollView = try #require(shownPageScrollView(keyboardView: view))
        #expect(!isScrolledToBottom(scrollView: firstPageScrollView))
        try pressWriteReply(keyboardView: view)
        try await wait { isScrolledToBottom(scrollView: firstPageScrollView) }

        let pagerScrollView = try #require(scrollViews(view: view, isVertical: false).first)
        pagerScrollView.setContentOffset(CGPoint(x: pagerScrollView.bounds.width, y: 0), animated: false)
        try await wait { shownPageScrollView(keyboardView: view).map { $0 !== firstPageScrollView } ?? false }
        let secondPageScrollView = try #require(shownPageScrollView(keyboardView: view))
        // 1.5 秒: キーボードが 1 秒ごとに表示を更新するのを 1 回以上挟んでも、送られないことを見る
        try await Task.sleep(for: .milliseconds(1500))
        #expect(!isScrolledToBottom(scrollView: secondPageScrollView))
        try pressWriteReply(keyboardView: view)
        try await wait { isScrolledToBottom(scrollView: secondPageScrollView) }
        #expect(requestCount == 2)
    }
}
