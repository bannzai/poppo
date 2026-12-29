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
/// 12: この値と screenLargeChangeRatio の組で、描いたチャットの画面の変わり方を測り、残す変わり方と残さない変わり方が分かれることを確かめた
/// (測った割合は screenLargeChangeRatio のコメント)
nonisolated let screenLuminanceCellChangeThreshold = 12

/// 変わった升の割合がこの値以上の時に、画面が大きく変わったとみなす。
/// 0.08: 描いたチャットの画面で測った割合 (PoppoTests/KeyboardScreenTests.swift の drawnScreenChangeRatios。2026-12-29、手元の Mac の simulator。
/// キーボードの板の高さ 600pt) で、残す変わり方の最小 (発言 1 つぶん送った 0.123。ほかは、Poppo のキーボードが出た 0.140・別のチャットを開いた 0.141) と、
/// 残さない変わり方の最大 (Poppo のキーボードで書きかけの文を入れた 0.034。ほかは、Poppo のキーボードが出ている間に新しい発言が届いた 0.030 (キーボードに隠れて映らない)・
/// システムのキーボードで書きかけの文を打った 0.007・キーボードに返信案が出た 0・キーボードに残した画面が出た 0) の間にある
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
/// 120: キーボードの並びの画像 (高さ keyboardScreenThumbnailDisplayHeight の 56pt。幅は、画面の全体なら 26pt、キーボードより上だけなら、
/// 板の高さ keyboardPanelHeight の時に 50pt 前後。幅 402pt・高さ 874pt の画面での計算で、実測ではない) を、3 倍の画面で、画面の全体なら 1 画素ずつ、
/// キーボードより上だけなら 1 画素より少し粗く出す大きさ。文字は読めず、どの画面かを見分けられるだけの大きさにする。
nonisolated let keyboardScreenThumbnailWidth = 120

/// キーボードで拡大して見る画像の幅 (画素)。
/// 804: キーボードの幅 (iPhone 17 で 402pt) に 2 倍で出せる大きさ。チャットの本文 (17pt) が 34 画素になり、拡大した表示で文字を読める。
/// 取り込んだ画面の幅 (iPhone 17 で 1206 画素) のままにしないのは、キーボード拡張が画像を開く時のメモリと、共有の場所に置くファイルの大きさを抑えるため
/// (キーボード拡張で開いた時のメモリは測っていない)
nonisolated let keyboardScreenLargeImageWidth = 804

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

/// 残した画面の文字を読んだ後に、訳す範囲 (KeyboardScreenCropRange) にする縦の範囲 (画面の高さを 1 とした、上の端と下の端) を返す。
/// cutOffMessageEdges は、上の端・下の端で途切れた発言を切り落とす位置 (cutOffMessageEdges(lines:bottomEdge:) の値。切り落とさない側は nil)、
/// keyboardTopEdge は Poppo のキーボードの板の上の端 (映っていない時は nil。映っている時は、範囲の下の端をキーボードの上の端までにする:
/// キーボードの中の文字を発言として訳さない)。
/// 途切れた発言を切り落とすと残る高さが keyboardScreenCropRangeMinimumHeightRatio より小さくなる時は、発言を切り落とさない
nonisolated func keyboardScreenCropVerticalRange(cutOffMessageEdges: (top: CGFloat?, bottom: CGFloat?), keyboardTopEdge: CGFloat?) -> ClosedRange<CGFloat> {
    // ?? 0・?? 1: 切り落とす位置の無い側と、キーボードが映っていない画面は、画面の端まで
    let topEdge = cutOffMessageEdges.top ?? 0
    let bottomEdge = min(cutOffMessageEdges.bottom ?? 1, keyboardTopEdge ?? 1)
    return bottomEdge - topEdge >= keyboardScreenCropRangeMinimumHeightRatio ? topEdge...bottomEdge : 0...max(0, keyboardTopEdge ?? 1)
}

/// 途切れた発言を外した訳す範囲の高さの下限 (画面の高さを 1 とした値)。途切れた発言を外すと、訳す範囲がこれより低くなる時は、発言を外さない
// 0.25: 途切れた発言は上の端と下の端に 1 つずつなので、外した残りが画面の 4 分の 1 より低くなるのは、発言の見分けが外れている見込みが高い。
// その時は範囲を狭めず、利用者が線で選ぶのに任せる。見積もりで、実機では測っていない
nonisolated let keyboardScreenCropRangeMinimumHeightRatio: CGFloat = 0.25

