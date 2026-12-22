import SwiftUI
import Testing
import UIKit
@testable import Poppo

/// TranslationLanguageDownloadBar を日本語で画面の下端に置いた様子。本体アプリの置き方 (safeAreaInset) と同じにする
private struct DownloadBarScreen: View {
    /// 文字の大きさの設定
    let dynamicTypeSize: DynamicTypeSize
    /// 取り込み中の帯を下に並べるか
    let isCapturing: Bool

    var body: some View {
        Color.white
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    TranslationLanguageDownloadBar(
                        source: Locale.Language(identifier: "en"),
                        target: Locale.Language(identifier: "ja"),
                        finishDownload: {}
                    )
                    if isCapturing {
                        ScreenCaptureCapturingBar(failedToStop: false, stop: {})
                    }
                }
            }
            .environment(\.locale, Locale(identifier: "ja"))
            .environment(\.dynamicTypeSize, dynamicTypeSize)
    }
}

/// view とその中の view から、上下に送れる UIScrollView を探して返す。無ければ nil を返す
private func verticalScrollView(view: UIView) -> UIScrollView? {
    if let scrollView = view as? UIScrollView, scrollView.contentSize.height > scrollView.bounds.height {
        return scrollView
    }
    return view.subviews.lazy.compactMap { verticalScrollView(view: $0) }.first
}

/// view を今の見た目のまま画像にし、写っている文字を上から順の行で返す
private func recognizedTexts(view: UIView) async throws -> [String] {
    let format = UIGraphicsImageRendererFormat()
    // 2: iPhone SE の画面の倍率
    format.scale = 2
    return try await recognizeTextLines(
        image: try #require(
            UIGraphicsImageRenderer(size: view.bounds.size, format: format).image { _ in
                view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
            }.cgImage
        )
    ).sorted { $0.boundingBox.midY < $1.boundingBox.midY }.map(\.text)
}

/// 帯を size の大きさの画面に出し、開いた直後に読める行 (initial) と、文を下端まで送った後に読める行 (scrolled。送れない時は nil) を返す
private func readDownloadBar(size: CGSize, dynamicTypeSize: DynamicTypeSize, isCapturing: Bool) async throws -> (initial: [String], scrolled: [String]?) {
    let hostingController = UIHostingController(rootView: DownloadBarScreen(dynamicTypeSize: dynamicTypeSize, isCapturing: isCapturing))
    hostingController.safeAreaRegions = []
    let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
    window.frame = CGRect(origin: .zero, size: size)
    window.rootViewController = hostingController
    window.overrideUserInterfaceStyle = .light
    window.isHidden = false
    defer {
        window.isHidden = true
        window.rootViewController = nil
    }
    hostingController.view.frame = window.bounds
    hostingController.view.layoutIfNeeded()
    let initial = try await recognizedTexts(view: hostingController.view)
    guard let scrollView = verticalScrollView(view: hostingController.view) else {
        return (initial, nil)
    }
    scrollView.setContentOffset(CGPoint(x: 0, y: scrollView.contentSize.height - scrollView.bounds.height), animated: false)
    hostingController.view.layoutIfNeeded()
    return (initial, try await recognizedTexts(view: hostingController.view))
}

/// 文字を最大の大きさにした iPhone SE の画面 (375 x 667 から上の戻るボタンの帯などを除いた高さ) で、見出しから説明の文の終わりまで読めて、
/// ボタンは文を送る前から見えていること。取り込み中の帯が並んで使える高さが減っても、同じく終わりまで読めること
@Test(.timeLimit(.minutes(1)), arguments: [false, true])
func downloadBarShowsWholeExplanationAtLargestTextOnSmallScreen(isCapturing: Bool) async throws {
    let texts = try await readDownloadBar(
        size: CGSize(width: 375, height: 580),
        dynamicTypeSize: .accessibility5,
        isCapturing: isCapturing
    )

    // 取り込み中の帯が並ぶと全文は収まらない。送れない時は、帯が画面の上へはみ出して見出しから読めなくなっている
    #expect(!isCapturing || texts.scrolled != nil, "\(texts)")
    #expect(texts.initial.joined().contains("翻訳用の言語"), "\(texts)")
    #expect((texts.scrolled ?? texts.initial).joined().contains("ください"), "\(texts)")
    // この幅と文字の大きさでは、説明の文の「ダウンロード」は行の途中で折り返す。1 行に「ダウンロード」が並ぶのはボタンの文だけになる
    #expect(texts.initial.contains { $0.contains("ダウンロード") }, "\(texts)")
    #expect(texts.initial.joined().contains("停止") == isCapturing, "\(texts)")
}

/// 標準の文字の大きさでは、画面の最も小さい端末でも大きい端末でも、送らずに文の終わりとボタンが見えていること
@Test(.timeLimit(.minutes(1)), arguments: [CGSize(width: 375, height: 667), CGSize(width: 440, height: 956)])
func downloadBarDoesNotScrollAtStandardText(size: CGSize) async throws {
    let texts = try await readDownloadBar(size: size, dynamicTypeSize: .large, isCapturing: false)

    #expect(texts.scrolled == nil, "\(texts)")
    #expect(texts.initial.joined().contains("ください"), "\(texts)")
    #expect(texts.initial.last?.contains("ダウンロード") == true, "\(texts)")
}
