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
    try await withDisplayedView(
        rootView: KeyboardView(
            systemState: KeyboardSystemState(),
            replyGuidanceEditing: KeyboardReplyGuidanceEditing(),
            onSwitchKeyboard: {},
            onDismissKeyboard: {},
            latestReadingFileURL: nil,
            keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL,
            keyboardChatsFileURL: nil,
            keyboardScreensDirectoryURL: nil,
            keyboardReplyGuidanceRequestsDirectoryURL: nil,
            hasFullAccess: { hasFullAccess },
            onInsertText: { _ in },
            onRequestTranslation: { _, _, _ in false },
            onRequestScreenTranslationOverlay: { _ in false },
            onRequestScreenCropRange: { _, _, _ in false },
            onTranslationOutcome: { _ in },
            onSaveReplyGuidance: { _, _ in false }
        ),
        size: CGSize(width: 393, height: keyboardPanelHeight)
    ) { view in
        #expect(try await showsFullAccessGuide(keyboardView: view))

        hasFullAccess = true
        try await waitForFullAccessGuide(isShown: false, keyboardView: view)

        hasFullAccess = false
        try await waitForFullAccessGuide(isShown: true, keyboardView: view)
    }
}
