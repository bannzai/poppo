import CoreGraphics
import CoreVideo
import Foundation
import VideoToolbox

/// 取り込んだ映像の 1 枚を画像にできなかったことを表すエラー
nonisolated struct FrameImageConversionError: Error, Equatable {
    /// 変換の関数 (VTCreateCGImageFromCVPixelBuffer) が返した結果のコード
    let status: OSStatus
    /// 変換しようとした映像の画素の形式 (kCVPixelFormatType_32BGRA など)
    let pixelFormat: OSType
}

/// 取り込んだ映像の 1 枚 (pixelBuffer) を、文字の読み取りに渡す画像にして返す。
/// 画像にできない時は、結果のコードと画素の形式を持った FrameImageConversionError を投げる。
/// 返した画像が使われている間、pixelBuffer は手放されないことがある (SDK の VTUtilities.h:
/// 「The source CVPixelBuffer may be retained for the lifetime of the CGImage.」)
nonisolated func makeCGImage(pixelBuffer: CVPixelBuffer) throws -> CGImage {
    var image: CGImage?
    let status = VTCreateCGImageFromCVPixelBuffer(pixelBuffer, options: nil, imageOut: &image)
    guard status == noErr, let image else {
        throw FrameImageConversionError(status: status, pixelFormat: CVPixelBufferGetPixelFormatType(pixelBuffer))
    }
    return image
}

/// 画面の画像 (image) の中から、Poppo のキーボードの板の上の端の印 (Shared/KeyboardView.swift の KeyboardMarkerView) を探し、
/// 見つけた時は、印の上の端の位置を、画像の高さを 1 とした上からの距離で返す。見つからない時 (キーボードが映っていない) は nil を返す。
/// キーボードが出てくる動きの途中の映像でも、印が画面に入っていれば見つかる。
/// 画像を幅 400 画素に縮め、上から 1 行ずつ、印の色の並び (keyboardMarkerBits) が印の位置にあるかを見る
nonisolated func poppoKeyboardTopEdge(image: CGImage) -> CGFloat? {
    guard image.width > 0, image.height > 0 else {
        return nil
    }
    // 400: iPhone の画面の幅 (point) とほぼ同じで、印の 1 つの色の幅が 26 画素、印の高さが 4 画素ほど残る。全部の画素を見るより軽い
    let width = 400
    let height = max(1, image.height * width / image.width)
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    guard
        pixels.withUnsafeMutableBytes({ buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    // 印の色は sRGB の値で決めてある (keyboardMarkerOnColor・keyboardMarkerOffColor)。sRGB の色空間を作れない時は、
                    // 色を直さずに値をそのまま読む端末の RGB で描く (印を描いた側も同じ画面の色のため、値は近いまま届く)
                    space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                )
            else {
                return false
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        })
    else {
        return nil
    }
    // 印の色ごとの、見る画素の横の位置 (印は板の中央に、板の幅の keyboardMarkerWidthRatio の幅で描かれ、板は画面の幅いっぱいにある)
    let sampleColumns = keyboardMarkerBits.indices.map { index in
        Int((0.5 - keyboardMarkerWidthRatio / 2 + keyboardMarkerWidthRatio * (CGFloat(index) + 0.5) / CGFloat(keyboardMarkerBits.count)) * CGFloat(width))
    }
    return (0..<height).first { row in
        zip(keyboardMarkerBits, sampleColumns).allSatisfy { isOn, column in
            let offset = (row * width + column) * 4
            return isKeyboardMarkerColor(red: Int(pixels[offset]), green: Int(pixels[offset + 1]), blue: Int(pixels[offset + 2]), isOn: isOn)
        }
    }.map { CGFloat($0) / CGFloat(height) }
}

/// 画素の色 (赤・緑・青。0〜255) が、キーボードの印の色 (isOn が true なら明るい色、false なら暗い色) とみなせるかを返す。
/// 印の 2 色はどちらも緑がかった青 (緑と青が赤より大きい) で、明るさ (緑の値) で見分ける。
/// 色を広めにとるのは、取り込みの映像と画面の色の表し方の違い (広い色域の画面) や、動画にした時の色のずれで、値が描いた色から動くため
private nonisolated func isKeyboardMarkerColor(red: Int, green: Int, blue: Int, isOn: Bool) -> Bool {
    // 20 と 12: 印の 2 色の、緑と赤の差 (138・65) と青と赤の差 (117・56) より十分小さく、灰色や白・黒 (差がほぼ 0) を印とみなさない幅
    guard green - red >= 20, blue - red >= 12 else {
        return false
    }
    // 128: 印の明るい色の緑 (181) と暗い色の緑 (75) の中間
    return isOn ? green >= 128 : green < 128
}

