import CoreGraphics
import Foundation
import ImageIO

/// 画面が大きく変わったかを比べるための格子の、横の升の数。
/// 24: iPhone の画面 (幅 402pt 前後) で 1 升が約 17pt になり、チャットの文字の 1 行 (本文の大きさ 17pt) の有無が升の明るさに出る
nonisolated let screenLuminanceGridColumnCount = 24

/// 画面が大きく変わったかを比べるための格子の、縦の升の数。
/// 52: 画面の縦横比 (iPhone は 9:19.5 前後) で升がほぼ正方形になる数
nonisolated let screenLuminanceGridRowCount = 52

/// 升の明るさ (0〜255) がこの値以上違う時に、その升が変わったとみなす。
/// 12: 白い背景の升に文字が 1 行入ると、升の明るさは 20 以上下がる (PoppoTests/KeyboardScreenStoreTests の drawnScreenChangeRatios が出す、描いたチャットの画面での実測)。
/// 時計の数字が替わった時や、動画にした時の色のずれ (数段) では変わったとみなさない
nonisolated let screenLuminanceCellChangeThreshold = 12

/// 変わった升の割合がこの値以上の時に、画面が大きく変わったとみなす。
/// 値と、描いたチャットの画面で測った割合 (発言が 1 つ増えた・スクロールした・キーボードが出た・時計だけが替わった) は
/// PoppoTests/KeyboardScreenStoreTests の drawnScreenChangeRatios に書いてある
nonisolated let screenLargeChangeRatio = 0.08

/// 画面が落ち着いたかを確かめる間隔 (秒)。この間隔を空けて見た 2 つの画面が大きく変わっていなければ、落ち着いた画面とみなす。
/// 0.5 秒: キーボードの出入りの動き (UIKit の keyboardAnimationDurationUserInfoKey は 0.25 秒) より長く、スクロールが止まるまでは画面が動き続けるため、
/// 動きの途中の 2 つの画面が同じに見えない間隔。短くするほど、取り込み中に画面を画像にする回数が増える (実機での負荷は測っていない)
nonisolated let screenSampleInterval: TimeInterval = 0.5

/// キーボードに並べる画面の、文字が読める元の大きさの画面を置くディレクトリ (本体アプリの Application Support の中)。
/// 読み取った時点の履歴のディレクトリとは分ける (履歴の期限切れの整理が、記録の無いファイルとして消さないようにする)
nonisolated func captureScreensDirectoryURL() -> URL {
    URL.applicationSupportDirectory.appending(path: "capture-screens", directoryHint: .isDirectory)
}

/// キーボードに並べる小さい画像の幅 (画素)。
/// 120: キーボードの並びの画像の幅 (keyboardScreenThumbnailDisplayWidth の 40pt) を、3 倍の画面の 1 画素に合わせた大きさ。
/// 文字は読めず、どの画面かを見分けられるだけの大きさにする
nonisolated let keyboardScreenThumbnailWidth = 120

/// image の明るさを、横 screenLuminanceGridColumnCount・縦 screenLuminanceGridRowCount の升に均した値 (0〜255。上の段から、段の中は左から) を返す。
/// 作れない時は nil
nonisolated func screenLuminanceGrid(image: CGImage) -> [UInt8]? {
    var values = [UInt8](repeating: 0, count: screenLuminanceGridColumnCount * screenLuminanceGridRowCount)
    guard
        values.withUnsafeMutableBytes({ buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress,
                    width: screenLuminanceGridColumnCount,
                    height: screenLuminanceGridRowCount,
                    bitsPerComponent: 8,
                    bytesPerRow: screenLuminanceGridColumnCount,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                )
            else {
                return false
            }
            // 升の中の画素を均すため (既定の補間では、升の中の一部の画素だけを拾い、同じ画面でも映像ごとに値が動く)
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: screenLuminanceGridColumnCount, height: screenLuminanceGridRowCount))
            return true
        })
    else {
        return nil
    }
    return values
}

