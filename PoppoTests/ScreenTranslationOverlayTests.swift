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
        renderTranslationOverlay(image: image, blocks: [("", CGRect(x: 0.2, y: 0.4, width: 0.5, height: 0.1), 0.1)], recognizedBoundingBoxes: [])
    )
    let untouched = try #require(
        renderTranslationOverlay(
            image: try barImage(background: 240, bar: CGRect(x: 40, y: 80, width: 100, height: 10), barLuminance: 20),
            blocks: [("", CGRect(x: 0.2, y: 0.4, width: 0.5, height: 0.1), 0.1)],
            recognizedBoundingBoxes: []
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
            blocks: [("■■■■■■■■", CGRect(x: 0.2, y: 0.3, width: 0.5, height: 0.3), 0.3)],
            recognizedBoundingBoxes: []
        ).flatMap { screenPixelBytes(image: $0) }
    )
    #expect((30..<60).contains { row in (40..<140).contains { Int(pixelBytes[(row * 200 + $0) * 4]) < 80 } })
    // 枠の外には描かない
    #expect(!(0..<20).contains { row in (0..<200).contains { Int(pixelBytes[(row * 200 + $0) * 4]) < 200 } })
}

/// 文の最後の、低く読まれた行は、前の行と同じかたまりに入ること (前の行の 1/1.7 まで。実測の、文の最後の短い行の比)。それより低い行と、
/// 前の行より大きく高い行 (1.35 倍を超える。発言した人の名前の行の下の本文) は、別のかたまりにすること。空きは、前の行と次の行の高い方の高さと比べること
@Test func overlayTextBlocksJoinLowerLastLineButNotMuchTallerLine() {
    let blocks = overlayTextBlocks(lines: [
        RecognizedTextLine(text: "Please bring the printed tickets with you when", boundingBox: CGRect(x: 0.1, y: 0.10, width: 0.7, height: 0.0188)),
        // 前の行の 1/1.40。枠の上の端が下がり、前の行との空き (0.013) は、この行の高さの 0.7 倍 (0.0094) を超えるが、前の行の高さの 0.7 倍 (0.0132) には収まる
        RecognizedTextLine(text: "you come.", boundingBox: CGRect(x: 0.1, y: 0.1318, width: 0.1, height: 0.0134)),
        RecognizedTextLine(text: "The meeting room on the third floor is closed", boundingBox: CGRect(x: 0.1, y: 0.30, width: 0.7, height: 0.0175)),
        // 前の行の 1/1.75 (上限の 1.7 を超える)
        RecognizedTextLine(text: "(edited)", boundingBox: CGRect(x: 0.1, y: 0.32, width: 0.1, height: 0.01)),
        RecognizedTextLine(text: "Alex 8:04", boundingBox: CGRect(x: 0.1, y: 0.50, width: 0.3, height: 0.0134)),
        // 前の行の 1.46 倍 (上限の 1.35 を超える)
        RecognizedTextLine(text: "Thanks for the update! (I added it to the shared", boundingBox: CGRect(x: 0.1, y: 0.52, width: 0.7, height: 0.0196)),
        // 前の行の 1.18 倍
        RecognizedTextLine(text: "calendar just in case)", boundingBox: CGRect(x: 0.1, y: 0.545, width: 0.3, height: 0.0231)),
    ])
    #expect(
        blocks.map(\.text) == [
            "Please bring the printed tickets with you when you come.", "The meeting room on the third floor is closed", "(edited)", "Alex 8:04",
            "Thanks for the update! (I added it to the shared calendar just in case)",
        ])
    #expect(blocks.map(\.lineHeight) == [0.0188, 0.0175, 0.01, 0.0134, 0.0231])
}

/// 文字の大きさを決める行の高さ: 画面の真ん中の行の高さに近いかたまり (1.35 倍まで高い・1/1.7 まで低い) は真ん中の高さ、それを超えて高い・低いかたまりは自分の高さになること
@Test func overlayUniformLineHeightsUseMedianForNearBlocks() {
    // 真ん中 (並べた時の 5 つのうち 3 番目) は 24。32 は 1.33 倍、15 は 1/1.6、33 は 1.375 倍、14 は 1/1.71
    #expect(overlayUniformLineHeights(lineHeights: [14, 15, 24, 32, 33]) == [14, 24, 24, 24, 33])
    #expect(overlayUniformLineHeights(lineHeights: []).isEmpty)
}

