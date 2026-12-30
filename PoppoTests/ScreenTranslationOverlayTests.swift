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

/// 上下に伸びる字の無い行 (枠の高さが半分ほどになる) は、文字の大きさを比べる高さを補って、前後の行と同じかたまりに入ること (文の最後の行でも、最初の行でも)。
/// 1 行だけの時は、かたまりの行の高さが、補った高さになること。見出しのすぐ下の、上下に伸びる字のある小さい本文は、別のかたまりのままにすること
@Test func overlayTextBlocksJoinLinesWithoutAscendersAndDescenders() {
    let blocks = overlayTextBlocks(lines: [
        RecognizedTextLine(text: "Please bring the printed tickets with you when you", boundingBox: CGRect(x: 0.1, y: 0.10, width: 0.7, height: 0.023)),
        // 上に伸びる字が無い分、枠の上の端が下がり、前の行との空きが広い (0.010。補う前の枠の高さ 0.010 の 0.7 倍を超える)
        RecognizedTextLine(text: "come.", boundingBox: CGRect(x: 0.1, y: 0.133, width: 0.1, height: 0.010)),
        RecognizedTextLine(text: "no rooms are", boundingBox: CGRect(x: 0.1, y: 0.30, width: 0.3, height: 0.010)),
        RecognizedTextLine(text: "left for Friday", boundingBox: CGRect(x: 0.1, y: 0.315, width: 0.4, height: 0.023)),
        RecognizedTextLine(text: "sure", boundingBox: CGRect(x: 0.1, y: 0.50, width: 0.1, height: 0.010)),
        RecognizedTextLine(text: "Team meeting", boundingBox: CGRect(x: 0.1, y: 0.70, width: 0.5, height: 0.04)),
        RecognizedTextLine(text: "See you at noon", boundingBox: CGRect(x: 0.1, y: 0.75, width: 0.3, height: 0.02)),
    ])
    #expect(
        blocks.map(\.text) == [
            "Please bring the printed tickets with you when you come.", "no rooms are left for Friday", "sure", "Team meeting", "See you at noon",
        ])
    // 0.0001: 小数の掛け算の誤差の分
    #expect(blocks.map { ($0.lineHeight * 10000).rounded() / 10000 } == [0.023, 0.023, 0.023, 0.04, 0.02])
}

/// 上にも下にも伸びない小文字と低い句読点だけの文だけを、上下に伸びる字の無い行とみなすこと (大文字・数字・上下に伸びる小文字・英字の無い文は当たらない)
@Test func isXHeightOnlyIsTrueOnlyForLowLetters() {
    #expect(isXHeightOnly(text: "come."))
    #expect(isXHeightOnly(text: "no, we can use more"))
    #expect(!isXHeightOnly(text: "Come."))
    #expect(!isXHeightOnly(text: "hello"))
    #expect(!isXHeightOnly(text: "ago"))
    #expect(!isXHeightOnly(text: "9:13"))
    #expect(!isXHeightOnly(text: "..."))
    #expect(!isXHeightOnly(text: "新着"))
    #expect(!isXHeightOnly(text: ""))
}

/// 同じ画面のかたまりの文字の大きさ: 行の高さが真ん中に近いかたまりは、真ん中の行の高さから同じ大きさにし、大きく違うかたまり (見出し) は自分の行の高さから決めること。
/// 収まらないかたまりがある時は、すべてのかたまりを同じ比で縮め、下限でも収まらない時は下限にすること
@Test func overlayFontSizesAreUniformWithinScreen() {
    // 真ん中 (並べた時の 4 つのうち 3 番目) の行の高さは 24。18 と 20 は近い (1.35 倍まで) ため 24 から、40 は自分の高さから決める
    #expect(overlayFontSizes(lineHeights: [18, 20, 24, 40]) { _, _ in true }.map { ($0 * 100).rounded() / 100 } == [19.2, 19.2, 19.2, 32])
    // 28 は 20 の 1.35 倍を超えるため、それぞれの行の高さから決める
    #expect(overlayFontSizes(lineHeights: [20, 28]) { _, _ in true }.map { ($0 * 100).rounded() / 100 } == [16, 22.4])
    // 2 つ目のかたまりが 13 以下でないと収まらない時は、1 つ目も同じ比 (0.8) で縮める
    #expect(
        overlayFontSizes(lineHeights: [20, 20, 40]) { blockIndex, fontSize in blockIndex != 1 || fontSize <= 13 }.map { ($0 * 100).rounded() / 100 }
            == [12.8, 12.8, 25.6])
    // どれだけ縮めても収まらない時は、下限 (0.6)
    #expect(overlayFontSizes(lineHeights: [20]) { _, _ in false }.map { ($0 * 100).rounded() / 100 } == [9.6])
    #expect(overlayFontSizes(lineHeights: []) { _, _ in true }.isEmpty)
}