/// キーボードに渡す画像 (並べる小さい画像と、拡大して見る画像) を image から作って返す。verticalRange は、画面から切り出す縦の範囲
/// (画面の高さを 1 とした、上の端と下の端。小さい画像も拡大して見る画像も、画面の上の端から Poppo のキーボードの上の端まで)。
/// 幅を width (画素。小さい画像は keyboardScreenThumbnailWidth、拡大して見る画像は keyboardScreenLargeImageWidth) にそろえ、縦横比は保つ。作れない時は nil
nonisolated func makeKeyboardScreenImage(image: CGImage, verticalRange: ClosedRange<CGFloat>, width: Int) -> CGImage? {
    // ?? image: 切り出せなかった時は、画面の全体を縮める
    let croppedImage =
        image.cropping(
            to: CGRect(
                x: 0,
                y: Int(verticalRange.lowerBound * CGFloat(image.height)),
                width: image.width,
                height: max(1, Int(verticalRange.upperBound * CGFloat(image.height)) - Int(verticalRange.lowerBound * CGFloat(image.height)))
            )) ?? image
    guard croppedImage.width > 0,
        let context = CGContext(
            data: nil,
            width: width,
            height: max(1, croppedImage.height * width / croppedImage.width),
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

/// 残す画面 (image。番号と時刻は keyboardScreen) を、元の大きさの画面として captureScreensDirectoryURL に、小さい画像 (thumbnail) と
/// 拡大して見る画像 (largeImage) として keyboardScreensDirectoryURL に書き、keyboardScreensDirectoryURL の一覧 (screens。古い順) の末尾に足して保存し、足した後の一覧を返す。
/// 残す数の上限 (keyboardScreenCountLimit) を超えた古い画面と、keyboardScreen の時刻から見て残す秒数の上限 (keyboardScreenLifetime) を過ぎた画面は、
/// 一覧から外して 2 つの場所のその画面のファイル (keyboardScreenFileURLs。キーボードに頼まれて作った、訳文を重ねた画像と作れなかった理由を含む) も消す。どのファイルも端末のバックアップから外す。
/// 訳す範囲 (cropRange) も、キーボードと共有する場所に書く。画像と範囲を先に書いてから一覧を書く (キーボードが、画像の無い画面を一覧で見ないようにするため)。画像・範囲・一覧のどれかを書けない時は、
/// この画面のファイル (keyboardScreenFileURLs) を消してからエラーを投げる (一覧に無い画面の画像は、上限を超えた時に消す対象にならず、取り込みが止まるまで残るため)
nonisolated func saveKeyboardScreen(
    keyboardScreen: KeyboardScreen,
    image: CGImage,
    thumbnail: CGImage,
    largeImage: CGImage,
    cropRange: KeyboardScreenCropRange,
    screens: [KeyboardScreen],
    keyboardScreensDirectoryURL: URL,
    captureScreensDirectoryURL: URL
) throws -> [KeyboardScreen] {
    for directoryURL in [keyboardScreensDirectoryURL, captureScreensDirectoryURL] {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        // ディレクトリごとバックアップから外す (画面の画像を端末の外へ出さないため。この値で外れる範囲と Apple の文書の出典は prepareReadingHistoryDirectory)
        try (directoryURL as NSURL).setResourceValue(true, forKey: .isExcludedFromBackupKey)
    }
    let keptScreens = Array(
        (keyboardScreensWithinLifetime(screens: screens, now: keyboardScreen.capturedAt) + [keyboardScreen]).suffix(keyboardScreenCountLimit)
    )
    do {
        try writeScreenImageFile(image: image, fileURL: keyboardScreenImageFileURL(directoryURL: captureScreensDirectoryURL, number: keyboardScreen.number))
        try writeScreenImageFile(
            image: thumbnail, fileURL: keyboardScreenImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: keyboardScreen.number))
        try writeScreenImageFile(
            image: largeImage, fileURL: keyboardScreenLargeImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: keyboardScreen.number))
        try saveReadingHistoryFile(
            value: cropRange, fileURL: keyboardScreenCropRangeFileURL(directoryURL: keyboardScreensDirectoryURL, number: keyboardScreen.number))
        try saveReadingHistoryFile(value: keptScreens, fileURL: keyboardScreensListFileURL(directoryURL: keyboardScreensDirectoryURL))
    } catch {
        for fileURL in keyboardScreenFileURLs(
            number: keyboardScreen.number, keyboardScreensDirectoryURL: keyboardScreensDirectoryURL, captureScreensDirectoryURL: captureScreensDirectoryURL)
        {
            // 消せなかった画像は、取り込みが止まった時にディレクトリごと消す (一覧に無く、キーボードには並ばない)
            try? FileManager.default.removeItem(at: fileURL)
        }
        throw error
    }
    for removedScreen in screens where !keptScreens.contains(removedScreen) {
        for fileURL in keyboardScreenFileURLs(
            number: removedScreen.number, keyboardScreensDirectoryURL: keyboardScreensDirectoryURL, captureScreensDirectoryURL: captureScreensDirectoryURL)
        {
            // 消せなかった画像は、取り込みが止まった時にディレクトリごと消す (一覧からは外れていて、キーボードには並ばない)
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
    return keptScreens
}

/// 番号 number の残した画面のファイル (キーボードと共有する場所の小さい画像・拡大して見る画像・訳文を重ねた画像・訳文を重ねた画像を作れなかった理由・訳す範囲、
/// 本体アプリの中の元の大きさの画面) を返す。訳文を重ねた画像と作れなかった理由は、キーボードに頼まれた時にだけ作るため、無いことがある
private nonisolated func keyboardScreenFileURLs(number: UInt32, keyboardScreensDirectoryURL: URL, captureScreensDirectoryURL: URL) -> [URL] {
    [
        keyboardScreenImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: number),
        keyboardScreenLargeImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: number),
        keyboardScreenImageFileURL(directoryURL: captureScreensDirectoryURL, number: number),
        keyboardScreenTranslatedImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: number),
        keyboardScreenTranslationFailureFileURL(directoryURL: keyboardScreensDirectoryURL, number: number),
        keyboardScreenCropRangeFileURL(directoryURL: keyboardScreensDirectoryURL, number: number),
    ]
}

