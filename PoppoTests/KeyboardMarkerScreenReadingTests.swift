import CoreGraphics
import Foundation
import Testing

@testable import Poppo

// Poppo のキーボードの印が映った映像を、取り込みの controller がどう扱うかを確かめる
// (印を画像から見つける処理そのものは PoppoTests/KeyboardMarkerDetectionTests.swift、描いた画面を通した確認は PoppoTests/ClosedLoopKeyboardSessionTests.swift)

/// 全面を 1 つの明るさ (gray) で塗り、上から topEdge (画像の高さを 1 とした位置) の所に Poppo のキーボードの印を描いた、幅 400・高さ 800 の画像を返す。
/// topEdge が nil の時は印を描かない
private func keyboardMarkerScreenImage(gray: CGFloat, topEdge: CGFloat?) throws -> CGImage {
    let width = 400
    let height = 800
    let context = try #require(
        CGColorSpace(name: CGColorSpace.sRGB).flatMap {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: $0, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        }
    )
    context.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    if let topEdge {
        for (index, isOn) in keyboardMarkerBits.enumerated() {
            let color = isOn ? keyboardMarkerOnColor : keyboardMarkerOffColor
            context.setFillColor(CGColor(srgbRed: color.red / 255, green: color.green / 255, blue: color.blue / 255, alpha: 1))
            context.fill(
                CGRect(
                    x: CGFloat(width) * (0.5 - keyboardMarkerWidthRatio / 2 + keyboardMarkerWidthRatio * CGFloat(index) / CGFloat(keyboardMarkerBits.count)),
                    // CGContext は下の端が原点。印の高さは 8 画素 (幅 400 の画像での 4 point)
                    y: CGFloat(height) * (1 - topEdge) - 8,
                    width: CGFloat(width) * keyboardMarkerWidthRatio / CGFloat(keyboardMarkerBits.count),
                    height: 8
                )
            )
        }
    }
    return try #require(context.makeImage())
}

/// 取り込みの controller に渡す、偽物の読む処理の記録
private final class KeyboardMarkerScreenReadingRecorder {
    /// 文字の読み取りが返す行
    var lines: [RecognizedTextLine] = []
    /// 翻訳に渡された原文。呼ばれた順
    var translatedTextBatches: [[String]] = []
    /// 画像をモデルに直接渡す読み取りに渡された画像の高さ (画素)。呼ばれた順
    var imageInputHeights: [Int] = []
    /// 読み取りの方法
    var chatReadingMethod = ChatReadingMethod.textRecognition
}

/// source と recorder をつないだ controller を作って返す。翻訳は原文の頭に「訳: 」を付けた文を返す
private func makeKeyboardMarkerScreenReadingController(
    source: FakeScreenCaptureSource,
    recorder: KeyboardMarkerScreenReadingRecorder,
    clock: TestClock,
    latestReadingFileURL: URL,
    diagnosticsFileURL: URL,
    // 何もしない: ほとんどのテストは、待ちに入る前に終わるか、待ちを時刻と関係なく終わらせる
    wait: @escaping @MainActor @Sendable (TimeInterval) async -> Void = { _ in }
) -> ScreenCaptureController {
    ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: latestReadingFileURL,
        diagnosticsFileURL: diagnosticsFileURL,
        readingHistoryDirectoryURL: nil,
        now: { clock.now },
        recognizeTextLines: { _ in recorder.lines },
        translateTexts: { texts, _ in
            recorder.translatedTextBatches.append(texts)
            return texts.map { "訳: \($0)" }
        },
        selectedReplyModel: { .onDevice },
        canGenerateReplies: { _ in false },
        generateReplyTexts: { _, _, _ in [] },
        selectedTranslationMethod: { .translationFramework },
        selectedTargetLanguage: { Locale.Language(identifier: "ja") },
        selectedChatPartnerRelationship: { nil },
        generateTranslationsAndReplies: { _, _, _, _ in ([], []) },
        selectedChatReadingMethod: { recorder.chatReadingMethod },
        readChatFromImage: { image, _, _, _ in
            recorder.imageInputHeights.append(image.height)
            return ([TranslatedMessage(originalText: "Are you free today?", translatedText: "今日空いてる？")], [], nil)
        },
        wait: wait
    )
}

/// 始まった読み取りと、見送った映像の扱いが、どちらも終わるまで待つ
private func waitUntilKeyboardMarkerReadingIsIdle(controller: ScreenCaptureController) async {
    while controller.readingTask != nil || controller.skippedFrameTask != nil {
        await controller.readingTask?.value
        await controller.skippedFrameTask?.value
    }
}