/// 画面から読んだ行 (lines) のうち、Poppo のキーボードとそのすぐ上の入力欄の行を除いて返す。
/// keyboardTopEdge は、キーボードの板の上の端の位置 (poppoKeyboardTopEdge(image:) が返した値)
nonisolated func linesAboveKeyboardTopEdge(lines: [RecognizedTextLine], keyboardTopEdge: CGFloat) -> [RecognizedTextLine] {
    linesAboveInputBar(lines: lines, inputBarBottomEdge: keyboardTopEdge, inputBarTopEdge: keyboardTopEdge - inputBarHeightAboveKeyboard)
}

/// 残す画面の画像 (image) の文字を端末内の Vision で読み、上の端・下の端で途切れた発言を切り落とす位置 (cutOffMessageEdges(lines:bottomEdge:) の値) を返す。
/// keyboardTopEdge は Poppo のキーボードの板の上の端の位置 (映っていない時は nil)。映っている時は、キーボードとそのすぐ上の入力欄の行を除いて求める。
/// 文字を読めなかった時は、どちらの側も切り落とさない (nil)
@concurrent nonisolated func recognizeCutOffMessageEdges(image: CGImage, keyboardTopEdge: CGFloat?) async -> (top: CGFloat?, bottom: CGFloat?) {
    guard let recognizedLines = try? await recognizeTextLines(image: image) else {
        return (nil, nil)
    }
    // ?? recognizedLines・?? chatAreaBottomEdge: キーボードが映っていない画面は、読んだ行のすべてと、入力欄の段の上の端
    return cutOffMessageEdges(
        lines: keyboardTopEdge.map { linesAboveKeyboardTopEdge(lines: recognizedLines, keyboardTopEdge: $0) } ?? recognizedLines,
        bottomEdge: keyboardTopEdge.map { imageBottomEdgeAboveKeyboard(lines: recognizedLines, keyboardTopEdge: $0) } ?? chatAreaBottomEdge
    )
}

/// 画像をモデルに直接渡す読み取りで、Poppo のキーボードが映った画面から切り出す範囲の下の端 (画像の高さを 1 とした位置) を返す。
/// lines は画面から読んだ行、keyboardTopEdge はキーボードの板の上の端の位置。
/// キーボードとそのすぐ上の入力欄 (打った文が上に伸びたぶんを含む) を除くため、文字で読む時に除く行 (linesAboveKeyboardTopEdge が残さない行) のうち
/// 一番上の行の上の端と、入力欄が 1 行の時の上の端のうち、上にある方を返す
nonisolated func imageBottomEdgeAboveKeyboard(lines: [RecognizedTextLine], keyboardTopEdge: CGFloat) -> CGFloat {
    let keptLines = linesAboveKeyboardTopEdge(lines: lines, keyboardTopEdge: keyboardTopEdge)
    return min(
        // 除いた行のうち一番上の行の上の端より下は、入力欄の文とキーボード。除いた行が無い時は、キーボードの上の端
        lines.filter { line in !keptLines.contains { $0.boundingBox == line.boundingBox && $0.text == line.text } }.map(\.boundingBox.minY).min() ?? keyboardTopEdge,
        keyboardTopEdge - inputBarHeightAboveKeyboard
    )
}

/// 画面から読んだ行 (lines) のうち、入力欄とそれより下の行を除いて返す。
/// inputBarBottomEdge は入力欄の下の端 (キーボードの上の端)、inputBarTopEdge は入力欄が 1 行の時の上の端の位置 (画面の高さを 1 とした値)。
/// 入力欄は、打った文が 2 行以上になると上へ伸びる。伸びたぶんは、入力欄の行のすぐ上に、行の間を詰めて続く行 (同じ段落の行) をたどって除く
nonisolated func linesAboveInputBar(lines: [RecognizedTextLine], inputBarBottomEdge: CGFloat, inputBarTopEdge: CGFloat) -> [RecognizedTextLine] {
    linesNotContinuingDraft(
        lines: lines.filter { $0.boundingBox.maxY <= inputBarTopEdge },
        // 入力欄の行: 1 行の時の入力欄の高さの中にある行
        inputBarLines: lines.filter { $0.boundingBox.maxY > inputBarTopEdge && $0.boundingBox.maxY <= inputBarBottomEdge }
    )
}