/// 同じ画面のかたまりの文字の大きさ: 行の高さが真ん中に近いかたまりは、真ん中の行の高さから同じ大きさにし、大きく違うかたまり (見出し) は自分の行の高さから決めること。
/// 収まらないかたまりがある時は、すべてのかたまりを同じ比で縮め、下限でも収まらない時は下限にすること
@Test func overlayFontSizesAreUniformWithinScreen() {
    // 真ん中 (並べた時の 4 つのうち 3 番目) の行の高さは 24。18 と 20 は近いため 24 から、40 は自分の高さから決める
    #expect(overlayFontSizes(lineHeights: [18, 20, 24, 40]) { _, _ in true }.map { ($0 * 100).rounded() / 100 } == [19.2, 19.2, 19.2, 32])
    // 真ん中は 28。20 は 28 の 1/1.4 で近いため、28 から決める
    #expect(overlayFontSizes(lineHeights: [20, 28]) { _, _ in true }.map { ($0 * 100).rounded() / 100 } == [22.4, 22.4])
    // 真ん中は 20。28 は 20 の 1.4 倍 (1.35 を超える) ため、自分の高さから決める
    #expect(overlayFontSizes(lineHeights: [20, 20, 28]) { _, _ in true }.map { ($0 * 100).rounded() / 100 } == [16, 16, 22.4])
    // 2 つ目のかたまりが 13 以下でないと収まらない時は、1 つ目も同じ比 (0.8) で縮める
    #expect(
        overlayFontSizes(lineHeights: [20, 20, 40]) { blockIndex, fontSize in blockIndex != 1 || fontSize <= 13 }.map { ($0 * 100).rounded() / 100 }
            == [12.8, 12.8, 25.6])
    // どれだけ縮めても収まらない時は、下限 (0.6)
    #expect(overlayFontSizes(lineHeights: [20]) { _, _ in false }.map { ($0 * 100).rounded() / 100 } == [9.6])
    #expect(overlayFontSizes(lineHeights: []) { _, _ in true }.isEmpty)
}

/// 行の高さが真ん中より大きく低い (1/1.35 より低い) かたまりの訳文が、真ん中の高さからの大きさで収まらない時は、そのかたまりだけ、自分の行の高さからの大きさにし、
/// ほかのかたまりは縮めないこと (短い 1 語の訳文が元の枠の幅に収まらないだけで、画面の全部の訳文が小さくならない)
@Test func overlayFontSizesDoNotShrinkScreenForLowBlockThatDoesNotFit() {
    // 真ん中は 24。16 は 1/1.5。16 のかたまりは、大きさ 13 以下でないと収まらない (自分の高さからの大きさは 12.8)
    #expect(
        overlayFontSizes(lineHeights: [16, 24, 24]) { blockIndex, fontSize in blockIndex != 0 || fontSize <= 13 }.map { ($0 * 100).rounded() / 100 }
            == [12.8, 19.2, 19.2])
    // 自分の高さからの大きさ (12.8) で収まらない時は、そのかたまりだけ 0.05 刻みで縮める (12 以下で収まる時は 0.9 倍の 11.52)
    #expect(
        overlayFontSizes(lineHeights: [16, 24, 24]) { blockIndex, fontSize in blockIndex != 0 || fontSize <= 12 }.map { ($0 * 100).rounded() / 100 }
            == [11.52, 19.2, 19.2])
    // どれだけ縮めても収まらない時は、自分の高さからの下限 (7.68)
    #expect(
        overlayFontSizes(lineHeights: [16, 24, 24]) { blockIndex, _ in blockIndex != 0 }.map { ($0 * 100).rounded() / 100 }
            == [7.68, 19.2, 19.2])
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
                blocks: [("あいう", CGRect(x: 0.05, y: 0.1, width: 0.9, height: 0.3), 0.3), (neighborText, CGRect(x: 0.05, y: 0.6, width: 0.9, height: 0.3), 0.3)],
                recognizedBoundingBoxes: []))
        // 短い訳文の枠の中 (上から 10〜40 行) の、背景より暗い画素の数
        return try (10..<40).reduce(0) { count, row in
            try (10..<190).reduce(count) { try redValue(image: overlaid, column: $1, row: row) < 200 ? $0 + 1 : $0 }
        }
    }
    #expect(try inkCount(String(repeating: "長い訳文です。", count: 12)) < inkCount("えお"))
}

