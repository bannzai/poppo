import CoreGraphics
import Foundation
import Testing

@testable import Poppo

// 画面の文字に訳文を重ねた画像を作る処理 (Poppo/ScreenCapture/ScreenTranslationOverlay.swift) と、
// キーボードの表示の状態 (Shared/KeyboardScreenTranslationOverlay.swift) を確かめる

/// 幅 200・高さ 100 の、全面を background (0〜255 の明るさ) で塗り、bar (画素。左上が原点) を barLuminance で塗った画像を返す
private func barImage(background: Int, bar: CGRect, barLuminance: Int) throws -> CGImage {
    let context = try #require(
        CGContext(
            data: nil,
            width: 200,
            height: 100,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
    )
    context.setFillColor(CGColor(red: CGFloat(background) / 255, green: CGFloat(background) / 255, blue: CGFloat(background) / 255, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
    context.setFillColor(CGColor(red: CGFloat(barLuminance) / 255, green: CGFloat(barLuminance) / 255, blue: CGFloat(barLuminance) / 255, alpha: 1))
    // CGContext は下の端が原点
    context.fill(CGRect(x: bar.minX, y: 100 - bar.maxY, width: bar.width, height: bar.height))
    return try #require(context.makeImage())
}

/// image (幅 200) の、画素 (column, row。左上が原点) の赤の値を返す。
/// テストでは、塗った明るさとの差を 8 まで許して比べる (CGColor(red:green:blue:alpha:) の色は画素にする時に色空間の変換がかかり、
/// Mac の上の実測で 240 が 243、20 が 26 になったため)
private func redValue(image: CGImage, column: Int, row: Int) throws -> Int {
    Int(try #require(screenPixelBytes(image: image))[(row * image.width + column) * 4])
}

/// 折り返した文の行 (すぐ下・左端がそろう・高さが近い) は 1 つのかたまりにまとめ、文は空白でつなぎ、枠は行の全部を囲むこと。
/// 間が空いた行・左端が違う行・高さが大きく違う行・同じ高さに横に並ぶ行は、別のかたまりにすること
@Test func overlayTextBlocksJoinWrappedLinesOnly() {
    let blocks = overlayTextBlocks(lines: [
        RecognizedTextLine(text: "Your order has", boundingBox: CGRect(x: 0.1, y: 0.10, width: 0.5, height: 0.016)),
        RecognizedTextLine(text: "arrived.", boundingBox: CGRect(x: 0.1, y: 0.125, width: 0.3, height: 0.02)),
        // 高さは、前の行と比べる (1 行目の 0.016 とは 1.35 倍より離れているが、前の行の 0.02 とは近い)
        RecognizedTextLine(text: "Thanks.", boundingBox: CGRect(x: 0.1, y: 0.15, width: 0.3, height: 0.023)),
        // 前の行から 1 行分より空いている
        RecognizedTextLine(text: "We are open", boundingBox: CGRect(x: 0.1, y: 0.20, width: 0.4, height: 0.02)),
        // 左端が違う
        RecognizedTextLine(text: "9:13 AM", boundingBox: CGRect(x: 0.3, y: 0.225, width: 0.2, height: 0.02)),
        // 高さが大きく違う
        RecognizedTextLine(text: "Title", boundingBox: CGRect(x: 0.3, y: 0.25, width: 0.2, height: 0.04)),
        // 同じ高さに横に並ぶ
        RecognizedTextLine(text: "Right", boundingBox: CGRect(x: 0.3, y: 0.40, width: 0.2, height: 0.02)),
        RecognizedTextLine(text: "Left", boundingBox: CGRect(x: 0.05, y: 0.40, width: 0.2, height: 0.02)),
        RecognizedTextLine(text: "  ", boundingBox: CGRect(x: 0.3, y: 0.6, width: 0.2, height: 0.02)),
    ])

    #expect(blocks.map(\.text) == ["Your order has arrived. Thanks.", "We are open", "9:13 AM", "Title", "Left", "Right"])
    // 0.0001: 枠を囲み直す時の小数の誤差の分
    #expect(abs((blocks.first?.boundingBox.height ?? 0) - 0.073) < 0.0001)
    #expect(blocks.first?.boundingBox.origin == CGPoint(x: 0.1, y: 0.10))
    #expect(blocks.first?.boundingBox.width == 0.5)
    #expect(blocks.first?.lineHeight == 0.023)
}

/// 背景の色は枠の辺で最も多い色、文字の色は枠の中で背景と大きく違う色になること。背景と違う色が無い枠では、明るい背景に黒、暗い背景に白を返すこと
@Test func overlayColorsPickBackgroundAndTextColors() throws {
    let lightPixelBytes = try #require(
        screenPixelBytes(image: try barImage(background: 240, bar: CGRect(x: 40, y: 40, width: 100, height: 10), barLuminance: 20))
    )
    let lightColors = try #require(overlayColors(pixelBytes: lightPixelBytes, width: 200, height: 100, rect: CGRect(x: 30, y: 30, width: 120, height: 30)))
    #expect(abs(Int(lightColors.background.red) - 240) <= 8)
    #expect(abs(Int(lightColors.text.red) - 20) <= 8)
    #expect(overlayColors(pixelBytes: lightPixelBytes, width: 200, height: 100, rect: CGRect(x: 0, y: 0, width: 30, height: 20))?.text.red == 0)

    let darkPixelBytes = try #require(screenPixelBytes(image: try barImage(background: 20, bar: .zero, barLuminance: 20)))
    let plainDarkColors = try #require(overlayColors(pixelBytes: darkPixelBytes, width: 200, height: 100, rect: CGRect(x: 0, y: 0, width: 30, height: 20)))
    #expect(abs(Int(plainDarkColors.background.red) - 20) <= 8)
    #expect(plainDarkColors.text.red == 255)
    #expect(overlayColors(pixelBytes: darkPixelBytes, width: 200, height: 100, rect: CGRect(x: 300, y: 0, width: 30, height: 20)) == nil)
}

/// 訳文を重ねた画像では、かたまりの枠の中の元の文字 (黒い帯) が背景の色で消え、枠の外の画素は変わらないこと (訳文が空の時は、何も描かれない)
@Test func renderTranslationOverlayErasesOriginalTextInsideBlockOnly() throws {
    let image = try barImage(background: 240, bar: CGRect(x: 40, y: 40, width: 100, height: 10), barLuminance: 20)

    let overlaid = try #require(
        renderTranslationOverlay(image: image, blocks: [("", CGRect(x: 0.2, y: 0.4, width: 0.5, height: 0.1), 0.1)])
    )
    let untouched = try #require(
        renderTranslationOverlay(
            image: try barImage(background: 240, bar: CGRect(x: 40, y: 80, width: 100, height: 10), barLuminance: 20),
            blocks: [("", CGRect(x: 0.2, y: 0.4, width: 0.5, height: 0.1), 0.1)]
        )
    )

    #expect(overlaid.width == 200)
    #expect(overlaid.height == 100)
    #expect(abs(try redValue(image: image, column: 90, row: 45) - 20) <= 8)
    #expect(abs(try redValue(image: overlaid, column: 90, row: 45) - 240) <= 8)
    #expect(abs(try redValue(image: untouched, column: 90, row: 85) - 20) <= 8)
}

