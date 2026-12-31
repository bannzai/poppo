import CoreGraphics
import Foundation
import SwiftUI
import Testing
import UIKit

@testable import Poppo

// キーボードに並べる、取り込み中に残した画面 (Shared/KeyboardScreen.swift と Poppo/ScreenCapture/KeyboardScreenStore.swift) の、
// 画面の選び方・頼みへの載せ方・保存と消し方・画面が大きく変わったかの判定・複数の画面の発言のまとめ方を確かめる。
// 取り込みの controller が画面を残す流れと、選んだ画面を読む流れは PoppoTests/KeyboardScreenKeepingTests.swift で確かめる

/// 番号が number で、基準の時刻から capturedAt 秒に残した画面を返す
private func keyboardScreen(number: UInt32, capturedAt: TimeInterval) -> KeyboardScreen {
    KeyboardScreen(number: number, capturedAt: Date(timeIntervalSinceReferenceDate: capturedAt))
}

/// 全面を 1 つの明るさ (gray。0 が黒、1 が白) で塗り、上から splitRatio (画像の高さを 1 とした位置) より下を lowerGray で塗った、幅 240・高さ 520 の画像を返す
private func splitGrayImage(gray: CGFloat, lowerGray: CGFloat, splitRatio: CGFloat) throws -> CGImage {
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
    context.setFillColor(CGColor(red: gray, green: gray, blue: gray, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 240, height: 520))
    context.setFillColor(CGColor(red: lowerGray, green: lowerGray, blue: lowerGray, alpha: 1))
    // CGContext は下の端が原点
    context.fill(CGRect(x: 0, y: 0, width: 240, height: 520 * (1 - splitRatio)))
    return try #require(context.makeImage())
}

/// 相手の発言として、texts の文の発言を並べて返す
private func partnerMessages(texts: [String]) -> [ExtractedMessage] {
    texts.map { ExtractedMessage(text: $0, isFromUser: false) }
}

/// 画面の番号は、残した時刻 (2001 年からの秒) にすること。同じ秒に 2 枚残した時と時計が戻った時は、前の番号の次にすること
/// (番号が重なると、キーボードが選んだ番号が別の画面を指すため)
@Test func keyboardScreenNumberIsCapturedSecondAndNeverRepeats() {
    #expect(keyboardScreenNumber(capturedAt: Date(timeIntervalSinceReferenceDate: 1000.4), previousNumber: nil) == 1000)
    #expect(keyboardScreenNumber(capturedAt: Date(timeIntervalSinceReferenceDate: 1000.9), previousNumber: 1000) == 1001)
    #expect(keyboardScreenNumber(capturedAt: Date(timeIntervalSinceReferenceDate: 900), previousNumber: 1001) == 1002)
    #expect(keyboardScreenNumber(capturedAt: Date(timeIntervalSinceReferenceDate: 2000), previousNumber: 1002) == 2000)
}

/// キーボードで選ばれている画面を、頼みに載せる値にして、本体アプリの側で同じ画面に読み戻せること (古い順で返す)。
/// キーボードが一覧を読んだ後に、本体アプリが新しい画面を足しても、古い画面を消しても、同じ画面を指すこと。
/// 画面が並んでいない時の値は 0 で、本体アプリの側は nil (最後に受け取った映像を読む) になること
@Test func keyboardScreenSelectionStateResolvesToSameScreensAfterListChanges() {
    let screens = [100, 200, 300, 400].map { keyboardScreen(number: UInt32($0), capturedAt: TimeInterval($0)) }

    let selectionState = keyboardScreenSelectionState(screens: screens, selectedNumbers: [200, 400])

    #expect(selectionState == (400 << 32) | 0b101)
    #expect(selectedKeyboardScreens(selectionState: selectionState, screens: screens)?.map(\.number) == [200, 400])
    // 本体アプリが、キーボードの見ていない画面 (500) を足した
    #expect(
        selectedKeyboardScreens(selectionState: selectionState, screens: screens + [keyboardScreen(number: 500, capturedAt: 500)])?.map(\.number) == [200, 400]
    )
    // 本体アプリが、一番古い画面 (100) を消した
    #expect(selectedKeyboardScreens(selectionState: selectionState, screens: Array(screens.dropFirst()))?.map(\.number) == [200, 400])
    // 選ばれていた画面 (200) が消えた: 残っている画面だけを返す
    #expect(selectedKeyboardScreens(selectionState: selectionState, screens: Array(screens.dropFirst(2)))?.map(\.number) == [400])
    // 1 枚も選ばれていない: 読む画面が無い (nil ではなく空)
    #expect(selectedKeyboardScreens(selectionState: keyboardScreenSelectionState(screens: screens, selectedNumbers: []), screens: screens) == [])
    #expect(keyboardScreenSelectionState(screens: [], selectedNumbers: [200]) == 0)
    #expect(selectedKeyboardScreens(selectionState: 0, screens: screens) == nil)
}

/// 残す秒数の上限 (keyboardScreenLifetime) を過ぎた画面は、並べる画面から外すこと。ちょうど上限の画面は残すこと
@Test func keyboardScreensWithinLifetimeDropsExpiredScreens() {
    let screens = [keyboardScreen(number: 1, capturedAt: 1000), keyboardScreen(number: 2, capturedAt: 1300)]

    #expect(keyboardScreensWithinLifetime(screens: screens, now: Date(timeIntervalSinceReferenceDate: 1000 + keyboardScreenLifetime)) == screens)
    #expect(keyboardScreensWithinLifetime(screens: screens, now: Date(timeIntervalSinceReferenceDate: 1001 + keyboardScreenLifetime)).map(\.number) == [2])
    #expect(keyboardScreensWithinLifetime(screens: screens, now: Date(timeIntervalSinceReferenceDate: 1301 + keyboardScreenLifetime)) == [])
}

/// 端末の時計が戻されて、受け取った時刻が並びの順と逆になった時も、外す画面は古い方から続く分だけにすること:
/// 上限を過ぎていない画面より新しい側にある画面は、上限を過ぎていても外さない。
/// キーボードで選んだ画面を新しい方から数えた位置が、本体アプリが外す前の並びで数えた時に、同じ画面を指すこと
@Test func keyboardScreensWithinLifetimeDropsOnlyOldestExpiredScreensWhenClockMovedBack() throws {
    let screens = [
        keyboardScreen(number: 1250, capturedAt: 1250), keyboardScreen(number: 1251, capturedAt: 1210), keyboardScreen(number: 1300, capturedAt: 1300),
    ]
    let now = Date(timeIntervalSinceReferenceDate: 1220 + keyboardScreenLifetime)

    let shownScreens = keyboardScreensWithinLifetime(screens: screens, now: now)

    #expect(shownScreens == screens)
    #expect(
        selectedKeyboardScreens(selectionState: keyboardScreenSelectionState(screens: shownScreens, selectedNumbers: [1250]), screens: screens)?.map(\.number)
            == [1250]
    )
    // 上限を過ぎた画面が古い方から続く時は、その分を外す
    #expect(keyboardScreensWithinLifetime(screens: Array(screens.dropFirst()), now: now).map(\.number) == [1300])
}

/// 残す画面を保存すると、小さい画像・大きく出す画像・一覧がキーボードと共有する場所に、元の大きさの画面が本体アプリの中の場所に書かれること。
/// 残す数の上限 (keyboardScreenCountLimit) を超えた古い画面と、残す秒数の上限を過ぎた画面は、一覧から外れ、2 つの場所の画像も消えること
/// (ほかのアプリの画面を、上限を超えて残さないため)。残す画像と一覧とその場所に、バックアップから外す値が付くこと。消すと、2 つの場所がディレクトリごと無くなること
@Test func saveKeyboardScreenWritesImagesAndPrunesByCountAndLifetime() throws {
    let keyboardScreensDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "KeyboardScreenTests-\(UUID().uuidString)")
    let captureScreensDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "KeyboardScreenTests-\(UUID().uuidString)")
    let image = try splitGrayImage(gray: 0.8, lowerGray: 0.8, splitRatio: 1)
    let thumbnail = try #require(makeKeyboardScreenImage(image: image, verticalRange: 0...1, width: keyboardScreenThumbnailWidth))
    var screens: [KeyboardScreen] = []
    // 上限より 1 枚多く、1 秒おきに残す
    for index in 0...keyboardScreenCountLimit {
        screens = try saveKeyboardScreen(
            keyboardScreen: keyboardScreen(number: UInt32(1000 + index), capturedAt: TimeInterval(1000 + index)),
            image: image,
            thumbnail: thumbnail,
            largeImage: thumbnail,
            cropRange: KeyboardScreenCropRange(topEdge: 0, bottomEdge: 1, visibleBottomEdge: 1),
            screens: screens,
            keyboardScreensDirectoryURL: keyboardScreensDirectoryURL,
            captureScreensDirectoryURL: captureScreensDirectoryURL
        )
    }

    #expect(screens.map(\.number) == (1...keyboardScreenCountLimit).map { UInt32(1000 + $0) })
    #expect(loadKeyboardScreens(directoryURL: keyboardScreensDirectoryURL) == screens)
    for directoryURL in [keyboardScreensDirectoryURL, captureScreensDirectoryURL] {
        #expect(!FileManager.default.fileExists(atPath: keyboardScreenImageFileURL(directoryURL: directoryURL, number: 1000).path))
        #expect(FileManager.default.fileExists(atPath: keyboardScreenImageFileURL(directoryURL: directoryURL, number: 1001).path))
    }
    #expect(loadCaptureScreenImage(captureScreensDirectoryURL: captureScreensDirectoryURL, number: 1001)?.width == 240)
    #expect(UIImage(contentsOfFile: keyboardScreenImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: 1001).path)?.cgImage?.width == keyboardScreenThumbnailWidth)
    // 2 つの場所のディレクトリと、中のすべてのファイル (画像と一覧) に、バックアップから外す値が付いている
    for directoryURL in [keyboardScreensDirectoryURL, captureScreensDirectoryURL] {
        let fileURLs = try FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)
        #expect(!fileURLs.isEmpty)
        for url in [directoryURL] + fileURLs {
            #expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true, "\(url.lastPathComponent)")
        }
    }
    // 大きく出す画像も、上限を超えた画面のものは消え、残っている画面のものは残る
    #expect(!FileManager.default.fileExists(atPath: keyboardScreenLargeImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: 1000).path))
    #expect(FileManager.default.fileExists(atPath: keyboardScreenLargeImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: 1001).path))

    // 残す秒数の上限を過ぎた後に 1 枚残す: 前の画面はすべて外れる
    let lateNumber = UInt32(2000 + Int(keyboardScreenLifetime))
    screens = try saveKeyboardScreen(
        keyboardScreen: keyboardScreen(number: lateNumber, capturedAt: 2000 + keyboardScreenLifetime),
        image: image,
        thumbnail: thumbnail,
        largeImage: thumbnail,
        cropRange: KeyboardScreenCropRange(topEdge: 0, bottomEdge: 1, visibleBottomEdge: 1),
        screens: screens,
        keyboardScreensDirectoryURL: keyboardScreensDirectoryURL,
        captureScreensDirectoryURL: captureScreensDirectoryURL
    )

    #expect(screens.map(\.number) == [lateNumber])
    #expect(!FileManager.default.fileExists(atPath: keyboardScreenLargeImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: 1001).path))
    #expect(FileManager.default.fileExists(atPath: keyboardScreenLargeImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: lateNumber).path))
    for directoryURL in [keyboardScreensDirectoryURL, captureScreensDirectoryURL] {
        #expect(!FileManager.default.fileExists(atPath: keyboardScreenImageFileURL(directoryURL: directoryURL, number: 1001).path))
        #expect(FileManager.default.fileExists(atPath: keyboardScreenImageFileURL(directoryURL: directoryURL, number: lateNumber).path))
    }

    try deleteKeyboardScreens(keyboardScreensDirectoryURL: keyboardScreensDirectoryURL, captureScreensDirectoryURL: captureScreensDirectoryURL)

    #expect(!FileManager.default.fileExists(atPath: keyboardScreensDirectoryURL.path))
    #expect(!FileManager.default.fileExists(atPath: captureScreensDirectoryURL.path))
    #expect(loadKeyboardScreens(directoryURL: keyboardScreensDirectoryURL) == [])
    // 無い場所を消しても失敗しない (止めるたびに呼ぶため)
    try deleteKeyboardScreens(keyboardScreensDirectoryURL: keyboardScreensDirectoryURL, captureScreensDirectoryURL: captureScreensDirectoryURL)
}