/// 文は、書かれている言語ごとの組に分かれ、訳す先の言語の文はどの組にも入らず、言語を判定できない文と、短くて判定を当てにできない文は、
/// 文字のいちばん多い組に入ること (その組が後ろにあっても)。組は、入れた後の最初の文の順に並ぶこと。
/// 外国語と判定できた文が無い時は、判定できない文だけの組になり、訳す先の言語の文だけの時は空になること
@Test func overlayTextLanguageGroupsSplitTextsByLanguage() {
    let japanese = Locale.Language(identifier: "ja")
    #expect(
        overlayTextLanguageGroups(
            texts: [
                "8:34",
                "Bonjour à tous, voici la nouvelle version de notre application.",
                "新着メッセージがあります",
                "The meeting room on the second floor is booked for tomorrow morning from nine to eleven.",
                "Hi",
                "Please let me know if the schedule does not work for you and we will find another time.",
            ], targetLanguage: japanese) == [[0, 3, 4, 5], [1]])
    #expect(overlayTextLanguageGroups(texts: ["新着メッセージがあります", "8:34", "Hi"], targetLanguage: japanese) == [[1, 2]])
    #expect(overlayTextLanguageGroups(texts: ["新着メッセージがあります", "これは日本語で書かれた文です"], targetLanguage: japanese).isEmpty)
    #expect(overlayTextLanguageGroups(texts: [], targetLanguage: japanese).isEmpty)
}

/// 言語を判定できない文は、文の数ではなく、文字の数の合計がいちばん多い組に入ること (フランス語は長い 1 文、英語は短めの 2 文)
@Test func overlayTextLanguageGroupsPutUndeterminedTextsIntoGroupWithMostCharacters() {
    #expect(
        overlayTextLanguageGroups(
            texts: [
                "The meeting room is booked.",
                "Please arrive ten minutes early.",
                "Bonjour à tous, voici la nouvelle version de notre application, avec une interface plus simple et plus rapide pour tous les utilisateurs.",
                "8:34",
            ], targetLanguage: Locale.Language(identifier: "ja")) == [[0, 1], [2, 3]])
}

/// 行の高さが真ん中より低いかたまりの訳文が、下限まで縮めても収まらない時は、そのかたまりだけ、自分の行の高さから決めた下限まで下げること
/// (真ん中の高さに引き上げたままだと、そろえる前は収まっていた訳文の末尾が欠ける)
@Test func overlayFontSizesShrinkLowerBlockToItsOwnMinimumWhenItDoesNotFit() {
    // 18 のかたまりは、大きさ 9 以下でないと収まらない。真ん中 (24) からの下限は 11.52、自分の高さからの下限は 8.64
    #expect(
        overlayFontSizes(lineHeights: [18, 24, 24]) { blockIndex, fontSize in blockIndex != 0 || fontSize <= 9 }.map { ($0 * 100).rounded() / 100 }
            == [8.64, 11.52, 11.52])
}

/// 描画は、画面でそろえた大きさを使うこと: 同じ行の高さの 2 つのかたまりのうち、片方の訳文が長くて縮む時は、もう片方の短い訳文も小さく描かれる
/// (短い訳文の枠の中の、背景と違う色の画素が、隣の訳文が短い時より少なくなる)
@Test func renderTranslationOverlayDrawsUniformFontSizeWithinScreen() throws {
    let inkCount = { (neighborText: String) in
        let overlaid = try #require(
            renderTranslationOverlay(
                image: try barImage(background: 240, bar: CGRect(x: 0, y: 0, width: 1, height: 1), barLuminance: 240),
                blocks: [("あいう", CGRect(x: 0.05, y: 0.1, width: 0.9, height: 0.3), 0.3), (neighborText, CGRect(x: 0.05, y: 0.6, width: 0.9, height: 0.3), 0.3)]))
        // 短い訳文の枠の中 (上から 10〜40 行) の、背景より暗い画素の数
        return try (10..<40).reduce(0) { count, row in
            try (10..<190).reduce(count) { try redValue(image: overlaid, column: $1, row: row) < 200 ? $0 + 1 : $0 }
        }
    }
    #expect(try inkCount(String(repeating: "長い訳文です。", count: 12)) < inkCount("えお"))
}

