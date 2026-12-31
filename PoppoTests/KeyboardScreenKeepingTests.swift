import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Testing

@testable import Poppo

// 取り込みの controller が、大きく変わった画面をキーボードに並べるために残す流れと、翻訳を頼まれた時にキーボードで選ばれた画面を読む流れを確かめる
// (残す・比べる・発言をまとめる処理そのものは PoppoTests/KeyboardScreenTests.swift)

/// 取り込みの controller に渡す、偽物の読む処理の記録。画面は、全面を塗った明るさで見分ける
private final class KeyboardScreenKeepingRecorder {
    /// 文字の読み取りが返す行を、画面の明るさ (全面を塗った明るさ。0〜255) ごとに持つ
    var linesByLuminance: [Int: [RecognizedTextLine]] = [:]
    /// 文字の読み取りが失敗する画面の明るさ (linesByLuminance の key)
    var failingLuminances: Set<Int> = []
    /// 翻訳が投げるエラー。nil の時は、渡された文の頭に「訳: 」を付けて返す
    var translationError: (any Error)?
    /// アプリ全体で訳す先として選ばれている言語 (controller が、訳すたびに読む)
    var targetLanguage = Locale.Language(identifier: "ja")
    /// 訳文を重ねた画像を、利用者に頼まれる前に作っておくか (controller が、作っておくかを決めるたびに読む)
    var prefetchesScreenTranslationOverlays = false
    /// 残した画面から求めた、途切れた発言を外す位置 (controller が、画面を残した後に、訳す範囲を決めるために読む)。どちらも nil の時は外さない
    var cutOffMessageEdges: (top: CGFloat?, bottom: CGFloat?) = (nil, nil)
    /// 途切れた発言を外す位置を求める処理を、openCutOffMessageEdges() が呼ばれるまで待たせるか (画面を残した後の、訳す範囲を決めている途中の状態を作るため)
    var holdsCutOffMessageEdges = false
    /// 待たせている、途切れた発言を外す位置を求める処理を再開する処理。待たせた順
    private(set) var heldCutOffMessageEdgeContinuations: [CheckedContinuation<Void, Never>] = []

    /// 途切れた発言を外す位置を求める処理に渡された、Poppo のキーボードの板の上の端。渡された順
    private(set) var cutOffMessageEdgeKeyboardTopEdges: [CGFloat?] = []

    /// keyboardTopEdge を控え、holdsCutOffMessageEdges が true の時は openCutOffMessageEdges() が呼ばれるまで待ってから、cutOffMessageEdges を返す
    func recognizeCutOffMessageEdges(keyboardTopEdge: CGFloat?) async -> (top: CGFloat?, bottom: CGFloat?) {
        cutOffMessageEdgeKeyboardTopEdges.append(keyboardTopEdge)
        if holdsCutOffMessageEdges {
            await withCheckedContinuation { heldCutOffMessageEdgeContinuations.append($0) }
        }
        return cutOffMessageEdges
    }

    /// 待たせている、途切れた発言を外す位置を求める処理をすべて再開し、この後の処理は待たせない
    func openCutOffMessageEdges() {
        holdsCutOffMessageEdges = false
        for heldCutOffMessageEdgeContinuation in heldCutOffMessageEdgeContinuations {
            heldCutOffMessageEdgeContinuation.resume()
        }
        heldCutOffMessageEdgeContinuations = []
    }
    /// 止められた処理の翻訳が、エラーを投げるか (本物の翻訳が取り消しに応じるかは分かっていないため、両方を確かめる)
    var translationsRespondToCancellation = true
    /// 翻訳を、openTranslations() が呼ばれるまで待たせるか (訳文を重ねた画像を作っている途中の状態を作るため)
    var holdsTranslations = false
    /// 待たせている翻訳を再開する処理。待たせた順
    private(set) var heldTranslations: [CheckedContinuation<Void, Never>] = []

    /// holdsTranslations が true の時に、openTranslations() が呼ばれるまで待つ
    func waitIfHoldingTranslations() async {
        if holdsTranslations {
            await withCheckedContinuation { heldTranslations.append($0) }
        }
    }

    /// 待たせている翻訳をすべて再開し、この後の翻訳は待たせない
    func openTranslations() {
        holdsTranslations = false
        for heldTranslation in heldTranslations {
            heldTranslation.resume()
        }
        heldTranslations = []
    }
    /// 文字の読み取りに渡された画面の明るさ (linesByLuminance の key のうち、画像の明るさに最も近いもの)。呼ばれた順
    private(set) var recognizedLuminances: [Int] = []

    /// image の左上の升の明るさに最も近い linesByLuminance の key を recognizedLuminances に足し、その行を返す
    /// (残した画面は JPEG にして置くため、読み込んだ画像の明るさは数段ずれる)。その key が failingLuminances にある時は、
    /// recognizedLuminances に足した後にエラーを投げる。linesByLuminance が空の時はテストの失敗として記録する
    func recognizeTextLines(image: CGImage) throws -> [RecognizedTextLine] {
        let imageLuminance = Int(try #require(screenLuminanceGrid(image: image)?.first))
        let nearestLines = try #require(linesByLuminance.min { abs($0.key - imageLuminance) < abs($1.key - imageLuminance) })
        recognizedLuminances.append(nearestLines.key)
        if failingLuminances.contains(nearestLines.key) {
            throw CocoaError(.fileReadUnknown)
        }
        return nearestLines.value
    }
}

/// 偽物の取り込みの実体 (source)・読む処理の記録 (recorder)・時計 (clock) をつないだ、取り込みを始める前の controller を返す。
/// keyboardScreensDirectoryURL と captureScreensDirectoryURL は画面を残す 2 つの場所で、nil の場所は無いものとして渡す。
/// 翻訳は recorder の translationError を投げるか、原文の頭に「訳: 」を付けた文を返し、返信案は作らない
private func makeKeyboardScreenKeepingController(
    source: FakeScreenCaptureSource,
    recorder: KeyboardScreenKeepingRecorder,
    clock: TestClock,
    latestReadingFileURL: URL,
    keyboardScreensDirectoryURL: URL?,
    captureScreensDirectoryURL: URL?,
    readingHistoryDirectoryURL: URL?,
    waitForScreenSampleInterval: @escaping @MainActor () async -> Void
) -> ScreenCaptureController {
    ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: latestReadingFileURL,
        keyboardCaptureStatusFileURL: nil,
        keyboardChatsFileURL: nil,
        keyboardScreensDirectoryURL: keyboardScreensDirectoryURL,
        captureScreensDirectoryURL: captureScreensDirectoryURL,
        waitForScreenSampleInterval: waitForScreenSampleInterval,
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: readingHistoryDirectoryURL,
        now: { clock.now },
        recognizeTextLines: { try recorder.recognizeTextLines(image: $0) },
        translateTexts: { texts, _ in
            await recorder.waitIfHoldingTranslations()
            // 止められた処理では、本物の翻訳が取り消しに応じた時と同じくエラーを投げる (応じない時を確かめるテストでは投げない)
            if recorder.translationsRespondToCancellation {
                try Task.checkCancellation()
            }
            if let translationError = recorder.translationError {
                throw translationError
            }
            return texts.map { "訳: \($0)" }
        },
        selectedReplyModel: { .onDevice },
        canGenerateReplies: { _ in false },
        generateReplyTexts: { _, _, _, _ in [] },
        selectedTranslationMethod: { .translationFramework },
        selectedTargetLanguage: { recorder.targetLanguage },
        selectedChatPartnerRelationship: { nil },
        generateTranslationsAndReplies: { _, _, _, _, _ in ([], []) },
        selectedChatReadingMethod: { .textRecognition },
        prefetchesScreenTranslationOverlays: { recorder.prefetchesScreenTranslationOverlays },
        recognizeCutOffMessageEdges: { _, keyboardTopEdge in await recorder.recognizeCutOffMessageEdges(keyboardTopEdge: keyboardTopEdge) },
        readChatFromImage: { _, _, _, _, _ in ([], [], nil) }
    )
}

/// 画面を残す場所を持つ controller を作り、取り込みを始めて、つないだもの一式と一緒に返す。時計は基準の時刻から 1000 秒で始める。
/// readingHistoryDirectoryURL は読み取った時点を残す場所 (nil なら残さない)、waitForScreenSampleInterval は画面が落ち着いたかを確かめる間隔を待つ処理。
/// 読む処理・翻訳・返信案は makeKeyboardScreenKeepingController と同じ
private func startKeyboardScreenKeeping(
    readingHistoryDirectoryURL: URL?,
    waitForScreenSampleInterval: @escaping @MainActor () async -> Void
) -> (
    source: FakeScreenCaptureSource, recorder: KeyboardScreenKeepingRecorder, clock: TestClock, controller: ScreenCaptureController,
    latestReadingFileURL: URL, keyboardScreensDirectoryURL: URL, captureScreensDirectoryURL: URL
) {
    let source = FakeScreenCaptureSource()
    let recorder = KeyboardScreenKeepingRecorder()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let latestReadingFileURL = temporaryFileURL()
    let keyboardScreensDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "KeyboardScreenKeepingTests-\(UUID().uuidString)")
    let captureScreensDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "KeyboardScreenKeepingTests-\(UUID().uuidString)")
    let controller = makeKeyboardScreenKeepingController(
        source: source,
        recorder: recorder,
        clock: clock,
        latestReadingFileURL: latestReadingFileURL,
        keyboardScreensDirectoryURL: keyboardScreensDirectoryURL,
        captureScreensDirectoryURL: captureScreensDirectoryURL,
        readingHistoryDirectoryURL: readingHistoryDirectoryURL,
        waitForScreenSampleInterval: waitForScreenSampleInterval
    )
    controller.start()
    source.onEvent?(.started)
    return (source, recorder, clock, controller, latestReadingFileURL, keyboardScreensDirectoryURL, captureScreensDirectoryURL)
}

/// 全面を 1 つの明るさ (luminance。0 が黒、255 が白) で塗った、幅 240・高さ 520 の画像を返す
private func plainScreenImage(luminance: Int) throws -> CGImage {
    let context = try #require(
        CGContext(
            data: nil,
            width: 240,
            height: 520,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
    )
    context.setFillColor(CGColor(red: CGFloat(luminance) / 255, green: CGFloat(luminance) / 255, blue: CGFloat(luminance) / 255, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 240, height: 520))
    return try #require(context.makeImage())
}

/// 全面を luminance (0 が黒、255 が白) で塗り、上の端の高さ 20 画素だけを topBandLuminance で塗った、幅 240・高さ 520 の画像を返す。
/// 20 画素: 明るさの格子 (縦 52 段。1 段が 10 画素) の上の 2 段で、升の約 4% にあたる。全面が luminance の画面から、大きく変わったとはみなされない
/// (screenLargeChangeRatio より小さい) が、左上の升の明るさは topBandLuminance になり、偽物の読む処理 (KeyboardScreenKeepingRecorder) が別の画面として見分ける
private func topBandScreenImage(luminance: Int, topBandLuminance: Int) throws -> CGImage {
    let context = try #require(
        CGContext(
            data: nil,
            width: 240,
            height: 520,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
    )
    context.setFillColor(CGColor(red: CGFloat(luminance) / 255, green: CGFloat(luminance) / 255, blue: CGFloat(luminance) / 255, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 240, height: 520))
    context.setFillColor(
        CGColor(red: CGFloat(topBandLuminance) / 255, green: CGFloat(topBandLuminance) / 255, blue: CGFloat(topBandLuminance) / 255, alpha: 1)
    )
    // CGContext は下の端が原点
    context.fill(CGRect(x: 0, y: 500, width: 240, height: 20))
    return try #require(context.makeImage())
}