/// キーボードに渡す画像は、幅を渡した幅 (小さい画像は keyboardScreenThumbnailWidth、大きく出す画像は keyboardScreenLargeImageWidth) にそろえ、縦横比を保つこと。
/// Poppo のキーボードが映っている画面は、キーボードより上だけを切り出すこと (キーボードの中の画像に、キーボードとその中の画像が入れ子で映らないようにするため)
@Test func makeKeyboardScreenImageKeepsAspectRatioAndCropsAboveKeyboard() throws {
    let image = try splitGrayImage(gray: 0.9, lowerGray: 0.1, splitRatio: 0.5)

    let wholeThumbnail = try #require(makeKeyboardScreenImage(image: image, verticalRange: 0...1, width: keyboardScreenThumbnailWidth))
    let croppedThumbnail = try #require(makeKeyboardScreenImage(image: image, verticalRange: 0...0.5, width: keyboardScreenThumbnailWidth))

    #expect(wholeThumbnail.width == keyboardScreenThumbnailWidth)
    #expect(wholeThumbnail.height == 260)
    #expect(croppedThumbnail.width == keyboardScreenThumbnailWidth)
    #expect(croppedThumbnail.height == 130)
    // 切り出した画像には、下半分の暗い部分が入らない (どの升も明るい)
    #expect(try #require(screenLuminanceGrid(image: croppedThumbnail)).allSatisfy { $0 > 200 })
    #expect(try #require(screenLuminanceGrid(image: wholeThumbnail)).contains { $0 < 50 })

    let croppedLargeImage = try #require(makeKeyboardScreenImage(image: image, verticalRange: 0...0.5, width: keyboardScreenLargeImageWidth))
    #expect(croppedLargeImage.width == keyboardScreenLargeImageWidth)
    #expect(croppedLargeImage.height == 130 * keyboardScreenLargeImageWidth / keyboardScreenThumbnailWidth)
    #expect(try #require(screenLuminanceGrid(image: croppedLargeImage)).allSatisfy { $0 > 200 })
}

/// キーボードに渡す画像は、渡した縦の範囲だけを切り出すこと (上の端も切り落とす)
@Test func makeKeyboardScreenImageCropsVerticalRange() throws {
    // 上から 30% は明るく、その下は暗い画面
    let lowerThumbnail = try #require(
        makeKeyboardScreenImage(image: try splitGrayImage(gray: 0.9, lowerGray: 0.1, splitRatio: 0.3), verticalRange: 0.5...1, width: keyboardScreenThumbnailWidth))

    #expect(lowerThumbnail.width == keyboardScreenThumbnailWidth)
    #expect(lowerThumbnail.height == 130)
    // 切り出した画像には、上の明るい部分が入らない (どの升も暗い)
    #expect(try #require(screenLuminanceGrid(image: lowerThumbnail)).allSatisfy { $0 < 50 })
}

/// 途切れた発言を外した訳す範囲は、途切れた発言を切り落とす位置があればその位置から、無い側は画面の端 (Poppo のキーボードが映っていればその上の端) までにすること。
/// 切り落とすと残る高さが下限 (keyboardScreenCropRangeMinimumHeightRatio) より小さくなる時は、発言を切り落とさないこと
@Test func keyboardScreenCropVerticalRangeCutsOffMessagesUnlessTooShort() {
    #expect(keyboardScreenCropVerticalRange(cutOffMessageEdges: (nil, nil), keyboardTopEdge: nil) == 0...1)
    #expect(keyboardScreenCropVerticalRange(cutOffMessageEdges: (nil, nil), keyboardTopEdge: 0.6) == 0...0.6)
    #expect(keyboardScreenCropVerticalRange(cutOffMessageEdges: (0.2, nil), keyboardTopEdge: nil) == 0.2...1)
    #expect(keyboardScreenCropVerticalRange(cutOffMessageEdges: (0.2, 0.5), keyboardTopEdge: 0.6) == 0.2...0.5)
    #expect(keyboardScreenCropVerticalRange(cutOffMessageEdges: (0.2, nil), keyboardTopEdge: 0.6) == 0.2...0.6)
    // 残る高さ 0.1 が下限 0.25 より小さい: 発言を切り落とさず、キーボードより上の全体にする
    #expect(keyboardScreenCropVerticalRange(cutOffMessageEdges: (0.3, 0.4), keyboardTopEdge: 0.6) == 0...0.6)
    #expect(keyboardScreenCropVerticalRange(cutOffMessageEdges: (0.3, 0.45), keyboardTopEdge: nil) == 0...1)
    #expect(keyboardScreenCropVerticalRange(cutOffMessageEdges: (0.3, 0.6), keyboardTopEdge: nil) == 0.3...0.6)
    // 残る高さが下限ちょうど
    #expect(keyboardScreenCropVerticalRange(cutOffMessageEdges: (0.25, 0.5), keyboardTopEdge: nil) == 0.25...0.5)
}

/// 画面が大きく変わったかは、Poppo のキーボードが映っている時、2 つの画面のどちらでもキーボードより上にある部分だけで決めること
/// (キーボードに出した訳文や並べた画像が替わっただけの画面を、変わった画面として残し続けないため)。
/// キーボードより上が変わった時と、キーボードが映っていない画面の下が変わった時は、大きく変わったとすること
@Test func isScreenChangedLargelyComparesOnlyAboveKeyboard() throws {
    let grid = try #require(screenLuminanceGrid(image: try splitGrayImage(gray: 0.9, lowerGray: 0.2, splitRatio: 0.6)))
    let keyboardChangedGrid = try #require(screenLuminanceGrid(image: try splitGrayImage(gray: 0.9, lowerGray: 0.7, splitRatio: 0.6)))
    let chatChangedGrid = try #require(screenLuminanceGrid(image: try splitGrayImage(gray: 0.3, lowerGray: 0.2, splitRatio: 0.6)))

    #expect(screenChangeRatio(previousGrid: grid, grid: grid, comparedHeightRatio: 1) == 0)
    #expect(!isScreenChangedLargely(previousGrid: grid, previousKeyboardTopEdge: 0.6, grid: keyboardChangedGrid, keyboardTopEdge: 0.6))
    #expect(isScreenChangedLargely(previousGrid: grid, previousKeyboardTopEdge: 0.6, grid: chatChangedGrid, keyboardTopEdge: 0.6))
    // キーボードが映っていない画面どうしは、下の端まで比べる
    #expect(isScreenChangedLargely(previousGrid: grid, previousKeyboardTopEdge: nil, grid: keyboardChangedGrid, keyboardTopEdge: nil))
    // 片方にだけキーボードが映っている時は、キーボードより上だけを比べる
    #expect(!isScreenChangedLargely(previousGrid: grid, previousKeyboardTopEdge: nil, grid: keyboardChangedGrid, keyboardTopEdge: 0.6))
    // 比べる段が無い (キーボードが画面の上の端まである) 時は、変わっていないとする
    #expect(screenChangeRatio(previousGrid: grid, grid: chatChangedGrid, comparedHeightRatio: 0) == 0)
}

/// 複数の画面の発言をまとめる時の、画面ごとの発言 (古い順) と、まとめた後の発言
nonisolated struct MergedScreenMessagesCase: CustomTestStringConvertible, Sendable {
    /// 何を確かめる組か
    let name: String
    /// 画面ごとの発言の文 (画面の古い順)
    let screenTexts: [[String]]
    /// まとめた後の発言の文
    let mergedTexts: [String]

    var testDescription: String { name }
}

