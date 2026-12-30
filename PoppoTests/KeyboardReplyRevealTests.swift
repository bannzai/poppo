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

/// 画面の上での範囲が screenFrame の要素が、keyboardView の左右の真ん中にあるか (今見えている 1 枚の画面のものか) を返す
private func isInShownPage(screenFrame: CGRect, keyboardView: UIView) -> Bool {
    // 1: 横に送り終えた位置の端数の誤差
    abs(screenFrame.midX - UIAccessibility.convertToScreenCoordinates(keyboardView.bounds, in: keyboardView).midX) < 1
}

/// keyboardView で今見えている 1 枚の画面の、上下に送る UIScrollView を返す。無い時は nil
private func shownPageScrollView(keyboardView: UIView) -> UIScrollView? {
    scrollViews(view: keyboardView, isVertical: true).first {
        isInShownPage(screenFrame: UIAccessibility.convertToScreenCoordinates($0.bounds, in: $0), keyboardView: keyboardView)
    }
}

/// scrollView が下の端まで送られているかを返す
private func isScrolledToBottom(scrollView: UIScrollView) -> Bool {
    // 1: 送り終えた位置の端数の誤差
    scrollView.contentOffset.y >= scrollView.contentSize.height - scrollView.bounds.height - 1
}

/// element とその中の読み上げの要素から、読み上げの文 (accessibilityLabel) が label のものをすべて返す
private func accessibilityElements(element: NSObject, label: String) -> [NSObject] {
    // ?? []: 中に要素の無いものは、自分だけを調べる
    (element.accessibilityLabel == label ? [element] : [])
        + ((element.accessibilityElements ?? []).compactMap { $0 as? NSObject } + ((element as? UIView)?.subviews ?? []))
        .flatMap { accessibilityElements(element: $0, label: label) }
}

/// UI の自動操作の設定を入れて operation を呼び、終わったら元の値に戻す。設定を入れないと SwiftUI の読み上げの要素が作られず、
/// ボタンを押せない (iOS 27 の simulator で、設定を入れる前は 0 個で、入れた後に作られることを確かめた)。
/// 公開の API が無いため、テストの中だけで libAccessibility の関数を名前で呼ぶ
private func withAccessibilityAutomation(operation: () async throws -> Void) async throws {
    let library = try #require(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW))
    let setAutomationEnabled = unsafeBitCast(
        try #require(dlsym(library, "_AXSSetAutomationEnabled")), to: (@convention(c) (Int32) -> Void).self)
    let wasEnabled = unsafeBitCast(try #require(dlsym(library, "_AXSAutomationEnabled")), to: (@convention(c) () -> Int32).self)()
    setAutomationEnabled(1)
    defer { setAutomationEnabled(wasEnabled) }
    try await operation()
}

/// condition が true になるまで待つ。ならないままの時は、呼び出し側のテストの制限時間で落ちる
private func wait(condition: () -> Bool) async throws {
    while !condition() {
        // 20 ミリ秒: 画面の更新に main thread を空ける間隔
        try await Task.sleep(for: .milliseconds(20))
    }
}

/// keyboardView で今見えている画面の「返信を書く」を返す。まだ読み上げの要素が作られていない時は nil
private func shownWriteReplyButton(keyboardView: UIView) -> NSObject? {
    // 端末の言語の訳で出るため、画面と同じ Bundle の訳で探す
    accessibilityElements(element: keyboardView, label: String(localized: "Write a reply", bundle: .main)).first {
        isInShownPage(screenFrame: $0.accessibilityFrame, keyboardView: keyboardView)
    }
}

/// keyboardView で今見えている画面の「返信を書く」が出るのを待って押す
private func pressWriteReply(keyboardView: UIView) async throws {
    try await wait { shownWriteReplyButton(keyboardView: keyboardView) != nil }
    #expect(try #require(shownWriteReplyButton(keyboardView: keyboardView)).accessibilityActivate())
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
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardView(
                systemState: KeyboardSystemState(),
                onSwitchKeyboard: {},
                latestReadingFileURL: nil,
                keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL,
                keyboardChatsFileURL: nil,
                keyboardScreensDirectoryURL: directoryURL,
                keyboardReplyGuidanceRequestsDirectoryURL: nil,
                hasFullAccess: { true },
                onInsertText: { _ in },
                onRequestTranslation: { _, _, _ in
                    requestCount += 1
                    return false
                },
                onRequestScreenTranslationOverlay: { _ in false },
                onRequestScreenCropRange: { _, _, _ in false },
                onTranslationOutcome: { _ in },
                onSaveReplyGuidance: { _, _ in false }
            ),
            // 393: iPhone 16 の画面の幅 (pt)。画像がこの幅いっぱいに出て、中身がキーボードの高さに収まらず、下へ送る余地ができる
            size: CGSize(width: 393, height: keyboardPanelHeight)
        ) { view in
            try await wait { shownPageScrollView(keyboardView: view) != nil }
            let firstPageScrollView = try #require(shownPageScrollView(keyboardView: view))
            #expect(!isScrolledToBottom(scrollView: firstPageScrollView))
            try await pressWriteReply(keyboardView: view)
            try await wait { isScrolledToBottom(scrollView: firstPageScrollView) }

            let pagerScrollView = try #require(scrollViews(view: view, isVertical: false).first)
            // 指で送ったことを delegate に知らせる: 位置を変えるだけでは、SwiftUI の scrollPosition が見ている画面の番号を更新しない (iOS 27 の simulator で確かめた)
            pagerScrollView.delegate?.scrollViewWillBeginDragging?(pagerScrollView)
            pagerScrollView.setContentOffset(CGPoint(x: pagerScrollView.bounds.width, y: 0), animated: false)
            pagerScrollView.delegate?.scrollViewDidEndDragging?(pagerScrollView, willDecelerate: false)
            // ?? false: 真ん中に画面が無い間 (横に送っている途中) は、まだ替わっていないとして待つ
            try await wait { shownPageScrollView(keyboardView: view).map { $0 !== firstPageScrollView } ?? false }
            let secondPageScrollView = try #require(shownPageScrollView(keyboardView: view))
            // 1.5 秒: キーボードが 1 秒ごとに表示を更新するのを 1 回以上挟んでも、送られないことを見る
            try await Task.sleep(for: .milliseconds(1500))
            #expect(!isScrolledToBottom(scrollView: secondPageScrollView))
            try await pressWriteReply(keyboardView: view)
            try await wait { isScrolledToBottom(scrollView: secondPageScrollView) }
            #expect(requestCount == 2)
        }
    }
}
