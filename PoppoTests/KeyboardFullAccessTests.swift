import SwiftUI
import Testing
import UIKit

@testable import Poppo

// キーボードの画面 (KeyboardView) を作り直さなくても、フルアクセスの許可の変更が表示に反映されることを確かめる

/// keyboardView に写っている文字に、フルアクセスを許可する案内の文があるかを返す
private func showsFullAccessGuide(keyboardView: UIView) async throws -> Bool {
    // 案内の訳はキーボード拡張の String Catalog だけにあり、本体アプリの上で動くテストでは英語の原文で出る
    try await recognizedLines(view: keyboardView).contains { $0.text.contains("Full Access is needed") }
}

/// keyboardView の案内の有無が isShown になるまで待つ。ならないままの時は、呼び出し側のテストの制限時間で落ちる
private func waitForFullAccessGuide(isShown: Bool, keyboardView: UIView) async throws {
    while try await showsFullAccessGuide(keyboardView: keyboardView) != isShown {
        // 100 ミリ秒: 表示の更新の間隔 (1 秒) より短く、画面の更新に main thread を空ける間隔
        try await Task.sleep(for: .milliseconds(100))
    }
}

/// 取り込み中に、キーボードを出したままフルアクセスの許可が変わると、許可した時は案内が消え、取り消した時は案内がまた出ること
@Test(.timeLimit(.minutes(1))) func keyboardViewFollowsFullAccessChangeWithoutRecreatingView() async throws {
    let keyboardCaptureStatusFileURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: keyboardCaptureStatusFileURL) }
    try save(
        keyboardCaptureStatus: KeyboardCaptureStatus(
            captureStartedAt: Date(),
            receivedTranslationRequestNumber: nil,
            handledTranslationRequestNumber: nil,
            handledTranslationRequestFailure: nil
        ),
        fileURL: keyboardCaptureStatusFileURL
    )
    var hasFullAccess = false
    let hostingController = UIHostingController(
        rootView: KeyboardView(
            needsInputModeSwitchKey: false,
            onSwitchKeyboard: {},
            latestReadingFileURL: nil,
            keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL,
            keyboardChatsFileURL: nil,
            keyboardScreensDirectoryURL: nil,
            hasFullAccess: { hasFullAccess },
            onInsertText: { _ in },
            onRequestTranslation: { _, _, _ in false },
            onRequestScreenTranslationOverlay: { _ in false },
            onTranslationOutcome: { _ in }
        )
    )
    hostingController.safeAreaRegions = []
    let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
    window.frame = CGRect(origin: .zero, size: CGSize(width: 393, height: keyboardPanelHeight))
    window.rootViewController = hostingController
    window.overrideUserInterfaceStyle = .light
    window.isHidden = false
    defer {
        window.isHidden = true
        window.rootViewController = nil
    }
    hostingController.view.frame = window.bounds
    hostingController.view.layoutIfNeeded()
    #expect(try await showsFullAccessGuide(keyboardView: hostingController.view))

    hasFullAccess = true
    try await waitForFullAccessGuide(isShown: false, keyboardView: hostingController.view)

    hasFullAccess = false
    try await waitForFullAccessGuide(isShown: true, keyboardView: hostingController.view)
}