/// 複数の画面の発言をまとめる組。発言はどれも相手のもの
nonisolated private let mergedScreenMessagesCases = [
    MergedScreenMessagesCase(
        name: "同じ画面を 2 枚",
        screenTexts: [["Are you free today?", "Yes, after lunch", "At the station"], ["Are you free today?", "Yes, after lunch", "At the station"]],
        mergedTexts: ["Are you free today?", "Yes, after lunch", "At the station"]
    ),
    MergedScreenMessagesCase(
        name: "後の画面が前の画面の一部 (キーボードが出て上が隠れた)",
        screenTexts: [["Are you free today?", "Yes, after lunch", "At the station", "See you there at noon"], ["At the station", "See you there at noon"]],
        mergedTexts: ["Are you free today?", "Yes, after lunch", "At the station", "See you there at noon"]
    ),
    MergedScreenMessagesCase(
        name: "下へ送った画面 (新しい発言が続く)",
        screenTexts: [["Are you free today?", "Yes, after lunch", "At the station"], ["Yes, after lunch", "At the station", "See you there at noon", "Thanks!"]],
        mergedTexts: ["Are you free today?", "Yes, after lunch", "At the station", "See you there at noon", "Thanks!"]
    ),
    MergedScreenMessagesCase(
        name: "上へさかのぼった画面 (古い発言が前に付く)",
        screenTexts: [["At the station", "See you there at noon", "Thanks!"], ["Are you free today?", "Yes, after lunch", "At the station"]],
        mergedTexts: ["Are you free today?", "Yes, after lunch", "At the station", "See you there at noon", "Thanks!"]
    ),
    MergedScreenMessagesCase(
        name: "重なりが無い画面は、画面の古い順のまま並べる",
        screenTexts: [["Are you free today?", "Yes, after lunch"], ["See you there at noon", "Thanks!"]],
        mergedTexts: ["Are you free today?", "Yes, after lunch", "See you there at noon", "Thanks!"]
    ),
    MergedScreenMessagesCase(
        name: "後の画面の上の端で、発言の終わりだけが映った",
        screenTexts: [
            ["Are you free today?", "Yes, after lunch.\nWhere should we meet?", "At the station", "See you there at noon"],
            ["Where should we meet?", "At the station", "See you there at noon", "Thanks!"],
        ],
        mergedTexts: ["Are you free today?", "Yes, after lunch.\nWhere should we meet?", "At the station", "See you there at noon", "Thanks!"]
    ),
    MergedScreenMessagesCase(
        name: "前の画面の下の端で、発言の始まりだけが映った",
        screenTexts: [
            ["Are you free today?", "Yes, after lunch", "See you there"],
            ["Yes, after lunch", "See you there at noon", "Thanks!"],
        ],
        mergedTexts: ["Are you free today?", "Yes, after lunch", "See you there at noon", "Thanks!"]
    ),
    MergedScreenMessagesCase(
        name: "重なりが、端で一部だけ映った発言 1 つだけ",
        screenTexts: [["Are you free today?", "Yes, after lunch.\nWhere should we meet?"], ["Where should we meet?", "At the station"]],
        mergedTexts: ["Are you free today?", "Yes, after lunch.\nWhere should we meet?", "At the station"]
    ),
    MergedScreenMessagesCase(
        name: "端の短い文は、ほかに重なりが無ければ、別の発言の一部とみなさない",
        screenTexts: [["Are you free today?", "It's ok"], ["ok", "At the station"]],
        mergedTexts: ["Are you free today?", "It's ok", "ok", "At the station"]
    ),
    MergedScreenMessagesCase(
        name: "ほかの発言で重なりが決まれば、端の短い切れ端も、全体が映った発言にまとめる",
        screenTexts: [
            ["Are you free today?", "Yes, after lunch.\nWhere should we meet?", "At the station", "See you there at noon"],
            ["meet?", "At the station", "See you there at noon", "Thanks!"],
        ],
        mergedTexts: ["Are you free today?", "Yes, after lunch.\nWhere should we meet?", "At the station", "See you there at noon", "Thanks!"]
    ),
    MergedScreenMessagesCase(
        name: "3 枚の画面を順にまとめる",
        screenTexts: [["Are you free today?", "Yes, after lunch", "At the station"], ["At the station", "See you there at noon"], ["See you there at noon", "Thanks!", "No problem"]],
        mergedTexts: ["Are you free today?", "Yes, after lunch", "At the station", "See you there at noon", "Thanks!", "No problem"]
    ),
    MergedScreenMessagesCase(
        name: "同じ位置の発言の文が違う時は、後の画面の発言を残す",
        screenTexts: [["Are you free today?", "Yes, after lunch", "At the station", "Draft one"], ["Are you free today?", "Yes, after lunch", "At the station", "New"]],
        mergedTexts: ["Are you free today?", "Yes, after lunch", "At the station", "New"]
    ),
    MergedScreenMessagesCase(
        name: "同じ文の発言が続く時も、数を変えない",
        screenTexts: [["Are you free today?", "Thanks!", "Thanks!"], ["Thanks!", "No problem"]],
        mergedTexts: ["Are you free today?", "Thanks!", "Thanks!", "No problem"]
    ),
    MergedScreenMessagesCase(
        name: "日本語の発言の終わりだけが映った",
        screenTexts: [["今日は空いていますか", "はい、昼の後なら大丈夫です。どこで会いましょうか"], ["どこで会いましょうか", "駅で"]],
        mergedTexts: ["今日は空いていますか", "はい、昼の後なら大丈夫です。どこで会いましょうか", "駅で"]
    ),
    MergedScreenMessagesCase(
        name: "絵文字だけの発言は、元の文が同じ時だけ同じ発言とする",
        screenTexts: [["Are you free today?", "👍"], ["🎉", "At the station"]],
        mergedTexts: ["Are you free today?", "👍", "🎉", "At the station"]
    ),
    MergedScreenMessagesCase(
        name: "重なっていない画面は、同じ短い発言が 1 つあっても、同じ位置の違う発言を消さない",
        screenTexts: [["Are you free today?", "ok", "At the station"], ["ok", "See you there at noon", "Thanks!"]],
        mergedTexts: ["Are you free today?", "ok", "At the station", "ok", "See you there at noon", "Thanks!"]
    ),
    MergedScreenMessagesCase(
        name: "重なった 2 つの発言がどちらも同じなら、短い発言でもまとめる",
        screenTexts: [["Are you free today?", "ok", "At the station"], ["ok", "At the station", "Thanks!"]],
        mergedTexts: ["Are you free today?", "ok", "At the station", "Thanks!"]
    ),
    MergedScreenMessagesCase(
        name: "重なった 4 つの発言のうち 2 つが同じなら、文が違う残りは後の画面の発言を残してまとめる",
        screenTexts: [
            ["Are you free today?", "Yes, after lunch", "At the statlon", "See you there at noon", "Thanks a 1ot"],
            ["Yes, after lunch", "At the station", "See you there at noon", "Thanks a lot", "No problem"],
        ],
        mergedTexts: ["Are you free today?", "Yes, after lunch", "At the station", "See you there at noon", "Thanks a lot", "No problem"]
    ),
    MergedScreenMessagesCase(name: "前の画面に発言が無い", screenTexts: [[], ["Are you free today?"]], mergedTexts: ["Are you free today?"]),
    MergedScreenMessagesCase(name: "後の画面に発言が無い", screenTexts: [["Are you free today?"], []], mergedTexts: ["Are you free today?"]),
    MergedScreenMessagesCase(name: "画面が 1 枚も無い", screenTexts: [], mergedTexts: []),
]

/// 複数の画面の発言を、重なった発言を 1 つにまとめて、会話の順に並べること (mergedScreenMessagesCases の組ごと)。
/// 同じ発言を 2 回並べると、翻訳と返信案を作るモデルに同じ発言が 2 回渡り、キーボードにも 2 回出る
@Test(arguments: mergedScreenMessagesCases)
func mergedScreenMessagesMergesOverlappingMessages(mergedCase: MergedScreenMessagesCase) {
    #expect(
        mergedScreenMessages(screenMessages: mergedCase.screenTexts.map { partnerMessages(texts: $0) }).map(\.text) == mergedCase.mergedTexts
    )
}

/// 残す画面の一覧を書けなかった時は、その画面の 3 つの画像 (小さい画像・大きく出す画像・元の大きさの画面) を消してエラーを投げること
/// (一覧に無い画面の画像は、上限を超えた時に消す対象にならず、取り込みが止まるまで残るため)。前に残した画面の画像は消さないこと
@Test func saveKeyboardScreenRemovesImagesWhenListCannotBeSaved() throws {
    let keyboardScreensDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "KeyboardScreenTests-\(UUID().uuidString)")
    let captureScreensDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "KeyboardScreenTests-\(UUID().uuidString)")
    let image = try splitGrayImage(gray: 0.8, lowerGray: 0.8, splitRatio: 1)
    let thumbnail = try #require(makeKeyboardScreenImage(image: image, verticalRange: 0...1, width: keyboardScreenThumbnailWidth))
    let screens = try saveKeyboardScreen(
        keyboardScreen: keyboardScreen(number: 1001, capturedAt: 1001),
        image: image,
        thumbnail: thumbnail,
        largeImage: thumbnail,
        cropRange: KeyboardScreenCropRange(topEdge: 0, bottomEdge: 1, visibleBottomEdge: 1),
        screens: [],
        keyboardScreensDirectoryURL: keyboardScreensDirectoryURL,
        captureScreensDirectoryURL: captureScreensDirectoryURL
    )
    // 一覧のファイルの場所に、中身のあるディレクトリを置く: 一覧を書けなくなる
    try FileManager.default.removeItem(at: keyboardScreensListFileURL(directoryURL: keyboardScreensDirectoryURL))
    try FileManager.default.createDirectory(at: keyboardScreensListFileURL(directoryURL: keyboardScreensDirectoryURL), withIntermediateDirectories: true)
    try Data().write(to: keyboardScreensListFileURL(directoryURL: keyboardScreensDirectoryURL).appendingPathComponent("blocker"))

    #expect(throws: (any Error).self) {
        try saveKeyboardScreen(
            keyboardScreen: keyboardScreen(number: 1002, capturedAt: 1002),
            image: image,
            thumbnail: thumbnail,
            largeImage: thumbnail,
            cropRange: KeyboardScreenCropRange(topEdge: 0, bottomEdge: 1, visibleBottomEdge: 1),
            screens: screens,
            keyboardScreensDirectoryURL: keyboardScreensDirectoryURL,
            captureScreensDirectoryURL: captureScreensDirectoryURL
        )
    }

    for directoryURL in [keyboardScreensDirectoryURL, captureScreensDirectoryURL] {
        #expect(!FileManager.default.fileExists(atPath: keyboardScreenImageFileURL(directoryURL: directoryURL, number: 1002).path))
        #expect(FileManager.default.fileExists(atPath: keyboardScreenImageFileURL(directoryURL: directoryURL, number: 1001).path))
    }
    #expect(!FileManager.default.fileExists(atPath: keyboardScreenLargeImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: 1002).path))
    #expect(FileManager.default.fileExists(atPath: keyboardScreenLargeImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: 1001).path))
}

/// ほかの発言が同じで重なった位置の 2 つの発言が、自分の発言と相手の発言で違う時は、どちらも残すこと
/// (後の画面の相手の発言で、前の画面の自分の発言を置き換えて消さない)
@Test func mergedScreenMessagesKeepsBothMessagesWhenOverlappedPairDiffersInSide() {
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "Are you free today?", isFromUser: false),
                    ExtractedMessage(text: "ok", isFromUser: true),
                    ExtractedMessage(text: "At the station", isFromUser: false),
                ],
                [
                    ExtractedMessage(text: "Are you free today?", isFromUser: false),
                    ExtractedMessage(text: "ok", isFromUser: false),
                    ExtractedMessage(text: "At the station", isFromUser: false),
                ],
            ]
        ) == [
            ExtractedMessage(text: "Are you free today?", isFromUser: false),
            ExtractedMessage(text: "ok", isFromUser: true),
            ExtractedMessage(text: "ok", isFromUser: false),
            ExtractedMessage(text: "At the station", isFromUser: false),
        ]
    )
}

/// 文が同じでも、自分の発言と相手の発言は別の発言として並べること。重ねた発言の名前は、読めた方の名前を残すこと
@Test func mergedScreenMessagesKeepsSpeakerSideAndReadName() {
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [ExtractedMessage(text: "Are you free today?", isFromUser: false), ExtractedMessage(text: "ok", isFromUser: false)],
                [ExtractedMessage(text: "ok", isFromUser: true), ExtractedMessage(text: "At the station", isFromUser: false)],
            ]
        ).map(\.isFromUser) == [false, false, true, false]
    )
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [ExtractedMessage(text: "Are you free today?", isFromUser: false)],
                [ExtractedMessage(text: "Are you free today?", isFromUser: false, speakerName: "Mira Solberg")],
            ]
        ) == [ExtractedMessage(text: "Are you free today?", isFromUser: false, speakerName: "Mira Solberg")]
    )
}