/// lines のうち、入力欄の行 (inputBarLines。入力欄が 1 行の時の高さの中にある行) のどれかから上へ、行の間を詰めて続く行
/// (入力欄に打った文の、上に伸びたぶんの行) を除いて返す。入力欄の行が無い時は lines をそのまま返す。
/// 入力欄の行のどれからもたどる: 入力欄の高さの中には、打った文のほかに、送るボタンの名前のような別の文字も並ぶため。
/// たどった行の中に、名前と時刻の見出しとその下の本文がある時は、入力欄の案内の文字 (「Message #design-team」) のすぐ上に来た発言とみなして残す。
/// 見出しの無い発言 (吹き出し・同じ人の続きの発言) と、見出しと本文の間が行の高さの 0.8 倍以上空いた発言が同じ近さに来た時は、
/// 入力欄に打った文と見分けられず除く。
/// 入力欄に打った文でも、一番下の 2 行より上の行が時刻で終わる時 (「Let's meet at 10:45」) と、見出しのある発言のすぐ下に行の間を詰めて来た時は、
/// 発言と見分けられず残る
nonisolated func linesNotContinuingDraft(lines: [RecognizedTextLine], inputBarLines: [RecognizedTextLine]) -> [RecognizedTextLine] {
    let draftLines =
        inputBarLines
        // 0.8: 見出しと本文の間は、打った文の行の間より広いことがあるため、除く行をたどる時の 0.45 より広くたどって見出しを探す。
        // 入力欄の文と最後の発言の間は行の高さの 0.8 倍より広い (下の 0.45 の根拠と同じ見積もり) ため、それより狭い間でたどれば、
        // 打った文から最後の発言の見出しには届かない。
        // 一番下の行 (dropFirst) を見出しに数えない: 見出しの下には本文があるため。打った文が 2 行で、上の行が時刻で終わる時に、その行を残さないため
        .filter { inputBarLine in
            !linesContinuingUpward(inputBarLine: inputBarLine, lines: lines, maxGapRatio: 0.8).dropFirst()
                .contains { isSpeakerHeader(line: $0, lines: lines) }
        }
        // 0.45: 同じ段落の行の間は行の高さの 0.3 倍前後で、入力欄の文と最後の発言の間 (入力欄の中の余白と外の余白) は
        // 行の高さの 0.8 倍 (行の高さ 20 point に、入力欄の中と外の余白 8 point ずつ) より広い。2 つの真ん中 (0.55) より狭い側に置く:
        // 入力欄の文を 1 行読んでしまうことより、画面の発言を 1 つ消すことの方が悪いため。
        // 通しの再現の画面 (PoppoTests/ClosedLoopKeyboardSessionTests.swift の longDraftWithPoppo) の実測では、入力欄の行の間は画面の高さの 0.5%、
        // 行の高さは 1.7%、最後の発言との間は 2.4% だった
        .flatMap { linesContinuingUpward(inputBarLine: $0, lines: lines, maxGapRatio: 0.45) }
    return lines.filter { line in !draftLines.contains { $0.boundingBox == line.boundingBox && $0.text == line.text } }
}

/// line が、発言した人の名前と時刻の見出しか。名前と時刻が 1 行に読まれた行と、別々に読まれて左右に並ぶ (相手が lines の中にある)
/// 名前の行・時刻だけの行を見出しとみなす
private nonisolated func isSpeakerHeader(line: RecognizedTextLine, lines: [RecognizedTextLine]) -> Bool {
    messageHeaderSpeakerName(text: line.text) != nil
        || lines.contains {
            (isTimeOnly(text: $0.text) && continuesRow(leftLine: line, line: $0)) || (isTimeOnly(text: line.text) && continuesRow(leftLine: $0, line: line))
        }
}

/// lines のうち、入力欄の高さの中にある 1 つの行 (inputBarLine。打った文の行とは限らず、送るボタンの名前や案内の文字のこともある) から上へ、
/// 行の間を詰めて続く行を、下から上の順に返す。maxGapRatio は、続きとみなす行の間の上限 (下の行の高さに対する倍率。この値は含まない)
private nonisolated func linesContinuingUpward(
    inputBarLine: RecognizedTextLine,
    lines: [RecognizedTextLine],
    maxGapRatio: CGFloat
) -> [RecognizedTextLine] {
    var continuingLines: [RecognizedTextLine] = []
    var topLine = inputBarLine
    // 行の高さの半分までの重なり: Vision が返す行の枠は、文字の上下の余白ぶん、上下の行の枠と少し重なることがある。
    // 半分より深く重なる行は、上の行ではなく、同じ高さに並んだ別の文字として扱う
    for candidate in lines.sorted(by: { $0.boundingBox.maxY > $1.boundingBox.maxY }) where candidate.boundingBox.maxY <= topLine.boundingBox.minY + topLine.boundingBox.height / 2 {
        guard topLine.boundingBox.minY - candidate.boundingBox.maxY < topLine.boundingBox.height * maxGapRatio else {
            return continuingLines
        }
        // 横に重なること: 入力欄の文の行は左端がそろう。入力欄の横にある別の文字 (送るボタンの名前) からたどらないため
        // 横に重ならない行 (入力欄の文の外にある別の文字) は、続きの行ではないが、たどるのは止めない (その上に、続きの行があることがある)
        guard candidate.boundingBox.minX < topLine.boundingBox.maxX, candidate.boundingBox.maxX > topLine.boundingBox.minX else {
            continue
        }
        continuingLines.append(candidate)
        topLine = candidate
    }
    return continuingLines
}