/// 訳文を重ねた画像では、訳文が、元の文字の色で枠の中に描かれること (枠の中に、背景でない暗い画素ができる)
@Test func renderTranslationOverlayDrawsTranslatedTextInOriginalTextColor() throws {
    let pixelBytes = try #require(
        renderTranslationOverlay(
            image: try barImage(background: 240, bar: CGRect(x: 40, y: 40, width: 100, height: 10), barLuminance: 20),
            blocks: [("■■■■■■■■", CGRect(x: 0.2, y: 0.3, width: 0.5, height: 0.3), 0.3)]
        ).flatMap { screenPixelBytes(image: $0) }
    )
    #expect((30..<60).contains { row in (40..<140).contains { Int(pixelBytes[(row * 200 + $0) * 4]) < 80 } })
    // 枠の外には描かない
    #expect(!(0..<20).contains { row in (0..<200).contains { Int(pixelBytes[(row * 200 + $0) * 4]) < 200 } })
}

/// 訳文を重ねた画像を作れなかった理由が、起きたことごとに分かれること: 文字が無い・訳す言語が端末に無い・訳せない言語・どの訳文も原文と同じ・ほかの失敗
@Test func makeScreenTranslationOverlayImageReturnsFailureByCause() async throws {
    let image = try barImage(background: 240, bar: CGRect(x: 40, y: 40, width: 100, height: 10), barLuminance: 20)
    let lines = [RecognizedTextLine(text: "Hello", boundingBox: CGRect(x: 0.2, y: 0.4, width: 0.5, height: 0.1))]
    let japanese = Locale.Language(identifier: "ja")
    let failure = { (lines: [RecognizedTextLine]?, translate: @escaping @MainActor ([String]) throws -> [String]) async -> KeyboardTranslationFailure? in
        if case .failure(let failure) = await makeScreenTranslationOverlayImage(
            image: image,
            targetLanguage: japanese,
            recognizeTextLines: { _ in
                guard let lines else {
                    throw CocoaError(.fileReadUnknown)
                }
                return lines
            },
            translateTexts: { texts, _ in try translate(texts) }
        ) {
            return failure
        }
        return nil
    }

    #expect(await failure(lines) { $0.map { "訳: \($0)" } } == nil)
    #expect(await failure(nil) { $0 } == .failed)
    #expect(await failure([]) { $0 } == .noMessages)
    #expect(await failure(lines) { _ in throw ChatReadingError.languageNotInstalled(source: Locale.Language(identifier: "en"), target: japanese) } == .languageNotInstalled)
    #expect(await failure(lines) { _ in throw ChatReadingError.untranslatableLanguage } == .untranslatableLanguage)
    #expect(await failure(lines) { $0 } == .untranslatableLanguage)
    #expect(await failure(lines) { _ in throw CocoaError(.fileReadUnknown) } == .failed)
    #expect(await failure(lines) { _ in [] } == .failed)
}