/// 残した画面 (キーボードと共有する場所の小さい画像・拡大して見る画像・訳文を重ねた画像・訳文を重ねた画像を作れなかった理由・訳す範囲・一覧、本体アプリの中の元の大きさの画面) を、ディレクトリごと消す。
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
/// 1 つにまとめて、会話の順に並べて返す。前の画面までをまとめた並びに、次の画面の発言を、2 つの並びが最もよく重なる位置
/// (mergedMessagesOffset(olderMessages:newerMessages:)) で重ねて足す。重なる位置が無い時は、画面の古い順のまま後ろへ足す。
/// 重ねた位置の 2 つの発言が同じ発言の時 (文が同じか、片方が並びの端にあって、もう片方の文の始まりか終わりだけが映ったもの) は、文の長い方を残す
/// (画面の端で途中から映った発言より、全体が映った発言を残すため。名前は読めた方を残す)。
/// 同じ発言でなく、文を 1 文字読み違えたとみなせる時 (isMisreadScreenMessage) は、前の画面の発言を残す
/// (同じ画面を読み直すたびに読み違いが出たり消えたりしても、前に出した文が入れ替わらないため。どちらが正しく読めた文かは、入力から決められない)。
/// ほかの同じ発言でない時 (2 文字以上の読み違いか、後の画面で発言が替わった) は、後の画面の発言を残す。ただし、名前が 1 文字だけ違う 2 つの発言 (isMisreadSpeakerName) が
/// 同じ発言でない時と、自分の発言か相手の発言かが違う時は、どちらも残す (前の画面の発言、後の画面の発言の順。名前が 1 文字だけ違う別の人の発言と、
/// 同じ位置に重なった自分の発言と相手の発言を、後の画面の発言で置き換えて消さないため)
nonisolated func mergedScreenMessages(screenMessages: [[ExtractedMessage]]) -> [ExtractedMessage] {
    screenMessages.reduce([]) { mergedMessages(olderMessages: $0, newerMessages: $1) }
}

/// 前の画面までをまとめた発言 (olderMessages) に、次の画面の発言 (newerMessages) を足した並びを返す (足し方は mergedScreenMessages(screenMessages:))
private nonisolated func mergedMessages(olderMessages: [ExtractedMessage], newerMessages: [ExtractedMessage]) -> [ExtractedMessage] {
    guard let offset = mergedMessagesOffset(olderMessages: olderMessages, newerMessages: newerMessages) else {
        return olderMessages + newerMessages
    }
    return (min(0, offset)..<max(olderMessages.count, newerMessages.count + offset)).flatMap { index -> [ExtractedMessage] in
        switch (olderMessages.indices.contains(index), newerMessages.indices.contains(index - offset)) {
        case (true, true):
            // fragmentMinimumLength 1: 重ねる位置がほかの発言で決まった後なので、端の短い切れ端 (「meet?」など) も、全体が映った発言の一部として扱う
            guard
                !isSameScreenMessage(
                    olderMessages: olderMessages, olderIndex: index, newerMessages: newerMessages, newerIndex: index - offset, fragmentMinimumLength: 1
                )
            else {
                return [longerMessage(message: olderMessages[index], sameMessage: newerMessages[index - offset])]
            }
            guard !isMisreadScreenMessage(olderMessage: olderMessages[index], newerMessage: newerMessages[index - offset]) else {
                return [olderMessages[index]]
            }
            return olderMessages[index].isFromUser != newerMessages[index - offset].isFromUser
                || isMisreadSpeakerName(speakerName: olderMessages[index].speakerName, otherSpeakerName: newerMessages[index - offset].speakerName)
                ? [olderMessages[index], newerMessages[index - offset]]
                : [newerMessages[index - offset]]
        case (true, false):
            return [olderMessages[index]]
        case (false, true):
            return [newerMessages[index - offset]]
        case (false, false):
            return []
        }
    }
}