/// 2 つの画面の明るさの格子 (previousGrid と grid。screenLuminanceGrid(image:)) を比べ、変わった升の割合 (0〜1) を返す。
/// 比べるのは、上から comparedHeightRatio (画面の高さを 1 とした位置) までの段だけ (Poppo のキーボードが映っている画面で、キーボードの部分を比べないため)。
/// 比べる段が無い時は 0 を返す
nonisolated func screenChangeRatio(previousGrid: [UInt8], grid: [UInt8], comparedHeightRatio: CGFloat) -> Double {
    let comparedCellCount = min(
        Int(comparedHeightRatio * CGFloat(screenLuminanceGridRowCount)) * screenLuminanceGridColumnCount,
        previousGrid.count,
        grid.count
    )
    guard comparedCellCount > 0 else {
        return 0
    }
    return Double(
        zip(previousGrid.prefix(comparedCellCount), grid.prefix(comparedCellCount))
            .filter { abs(Int($0) - Int($1)) >= screenLuminanceCellChangeThreshold }
            .count
    ) / Double(comparedCellCount)
}

/// 画面 (grid と、Poppo のキーボードの板の上の端 keyboardTopEdge。映っていない時は nil) が、前に残した画面 (previousGrid と previousKeyboardTopEdge) から
/// 大きく変わったか。キーボードが映っている時は、2 つの画面のどちらでもキーボードより上にある部分だけを比べる
/// (キーボードに出した訳文や並べた画像が替わっただけの画面を、変わった画面として残し続けないため)
nonisolated func isScreenChangedLargely(previousGrid: [UInt8], previousKeyboardTopEdge: CGFloat?, grid: [UInt8], keyboardTopEdge: CGFloat?) -> Bool {
    screenChangeRatio(
        previousGrid: previousGrid,
        grid: grid,
        // ?? 1: キーボードが映っていない画面は、下の端まで比べる
        comparedHeightRatio: min(previousKeyboardTopEdge ?? 1, keyboardTopEdge ?? 1)
    ) >= screenLargeChangeRatio
}

/// キーボードに並べる小さい画像を image から作って返す。keyboardTopEdge は Poppo のキーボードの板の上の端 (画面の高さを 1 とした位置。映っていない時は nil) で、
/// 映っている時はキーボードより上だけを切り出す (並べた画像の中に、キーボードとその中の画像が入れ子で映らないようにする)。
/// 幅を keyboardScreenThumbnailWidth にそろえ、縦横比は保つ。作れない時は nil
nonisolated func makeKeyboardScreenThumbnail(image: CGImage, keyboardTopEdge: CGFloat?) -> CGImage? {
    // ?? image: キーボードが映っていない時と、切り出せなかった時は、画面の全体を縮める
    let croppedImage =
        keyboardTopEdge.flatMap {
            image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: max(1, Int($0 * CGFloat(image.height)))))
        } ?? image
    guard croppedImage.width > 0,
        let context = CGContext(
            data: nil,
            width: keyboardScreenThumbnailWidth,
            height: max(1, croppedImage.height * keyboardScreenThumbnailWidth / croppedImage.width),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
    else {
        return nil
    }
    // 縮めた時に文字の行がぎざぎざにならないようにする
    context.interpolationQuality = .high
    context.draw(croppedImage, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
    return context.makeImage()
}

/// 残す画面 (image。番号と時刻は keyboardScreen) を、元の大きさの画面として captureScreensDirectoryURL に、小さい画像 (thumbnail) として
/// keyboardScreensDirectoryURL に書き、keyboardScreensDirectoryURL の一覧 (screens。古い順) の末尾に足して保存し、足した後の一覧を返す。
/// 残す数の上限 (keyboardScreenCountLimit) を超えた古い画面と、keyboardScreen の時刻から見て残す秒数の上限 (keyboardScreenLifetime) を過ぎた画面は、
/// 一覧から外して 2 つの場所の画像も消す。どのファイルも端末のバックアップから外す。
/// 画像を先に書いてから一覧を書く (キーボードが、画像の無い画面を一覧で見ないようにするため)。書けない時はエラーを投げる
nonisolated func saveKeyboardScreen(
    keyboardScreen: KeyboardScreen,
    image: CGImage,
    thumbnail: CGImage,
    screens: [KeyboardScreen],
    keyboardScreensDirectoryURL: URL,
    captureScreensDirectoryURL: URL
) throws -> [KeyboardScreen] {
    for directoryURL in [keyboardScreensDirectoryURL, captureScreensDirectoryURL] {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        // ディレクトリごとバックアップから外す (画面の画像を端末の外へ出さないため。prepareReadingHistoryDirectory と同じ)
        try (directoryURL as NSURL).setResourceValue(true, forKey: .isExcludedFromBackupKey)
    }
    try writeScreenImageFile(image: image, fileURL: keyboardScreenImageFileURL(directoryURL: captureScreensDirectoryURL, number: keyboardScreen.number))
    try writeScreenImageFile(image: thumbnail, fileURL: keyboardScreenImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: keyboardScreen.number))
    let keptScreens = Array(
        (keyboardScreensWithinLifetime(screens: screens, now: keyboardScreen.capturedAt) + [keyboardScreen]).suffix(keyboardScreenCountLimit)
    )
    try saveReadingHistoryFile(value: keptScreens, fileURL: keyboardScreensListFileURL(directoryURL: keyboardScreensDirectoryURL))
    for removedScreen in screens where !keptScreens.contains(removedScreen) {
        for directoryURL in [keyboardScreensDirectoryURL, captureScreensDirectoryURL] {
            // 消せなかった画像は、取り込みが止まった時にディレクトリごと消す (一覧からは外れていて、キーボードには並ばない)
            try? FileManager.default.removeItem(at: keyboardScreenImageFileURL(directoryURL: directoryURL, number: removedScreen.number))
        }
    }
    return keptScreens
}