/// 印が映った画面では、印より下の行と、そのすぐ上の入力欄の行を翻訳に渡さず、キーボードを除いて読んだ回数を診断の記録に数えること。
/// 印が映っていない同じ行の画面では、すべての行が翻訳に渡り、回数は増えないこと
@Test func screenReadingExcludesLinesBelowKeyboardMarker() async throws {
    let source = FakeScreenCaptureSource()
    let recorder = KeyboardMarkerScreenReadingRecorder()
    recorder.lines = [
        RecognizedTextLine(text: "Are you free today?", boundingBox: CGRect(x: 0.08, y: 0.3, width: 0.5, height: 0.02)),
        // 印 (0.6) のすぐ上の入力欄の行
        RecognizedTextLine(text: "Typing a reply now", boundingBox: CGRect(x: 0.15, y: 0.56, width: 0.5, height: 0.02)),
        // キーボードの中の行
        RecognizedTextLine(text: "Sounds good, thanks!", boundingBox: CGRect(x: 0.08, y: 0.7, width: 0.5, height: 0.02)),
    ]
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let controller = makeKeyboardMarkerScreenReadingController(
        source: source,
        recorder: recorder,
        clock: clock,
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: temporaryFileURL()
    )
    controller.start()
    source.onEvent?(.started)

    let markerImage = try keyboardMarkerScreenImage(gray: 0.3, topEdge: 0.6)
    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1001)) { markerImage }
    await waitUntilKeyboardMarkerReadingIsIdle(controller: controller)

    #expect(recorder.translatedTextBatches == [["Are you free today?"]])
    #expect(controller.diagnostics?.reading.keyboardAreaExcludedCount == 1)

    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    let plainImage = try keyboardMarkerScreenImage(gray: 0.7, topEdge: nil)
    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1004)) { plainImage }
    await waitUntilKeyboardMarkerReadingIsIdle(controller: controller)

    // 印が無い画面では、入力欄の行とキーボードの中の行も翻訳に渡る (前に訳した発言は渡し直さないため、渡った原文をすべてつないで見る)
    #expect(recorder.translatedTextBatches.count == 2)
    #expect(recorder.translatedTextBatches.joined().joined(separator: "\n").contains("Typing a reply now"))
    #expect(recorder.translatedTextBatches.joined().joined(separator: "\n").contains("Sounds good, thanks!"))
    #expect(controller.diagnostics?.reading.keyboardAreaExcludedCount == 1)
}

/// 画像をモデルに直接渡す読み取りでは、印が映った画面は、印とそのすぐ上の入力欄より上だけを切り出した画像を渡すこと (キーボードの訳文と返信案と、打っている文をモデルに送らない)。
/// 印が映っていない画面は、画像をそのまま渡すこと
@Test func screenReadingPassesImageCroppedAboveKeyboardMarkerToImageInput() async throws {
    let source = FakeScreenCaptureSource()
    let recorder = KeyboardMarkerScreenReadingRecorder()
    recorder.chatReadingMethod = .imageInput
    recorder.lines = [RecognizedTextLine(text: "Are you free today?", boundingBox: CGRect(x: 0.08, y: 0.3, width: 0.5, height: 0.02))]
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let controller = makeKeyboardMarkerScreenReadingController(
        source: source,
        recorder: recorder,
        clock: clock,
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: temporaryFileURL()
    )
    controller.start()
    source.onEvent?(.started)

    let markerImage = try keyboardMarkerScreenImage(gray: 0.3, topEdge: 0.6)
    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1001)) { markerImage }
    await waitUntilKeyboardMarkerReadingIsIdle(controller: controller)
    // 読んだ行が前と同じ画面は読み直さないため、別の発言の画面にする
    recorder.lines = [RecognizedTextLine(text: "See you tomorrow", boundingBox: CGRect(x: 0.08, y: 0.3, width: 0.5, height: 0.02))]
    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    let plainImage = try keyboardMarkerScreenImage(gray: 0.7, topEdge: nil)
    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1004)) { plainImage }
    await waitUntilKeyboardMarkerReadingIsIdle(controller: controller)

    #expect(recorder.imageInputHeights.count == 2, "\(recorder.imageInputHeights)")
    // 高さ 800 の画像の、印 (0.6) から入力欄の 1 行ぶん (0.08) 上の位置は 416 画素。印の高さ (8 画素) ぶんの幅を見る
    #expect((408...416).contains(try #require(recorder.imageInputHeights.first)))
    #expect(recorder.imageInputHeights.last == 800)
}