/// 文が同じでも、両方の名前を読めていて名前が違う発言 (グループで別の相手が同じ文を送った) は、別の発言として並べること
/// (1 つにまとめると、翻訳と返信案を作る会話から発言が 1 つ消える)。名前の空白の読み違えだけが違う時は、同じ人の同じ発言としてまとめること。
/// ほかの発言が同じでも、名前が違う発言どうしが重なる位置では重ねず、後ろへ足すこと (別の人の発言を、後の画面の発言で置き換えない)。
/// 片方の名前を読めていない時は、同じ位置で重ねてまとめること
@Test func mergedScreenMessagesKeepsSameTextMessagesOfDifferentSpeakers() {
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "Are you free today?", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "Sounds good", isFromUser: false, speakerName: "Mira Solberg"),
                ],
                [
                    ExtractedMessage(text: "Sounds good", isFromUser: false, speakerName: "Kenji Arai"),
                    ExtractedMessage(text: "At the station", isFromUser: false, speakerName: "Kenji Arai"),
                ],
            ]
        ).map(\.text) == ["Are you free today?", "Sounds good", "Sounds good", "At the station"]
    )
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "Are you free today?", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "Sounds good", isFromUser: false, speakerName: "Mira Solberg"),
                ],
                [
                    ExtractedMessage(text: "Sounds good", isFromUser: false, speakerName: "MiraSolberg"),
                    ExtractedMessage(text: "At the station", isFromUser: false, speakerName: "Kenji Arai"),
                ],
            ]
        ).map(\.text) == ["Are you free today?", "Sounds good", "At the station"]
    )
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "Sounds good", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "See you at two", isFromUser: false, speakerName: "Mira Solberg"),
                ],
                [
                    ExtractedMessage(text: "Sounds good", isFromUser: false, speakerName: "Kenji Arai"),
                    ExtractedMessage(text: "See you at two", isFromUser: false, speakerName: "Mira Solberg"),
                ],
            ]
        ).map(\.speakerName) == ["Mira Solberg", "Mira Solberg", "Kenji Arai", "Mira Solberg"]
    )
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "Sounds good", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "See you at two", isFromUser: false, speakerName: "Mira Solberg"),
                ],
                [
                    ExtractedMessage(text: "Sounds good", isFromUser: false),
                    ExtractedMessage(text: "See you at two", isFromUser: false, speakerName: "Mira Solberg"),
                ],
            ]
        ).map(\.speakerName) == ["Mira Solberg", "Mira Solberg"]
    )
}

/// 後の画面で名前の 1 文字が別の字に読まれても (Devin の simulator で、描いた画面を送った後に「Tobias Lindqvist」を「Tobias Lindavist」と読んだ)、
/// 2 枚の画面の同じ発言を同じ位置で重ねて、同じ発言を 2 回並べないこと。名前の行が文に入る形 (スレッドの形。文も 1 文字違う) でも、
/// 名前が文に入らない形 (吹き出しの形) でも、ほかの発言で重ねる位置を決めて、名前を除いた文が同じ 2 つの発言を同じ発言としてまとめること
/// (文の長さが同じため、前の画面の発言が残る)
@Test func mergedScreenMessagesOverlapsScreensWhenOneNameCharacterIsMisread() {
    let mergedThreadMessages = mergedScreenMessages(
        screenMessages: [
            [
                ExtractedMessage(text: "Tobias Lindqvist 10:45 AM\nSure, I will take a look after lunch.", isFromUser: false, speakerName: "Tobias Lindqvist"),
                ExtractedMessage(text: "Mira Solberg 10:47 AM\nThanks. The second screen feels crowded\nto me.", isFromUser: false, speakerName: "Mira Solberg"),
                ExtractedMessage(
                    text: "Priya Nakamoto 11:02 AM\nWe could move the settings link to the\nlast step.", isFromUser: false, speakerName: "Priya Nakamoto"),
            ],
            [
                ExtractedMessage(text: "Tobias Lindavist 10:45 AM\nSure, I will take a look after lunch.", isFromUser: false, speakerName: "Tobias Lindavist"),
                ExtractedMessage(text: "Mira Solberg 10:47 AM\nThanks. The second screen feels crowded\nto me.", isFromUser: false, speakerName: "Mira Solberg"),
                ExtractedMessage(text: "Priya Nakamoto 11:02 AM|\nWe could move the settings link to the\nlast step.", isFromUser: false),
                ExtractedMessage(text: "Kenji Arai 11:06 AM\nThat sounds like a good plan to me.", isFromUser: false, speakerName: "Kenji Arai"),
            ],
        ]
    )
    #expect(
        mergedThreadMessages.map(\.text) == [
            "Tobias Lindqvist 10:45 AM\nSure, I will take a look after lunch.",
            "Mira Solberg 10:47 AM\nThanks. The second screen feels crowded\nto me.",
            "Priya Nakamoto 11:02 AM|\nWe could move the settings link to the\nlast step.",
            "Kenji Arai 11:06 AM\nThat sounds like a good plan to me.",
        ]
    )
    #expect(mergedThreadMessages.map(\.speakerName) == ["Tobias Lindqvist", "Mira Solberg", "Priya Nakamoto", "Kenji Arai"])
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "Sure, I will take a look after lunch.", isFromUser: false, speakerName: "Tobias Lindqvist"),
                    ExtractedMessage(text: "Thanks.", isFromUser: false, speakerName: "Mira Solberg"),
                ],
                [
                    ExtractedMessage(text: "Sure, I will take a look after lunch.", isFromUser: false, speakerName: "Tobias Lindavist"),
                    ExtractedMessage(text: "Thanks.", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "That sounds like a good plan to me.", isFromUser: false, speakerName: "Kenji Arai"),
                ],
            ]
        ).map(\.speakerName) == ["Tobias Lindqvist", "Mira Solberg", "Kenji Arai"]
    )
}

/// 名前を読み違えた人の発言が、2 枚の画面の重なりの半分より多くても (3 つのうち 2 つ)、残りの同じ発言で重ねる位置を選び、
/// 名前が 1 文字だけ違う同じ文の発言を同じ発言としてまとめること (名前が 1 文字だけ違う発言どうしは、重ねた範囲の数に数えない)
@Test func mergedScreenMessagesOverlapsScreensWhenMostOverlappedNamesAreMisread() {
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "Sure, I will take a look after lunch.", isFromUser: false, speakerName: "Tobias Lindqvist"),
                    ExtractedMessage(text: "Thanks.", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "The second screen feels crowded to me.", isFromUser: false, speakerName: "Tobias Lindqvist"),
                ],
                [
                    ExtractedMessage(text: "Sure, I will take a look after lunch.", isFromUser: false, speakerName: "Tobias Lindavist"),
                    ExtractedMessage(text: "Thanks.", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "The second screen feels crowded to me.", isFromUser: false, speakerName: "Tobias Lindavist"),
                    ExtractedMessage(text: "That sounds like a good plan to me.", isFromUser: false, speakerName: "Kenji Arai"),
                ],
            ]
        ).map(\.speakerName) == ["Tobias Lindqvist", "Mira Solberg", "Tobias Lindqvist", "Kenji Arai"]
    )
}

/// 名前が 1 文字だけ違う 2 つの発言のほかに、2 枚の画面で同じ発言が 1 つも無い時は、文が同じでも 2 枚の画面を重ねず、どちらの発言も残すこと
/// (名前が 1 文字だけ違う別の人が同じ文を送った時に、片方の発言を消さないため。重ねる位置は、名前が同じか読めていない発言だけで決める)
@Test func mergedScreenMessagesDoesNotOverlapScreensOnlyByMisreadNameMessages() {
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "Are we still on for Friday?", isFromUser: true),
                    ExtractedMessage(text: "Sounds good", isFromUser: false, speakerName: "Alexandra Moreau"),
                ],
                [
                    ExtractedMessage(text: "Sounds good", isFromUser: false, speakerName: "Alexandre Moreau"),
                    ExtractedMessage(text: "See you there", isFromUser: false, speakerName: "Mira Solberg"),
                ],
            ]
        ).map(\.speakerName) == [nil, "Alexandra Moreau", "Alexandre Moreau", "Mira Solberg"]
    )
}

/// 名前が 1 文字だけ違う 2 つの発言が、ほかの発言で決まった位置 (重ねた 3 つのうち 2 つが同じ発言) で重なっても、文が違う時 (名前を除いても違う時) は、どちらの発言も残すこと
/// (前の画面の発言、後の画面の発言の順。名前が 1 文字だけ違う別の人の発言を、後の画面の発言で置き換えて消さないため)。
/// 名前の行が文に入る形でも同じ
@Test func mergedScreenMessagesKeepsBothMessagesOfMisreadNamesWhenTextsDiffer() {
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "On my way", isFromUser: false, speakerName: "Tom"),
                    ExtractedMessage(text: "See you at two", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "Bring the tickets", isFromUser: false, speakerName: "Mira Solberg"),
                ],
                [
                    ExtractedMessage(text: "Running late", isFromUser: false, speakerName: "Tim"),
                    ExtractedMessage(text: "See you at two", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "Bring the tickets", isFromUser: false, speakerName: "Mira Solberg"),
                ],
            ]
        ).map(\.text) == ["On my way", "Running late", "See you at two", "Bring the tickets"]
    )
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "Daniel Weber 9:10 AM\nOn my way", isFromUser: false, speakerName: "Daniel Weber"),
                    ExtractedMessage(text: "Mira Solberg 9:12 AM\nSee you at two", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "Mira Solberg 9:13 AM\nBring the tickets", isFromUser: false, speakerName: "Mira Solberg"),
                ],
                [
                    ExtractedMessage(text: "Daniela Weber 9:10 AM\nRunning late", isFromUser: false, speakerName: "Daniela Weber"),
                    ExtractedMessage(text: "Mira Solberg 9:12 AM\nSee you at two", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "Mira Solberg 9:13 AM\nBring the tickets", isFromUser: false, speakerName: "Mira Solberg"),
                ],
            ]
        ).map(\.speakerName) == ["Daniel Weber", "Daniela Weber", "Mira Solberg", "Mira Solberg"]
    )
}

/// 重なっていない 2 枚の画面に、たまたま同じ短い発言が 1 つあり、同じ位置のほかの発言が、名前が 1 文字だけ違い文も違う発言どうしの時は、
/// 2 枚の画面を重ねず、6 つの発言を画面の順に並べること (文が違う、名前が 1 文字だけ違う発言どうしは、重ねた範囲の数に数える。
/// 数えないと、同じ発言が「1 つのうち 1 つ」になって重なり、「ok」が 1 つ消えて 2 枚の画面の発言が入れ違う)
@Test func mergedScreenMessagesDoesNotOverlapScreensByOneShortMessageWhenMisreadNameTextsDiffer() {
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "Can you send the file?", isFromUser: false, speakerName: "Tobias Lindqvist"),
                    ExtractedMessage(text: "ok", isFromUser: true),
                    ExtractedMessage(text: "Thanks a lot", isFromUser: false, speakerName: "Tobias Lindqvist"),
                ],
                [
                    ExtractedMessage(text: "Are you free tomorrow?", isFromUser: false, speakerName: "Tobias Lindavist"),
                    ExtractedMessage(text: "ok", isFromUser: true),
                    ExtractedMessage(text: "See you at noon", isFromUser: false, speakerName: "Tobias Lindavist"),
                ],
            ]
        ).map(\.text) == ["Can you send the file?", "ok", "Thanks a lot", "Are you free tomorrow?", "ok", "See you at noon"]
    )
}

/// 名前が文に入らない形の画面で、文がたまたまその人の名前の字で始まる発言 (「Will」の「Will do」) の名前を、後の画面で 1 文字読み違えても、
/// 同じ発言として 1 つにまとめること (文の始まりの名前を除いて比べるのは、どちらの文もその発言の名前で始まる時だけ。
/// 片方だけを除くと、「do」と「Will do」を比べて別の発言になり、同じ発言が 2 回並ぶ)
@Test func mergedScreenMessagesMergesMisreadNameMessageWhoseTextStartsWithSpeakerName() {
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "See you at two", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "Will do", isFromUser: false, speakerName: "Will"),
                    ExtractedMessage(text: "Great, thank you both", isFromUser: false, speakerName: "Priya Nakamoto"),
                ],
                [
                    ExtractedMessage(text: "See you at two", isFromUser: false, speakerName: "Mira Solberg"),
                    ExtractedMessage(text: "Will do", isFromUser: false, speakerName: "Wili"),
                    ExtractedMessage(text: "Great, thank you both", isFromUser: false, speakerName: "Priya Nakamoto"),
                    ExtractedMessage(text: "Talk soon", isFromUser: false, speakerName: "Kenji Arai"),
                ],
            ]
        ).map(\.text) == ["See you at two", "Will do", "Great, thank you both", "Talk soon"]
    )
}

