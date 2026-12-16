import CoreGraphics
import Testing

@testable import Poppo

// 開発者メニューの「キーボードの翻訳の通しを確かめる」(Poppo/Debug/DebugKeyboardTranslationSession.swift) が流す作り物の画面を確かめる。
// 本物のキーボードの「翻訳」を押してから結果が出るまでは、simtunnel の simulator で動かして確かめる (AGENTS.md「検証方法」)

/// 通しの確認で流す 2 枚の画面は、2 枚目が 1 枚目から大きく変わった画面とみなされること。
/// 大きく変わったとみなされないと、取り込みの controller が 2 枚目を残さず、キーボードに画面の画像が 1 枚しか並ばないため、
/// 2 枚を選んで読ませる流れ (スクロールで両方に映った発言を 1 つにまとめる) を通しの確認で確かめられない。
/// 測った値は DEBUG_KEYBOARD_TRANSLATION_SCREEN_CHANGE_RATIO の行に出す
@MainActor @Test func debugKeyboardTranslationSecondScreenIsChangedLargelyFromFirstScreen() async throws {
    let frameImages = try #require(await renderDebugKeyboardTranslationFrameImages())
    try #require(frameImages.count == 2)
    let firstGrid = try #require(screenLuminanceGrid(image: frameImages[0]))
    let secondGrid = try #require(screenLuminanceGrid(image: frameImages[1]))

    print("DEBUG_KEYBOARD_TRANSLATION_SCREEN_CHANGE_RATIO ratio=\(screenChangeRatio(previousGrid: firstGrid, grid: secondGrid, comparedHeightRatio: 1))")
    #expect(isScreenChangedLargely(previousGrid: firstGrid, previousKeyboardTopEdge: nil, grid: secondGrid, keyboardTopEdge: nil))
}