/// 判定を当てにできない文 (20 文字より短い文と、20 文字以上でも判定の確からしさが低い文) は、訳す先の言語と判定された時だけ言語を返し、
/// ほかの言語と判定された時は、判定できない文として扱うこと (19 文字は扱い、20 文字で確からしさが高い文は扱わない)
@Test func overlayTextLanguageKeyIgnoresUnreliableDetectionOfForeignTexts() {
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
    // 発言した人の名前と日時の行・チャンネルの名前の行は、20 文字以上でも、判定の確からしさが低いため、判定できない文として扱う
    // (別の言語と判定されて、その言語のデータが無いだけで、画面の全体を訳せなくなるのを防ぐ)
    #expect(overlayTextLanguageKey(text: "Takeshi YAMADA 2026/11/03, 8:04", targetLanguage: japanese) == nil)
    #expect(overlayTextLanguageKey(text: "Alex Morgan 2026/11/03, 8:04", targetLanguage: japanese) == nil)
    #expect(overlayTextLanguageKey(text: "# weekly-planning-room", targetLanguage: japanese) == nil)
    // 文になっている発言は、ほかの言語でも判定を使う
    #expect(overlayTextLanguageKey(text: "Bonjour, la réunion commence à dix heures demain.", targetLanguage: japanese) == "fr-Latn")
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

/// 枠が、文字の大きさを決める行の高さ (画面の真ん中の行の高さ) より低いかたまり (低く読まれた 1 行) は、枠をその高さまで上下に広げて塗ること
/// (広げた範囲にある、元の枠の外の線が消える)。ほかのかたまりも同じ高さの画面では、同じ位置の線が残ること
@Test func renderTranslationOverlayExpandsRectToUniformLineHeight() throws {
    // 線は、元の枠 (上から 40〜50 行) の外の、上から 36〜38 行にある。ほかの 2 つのかたまり (右下の隅) の行の高さが 0.15 の時、枠は上へ 3.5 行 + 外へ広げる 1.5 行 = 35 行目まで広がる
    let boundingBox = CGRect(x: 0.2, y: 0.4, width: 0.5, height: 0.1)
    let overlaid = { (otherLineHeight: CGFloat) in
        let otherBoundingBox = CGRect(x: 0.9, y: 0.8, width: 0.05, height: otherLineHeight)
        return try #require(
            renderTranslationOverlay(
                image: try barImage(background: 240, bar: CGRect(x: 40, y: 36, width: 100, height: 3), barLuminance: 20),
                blocks: [
                    ("", boundingBox, 0.1), ("", otherBoundingBox, otherLineHeight), ("", otherBoundingBox, otherLineHeight),
                ],
                // 自分の枠と、離れた所の枠だけの時は、広がるのを止めない
                recognizedBoundingBoxes: [boundingBox, otherBoundingBox]))
    }
    #expect(abs(try redValue(image: try overlaid(0.15), column: 90, row: 37) - 240) <= 8)
    #expect(abs(try redValue(image: try overlaid(0.1), column: 90, row: 37) - 20) <= 8)
}