/// 上から topEdge (画像の高さを 1 とした位置) の所に Poppo のキーボードの印を描き、印より上を gray、印より下 (キーボードの板) を keyboardGray で塗った、
/// 幅 400・高さ 800 の画像を返す
private func keyboardShownScreenImage(gray: CGFloat, keyboardGray: CGFloat, topEdge: CGFloat) throws -> CGImage {
    let markerImage = try keyboardMarkerScreenImage(gray: gray, topEdge: topEdge)
    let context = try #require(
        CGColorSpace(name: CGColorSpace.sRGB).flatMap {
            CGContext(
                data: nil,
                width: markerImage.width,
                height: markerImage.height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: $0,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        }
    )
    context.draw(markerImage, in: CGRect(x: 0, y: 0, width: markerImage.width, height: markerImage.height))
    context.setFillColor(CGColor(srgbRed: keyboardGray, green: keyboardGray, blue: keyboardGray, alpha: 1))
    // CGContext は下の端が原点。印 (高さ 8 画素。keyboardMarkerScreenImage) の下から、画像の下の端までを塗る
    context.fill(CGRect(x: 0, y: 0, width: CGFloat(markerImage.width), height: CGFloat(markerImage.height) * (1 - topEdge) - 8))
    return try #require(context.makeImage())
}

/// 相手と利用者の発言が並ぶ画面の行。messages の発言を上から順に置き、isFromUser が true の発言は右に寄せる
private func chatScreenLines(messages: [(text: String, isFromUser: Bool)]) -> [RecognizedTextLine] {
    messages.enumerated().map { index, message in
        RecognizedTextLine(
            text: message.text,
            boundingBox: message.isFromUser
                ? CGRect(x: 0.55, y: 0.3 + 0.1 * CGFloat(index), width: 0.37, height: 0.02)
                : CGRect(x: 0.08, y: 0.3 + 0.1 * CGFloat(index), width: 0.5, height: 0.02)
        )
    }
}

/// controller が予約している、画面が落ち着いたかの確かめと、残した画面の訳す範囲を途切れた発言から決める処理が、すべて終わるまで待つ
/// (間隔を待たない controller で使う)
private func waitUntilScreenSamplesFinish(controller: ScreenCaptureController) async {
    while controller.screenKeepingTask != nil || !controller.cutOffMessageEdgeTasks.isEmpty {
        await controller.screenKeepingTask?.value
        for cutOffMessageEdgeTask in controller.cutOffMessageEdgeTasks.values {
            await cutOffMessageEdgeTask.value
        }
    }
}

/// 取り込み中の controller に、receivedAt (基準の時刻からの秒) に受け取った映像として image を流し、時計をその時刻にして、
/// 画面が落ち着いたかの確かめが終わるまで待つ (間隔を待たない controller で使う。画面は、流した時点で落ち着いたものとして扱われる)
private func deliverSettledScreen(
    source: FakeScreenCaptureSource,
    controller: ScreenCaptureController,
    clock: TestClock,
    receivedAt: TimeInterval,
    image: CGImage
) async {
    clock.now = Date(timeIntervalSinceReferenceDate: receivedAt)
    source.onFrameImage?(clock.now) { image }
    await waitUntilScreenSamplesFinish(controller: controller)
}

/// 門 (gate) で待っている、画面が落ち着いたかの確かめを 1 回だけ進める。予約が無い時は何もしない
private func runNextScreenSample(controller: ScreenCaptureController, gate: ClosedLoopScreenSampleGate) async {
    guard let screenKeepingTask = controller.screenKeepingTask else {
        return
    }
    while controller.screenKeepingTask == screenKeepingTask {
        gate.open()
        await Task.yield()
    }
}

/// キーボードの「返信を書く」を、選ばれている画面の状態の値 (screenSelectionState) を付けて頼んだことにして (頼みの番号は clock の時刻のミリ秒)、
/// 始まった読み取りが終わるまで待つ
private func requestTranslation(controller: ScreenCaptureController, clock: TestClock, screenSelectionState: UInt64) async {
    controller.handleTranslationRequest(
        requestNumber: UInt64(clock.now.timeIntervalSinceReferenceDate * 1000),
        chatSelectionState: 0,
        screenSelectionState: screenSelectionState
    )
    while let readingTask = controller.readingTask {
        await readingTask.value
    }
}

/// 明るさ 50・130・210 で全面を塗った 3 つの画面を、基準の時刻から 1001・1005・1009 秒に落ち着いた画面として流し、残った画面の一覧を返す
/// (間隔を待たない controller で使う)。3 枚とも残っていない時は、テストの失敗として記録する
private func deliverThreeSettledScreens(
    source: FakeScreenCaptureSource,
    controller: ScreenCaptureController,
    clock: TestClock,
    keyboardScreensDirectoryURL: URL
) async throws -> [KeyboardScreen] {
    for (receivedAt, luminance) in [(1001.0, 50), (1005.0, 130), (1009.0, 210)] {
        await deliverSettledScreen(
            source: source, controller: controller, clock: clock, receivedAt: receivedAt, image: try plainScreenImage(luminance: luminance))
    }
    let screens = loadKeyboardScreens(directoryURL: keyboardScreensDirectoryURL)
    #expect(screens.map(\.number) == [1001, 1005, 1009])
    return screens
}

/// fileURL の画像 (JPEG) の幅と高さ (画素) を返す。読めない時は nil
private func imageFileSize(fileURL: URL) -> CGSize? {
    CGImageSourceCreateWithURL(fileURL as CFURL, nil)
        .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        .map { CGSize(width: $0.width, height: $0.height) }
}

/// 残す画面に途切れた発言があっても、小さい画像・大きく出す画像・訳文を重ねた画像・元の大きさの画面は切り落とさないこと。
/// 訳す範囲は、途切れた発言を外した範囲を、キーボードと共有する場所に書くこと
@Test func screenKeepingKeepsFullScreenImagesAndSavesCropRangeWithoutCutOffMessages() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [50: chatScreenLines(messages: [("Are you free today?", false)])]
    // 画面 (240×520) の上から 25% と下から 25% に、途切れた発言がある
    keeping.recorder.cutOffMessageEdges = (0.25, 0.75)

    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 50))

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number) == [1001])
    #expect(
        imageFileSize(fileURL: keyboardScreenImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001)) == CGSize(width: 120, height: 260))
    #expect(
        imageFileSize(fileURL: keyboardScreenLargeImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001))
            == CGSize(width: 804, height: 1742))
    #expect(
        imageFileSize(fileURL: keyboardScreenImageFileURL(directoryURL: keeping.captureScreensDirectoryURL, number: 1001)) == CGSize(width: 240, height: 520))
    #expect(
        loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001)
            == KeyboardScreenCropRange(topEdge: 0.25, bottomEdge: 0.75, visibleBottomEdge: 1))

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: 1001, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(
        imageFileSize(fileURL: keyboardScreenTranslatedImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001))
            == CGSize(width: 804, height: 1742))
}

/// キーボードで訳す範囲を動かした時は、範囲を書き換えること (小さい画像は変えない)。
/// 「返信を書く」は、訳す範囲 (本体アプリが決めた範囲も、利用者が動かした範囲も) の中の発言だけを読むこと。残した画面に無い番号の範囲は書かないこと
@Test func screenCropRangeRequestUpdatesCropRangeAndLimitsTranslatedMessages() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    // 上のバーのチャットの名前の行と、発言の行 (画面の上から 30%・40%・50% の位置)
    keeping.recorder.linesByLuminance = [
        50: [RecognizedTextLine(text: "Lake trip", boundingBox: CGRect(x: 0.35, y: 0.08, width: 0.3, height: 0.02))]
            + chatScreenLines(messages: [("Are you free today?", false), ("Sure, what do you need?", true), ("Can you help me move?", false)])
    ]
    keeping.recorder.cutOffMessageEdges = (top: 0.45, bottom: nil)
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 50))
    let screens = loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL)

    await requestTranslation(
        controller: keeping.controller, clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [1001]))
    // 本体アプリが決めた範囲 (上から 45% より下) の中の発言だけを読む。範囲が画面を切り落としているため、頼まれた時の映像ではなく、残した画面を読む
    #expect(loadLatestReading(fileURL: keeping.latestReadingFileURL)?.messages.map(\.originalText) == ["Can you help me move?"])

    keeping.controller.handleScreenCropRangeRequest(screenNumber: 1001, topEdge: 0.15, bottomEdge: 0.45)
    keeping.controller.handleScreenCropRangeRequest(screenNumber: 9999, topEdge: 0.15, bottomEdge: 0.45)

    #expect(
        loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001)
            == KeyboardScreenCropRange(topEdge: 0.15, bottomEdge: 0.45, visibleBottomEdge: 1))
    #expect(loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: 9999) == nil)
    #expect(
        imageFileSize(fileURL: keyboardScreenImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001)) == CGSize(width: 120, height: 260))

    keeping.clock.now = Date(timeIntervalSinceReferenceDate: 1003)
    await requestTranslation(
        controller: keeping.controller, clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [1001]))
    #expect(
        loadLatestReading(fileURL: keeping.latestReadingFileURL)?.messages.map(\.originalText) == ["Are you free today?", "Sure, what do you need?"])

    // 取り込みを止めた後の知らせでは、範囲を書かない (止まる前の範囲のまま残る)
    let cropRangeBeforeStop = try #require(loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001))
    keeping.controller.stop()
    keeping.controller.handleScreenCropRangeRequest(screenNumber: 1001, topEdge: 0.1, bottomEdge: 0.9)
    #expect(cropRangeBeforeStop.topEdge != 0.1)
    #expect(loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001) == cropRangeBeforeStop)
}

/// 画面は、文字を読み終えるのを待たずに、訳す範囲を映っている範囲の全体にして残すこと。文字を読んでいる間に届いた、大きく変わった画面も残すこと。
/// 読み終えた後に、訳す範囲を、途切れた発言を外した範囲に書き換えること
@Test func screenKeepingKeepsScreensWithoutWaitingForCutOffMessageEdges() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.holdsCutOffMessageEdges = true
    keeping.recorder.cutOffMessageEdges = (0.25, 0.75)
    for (receivedAt, luminance) in [(1001.0, 50), (1002.0, 200)] {
        keeping.clock.now = Date(timeIntervalSinceReferenceDate: receivedAt)
        let image = try plainScreenImage(luminance: luminance)
        keeping.source.onFrameImage?(keeping.clock.now) { image }
        while let screenKeepingTask = keeping.controller.screenKeepingTask {
            await screenKeepingTask.value
        }
    }

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number) == [1001, 1002])
    #expect(
        loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001)
            == KeyboardScreenCropRange(topEdge: 0, bottomEdge: 1, visibleBottomEdge: 1))

    while keeping.recorder.heldCutOffMessageEdgeContinuations.count < 2 {
        await Task.yield()
    }
    keeping.recorder.openCutOffMessageEdges()
    await waitUntilScreenSamplesFinish(controller: keeping.controller)

    #expect(
        [1001, 1002].map { loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: $0) }
            == [
                KeyboardScreenCropRange(topEdge: 0.25, bottomEdge: 0.75, visibleBottomEdge: 1),
                KeyboardScreenCropRange(topEdge: 0.25, bottomEdge: 0.75, visibleBottomEdge: 1),
            ])
}

/// 文字を読んでいる間に、残す数の上限で一覧から外れた画面は、訳す範囲を決める処理を止めて外し、読み終えた後に訳す範囲を書かないこと
@Test(.timeLimit(.minutes(1))) func screenKeepingStopsCropRangeUpdateWhenScreenLeavesKeyboardScreens() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.holdsCutOffMessageEdges = true
    keeping.recorder.cutOffMessageEdges = (0.25, 0.75)
    for index in 0...keyboardScreenCountLimit {
        keeping.clock.now = Date(timeIntervalSinceReferenceDate: TimeInterval(1001 + index))
        let image = try plainScreenImage(luminance: index.isMultiple(of: 2) ? 50 : 200)
        keeping.source.onFrameImage?(keeping.clock.now) { image }
        while let screenKeepingTask = keeping.controller.screenKeepingTask {
            await screenKeepingTask.value
        }
    }
    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number).first == 1002)
    #expect(keeping.controller.cutOffMessageEdgeTasks[1001] == nil)

    while keeping.recorder.heldCutOffMessageEdgeContinuations.count <= keyboardScreenCountLimit {
        await Task.yield()
    }
    keeping.recorder.openCutOffMessageEdges()
    await waitUntilScreenSamplesFinish(controller: keeping.controller)

    #expect(loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001) == nil)
    #expect(
        loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1002)
            == KeyboardScreenCropRange(topEdge: 0.25, bottomEdge: 0.75, visibleBottomEdge: 1))
}