/// 名前の読み違いとみなす範囲の境界。2 枚の画面のどちらにも、同じ文の 2 つの発言と、その次の同じ発言 (名前も同じ) がある時に、
/// 3 文字以上の名前が 1 文字だけ違う時 (1 文字が別の字・1 文字少ない・字と数字が入れ替わった「Olivia」と「0livia」) は、
/// 同じ人の同じ発言として 2 枚の画面を重ね (発言は 2 つ)、
/// 2 文字違う時と、片方でも 2 文字以下の名前が 1 文字違う時 (「Jo」と「Ja」、「Jon」と「Jo」、「李」と「王」) と、
/// 数字が別の数字に替わった時・数字が 1 つ増えた時 (「Guest 1」と「Guest 2」、「Guest 1」と「Guest 12」) は、別の人の発言として重ねないこと (発言は 4 つ)
@Test(
    arguments: [
        ("Tobias Lindqvist", "Tobias Lindavist", 2),
        ("Tobias Lindqvist", "Tobias Lindqvis", 2),
        ("Tobias Lindqvist", "Tobias Landavist", 4),
        ("Tobias Lindqvist", "Tobias Lindqvi", 4),
        ("Mika", "Mila", 2),
        ("田中一郎", "田中二郎", 2),
        ("Jon", "Jan", 2),
        ("Jon", "Jo", 4),
        ("Jo", "Ja", 4),
        ("李", "王", 4),
        ("Guest 1", "Guest 2", 4),
        ("Guest 1", "Guest 12", 4),
        ("Guest 12", "Gaest 12", 2),
        ("Olivia", "0livia", 2),
        ("Guest l", "Guest 1", 2),
    ]
)
func mergedScreenMessagesTreatsOneCharacterNameDifferenceAsSameSpeaker(speakerName: String, otherSpeakerName: String, mergedCount: Int) {
    #expect(
        mergedScreenMessages(
            screenMessages: [
                [
                    ExtractedMessage(text: "Sounds good", isFromUser: false, speakerName: speakerName),
                    ExtractedMessage(text: "See you tomorrow", isFromUser: false, speakerName: "Priya Nakamoto"),
                ],
                [
                    ExtractedMessage(text: "Sounds good", isFromUser: false, speakerName: otherSpeakerName),
                    ExtractedMessage(text: "See you tomorrow", isFromUser: false, speakerName: "Priya Nakamoto"),
                ],
            ]
        ).count == mergedCount
    )
}

/// 画面が大きく変わったかの判定の値を測る、描いた画面の発言
private let screenChangeTestMessages = [
    ClosedLoopChatMessage(speakerName: "Mira Solberg", timeText: "10:42 AM", text: "Can you review the new onboarding flow today?", isFromUser: false),
    ClosedLoopChatMessage(speakerName: "Kenji Arai", timeText: "10:45 AM", text: "Sure, I will take a look after lunch.", isFromUser: true),
    ClosedLoopChatMessage(speakerName: "Mira Solberg", timeText: "10:46 AM", text: "Thanks. The second screen feels crowded to me.", isFromUser: false),
    ClosedLoopChatMessage(speakerName: "Kenji Arai", timeText: "10:51 AM", text: "We could move the settings link to the last step.", isFromUser: true),
    ClosedLoopChatMessage(speakerName: "Mira Solberg", timeText: "10:52 AM", text: "Good idea.", isFromUser: false),
]

/// 画面が大きく変わったかの判定の値を測る時に、キーボードに出す読み取り結果
private let screenChangeTestReading = LatestReading(
    capturedAt: Date(timeIntervalSinceReferenceDate: 1000),
    messages: [
        TranslatedMessage(originalText: "Can you review the new onboarding flow today?", translatedText: "今日、新しいオンボーディングの流れを見てもらえますか？")
    ],
    replySuggestions: [ReplySuggestion(text: "Sounds good, thanks!", meaning: "いいですね、ありがとう！")]
)

/// 描いた画面の変わり方ごとに、変わった升の割合 (screenChangeRatio) を測り、残すべき変わり方 (別のチャット・送った画面・新しい発言・キーボードが出た) は
/// 大きく変わったとし、残すべきでない変わり方 (書きかけの文を打った・キーボードに返信案が出た・キーボードに残した画面が出た) は大きく変わったとしないこと。
/// 測った値は SCREEN_CHANGE_RATIO の行に出す (screenLuminanceCellChangeThreshold と screenLargeChangeRatio を選ぶ根拠)。
/// キーボードに残した画面が出ただけで大きく変わったとすると、残した画面がキーボードに出るたびに次の画面を残し、止まらなくなる
@MainActor @Test func drawnScreenChangeRatios() async throws {
    let now = Date(timeIntervalSinceReferenceDate: 1060)
    let keptScreens = [KeyboardScreen(number: 1, capturedAt: now), KeyboardScreen(number: 2, capturedAt: now)]
    let renderer = ClosedLoopFrameRenderer(
        screen: ClosedLoopScreen(
            chatTitle: "#design-team", layout: .thread, messages: Array(screenChangeTestMessages.prefix(4)), draftText: "", keyboard: nil, isDarkMode: false
        ),
        keyboardReading: nil,
        now: now
    )
    defer {
        renderer.invalidate()
    }
    // 画面を描いて、明るさの格子と、Poppo のキーボードの板の上の端を返す
    func drawnScreen(
        messages: [ClosedLoopChatMessage], chatTitle: String, draftText: String, keyboard: ClosedLoopKeyboardKind?, reading: LatestReading?, screens: [KeyboardScreen]
    ) async throws -> (grid: [UInt8], keyboardTopEdge: CGFloat?) {
        let image = try #require(
            await renderer.renderFrame(
                screen: ClosedLoopScreen(chatTitle: chatTitle, layout: .thread, messages: messages, draftText: draftText, keyboard: keyboard, isDarkMode: false),
                keyboardReading: reading,
                keyboardScreens: screens,
                now: now
            )
        )
        return (try #require(screenLuminanceGrid(image: image)), poppoKeyboardTopEdge(image: image))
    }
    let fourMessages = Array(screenChangeTestMessages.prefix(4))
    let chat = try await drawnScreen(messages: fourMessages, chatTitle: "#design-team", draftText: "", keyboard: nil, reading: nil, screens: [])
    let scrolledChat = try await drawnScreen(
        messages: Array(screenChangeTestMessages.dropFirst()), chatTitle: "#design-team", draftText: "", keyboard: nil, reading: nil, screens: []
    )
    let otherChat = try await drawnScreen(
        messages: Array(screenChangeTestMessages.suffix(2)), chatTitle: "Harbor Books", draftText: "", keyboard: nil, reading: nil, screens: []
    )
    let keyboardShown = try await drawnScreen(messages: fourMessages, chatTitle: "#design-team", draftText: "", keyboard: .poppo, reading: nil, screens: [])
    let readingShown = try await drawnScreen(
        messages: fourMessages, chatTitle: "#design-team", draftText: "", keyboard: .poppo, reading: screenChangeTestReading, screens: []
    )
    let screensShown = try await drawnScreen(
        messages: fourMessages, chatTitle: "#design-team", draftText: "", keyboard: .poppo, reading: screenChangeTestReading, screens: keptScreens
    )
    let draftTyped = try await drawnScreen(
        messages: fourMessages, chatTitle: "#design-team", draftText: "Sounds good, thanks!", keyboard: .poppo, reading: screenChangeTestReading, screens: keptScreens
    )
    let newMessage = try await drawnScreen(
        messages: screenChangeTestMessages, chatTitle: "#design-team", draftText: "", keyboard: .poppo, reading: screenChangeTestReading, screens: keptScreens
    )
    let systemKeyboardShown = try await drawnScreen(
        messages: fourMessages, chatTitle: "#design-team", draftText: "", keyboard: .systemQwerty, reading: nil, screens: []
    )
    let systemKeyboardDraftTyped = try await drawnScreen(
        messages: fourMessages, chatTitle: "#design-team", draftText: "Sounds good, thanks!", keyboard: .systemQwerty, reading: nil, screens: []
    )

    #expect(chat.keyboardTopEdge == nil)
    #expect(keyboardShown.keyboardTopEdge != nil)
    for (name, previous, next, isLargeChange) in [
        ("別のチャットを開いた", chat, otherChat, true),
        ("発言 1 つぶん送った", chat, scrolledChat, true),
        ("Poppo のキーボードが出た", chat, keyboardShown, true),
        ("Poppo のキーボードが出ている間に新しい発言が届いた", screensShown, newMessage, true),
        ("キーボードに返信案が出た", keyboardShown, readingShown, false),
        ("キーボードに残した画面が出た", readingShown, screensShown, false),
        ("Poppo のキーボードで書きかけの文を入れた", screensShown, draftTyped, false),
        ("システムのキーボードで書きかけの文を打った", systemKeyboardShown, systemKeyboardDraftTyped, false),
    ] {
        print(
            "SCREEN_CHANGE_RATIO case=\(name) ratio=\(screenChangeRatio(previousGrid: previous.grid, grid: next.grid, comparedHeightRatio: min(previous.keyboardTopEdge ?? 1, next.keyboardTopEdge ?? 1)))"
        )
        #expect(
            isScreenChangedLargely(
                previousGrid: previous.grid, previousKeyboardTopEdge: previous.keyboardTopEdge, grid: next.grid, keyboardTopEdge: next.keyboardTopEdge
            ) == isLargeChange,
            "\(name)"
        )
    }
}

/// 訳す範囲を動かした知らせの状態の値は、画面の番号と範囲の端を載せて、取り出すと同じ値に戻ること (端は 16 ビットの刻みに丸まる)
@MainActor @Test func keyboardScreenCropRangeRequestStateKeepsScreenNumberAndEdges() {
    let request = keyboardScreenCropRangeRequest(
        state: keyboardScreenCropRangeRequestState(screenNumber: 4_000_000_001, topEdge: 0.25, bottomEdge: 0.6))

    #expect(request.screenNumber == 4_000_000_001)
    #expect(abs(request.topEdge - 0.25) < 0.0001)
    #expect(abs(request.bottomEdge - 0.6) < 0.0001)
    // 状態の値を置くための token が無い時は、知らせず false を返す
    #expect(!postKeyboardScreenCropRangeRequest(screenNumber: 1, topEdge: 0.25, bottomEdge: 0.6, notifyToken: nil))
    // 範囲の外の値は 0〜1 に収めて載せる
    #expect(keyboardScreenCropRangeRequest(state: keyboardScreenCropRangeRequestState(screenNumber: 1, topEdge: -1, bottomEdge: 2)).bottomEdge == 1)
}