/// 訳文を重ねる枠は、上下左右のどの側でも、広げた先にあるほかの枠の端で止まり、広げた先に無い枠では止まらないこと。
/// 元の枠と重なっている枠がある側は、元の枠の端で止まり、元の枠より内側へは縮まないこと
@Test func overlayRectAvoidingBoundingBoxesStopsAtOtherBoundingBoxes() {
    let stoppedRect = { (otherBoundingBoxes: [CGRect]) in
        overlayRectAvoidingBoundingBoxes(
            rect: CGRect(x: 90, y: 80, width: 120, height: 50), boundingBox: CGRect(x: 100, y: 100, width: 100, height: 20), otherBoundingBoxes: otherBoundingBoxes)
    }
    #expect(stoppedRect([]) == CGRect(x: 90, y: 80, width: 120, height: 50))
    // 上 (下の端が 95) と下 (上の端が 125)。2 つある側は、近い方で止まる
    #expect(stoppedRect([CGRect(x: 100, y: 60, width: 50, height: 35), CGRect(x: 100, y: 60, width: 50, height: 30)]) == CGRect(x: 90, y: 95, width: 120, height: 35))
    #expect(stoppedRect([CGRect(x: 100, y: 125, width: 50, height: 30), CGRect(x: 100, y: 128, width: 50, height: 30)]) == CGRect(x: 90, y: 80, width: 120, height: 45))
    // 左 (右の端が 96) と右 (左の端が 205)。横で止めた後に横の範囲が重ならない枠は、上下を止めない
    #expect(stoppedRect([CGRect(x: 50, y: 90, width: 46, height: 20)]) == CGRect(x: 96, y: 80, width: 114, height: 50))
    #expect(stoppedRect([CGRect(x: 205, y: 90, width: 50, height: 20)]) == CGRect(x: 90, y: 80, width: 115, height: 50))
    // 斜め上: 横へ広げた範囲 (90〜100) にかかる枠では止まり、かからない枠では止まらない
    #expect(stoppedRect([CGRect(x: 50, y: 60, width: 45, height: 30)]) == CGRect(x: 90, y: 90, width: 120, height: 40))
    #expect(stoppedRect([CGRect(x: 205, y: 60, width: 50, height: 30)]) == CGRect(x: 90, y: 90, width: 120, height: 40))
    #expect(stoppedRect([CGRect(x: 50, y: 60, width: 40, height: 30)]) == CGRect(x: 90, y: 80, width: 120, height: 50))
    // 斜め下: 止まるのは下の端だけで、左右の端は止まらない
    #expect(stoppedRect([CGRect(x: 50, y: 125, width: 45, height: 30)]) == CGRect(x: 90, y: 80, width: 120, height: 45))
    #expect(stoppedRect([CGRect(x: 205, y: 125, width: 50, height: 30)]) == CGRect(x: 90, y: 80, width: 120, height: 45))
    // 元の枠の左の端・右の端にちょうど接する枠
    #expect(stoppedRect([CGRect(x: 50, y: 90, width: 50, height: 20)]) == CGRect(x: 100, y: 80, width: 110, height: 50))
    #expect(stoppedRect([CGRect(x: 200, y: 90, width: 50, height: 20)]) == CGRect(x: 90, y: 80, width: 110, height: 50))
    // 広げた範囲の外の上と下
    #expect(stoppedRect([CGRect(x: 100, y: 50, width: 50, height: 30), CGRect(x: 100, y: 130, width: 50, height: 30)]) == CGRect(x: 90, y: 80, width: 120, height: 50))
    // 元の枠と上で 5、下で 5 重なっている枠
    #expect(stoppedRect([CGRect(x: 110, y: 85, width: 50, height: 20)]) == CGRect(x: 90, y: 100, width: 120, height: 30))
    #expect(stoppedRect([CGRect(x: 110, y: 115, width: 50, height: 20)]) == CGRect(x: 90, y: 80, width: 120, height: 40))
    // 元の枠と上で 5 重なり、右か左へはみ出している枠: はみ出している側の端も、元の枠の端で止まる
    #expect(stoppedRect([CGRect(x: 110, y: 85, width: 190, height: 20)]) == CGRect(x: 90, y: 100, width: 110, height: 30))
    #expect(stoppedRect([CGRect(x: 0, y: 85, width: 150, height: 20)]) == CGRect(x: 100, y: 100, width: 110, height: 30))
    // 元の枠の中に重なり、左上の角か右下の角がちょうどそろっている枠: そろっている側の端も、元の枠の端で止まる
    #expect(stoppedRect([CGRect(x: 100, y: 100, width: 50, height: 10)]) == CGRect(x: 100, y: 100, width: 110, height: 30))
    #expect(stoppedRect([CGRect(x: 150, y: 110, width: 50, height: 10)]) == CGRect(x: 90, y: 80, width: 110, height: 40))
}