/// 文字を読んでいる間に、利用者がキーボードで訳す範囲を動かした時は、読み終えた後も、利用者が動かした範囲のままにすること
@Test func screenCropRangeRequestStopsCropRangeUpdateFromCutOffMessageEdges() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.holdsCutOffMessageEdges = true
    keeping.recorder.cutOffMessageEdges = (0.25, 0.75)
    keeping.clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    let image = try plainScreenImage(luminance: 50)
    keeping.source.onFrameImage?(keeping.clock.now) { image }
    while keeping.recorder.heldCutOffMessageEdgeContinuations.isEmpty {
        await Task.yield()
    }
    let cutOffMessageEdgeTask = try #require(keeping.controller.cutOffMessageEdgeTasks[1001])

    keeping.controller.handleScreenCropRangeRequest(screenNumber: 1001, topEdge: 0.1, bottomEdge: 0.6)
    keeping.recorder.openCutOffMessageEdges()
    await cutOffMessageEdgeTask.value

    #expect(
        loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001)
            == KeyboardScreenCropRange(topEdge: 0.1, bottomEdge: 0.6, visibleBottomEdge: 1))
}

/// 文字を読み終えた時に、訳す範囲のファイルを書けなかったら (書き込めないディレクトリ)、始めの範囲 (映っている範囲の全体) のままにすること
@Test(.timeLimit(.minutes(1))) func screenKeepingKeepsFullCropRangeWhenCropRangeFromCutOffMessageEdgesCannotBeSaved() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.holdsCutOffMessageEdges = true
    keeping.recorder.cutOffMessageEdges = (0.25, 0.75)
    keeping.clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    let image = try plainScreenImage(luminance: 50)
    keeping.source.onFrameImage?(keeping.clock.now) { image }
    while keeping.recorder.heldCutOffMessageEdgeContinuations.isEmpty {
        await Task.yield()
    }
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: keeping.keyboardScreensDirectoryURL.path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: keeping.keyboardScreensDirectoryURL.path)
    }

    keeping.recorder.openCutOffMessageEdges()
    await waitUntilScreenSamplesFinish(controller: keeping.controller)

    #expect(
        loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001)
            == KeyboardScreenCropRange(topEdge: 0, bottomEdge: 1, visibleBottomEdge: 1))
}

/// 文字を読んでいる間に取り込みが終わった時は、読み終えた後に、その画面の訳す範囲を書かないこと (止まった後は、残した画面のファイルを書き換えない。画面は残る)
@Test func screenKeepingDoesNotSaveCropRangeWhenCaptureStopsWhileRecognizingCutOffMessageEdges() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.holdsCutOffMessageEdges = true
    keeping.recorder.cutOffMessageEdges = (0.25, 0.75)
    keeping.clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    let image = try plainScreenImage(luminance: 50)
    keeping.source.onFrameImage?(keeping.clock.now) { image }
    while keeping.recorder.heldCutOffMessageEdgeContinuations.isEmpty {
        await Task.yield()
    }
    let cutOffMessageEdgeTask = try #require(keeping.controller.cutOffMessageEdgeTasks[1001])

    keeping.controller.stop()
    keeping.recorder.openCutOffMessageEdges()
    await cutOffMessageEdgeTask.value

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number) == [1001])
    // 始めの範囲 (映っている範囲の全体) のまま: 読んだ結果 (0.25〜0.75) に書き換えない
    #expect(
        loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001)
            == KeyboardScreenCropRange(topEdge: 0, bottomEdge: 1, visibleBottomEdge: 1))
}

/// 訳す範囲を決める処理には、残した画面に映った Poppo のキーボードの板の上の端を渡すこと (映っていない画面は nil)
@Test func screenKeepingPassesKeyboardTopEdgeToCutOffMessageEdgeRecognition() async throws {
    let keeping = try await startKeepingThreeScreensEndingWithKeyboard(prefetches: false)

    #expect(keeping.recorder.cutOffMessageEdgeKeyboardTopEdges.count == 3)
    #expect(keeping.recorder.cutOffMessageEdgeKeyboardTopEdges.prefix(2).allSatisfy { $0 == nil })
    #expect(abs(try #require(keeping.recorder.cutOffMessageEdgeKeyboardTopEdges[2]) - 0.6) < 0.02)
}

/// 取り込みを続けたまま、文字を読んでいる間に履歴を全部消した時は、読み終えた後に、消した画面の訳す範囲を書かないこと
@Test func screenKeepingDoesNotSaveCropRangeWhenHistoryIsDeletedWhileRecognizingCutOffMessageEdges() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.holdsCutOffMessageEdges = true
    keeping.recorder.cutOffMessageEdges = (0.25, 0.75)
    keeping.clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    let image = try plainScreenImage(luminance: 50)
    keeping.source.onFrameImage?(keeping.clock.now) { image }
    while keeping.recorder.heldCutOffMessageEdgeContinuations.isEmpty {
        await Task.yield()
    }
    let cutOffMessageEdgeTask = try #require(keeping.controller.cutOffMessageEdgeTasks[1001])

    let readingHistoryDirectoryURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    try keeping.controller.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: readingHistoryDirectoryURL)
    keeping.recorder.openCutOffMessageEdges()
    await cutOffMessageEdgeTask.value

    #expect(keeping.controller.status == .capturing)
    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).isEmpty)
    #expect(loadKeyboardScreenCropRange(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001) == nil)
}

/// 落ち着いた画面を、キーボードに並べる画面として残すこと (一覧と、小さい画像と、大きく出す画像と、元の大きさの画面)。
/// 前に残した画面から変わっていない画面は残さず、大きく変わった画面は一覧の末尾に足すこと
@Test func screenKeepingKeepsSettledScreenAndSkipsUnchangedScreen() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})

    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 50))

    let firstScreen = KeyboardScreen(number: 1001, capturedAt: Date(timeIntervalSinceReferenceDate: 1001))
    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL) == [firstScreen])
    // 小さい画像は幅 120 画素 (keyboardScreenThumbnailWidth) で、縦横比 (240:520) を保つ
    #expect(
        imageFileSize(fileURL: keyboardScreenImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001)) == CGSize(width: 120, height: 260))
    // 大きく出す画像は幅 804 画素 (keyboardScreenLargeImageWidth) で、縦横比 (240:520) を保つ
    #expect(
        imageFileSize(fileURL: keyboardScreenLargeImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001))
            == CGSize(width: 804, height: 1742))
    #expect(
        imageFileSize(fileURL: keyboardScreenImageFileURL(directoryURL: keeping.captureScreensDirectoryURL, number: 1001)) == CGSize(width: 240, height: 520))

    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1003, image: try plainScreenImage(luminance: 50))

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL) == [firstScreen])

    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1005, image: try plainScreenImage(luminance: 130))

    #expect(
        loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL)
            == [firstScreen, KeyboardScreen(number: 1005, capturedAt: Date(timeIntervalSinceReferenceDate: 1005))]
    )
}

/// 動いている途中の画面 (間隔を空けて見た 2 つの画面が大きく違う) は残さず、次に見た時に変わっていなければ、落ち着いた画面として残すこと。
/// 最初に見た画面も、間隔を空けてもう 1 度見るまでは残さないこと (スクロールやキーボードの出入りの途中の画面を残さないため)
@Test(.timeLimit(.minutes(1))) func screenKeepingDoesNotKeepScreenInMotion() async throws {
    let gate = ClosedLoopScreenSampleGate()
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: { await gate.wait() })
    let firstImage = try plainScreenImage(luminance: 50)
    let secondImage = try plainScreenImage(luminance: 130)

    keeping.source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1001)) { firstImage }
    await runNextScreenSample(controller: keeping.controller, gate: gate)

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).isEmpty)

    keeping.source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1002)) { secondImage }
    await runNextScreenSample(controller: keeping.controller, gate: gate)

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).isEmpty)

    await runNextScreenSample(controller: keeping.controller, gate: gate)

    #expect(
        loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL)
            == [KeyboardScreen(number: 1002, capturedAt: Date(timeIntervalSinceReferenceDate: 1002))]
    )
    // 残した後は、次の映像が届くまで確かめを予約しない
    #expect(keeping.controller.screenKeepingTask == nil)
}

/// Poppo のキーボードが映っている画面は、キーボードより上だけを前に残した画面と比べること: キーボードの中だけが変わった画面は残さず、
/// キーボードより上が変わった画面は残すこと。小さい画像は、キーボードより上だけにすること
@Test func screenKeepingComparesAndThumbnailsOnlyAboveKeyboard() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})

    await deliverSettledScreen(
        source: keeping.source,
        controller: keeping.controller,
        clock: keeping.clock,
        receivedAt: 1001,
        image: try keyboardShownScreenImage(gray: 0.3, keyboardGray: 0.2, topEdge: 0.6)
    )
    await deliverSettledScreen(
        source: keeping.source,
        controller: keeping.controller,
        clock: keeping.clock,
        receivedAt: 1005,
        image: try keyboardShownScreenImage(gray: 0.3, keyboardGray: 0.8, topEdge: 0.6)
    )

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number) == [1001])
    // 幅 400・高さ 800 の画面の、キーボードより上 (高さ 480) を幅 120 に縮めると、高さは 144
    #expect(
        imageFileSize(fileURL: keyboardScreenImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001)) == CGSize(width: 120, height: 144))
    // 元の大きさの画面は、キーボードも含めて置く (文字を読む時に、印の位置からキーボードを除くため)
    #expect(
        imageFileSize(fileURL: keyboardScreenImageFileURL(directoryURL: keeping.captureScreensDirectoryURL, number: 1001)) == CGSize(width: 400, height: 800))

    await deliverSettledScreen(
        source: keeping.source,
        controller: keeping.controller,
        clock: keeping.clock,
        receivedAt: 1009,
        image: try keyboardShownScreenImage(gray: 0.7, keyboardGray: 0.8, topEdge: 0.6)
    )

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number) == [1001, 1009])
}

/// 翻訳を頼まれた時に、キーボードで選ばれていた画面だけを古い順に読み、重なった発言を 1 つにまとめた読み取り結果を保存すること。
/// 選ばれていない画面は読まないこと。選ばれている画面の状態の値が 0 (キーボードに画面が並んでいなかった) の時は、最後に受け取った映像だけを読むこと
@Test func translationRequestReadsOnlySelectedScreensOldestFirstAndMergesMessages() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [
        50: chatScreenLines(messages: [("Are you free today?", false), ("Yes, after lunch", true)]),
        130: chatScreenLines(messages: [("Yes, after lunch", true), ("Great, see you at two", false)]),
        210: chatScreenLines(messages: [("Great, see you at two", false), ("See you then", true)]),
    ]
    for (receivedAt, luminance) in [(1001.0, 50), (1005.0, 130), (1009.0, 210)] {
        await deliverSettledScreen(
            source: keeping.source,
            controller: keeping.controller,
            clock: keeping.clock,
            receivedAt: receivedAt,
            image: try plainScreenImage(luminance: luminance)
        )
    }
    let screens = loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL)
    #expect(screens.map(\.number) == [1001, 1005, 1009])

    // 新しい方から 2 枚を選んだ頼み (キーボードは 1 枚だけを選んで頼むが、本体アプリは複数の画面の頼みも扱う)
    await requestTranslation(
        controller: keeping.controller,
        clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: Set(screens.suffix(2).map(\.number)))
    )

    #expect(keeping.recorder.recognizedLuminances == [130, 210])
    #expect(
        loadLatestReading(fileURL: keeping.latestReadingFileURL)?.messages.map(\.originalText)
            == ["Yes, after lunch", "Great, see you at two", "See you then"]
    )

    await requestTranslation(
        controller: keeping.controller,
        clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [1001, 1005, 1009])
    )

    #expect(keeping.recorder.recognizedLuminances == [130, 210, 50, 130, 210])
    #expect(
        loadLatestReading(fileURL: keeping.latestReadingFileURL)?.messages.map(\.originalText)
            == ["Are you free today?", "Yes, after lunch", "Great, see you at two", "See you then"]
    )

    await requestTranslation(
        controller: keeping.controller,
        clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [1001])
    )

    #expect(keeping.recorder.recognizedLuminances == [130, 210, 50, 130, 210, 50])
    #expect(loadLatestReading(fileURL: keeping.latestReadingFileURL)?.messages.map(\.originalText) == ["Are you free today?", "Yes, after lunch"])

    await requestTranslation(controller: keeping.controller, clock: keeping.clock, screenSelectionState: 0)

    #expect(keeping.recorder.recognizedLuminances == [130, 210, 50, 130, 210, 50, 210])
    #expect(loadLatestReading(fileURL: keeping.latestReadingFileURL)?.messages.map(\.originalText) == ["Great, see you at two", "See you then"])
}