/// 次の画面の発言 (newerMessages) の先頭を、前の画面までをまとめた発言 (olderMessages) の何番目に重ねるかを返す
/// (負の値は、次の画面が前の並びより前から始まる = 上へさかのぼった画面)。重ねた範囲で、同じ発言
/// (isSameScreenMessage。端の発言の一部とみなすのは screenMessageFragmentMinimumLength 以上の文字数だけ) が最も多い位置を選ぶ。
/// 同じ発言が 1 つも無い位置と、重ねた範囲の半分より少ない位置は選ばない。同じ発言が 1 つだけの位置は、重ねた範囲がその 1 つだけの時にしか選ばない
/// (重なっていない 2 枚の画面を、たまたま同じ短い発言が 1 つあるだけの位置で重ねると、同じ位置の違う発言が後の画面の発言で置き換わって消えるため。
/// 同じ発言が 2 つ以上ある位置は、ちょうど半分でも選ぶ: 読み違いで文が違って見える発言が重なりの半分を占める画面を、重ねずに同じ発言を 2 回並べないため)。
/// 両方の名前を読めていて名前が違う発言どうし (isDifferentSpeakerName) が重なる位置も選ばない (ほかの発言が同じでも、別の人の発言を後の画面の発言で置き換えないため)。
/// 名前が 1 文字だけ違う発言どうし (isMisreadSpeakerName) は、同じ発言の数に数えない: 重ねる位置は、名前が同じか読めていない発言だけで決める
/// (名前が 1 文字だけ違う別の人が同じ文を送った時に、その 2 つの発言だけを根拠に重ねて、片方を消さないため)。
/// そのうち文が同じもの (isSameScreenMessage) は、重ねた範囲の数にも数えない (名前を読み違えた人の発言が重なりの半分より多い時にも、残りの発言で重ねる位置を選ぶため)。
/// 文が違うものは、重ねた範囲の数に数える (重なっていない 2 枚の画面を、たまたま同じ短い発言 1 つだけで重ねないため)。
/// 文を 1 文字読み違えたとみなせる発言どうし (isMisreadScreenMessage) は、重ねた範囲に、文が同じで messageTextMisreadMinimumLength 文字以上の発言
/// (名前が 1 文字だけ違うものと、画面の端で途中まで映った断片として同じとみなしたものを除く。「OK」「よろしくお願いします」のような、別の場面でも繰り返す短い発言は根拠にしない) が 1 つでもある位置でだけ、
/// 同じ発言の数に数える (2 枚に重なる発言が 2 つだけで、1 つを 1 文字読み違えた時に重ねるため。読み違いとみなせる発言だけの位置は選ばない:
/// 1 文字だけ言い直した別の発言が 2 枚の境目に並んだ時に、重ねて片方を消さないため)。重ねた後は、読み違えた発言は前の画面の発言を残す。
/// 同じ発言の数が同じ位置が複数ある時は、後ろの位置を選ぶ (新しい発言は下に増えるため、後に残した画面は続きである方が多い)。
/// 選べる位置が無い時 (重なりが無い時と、どちらかが空の時) は nil
private nonisolated func mergedMessagesOffset(olderMessages: [ExtractedMessage], newerMessages: [ExtractedMessage]) -> Int? {
    guard !olderMessages.isEmpty, !newerMessages.isEmpty else {
        return nil
    }
    return ((1 - newerMessages.count)...(olderMessages.count - 1))
        .filter { (offset: Int) -> Bool in
            !overlappedIndices(olderMessages: olderMessages, newerMessages: newerMessages, offset: offset).contains {
                isDifferentSpeakerName(speakerName: olderMessages[$0].speakerName, otherSpeakerName: newerMessages[$0 - offset].speakerName)
            }
        }
        .map { (offset: Int) -> MergedMessagesOverlap in
            mergedMessagesOverlap(olderMessages: olderMessages, newerMessages: newerMessages, offset: offset)
        }
        .filter { (overlap: MergedMessagesOverlap) -> Bool in
            overlap.sameCount * 2 >= overlap.comparedCount && (overlap.sameCount > 1 || overlap.comparedCount == 1)
        }
        .max { (overlap: MergedMessagesOverlap, otherOverlap: MergedMessagesOverlap) -> Bool in
            (overlap.sameCount, overlap.offset) < (otherOverlap.sameCount, otherOverlap.offset)
        }?
        .offset
}