/// 短い文 (20 文字より短い) は、訳す先の言語と判定された時だけ言語を返し、ほかの言語と判定された時は、判定できない文として扱うこと (19 文字は扱い、20 文字は扱わない)
@Test func overlayTextLanguageKeyIgnoresDetectionOfShortForeignTexts() {
    let japanese = Locale.Language(identifier: "ja")
    #expect(overlayTextLanguageKey(text: "Hi", targetLanguage: japanese) == nil)
    #expect(overlayTextLanguageKey(text: "こんにちは", targetLanguage: japanese) == "ja-Jpan")
    #expect(overlayTextLanguageKey(text: "The meeting room on the second floor is booked.", targetLanguage: japanese) == "en-Latn")
    #expect(overlayTextLanguageKey(text: "8:34", targetLanguage: japanese) == nil)
    // 19 文字と 20 文字 (どちらも英語と判定される文)
    #expect("The room is booked.".count == 19)
    #expect(overlayTextLanguageKey(text: "The room is booked.", targetLanguage: japanese) == nil)
    #expect("The rooms are booked".count == 20)
    #expect(overlayTextLanguageKey(text: "The rooms are booked", targetLanguage: japanese) == "en-Latn")
}

/// 言語を比べる文字列は、文字の体系まで含み、簡体字の中国語と繁体字の中国語を分けること。体系を書いていない言語は、ふつう使う体系を補うこと
@Test func overlayLanguageKeySeparatesChineseScripts() {
    #expect(overlayLanguageKey(language: Locale.Language(identifier: "zh-Hans")) == "zh-Hans")
    #expect(overlayLanguageKey(language: Locale.Language(identifier: "zh-Hant")) == "zh-Hant")
    #expect(overlayLanguageKey(language: Locale.Language(identifier: "zh-TW")) == "zh-Hant")
    #expect(overlayLanguageKey(language: Locale.Language(identifier: "ja")) == "ja-Jpan")
    #expect(overlayLanguageKey(language: Locale.Language(identifier: "en-US")) == "en-Latn")
}

/// 訳す先が繁体字の中国語の時、簡体字の中国語の文は、訳す文として組に入ること (言語のコードだけで比べると、訳す必要が無い文として外れる)
@Test func overlayTextLanguageGroupsTranslateSimplifiedChineseToTraditionalChinese() {
    #expect(
        overlayTextLanguageGroups(
            texts: ["我们明天上午九点在二楼的会议室开会，请大家准时参加，不要迟到。"], targetLanguage: Locale.Language(identifier: "zh-Hant")) == [[0]])
    #expect(
        overlayTextLanguageGroups(
            texts: ["我们明天上午九点在二楼的会议室开会，请大家准时参加，不要迟到。"], targetLanguage: Locale.Language(identifier: "zh-Hans")
        ).isEmpty)
}

/// 枠が行の高さより低いかたまり (上下に伸びる字の無い 1 行) は、枠を行の高さまで上下に広げて塗ること (広げた範囲にある、元の枠の外の線が消える)。
/// 枠が行の高さと同じかたまりでは、同じ位置の線が残ること
@Test func renderTranslationOverlayExpandsRectToLineHeight() throws {
    // 線は、元の枠 (上から 40〜50 行) の外の、上から 28〜34 行にある
    let image = try barImage(background: 240, bar: CGRect(x: 40, y: 28, width: 100, height: 6), barLuminance: 20)
    #expect(
        abs(
            try redValue(
                image: try #require(renderTranslationOverlay(image: image, blocks: [("", CGRect(x: 0.2, y: 0.4, width: 0.5, height: 0.1), 0.3)])),
                column: 90, row: 31) - 240) <= 8)
    #expect(
        abs(
            try redValue(
                image: try #require(renderTranslationOverlay(image: image, blocks: [("", CGRect(x: 0.2, y: 0.4, width: 0.5, height: 0.1), 0.1)])),
                column: 90, row: 31) - 20) <= 8)
}