/// 前に残した画面 (1001 秒に受け取った) を選んで、後から (1100 秒に) 翻訳を頼んだ時は、読み取った時点の動画の中の位置を、頼んだ時刻ではなく、
/// その画面を受け取った時刻 (取り込みを始めた 1000 秒から 1 秒) にすること (時点から動画を開いた時に、時点の画面ではなく、頼んだ時に映っていた別の画面が出ないようにするため)。
/// 一番新しく残した画面を、頼まれた時の映像 (そこから大きく変わっていない) で読んだ時は、頼んだ時刻の位置 (100 秒) にすること。
/// どちらも、時点の読み取った時刻は頼んだ時刻にすること
@Test(arguments: [(UInt32(1001), TimeInterval(1)), (1009, 100)])
func translationRequestKeepsVideoPositionOfReadScreen(selectedNumber: UInt32, secondsFromStart: TimeInterval) async throws {
    let readingHistoryDirectoryURL = try makeReadingHistoryDirectoryURL()
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: readingHistoryDirectoryURL, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [
        50: chatScreenLines(messages: [("Are you free today?", false)]),
        130: chatScreenLines(messages: [("Yes, after lunch", true)]),
        210: chatScreenLines(messages: [("Great, see you at two", false)]),
    ]
    let screens = try await deliverThreeSettledScreens(
        source: keeping.source,
        controller: keeping.controller,
        clock: keeping.clock,
        keyboardScreensDirectoryURL: keeping.keyboardScreensDirectoryURL
    )
    keeping.clock.now = Date(timeIntervalSinceReferenceDate: 1100)

    await requestTranslation(
        controller: keeping.controller,
        clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [selectedNumber])
    )

    let readingMoment = try #require(loadReadingMoments(directoryURL: readingHistoryDirectoryURL, now: keeping.clock.now).first)
    #expect(readingMoment.readAt == Date(timeIntervalSinceReferenceDate: 1100))
    #expect(readingMoment.recordingPosition?.secondsFromStart == secondsFromStart)
}

/// 残した画面は、前に動画に書いてから captureVideoFrameInterval 秒経たずに届いた画面 (1001 秒の画面を書いた後の、1002 秒の画面) でも、
/// 残した時に動画に書くこと (残した画面を後から読んだ時点は、その画面を受け取った時刻を動画の中の位置にする。書かないと、その位置に前の別の画面が映る)。
/// 書かない時は、動画の映像の時刻は 1 秒と、取り込みを止める時に書く最後の 2.5 秒だけになる。
/// 画面を 1 枚流すたびに、動画への書き込みの終わり (captureVideoFinishTask) を待つ: 前の画面の符号化の途中で書けなかった画面は待ってから書かれるため、
/// 待たずに次の画面を流すと、次の画面が先に書かれて、前の画面が書かれないことがある
@Test(.timeLimit(.minutes(1))) func keptScreenIsWrittenToCaptureVideoWithinFrameInterval() async throws {
    let readingHistoryDirectoryURL = try makeReadingHistoryDirectoryURL()
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: readingHistoryDirectoryURL, waitForScreenSampleInterval: {})
    for (receivedAt, luminance) in [(1001.0, 50), (1002.0, 130), (1002.5, 210)] {
        await deliverSettledScreen(
            source: keeping.source,
            controller: keeping.controller,
            clock: keeping.clock,
            receivedAt: receivedAt,
            image: try plainScreenImage(luminance: luminance)
        )
        await keeping.controller.captureVideoFinishTask?.value
    }
    #expect(
        loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.capturedAt.timeIntervalSinceReferenceDate) == [1001, 1002, 1002.5]
    )
    keeping.clock.now = Date(timeIntervalSinceReferenceDate: 1030)
    keeping.controller.stop()
    await keeping.controller.captureVideoFinishTask?.value

    #expect(
        try await captureVideoFrameSeconds(
            videoFileURL: captureRecordingFileURL(
                captureRecordingID: try #require(loadCaptureRecordings(directoryURL: readingHistoryDirectoryURL, now: keeping.clock.now).first).id,
                directoryURL: readingHistoryDirectoryURL
            )
        ) == [1, 2, 2.5]
    )
}

/// キーボードに並んでいて選ばれた画面は、「返信を書く」を押すまでに残す秒数の上限 (keyboardScreenLifetime の 600 秒) を過ぎても読むこと
/// (上限は、キーボードに並べるかを決めるだけで、選ばれた画面を読むかには効かせない)
@Test func translationRequestReadsSelectedScreensPastLifetime() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [
        50: chatScreenLines(messages: [("Are you free today?", false), ("Yes, after lunch", true)]),
        130: chatScreenLines(messages: [("Yes, after lunch", true), ("Great, see you at two", false)]),
    ]
    for (receivedAt, luminance) in [(1001.0, 50), (1005.0, 130)] {
        await deliverSettledScreen(
            source: keeping.source,
            controller: keeping.controller,
            clock: keeping.clock,
            receivedAt: receivedAt,
            image: try plainScreenImage(luminance: luminance)
        )
    }
    let screens = loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL)

    // 1001 秒と 1005 秒に残した画面は、1606 秒にはどちらも 600 秒を過ぎている
    keeping.clock.now = Date(timeIntervalSinceReferenceDate: 1606)
    await requestTranslation(
        controller: keeping.controller,
        clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [1001, 1005])
    )

    #expect(keeping.recorder.recognizedLuminances == [50, 130])
    #expect(loadLatestReading(fileURL: keeping.latestReadingFileURL)?.capturedAt == Date(timeIntervalSinceReferenceDate: 1606))
}

/// 選ばれた画面のうち一番新しく残した画面は、最後に受け取った映像がそこから大きく変わっていなければ、その映像を読むこと (残した後の小さな変化を読むため)。
/// 大きく変わっている時は、残してある画面を読むこと (利用者がまだキーボードで見ていない画面を読まないため)
@Test(.timeLimit(.minutes(1))) func translationRequestReadsLatestFrameForNewestScreenUnlessChangedLargely() async throws {
    let gate = ClosedLoopScreenSampleGate()
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: { await gate.wait() })
    keeping.recorder.linesByLuminance = [
        50: chatScreenLines(messages: [("Are you free today?", false)]),
        130: chatScreenLines(messages: [("Are you free today?", false), ("Yes, after lunch", true)]),
        210: chatScreenLines(messages: [("See you tomorrow", false)]),
    ]
    let keptImage = try plainScreenImage(luminance: 50)
    // 残した画面から、上の端だけが変わった画面 (大きく変わったとはみなされない)
    let slightlyChangedImage = try topBandScreenImage(luminance: 50, topBandLuminance: 130)
    let largelyChangedImage = try plainScreenImage(luminance: 210)
    keeping.source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1001)) { keptImage }
    await runNextScreenSample(controller: keeping.controller, gate: gate)
    await runNextScreenSample(controller: keeping.controller, gate: gate)
    let screens = loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL)
    #expect(screens.map(\.number) == [1001])

    keeping.clock.now = Date(timeIntervalSinceReferenceDate: 1002)
    keeping.source.onFrameImage?(keeping.clock.now) { slightlyChangedImage }
    await requestTranslation(
        controller: keeping.controller,
        clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [1001])
    )

    #expect(keeping.recorder.recognizedLuminances == [130])

    keeping.clock.now = Date(timeIntervalSinceReferenceDate: 1003)
    keeping.source.onFrameImage?(keeping.clock.now) { largelyChangedImage }
    await requestTranslation(
        controller: keeping.controller,
        clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [1001])
    )

    #expect(keeping.recorder.recognizedLuminances == [130, 50])
    #expect(loadLatestReading(fileURL: keeping.latestReadingFileURL)?.messages.map(\.originalText) == ["Are you free today?"])

    // 門で待ったままの確かめを終わらせる
    keeping.controller.stop()
    gate.open()
}

/// 取り込みを止めた時は、残した画面 (小さい画像・大きく出す画像・一覧、元の大きさの画面) を消さず (キーボードが、残す秒数の上限まで出す)、
/// 消そうともしないこと。次に取り込みを始めた時と、利用者が履歴を全部消した時に、ディレクトリごと消すこと。
/// 消した後は、前に残した画面と同じ画面でも、最初の画面として残し直すこと (前の取り込みの画面と比べない)
@Test func screenKeepingKeepsKeptScreensWhenCaptureStopsAndDeletesWhenCaptureStartsOrHistoryIsDeleted() async throws {
    let readingHistoryDirectoryURL = try makeReadingHistoryDirectoryURL()
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: readingHistoryDirectoryURL, waitForScreenSampleInterval: {})
    let image = try plainScreenImage(luminance: 50)
    await deliverSettledScreen(source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: image)
    #expect(FileManager.default.fileExists(atPath: keyboardScreenImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001).path))
    #expect(FileManager.default.fileExists(atPath: keyboardScreenImageFileURL(directoryURL: keeping.captureScreensDirectoryURL, number: 1001).path))

    keeping.controller.stop()

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number) == [1001])
    #expect(FileManager.default.fileExists(atPath: keyboardScreenImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001).path))
    #expect(FileManager.default.fileExists(atPath: keyboardScreenImageFileURL(directoryURL: keeping.captureScreensDirectoryURL, number: 1001).path))
    #expect(!keeping.controller.failedToDeleteLatestReading)

    keeping.controller.start()
    keeping.source.onEvent?(.started)

    #expect(!FileManager.default.fileExists(atPath: keeping.keyboardScreensDirectoryURL.path))
    #expect(!FileManager.default.fileExists(atPath: keeping.captureScreensDirectoryURL.path))

    await deliverSettledScreen(source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1005, image: image)

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number) == [1005])

    try keeping.controller.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: readingHistoryDirectoryURL)

    #expect(!FileManager.default.fileExists(atPath: keeping.keyboardScreensDirectoryURL.path))
    #expect(!FileManager.default.fileExists(atPath: keeping.captureScreensDirectoryURL.path))

    await deliverSettledScreen(source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1009, image: image)

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number) == [1009])
}

/// 取り込みが止まった後に本体アプリの画面が前面になった時、止まる前に残した画面がどれも残す秒数の上限を過ぎていれば、残した画面をディレクトリごと消すこと。
/// 上限の内の画面が残っている間 (上限ちょうどを含む) と、前面でない状態に変わった時は消さないこと。取り込み中は、上限を過ぎていても消さないこと (画面を残す処理が消す)
@Test func activeSceneDeletesExpiredKeptScreensOnlyWhileNotCapturing() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    // 2 枚を残す (2 枚目は 1 枚目の 100 秒後)。古い 1 枚だけが上限を過ぎた時は消さないことを確かめるため
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 50))
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1101, image: try plainScreenImage(luminance: 210))
    let capturedDates = loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.capturedAt)
    #expect(capturedDates.count == 2)
    let newestCapturedAt = try #require(capturedDates.last)

    keeping.clock.now = newestCapturedAt.addingTimeInterval(keyboardScreenLifetime + 1)
    keeping.controller.handle(scenePhase: .active)
    #expect(FileManager.default.fileExists(atPath: keeping.keyboardScreensDirectoryURL.path))

    keeping.controller.stop()
    // 古い 1 枚は上限を過ぎ (新しい 1 枚の 100 秒前)、新しい 1 枚は上限ちょうど
    keeping.clock.now = newestCapturedAt.addingTimeInterval(keyboardScreenLifetime)
    keeping.controller.handle(scenePhase: .active)
    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number) == [1001, 1101])

    keeping.clock.now = newestCapturedAt.addingTimeInterval(keyboardScreenLifetime + 1)
    keeping.controller.handle(scenePhase: .background)
    #expect(FileManager.default.fileExists(atPath: keeping.keyboardScreensDirectoryURL.path))
    #expect(FileManager.default.fileExists(atPath: keeping.captureScreensDirectoryURL.path))

    keeping.controller.handle(scenePhase: .active)
    #expect(!FileManager.default.fileExists(atPath: keeping.keyboardScreensDirectoryURL.path))
    #expect(!FileManager.default.fileExists(atPath: keeping.captureScreensDirectoryURL.path))
}