/// 次の画面の発言を、前の画面までをまとめた発言の offset 番目に重ねた時の、重なりの根拠の数
private nonisolated struct MergedMessagesOverlap {
    /// 次の画面の発言の先頭を重ねる、前の画面までをまとめた発言の位置 (負の値は、前の並びより前から始まる)
    let offset: Int
    /// 重ねた範囲のうち、同じ発言 (isSameScreenMessage) の数。名前が 1 文字だけ違う発言どうし (isMisreadSpeakerName) は数えない。
    /// その数が 1 以上の時は、文を 1 文字読み違えたとみなせる発言どうし (isMisreadScreenMessage) の数も足す
    let sameCount: Int
    /// 重ねた範囲の発言の数。名前が 1 文字だけ違い文が同じ発言どうしは数えない
    let comparedCount: Int
}

/// 次の画面の発言を offset 番目に重ねた時に、2 つの並びが重なる範囲 (前の画面までをまとめた発言の位置)
private nonisolated func overlappedIndices(olderMessages: [ExtractedMessage], newerMessages: [ExtractedMessage], offset: Int) -> Range<Int> {
    max(0, offset)..<min(olderMessages.count, newerMessages.count + offset)
}

/// 次の画面の発言を offset 番目に重ねた時の、重なりの根拠の数を返す (数え方は mergedMessagesOffset の説明のとおり)
private nonisolated func mergedMessagesOverlap(olderMessages: [ExtractedMessage], newerMessages: [ExtractedMessage], offset: Int) -> MergedMessagesOverlap {
    let sameIndices: [Int] = overlappedIndices(olderMessages: olderMessages, newerMessages: newerMessages, offset: offset).filter {
        isSameScreenMessage(
            olderMessages: olderMessages,
            olderIndex: $0,
            newerMessages: newerMessages,
            newerIndex: $0 - offset,
            fragmentMinimumLength: screenMessageFragmentMinimumLength
        )
    }
    let misreadNameSameCount: Int = sameIndices.count {
        isMisreadSpeakerName(speakerName: olderMessages[$0].speakerName, otherSpeakerName: newerMessages[$0 - offset].speakerName)
    }
    return MergedMessagesOverlap(
        offset: offset,
        sameCount: sameIndices.count - misreadNameSameCount
            + (sameIndices.contains {
                !isMisreadSpeakerName(speakerName: olderMessages[$0].speakerName, otherSpeakerName: newerMessages[$0 - offset].speakerName)
                    && comparableClueText(text: olderMessages[$0].text) == comparableClueText(text: newerMessages[$0 - offset].text)
                    && comparableLengthWithoutSharedFirstLine(text: olderMessages[$0].text, otherText: newerMessages[$0 - offset].text)
                        >= messageTextMisreadMinimumLength
            }
                ? overlappedIndices(olderMessages: olderMessages, newerMessages: newerMessages, offset: offset).count {
                    isMisreadScreenMessage(olderMessage: olderMessages[$0], newerMessage: newerMessages[$0 - offset])
                } : 0),
        comparedCount: overlappedIndices(olderMessages: olderMessages, newerMessages: newerMessages, offset: offset).count - misreadNameSameCount
    )
}

/// 重ねる位置を選ぶ時に、画面の端 (並びの最初か最後) の発言を、途中から映った発言として、もう片方の発言の一部とみなせる最も短い文字数 (comparableClueText の文字数)。
// 6: 実測ではなく見積もり。「ok」「yes」「了解」のような短い発言は、別の発言の終わりや始まりとたまたま同じになりやすいため一部とみなさず、
// 1 行ぶん (英語で 2 語、日本語で 1 文節より長い) が映った発言だけを一部とみなす
private nonisolated let screenMessageFragmentMinimumLength = 6