/// 利用者が動かした範囲は、大きく出す画像に映っている範囲に収め、高さが下限より小さくなる時は上の端を上へ置くこと
@Test func keyboardScreenCropRangeSetByUserClampsEdges() {
    let cropRange = KeyboardScreenCropRange(topEdge: 0.2, bottomEdge: 0.5, visibleBottomEdge: 0.6)

    #expect(
        keyboardScreenCropRangeSetByUser(cropRange: cropRange, topEdge: 0.1, bottomEdge: 0.4)
            == KeyboardScreenCropRange(topEdge: 0.1, bottomEdge: 0.4, visibleBottomEdge: 0.6))
    // 下の端はキーボードの上の端 (0.6) まで。上の端は 0 から
    #expect(
        keyboardScreenCropRangeSetByUser(cropRange: cropRange, topEdge: -0.3, bottomEdge: 0.9)
            == KeyboardScreenCropRange(topEdge: 0, bottomEdge: 0.6, visibleBottomEdge: 0.6))
    // 映っている下の端まで動かした下の端は、状態の値に載せて取り出すと少し手前の値になるが、下の端にそろえる
    #expect(
        keyboardScreenCropRangeSetByUser(
            cropRange: KeyboardScreenCropRange(topEdge: 0.2, bottomEdge: 0.5, visibleBottomEdge: 0.6123),
            topEdge: 0,
            bottomEdge: keyboardScreenCropRangeRequest(state: keyboardScreenCropRangeRequestState(screenNumber: 1, topEdge: 0, bottomEdge: 0.6123)).bottomEdge
        ) == KeyboardScreenCropRange(topEdge: 0, bottomEdge: 0.6123, visibleBottomEdge: 0.6123))
    // 上の端を下の端より下へ動かした時は、下の端から下限 (0.05) だけ上
    #expect(abs(keyboardScreenCropRangeSetByUser(cropRange: cropRange, topEdge: 0.58, bottomEdge: 0.5).topEdge - 0.45) < 0.0001)
    // 下の端を画面の上の端まで動かした時は、下限の高さを残す
    #expect(
        keyboardScreenCropRangeSetByUser(cropRange: cropRange, topEdge: 0, bottomEdge: 0)
            == KeyboardScreenCropRange(topEdge: 0, bottomEdge: 0.05, visibleBottomEdge: 0.6))
}

/// 開発者メニューで選んだキーボードの板の高さは、書いた値を読み込めて、選べる範囲に収めること。ファイルが無い時は nil
@Test func keyboardPanelHeightIsLoadedWithinRange() throws {
    let fileURL = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
    #expect(loadKeyboardPanelHeight(fileURL: fileURL) == nil)

    try saveKeyboardPanelHeight(height: 480, fileURL: fileURL)
    #expect(loadKeyboardPanelHeight(fileURL: fileURL) == 480)

    try saveKeyboardPanelHeight(height: 1000, fileURL: fileURL)
    #expect(loadKeyboardPanelHeight(fileURL: fileURL) == keyboardPanelHeightRange.upperBound)
    try saveKeyboardPanelHeight(height: 10, fileURL: fileURL)
    #expect(loadKeyboardPanelHeight(fileURL: fileURL) == keyboardPanelHeightRange.lowerBound)
}

/// 高さとして読めない中身のファイルは nil になること。書けない場所への保存はエラーを投げること
@Test func keyboardPanelHeightIsNotLoadedFromBrokenFileAndSaveThrowsWhenUnwritable() throws {
    let fileURL = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
    try Data("not a height".utf8).write(to: fileURL)
    #expect(loadKeyboardPanelHeight(fileURL: fileURL) == nil)

    #expect(throws: (any Error).self) {
        try saveKeyboardPanelHeight(height: 480, fileURL: fileURL.appending(path: "missing-directory/height.json"))
    }
}

/// 画面の高さから決める板の高さは、500pt を上限に、画面の低い端末では 244pt を残した高さまで下がり、280pt より低くならないこと。
/// 画面が分からない時は 500pt になること
@Test(
    arguments: [
        // iPhone SE (第 3 世代)・iPhone 17 Pro Max
        (667, 423), (956, 500),
        // 500pt に届く境目 (744pt) の前後
        (743, 499), (744, 500), (745, 500),
        // 280pt で止まる境目 (524pt) の前後と、横向きの低い画面
        (525, 281), (524, 280), (523, 280), (375, 280), (0, 280),
        (nil, 500),
    ] as [(CGFloat?, CGFloat)]
)
func keyboardPanelHeightIsLimitedByScreenHeight(screenHeight: CGFloat?, expectedPanelHeight: CGFloat) {
    #expect(keyboardPanelHeightLimitedByScreen(screenHeight: screenHeight, isExpanded: false) == expectedPanelHeight)
}

/// 利用者が板を高くしている時は、上限が 600pt になり、画面の高さが足りない時は、高くしていない時と同じく、画面の高さから 244pt を引いた高さまで下がること
@Test(arguments: [(874, 600), (845, 600), (844, 600), (843, 599), (744, 500), (667, 423), (375, 280), (nil, 600)] as [(CGFloat?, CGFloat)])
func keyboardPanelHeightIsLimitedByScreenHeightWhenExpanded(screenHeight: CGFloat?, expectedPanelHeight: CGFloat) {
    #expect(keyboardPanelHeightLimitedByScreen(screenHeight: screenHeight, isExpanded: true) == expectedPanelHeight)
}

/// 板の高さを切り替えられるのは、高くした時と、していない時で高さが違う画面だけであること (高さ 744pt 以下の画面では、どちらも同じ高さまで下がる)
@Test(arguments: [(874, true), (745, true), (744, false), (667, false), (375, false), (nil, true)] as [(CGFloat?, Bool)])
func canToggleKeyboardPanelHeightOnlyWhenHeightsDiffer(screenHeight: CGFloat?, expectedCanToggle: Bool) {
    #expect(canToggleKeyboardPanelHeight(fileURL: nil, screenHeight: screenHeight) == expectedCanToggle)
}

/// キーボードの画面 (KeyboardView) が、システムから読んだ画面の高さから決めた高さになり、作り直さなくても、後から変わった画面の高さに追従すること
/// (開発者メニューで高さを選んでいない時)
@Test(.timeLimit(.minutes(1))) @MainActor func keyboardViewHeightFollowsScreenHeight() async throws {
    let systemState = KeyboardSystemState()
    let hostingController = UIHostingController(
        rootView: KeyboardView(
            systemState: systemState,
            replyGuidanceEditing: KeyboardReplyGuidanceEditing(),
            onSwitchKeyboard: {},
            onDismissKeyboard: {},
            latestReadingFileURL: nil,
            keyboardCaptureStatusFileURL: nil,
            keyboardChatsFileURL: nil,
            keyboardScreensDirectoryURL: nil,
            keyboardReplyGuidanceRequestsDirectoryURL: nil,
            hasFullAccess: { true },
            onInsertText: { _ in },
            onRequestTranslation: { _, _, _ in false },
            onRequestScreenTranslationOverlay: { _ in false },
            onRequestScreenCropRange: { _, _, _ in false },
            onTranslationOutcome: { _ in },
            onSaveReplyGuidance: { _, _ in false }
        )
    )
    // nil: まだ測れていない時
    for (screenHeight, expectedPanelHeight) in [(nil, 500), (667, 423), (956, 500), (667, 423)] as [(CGFloat?, CGFloat)] {
        systemState.update(needsInputModeSwitchKey: false, measuredScreenHeight: screenHeight)
        // 375: iPhone SE の画面の幅。10000: 高さを制限しない大きさ。描き直しは次の run loop になるため、変わるまで待つ (変わらなければ時間の上限で落ちる)
        while hostingController.sizeThatFits(in: CGSize(width: 375, height: 10000)).height != expectedPanelHeight {
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}

/// キーボードの画面 (KeyboardView) の高さが、板を高くしているかの選択 (キーボードの UserDefaults) に、作り直さなくても追従すること
/// (高さ 874pt の画面。選択はテストごとの UserDefaults に置く)
@Test(.timeLimit(.minutes(1))) @MainActor func keyboardViewHeightFollowsExpandedSelection() async throws {
    let userDefaults = try #require(UserDefaults(suiteName: "poppo-tests-\(UUID().uuidString)"))
    let systemState = KeyboardSystemState()
    systemState.update(needsInputModeSwitchKey: false, measuredScreenHeight: 874)
    let hostingController = UIHostingController(
        rootView: KeyboardView(
            systemState: systemState,
            replyGuidanceEditing: KeyboardReplyGuidanceEditing(),
            onSwitchKeyboard: {},
            onDismissKeyboard: {},
            latestReadingFileURL: nil,
            keyboardCaptureStatusFileURL: nil,
            keyboardChatsFileURL: nil,
            keyboardScreensDirectoryURL: nil,
            keyboardReplyGuidanceRequestsDirectoryURL: nil,
            hasFullAccess: { true },
            onInsertText: { _ in },
            onRequestTranslation: { _, _, _ in false },
            onRequestScreenTranslationOverlay: { _ in false },
            onRequestScreenCropRange: { _, _, _ in false },
            onTranslationOutcome: { _ in },
            onSaveReplyGuidance: { _, _ in false }
        )
        .defaultAppStorage(userDefaults)
    )
    for (isExpanded, expectedPanelHeight) in [(false, 500), (true, 600), (false, 500)] as [(Bool, CGFloat)] {
        userDefaults.set(isExpanded, forKey: keyboardPanelIsExpandedUserDefaultsKey)
        // 393: iPhone 16 の画面の幅。10000: 高さを制限しない大きさ。描き直しは次の run loop になるため、変わるまで待つ (変わらなければ時間の上限で落ちる)。
        // 20 ミリ秒: 画面の更新に main thread を空ける間隔
        while hostingController.sizeThatFits(in: CGSize(width: 393, height: 10000)).height != expectedPanelHeight {
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}

/// キーボードの板に使う高さは、開発者メニューで選んだ高さがあればその高さのまま (画面の高さで下げない)、
/// 選んでいない時・消した後・置き場所が無い時は画面の高さから決めた高さになること。
/// 消す処理は、ファイルが無い時に何度呼んでもエラーにならないこと
@Test func keyboardPanelHeightInUseIsSelectedHeightOrDefault() throws {
    let fileURL = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
    #expect(keyboardPanelHeightInUse(fileURL: fileURL, screenHeight: 667, isExpanded: false) == 423)
    #expect(keyboardPanelHeightInUse(fileURL: nil, screenHeight: 667, isExpanded: false) == 423)
    #expect(keyboardPanelHeightInUse(fileURL: nil, screenHeight: 874, isExpanded: true) == 600)

    try saveKeyboardPanelHeight(height: 520, fileURL: fileURL)
    // 開発者メニューで高さを選んでいる間は、切り替えても高さが変わらないため、切り替えられない
    #expect(!canToggleKeyboardPanelHeight(fileURL: fileURL, screenHeight: 874))
    #expect(keyboardPanelHeightInUse(fileURL: fileURL, screenHeight: 667, isExpanded: false) == 520)

    try removeKeyboardPanelHeight(fileURL: fileURL)
    try removeKeyboardPanelHeight(fileURL: fileURL)
    #expect(keyboardPanelHeightInUse(fileURL: fileURL, screenHeight: 667, isExpanded: false) == 423)
}

/// 2 枚の画面に重なる発言が 2 つだけで、後の画面が 1 つの発言の 1 文字を読み違えた時も、重ねて 1 つにまとめること (同じ発言が 2 回並ばない。
/// 読み違えた発言は、前の画面の発言を残す)。数字が違う文と、短い文の 1 文字違いは、読み違いとみなさず、重ねないこと
@Test func mergedScreenMessagesMergesMessagesMisreadByOneCharacter() {
    let olderMessages = [
        ExtractedMessage(text: "Lake trip 10:42 AM\nCan you review the new onboarding flow today?", isFromUser: false),
        ExtractedMessage(text: "Lake trip 10:45 AM\nSure, I will take a look after lunch.", isFromUser: false),
        ExtractedMessage(text: "Lake trip 10:47 AM\nThanks. The second screen feels crowded to me.", isFromUser: false),
        ExtractedMessage(text: "Lake trip 11:02 AM\nWe could move the settings link to the last step.", isFromUser: false),
    ]
    #expect(
        mergedScreenMessages(screenMessages: [
            olderMessages,
            [ExtractedMessage(text: "Lake trip 10:47 AM\nThanks. The second screen feels crowdea to me.", isFromUser: false), olderMessages[3]],
        ]) == olderMessages)

    let differentNumberMessages = [
        ExtractedMessage(text: "Lake trip 10:48 AM\nThanks. The second screen feels crowded to me.", isFromUser: false), olderMessages[3],
    ]
    #expect(mergedScreenMessages(screenMessages: [olderMessages, differentNumberMessages]) == olderMessages + differentNumberMessages)

    let shortMessages = [ExtractedMessage(text: "Go now", isFromUser: false), ExtractedMessage(text: "See you there", isFromUser: false)]
    let misreadShortMessages = [ExtractedMessage(text: "Go not", isFromUser: false), shortMessages[1]]
    #expect(mergedScreenMessages(screenMessages: [shortMessages, misreadShortMessages]) == shortMessages + misreadShortMessages)
}

/// 1 文字の読み違いとみなすのは、20 文字以上の同じ文字数の文で、1 文字だけが別の字の時だけであること:
/// 19 文字の文・1 文字多い文・2 文字違う文は、文が同じ長い発言がもう 1 つあっても重ねないこと
@Test func mergedScreenMessagesTreatsOnlyOneSubstitutedCharacterInLongTextAsMisread() {
    let sameMessage = ExtractedMessage(text: "See you at the station entrance", isFromUser: false)
    let mergedCount = { (olderText: String, newerText: String) -> Int in
        mergedScreenMessages(screenMessages: [
            [ExtractedMessage(text: olderText, isFromUser: false), sameMessage],
            [ExtractedMessage(text: newerText, isFromUser: false), sameMessage],
        ]).count
    }
    #expect(mergedCount("abcdefghijklmnopqrst", "abcdefghijklmnopqrsx") == 2)
    #expect(mergedCount("abcdefghijklmnopqrs", "abcdefghijklmnopqrx") == 4)
    #expect(mergedCount("abcdefghijklmnopqrst", "abcdefghijXklmnopqrst") == 4)
    #expect(mergedCount("abcdefghijklmnopqrst", "abcdefghijklmnopqrxx") == 4)
}

/// 1 文字だけ言い直した別の発言 (曜日の言い直し) が、重なりの無い 2 枚の画面の境目に並んだ時は、重ねずにどちらも残すこと
/// (読み違いとみなせる発言だけを根拠に重ねない)
@Test func mergedScreenMessagesKeepsMessageCorrectedByOneCharacterAtScreenBoundary() {
    let olderMessages = [
        ExtractedMessage(text: "お疲れさまです", isFromUser: false),
        ExtractedMessage(text: "来週の月曜日の午後に駅前のカフェで会いましょう", isFromUser: false),
    ]
    let newerMessages = [
        ExtractedMessage(text: "来週の火曜日の午後に駅前のカフェで会いましょう", isFromUser: false),
        ExtractedMessage(text: "よろしくお願いします", isFromUser: false),
    ]
    #expect(mergedScreenMessages(screenMessages: [olderMessages, newerMessages]) == olderMessages + newerMessages)
}

/// 選んだキーボードの板の高さ (height) を書いたファイルを、書き込めないディレクトリに作って返す (ファイルを書き換えることも消すこともできない)。
/// 呼ぶたびに別のディレクトリを作るため、テストどうしで混ざらない。権限を戻すのは呼ぶ側
private func makeUnwritableKeyboardPanelHeightFile(height: CGFloat) throws -> URL {
    let directoryURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    let fileURL = directoryURL.appending(path: "height.json")
    try saveKeyboardPanelHeight(height: height, fileURL: fileURL)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directoryURL.path)
    return fileURL
}

/// 開発者メニューで選んだ高さを消せない時 (書き込めないディレクトリのファイル) は、エラーを投げること
@Test func removeKeyboardPanelHeightThrowsWhenFileCannotBeRemoved() throws {
    let fileURL = try makeUnwritableKeyboardPanelHeightFile(height: 480)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fileURL.deletingLastPathComponent().path)
    }

    #expect(throws: (any Error).self) {
        try removeKeyboardPanelHeight(fileURL: fileURL)
    }
    #expect(loadKeyboardPanelHeight(fileURL: fileURL) == 480)
}