/// 選ばれた画面のうち、元の大きさの画面のファイルが消えている画面は読み飛ばし、残りの画面だけで読み取り結果を作ること
@Test func translationRequestSkipsSelectedScreenWithoutImageFile() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [
        50: chatScreenLines(messages: [("Are you free today?", false), ("Yes, after lunch", true)]),
        130: chatScreenLines(messages: [("Yes, after lunch", true), ("Great, see you at two", false)]),
        210: chatScreenLines(messages: [("Great, see you at two", false), ("See you then", true)]),
    ]
    let screens = try await deliverThreeSettledScreens(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, keyboardScreensDirectoryURL: keeping.keyboardScreensDirectoryURL)
    try FileManager.default.removeItem(at: keyboardScreenImageFileURL(directoryURL: keeping.captureScreensDirectoryURL, number: 1005))

    await requestTranslation(
        controller: keeping.controller,
        clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [1001, 1005, 1009])
    )

    #expect(keeping.recorder.recognizedLuminances == [50, 210])
    #expect(
        loadLatestReading(fileURL: keeping.latestReadingFileURL)?.messages.map(\.originalText)
            == ["Are you free today?", "Yes, after lunch", "Great, see you at two", "See you then"]
    )
}

/// 選ばれた画面の途中で文字の読み取りが失敗した時は、そこで止めて、後の画面を読まず、読み取り結果を作らないこと
/// (読めなかった画面の発言を、黙って抜かした翻訳を出さないため)。前の読み取り結果は残すこと
@Test func translationRequestSavesNoReadingWhenRecognitionFailsOnSelectedScreen() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [
        50: chatScreenLines(messages: [("Are you free today?", false), ("Yes, after lunch", true)]),
        130: chatScreenLines(messages: [("Yes, after lunch", true), ("Great, see you at two", false)]),
        210: chatScreenLines(messages: [("Great, see you at two", false), ("See you then", true)]),
    ]
    let screens = try await deliverThreeSettledScreens(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, keyboardScreensDirectoryURL: keeping.keyboardScreensDirectoryURL)
    await requestTranslation(
        controller: keeping.controller,
        clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [1001])
    )
    #expect(loadLatestReading(fileURL: keeping.latestReadingFileURL)?.messages.map(\.originalText) == ["Are you free today?", "Yes, after lunch"])
    keeping.recorder.failingLuminances = [130]
    keeping.clock.now = Date(timeIntervalSinceReferenceDate: 1010)

    await requestTranslation(
        controller: keeping.controller,
        clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [1005, 1009])
    )

    // 2 回目の頼みは、明るさ 130 の画面で止まり、明るさ 210 の画面を読まない
    #expect(keeping.recorder.recognizedLuminances == [50, 130])
    #expect(loadLatestReading(fileURL: keeping.latestReadingFileURL)?.messages.map(\.originalText) == ["Are you free today?", "Yes, after lunch"])
}

/// 選ばれた画面のうち、Poppo のキーボードが出している読み取り結果 (訳文) が映っている画面は読み飛ばし、残りの画面だけで読み取り結果を作ること
/// (キーボードの印が映っていない画面でも、キーボードに出した訳文を発言として読み直さないため)
@Test func translationRequestSkipsSelectedScreenShowingSavedReading() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [
        50: chatScreenLines(messages: [("Are you free today?", false), ("How about lunch?", false)]),
        // 明るさ 50 の画面を読んだ時の訳文 (startKeyboardScreenKeeping の偽物の翻訳は、原文の頭に「訳: 」を付ける) が映った画面
        130: chatScreenLines(messages: [("訳: Are you free today?", false), ("訳: How about lunch?", false)]),
        210: chatScreenLines(messages: [("Great, see you at two", false), ("See you then", true)]),
    ]
    let screens = try await deliverThreeSettledScreens(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, keyboardScreensDirectoryURL: keeping.keyboardScreensDirectoryURL)
    await requestTranslation(
        controller: keeping.controller,
        clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [1001])
    )
    #expect(loadLatestReading(fileURL: keeping.latestReadingFileURL)?.messages.map(\.translatedText) == ["訳: Are you free today?", "訳: How about lunch?"])
    keeping.clock.now = Date(timeIntervalSinceReferenceDate: 1010)

    await requestTranslation(
        controller: keeping.controller,
        clock: keeping.clock,
        screenSelectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: [1005, 1009])
    )

    #expect(keeping.recorder.recognizedLuminances == [50, 130, 210])
    #expect(loadLatestReading(fileURL: keeping.latestReadingFileURL)?.messages.map(\.originalText) == ["Great, see you at two", "See you then"])
}

/// 本体アプリの画面が見えている間に落ち着いた画面も、キーボードに並べる画面として残すこと (画面を残すかを、本体アプリの画面の状態で変えない)。
/// 見える前に届いた映像の、予約してあった確かめも続けること
@Test(.timeLimit(.minutes(1))) func screenKeepingKeepsScreenWhileAppIsVisible() async throws {
    let gate = ClosedLoopScreenSampleGate()
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: { await gate.wait() })

    let firstImage = try plainScreenImage(luminance: 50)
    let secondImage = try plainScreenImage(luminance: 210)

    keeping.source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1001)) { firstImage }
    await runNextScreenSample(controller: keeping.controller, gate: gate)
    keeping.controller.handle(scenePhase: .active)
    while keeping.controller.screenKeepingTask != nil {
        await runNextScreenSample(controller: keeping.controller, gate: gate)
    }

    #expect(
        loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL)
            == [KeyboardScreen(number: 1001, capturedAt: Date(timeIntervalSinceReferenceDate: 1001))]
    )

    keeping.source.onFrameImage?(Date(timeIntervalSinceReferenceDate: 1005)) { secondImage }
    while keeping.controller.screenKeepingTask != nil {
        await runNextScreenSample(controller: keeping.controller, gate: gate)
    }

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number) == [1001, 1005])
}

/// 画面を置けなかった時は、その画面を残さないこと。置けるようになった後に、同じ画面がもう 1 度落ち着いたら、残し直すこと
/// (置けなかった画面を、残した画面として覚えない)
@Test func screenKeepingKeepsScreenAgainAfterSavingFails() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    // 残す場所と同じ名前のファイルを置いて、ディレクトリを作れなくする
    try Data().write(to: keeping.keyboardScreensDirectoryURL)

    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 50))

    #expect(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).isEmpty)

    try FileManager.default.removeItem(at: keeping.keyboardScreensDirectoryURL)
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1005, image: try plainScreenImage(luminance: 50))

    #expect(
        loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL)
            == [KeyboardScreen(number: 1005, capturedAt: Date(timeIntervalSinceReferenceDate: 1005))]
    )
}

/// 画面を残す 2 つの場所のうち片方でも無い controller は、画面をどちらの場所にも残さず、落ち着いたかの確かめも予約しないこと。
/// 翻訳を頼まれた時は、最後に受け取った映像を読むこと
@Test(arguments: [(false, false), (true, false), (false, true)])
func controllerWithoutScreenDirectoriesKeepsNoScreenAndReadsLatestFrame(
    hasKeyboardScreensDirectory: Bool, hasCaptureScreensDirectory: Bool
) async throws {
    let source = FakeScreenCaptureSource()
    let recorder = KeyboardScreenKeepingRecorder()
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let latestReadingFileURL = temporaryFileURL()
    let keyboardScreensDirectoryURL = temporaryFileURL()
    let captureScreensDirectoryURL = temporaryFileURL()
    let controller = makeKeyboardScreenKeepingController(
        source: source,
        recorder: recorder,
        clock: clock,
        latestReadingFileURL: latestReadingFileURL,
        keyboardScreensDirectoryURL: hasKeyboardScreensDirectory ? keyboardScreensDirectoryURL : nil,
        captureScreensDirectoryURL: hasCaptureScreensDirectory ? captureScreensDirectoryURL : nil,
        readingHistoryDirectoryURL: nil,
        waitForScreenSampleInterval: {}
    )
    controller.start()
    source.onEvent?(.started)
    recorder.linesByLuminance = [50: chatScreenLines(messages: [("Are you free today?", false), ("Yes, after lunch", true)])]
    clock.now = Date(timeIntervalSinceReferenceDate: 1001)
    let image = try plainScreenImage(luminance: 50)

    source.onFrameImage?(clock.now) { image }

    #expect(controller.screenKeepingTask == nil)
    // 確かめが予約されるように壊れた時も、画面が書かれたかどうかを、確かめが終わってから見るため
    await waitUntilScreenSamplesFinish(controller: controller)
    #expect(!FileManager.default.fileExists(atPath: keyboardScreensDirectoryURL.path))
    #expect(!FileManager.default.fileExists(atPath: captureScreensDirectoryURL.path))

    await requestTranslation(controller: controller, clock: clock, screenSelectionState: 0)

    #expect(recorder.recognizedLuminances == [50])
    #expect(loadLatestReading(fileURL: latestReadingFileURL)?.messages.map(\.originalText) == ["Are you free today?", "Yes, after lunch"])
}

/// 利用者が履歴を全部消した時に、キーボードに並べるために残した画面を消せなかったら、エラーを投げること (消せたと表示しないため)。
/// その時も、履歴の場所のファイルは消すこと
@Test func deletingAllReadingHistoryThrowsWhenKeptScreensCannotBeDeleted() throws {
    let readingHistoryDirectoryURL = try makeReadingHistoryDirectoryURL()
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: readingHistoryDirectoryURL, waitForScreenSampleInterval: {})
    try Data().write(to: readingHistoryDirectoryURL.appendingPathComponent("leftover"))
    try FileManager.default.createDirectory(at: keeping.keyboardScreensDirectoryURL, withIntermediateDirectories: true)
    try Data().write(to: keyboardScreenImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001))
    // 書き込めないディレクトリは、中のファイルを消せないため、ディレクトリごと消せない
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: keeping.keyboardScreensDirectoryURL.path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: keeping.keyboardScreensDirectoryURL.path)
    }

    #expect(throws: (any Error).self) {
        try keeping.controller.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: readingHistoryDirectoryURL)
    }

    #expect(keeping.controller.failedToDeleteLatestReading)
    #expect(!FileManager.default.fileExists(atPath: readingHistoryDirectoryURL.appendingPathComponent("leftover").path))
}

/// 門を閉じると、待っている処理が再開し、その後に門へ入る処理も待たずに返ること
/// (流し終えた後に門へ入った処理が、待ったまま残らないようにする)
@Test(.timeLimit(.minutes(1))) func closedScreenSampleGateDoesNotHoldWaiters() async {
    let gate = ClosedLoopScreenSampleGate()
    let waiting = Task { await gate.wait() }
    // 待つ処理が門に入るまで進める
    await Task.yield()

    gate.close()

    await waiting.value
    await gate.wait()
}

/// 取り込みを始めた時に、前の取り込みで残した画面を消せなかったら、そのことが controller に残ること (始めた時に消せたことに戻さない)
@Test func screenKeepingRemembersFailureToDeleteKeyboardScreensWhenCaptureStarts() throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.controller.stop()
    try FileManager.default.createDirectory(at: keeping.keyboardScreensDirectoryURL, withIntermediateDirectories: true)
    try Data().write(to: keyboardScreenImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: 1001))
    // 書き込めないディレクトリは、中のファイルを消せないため、ディレクトリごと消せない
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: keeping.keyboardScreensDirectoryURL.path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: keeping.keyboardScreensDirectoryURL.path)
    }
    #expect(!keeping.controller.failedToDeleteLatestReading)

    keeping.controller.start()
    keeping.source.onEvent?(.started)

    #expect(keeping.controller.failedToDeleteLatestReading)
}