/// 残した画面 (キーボードと共有する場所の小さい画像と一覧、本体アプリの中の元の大きさの画面) を、ディレクトリごと消す。
/// 無い時は何もしない。消せない時はエラーを投げる (消せた方は消えたままにする)
nonisolated func deleteKeyboardScreens(keyboardScreensDirectoryURL: URL, captureScreensDirectoryURL: URL) throws {
    var deletionError: Error?
    for directoryURL in [keyboardScreensDirectoryURL, captureScreensDirectoryURL] where FileManager.default.fileExists(atPath: directoryURL.path) {
        do {
            try FileManager.default.removeItem(at: directoryURL)
        } catch {
            deletionError = error
        }
    }
    if let deletionError {
        throw deletionError
    }
}

/// captureScreensDirectoryURL に置いた、番号 number の元の大きさの画面を読み込む。ファイルが無い・画像にできない時は nil
nonisolated func loadCaptureScreenImage(captureScreensDirectoryURL: URL, number: UInt32) -> CGImage? {
    CGImageSourceCreateWithURL(keyboardScreenImageFileURL(directoryURL: captureScreensDirectoryURL, number: number) as CFURL, nil)
        .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
}

/// 複数の画面から抜き出した発言 (screenMessages。画面ごとの発言を、画面の古い順に渡す) を、重なった発言 (スクロールで 2 枚に映った同じ発言) を
/// 1 つにまとめて、会話の順に並べて返す。前の画面までをまとめた並びに、次の画面の発言を次のように足す。
/// - 片方がもう片方の続きの一部としてそのまま含まれる時 (キーボードが出て上へずれただけの画面等) は、長い方を使う
/// - 前の並びの末尾と次の画面の先頭が重なる時 (下へ送った・新しい発言が増えた) は、重なりを 1 つにして後ろへ足す
/// - 次の画面の末尾と前の並びの先頭が重なる時 (上へさかのぼった) は、重なりを 1 つにして前へ足す
/// - 重なりが無い時は、画面の古い順のまま後ろへ足す
/// 同じ発言かは、読み取った時点の比べ方と同じく、文を comparableClueText で比べる (同じ発言でも、映像ごとに空白や記号の読み方が変わるため)。
/// 重なった発言は、名前を読めた方を残す
nonisolated func mergedScreenMessages(screenMessages: [[ExtractedMessage]]) -> [ExtractedMessage] {
    screenMessages.reduce([]) { mergedMessages(olderMessages: $0, newerMessages: $1) }
}