/// 低く読まれた行が上下に隣り合い、広げた枠どうしが間の空き (50〜53 行) で重なる時に、下のかたまりを塗っても、空きまで描かれた上の訳文が消えないこと
@Test func renderTranslationOverlayDoesNotEraseTranslatedTextInGapBetweenBlocks() throws {
    let upperBoundingBox = CGRect(x: 0.2, y: 0.4, width: 0.3, height: 0.1)
    let lowerBoundingBox = CGRect(x: 0.2, y: 0.53, width: 0.3, height: 0.1)
    let otherBoundingBox = CGRect(x: 0.9, y: 0.05, width: 0.05, height: 0.16)
    let pixelBytes = try #require(
        renderTranslationOverlay(
            image: try barImage(background: 240, bar: CGRect(x: 0, y: 0, width: 1, height: 1), barLuminance: 240),
            blocks: [
                // 2 行に折り返し、2 行目の g の下に伸びる部分が空きにかかる長さの訳文
                (String(repeating: "g", count: 20), upperBoundingBox, 0.1),
                ("", lowerBoundingBox, 0.1),
                ("", otherBoundingBox, 0.16), ("", otherBoundingBox, 0.16), ("", otherBoundingBox, 0.16),
            ],
            recognizedBoundingBoxes: [upperBoundingBox, lowerBoundingBox, otherBoundingBox]
        ).flatMap { screenPixelBytes(image: $0) })
    #expect((50..<53).contains { row in (40..<100).contains { Int(pixelBytes[(row * 200 + $0) * 4]) < 160 } })
}

/// 元の枠の中に別のかたまりの枠がある時 (折り返した発言の短い最後の行の右に、別の小さい行がある画面) に、後のかたまりの枠の中に、先のかたまりの訳文が残らないこと
@Test func renderTranslationOverlayErasesEarlierTranslatedTextInsideLaterBlock() throws {
    let outerBoundingBox = CGRect(x: 0.1, y: 0.2, width: 0.8, height: 0.4)
    let innerBoundingBox = CGRect(x: 0.6, y: 0.42, width: 0.25, height: 0.16)
    let darkPixelCount = { (innerBlocks: [(translatedText: String, boundingBox: CGRect, lineHeight: CGFloat)]) in
        let pixelBytes = try #require(
            renderTranslationOverlay(
                image: try barImage(background: 240, bar: CGRect(x: 0, y: 0, width: 1, height: 1), barLuminance: 240),
                blocks: [(String(repeating: "W", count: 40), outerBoundingBox, 0.2)] + innerBlocks,
                recognizedBoundingBoxes: [outerBoundingBox, innerBoundingBox]
            ).flatMap { screenPixelBytes(image: $0) })
        return (44..<56).reduce(0) { count, row in (122..<168).filter { Int(pixelBytes[(row * 200 + $0) * 4]) < 160 }.count + count }
    }
    // 後のかたまりが無ければ、先のかたまりの訳文がその場所まで描かれる (配置の確認)
    #expect(try darkPixelCount([]) > 0)
    #expect(try darkPixelCount([("", innerBoundingBox, 0.16)]) == 0)
}