/// controller が作っている途中の、訳文を重ねた画像が、すべて作り終わるまで待つ
private func waitUntilScreenTranslationOverlaysFinish(controller: ScreenCaptureController) async {
    while let task = controller.screenTranslationOverlayTasks.values.first {
        await task.value
    }
}

/// キーボードが、残した画面に訳文を重ねた画像を頼むと、その画面の文字を読んで訳し、大きく出す画像と同じ幅の画像を、キーボードと共有する場所に書くこと。
/// 読み取り結果は作らないこと (返信案を作る「返信を書く」の頼みとは別)。もう一度頼んでも、画像があれば読み直さないこと
@Test func screenTranslationOverlayRequestWritesTranslatedImageOfKeptScreen() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [200: chatScreenLines(messages: [("Are you free today?", false)])]
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))
    let screenNumber = try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).last).number
    let recognitionCountBeforeRequest = keeping.recorder.recognizedLuminances.count

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(
        try #require(
            CGImageSourceCreateWithURL(
                keyboardScreenTranslatedImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: screenNumber) as CFURL, nil
            ).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        ).width == keyboardScreenLargeImageWidth
    )
    #expect(loadKeyboardScreenTranslationFailure(directoryURL: keeping.keyboardScreensDirectoryURL, number: screenNumber) == nil)
    #expect(loadLatestReading(fileURL: keeping.latestReadingFileURL) == nil)
    #expect(keeping.recorder.recognizedLuminances.count == recognitionCountBeforeRequest + 1)

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(keeping.recorder.recognizedLuminances.count == recognitionCountBeforeRequest + 1)
    #expect(keeping.controller.screenTranslationOverlayEvents.map(\.event) == [.started, .wroteImage, .ignoredImageExists])
    #expect(keeping.controller.screenTranslationOverlayEvents.allSatisfy { $0.screenNumber == screenNumber })
}

/// 訳文を重ねた画像を作れなかった時は、画像を書かず、理由をキーボードと共有する場所に書くこと (文字が無い画面は noMessages)。
/// 残していない番号の画面を頼まれた時と、取り込みを止めた後に頼まれた時は、何も読まず、何も書かないこと
@Test func screenTranslationOverlayRequestWritesFailureOrIgnoresUnknownScreen() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [200: []]
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))
    let screenNumber = try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).last).number
    let recognitionCountBeforeRequest = keeping.recorder.recognizedLuminances.count

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber + 1, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(keeping.recorder.recognizedLuminances.count == recognitionCountBeforeRequest)
    #expect(loadKeyboardScreenTranslationFailure(directoryURL: keeping.keyboardScreensDirectoryURL, number: screenNumber + 1) == nil)

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(loadKeyboardScreenTranslationFailure(directoryURL: keeping.keyboardScreensDirectoryURL, number: screenNumber)?.reason == .noMessages)
    #expect(
        !FileManager.default.fileExists(
            atPath: keyboardScreenTranslatedImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: screenNumber).path))

    keeping.controller.stop()
    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(keeping.recorder.recognizedLuminances.count == recognitionCountBeforeRequest + 1)
    #expect(
        keeping.controller.screenTranslationOverlayEvents.map(\.event)
            == [.ignoredUnknownScreen, .started, .wroteFailure(.noMessages), .ignoredNotCapturing]
    )
}

/// 訳文を重ねる頼みで、訳す言語が端末に入っていないために訳せなかった時は、本体アプリの画面が言語のダウンロードを促せるよう、その言語の組を持つこと。
/// 言語が入った後にもう一度頼まれて訳せた時は、nil に戻すこと
@Test func screenTranslationOverlayRequestKeepsMissingLanguagesUntilTranslationSucceeds() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [200: chatScreenLines(messages: [("Are you free today?", false)])]
    keeping.recorder.translationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))
    let screenNumber = try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).last).number

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)
    #expect(keeping.controller.missingTranslationLanguages?.source == Locale.Language(identifier: "en"))
    #expect(keeping.controller.missingTranslationLanguages?.target == Locale.Language(identifier: "ja"))

    keeping.recorder.translationError = nil
    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)
    #expect(keeping.controller.missingTranslationLanguages == nil)
}

/// 訳文を重ねた画像を作れなかった画面を、もう一度頼まれて作れた時は、前に書いた作れなかった理由を消して、画像を書くこと
@Test func screenTranslationOverlayRequestReplacesFailureWithTranslatedImageOnRetry() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [200: []]
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))
    let screenNumber = try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).last).number
    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)
    #expect(loadKeyboardScreenTranslationFailure(directoryURL: keeping.keyboardScreensDirectoryURL, number: screenNumber)?.reason == .noMessages)

    keeping.recorder.linesByLuminance = [200: chatScreenLines(messages: [("Are you free today?", false)])]
    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(loadKeyboardScreenTranslationFailure(directoryURL: keeping.keyboardScreensDirectoryURL, number: screenNumber) == nil)
    #expect(
        FileManager.default.fileExists(
            atPath: keyboardScreenTranslatedImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: screenNumber).path))
}

/// 言語のダウンロードが終わった時は、残している画面の、訳文を重ねた画像を消すこと (言語が入る前に作った画像は、入った言語で訳し直した結果ではないため)。
/// 次に頼まれた時に、作り直すこと
@Test func finishLanguageDownloadDeletesTranslationOverlayImagesToRemake() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [200: chatScreenLines(messages: [("Are you free today?", false)])]
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))
    let screenNumber = try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).last).number
    let translatedImageFileURL = keyboardScreenTranslatedImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: screenNumber)
    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)
    #expect(FileManager.default.fileExists(atPath: translatedImageFileURL.path))

    keeping.controller.finishLanguageDownload(source: Locale.Language(identifier: "fr"), target: Locale.Language(identifier: "ja"))
    #expect(!FileManager.default.fileExists(atPath: translatedImageFileURL.path))

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)
    #expect(FileManager.default.fileExists(atPath: translatedImageFileURL.path))
}

/// 言語のダウンロードが終わった時は、残している画面の、作れなかった理由も消すこと (理由が残ると、先に作っておく処理がその画面を作り直さない)
@Test func finishLanguageDownloadDeletesTranslationOverlayFailures() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [200: chatScreenLines(messages: [("Are you free today?", false)])]
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))
    let failureFileURL = keyboardScreenTranslationFailureFileURL(
        directoryURL: keeping.keyboardScreensDirectoryURL,
        number: try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).last).number)
    try Data(KeyboardTranslationFailure.languageNotInstalled.rawValue.utf8).write(to: failureFileURL)

    keeping.controller.finishLanguageDownload(source: Locale.Language(identifier: "fr"), target: Locale.Language(identifier: "ja"))
    #expect(!FileManager.default.fileExists(atPath: failureFileURL.path))
}

/// 訳文を重ねた画像を作っている間に、言語のダウンロードが終わった時は、作っていた結果 (言語が入る前の翻訳) を使わず、作り直してから画像を書くこと
@Test func finishLanguageDownloadRemakesTranslationOverlayBeingMade() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [200: chatScreenLines(messages: [("Are you free today?", false)])]
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))

    keeping.controller.handleScreenTranslationOverlayRequest(
        screenNumber: try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).last).number, isPrefetch: false)
    // 作る処理は、まだ始まったばかり (終わるのは、次に main を空けた後)
    keeping.controller.finishLanguageDownload(source: Locale.Language(identifier: "fr"), target: Locale.Language(identifier: "ja"))
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(keeping.controller.screenTranslationOverlayEvents.map(\.event) == [.started, .remakingForInvalidatedImage, .started, .wroteImage])
}

/// 画面を残す数の上限を超えて古い画面を消す時に、その画面の、訳文を重ねた画像と作れなかった理由のファイルも消すこと (残る画面のものは消さない)
@Test func savingKeyboardScreenOverLimitDeletesTranslationOverlayFilesOfRemovedScreen() throws {
    let keyboardScreensDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "KeyboardScreenKeepingTests-\(UUID().uuidString)")
    let captureScreensDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "KeyboardScreenKeepingTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: keyboardScreensDirectoryURL, withIntermediateDirectories: true)
    let screens = (0..<keyboardScreenCountLimit).map {
        KeyboardScreen(number: UInt32(1000 + $0), capturedAt: Date(timeIntervalSinceReferenceDate: TimeInterval(1000 + $0)))
    }
    for number in [UInt32(1000), 1001] {
        try Data().write(to: keyboardScreenTranslatedImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: number))
        try Data().write(to: keyboardScreenTranslationFailureFileURL(directoryURL: keyboardScreensDirectoryURL, number: number))
    }

    _ = try saveKeyboardScreen(
        keyboardScreen: KeyboardScreen(number: 1100, capturedAt: Date(timeIntervalSinceReferenceDate: 1100)),
        image: try plainScreenImage(luminance: 200),
        thumbnail: try plainScreenImage(luminance: 200),
        largeImage: try plainScreenImage(luminance: 200),
        cropRange: KeyboardScreenCropRange(topEdge: 0, bottomEdge: 1, visibleBottomEdge: 1),
        screens: screens,
        keyboardScreensDirectoryURL: keyboardScreensDirectoryURL,
        captureScreensDirectoryURL: captureScreensDirectoryURL
    )

    let fileExists = { (fileURL: URL) in FileManager.default.fileExists(atPath: fileURL.path) }
    #expect(!fileExists(keyboardScreenTranslatedImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: 1000)))
    #expect(!fileExists(keyboardScreenTranslationFailureFileURL(directoryURL: keyboardScreensDirectoryURL, number: 1000)))
    #expect(fileExists(keyboardScreenTranslatedImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: 1001)))
    #expect(fileExists(keyboardScreenTranslationFailureFileURL(directoryURL: keyboardScreensDirectoryURL, number: 1001)))
}

/// 訳文を重ねた画像を作っている最中に、同じ画面をもう一度頼まれても、2 回目は始めないこと (文字の読み取りは 1 回だけ)
@Test func screenTranslationOverlayRequestIsNotStartedTwiceWhileMaking() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [200: chatScreenLines(messages: [("Are you free today?", false)])]
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))
    let screenNumber = try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).last).number
    let recognitionCountBeforeRequest = keeping.recorder.recognizedLuminances.count

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    #expect(keeping.controller.screenTranslationOverlayTasks.count == 1)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(keeping.recorder.recognizedLuminances.count == recognitionCountBeforeRequest + 1)
    #expect(keeping.controller.screenTranslationOverlayEvents.map(\.event) == [.started, .ignoredAlreadyMaking, .wroteImage])
}

