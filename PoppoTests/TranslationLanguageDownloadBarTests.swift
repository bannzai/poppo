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

/// view を今の見た目のまま画像にし、写っている文字の行を上から順に返す
func recognizedLines(view: UIView) async throws -> [RecognizedTextLine] {
    let format = UIGraphicsImageRendererFormat()
    // 2: iPhone SE の画面の倍率
    format.scale = 2
    return try await recognizeTextLines(
        image: try #require(
            UIGraphicsImageRenderer(size: view.bounds.size, format: format).image { _ in
                view.drawHierarchy(in: view.bounds, afterScreenUpdates: true)
            }.cgImage
        )
    ).sorted { $0.boundingBox.midY < $1.boundingBox.midY }
}

/// rootView を size の大きさのライトモードの window に出し、出ている間に operation へその view を渡して呼ぶ。operation が終わると window を片付ける
func withDisplayedView<Output>(rootView: some View, size: CGSize, operation: (UIView) async throws -> Output) async throws -> Output {
    let hostingController = UIHostingController(rootView: rootView)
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
    return try await operation(hostingController.view)
}

/// 帯を size の大きさの画面に出し、開いた直後に読める行 (initial) と、文を下端まで送った後に読める行 (scrolled。送れない時は nil) を返す
private func readDownloadBar(size: CGSize, dynamicTypeSize: DynamicTypeSize, isCapturing: Bool) async throws -> (initial: [RecognizedTextLine], scrolled: [RecognizedTextLine]?) {
    try await withDisplayedView(rootView: DownloadBarScreen(dynamicTypeSize: dynamicTypeSize, isCapturing: isCapturing), size: size) { view in
        let initial = try await recognizedLines(view: view)
        guard let scrollView = verticalScrollView(view: view) else {
            return (initial, nil)
        }
        scrollView.setContentOffset(CGPoint(x: 0, y: scrollView.contentSize.height - scrollView.bounds.height), animated: false)
        view.layoutIfNeeded()
        return (initial, try await recognizedLines(view: view))
    }
}

/// 文字を最大の大きさにした iPhone SE の画面 (375 x 667 から上の戻るボタンの帯などを除いた高さ) で、見出しから説明の文の終わりまで読めて、
/// ボタンは文を送る前から見えていること。取り込み中の帯が並んで使える高さが減っても、同じく終わりまで読めること
@Test(.timeLimit(.minutes(1)), arguments: [false, true])
func downloadBarShowsWholeExplanationAtLargestTextOnSmallScreen(isCapturing: Bool) async throws {
    let lines = try await readDownloadBar(
        size: CGSize(width: 375, height: 580),
        dynamicTypeSize: .accessibility5,
        isCapturing: isCapturing
    )

    // 取り込み中の帯が並ぶと全文は収まらない。送れない時は、帯が画面の上へはみ出して見出しから読めなくなっている
    #expect(!isCapturing || lines.scrolled != nil, "\(lines)")
    #expect(lines.initial.map(\.text).joined().contains("翻訳用の言語"), "\(lines)")
    #expect((lines.scrolled ?? lines.initial).map(\.text).joined().contains("ください"), "\(lines)")
    // この幅と文字の大きさでは、説明の文の「ダウンロード」は行の途中で折り返す。1 行に「ダウンロード」が並ぶのはボタンの文だけになる
    #expect(lines.initial.contains { $0.text.contains("ダウンロード") }, "\(lines)")
    #expect(lines.initial.map(\.text).joined().contains("停止") == isCapturing, "\(lines)")
}

/// 標準の文字の大きさでは、画面の最も小さい端末でも大きい端末でも、送らずに文の終わりとボタンが見えていて、
/// 帯が中身の高さのまま画面の下端に収まっていること
@Test(.timeLimit(.minutes(1)), arguments: [CGSize(width: 375, height: 667), CGSize(width: 440, height: 956)])
func downloadBarDoesNotScrollAtStandardText(size: CGSize) async throws {
    let lines = try await readDownloadBar(size: size, dynamicTypeSize: .large, isCapturing: false)

    #expect(lines.scrolled == nil, "\(lines)")
    // ScrollView は渡された高さいっぱいに広がる。送る形が選ばれると、帯が画面全体に広がって見出しが画面の上端へ移る
    // 0.5: 見出しが画面の下半分にあること。標準の文字の帯は画面の高さの 3 割に満たない
    #expect(try #require(lines.initial.first).boundingBox.minY > 0.5, "\(lines)")
    #expect(lines.initial.map(\.text).joined().contains("ください"), "\(lines)")
    #expect(lines.initial.last?.text.contains("ダウンロード") == true, "\(lines)")
}