/// 印が映った画面は、キーボードより上の行に、保存してある訳文が 2 つ以上映っていても、見送らずに読むこと
/// (印が映っていない画面では、同じ行は「キーボードが映っている」とみなして見送る)
@Test func screenReadingReadsMarkerFrameEvenWhenSavedTranslationsAppearAboveKeyboard() async throws {
    let source = FakeScreenCaptureSource()
    let recorder = KeyboardMarkerScreenReadingRecorder()
    recorder.lines = [
        RecognizedTextLine(text: "Are you free today?", boundingBox: CGRect(x: 0.08, y: 0.2, width: 0.5, height: 0.02)),
        RecognizedTextLine(text: "Yes, after lunch", boundingBox: CGRect(x: 0.55, y: 0.3, width: 0.37, height: 0.02)),
    ]
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let controller = makeKeyboardMarkerScreenReadingController(
        source: source,
        recorder: recorder,
        clock: clock,
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: temporaryFileURL()
    )
    controller.start()
    source.onEvent?(.started)
    let firstImage = try keyboardMarkerScreenImage(gray: 0.3, topEdge: nil)
    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1001)) { firstImage }
    await waitUntilKeyboardMarkerReadingIsIdle(controller: controller)
    #expect(recorder.translatedTextBatches.count == 1)

    // 保存してある訳文 2 つと、新しい発言 1 つが、キーボードより上に映った画面
    recorder.lines = [
        RecognizedTextLine(text: "訳: Are you free today?", boundingBox: CGRect(x: 0.08, y: 0.2, width: 0.5, height: 0.02)),
        RecognizedTextLine(text: "訳: Yes, after lunch", boundingBox: CGRect(x: 0.08, y: 0.3, width: 0.5, height: 0.02)),
        RecognizedTextLine(text: "See you tomorrow", boundingBox: CGRect(x: 0.08, y: 0.4, width: 0.5, height: 0.02)),
    ]
    clock.now = Date(timeIntervalSinceReferenceDate: 1004)
    let plainImage = try keyboardMarkerScreenImage(gray: 0.5, topEdge: nil)
    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1004)) { plainImage }
    await waitUntilKeyboardMarkerReadingIsIdle(controller: controller)
    #expect(recorder.translatedTextBatches.count == 1)

    clock.now = Date(timeIntervalSinceReferenceDate: 1007)
    let markerImage = try keyboardMarkerScreenImage(gray: 0.7, topEdge: 0.6)
    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1007)) { markerImage }
    await waitUntilKeyboardMarkerReadingIsIdle(controller: controller)
    #expect(recorder.translatedTextBatches.count == 2)
}

/// キーボードが出ている合図で止めている間、印が映っているかを見るために画像にするのは 2 秒に 1 回だけで、
/// 時計が戻った時 (前に見た時刻より前の映像が届いた時) は、待たずに見直すこと
@Test func screenReadingChecksKeyboardMarkerOncePerIntervalAndAgainWhenClockGoesBack() async throws {
    let source = FakeScreenCaptureSource()
    let recorder = KeyboardMarkerScreenReadingRecorder()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let controller = makeKeyboardMarkerScreenReadingController(
        source: source,
        recorder: recorder,
        clock: clock,
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: temporaryFileURL()
    )
    controller.start()
    source.onEvent?(.started)
    controller.handle(keyboardVisibilityEvent: .shown)
    var makeImageTimes: [TimeInterval] = []
    let plainImage = try keyboardMarkerScreenImage(gray: 0.3, topEdge: nil)
    for receivedAt in [1001, 1002, 1003.5, 995] {
        clock.now = Date(timeIntervalSinceReferenceDate: receivedAt)
        controller.handle(keyboardVisibilityEvent: .shown)
        source.onFrameImage?(Date(timeIntervalSinceReferenceDate: receivedAt)) {
            makeImageTimes.append(receivedAt)
            return plainImage
        }
    }
    controller.stop()
    await waitUntilKeyboardMarkerReadingIsIdle(controller: controller)

    #expect(makeImageTimes == [1001, 1003.5, 995])
    #expect(recorder.translatedTextBatches.isEmpty)
}