/// 訳す先の言語を選び直した後に頼まれた時は、前の言語で作った、訳文を重ねた画像 (頼まれた画面のものも、ほかの画面のものも) を消して作り直すこと。
/// 言語が同じまま頼まれた時は、ほかの画面の画像を消さないこと
@Test func screenTranslationOverlayRequestRemakesImagesAfterTargetLanguageChange() async throws {
    let source = FakeScreenCaptureSource()
    let recorder = KeyboardScreenKeepingRecorder()
    recorder.linesByLuminance = [200: chatScreenLines(messages: [("Are you free today?", false)])]
    let clock = TestClock(now: Date(timeIntervalSinceReferenceDate: 1000))
    let keyboardScreensDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "KeyboardScreenKeepingTests-\(UUID().uuidString)")
    var targetLanguage = Locale.Language(identifier: "ja")
    var translatedTargetLanguages: [Locale.Language] = []
    let controller = ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: temporaryFileURL(),
        keyboardCaptureStatusFileURL: nil,
        keyboardChatsFileURL: nil,
        keyboardScreensDirectoryURL: keyboardScreensDirectoryURL,
        captureScreensDirectoryURL: FileManager.default.temporaryDirectory.appending(path: "KeyboardScreenKeepingTests-\(UUID().uuidString)"),
        waitForScreenSampleInterval: {},
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: nil,
        now: { clock.now },
        recognizeTextLines: { try recorder.recognizeTextLines(image: $0) },
        translateTexts: { texts, language in
            translatedTargetLanguages.append(language)
            return texts.map { "訳: \($0)" }
        },
        selectedReplyModel: { .onDevice },
        canGenerateReplies: { _ in false },
        generateReplyTexts: { _, _, _, _ in [] },
        selectedTranslationMethod: { .translationFramework },
        selectedTargetLanguage: { targetLanguage },
        selectedChatPartnerRelationship: { nil },
        generateTranslationsAndReplies: { _, _, _, _, _ in ([], []) },
        selectedChatReadingMethod: { .textRecognition },
        prefetchesScreenTranslationOverlays: { false },
        recognizeCutOffMessageEdges: { _, _ in (nil, nil) },
        readChatFromImage: { _, _, _, _, _ in ([], [], nil) }
    )
    controller.start()
    source.onEvent?(.started)
    await deliverSettledScreen(source: source, controller: controller, clock: clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))
    await deliverSettledScreen(source: source, controller: controller, clock: clock, receivedAt: 1002, image: try plainScreenImage(luminance: 20))
    let screenNumbers = loadKeyboardScreens(directoryURL: keyboardScreensDirectoryURL).map(\.number)
    try #require(screenNumbers.count == 2)
    let translatedImageExists = { (screenNumber: UInt32) in
        FileManager.default.fileExists(atPath: keyboardScreenTranslatedImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: screenNumber).path)
    }
    for screenNumber in screenNumbers {
        controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
        await waitUntilScreenTranslationOverlaysFinish(controller: controller)
    }
    #expect(screenNumbers.allSatisfy(translatedImageExists))
    #expect(translatedTargetLanguages == [Locale.Language(identifier: "ja"), Locale.Language(identifier: "ja")])

    controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumbers[0], isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: controller)
    #expect(screenNumbers.allSatisfy(translatedImageExists))
    #expect(translatedTargetLanguages.count == 2)

    targetLanguage = Locale.Language(identifier: "ko")
    controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumbers[0], isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: controller)

    #expect(translatedImageExists(screenNumbers[0]))
    #expect(!translatedImageExists(screenNumbers[1]))
    #expect(translatedTargetLanguages.last == Locale.Language(identifier: "ko"))
    #expect(translatedTargetLanguages.count == 3)

    // 作っている最中に言語を選び直して頼まれた時は、前の言語で作った画像を書かず、今の言語で作り直す
    targetLanguage = Locale.Language(identifier: "ja")
    controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumbers[1], isPrefetch: false)
    targetLanguage = Locale.Language(identifier: "fr")
    controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumbers[1], isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: controller)

    #expect(translatedImageExists(screenNumbers[1]))
    #expect(translatedTargetLanguages.suffix(2) == [Locale.Language(identifier: "ja"), Locale.Language(identifier: "fr")])
    #expect(
        controller.screenTranslationOverlayEvents.suffix(5).map(\.event)
            == [.started, .ignoredAlreadyMaking, .remakingForInvalidatedImage, .started, .wroteImage]
    )
}

/// 訳文を重ねた画像を作っている間に取り込みを止めた時は、画像も理由も書かず、控えに、書かなかったことを足すこと
@Test func screenTranslationOverlayRequestRecordsDropWhenCaptureEndsWhileMaking() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [200: chatScreenLines(messages: [("Are you free today?", false)])]
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))

    keeping.controller.handleScreenTranslationOverlayRequest(
        screenNumber: try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).last).number, isPrefetch: false)
    keeping.controller.stop()
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(keeping.controller.screenTranslationOverlayEvents.map(\.event) == [.started, .droppedCaptureEndedOrScreenRemoved])
}

/// 訳文を重ねた画像の頼みの控えは、上限 (screenTranslationOverlayEventLimit) ちょうどまでは全部残し、上限を超えたら古い方から捨てること
@Test func screenTranslationOverlayEventsKeepNewestUpToLimit() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})

    for screenNumber in 1...UInt32(screenTranslationOverlayEventLimit) {
        keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    }
    #expect(keeping.controller.screenTranslationOverlayEvents.map(\.screenNumber) == Array(1...UInt32(screenTranslationOverlayEventLimit)))

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: UInt32(screenTranslationOverlayEventLimit) + 1, isPrefetch: false)
    #expect(keeping.controller.screenTranslationOverlayEvents.map(\.screenNumber) == Array(2...UInt32(screenTranslationOverlayEventLimit) + 1))
    #expect(keeping.controller.screenTranslationOverlayEvents.allSatisfy { $0.event == .ignoredUnknownScreen })
}

/// 画面を残す 2 つの場所のうち片方でも無い controller は、取り込み中に訳文を重ねた画像を頼まれても始めず、控えに、始めなかったことを足すこと
@Test(arguments: [(false, false), (true, false), (false, true)])
func screenTranslationOverlayRequestIsIgnoredWithoutScreenDirectories(hasKeyboardScreensDirectory: Bool, hasCaptureScreensDirectory: Bool) {
    let source = FakeScreenCaptureSource()
    let controller = makeKeyboardScreenKeepingController(
        source: source,
        recorder: KeyboardScreenKeepingRecorder(),
        clock: TestClock(now: Date(timeIntervalSinceReferenceDate: 1000)),
        latestReadingFileURL: temporaryFileURL(),
        keyboardScreensDirectoryURL: hasKeyboardScreensDirectory ? temporaryFileURL() : nil,
        captureScreensDirectoryURL: hasCaptureScreensDirectory ? temporaryFileURL() : nil,
        readingHistoryDirectoryURL: nil,
        waitForScreenSampleInterval: {}
    )
    controller.start()
    source.onEvent?(.started)
    #expect(controller.status == .capturing)

    controller.handleScreenTranslationOverlayRequest(screenNumber: 1, isPrefetch: false)

    #expect(controller.screenTranslationOverlayEvents.map(\.event) == [.ignoredNotCapturing])
    #expect(controller.screenTranslationOverlayTasks.isEmpty)
}

/// 訳文を重ねた画像を作れず、キーボードと共有する場所に理由も書けなかった時は、控えに、書けなかったことを、作れなかった理由と一緒に足すこと
@Test func screenTranslationOverlayRequestRecordsFailureToWriteReason() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [200: []]
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))
    let screenNumber = try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).last).number
    // 元の大きさの画面は別の場所 (captureScreensDirectoryURL) から読むため、書けなくしても画面の読み取りまでは進む
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: keeping.keyboardScreensDirectoryURL.path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: keeping.keyboardScreensDirectoryURL.path)
    }

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(keeping.controller.screenTranslationOverlayEvents.map(\.event) == [.started, .failedToWriteFailure(.noMessages)])
    #expect(loadKeyboardScreenTranslationFailure(directoryURL: keeping.keyboardScreensDirectoryURL, number: screenNumber) == nil)
}

/// 訳文を重ねた画像を作れたのに書けなかった時は、理由 (failed) をキーボードと共有する場所に書き、控えに足すこと。
/// 書けるようになってからもう一度頼まれた時は、画像を書くこと
@Test func screenTranslationOverlayRequestWritesFailureWhenImageCannotBeWritten() async throws {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.linesByLuminance = [200: chatScreenLines(messages: [("Are you free today?", false)])]
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))
    let screenNumber = try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).last).number
    let translatedImageFileURL = keyboardScreenTranslatedImageFileURL(directoryURL: keeping.keyboardScreensDirectoryURL, number: screenNumber)

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    // 頼む前に置くと、画像が既にあるものとして始めないため、作り始めた後に置く。画像のファイルはディレクトリを置き換えられず、画像だけが書けない
    try FileManager.default.createDirectory(at: translatedImageFileURL, withIntermediateDirectories: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(keeping.controller.screenTranslationOverlayEvents.map(\.event) == [.started, .wroteFailure(.failed)])
    #expect(loadKeyboardScreenTranslationFailure(directoryURL: keeping.keyboardScreensDirectoryURL, number: screenNumber)?.reason == .failed)

    try FileManager.default.removeItem(at: translatedImageFileURL)
    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(keeping.controller.screenTranslationOverlayEvents.suffix(2).map(\.event) == [.started, .wroteImage])
    #expect(imageFileSize(fileURL: translatedImageFileURL) != nil)
}

/// キーボードに並ぶ画面を 3 枚残した後 (全面を塗った画面 2 枚と、Poppo のキーボードが映った画面 1 枚) の、取り込み中の一式と、残した画面の番号 (古い順) を返す。
/// どの画面にも発言が 1 つ読める。prefetches は、訳文を重ねた画像を先に作っておくか
private func startKeepingThreeScreensEndingWithKeyboard(prefetches: Bool) async throws -> (
    recorder: KeyboardScreenKeepingRecorder, source: FakeScreenCaptureSource, clock: TestClock, controller: ScreenCaptureController,
    keyboardScreensDirectoryURL: URL, screenNumbers: [UInt32]
) {
    let keeping = startKeyboardScreenKeeping(readingHistoryDirectoryURL: nil, waitForScreenSampleInterval: {})
    keeping.recorder.prefetchesScreenTranslationOverlays = prefetches
    // 20・200 は全面を塗った画面、128 は keyboardShownScreenImage(gray: 0.5, …) のキーボードより上の明るさ、230 は gray: 0.9 の明るさ
    keeping.recorder.linesByLuminance = Dictionary(
        uniqueKeysWithValues: [20, 200, 128, 230].map { ($0, chatScreenLines(messages: [("Are you free today?", false)])) })
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1001, image: try plainScreenImage(luminance: 200))
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1002, image: try plainScreenImage(luminance: 20))
    #expect(keeping.controller.screenTranslationOverlayEvents.isEmpty)
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1003,
        image: try keyboardShownScreenImage(gray: 0.5, keyboardGray: 0.2, topEdge: 0.6))
    let screenNumbers = loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number).sorted()
    try #require(screenNumbers.count == 3)
    return (keeping.recorder, keeping.source, keeping.clock, keeping.controller, keeping.keyboardScreensDirectoryURL, screenNumbers)
}

/// directoryURL に、番号 screenNumber の画面の、訳文を重ねた画像のファイルがあるかを返す
private func translatedImageExists(directoryURL: URL, screenNumber: UInt32) -> Bool {
    FileManager.default.fileExists(atPath: keyboardScreenTranslatedImageFileURL(directoryURL: directoryURL, number: screenNumber).path)
}

/// Poppo のキーボードが映った画面が落ち着くと、頼まれなくても、新しい方から 2 枚の訳文を重ねた画像を作ること
/// (キーボードが映っていない間は作らない。3 枚目より古い画面は作らない)。画面がもう一度落ち着いても、作った画面を作り直さず、控えも増やさないこと
@Test func keyboardShownScreenPrefetchesTranslationOverlaysOfNewestTwoScreens() async throws {
    let keeping = try await startKeepingThreeScreensEndingWithKeyboard(prefetches: true)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(!translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: keeping.screenNumbers[0]))
    #expect(translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: keeping.screenNumbers[1]))
    #expect(translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: keeping.screenNumbers[2]))
    #expect(keeping.controller.screenTranslationOverlayEvents.map(\.event) == [.startedPrefetch, .startedPrefetch, .wroteImage, .wroteImage])

    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1004,
        image: try keyboardShownScreenImage(gray: 0.5, keyboardGray: 0.2, topEdge: 0.6))
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(keeping.controller.screenTranslationOverlayEvents.count == 4)
}