/// キーボードの、訳文を重ねる表示の状態: 求めていなければ hidden、画像があれば shown (理由が残っていても)、求めた後に書かれた理由があれば failed(理由)
/// (求めた時刻ちょうどを含む)、求める前に書かれた理由は使わず、頼めていて待つ上限までは waiting (上限ちょうどを含む)、
/// 上限を過ぎた時と頼めなかった時は failed(nil)
@Test func keyboardScreenTranslationOverlayStateFollowsRequestAndResult() {
    let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)
    let state = {
        (requestedAt: Date?, isRequestSent: Bool, hasTranslatedImage: Bool, failureWrittenAfterRequest: TimeInterval?, elapsed: TimeInterval) in
        keyboardScreenTranslationOverlayState(
            requestedAt: requestedAt,
            isCapturing: true,
            canRequest: true,
            isRequestSent: isRequestSent,
            hasTranslatedImage: hasTranslatedImage,
            failure: failureWrittenAfterRequest.map { (.noMessages, Date(timeIntervalSinceReferenceDate: 1000 + $0)) },
            now: Date(timeIntervalSinceReferenceDate: 1000 + elapsed)
        )
    }

    #expect(state(nil, true, true, 1, 0) == .hidden)
    #expect(state(requestedAt, true, true, 1, 0) == .shown)
    #expect(state(requestedAt, true, false, 1, 2) == .failed(.noMessages))
    #expect(state(requestedAt, true, false, 0, 2) == .failed(.noMessages))
    #expect(state(requestedAt, true, false, -1, 2) == .waiting)
    #expect(state(requestedAt, false, false, -1, 2) == .failed(nil))
    #expect(state(requestedAt, true, false, nil, keyboardScreenTranslationOverlayRequestTimeout) == .waiting)
    #expect(state(requestedAt, true, false, nil, keyboardScreenTranslationOverlayRequestTimeout + 1) == .failed(nil))
    #expect(state(requestedAt, false, false, nil, 0) == .failed(nil))
}

