import CoreGraphics
import NaturalLanguage
import UIKit

/// 読んだ文字の行を、訳文を重ねるかたまりにまとめる時に、次の行を同じかたまりに入れる行の間の空きの上限 (行の高さを 1 とした比)。
/// 0.7: 折り返した文の行の間 (行の高さの 0.2〜0.4 倍ほど) は入り、別の発言との間 (1 行分以上空く) は入らない見積もり (測っていない)
nonisolated let overlayTextBlockMaximumLineGapRatio: CGFloat = 0.7

/// 次の行を同じかたまりに入れる、行の左端のずれの上限 (画像の幅を 1 とした比)。
/// 0.02: 折り返した文は左端がそろい、読み取りの枠のぶれ (数画素) は入る。発言した人の名前と本文のように左端が違う行は分ける見積もり (測っていない)
nonisolated let overlayTextBlockMaximumLeftEdgeOffset: CGFloat = 0.02

/// 次の行を同じかたまりに入れる、行の高さの比 (次の行 ÷ 前の行) の上限 (次の行の方が高い時)。
/// 1.35: 同じ文字の大きさの行でも、行に含まれる文字で枠の高さが変わる (実機の Discord の画面を simulator の文字の読み取りに通した実測 (2026-12-31) で、
/// 折り返した文の続きの行が前の行の 1.18 倍まで高くなった)。発言した人の名前の行と、その下の本文の行 (同じ実測で 1.46 倍) は分ける
nonisolated let overlayTextBlockMaximumTallerLineHeightRatio: CGFloat = 1.35

/// 次の行を同じかたまりに入れる、行の高さの比 (前の行 ÷ 次の行) の上限 (次の行の方が低い時)。
/// 1.7: 文の最後の短い行は、字の種類が少なく、枠が低く読まれる (同じ実測で、文の最後の 2 語の行が前の行の 1/1.40、1 語の行が 1/1.35。1 つの文の中の行の高さは 33.9〜56.6 画素で、
/// 最も高い行は最も低い行の 1.67 倍)。高い方の上限 (1.35) のままだと、最後の行が別のかたまりになり、訳文がその低い枠の大きさで、小さい字で出た (owner が 2026-12-31 に実機で見た)
nonisolated let overlayTextBlockMaximumLowerLineHeightRatio: CGFloat = 1.7

/// 読んだ文字の行 (lines) を、訳文を重ねるかたまり (折り返した 1 つの文を 1 つにする) にまとめ、上から順に返す。
/// text はかたまりの行を空白でつないだ文、boundingBox はかたまりの行の全部を囲む枠、lineHeight はかたまりの行のうち最も高い行の枠の高さ
/// (どちらも画像の幅と高さをそれぞれ 1 とし、左上を原点にした値)。
/// 行を上から見て、前の行のすぐ下にあり (overlayTextBlockMaximumLineGapRatio。空きは、前の行と次の行の高い方の高さと比べる: 低く読まれた行は、
/// 枠の上の端が下がって、前の行との空きが広く読まれる)、左端がそろい (overlayTextBlockMaximumLeftEdgeOffset)、
/// 高さが前の行と近い (高い時は overlayTextBlockMaximumTallerLineHeightRatio、低い時は overlayTextBlockMaximumLowerLineHeightRatio) 行を、前の行と同じかたまりに入れる。
/// 文字が空の行は捨てる
nonisolated func overlayTextBlocks(lines: [RecognizedTextLine]) -> [(text: String, boundingBox: CGRect, lineHeight: CGFloat)] {
    lines.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        .sorted { ($0.boundingBox.minY, $0.boundingBox.minX) < ($1.boundingBox.minY, $1.boundingBox.minX) }
        .reduce(into: [(text: String, boundingBox: CGRect, lineHeight: CGFloat, lastLineBoundingBox: CGRect)]()) { blocks, line in
            if let lastBlock = blocks.last,
                line.boundingBox.minY >= lastBlock.lastLineBoundingBox.midY,
                line.boundingBox.minY - lastBlock.lastLineBoundingBox.maxY
                    <= overlayTextBlockMaximumLineGapRatio * max(line.boundingBox.height, lastBlock.lastLineBoundingBox.height),
                abs(line.boundingBox.minX - lastBlock.boundingBox.minX) <= overlayTextBlockMaximumLeftEdgeOffset,
                line.boundingBox.height <= overlayTextBlockMaximumTallerLineHeightRatio * lastBlock.lastLineBoundingBox.height,
                lastBlock.lastLineBoundingBox.height <= overlayTextBlockMaximumLowerLineHeightRatio * line.boundingBox.height
            {
                blocks[blocks.count - 1] = (
                    lastBlock.text + " " + line.text, lastBlock.boundingBox.union(line.boundingBox), max(lastBlock.lineHeight, line.boundingBox.height),
                    line.boundingBox
                )
            } else {
                blocks.append((line.text, line.boundingBox, line.boundingBox.height, line.boundingBox))
            }
        }
        .map { ($0.text, $0.boundingBox, $0.lineHeight) }
}