/// 前の画面までをまとめた発言の olderIndex 番目と、次の画面の発言の newerIndex 番目が、同じ発言かを返す。
/// 自分の発言か相手の発言かが違う時と、両方の名前を読めていて別の人の名前の時 (isDifferentSpeakerName。グループで別の相手が同じ文を送った時) は、
/// 同じ発言ではない。文 (comparableClueText にして比べる。文字と数字が残らない絵文字だけの発言は、元の文で比べる) が
/// 同じ時は同じ発言。文が違っても、片方が並びの端 (最初か最後。画面の端で発言の一部だけが映りうる) の発言で、
/// もう片方の文の始まりか終わりと同じ、fragmentMinimumLength 以上の文字数の文の時は、同じ発言とする。
/// 名前が 1 文字だけ違う 2 つの発言 (isMisreadSpeakerName) は、どちらの文もその発言の名前で始まる時 (startsWithSpeakerName(message:)) に、
/// 文の始まりの名前を除いて比べる (名前の行が文に入る形の画面では、名前の読み違いが文の違いにもなるため。片方だけが名前で始まる時は除かない:
/// 名前が文に入らない形の画面で、文がたまたま名前の字で始まる発言 (「Will」の「Will do」) の、片方の文だけを削らないため)
private nonisolated func isSameScreenMessage(
    olderMessages: [ExtractedMessage], olderIndex: Int, newerMessages: [ExtractedMessage], newerIndex: Int, fragmentMinimumLength: Int
) -> Bool {
    guard olderMessages[olderIndex].isFromUser == newerMessages[newerIndex].isFromUser,
        !isDifferentSpeakerName(speakerName: olderMessages[olderIndex].speakerName, otherSpeakerName: newerMessages[newerIndex].speakerName)
    else {
        return false
    }
    let removesSpeakerName =
        isMisreadSpeakerName(speakerName: olderMessages[olderIndex].speakerName, otherSpeakerName: newerMessages[newerIndex].speakerName)
        && startsWithSpeakerName(message: olderMessages[olderIndex]) && startsWithSpeakerName(message: newerMessages[newerIndex])
    let olderText = comparableMessageText(message: olderMessages[olderIndex], removesSpeakerName: removesSpeakerName)
    let newerText = comparableMessageText(message: newerMessages[newerIndex], removesSpeakerName: removesSpeakerName)
    guard olderText != newerText else {
        return !olderText.isEmpty || olderMessages[olderIndex].text == newerMessages[newerIndex].text
    }
    return (olderIndex == 0 || olderIndex == olderMessages.count - 1) && olderText.count >= fragmentMinimumLength
        && (newerText.hasPrefix(olderText) || newerText.hasSuffix(olderText))
        || (newerIndex == 0 || newerIndex == newerMessages.count - 1) && newerText.count >= fragmentMinimumLength
            && (olderText.hasPrefix(newerText) || olderText.hasSuffix(newerText))
}

/// 前の画面までをまとめた発言の olderIndex 番目と、次の画面の発言の newerIndex 番目が、同じ発言の文を 1 文字読み違えたものとみなせるかを返す
/// (重ねる位置を選ぶ時の数え方は mergedMessagesOffset、重ねた後の残し方は mergedScreenMessages の説明のとおり)。自分の発言か相手の発言かが同じで、
/// 名前が同じか片方を読めていなくて、文の文字数 (comparableLengthWithoutSharedFirstLine) が messageTextMisreadMinimumLength 以上で、
/// 文 (comparableClueText) が isMisreadMessageText の違い方の時に true
private nonisolated func isMisreadScreenMessage(olderMessage: ExtractedMessage, newerMessage: ExtractedMessage) -> Bool {
    olderMessage.isFromUser == newerMessage.isFromUser
        && !isDifferentSpeakerName(speakerName: olderMessage.speakerName, otherSpeakerName: newerMessage.speakerName)
        && !isMisreadSpeakerName(speakerName: olderMessage.speakerName, otherSpeakerName: newerMessage.speakerName)
        && comparableLengthWithoutSharedFirstLine(text: olderMessage.text, otherText: newerMessage.text) >= messageTextMisreadMinimumLength
        && isMisreadMessageText(text: comparableClueText(text: olderMessage.text), otherText: comparableClueText(text: newerMessage.text))
}

/// 発言の文 (text) の、比べる形 (comparableClueText) の文字数を返す。もう片方の発言の文 (otherText) と 1 行目が同じで、どちらも 2 行以上ある時は、1 行目を除いて数える
/// (名前と時刻の行が文の 1 行目に入る形の画面で、その行の文字数で短い発言を長い発言として扱わないため。名前と時刻の行かは見分けず、同じ 1 行目を除く)
private nonisolated func comparableLengthWithoutSharedFirstLine(text: String, otherText: String) -> Int {
    let lines = text.split(separator: "\n")
    guard lines.count > 1, let otherFirstLine = otherText.split(separator: "\n").dropLast().first,
        comparableClueText(text: String(lines[0])) == comparableClueText(text: String(otherFirstLine))
    else {
        return comparableClueText(text: text).count
    }
    return comparableClueText(text: text).count - comparableClueText(text: String(lines[0])).count
}