/// 文が 1 文字の読み違いの形でも、自分の発言か相手の発言かが違う時と、名前が 1 文字だけ違う時は、読み違いとみなさず、重ねないこと
@Test func mergedScreenMessagesDoesNotTreatDifferentSideOrMisreadNameAsMisreadText() {
    let sameMessage = ExtractedMessage(text: "See you at the station entrance", isFromUser: false)
    let olderMessages = [ExtractedMessage(text: "abcdefghijklmnopqrst", isFromUser: false, speakerName: "Mika"), sameMessage]

    let userMessages = [ExtractedMessage(text: "abcdefghijklmnopqrsx", isFromUser: true, speakerName: "Mika"), sameMessage]
    #expect(mergedScreenMessages(screenMessages: [olderMessages, userMessages]) == olderMessages + userMessages)

    let misreadNameMessages = [ExtractedMessage(text: "abcdefghijklmnopqrsx", isFromUser: false, speakerName: "Mila"), sameMessage]
    #expect(mergedScreenMessages(screenMessages: [olderMessages, misreadNameMessages]) == olderMessages + misreadNameMessages)
}

/// 文が同じ発言 2 つで重ねる位置が決まる 2 枚では、1 文字だけ違う 20 文字以上の発言を、読み違いとして前の画面の文にまとめること
/// (1 文字だけ編集した発言と読み違いを、入力から見分けられない。読み直すたびに読み違いが出たり消えたりしても、出した文が入れ替わらない方を取った)。
/// 名前と時刻の行を除くと 20 文字に足りない発言は、読み違いとみなさず、後の画面の文を残すこと
@Test func mergedScreenMessagesKeepsOlderTextForOneCharacterDifferenceBetweenSameMessages() {
    let message = { (text: String) in ExtractedMessage(text: text, isFromUser: false) }
    let olderMessages = [message("お疲れさまです"), message("来週の月曜日の午後に駅前のカフェで会いましょう"), message("よろしくお願いします")]
    #expect(
        mergedScreenMessages(screenMessages: [
            olderMessages, [olderMessages[0], message("来週の火曜日の午後に駅前のカフェで会いましょう"), olderMessages[2]],
        ]) == olderMessages)

    let editedShortMessages = [olderMessages[0], message("Alexandria Johnson 10:42 AM\nGo not"), olderMessages[2]]
    #expect(
        mergedScreenMessages(screenMessages: [
            [olderMessages[0], message("Alexandria Johnson 10:42 AM\nGo now"), olderMessages[2]], editedShortMessages,
        ]) == editedShortMessages)
}

/// 文が同じ発言が、別の場面でも繰り返す短い発言 1 つだけの時は、1 文字だけ違う 20 文字以上の発言を読み違いとみなさず、どちらも残すこと
/// (重なりの無い 2 枚の画面に、1 文字だけ言い直した発言と、同じ短い返事が並んだ時に、言い直した発言を消さない)。
/// 長い発言の断片として同じとみなせるだけの短い発言も、根拠にしないこと
@Test func mergedScreenMessagesKeepsOneCharacterDifferenceBesideOnlyShortSameMessage() {
    let message = { (text: String) in ExtractedMessage(text: text, isFromUser: false) }
    let olderMessages = [message("来週の月曜日の午後に駅前のカフェで会いましょう"), message("よろしくお願いします")]
    let newerMessages = [message("来週の火曜日の午後に駅前のカフェで会いましょう"), message("よろしくお願いします")]
    #expect(mergedScreenMessages(screenMessages: [olderMessages, newerMessages]) == olderMessages + newerMessages)
    let fragmentMessages = [message("Please bring the glue folder tomorrow"), message("entrance")]
    #expect(
        mergedScreenMessages(screenMessages: [
            [message("Please bring the blue folder tomorrow"), message("See you at the station entrance")], fragmentMessages,
        ]) == [message("Please bring the blue folder tomorrow"), message("See you at the station entrance")] + fragmentMessages)
}

/// キーボードが始めに見せる画面は、Poppo のキーボードが映っていない、いちばん新しい画面であること (範囲を読めない画面も、映っていないものとする)。
/// どの画面にもキーボードが映っている時は、いちばん新しい画面。画面が無い時は nil
@Test func keyboardScreenNumberShownFirstIsNewestScreenWithoutKeyboard() {
    let screens = (1...3).map { keyboardScreen(number: UInt32($0), capturedAt: TimeInterval($0)) }
    let cropRanges: [UInt32: KeyboardScreenCropRange] = [
        2: KeyboardScreenCropRange(topEdge: 0, bottomEdge: 1, visibleBottomEdge: 1),
        3: KeyboardScreenCropRange(topEdge: 0, bottomEdge: 0.3, visibleBottomEdge: 0.3),
    ]
    #expect(keyboardScreenNumberShownFirst(screens: screens) { cropRanges[$0] } == 2)
    #expect(keyboardScreenNumberShownFirst(screens: Array(screens.suffix(1))) { cropRanges[$0] } == 3)
    #expect(keyboardScreenNumberShownFirst(screens: screens) { _ in nil } == 3)
    #expect(keyboardScreenNumberShownFirst(screens: screens) { _ in cropRanges[3] } == 3)
    #expect(keyboardScreenNumberShownFirst(screens: []) { cropRanges[$0] } == nil)
}

/// キーボードが今見せる画面は、見ている画面が残っていればその画面、残っていない時 (まだ決めていない・一覧から外れた・前の回の番号) は始めに見せる画面であること
@Test func keyboardScreenNumberToShowKeepsShownScreenWhileListed() {
    let screens = (1...3).map { keyboardScreen(number: UInt32($0), capturedAt: TimeInterval($0)) }
    #expect(keyboardScreenNumberToShow(shownScreenNumber: 1, screens: screens) { _ in nil } == 1)
    #expect(keyboardScreenNumberToShow(shownScreenNumber: nil, screens: screens) { _ in nil } == 3)
    #expect(keyboardScreenNumberToShow(shownScreenNumber: 9, screens: screens) { _ in nil } == 3)
    #expect(keyboardScreenNumberToShow(shownScreenNumber: 1, screens: Array(screens.suffix(2))) { _ in nil } == 3)
    #expect(keyboardScreenNumberToShow(shownScreenNumber: 1, screens: []) { _ in nil } == nil)
}