/// 低く読まれた 1 行のすぐ上に別のかたまりがある画面では、広げた枠を上のかたまりの枠の下の端で止め、上のかたまりの下の端の線を消さないこと
/// (上のかたまりが訳文を重ねないかたまりの時も同じ)。上のかたまりの枠を渡さない時は、線が消えること (広げた枠が線にかかる配置であることの確認)
@Test func renderTranslationOverlayDoesNotEraseBlockAboveExpandedRect() throws {
    // issue #286 の例の位置と高さを 4 倍にした値 (画像の高さが 100 画素のため): 上のかたまりは 40〜48 行、低い行は 50〜56 行、ほかのかたまりの行の高さは 10 行。
    // 低い行の枠は、止めないと上の端が 50 - 0.7 * 4 - 0.15 * 6 = 46.3 行になる。線は 47 行
    let lowerBoundingBox = CGRect(x: 0.2, y: 0.5, width: 0.5, height: 0.06)
    let otherBoundingBox = CGRect(x: 0.9, y: 0.8, width: 0.05, height: 0.1)
    let overlaid = { (upperBoundingBoxes: [CGRect]) in
        try #require(
            renderTranslationOverlay(
                image: try barImage(background: 240, bar: CGRect(x: 40, y: 47, width: 100, height: 1), barLuminance: 20),
                blocks: [("", lowerBoundingBox, 0.06), ("", otherBoundingBox, 0.1), ("", otherBoundingBox, 0.1)],
                recognizedBoundingBoxes: upperBoundingBoxes + [lowerBoundingBox, otherBoundingBox]))
    }
    #expect(abs(try redValue(image: try overlaid([CGRect(x: 0.2, y: 0.4, width: 0.5, height: 0.08)]), column: 90, row: 47) - 20) <= 8)
    #expect(abs(try redValue(image: try overlaid([]), column: 90, row: 47) - 240) <= 8)
}

/// 訳文の文字の大きさは、ほかのかたまりで止めた後の枠で決めること: 低い行のすぐ上と下にかたまりがある時は、無い時より、訳文が小さく描かれる
/// (低い行の枠のまわりの、背景と違う色の画素が少なくなる)
@Test func renderTranslationOverlayFitsFontSizeToStoppedRect() throws {
    let lowerBoundingBox = CGRect(x: 0.1, y: 0.4, width: 0.6, height: 0.2)
    let otherBoundingBox = CGRect(x: 0.9, y: 0.05, width: 0.05, height: 0.32)
    let inkCount = { (neighborBoundingBoxes: [CGRect]) in
        let pixelBytes = try #require(
            renderTranslationOverlay(
                image: try barImage(background: 240, bar: CGRect(x: 0, y: 0, width: 1, height: 1), barLuminance: 240),
                blocks: [("あいう", lowerBoundingBox, 0.2), ("", otherBoundingBox, 0.32), ("", otherBoundingBox, 0.32)],
                recognizedBoundingBoxes: neighborBoundingBoxes + [lowerBoundingBox, otherBoundingBox]
            ).flatMap { screenPixelBytes(image: $0) })
        return (20..<80).reduce(0) { count, row in (0..<160).filter { Int(pixelBytes[(row * 200 + $0) * 4]) < 200 }.count + count }
    }
    let stoppedInkCount = try inkCount([CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.2), CGRect(x: 0.1, y: 0.6, width: 0.6, height: 0.2)])
    #expect(stoppedInkCount > 0)
    #expect(try stoppedInkCount < inkCount([]))
}

/// 画面の画像から作る時、訳文を重ねない行 (訳す先の言語の行) の枠も避けること: 低く読まれた外国語の行のすぐ上の、日本語の行の下の端の線が残る
@Test func makeScreenTranslationOverlayImageKeepsUntranslatedLineAboveExpandedRect() async throws {
    let overlaid = { (upperLines: [RecognizedTextLine]) in
        try await makeScreenTranslationOverlayImage(
            image: try barImage(background: 240, bar: CGRect(x: 40, y: 47, width: 100, height: 1), barLuminance: 20),
            targetLanguage: Locale.Language(identifier: "ja"),
            // 低い行と同じかたまりにならないよう、上の行は左端を 0.05 ずらす
            recognizeTextLines: { _ in
                upperLines + [
                    RecognizedTextLine(text: "The meeting room is booked for tomorrow.", boundingBox: CGRect(x: 0.2, y: 0.5, width: 0.5, height: 0.06)),
                    RecognizedTextLine(text: "Please arrive ten minutes early.", boundingBox: CGRect(x: 0.75, y: 0.05, width: 0.2, height: 0.1)),
                    RecognizedTextLine(text: "The schedule has been changed again.", boundingBox: CGRect(x: 0.75, y: 0.8, width: 0.2, height: 0.1)),
                ]
            },
            translateTexts: { texts, _ in texts.map { _ in "" } }
        ).get()
    }
    #expect(
        abs(
            try redValue(
                image: try await overlaid([RecognizedTextLine(text: "新着メッセージがあります", boundingBox: CGRect(x: 0.15, y: 0.4, width: 0.5, height: 0.08))]), column: 90,
                row: 47) - 20) <= 8)
    #expect(abs(try redValue(image: try await overlaid([]), column: 90, row: 47) - 240) <= 8)
}