/// 2 つの発言の文 (text と otherText。comparableClueText にしたもの) が、同じ発言の読み違いとみなす違い方かを返す。
/// 同じ文字数で、1 文字だけが別の字で (differsByAtMostOneCharacter)、文の中の数字の並びが同じ時に true
/// (数字が違う 2 つの文は、「3 時」を「4 時」に言い直した発言のように、読み違いより別の発言である方が多いと見た。実測ではなく見積もり)。同じ文の時は false
private nonisolated func isMisreadMessageText(text: String, otherText: String) -> Bool {
    text != otherText && text.count == otherText.count
        && decimalNumberScalarValues(text: text) == decimalNumberScalarValues(text: otherText)
        && differsByAtMostOneCharacter(text: text, otherText: otherText)
}

/// 1 文字だけ違う 2 つの発言の文を、同じ発言の読み違いとみなす、文の最も短い文字数 (comparableLengthWithoutSharedFirstLine の文字数)。
// 20: 実測ではなく見積もり。短い文は、1 文字違いの別の発言 (「I can」と「I can't」に近い「Go now」と「Go not」) がありうるため、
// 違う字が文の 20 分の 1 以下の時だけを読み違いとみなす。20 文字以上でも 1 文字違いの別の発言はある (「月曜日」を「火曜日」に言い直した発言) ため、
// 読み違いとみなした発言は、文が同じでこの文字数以上の発言がほかにある位置でだけ、重ねる根拠に数える (mergedMessagesOffset)。読み違いとみなさないと、2 枚の画面に重なる発言が 2 つだけの時に、
// 1 つを 1 文字読み違えただけで重ねる位置が選ばれず、重なる発言が 2 回並ぶ (キーボードを高くすると、キーボードの上に映る発言が減り、重なる発言が少なくなる)。
// 読み違いの実測は 53 文字の文の 1 文字 (手元の Mac の simulator で、描いた画面の「crowded」を、キーボードを出した後の 1 枚で「crowdea」と読んだ)
private nonisolated let messageTextMisreadMinimumLength = 20

/// 発言 (message) の文を、比べる形 (comparableClueText) にして返す。removesSpeakerName が true で、文が発言した人の名前 (speakerName) で始まる時
/// (startsWithSpeakerName(message:)) は、名前を除いた残りを返す
private nonisolated func comparableMessageText(message: ExtractedMessage, removesSpeakerName: Bool) -> String {
    guard removesSpeakerName, let speakerName = message.speakerName, startsWithSpeakerName(message: message) else {
        return comparableClueText(text: message.text)
    }
    return String(comparableClueText(text: message.text).dropFirst(comparableClueText(text: speakerName).count))
}

/// 発言 (message) の文が、発言した人の名前 (speakerName) で始まるかを返す (comparableClueText にして比べる。名前の行が文に入る形の画面の発言が当たる)。
/// 名前を読めていない時 (nil) は false
private nonisolated func startsWithSpeakerName(message: ExtractedMessage) -> Bool {
    message.speakerName.map { comparableClueText(text: message.text).hasPrefix(comparableClueText(text: $0)) } ?? false
}

/// 2 つの発言の名前 (speakerName と otherSpeakerName) が、別の人の名前かを返す。comparableClueText にして比べる (Vision が名前の間の空白を落とすことがあるため)。
/// 片方でも名前を読めていない時 (nil・比べる文字が残らない名前) は、別の人とは決めずに false を返す (スクロールで名前の行だけが画面の外に出ることがあるため)。
/// 同じ人の名前の読み違いとみなす名前 (isMisreadSpeakerName) も false を返す
/// (同じ画面を少し送っただけで、Vision が名前の 1 文字を別の字に読むことがある。別の人とすると、2 枚の画面を重ねられず、同じ発言が 2 回並ぶ)
private nonisolated func isDifferentSpeakerName(speakerName: String?, otherSpeakerName: String?) -> Bool {
    guard let speakerName, let otherSpeakerName else {
        return false
    }
    let comparableNames = [speakerName, otherSpeakerName].map { comparableClueText(text: $0) }
    return !comparableNames.contains("") && comparableNames[0] != comparableNames[1]
        && !isMisreadSpeakerName(speakerName: speakerName, otherSpeakerName: otherSpeakerName)
}

