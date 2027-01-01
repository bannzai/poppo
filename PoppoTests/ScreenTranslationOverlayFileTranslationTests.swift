import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Poppo

// 訳文を重ねた画像を、本物の翻訳の訳文で確かめるためのテスト。simulator では Translation が訳さない (AGENTS.md「simulator で確かめられないこと」) ため、
// 文字の読み取りと描画は simulator で、翻訳だけを Mac の上の Translation (scripts/translate-texts-on-mac.swift) で行う。
// 流し方は scripts/render-translation-overlay-with-mac-translation.sh。
// 環境変数 POPPO_OVERLAY_IMAGE_FILE (画面の画像の絶対パス) がある時だけ動く (xcodebuild には TEST_RUNNER_POPPO_OVERLAY_IMAGE_FILE で渡す)。
// 訳す先の言語は、環境変数 POPPO_OVERLAY_TARGET_LANGUAGE (例: ja) で受け取る (Mac の翻訳と同じ値を、流すスクリプトが 1 か所で決めて渡す)

/// simulator のテストが書き出し、Mac の翻訳のスクリプトが読む、訳す文の組 1 つ
nonisolated struct OverlayTextsToTranslate: Codable, Equatable {
    /// 本体アプリが判定した原文の言語 (例: "en")
    let source: String
    /// その言語から訳す文 (訳す先の言語で書かれた文は入らない)
    let texts: [String]
}

/// 画面の画像 (環境変数 POPPO_OVERLAY_IMAGE_FILE) の文字を読み、本体アプリと同じ処理 (makeScreenTranslationOverlayImage と translateForeignTexts) で、
/// 言語の組に分け、組ごとに、訳す先の言語で書かれた文を除いて原文の言語を判定し、訳して重ねる。Translation を呼ぶ所だけを、ファイルの訳文に差し替える。
/// 訳文のファイル (環境変数 POPPO_OVERLAY_TRANSLATIONS_FILE。原文をキー、訳文を値にした JSON) が無い時は、Translation に渡すはずの文と原文の言語を、
/// 組ごとの並びの JSON で `<画像>.texts.json` に書く (1 回目。画像の文字を読めない・文字が無い時は、書かずに、理由を出して落ちる)。ある時は、その訳文を重ねた画像を `<画像>.overlay.png` に書く
/// (2 回目。訳文の無い文は原文のまま返し、重ねない)。画像を作れなかった時 (どの組も訳せない等) は、理由を出して落ちる
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["POPPO_OVERLAY_IMAGE_FILE"] != nil))
func screenTranslationOverlayImageWithTranslationsFromFile() async throws {
    let imagePath = try #require(ProcessInfo.processInfo.environment["POPPO_OVERLAY_IMAGE_FILE"])
    let imageSource = try #require(CGImageSourceCreateWithURL(URL(fileURLWithPath: imagePath) as CFURL, nil))
    let translations = try ProcessInfo.processInfo.environment["POPPO_OVERLAY_TRANSLATIONS_FILE"].map {
        try JSONDecoder().decode([String: String].self, from: Data(contentsOf: URL(fileURLWithPath: $0)))
    }
    var textsToTranslate: [OverlayTextsToTranslate] = []
    let result = await makeScreenTranslationOverlayImage(
        image: try #require(CGImageSourceCreateImageAtIndex(imageSource, 0, nil)),
        targetLanguage: Locale.Language(identifier: try #require(ProcessInfo.processInfo.environment["POPPO_OVERLAY_TARGET_LANGUAGE"])),
        recognizeTextLines: { try await recognizeTextLines(image: $0) },
        translateTexts: { texts, targetLanguage in
            try await translateForeignTexts(texts: texts, targetLanguage: targetLanguage) { foreignTexts, sourceLanguage in
                textsToTranslate.append(OverlayTextsToTranslate(source: sourceLanguage.minimalIdentifier, texts: foreignTexts))
                // ?? $0: 訳文の無い文 (1 回目はすべて) は、原文のまま返す (重ねない)
                return foreignTexts.map { translations?[$0] ?? $0 }
            }
        }
    )
    guard translations != nil else {
        // 1 回目は、訳文を原文のまま返すため、重ねる訳文が無い (untranslatableLanguage) で終わる。ほかの終わり方 (文字を読めない・文字が無い等) は、訳す文を書かずに落とす
        guard case .failure(.untranslatableLanguage) = result else {
            Issue.record("画像から、訳す文を取り出せなかった: \(result.map { _ in "訳文を重ねた画像が出来た" })")
            return
        }
        try JSONEncoder().encode(textsToTranslate).write(to: URL(fileURLWithPath: imagePath + ".texts.json"))
        return
    }
    let destination = try #require(
        CGImageDestinationCreateWithURL(URL(fileURLWithPath: imagePath + ".overlay.png") as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try result.get(), nil)
    #expect(CGImageDestinationFinalize(destination))
}