/// フルアクセスを許可されていないキーボードでは、訳文を重ねるよう求めると、頼めなかった失敗ではなく、許可の案内の状態になること
/// (求めていない時は hidden のまま、前に作られた画像がある時は画像を出す)
@Test func keyboardScreenTranslationOverlayStateRequiresFullAccessToRequest() {
    let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)
    let state = { (requestedAt: Date?, canRequest: Bool, hasTranslatedImage: Bool) in
        keyboardScreenTranslationOverlayState(
            requestedAt: requestedAt, isCapturing: true, canRequest: canRequest, isRequestSent: false, hasTranslatedImage: hasTranslatedImage, failure: nil, now: Date(timeIntervalSinceReferenceDate: 1001))
    }

    #expect(state(requestedAt, false, false) == .fullAccessRequired)
    #expect(state(requestedAt, true, false) == .failed(nil))
    #expect(state(nil, false, false) == .hidden)
    #expect(state(requestedAt, false, true) == .shown)
    #expect(keyboardScreenTranslationOverlayStatusText(overlayState: .fullAccessRequired) != nil)
}

/// 取り込みが止まっている時は、訳文を重ねるよう求めると、頼めなかった失敗でも許可の案内でもなく、取り込みを始める案内の状態になること
/// (求めていない時は hidden のまま、止まる前に作られた画像がある時は画像を出す。取り込み中は、この状態にならない)
@Test func keyboardScreenTranslationOverlayStateRequiresCapturingToRequest() {
    let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)
    let state = { (requestedAt: Date?, isCapturing: Bool, canRequest: Bool, hasTranslatedImage: Bool) in
        keyboardScreenTranslationOverlayState(
            requestedAt: requestedAt, isCapturing: isCapturing, canRequest: canRequest, isRequestSent: false, hasTranslatedImage: hasTranslatedImage, failure: nil,
            now: Date(timeIntervalSinceReferenceDate: 1001))
    }

    #expect(state(requestedAt, false, true, false) == .notCapturing)
    #expect(state(requestedAt, false, false, false) == .notCapturing)
    #expect(state(requestedAt, true, true, false) == .failed(nil))
    #expect(state(nil, false, true, false) == .hidden)
    #expect(state(requestedAt, false, true, true) == .shown)
    #expect(keyboardScreenTranslationOverlayStatusText(overlayState: .notCapturing) != nil)
}

/// 訳文を重ねる表示の状態のうち、重ねていない時と出している時は知らせる文が無く、待っている時と出せない時 (理由ごと・理由が分からない時) は文があること
@Test func keyboardScreenTranslationOverlayStatusTextExistsOnlyWhileWaitingOrFailed() {
    #expect(keyboardScreenTranslationOverlayStatusText(overlayState: .hidden) == nil)
    #expect(keyboardScreenTranslationOverlayStatusText(overlayState: .shown) == nil)
    #expect(keyboardScreenTranslationOverlayStatusText(overlayState: .waiting) != nil)
    #expect(keyboardScreenTranslationOverlayStatusText(overlayState: .failed(nil)) != nil)
    #expect(KeyboardTranslationFailure.allCases.allSatisfy { keyboardScreenTranslationOverlayStatusText(overlayState: .failed($0)) != nil })
}

/// 状態の値を置くための token が無い時は、訳文を重ねた画像の頼みを知らせず、頼めなかったと返すこと
@Test func keyboardScreenTranslationOverlayRequestIsNotPostedWithoutToken() {
    #expect(!postKeyboardScreenTranslationOverlayRequest(screenNumber: 1, notifyToken: nil))
}