/// 見ている画面の位置の文は、新しい方から何枚目か / 全部で何枚か であること。見ている画面が一覧に無い時と、画面が無い時は nil
@Test func keyboardScreenPositionTextCountsFromNewestScreen() {
    let screens = (1...3).map { keyboardScreen(number: UInt32($0), capturedAt: TimeInterval($0)) }
    #expect(keyboardScreenPositionText(screens: screens, shownScreenNumber: 3) == "1 / 3")
    #expect(keyboardScreenPositionText(screens: screens, shownScreenNumber: 1) == "3 / 3")
    #expect(keyboardScreenPositionText(screens: screens, shownScreenNumber: 9) == nil)
    #expect(keyboardScreenPositionText(screens: screens, shownScreenNumber: nil) == nil)
    #expect(keyboardScreenPositionText(screens: [], shownScreenNumber: 1) == nil)
}

/// 「返信を書く」の頼みに添える値は、返信を書く 1 枚だけを選んだ値であること。番号が nil の時 (画面が出ていない時の頼み) は、どの画面も選んでいない値 (0) であること
@Test func keyboardReplyScreenSelectionStateSelectsOnlyGivenScreen() {
    let screens = (1...3).map { keyboardScreen(number: UInt32($0), capturedAt: TimeInterval($0)) }
    #expect(keyboardReplyScreenSelectionState(screens: screens, screenNumber: 2) == keyboardScreenSelectionState(screens: screens, selectedNumbers: [2]))
    #expect(keyboardReplyScreenSelectionState(screens: screens, screenNumber: 2) == (3 << 32 | 0b010))
    #expect(keyboardReplyScreenSelectionState(screens: screens, screenNumber: 3) == (3 << 32 | 0b001))
    #expect(keyboardReplyScreenSelectionState(screens: screens, screenNumber: nil) == 0)
}

/// 文が同じ 20 文字以上の発言が、名前が 1 文字だけ違う発言どうしだけの時は、1 文字だけ違う 20 文字以上の発言を読み違いとみなさず、どちらも残すこと
/// (名前が 1 文字だけ違う別の人が同じ文を送った時に、それを根拠に重ねて、言い直した発言を消さない)
@Test func mergedScreenMessagesKeepsOneCharacterDifferenceBesideOnlyMisreadNameSameMessage() {
    let olderMessages = [
        ExtractedMessage(text: "来週の月曜日の午後に駅前のカフェで会いましょう", isFromUser: false),
        ExtractedMessage(text: "See you at the station entrance", isFromUser: false, speakerName: "Mika"),
    ]
    let newerMessages = [
        ExtractedMessage(text: "来週の火曜日の午後に駅前のカフェで会いましょう", isFromUser: false),
        ExtractedMessage(text: "See you at the station entrance", isFromUser: false, speakerName: "Mila"),
    ]
    #expect(mergedScreenMessages(screenMessages: [olderMessages, newerMessages]) == olderMessages + newerMessages)
}

/// 文が同じ 20 文字以上の発言の片方だけが 2 行以上に読まれた時 (2 行目は絵文字だけ) は、1 行目を除かずに数えて、重ねる根拠にすること:
/// 1 文字読み違えた発言は前の画面の文を残し、同じ発言は長い方を残す
@Test(arguments: [
    ("See you at the station entrance", "See you at the station entrance\n👍"),
    ("See you at the station entrance\n👍", "See you at the station entrance"),
])
func mergedScreenMessagesCountsFirstLineWhenOnlyOneTextHasMultipleLines(olderText: String, newerText: String) {
    let message = { (text: String) in ExtractedMessage(text: text, isFromUser: false) }
    #expect(
        mergedScreenMessages(screenMessages: [
            [message("Thanks. The second screen feels crowded to me."), message(olderText)],
            [message("Thanks. The second screen feels crowdea to me."), message(newerText)],
        ]) == [message("Thanks. The second screen feels crowded to me."), message("See you at the station entrance\n👍")])
}

/// どちらも 2 行以上で 1 行目が違う時は、1 行目も文字数に数えること: 2 行目が 20 文字に足りなくても、全体で 20 文字以上なら、
/// 1 行目の名前を 1 文字読み違えた発言を読み違いとみなし、前の画面の文を残して重ねる
@Test func mergedScreenMessagesCountsFirstLineWhenFirstLinesDiffer() {
    let message = { (text: String) in ExtractedMessage(text: text, isFromUser: false) }
    let olderMessages = [message("Alexandria Johnson\nGo now"), message("See you at the station entrance")]
    #expect(mergedScreenMessages(screenMessages: [olderMessages, [message("Alexandrla Johnson\nGo now"), olderMessages[1]]]) == olderMessages)
}

/// システムから読んだ値を渡すと、変わった値に置き換わり、画面の高さが取れない時 (nil) は、最後に測れた高さが残ること (一度も測れていなければ nil のまま)
@Test @MainActor func keyboardSystemStateKeepsLastScreenHeightWhenScreenIsUnavailable() {
    let systemState = KeyboardSystemState()
    systemState.update(needsInputModeSwitchKey: true, measuredScreenHeight: nil)
    #expect(systemState.needsInputModeSwitchKey)
    #expect(systemState.screenHeight == nil)

    systemState.update(needsInputModeSwitchKey: false, measuredScreenHeight: 667)
    #expect(!systemState.needsInputModeSwitchKey)
    #expect(systemState.screenHeight == 667)

    systemState.update(needsInputModeSwitchKey: true, measuredScreenHeight: nil)
    #expect(systemState.needsInputModeSwitchKey)
    #expect(systemState.screenHeight == 667)
}

/// 監視している側への変化の知らせは、切り替えるキーの要否か画面の高さが変わった時だけ届き、同じ値と、取れない画面の高さ (nil) では届かないこと
@Test(
    arguments: [(false, 667, false), (false, nil, false), (true, 667, true), (false, 375, true)] as [(Bool, CGFloat?, Bool)]
)
@MainActor func keyboardSystemStateNotifiesOnlyWhenChanged(needsInputModeSwitchKey: Bool, measuredScreenHeight: CGFloat?, isNotified: Bool) async {
    let systemState = KeyboardSystemState()
    systemState.update(needsInputModeSwitchKey: false, measuredScreenHeight: 667)
    await confirmation(expectedCount: isNotified ? 1 : 0) { notified in
        withObservationTracking {
            _ = (systemState.needsInputModeSwitchKey, systemState.screenHeight)
        } onChange: {
            notified()
        }
        systemState.update(needsInputModeSwitchKey: needsInputModeSwitchKey, measuredScreenHeight: measuredScreenHeight)
    }
}

#if DEBUG
/// 開発者メニューが使う画面の高さが、simulator が環境変数で知らせる画面の高さ (ピクセル数を倍率で割った値) と同じになること
@Test func debugScreenHeightMatchesSimulatorScreen() throws {
    let environment = ProcessInfo.processInfo.environment
    #expect(
        debugScreenHeight()
            == CGFloat(
                try #require(environment["SIMULATOR_MAINSCREEN_HEIGHT"].flatMap(Double.init))
                    / #require(environment["SIMULATOR_MAINSCREEN_SCALE"].flatMap(Double.init))))
}

/// 開発者メニューで高さを選ぶと、ファイルに書いて選んである値を変え、前のエラーの文を消すこと。戻すと、ファイルを消して、画面の高さから決めた高さに戻すこと
@Test func debugKeyboardPanelHeightIsSavedAndReset() {
    let fileURL = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
    var selectedKeyboardPanelHeight = keyboardPanelHeight
    var operationError: String? = "前の操作のエラー"

    saveDebugKeyboardPanelHeight(
        height: 520, fileURL: fileURL, selectedKeyboardPanelHeight: &selectedKeyboardPanelHeight, operationError: &operationError)
    #expect(selectedKeyboardPanelHeight == 520)
    #expect(loadKeyboardPanelHeight(fileURL: fileURL) == 520)
    #expect(operationError == nil)

    operationError = "前の操作のエラー"
    resetDebugKeyboardPanelHeight(fileURL: fileURL, screenHeight: 667, selectedKeyboardPanelHeight: &selectedKeyboardPanelHeight, operationError: &operationError)
    #expect(selectedKeyboardPanelHeight == 423)
    #expect(loadKeyboardPanelHeight(fileURL: fileURL) == nil)
    #expect(operationError == nil)
}

/// App Group を使えない時 (置き場所が nil) は、高さを選んでも戻しても、選んである値を変えずに、使えないことを伝える文を出すこと
@Test func debugKeyboardPanelHeightIsKeptWhenAppGroupIsUnavailable() {
    var selectedKeyboardPanelHeight: CGFloat = 480
    var operationError: String?

    saveDebugKeyboardPanelHeight(height: 520, fileURL: nil, selectedKeyboardPanelHeight: &selectedKeyboardPanelHeight, operationError: &operationError)
    #expect(selectedKeyboardPanelHeight == 480)
    #expect(operationError == debugAppGroupUnavailableMessage)

    operationError = nil
    resetDebugKeyboardPanelHeight(fileURL: nil, screenHeight: 667, selectedKeyboardPanelHeight: &selectedKeyboardPanelHeight, operationError: &operationError)
    #expect(selectedKeyboardPanelHeight == 480)
    #expect(operationError == debugAppGroupUnavailableMessage)
}

/// 高さを書けない時と消せない時 (書き込めないディレクトリのファイル) は、選んである値とファイルの高さを変えずに、エラーの文を出すこと
@Test func debugKeyboardPanelHeightIsKeptWhenFileCannotBeChanged() throws {
    let fileURL = try makeUnwritableKeyboardPanelHeightFile(height: 480)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fileURL.deletingLastPathComponent().path)
    }
    var selectedKeyboardPanelHeight: CGFloat = 480
    var operationError: String?

    saveDebugKeyboardPanelHeight(
        height: 520, fileURL: fileURL, selectedKeyboardPanelHeight: &selectedKeyboardPanelHeight, operationError: &operationError)
    #expect(selectedKeyboardPanelHeight == 480)
    #expect(operationError?.isEmpty == false)

    operationError = nil
    resetDebugKeyboardPanelHeight(fileURL: fileURL, screenHeight: 667, selectedKeyboardPanelHeight: &selectedKeyboardPanelHeight, operationError: &operationError)
    #expect(selectedKeyboardPanelHeight == 480)
    #expect(operationError?.isEmpty == false)
    #expect(loadKeyboardPanelHeight(fileURL: fileURL) == 480)
}
#endif

/// 頼みの状態と結果は、最後に「返信を書く」を押した画面にだけ出すこと (まだ押していない時は出さない)。
/// 押した画面がもう残っていない時と、画面が無い時に押した後で画面が残った時は、今見ている画面に出すこと。画面が 1 枚も無い時は、番号が nil の所に出すこと
@Test func showsKeyboardReplyResultUnderRequestedScreenOrShownScreen() {
    let screens = (1...3).map { keyboardScreen(number: UInt32($0), capturedAt: TimeInterval($0)) }
    let shows = { (screenNumber: UInt32?, isRequested: Bool, requestedScreenNumber: UInt32?, screens: [KeyboardScreen]) in
        showsKeyboardReplyResult(
            screenNumber: screenNumber, isRequested: isRequested, requestedScreenNumber: requestedScreenNumber, screens: screens, shownScreenNumber: 3)
    }
    #expect(shows(2, true, 2, screens))
    #expect(!shows(3, true, 2, screens))
    #expect(!shows(2, false, 2, screens))
    #expect(shows(3, true, 9, screens))
    #expect(!shows(2, true, 9, screens))
    #expect(shows(3, true, nil, screens))
    #expect(!shows(nil, true, nil, screens))
    #expect(shows(nil, true, nil, []))
    #expect(shows(nil, true, 2, []))
    #expect(!shows(nil, false, nil, []))
}