/// 「キーボードを除いて読んだ回数」の項目が無い診断の記録 (この項目を足す前のビルドが保存した記録) も読めて、回数は 0 になること。
/// ほかの項目は保存してあった値のまま読めること
@Test func screenReadingDiagnosticsDecodesRecordSavedBeforeKeyboardAreaExcludedCount() throws {
    var diagnostics = ScreenReadingDiagnostics()
    diagnostics.noMessagesCount = 3
    diagnostics.keyboardAreaExcludedCount = 5
    var savedObject = try #require(try JSONSerialization.jsonObject(with: try JSONEncoder().encode(diagnostics)) as? [String: Any])
    #expect(savedObject["keyboardAreaExcludedCount"] as? Int == 5)
    #expect(try JSONDecoder().decode(ScreenReadingDiagnostics.self, from: try JSONSerialization.data(withJSONObject: savedObject)) == diagnostics)

    savedObject["keyboardAreaExcludedCount"] = nil
    let decoded = try JSONDecoder().decode(ScreenReadingDiagnostics.self, from: try JSONSerialization.data(withJSONObject: savedObject))
    #expect(decoded.keyboardAreaExcludedCount == 0)
    #expect(decoded.noMessagesCount == 3)
}

/// キーボードが出ている合図で止めている間に、印が映った映像が、画像にする間隔の中に届いて見送られた時は、
/// 合図の時間切れ (最後の合図から 6 秒) を待たずに、画像にする間隔 (2 秒) の後に、キーボードを除いて読むこと
@Test func screenReadingReadsSkippedMarkerFrameWithoutWaitingForKeyboardPauseToEnd() async throws {
    let source = FakeScreenCaptureSource()
    let recorder = KeyboardMarkerScreenReadingRecorder()
    recorder.lines = [
        RecognizedTextLine(text: "Are you free today?", boundingBox: CGRect(x: 0.08, y: 0.3, width: 0.5, height: 0.02)),
        RecognizedTextLine(text: "Sounds good, thanks!", boundingBox: CGRect(x: 0.08, y: 0.7, width: 0.5, height: 0.02)),
    ]
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    var translatedAt: [Date] = []
    let controller = makeKeyboardMarkerScreenReadingController(
        source: source,
        recorder: recorder,
        clock: clock,
        latestReadingFileURL: temporaryFileURL(),
        diagnosticsFileURL: temporaryFileURL(),
        // 待った秒数だけ時計を進める
        wait: { seconds in
            clock.now = clock.now.addingTimeInterval(seconds)
        }
    )
    controller.start()
    source.onEvent?(.started)
    controller.handle(keyboardVisibilityEvent: .shown)

    // 1 枚目 (印なし) で印を確かめさせ、その 0.5 秒後 (確かめる間隔の中) に印のある映像を届ける
    let plainImage = try keyboardMarkerScreenImage(gray: 0.3, topEdge: nil)
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1001)) { plainImage }
    let markerImage = try keyboardMarkerScreenImage(gray: 0.7, topEdge: 0.6)
    clock.now = Date(timeIntervalSinceReferenceDate: 1001.5)
    source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1001.5)) {
        translatedAt.append(clock.now)
        return markerImage
    }
    await waitUntilKeyboardMarkerReadingIsIdle(controller: controller)

    #expect(recorder.translatedTextBatches == [["Are you free today?"]])
    // 画像にした時刻は、合図の時間切れ (1000 + 6 秒) より前
    #expect(try #require(translatedAt.last) < Date(timeIntervalSinceReferenceDate: 1006))
}

/// 画像をモデルに渡す時に切り出す範囲の下の端は、入力欄が 1 行の時は、印から入力欄の 1 行ぶん上。
/// 打った文が上に伸びている時は、伸びたぶんの一番上の行の上の端まで上がること。入力欄の上の発言は範囲に残ること
@Test func imageBottomEdgeAboveKeyboardExcludesGrownDraft() {
    let messageLine = RecognizedTextLine(text: "Are you free today?", boundingBox: CGRect(x: 0.08, y: 0.3, width: 0.5, height: 0.02))
    #expect(abs(imageBottomEdgeAboveKeyboard(lines: [messageLine], keyboardTopEdge: 0.6) - 0.52) < 0.0001)
    #expect(
        abs(
            imageBottomEdgeAboveKeyboard(
                lines: [
                    messageLine,
                    RecognizedTextLine(text: "That sounds like a good plan to me. I", boundingBox: CGRect(x: 0.15, y: 0.49, width: 0.6, height: 0.02)),
                    RecognizedTextLine(text: "can review the onboarding flow this", boundingBox: CGRect(x: 0.15, y: 0.515, width: 0.6, height: 0.02)),
                    RecognizedTextLine(text: "afternoon and send you my notes.", boundingBox: CGRect(x: 0.15, y: 0.54, width: 0.6, height: 0.02)),
                ],
                keyboardTopEdge: 0.6
            ) - 0.49
        ) < 0.0001
    )
}