/// キーボードの板の上の端から、チャットアプリの入力欄の上の端までの高さ (画面の高さを 1 とした値)。
/// 0.08: キーボードの板の上にシステムが置く余白 (18 point) と、入力欄 (1 行の時に 50 point 前後) を合わせた高さ (iPhone 17 の画面の高さ 874 point の約 8%)。
/// キーボードが出ていない時に入力欄の段として除く高さ (chatAreaBottomEdge より下の 10%) のうち、ホームへ戻る印の帯のぶんを除いた値にあたる
nonisolated let inputBarHeightAboveKeyboard: CGFloat = 0.08

/// 画面から読んだ行に、Poppo のキーボードが出している読み取り結果 (latestReading) の文が映っているか。
/// 映っている画面を読み直すと、キーボードに出ている訳文と返信案を発言として読み、読み取り結果を上書きしてしまうため、
/// 読み直さない判断に使う。画面全体の取り込みにキーボードが映ることは実機で確かめていない仮説
/// (documents/DIRECTION.md「決めたこと」)。
/// 見るのは、Poppo が作って利用者の言語で出す文 (訳文と、返信案の意味) で、その文の一部になっている行が画面にあれば、その文が映っているとみなす。
/// チャットに元からある文 (原文と、利用者が送った後にチャットに載る返信案の文) の一部でもある行は数えない
/// (訳しても変わらない語 (製品の名前・URL 等) や、訳さずに並べた利用者の言語の発言で、チャットの画面を読み直せなくならないようにする)。
/// 映っていると判定するのは、そういう文が 2 つ以上映っている時 (見る文が 1 つしか無い読み取り結果では、その 1 つが映っている時)。
/// チャットに届いた利用者の言語の発言が、たまたま訳文の 1 つと同じ言い回し (「ありがとうございます」等) だった時に、
/// その発言が画面にある間ずっと読み直せなくならないようにするため
func showsLatestReading(lines: [RecognizedTextLine], latestReading: LatestReading) -> Bool {
    let chatTexts = (latestReading.messages.map(\.originalText) + latestReading.replySuggestions.map(\.text))
        .map { removingWhitespaces(text: $0) }
    let shownTexts = Set(
        (latestReading.messages.map(\.translatedText) + latestReading.replySuggestions.map(\.meaning)).map { removingWhitespaces(text: $0) }
    ).subtracting(chatTexts)
    let lineTexts = lines.map { removingWhitespaces(text: $0.text) }.filter { lineText in
        // 4 文字: キーボードは長い文を折り返して出すため、行は文の一部として探す。短い行 (「はい」等) が
        // たまたま文の一部に一致して読み直しを止めないよう、4 文字以上の行だけを見る。見積もりで、実機では測っていない
        lineText.count >= 4 && !chatTexts.contains { $0.contains(lineText) }
    }
    // 2 つ: キーボードは開いた時に、返信案 3 つと直前の発言の翻訳が同時に見える高さにしてある (Shared/KeyboardView.swift) ため、
    // キーボードが映っていれば 2 つ以上の文が映る。1 つだけの一致は、チャットの発言との偶然の一致として扱う
    return !shownTexts.isEmpty
        && shownTexts.filter { shownText in lineTexts.contains { shownText.contains($0) } }.count >= min(2, shownTexts.count)
}

/// 文から空白と改行を取り除いて返す。文字の読み取りは、行の折り返しや文字の間に空白を入れることがあるため、比べる前にそろえる
private func removingWhitespaces(text: String) -> String {
    text.filter { !$0.isWhitespace }
}

/// 読み取りの段のエラーを、診断の記録に残す文にして返す。この関数は、画面から読んだ文字を文に足さない
/// (システムのエラーの説明はそのまま使う。そこに画面の文字が含まれないかは確かめていない)。
/// このアプリが定義したエラー (ChatReadingError・FrameImageConversionError) は、エラーの名前と値 (言語・結果のコード・画素の形式)、
/// ほかのエラーは、エラーのドメイン・コード・説明にする
nonisolated func screenReadingFailureDescription(error: any Error) -> String {
    switch error {
    case let chatReadingError as ChatReadingError:
        "ChatReadingError.\(chatReadingError)"
    case let conversionError as FrameImageConversionError:
        "FrameImageConversionError status=\(conversionError.status) pixelFormat=\(conversionError.pixelFormat)"
    default:
        screenCaptureFailureDescription(error: error)
    }
}