/// ASCII の 1 文字だけのかたまり (絵のボタンを英字 1 文字と読み違えたもの) には、訳文が原文と違っても重ねないこと。その画面に、重ねる訳文がほかに無い時は、
/// 訳す文が無い時と同じ理由を返すこと。2 文字のかたまりと、1 文字で意味を持つ発言 (韓国語の「네」・中国語の「好」) には重ねること
@Test func makeScreenTranslationOverlayImageDoesNotOverlaySingleASCIICharacterTexts() async throws {
    let result = { (text: String) in
        await makeScreenTranslationOverlayImage(
            image: try barImage(background: 240, bar: CGRect(x: 40, y: 40, width: 100, height: 10), barLuminance: 20),
            targetLanguage: Locale.Language(identifier: "ja"),
            recognizeTextLines: { _ in [RecognizedTextLine(text: text, boundingBox: CGRect(x: 0.1, y: 0.35, width: 0.2, height: 0.1))] },
            translateTexts: { texts, _ in texts.map { "訳: \($0)" } }
        )
    }
    await #expect(throws: KeyboardTranslationFailure.untranslatableLanguage) { try await result("Q").get() }
    #expect((try? await result("Hi").get()) != nil)
    #expect((try? await result("네").get()) != nil)
    #expect((try? await result("好").get()) != nil)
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
    // 訳す言語が端末に無い組の後ろの組は、訳す処理に渡さない (画像を作らないことが決まっていて、訳している間に利用者に頼まれると、言語を入れる案内が出なくなる)
    await #expect(throws: KeyboardTranslationFailure.languageNotInstalled) {
        try await result({ _ in
            throw ChatReadingError.languageNotInstalled(source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "ja"))
        }).get()
    }
    #expect(translatedTextGroups == [[english]])
    // どの組も訳せない言語: 訳す文が無い時と同じ理由を返す
    await #expect(throws: KeyboardTranslationFailure.untranslatableLanguage) {
        try await result({ _ in throw ChatReadingError.untranslatableLanguage }).get()
    }
}

/// 入力欄の文字の読み取りが崩れた行 (英語の画面のチャンネル名と、読み違えた 1 語。1 行だけで判定するとスペイン語になる) があっても、その行は英語の発言と同じ組に入り、
/// 英語のデータだけが端末にある時 (ほかの言語の組には、訳す言語が端末に無いエラーを返す) に、訳文を重ねた画像が出来ること
@Test func makeScreenTranslationOverlayImageTranslatesEnglishTextsOnScreenWithMisreadInputField() async throws {
    let english = "The new build fixes the crash in the settings screen."
    let misreadInputField = "# release-notes ^¿lE"
    var translatedTextGroups: [[String]] = []
    await #expect(throws: Never.self) {
        try await makeScreenTranslationOverlayImage(
            image: try barImage(background: 240, bar: CGRect(x: 40, y: 40, width: 100, height: 10), barLuminance: 20),
            targetLanguage: Locale.Language(identifier: "ja"),
            recognizeTextLines: { _ in
                [
                    RecognizedTextLine(text: english, boundingBox: CGRect(x: 0.1, y: 0.35, width: 0.8, height: 0.1)),
                    RecognizedTextLine(text: misreadInputField, boundingBox: CGRect(x: 0.1, y: 0.85, width: 0.5, height: 0.1)),
                ]
            },
            translateTexts: { texts, targetLanguage in
                translatedTextGroups.append(texts)
                return try await translateForeignTexts(texts: texts, targetLanguage: targetLanguage) { foreignTexts, sourceLanguage in
                    guard sourceLanguage.languageCode == "en" else {
                        throw ChatReadingError.languageNotInstalled(source: sourceLanguage, target: targetLanguage)
                    }
                    return foreignTexts.map { "訳: \($0)" }
                }
            }
        ).get()
    }
    #expect(translatedTextGroups == [[english, misreadInputField]])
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