/// 2 つの発言の名前 (speakerName と otherSpeakerName) が、同じ人の名前の読み違いとみなす違い方かを返す (comparableClueText にして比べる)。
/// どちらも speakerNameMisreadMinimumLength 以上の文字数で、1 文字だけ違う (differsByAtMostOneCharacter) 時に true。
/// 同じ名前の時と、片方でも名前を読めていない時 (nil) は false。数字が別の数字に替わった時と、数字が 1 つ増えた・減った時
/// (名前の中の数字の並びが違い、数字の個数が同じか名前の長さが違う時。「一」のような漢数字は数字に含めない) も false
/// (「Guest 1」と「Guest 2」、「Guest 1」と「Guest 12」のように番号で分けた名前は、読み違いより別の人である方が多いと見た。実測ではなく見積もり)。
/// 字と数字が入れ替わった時 (「Olivia」と「0livia」。数字の個数が違い、名前の長さは同じ) は true (字を形の似た数字に読む読み違いとみなす)
private nonisolated func isMisreadSpeakerName(speakerName: String?, otherSpeakerName: String?) -> Bool {
    guard let speakerName, let otherSpeakerName else {
        return false
    }
    let comparableNames = [speakerName, otherSpeakerName].map { comparableClueText(text: $0) }
    let numberScalars = comparableNames.map { decimalNumberScalarValues(text: $0) }
    return comparableNames[0] != comparableNames[1] && comparableNames.allSatisfy { $0.count >= speakerNameMisreadMinimumLength }
        && (numberScalars[0] == numberScalars[1]
            || numberScalars[0].count != numberScalars[1].count && comparableNames[0].count == comparableNames[1].count)
        && differsByAtMostOneCharacter(text: comparableNames[0], otherText: comparableNames[1])
}

/// 1 文字だけ違う 2 つの名前を、同じ人の名前の読み違いとみなす、名前の最も短い文字数 (comparableClueText の文字数)。
// 3: 実測ではなく見積もり。2 文字以下の名前は、1 文字違うと名前の半分以上が違い (「李」と「王」、「田中」と「山中」)、読み違いより別の人である方が多いと見て、
// 違う字が名前の 3 分の 1 以下の時だけを読み違いとみなす。3 文字以上でも 1 文字違いの別の人はいる (「Mika」と「Mila」、「Alexandra」と「Alexandre」) ため、
// 読み違いとみなした発言どうしは、重ねる位置を選ぶ根拠にせず (mergedMessagesOffset)、文が違う時はどちらも残す (mergedMessages)。
// 名前が 1 文字だけ違う別の人が同じ文を送り、ほかの発言で決まった位置で重なった時だけは、1 つにまとまる (同じ人の名前の読み違いと、入力から見分けられない)。
// 短い名前を読み違いとみなさないと、名前を 1 つ読み違えただけで重ねる位置が選ばれず、2 枚の画面に重なる発言の全部が 2 回並ぶ。
// 読み違いの実測は 15 文字の名前の 1 文字 (Devin の simulator で、描いた画面の「Tobias Lindqvist」を、画面を送った後に「Tobias Lindavist」と読んだ)
private nonisolated let speakerNameMisreadMinimumLength = 3

/// 文字の並び (text) の中の数字 (「一」のような漢数字は含めない) を、並びの順に返す (2 つの文・名前の数字の並びが同じかを比べるため)
private nonisolated func decimalNumberScalarValues(text: String) -> [UInt32] {
    text.unicodeScalars.filter { $0.properties.generalCategory == .decimalNumber }.map(\.value)
}

/// 2 つの文字の並び (text と otherText) が、同じか、1 文字だけの違い (1 文字が別の字・1 文字多い・1 文字少ない) かを返す
private nonisolated func differsByAtMostOneCharacter(text: String, otherText: String) -> Bool {
    let characters = Array(text)
    let otherCharacters = Array(otherText)
    return abs(characters.count - otherCharacters.count) <= 1
        && zip(characters, otherCharacters).prefix { $0 == $1 }.count + zip(characters.reversed(), otherCharacters.reversed()).prefix { $0 == $1 }.count
            >= max(characters.count, otherCharacters.count) - 1
}

/// 同じ発言である 2 つの発言 (message と sameMessage) から、文の長い方を返す (長さが同じ時は message)。名前は、残す方が読めていなければもう片方のものを使う
private nonisolated func longerMessage(message: ExtractedMessage, sameMessage: ExtractedMessage) -> ExtractedMessage {
    guard sameMessage.text.count > message.text.count else {
        return ExtractedMessage(text: message.text, isFromUser: message.isFromUser, speakerName: message.speakerName ?? sameMessage.speakerName)
    }
    return longerMessage(message: sameMessage, sameMessage: message)
}