/// 訳す先の言語 (日本語) の画面の文言と、外国語の発言が混ざった画面では、外国語の発言だけを訳して重ねること (日本語の文言は訳す処理に渡さない)。
/// 言語の組のうち、訳せない言語の組があっても、訳せた組があれば画像を作ること。訳す言語が端末に無い組か、ほかの失敗の組がある時は、訳せた組があっても
/// 画像を作らずに理由を返すこと (訳す言語が端末に無いことを先に知らせる)
@Test func makeScreenTranslationOverlayImageTranslatesForeignTextsOnMixedScreen() async throws {
    let image = try barImage(background: 240, bar: CGRect(x: 40, y: 40, width: 100, height: 10), barLuminance: 20)
    let english = "The meeting room on the second floor is booked for tomorrow morning from nine to eleven."
    let french = "Bonjour à tous, voici la nouvelle version de notre application pour la photographie."
    let lines = [
        RecognizedTextLine(text: "新着メッセージがあります", boundingBox: CGRect(x: 0.1, y: 0.05, width: 0.5, height: 0.1)),
        RecognizedTextLine(text: english, boundingBox: CGRect(x: 0.1, y: 0.35, width: 0.8, height: 0.1)),
        RecognizedTextLine(text: french, boundingBox: CGRect(x: 0.1, y: 0.70, width: 0.8, height: 0.1)),
    ]
    var translatedTextGroups: [[String]] = []
    let result = { (translate: @escaping @MainActor ([String]) throws -> [String]) async -> Result<CGImage, KeyboardTranslationFailure> in
        translatedTextGroups = []
        return await makeScreenTranslationOverlayImage(
            image: image,
            targetLanguage: Locale.Language(identifier: "ja"),
            recognizeTextLines: { _ in lines },
            translateTexts: { texts, _ in
                translatedTextGroups.append(texts)
                return try translate(texts)
            }
        )
    }

    #expect((try? await result { $0.map { "訳: \($0)" } }.get()) != nil)
    #expect(translatedTextGroups == [[english], [french]])

    // 訳せない言語の組があっても、訳せた組があれば画像を作る
    #expect(
        (try? await result {
            guard $0 == [english] else {
                throw ChatReadingError.untranslatableLanguage
            }
            return ["訳"]
        }.get()) != nil)
    // 訳す言語が端末に無い組がある時は、訳せた組があっても、画像を作らずに理由を返す (言語を入れた後に、全部を訳した画像を作る)
    await #expect(throws: KeyboardTranslationFailure.languageNotInstalled) {
        try await result({
            guard $0 == [english] else {
                throw ChatReadingError.languageNotInstalled(source: Locale.Language(identifier: "fr"), target: Locale.Language(identifier: "ja"))
            }
            return ["訳"]
        }).get()
    }
    // ほかの失敗の組がある時も、訳せた組があっても、画像を作らずに失敗を返す (次に頼まれた時に作り直す)
    await #expect(throws: KeyboardTranslationFailure.failed) {
        try await result({
            guard $0 == [english] else {
                throw CocoaError(.fileReadUnknown)
            }
            return ["訳"]
        }).get()
    }

    await #expect(throws: KeyboardTranslationFailure.languageNotInstalled) {
        try await result({
            guard $0 == [english] else {
                throw ChatReadingError.languageNotInstalled(source: Locale.Language(identifier: "fr"), target: Locale.Language(identifier: "ja"))
            }
            throw ChatReadingError.untranslatableLanguage
        }).get()
    }
    // 訳す言語が端末に無い組と、ほかの失敗の組: 言語が無いことを先に知らせる
    await #expect(throws: KeyboardTranslationFailure.languageNotInstalled) {
        try await result({
            guard $0 == [english] else {
                throw ChatReadingError.languageNotInstalled(source: Locale.Language(identifier: "fr"), target: Locale.Language(identifier: "ja"))
            }
            throw CocoaError(.fileReadUnknown)
        }).get()
    }
    // 訳せない言語の組と、ほかの失敗の組: 失敗を返す
    await #expect(throws: KeyboardTranslationFailure.failed) {
        try await result({
            guard $0 == [english] else {
                throw ChatReadingError.untranslatableLanguage
            }
            throw CocoaError(.fileReadUnknown)
        }).get()
    }
    // どの組も訳せない言語: 訳す文が無い時と同じ理由を返す
    await #expect(throws: KeyboardTranslationFailure.untranslatableLanguage) {
        try await result({ _ in throw ChatReadingError.untranslatableLanguage }).get()
    }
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
            requestedAt: requestedAt, canRequest: canRequest, isRequestSent: false, hasTranslatedImage: hasTranslatedImage, failure: nil, now: Date(timeIntervalSinceReferenceDate: 1001))
    }

    #expect(state(requestedAt, false, false) == .fullAccessRequired)
    #expect(state(requestedAt, true, false) == .failed(nil))
    #expect(state(nil, false, false) == .hidden)
    #expect(state(requestedAt, false, true) == .shown)
    #expect(keyboardScreenTranslationOverlayStatusText(overlayState: .fullAccessRequired) != nil)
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