/// 利用者が先に作らない設定にしている時は、Poppo のキーボードが映った画面が落ち着いても、訳文を重ねた画像を作らないこと
@Test func keyboardShownScreenDoesNotPrefetchTranslationOverlaysWhenOptedOut() async throws {
    let keeping = try await startKeepingThreeScreensEndingWithKeyboard(prefetches: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(keeping.controller.screenTranslationOverlayEvents.isEmpty)
    #expect(keeping.screenNumbers.allSatisfy { !translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: $0) })
}

/// 先に作っている途中に、もっと新しい画面が残ると、新しい方から 2 枚に入らなくなった画面の処理を止めて何も書かず、新しい画面を作ること
/// (先に作る処理が始めなかったことは、控えに足さない)。
/// 止める前に利用者に頼まれた画面は、止めずに作ること。止めた後、その処理が終わる前に利用者に頼まれた画面は、止めた処理の結果を使わずに作り直すこと。
/// (翻訳が止められても最後まで動いて作れていた時は、作り直さずにその画像を使う)。
/// olderScreenRequestTiming は、2 枚から外れる画面を利用者が頼む時
/// (0: 頼まない、1: 止める前、2: 止めた後で処理が終わる前、3: 2 と同じ時で、翻訳が取り消しに応じない)
@Test(arguments: [0, 1, 2, 3])
func newerKeptScreenStopsPrefetchOfScreenOutOfNewestTwo(olderScreenRequestTiming: Int) async throws {
    let keeping = try await startKeepingThreeScreensEndingWithKeyboard(prefetches: false)
    keeping.recorder.translationsRespondToCancellation = olderScreenRequestTiming != 3
    keeping.recorder.holdsTranslations = true
    keeping.recorder.prefetchesScreenTranslationOverlays = true
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1004,
        image: try keyboardShownScreenImage(gray: 0.5, keyboardGray: 0.2, topEdge: 0.6))
    while keeping.recorder.heldTranslations.count < 2 {
        await Task.yield()
    }
    if olderScreenRequestTiming == 1 {
        keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: keeping.screenNumbers[1], isPrefetch: false)
    }

    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1005,
        image: try keyboardShownScreenImage(gray: 0.9, keyboardGray: 0.2, topEdge: 0.6))
    while keeping.recorder.heldTranslations.count < 3 {
        await Task.yield()
    }
    if olderScreenRequestTiming >= 2 {
        keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: keeping.screenNumbers[1], isPrefetch: false)
    }
    keeping.recorder.openTranslations()
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    let newestScreenNumber = try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number).max())
    #expect(newestScreenNumber > keeping.screenNumbers[2])
    #expect(translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: newestScreenNumber))
    #expect(translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: keeping.screenNumbers[2]))
    #expect(
        translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: keeping.screenNumbers[1])
            == (olderScreenRequestTiming != 0))
    #expect(loadKeyboardScreenTranslationFailure(directoryURL: keeping.keyboardScreensDirectoryURL, number: keeping.screenNumbers[1]) == nil)
    #expect(
        keeping.controller.screenTranslationOverlayEvents.contains {
            $0.screenNumber == keeping.screenNumbers[1] && $0.event == .droppedPrefetchForNewerScreen
        } == (olderScreenRequestTiming == 0))
    // 始めなかったこと (ignoredAlreadyMaking) を控えるのは、利用者に頼まれた時だけ (この中では、作っている途中の画面を頼んだ 1 回)
    #expect(
        keeping.controller.screenTranslationOverlayEvents.filter { $0.event == .ignoredAlreadyMaking }.map(\.screenNumber)
            == (olderScreenRequestTiming == 0 ? [] : [keeping.screenNumbers[1]]))
    // 作り直し (頼まれた処理としての started) があるのは、止めた処理が作れなかった時だけ
    #expect(
        keeping.controller.screenTranslationOverlayEvents.contains { $0.screenNumber == keeping.screenNumbers[1] && $0.event == .started }
            == (olderScreenRequestTiming == 2))
}

/// 先に作って作れなかった画面 (文字が無い) は、画面がもう一度落ち着いても読み直さず、利用者に頼まれた時は作り直すこと
@Test func prefetchDoesNotRetryScreenThatFailedUntilUserRequests() async throws {
    let keeping = try await startKeepingThreeScreensEndingWithKeyboard(prefetches: false)
    keeping.recorder.linesByLuminance = [20: [], 200: [], 128: [], 230: []]
    keeping.recorder.prefetchesScreenTranslationOverlays = true
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1004,
        image: try keyboardShownScreenImage(gray: 0.5, keyboardGray: 0.2, topEdge: 0.6))
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)
    let recognitionCountAfterPrefetch = keeping.recorder.recognizedLuminances.count
    #expect(
        keeping.controller.screenTranslationOverlayEvents.map(\.event)
            == [.startedPrefetch, .startedPrefetch, .wroteFailure(.noMessages), .wroteFailure(.noMessages)])

    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1005,
        image: try keyboardShownScreenImage(gray: 0.5, keyboardGray: 0.2, topEdge: 0.6))
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)
    #expect(keeping.recorder.recognizedLuminances.count == recognitionCountAfterPrefetch)

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: keeping.screenNumbers[2], isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)
    #expect(keeping.recorder.recognizedLuminances.count == recognitionCountAfterPrefetch + 1)
}

/// 先に作っている途中に訳す言語が選び直されて作り直す時も、利用者に頼まれていない画面は、先に作っておく処理 (止められる処理) のまま作り直すこと。
/// 作っている間に利用者が先に作らない設定へ切り替えていた時 (optsOutBeforeRemake) は、作り直しを始めないこと
@Test(arguments: [false, true])
func prefetchRemadeForChangedLanguageStaysPrefetch(optsOutBeforeRemake: Bool) async throws {
    let keeping = try await startKeepingThreeScreensEndingWithKeyboard(prefetches: false)
    keeping.recorder.holdsTranslations = true
    keeping.recorder.prefetchesScreenTranslationOverlays = true
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1004,
        image: try keyboardShownScreenImage(gray: 0.5, keyboardGray: 0.2, topEdge: 0.6))
    while keeping.recorder.heldTranslations.count < 2 {
        await Task.yield()
    }

    keeping.recorder.targetLanguage = Locale.Language(identifier: "ko")
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1005,
        image: try keyboardShownScreenImage(gray: 0.5, keyboardGray: 0.2, topEdge: 0.6))
    keeping.recorder.prefetchesScreenTranslationOverlays = !optsOutBeforeRemake
    keeping.recorder.openTranslations()
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(
        keeping.controller.screenTranslationOverlayEvents.map(\.event).sorted { "\($0)" < "\($1)" }
            == [.remakingForInvalidatedImage, .remakingForInvalidatedImage, .startedPrefetch, .startedPrefetch]
            + (optsOutBeforeRemake ? [] : [.startedPrefetch, .startedPrefetch, .wroteImage, .wroteImage]))
    #expect(translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: keeping.screenNumbers[1]) != optsOutBeforeRemake)
    #expect(translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: keeping.screenNumbers[2]) != optsOutBeforeRemake)
}

/// 先に作る処理の翻訳が、訳す言語が端末に無くて失敗しても、足りない言語の記録を入れず、訳せても、入っている記録を消さないこと
/// (記録を変えるのは、利用者に頼まれた時だけ)
@Test func prefetchDoesNotChangeMissingTranslationLanguages() async throws {
    let keeping = try await startKeepingThreeScreensEndingWithKeyboard(prefetches: false)
    keeping.recorder.translationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "ja"))
    keeping.recorder.prefetchesScreenTranslationOverlays = true
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1004,
        image: try keyboardShownScreenImage(gray: 0.5, keyboardGray: 0.2, topEdge: 0.6))
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)
    #expect(
        keeping.controller.screenTranslationOverlayEvents.map(\.event)
            == [.startedPrefetch, .startedPrefetch, .wroteFailure(.languageNotInstalled), .wroteFailure(.languageNotInstalled)])
    #expect(keeping.controller.missingTranslationLanguages == nil)

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: keeping.screenNumbers[2], isPrefetch: false)
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)
    #expect(keeping.controller.missingTranslationLanguages?.source == Locale.Language(identifier: "en"))

    keeping.recorder.translationError = nil
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1005,
        image: try keyboardShownScreenImage(gray: 0.9, keyboardGray: 0.2, topEdge: 0.6))
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)
    #expect(
        translatedImageExists(
            directoryURL: keeping.keyboardScreensDirectoryURL,
            screenNumber: try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number).max())))
    #expect(keeping.controller.missingTranslationLanguages?.source == Locale.Language(identifier: "en"))
}

/// 先に作っている途中に、利用者が先に作らない設定に切り替えた時は、もっと新しい画面が残っても、途中の処理を止めず (画像を書き)、新しい画面は始めないこと
@Test func optingOutWhilePrefetchingDoesNotStopRunningPrefetches() async throws {
    let keeping = try await startKeepingThreeScreensEndingWithKeyboard(prefetches: false)
    keeping.recorder.holdsTranslations = true
    keeping.recorder.prefetchesScreenTranslationOverlays = true
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1004,
        image: try keyboardShownScreenImage(gray: 0.5, keyboardGray: 0.2, topEdge: 0.6))
    while keeping.recorder.heldTranslations.count < 2 {
        await Task.yield()
    }

    keeping.recorder.prefetchesScreenTranslationOverlays = false
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1005,
        image: try keyboardShownScreenImage(gray: 0.9, keyboardGray: 0.2, topEdge: 0.6))
    keeping.recorder.openTranslations()
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    let newestScreenNumber = try #require(loadKeyboardScreens(directoryURL: keeping.keyboardScreensDirectoryURL).map(\.number).max())
    #expect(newestScreenNumber > keeping.screenNumbers[2])
    #expect(!translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: newestScreenNumber))
    #expect(translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: keeping.screenNumbers[1]))
    #expect(translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: keeping.screenNumbers[2]))
    #expect(keeping.controller.screenTranslationOverlayEvents.map(\.event) == [.startedPrefetch, .startedPrefetch, .wroteImage, .wroteImage])
}

/// 先に作っている途中の画面を利用者が頼んだ時は、その翻訳が、訳す言語が端末に無くて失敗すると、足りない言語の記録を入れること
/// (頼まれていない画面の失敗では入れない)
@Test func userRequestDuringPrefetchRecordsMissingTranslationLanguages() async throws {
    let keeping = try await startKeepingThreeScreensEndingWithKeyboard(prefetches: false)
    keeping.recorder.holdsTranslations = true
    keeping.recorder.translationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "ja"))
    keeping.recorder.prefetchesScreenTranslationOverlays = true
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1004,
        image: try keyboardShownScreenImage(gray: 0.5, keyboardGray: 0.2, topEdge: 0.6))
    while keeping.recorder.heldTranslations.count < 2 {
        await Task.yield()
    }
    #expect(keeping.controller.missingTranslationLanguages == nil)

    keeping.controller.handleScreenTranslationOverlayRequest(screenNumber: keeping.screenNumbers[2], isPrefetch: false)
    keeping.recorder.openTranslations()
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(keeping.controller.missingTranslationLanguages?.source == Locale.Language(identifier: "en"))
    #expect(keeping.controller.missingTranslationLanguages?.target == Locale.Language(identifier: "ja"))
}

/// 先に作って、訳す言語が端末に無くて作れなかった画面は、訳す言語が選び直されると、作れなかった理由が消え、次に画面が落ち着いた時に先に作り直されること
@Test func prefetchRetriesFailedScreensAfterTargetLanguageChange() async throws {
    let keeping = try await startKeepingThreeScreensEndingWithKeyboard(prefetches: false)
    keeping.recorder.translationError = ChatReadingError.languageNotInstalled(
        source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "ja"))
    keeping.recorder.prefetchesScreenTranslationOverlays = true
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1004,
        image: try keyboardShownScreenImage(gray: 0.5, keyboardGray: 0.2, topEdge: 0.6))
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)
    #expect(
        loadKeyboardScreenTranslationFailure(directoryURL: keeping.keyboardScreensDirectoryURL, number: keeping.screenNumbers[2])?.reason
            == .languageNotInstalled)

    keeping.recorder.translationError = nil
    keeping.recorder.targetLanguage = Locale.Language(identifier: "ko")
    await deliverSettledScreen(
        source: keeping.source, controller: keeping.controller, clock: keeping.clock, receivedAt: 1005,
        image: try keyboardShownScreenImage(gray: 0.5, keyboardGray: 0.2, topEdge: 0.6))
    await waitUntilScreenTranslationOverlaysFinish(controller: keeping.controller)

    #expect(loadKeyboardScreenTranslationFailure(directoryURL: keeping.keyboardScreensDirectoryURL, number: keeping.screenNumbers[2]) == nil)
    #expect(translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: keeping.screenNumbers[1]))
    #expect(translatedImageExists(directoryURL: keeping.keyboardScreensDirectoryURL, screenNumber: keeping.screenNumbers[2]))
}