/// 前の画面までをまとめた発言 (olderMessages) に、次の画面の発言 (newerMessages) を足した並びを返す (足し方は mergedScreenMessages(screenMessages:))
private nonisolated func mergedMessages(olderMessages: [ExtractedMessage], newerMessages: [ExtractedMessage]) -> [ExtractedMessage] {
    let olderTexts = olderMessages.map { comparableClueText(text: $0.text) }
    let newerTexts = newerMessages.map { comparableClueText(text: $0.text) }
    if let offset = containedOffset(texts: newerTexts, containingTexts: olderTexts) {
        return olderMessages.enumerated().map { index, message in
            index >= offset && index < offset + newerMessages.count ? messageWithSpeakerName(message: message, sameMessage: newerMessages[index - offset]) : message
        }
    }
    if let offset = containedOffset(texts: olderTexts, containingTexts: newerTexts) {
        return newerMessages.enumerated().map { index, message in
            index >= offset && index < offset + olderMessages.count ? messageWithSpeakerName(message: olderMessages[index - offset], sameMessage: message) : message
        }
    }
    let overlapAfterOlder = overlapCount(leadingTexts: olderTexts, trailingTexts: newerTexts)
    let overlapBeforeOlder = overlapCount(leadingTexts: newerTexts, trailingTexts: olderTexts)
    // 重なりの数が同じ時は、後ろへ足す (新しい発言は下に増えるため、後に残した画面は続きである方が多い)
    if overlapBeforeOlder > overlapAfterOlder {
        return newerMessages.dropLast(overlapBeforeOlder)
            + zip(newerMessages.suffix(overlapBeforeOlder), olderMessages.prefix(overlapBeforeOlder)).map {
                messageWithSpeakerName(message: $1, sameMessage: $0)
            }
            + olderMessages.dropFirst(overlapBeforeOlder)
    }
    return olderMessages.dropLast(overlapAfterOlder)
        + zip(olderMessages.suffix(overlapAfterOlder), newerMessages.prefix(overlapAfterOlder)).map {
            messageWithSpeakerName(message: $0, sameMessage: $1)
        }
        + newerMessages.dropFirst(overlapAfterOlder)
}

/// texts が containingTexts の中に、続きの一部としてそのまま含まれる時に、その始まりの位置を返す。含まれない時と、texts が空の時は nil
private nonisolated func containedOffset(texts: [String], containingTexts: [String]) -> Int? {
    guard !texts.isEmpty, texts.count <= containingTexts.count else {
        return nil
    }
    return (0...(containingTexts.count - texts.count)).first { Array(containingTexts[$0..<($0 + texts.count)]) == texts }
}

/// leadingTexts の末尾と trailingTexts の先頭が重なる数 (同じ並びが続く最も長い数) を返す。重ならない時は 0
private nonisolated func overlapCount(leadingTexts: [String], trailingTexts: [String]) -> Int {
    // ?? 0: 1 つも重ならない時
    (1...max(1, min(leadingTexts.count, trailingTexts.count))).reversed().first {
        $0 <= min(leadingTexts.count, trailingTexts.count) && Array(leadingTexts.suffix($0)) == Array(trailingTexts.prefix($0))
    } ?? 0
}

/// 2 枚の画面に映った同じ発言 (message と sameMessage) から、名前を読めた方の名前を持つ発言を返す。文と、利用者の発言かは message のものを使う
private nonisolated func messageWithSpeakerName(message: ExtractedMessage, sameMessage: ExtractedMessage) -> ExtractedMessage {
    ExtractedMessage(text: message.text, isFromUser: message.isFromUser, speakerName: message.speakerName ?? sameMessage.speakerName)
}