/// image を、1 画素を赤・緑・青・使わない 1 バイトの順の 4 バイトにした並び (上の行から) にして返す。作れない時は nil
nonisolated func screenPixelBytes(image: CGImage) -> [UInt8]? {
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    return bytes.withUnsafeMutableBytes { buffer -> Bool in
        guard
            let context = CGContext(
                data: buffer.baseAddress,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        else {
            return false
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return true
    } ? bytes : nil
}

/// 色 (赤・緑・青。それぞれ 0〜255) の組のうち、最も多い色の近くの色を平均して返す。colors が空の時は nil。
/// 色を 1 成分 8 段階に丸めて数え、最も多い段階に入った色を平均する (文字の縁のにじみや影の色を外し、面の色を取るため)
nonisolated func dominantColor(colors: [(red: UInt8, green: UInt8, blue: UInt8)]) -> (red: UInt8, green: UInt8, blue: UInt8)? {
    // >> 5: 256 段階を 8 段階に丸める。JPEG のにじみで数段階ずれた同じ面の色を 1 つに数え、別の面の色とは分かれる粗さ。
    // closure の引数と返す型を書いているのは、書かないと型の検査が時間切れになるため (CodeQL のビルドで実際に失敗した)
    guard
        let mostCommonColors = Dictionary(
            grouping: colors,
            by: { (color: (red: UInt8, green: UInt8, blue: UInt8)) -> Int in Int(color.red >> 5) << 6 | Int(color.green >> 5) << 3 | Int(color.blue >> 5) }
        ).values.max(by: { $0.count < $1.count })
    else {
        return nil
    }
    return (
        UInt8(mostCommonColors.reduce(0) { (sum: Int, color) -> Int in sum + Int(color.red) } / mostCommonColors.count),
        UInt8(mostCommonColors.reduce(0) { (sum: Int, color) -> Int in sum + Int(color.green) } / mostCommonColors.count),
        UInt8(mostCommonColors.reduce(0) { (sum: Int, color) -> Int in sum + Int(color.blue) } / mostCommonColors.count)
    )
}

/// 2 つの色 (赤・緑・青。それぞれ 0〜255) の差 (赤・緑・青の差の絶対値の合計。0〜765) を返す
nonisolated func colorDifference(color: (red: UInt8, green: UInt8, blue: UInt8), otherColor: (red: UInt8, green: UInt8, blue: UInt8)) -> Int {
    abs(Int(color.red) - Int(otherColor.red)) + abs(Int(color.green) - Int(otherColor.green)) + abs(Int(color.blue) - Int(otherColor.blue))
}

/// 文字の色とみなす、背景の色との差 (赤・緑・青の差の絶対値の合計。0〜765) の下限。
/// 150: 文字の縁のにじみ (背景との差が小さい) を外し、薄い灰色の文字 (白地に対して差 300 前後) は入る見積もり (測っていない)
nonisolated let overlayTextColorMinimumDifference = 150

/// 枠の中の画素から文字の色を取る時に、縦と横のそれぞれで何画素おきに見るか。
/// 3: 見る画素を 9 分の 1 にして、本体アプリの main で色を取る時間を減らす (元の大きさの画面は幅 1200 画素前後で、発言の枠は 10 万画素を超える)。
/// 端末の画面の文字の線は 3 画素前後より太く、間引いても文字の画素が残る見積もり (時間も線の太さも測っていない)
nonisolated let overlayTextColorSampleStep = 3

/// 画素の並び (pixelBytes。screenPixelBytes(image:)。幅 width・高さ height) の、枠 (rect。画素) の背景の色と文字の色を返す。
/// 背景の色は、枠の 4 辺の上の画素で最も多い色 (dominantColor)。文字の色は、枠の中の画素 (overlayTextColorSampleStep 画素おき) のうち背景の色との差が
/// overlayTextColorMinimumDifference 以上のもので最も多い色で、そういう画素が無い時は、背景が明るければ黒、暗ければ白。
/// 枠が画像と重ならない時は nil
nonisolated func overlayColors(
    pixelBytes: [UInt8], width: Int, height: Int, rect: CGRect
) -> (background: (red: UInt8, green: UInt8, blue: UInt8), text: (red: UInt8, green: UInt8, blue: UInt8))? {
    let clippedRect = rect.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
    guard !clippedRect.isEmpty else {
        return nil
    }
    let columns = Int(clippedRect.minX)..<Int(clippedRect.maxX)
    let rows = Int(clippedRect.minY)..<Int(clippedRect.maxY)
    let color = { (column: Int, row: Int) -> (red: UInt8, green: UInt8, blue: UInt8) in
        (pixelBytes[(row * width + column) * 4], pixelBytes[(row * width + column) * 4 + 1], pixelBytes[(row * width + column) * 4 + 2])
    }
    guard
        let background = dominantColor(
            colors: columns.flatMap { [color($0, rows.lowerBound), color($0, rows.upperBound - 1)] }
                + rows.flatMap { [color(columns.lowerBound, $0), color(columns.upperBound - 1, $0)] }
        )
    else {
        return nil
    }
    guard
        let text = dominantColor(
            colors: stride(from: rows.lowerBound, to: rows.upperBound, by: overlayTextColorSampleStep).flatMap { row in
                stride(from: columns.lowerBound, to: columns.upperBound, by: overlayTextColorSampleStep).map { color($0, row) }
            }.filter { colorDifference(color: $0, otherColor: background) >= overlayTextColorMinimumDifference }
        )
    else {
        // 383: 赤・緑・青の合計 (0〜765。黒との差) の真ん中。背景が明るい側なら黒、暗い側なら白にして、読める差を付ける
        return (background, colorDifference(color: background, otherColor: (0, 0, 0)) > 383 ? (0, 0, 0) : (255, 255, 255))
    }
    return (background, text)
}

/// 訳文の文字の大きさの、元の行の高さ (画素) に対する比。
/// 0.8: 文字の読み取りの行の枠は、上に伸びる字から下に伸びる字までを囲み、文字の大きさ (font size) の 1.2 倍前後になるため、その逆数
nonisolated let overlayFontSizeRatio: CGFloat = 0.8

/// 訳文が枠に収まらない時に、文字を縮める下限 (overlayFontSizeRatio の大きさに対する比)。
/// 0.6: 日本語への訳文は原文の英語より幅を取ることがあり縮める必要があるが、これより小さいとキーボードの幅に縮めた画像で読めなくなる見積もり (測っていない)
nonisolated let overlayMinimumFontScale: CGFloat = 0.6

/// 同じ画面の中で、訳文の文字の大きさをそろえるかたまりの、行の高さの比 (かたまりの行の高さ ÷ 画面の真ん中の行の高さ) の上限。
/// 1.35: overlayTextBlockMaximumTallerLineHeightRatio と同じ実測から。これを超えるかたまり (見出し) は、そのかたまりの行の高さから大きさを決める
nonisolated let overlayUniformFontMaximumTallerLineHeightRatio: CGFloat = 1.35

/// 同じ画面の中で、訳文の文字の大きさをそろえるかたまりの、行の高さの比 (画面の真ん中の行の高さ ÷ かたまりの行の高さ) の上限。
/// 1.7: overlayTextBlockMaximumLowerLineHeightRatio と同じ実測から (短い 1 行だけの発言は、同じ文字の大きさでも枠が低く読まれる)。
/// これを超えて低いかたまり (小さい注記) は、そのかたまりの行の高さから大きさを決める
nonisolated let overlayUniformFontMaximumLowerLineHeightRatio: CGFloat = 1.7

/// 1 つの画面の、訳文を重ねるかたまりごとの、文字の大きさを決める行の高さを返す (lineHeights と同じ順・同じ単位)。lineHeights はかたまりの行の高さ。
/// 行の高さが画面の真ん中 (中央値) に近いかたまり (overlayUniformFontMaximumTallerLineHeightRatio・overlayUniformFontMaximumLowerLineHeightRatio) は真ん中の行の高さ、
/// ほかのかたまりは、そのかたまりの行の高さ
nonisolated func overlayUniformLineHeights(lineHeights: [CGFloat]) -> [CGFloat] {
    lineHeights.map { lineHeight in
        let medianLineHeight = lineHeights.sorted()[lineHeights.count / 2]
        return lineHeight <= overlayUniformFontMaximumTallerLineHeightRatio * medianLineHeight
            && medianLineHeight <= overlayUniformFontMaximumLowerLineHeightRatio * lineHeight ? medianLineHeight : lineHeight
    }
}

/// 1 つの画面の、訳文を重ねるかたまりごとの文字の大きさ (画素) を返す (lineHeights と同じ順)。lineHeights はかたまりの行の高さ (画素)、
/// fits は、かたまりの位置 (0 始まり) と文字の大きさを渡して、訳文がそのかたまりの枠に収まるかを返す処理。
/// 大きさは、画面でそろえた行の高さ (overlayUniformLineHeights) から決め (overlayFontSizeRatio)、すべてのかたまりに同じ縮める比を掛ける: 行の高さが真ん中より
/// 大きく低くない (overlayUniformFontMaximumTallerLineHeightRatio の逆数まで) かたまりの訳文がどれも枠に収まる、いちばん大きい比
/// (1 から 0.05 刻みで overlayMinimumFontScale まで。それでも収まらないかたまりがあれば overlayMinimumFontScale)。
/// その大きさで収まらないかたまりは、そのかたまりの行の高さから決めた大きさ (同じ比から 0.05 刻みで、収まるまで縮める)、それでも収まらなければ、そのかたまりの行の高さから決めた下限まで下げる
/// (真ん中の高さに引き上げたままだと、そろえる前は収まっていた訳文の末尾が欠ける。低いかたまりを比を決める側に入れないのは、短い 1 語の訳文が
/// 元の枠の幅に収まらないだけで、画面の全部の訳文が小さくならないため)。
/// かたまりごとに縮めると、同じ大きさの原文の訳文が、かたまりによって違う大きさで出るため、画面でそろえる (owner が 2026-12-31 に実機で見て頼んだ)
nonisolated func overlayFontSizes(lineHeights: [CGFloat], fits: (_ blockIndex: Int, _ fontSize: CGFloat) -> Bool) -> [CGFloat] {
    let uniformLineHeights = overlayUniformLineHeights(lineHeights: lineHeights)
    // 0.05 刻み: 収まる大きさを 1 段階ずつ探す。枠の高さとの差が目で分からない細かさ
    let fontScale =
        stride(from: CGFloat(1), through: overlayMinimumFontScale, by: -0.05).first { fontScale in
            lineHeights.indices.allSatisfy {
                uniformLineHeights[$0] > overlayUniformFontMaximumTallerLineHeightRatio * lineHeights[$0]
                    || fits($0, uniformLineHeights[$0] * overlayFontSizeRatio * fontScale)
            }
        } ?? overlayMinimumFontScale
    return lineHeights.indices.map { blockIndex in
        fits(blockIndex, uniformLineHeights[blockIndex] * overlayFontSizeRatio * fontScale)
            ? uniformLineHeights[blockIndex] * overlayFontSizeRatio * fontScale
            : min(
                uniformLineHeights[blockIndex] * fontScale,
                lineHeights[blockIndex]
                    * (stride(from: fontScale, through: overlayMinimumFontScale, by: -0.05).first {
                        fits(blockIndex, lineHeights[blockIndex] * overlayFontSizeRatio * $0)
                    } ?? overlayMinimumFontScale)
            ) * overlayFontSizeRatio
    }
}

/// 訳文を重ねる枠を、読んだ文字の枠から外へ広げる幅の、行の高さに対する比。
/// 0.15: 文字の読み取りの枠は字の端ぎりぎりのことがあり、元の文字の縁が枠の外に残らないようにする (測っていない)
nonisolated let overlayRectOutsetRatio: CGFloat = 0.15

/// 訳文を重ねる枠 (rect。元の枠 boundingBox を外へ広げたもの) を、ほかのかたまりの枠 (otherBoundingBoxes) に重ならない所で止めて返す (単位と原点は、どれも同じ)。
/// 元の枠より内側へは縮めない: 元の枠と重なっている枠がある側は (端がちょうどそろう時も)、元の枠の端で止める。止めた分を、反対の側へ足すことはしない。
/// 元の枠と縦の範囲が重なる枠には左右の端を、それで決めた横の範囲に重なる枠には上下の端を止める
nonisolated func overlayRectAvoidingBoundingBoxes(rect: CGRect, boundingBox: CGRect, otherBoundingBoxes: [CGRect]) -> CGRect {
    let sideBoundingBoxes = otherBoundingBoxes.filter { $0.minY < boundingBox.maxY && boundingBox.minY < $0.maxY }
    let minX = sideBoundingBoxes.filter { $0.minX <= boundingBox.minX }.map { min($0.maxX, boundingBox.minX) }.reduce(rect.minX, max)
    let maxX = sideBoundingBoxes.filter { boundingBox.maxX <= $0.maxX }.map { max($0.minX, boundingBox.maxX) }.reduce(rect.maxX, min)
    let verticalBoundingBoxes = otherBoundingBoxes.filter { $0.minX < maxX && minX < $0.maxX }
    let minY = verticalBoundingBoxes.filter { $0.minY <= boundingBox.minY }.map { min($0.maxY, boundingBox.minY) }.reduce(rect.minY, max)
    return CGRect(
        x: minX,
        y: minY,
        width: maxX - minX,
        height: verticalBoundingBoxes.filter { boundingBox.maxY <= $0.maxY }.map { max($0.minY, boundingBox.maxY) }.reduce(rect.maxY, min) - minY
    )
}

/// image の、文字のかたまり (blocks。boundingBox と lineHeight は画像の幅と高さをそれぞれ 1 とし、左上を原点にした値) の位置に、
/// 訳文 (translatedText) を重ねた画像を返す。かたまりの枠を、その場所の背景の色 (overlayColors) で塗って元の文字を消し、
/// 元の文字の色で訳文を描く。文字の大きさは、画面の中でそろえて決め (overlayFontSizes)、それでも枠に収まらない分は末尾を省く。
/// recognizedBoundingBoxes は、image から読んだすべてのかたまりの枠 (訳文を重ねないかたまりと、blocks のかたまりを含む。単位は blocks の boundingBox と同じ)。
/// 塗る枠は、元の文字の枠より外へ広げるが、ほかのかたまりの枠に重ならない所で止める (overlayRectAvoidingBoundingBoxes)。
/// 隣り合うかたまりの広げた枠どうしは、間の空きで重なることがあるため、どのかたまりの訳文も、すべての枠を塗った後に描く。
/// 元の枠どうしが重なるかたまりでは、先に描いた訳文と重なって読めなくならないよう、訳文を描く直前に、元の枠をもう一度塗る。
/// 作れない時は nil
@MainActor func renderTranslationOverlay(
    image: CGImage, blocks: [(translatedText: String, boundingBox: CGRect, lineHeight: CGFloat)], recognizedBoundingBoxes: [CGRect]
) -> CGImage? {
    guard let pixelBytes = screenPixelBytes(image: image) else {
        return nil
    }
    let format = UIGraphicsImageRendererFormat()
    // 1: 画像の画素と同じ大きさで描く (既定は端末の画面の倍率で、画像が 3 倍の大きさになる)
    format.scale = 1
    format.opaque = true
    let uniformLineHeights = overlayUniformLineHeights(lineHeights: blocks.map(\.lineHeight))
    let imageScale = CGAffineTransform(scaleX: CGFloat(image.width), y: CGFloat(image.height))
    let rects = blocks.indices.map { blockIndex in
        // 枠が、文字の大きさを決める行の高さより低いかたまり (低く読まれた 1 行) は、枠をその高さまで上下に広げる (元の低い枠のままだと、ほかのかたまりと同じ大きさの訳文が収まらない)。
        // 0.7: 小文字の上に空ける分 (上に伸びる字の高さ)。残りの 0.3 を下 (下に伸びる字の高さ) に空ける見積もり (測っていない)
        overlayRectAvoidingBoundingBoxes(
            rect: CGRect(
                x: blocks[blockIndex].boundingBox.minX * CGFloat(image.width),
                y: (blocks[blockIndex].boundingBox.minY - 0.7 * max(uniformLineHeights[blockIndex] - blocks[blockIndex].boundingBox.height, 0)) * CGFloat(image.height),
                width: blocks[blockIndex].boundingBox.width * CGFloat(image.width),
                height: max(blocks[blockIndex].boundingBox.height, uniformLineHeights[blockIndex]) * CGFloat(image.height)
            ).insetBy(
                dx: -overlayRectOutsetRatio * blocks[blockIndex].lineHeight * CGFloat(image.height),
                dy: -overlayRectOutsetRatio * blocks[blockIndex].lineHeight * CGFloat(image.height)),
            boundingBox: blocks[blockIndex].boundingBox.applying(imageScale),
            otherBoundingBoxes: recognizedBoundingBoxes.filter { $0 != blocks[blockIndex].boundingBox }.map { $0.applying(imageScale) }
        )
    }
    let fontSizes = overlayFontSizes(lineHeights: blocks.map { $0.lineHeight * CGFloat(image.height) }) { blockIndex, fontSize in
        NSAttributedString(string: blocks[blockIndex].translatedText, attributes: [.font: UIFont.systemFont(ofSize: fontSize)])
            .boundingRect(with: CGSize(width: rects[blockIndex].width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], context: nil).height
            <= rects[blockIndex].height
    }
    let fillBackground = { (background: (red: UInt8, green: UInt8, blue: UInt8), rect: CGRect) in
        UIColor(red: CGFloat(background.red) / 255, green: CGFloat(background.green) / 255, blue: CGFloat(background.blue) / 255, alpha: 1).setFill()
        UIRectFill(rect)
    }
    let colors = rects.map { overlayColors(pixelBytes: pixelBytes, width: image.width, height: image.height, rect: $0) }
    return UIGraphicsImageRenderer(size: CGSize(width: image.width, height: image.height), format: format).image { _ in
        UIImage(cgImage: image).draw(in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        for blockIndex in blocks.indices {
            guard let colors = colors[blockIndex] else {
                continue
            }
            fillBackground(colors.background, rects[blockIndex])
        }
        for blockIndex in blocks.indices {
            guard let colors = colors[blockIndex] else {
                continue
            }
            fillBackground(colors.background, blocks[blockIndex].boundingBox.applying(imageScale))
            NSAttributedString(
                string: blocks[blockIndex].translatedText,
                attributes: [
                    .font: UIFont.systemFont(ofSize: fontSizes[blockIndex]),
                    .foregroundColor: UIColor(
                        red: CGFloat(colors.text.red) / 255, green: CGFloat(colors.text.green) / 255, blue: CGFloat(colors.text.blue) / 255, alpha: 1
                    ),
                ]
            )
            .draw(with: rects[blockIndex], options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        }
    }.cgImage
}

/// 文の組 (texts) の位置 (0 始まり) を、書かれている言語ごとの組に分けて返す (組の並びは、判定できない文を入れた後の、組の最初の文の順。組の中は元の順)。
/// targetLanguage で書かれた文 (訳す必要が無い) は、どの組にも入れない。言語を判定できない文 (短い文・記号だけの文など。overlayTextLanguageKey が nil) は、文字の数の合計がいちばん多い組に入れる
/// (その画面の主な外国語の、短い発言とみなす)。外国語と判定できた文が無い時は、判定できない文だけの組を 1 つ返す。訳す文が 1 つも無い時 (どの文も targetLanguage で書かれている) は空を返す。
/// 画面の全体で原文の言語を 1 つに決めると、利用者の言語の画面の文言 (例: 日本語の「新着メッセージ」) と外国語の発言が混ざった画面で、
/// 全体が利用者の言語と判定されて、外国語の発言まで訳されなかった (owner が 2026-12-31 に実機で見た) ため、文ごとに言語を決める
nonisolated func overlayTextLanguageGroups(texts: [String], targetLanguage: Locale.Language) -> [[Int]] {
    let languageKeys = texts.map { overlayTextLanguageKey(text: $0, targetLanguage: targetLanguage) }
    let foreignGroups = Dictionary(grouping: texts.indices.filter { languageKeys[$0] != nil && languageKeys[$0] != overlayLanguageKey(language: targetLanguage) }) {
        languageKeys[$0]
    }
    .values
    guard let largestGroup = foreignGroups.max(by: { $0.reduce(0) { $0 + texts[$1].count } < $1.reduce(0) { $0 + texts[$1].count } }) else {
        // 外国語と判定できた文が無い時は、判定できない文だけを 1 つの組にする (短い外国語の発言だけの画面を、訳す処理に渡して確かめさせる)
        return [texts.indices.filter { languageKeys[$0] == nil }].filter { !$0.isEmpty }
    }
    return foreignGroups.map { group in
        group == largestGroup ? (group + texts.indices.filter { languageKeys[$0] == nil }).sorted() : group
    }
    // ?? 0: 組は空にならない (Dictionary(grouping:) の値は 1 つ以上の要素を持つ)
    .sorted { ($0.first ?? 0) < ($1.first ?? 0) }
}

/// 言語 (language) を、訳す必要があるかを比べるための文字列にして返す: 言語のコードと、文字の体系 (例: "en-Latn"・"zh-Hans"・"zh-Hant")。
/// 文字の体系まで含めるのは、言語のコードだけで比べると、簡体字の中国語と繁体字の中国語が同じになり、片方からもう片方へ訳す時に、訳す必要が無い文として外れるため。
/// 体系を書いていない言語 (例: "zh-TW"・"ja") は、その言語と地域でふつう使う体系を補う (maximalIdentifier)
nonisolated func overlayLanguageKey(language: Locale.Language) -> String {
    // ?? "": コードか体系を決められない言語は、空の文字にして比べる (同じく決められない言語どうしだけが同じになる)
    [Locale.Language(identifier: language.maximalIdentifier).languageCode?.identifier ?? "", Locale.Language(identifier: language.maximalIdentifier).script?.identifier ?? ""]
        .joined(separator: "-")
}

/// 文 (text) が書かれている言語を、比べるための文字列 (overlayLanguageKey) にして返す。判定できない時と、targetLanguage のほかの言語と判定された文が、
/// 判定を当てにできない文 (confidentlyDetectedLanguage が nil: 短い文・名前や記号の多い行・読み違えた 1 語だけで別の言語と判定された行) の時は nil (その画面の主な外国語の組に入れるため。
/// 当てにすると、名前の行 1 つが別の言語の組になり、その言語のデータが端末に無いだけで、画面の全体で訳文を重ねた画像を作れなかった。
/// 実機の画面の画像を、本体アプリと同じ処理に通して見つけた)。targetLanguage と判定された文は、短くても、訳さない文としてそのまま返す
nonisolated func overlayTextLanguageKey(text: String, targetLanguage: Locale.Language) -> String? {
    NLLanguageRecognizer.dominantLanguage(for: text).map { overlayLanguageKey(language: Locale.Language(identifier: $0.rawValue)) }.flatMap {
        $0 == overlayLanguageKey(language: targetLanguage) ? $0 : confidentlyDetectedLanguage(text: text).map { overlayLanguageKey(language: $0) }
    }
}

/// 文 (text) が、ASCII の 1 文字 (英字・数字・記号) だけか。そのかたまりには、訳文が原文と違っても重ねない。
/// 文字の読み取りは、絵のボタンを 1 文字の英字として読むことがある (実機の Discord の画面で、虫めがねを "Q"、マイクを "U" と読み、
/// 訳文の「キュー」「ユー」が絵の上に重なった。2027-01-01 に、その画面の画像を本体アプリと同じ処理と本物の翻訳に通して見た)。
/// 1 文字で意味を持つ発言 (例: 韓国語の「네」・中国語の「好」) と、2 文字の発言 (例: "Hi"・"OK") には重ねる
nonisolated func isSingleASCIICharacter(text: String) -> Bool {
    text.count == 1 && text.allSatisfy(\.isASCII)
}

/// 画面の画像 (image) の文字を読み (recognizeTextLines)、文のかたまりを、書かれている言語ごとの組に分け (overlayTextLanguageGroups)、
/// 組ごとに targetLanguage へ訳して (translateTexts。組の文は、同じ言語と判定された文と、判定できずにその組へ入れた文)、文字の位置に訳文を重ねた画像を返す。
/// targetLanguage で書かれたかたまりと、訳文が原文と同じかたまり (訳す必要が無い文)・原文が ASCII の 1 文字だけのかたまり (絵の読み違い。isSingleASCIICharacter) には重ねない。訳せない言語の組 (untranslatableLanguage) があっても、
/// 訳せた組の訳文は重ねる (その組は、後からも訳せない)。
/// 画像を作れなかった時は理由を返す: 文字を読めない・描けない時は failed、文字が無い時は noMessages。
/// 訳す言語が端末に無い組が 1 つでもある時は languageNotInstalled (訳せた組があっても、画像を作らない。言語を入れた後に、全部を訳した画像を作るため。その組の後ろの組は訳さない)、
/// 無くて、ほかの失敗の組がある時は failed (同じく画像を作らない。次に頼まれた時に作り直すため)。
/// どちらも無く、重ねる訳文が無い時 (どのかたまりも targetLanguage で書かれているか、訳せない言語か、訳文が原文と同じ) は untranslatableLanguage
@MainActor func makeScreenTranslationOverlayImage(
    image: CGImage,
    targetLanguage: Locale.Language,
    recognizeTextLines: @MainActor (CGImage) async throws -> [RecognizedTextLine],
    translateTexts: @MainActor ([String], Locale.Language) async throws -> [String]
) async -> Result<CGImage, KeyboardTranslationFailure> {
    guard let blocks = try? await overlayTextBlocks(lines: recognizeTextLines(image)) else {
        return .failure(.failed)
    }
    guard !blocks.isEmpty else {
        return .failure(.noMessages)
    }
    var translatedBlocks: [(translatedText: String, boundingBox: CGRect, lineHeight: CGFloat)] = []
    var hasFailedLanguageGroup = false
    for languageGroup in overlayTextLanguageGroups(texts: blocks.map(\.text), targetLanguage: targetLanguage) {
        do {
            let translatedTexts = try await translateTexts(languageGroup.map { blocks[$0].text }, targetLanguage)
            guard translatedTexts.count == languageGroup.count else {
                hasFailedLanguageGroup = true
                continue
            }
            translatedBlocks += zip(languageGroup, translatedTexts).filter {
                blocks[$0].text != $1 && !isSingleASCIICharacter(text: blocks[$0].text)
            }.map {
                ($1, blocks[$0].boundingBox, blocks[$0].lineHeight)
            }
        } catch ChatReadingError.languageNotInstalled {
            // 訳す言語が端末に無い組が 1 つでもあれば画像を作らないため、残りの組は訳さずに返す (残りを訳している間に利用者に頼まれると、呼び出し側が、
            // この組の失敗を、利用者に頼まれていない処理の失敗として扱ったままになり、言語を入れる案内が出ない)
            return .failure(.languageNotInstalled)
        } catch ChatReadingError.untranslatableLanguage {
            continue
        } catch {
            hasFailedLanguageGroup = true
        }
    }
    // もう一度試せば訳せる組が残っている時は、訳せた組があっても、画像を作らずに理由を返す: 一部だけ訳した画像を書くと、
    // 呼び出し側は「画像がある」として作り直さない
    guard !hasFailedLanguageGroup else {
        return .failure(.failed)
    }
    guard !translatedBlocks.isEmpty else {
        return .failure(.untranslatableLanguage)
    }
    return renderTranslationOverlay(image: image, blocks: translatedBlocks, recognizedBoundingBoxes: blocks.map(\.boundingBox)).map { .success($0) } ?? .failure(.failed)
}

/// 訳文を重ねた画像の頼みについて、本体アプリで起きたこと。開発者メニューの控えに並べて、実機で頼みが届いたか・どこで止まったかを読む
nonisolated enum ScreenTranslationOverlayEvent: Equatable, Sendable {
    /// 頼みを受け取ったが、取り込み中でない (か、画面を残す場所が無い) ため始めなかった
    case ignoredNotCapturing
    /// 頼みを受け取ったが、その番号の画面を残していないため始めなかった
    case ignoredUnknownScreen
    /// 頼みを受け取ったが、その画面の画像を作っている途中のため始めなかった
    case ignoredAlreadyMaking
    /// 頼みを受け取ったが、今の言語で作った画像が既にあるため始めなかった
    case ignoredImageExists
    /// 頼みを受け取り、作り始めた
    case started
    /// 利用者に頼まれる前に、先に作っておくために作り始めた
    case startedPrefetch
    /// 先に作っておくために作っていたが、もっと新しい画面を優先するために止められ、何も書かなかった
    case droppedPrefetchForNewerScreen
    /// 作っている間に取り込みが終わったか、その画面が残す対象から外れたため、何も書かなかった
    case droppedCaptureEndedOrScreenRemoved
    /// 作っている間に、訳文を重ねた画像が作り直しになった (訳す先の言語が選び直された・言語のダウンロードが終わった) ため、作った画像を書かず、作り直す
    case remakingForInvalidatedImage
    /// 訳文を重ねた画像を書いた
    case wroteImage
    /// 画像を作れなかった (か書けなかった) ため、理由を書いた
    case wroteFailure(KeyboardTranslationFailure)
    /// 画像を作れなかった (か書けなかった) が、理由も書けなかった (キーボードには何も届かず、待つ上限で止まる)
    case failedToWriteFailure(KeyboardTranslationFailure)
}

/// 訳文を重ねた画像の頼みの控えに残す件数の上限。
/// 30: 1 回の実機の確認で数枚の画面を数回ずつ試した分 (1 回の頼みで 2 件) が収まり、開発者メニューの 1 画面で読める数
nonisolated let screenTranslationOverlayEventLimit = 30

/// 訳文を重ねた画像を、利用者が画像をタップする前に作っておく画面の枚数 (新しい方から)。
/// 2: owner が 2026-12-23 に決めた (キーボードに並ぶ画面は、始めは新しい方から 2 枚が選ばれていて、利用者が開くのもその 2 枚が多い見込み。
/// 残してある 8 枚の全部を作ると、背面の本体アプリが使う時間が増える)
nonisolated let screenTranslationOverlayPrefetchCount = 2
