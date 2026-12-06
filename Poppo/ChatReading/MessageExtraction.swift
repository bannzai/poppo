import CoreGraphics
import Foundation

/// 読み取った文字から抜き出した 1 つの発言
nonisolated struct ExtractedMessage: Sendable {
    /// 発言の文。複数の行にわたる発言は改行でつなぐ
    let text: String
    /// 利用者自身の発言か。右に寄った吹き出しの発言を利用者のものとして扱う
    let isFromUser: Bool
}

/// 画像から読んだ行を、チャットの発言にまとめる。画面の上から下の順に、発言ごとに 1 つ返す。
/// 次の行は発言に含めない: 上下のバーと入力欄にあたる帯の行、キーボードとそのすぐ上の入力欄の行、時刻だけの行、既読の印、スレッドの返信の数、
/// 編集済みの印、文字として読まれたアイコン、画面の中央に 1 行だけある行 (日付の区切り等)、吹き出しの上の名前だけの行。
/// 同じ段に横に並ぶ行 (名前と、その右の時刻) は 1 行につなぎ、下に続く本文と 1 つの発言にする。
/// 名前と時刻の見出しで発言が始まる画面 (Slack・Discord) では、見出しごとに発言を分け、本文の無い見出し (同じ名前の見出しが、本文付きで画面にあるもの) と、
/// 上のバーに見出しが隠れた先頭の発言 (同じ名前の見出しが画面に 2 つ以上ある時だけ) は返さない。
/// アプリのアイコンが並ぶ画面 (ホーム画面) と、トークの一覧の画面は、チャットの画面でないとみなして発言を 1 つも返さない。
/// 利用者自身の発言は左右の位置で見分けるため、全員の発言が左に並ぶ画面 (Slack・Discord) では、すべて相手の発言として返す
nonisolated func extractMessages(lines: [RecognizedTextLine]) -> [ExtractedMessage] {
    let chatAreaLines = linesAboveKeyboard(lines: lines).filter { isInsideChatArea(line: $0) }
    guard !showsIconGrid(lines: chatAreaLines), !showsConversationList(lines: chatAreaLines) else {
        return []
    }
    let timeOnlyLines = chatAreaLines.filter { isTimeOnly(text: $0.text) }
    let messageLines = linesJoinedInSameRow(
        lines: chatAreaLines.filter {
            !isTimeOnly(text: $0.text) && !isReadReceipt(line: $0, lines: chatAreaLines) && !isThreadReplyCount(text: $0.text)
                && !isIcon(line: $0, lines: chatAreaLines)
        }
        .compactMap { lineRemovingEditedMark(line: $0) }
    )
    .sorted { $0.boundingBox.minY < $1.boundingBox.minY }
    let headingLinesWithBody = speakerHeadingLinesWithBody(lines: messageLines, timeOnlyLines: timeOnlyLines)
    let headingLeftEdge = speakerHeadingLeftEdge(headingLinesWithBody: headingLinesWithBody)
    let headingNames = Set(headingLinesWithBody.map { speakerHeadingName(line: $0) })
    return messagesRemovingSpeakerNameLabels(
        messages: messagesRemovingHeadingLeftovers(
            messages: messageLines.reduce(into: [[RecognizedTextLine]]()) { messages, line in
                if let previousLines = messages.last, let previousLine = previousLines.last,
                    headingLeftEdge == nil
                        ? continuesMessage(previousLine: previousLine, line: line)
                        : !isSpeakerHeading(line: line, timeOnlyLines: timeOnlyLines, headingNames: headingNames)
                            && (continuesMessage(previousLine: previousLine, line: line)
                                || previousLines.count == 1
                                    && isSpeakerHeading(line: previousLine, timeOnlyLines: timeOnlyLines, headingNames: headingNames)
                                    && followsSpeakerHeading(headingLine: previousLine, line: line))
                {
                    messages[messages.count - 1].append(line)
                } else {
                    messages.append([line])
                }
            }
            // 中央にあるかは、段をつなぎ発言にまとめた後で見る: 名前の右の時刻や、右に寄った吹き出しの短い 2 行目は、
            // その行だけを見ると中央に来ることがあるため (見本の「hoy a las 18:15」の中心のずれは 0.3% 以内だった。CI の実測は isCentered(line:) のコメント)
            .filter { !($0.count == 1 && isCentered(line: $0[0])) },
            headingLeftEdge: headingLeftEdge,
            timeOnlyLines: timeOnlyLines,
            headingNames: headingNames
        )
    )
    .map { ExtractedMessage(text: $0.map(\.text).joined(separator: "\n"), isFromUser: isShiftedRight(lines: $0)) }
}

/// 発言の並ぶ範囲の上端 (画像の高さを 1 とした位置)。これより上はステータスバーとナビゲーションバー (相手やチャンネルの名前) の段
// 0.12: ステータスバーとナビゲーションバーを発言に混ぜないため。iPhone の画面の高さ (約 870pt) に対する
// 上のバーの高さ (約 100pt) からの見積もりで、実際のスクリーンショットでは測っていない
nonisolated let chatAreaTopEdge: CGFloat = 0.12

/// 行が、発言の並ぶ範囲 (上のバーと下の入力欄を除いた範囲) に収まっているか
nonisolated func isInsideChatArea(line: RecognizedTextLine) -> Bool {
    // 下の 0.9: 入力欄の文言 (「メッセージを入力」等) を最後の発言として読まないため。
    // iPhone の画面の高さ (約 870pt) に対する入力欄の高さ (約 85pt) からの見積もりで、実際のスクリーンショットでは測っていない
    line.boundingBox.minY >= chatAreaTopEdge && line.boundingBox.maxY <= 0.9
}

/// 文字が時刻だけ (例: 「10:42」「10:42 AM」「午後3:41」) か。発言の横や下に出る送信時刻を発言に含めないために使う
nonisolated func isTimeOnly(text: String) -> Bool {
    text.trimmingCharacters(in: .whitespaces).wholeMatch(of: #/((午前|午後)\s?)?\d{1,2}:\d{2}(\s?[AaPp][Mm])?/#) != nil
}

/// 行が既読の印 (「既読」「既読 2」「Read」「Leído」「Lu」) か。利用者の吹き出しの横に出る既読の印を発言に含めないために使う。
/// 「既読」は文字だけで見分ける。「Read」「Leído」「Lu」は 1 語の発言や名前にもなるため、すぐ右に、より高い行 (吹き出しの文) がある時だけ既読の印とみなす。
/// lines は、右の行を探す範囲 (発言の並ぶ範囲の、時刻だけの行を含むすべての行)
private nonisolated func isReadReceipt(line: RecognizedTextLine, lines: [RecognizedTextLine]) -> Bool {
    if line.text.trimmingCharacters(in: .whitespaces).wholeMatch(of: #/既読(\s?\d+)?/#) != nil {
        return true
    }
    // アクセント記号と大文字小文字の違いを無くして比べる: Vision は「Leído」を「Leido」と読むことがある
    // (試すケースの録画の実測: https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-scroll-bubble-green-spanish.mp4)
    guard
        line.text.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .wholeMatch(of: #/(read|leido|lu)(\s?\d+)?/#) != nil
    else {
        return false
    }
    return lines.contains { rightLine in
        // 右の行の上下の範囲に既読の印の中心が入ることを見る: 既読の印は吹き出しの最後の行の下端にそろい、行の中心どうしは continuesRow の許す幅よりずれることがあるため。
        // 左右の間は continuesRow と同じ範囲 (実測では、既読の印と吹き出しの行の間は画面の幅の 3.6〜4.1%)。
        // 高さ: 既読の印の文字は吹き出しの文より小さい (実測では 0.011〜0.014 と 0.017〜0.025)。同じ大きさで横に並ぶ語を既読の印としないため。
        // 実測は試すケースの録画を Vision で読んだ行 ( https://github.com/bannzai/poppo/actions/runs/47616081332 )
        !isTimeOnly(text: rightLine.text) && rightLine.boundingBox.height > line.boundingBox.height
            && (rightLine.boundingBox.minY...rightLine.boundingBox.maxY).contains(line.boundingBox.midY)
            && continuesRowHorizontally(leftLine: line, line: rightLine)
    }
}

/// 文字がスレッドの返信の数だけ (例: 「3 replies」「1 reply」「3 respuestas」「3 réponses」「3件の返信」) か。発言の下に出る返信の数を発言の最後の行にしないために使う。
/// 位置では見分けない: 返信の数は本文と左端がそろい、行間も本文の行と変わらないため
private nonisolated func isThreadReplyCount(text: String) -> Bool {
    text.trimmingCharacters(in: .whitespaces).wholeMatch(of: #/\d+\s?(repl(y|ies)|respuestas?|réponses?|件の返信)/#.ignoresCase()) != nil
}

/// 行の末尾の編集済みの印 (「(edited)」「(editado)」「(modifié)」「（編集済み）」) を除いた行を返す。印だけの行は nil を返す。
/// 編集済みの印は本文の最後の行の末尾か、次の行に出て、発言の文ではないため
private nonisolated func lineRemovingEditedMark(line: RecognizedTextLine) -> RecognizedTextLine? {
    let text = line.text.replacing(#/\s*[(（](edited|editado|modifié|編集済み)[)）]\s*$/#.ignoresCase(), with: "")
    return text.isEmpty ? nil : RecognizedTextLine(text: text, boundingBox: line.boundingBox)
}

/// 行が、文字として読まれたアイコンか。Vision は名前の左の丸いアイコンを「●」「C」のような 1〜2 文字の行として返すことがあり、
/// 名前の行とつながって見出しを壊すため、発言に含めない。lines は、右の行を探す範囲
private nonisolated func isIcon(line: RecognizedTextLine, lines: [RecognizedTextLine]) -> Bool {
    // 2 文字: 読まれたアイコンは「●」「C」「（）」のように 2 文字までだった。
    // 1.8: アイコンの枠の高さは 0.047〜0.056、すぐ右の名前の行は 0.020〜0.022 で、2.1 倍以上あった。同じ大きさで並ぶ 1〜2 文字の語を除かないための値。
    // どちらも試すケースの録画を Vision で読んだ実測 ( https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-scroll-thread-dark-japanese.mp4)
    line.text.trimmingCharacters(in: .whitespaces).count <= 2
        && lines.contains { rightLine in
            // 時刻だけの行は比べない: 「Hi」のような短い吹き出しの右に小さな送信時刻が出る画面で、吹き出しの文をアイコンとみなさないため
            !isTimeOnly(text: rightLine.text) && rightLine.boundingBox.height * 1.8 <= line.boundingBox.height
                && (line.boundingBox.minY...line.boundingBox.maxY).contains(rightLine.boundingBox.midY)
                && continuesRowHorizontally(leftLine: line, line: rightLine)
        }
}

/// 行が、画面の左右の中央にあるか。日付の区切り (「Today」「今日」) のように、発言の並びの外に置かれる行を発言に含めないために使う
private nonisolated func isCentered(line: RecognizedTextLine) -> Bool {
    // 0.02: 中央に置かれた行の枠の中心は画面の中央に来るため、文字認識の枠のぶれとして画面の幅の 2% までを中央とみなす。
    // 0.25: 発言は左 (アイコンの右。左の余白は約 15%) か右 (右端の近くまで届く) から始まり、左の余白が 25% 以上で中心が中央に来ることは無いため。
    // 画面の幅いっぱいに近い発言の行 (左の余白が小さく、中心がたまたま中央に近い) を除かないための値。
    // どちらも見本の画像の元の HTML (documents/design/chat-screen-samples/) の配置からの見積もり。
    // 見本の画像を Vision で読んだ実測では、日付の区切り 2 つの中心のずれは 0.3% 以内、1 行だけの発言で左の余白が 25% 以上のものの中心のずれは 12% 以上だった
    // (CI の実測: https://github.com/bannzai/poppo/actions/runs/45587820896 )
    abs(line.boundingBox.midX - 0.5) <= 0.02 && line.boundingBox.minX >= 0.25
}

/// 同じ段に横に並ぶ行を、左から順に空白でつないだ 1 行にまとめて返す。ほかの行はそのまま返す。
/// 名前の右に時刻が小さく出る画面 (Discord) で、Vision が名前と時刻を別の行として返しても、見出しの 1 行として扱うために使う
private nonisolated func linesJoinedInSameRow(lines: [RecognizedTextLine]) -> [RecognizedTextLine] {
    lines
        .sorted { $0.boundingBox.minX < $1.boundingBox.minX }
        .reduce(into: [RecognizedTextLine]()) { joinedLines, line in
            if let index = joinedLines.firstIndex(where: { continuesRow(leftLine: $0, line: line) }) {
                joinedLines[index] = RecognizedTextLine(
                    text: joinedLines[index].text + " " + line.text,
                    boundingBox: joinedLines[index].boundingBox.union(line.boundingBox)
                )
            } else {
                joinedLines.append(line)
            }
        }
}

/// 行が、左にある行と同じ段の続き (すぐ右に並ぶ) か
nonisolated func continuesRow(leftLine: RecognizedTextLine, line: RecognizedTextLine) -> Bool {
    // 0.5: 名前と時刻は文字の大きさが違っても同じ段に並び、枠の上下の中心が近い。次の段の行は中心が行の高さ以上ずれるため、
    // 低い方の行の高さの半分までを同じ段とみなす。
    // 0.06: 名前と時刻の間は空白 1〜2 文字ぶん (見本の HTML では 8px の余白と空白 1 文字で約 12px、画面の幅の約 3%)。枠のぶれを見て 2 倍までを続きとみなす。
    // 左右に分かれた吹き出しのように、離れて並ぶ行をつながないための値。
    // -0.02: 枠のぶれで隣の行と少し重なっても続きとみなす。大きく重なる行 (別の段の行) はつながない。
    // どれも見本の画像の元の HTML (documents/design/chat-screen-samples/) の配置からの見積もり。
    // 見本の画像を Vision で読んだ実測では、名前と時刻の 4 組の間は -0.5%〜2.3%、上下の中心のずれは低い方の行の高さの 15% 以内だった
    // (CI の実測: https://github.com/bannzai/poppo/actions/runs/45587820896 )
    isInSameRow(line: leftLine, otherLine: line) && continuesRowHorizontally(leftLine: leftLine, line: line)
}

/// 2 つの行が同じ段にあるか (上下の中心が近いか)。値の根拠は continuesRow(leftLine:line:) のコメント
private nonisolated func isInSameRow(line: RecognizedTextLine, otherLine: RecognizedTextLine) -> Bool {
    abs(otherLine.boundingBox.midY - line.boundingBox.midY) <= 0.5 * min(line.boundingBox.height, otherLine.boundingBox.height)
}

/// 行が、左にある行のすぐ右から始まるか (上下の位置は見ない)。値の根拠は continuesRow(leftLine:line:) のコメント
private nonisolated func continuesRowHorizontally(leftLine: RecognizedTextLine, line: RecognizedTextLine) -> Bool {
    (-0.02...0.06).contains(line.boundingBox.minX - leftLine.boundingBox.maxX)
}

/// 上下に続く 2 行が、同じ発言の続きか
nonisolated func continuesMessage(previousLine: RecognizedTextLine, line: RecognizedTextLine) -> Bool {
    // 0.75: 同じ発言の中の行間は行の高さより十分小さく、発言の間は吹き出しの余白ぶん (行の高さと同じくらい) 空くため、その間の値で分ける。
    // 0.04: 同じ発言の行は左端がそろうため、文字認識の枠のぶれとして画面の幅の 4% までを同じ左端とみなす。
    // どちらも見積もりで、実際のスクリーンショットでは測っていない
    line.boundingBox.minY - previousLine.boundingBox.maxY <= 0.75 * min(previousLine.boundingBox.height, line.boundingBox.height)
        && isSameLeftEdge(leftEdge: previousLine.boundingBox.minX, otherLeftEdge: line.boundingBox.minX)
}

/// 2 つの左端 (画像の幅を 1 とした位置) が、同じ左端とみなせるか。値の根拠は continuesMessage(previousLine:line:) のコメント
private nonisolated func isSameLeftEdge(leftEdge: CGFloat, otherLeftEdge: CGFloat) -> Bool {
    abs(otherLeftEdge - leftEdge) <= 0.04
}

/// 1 つの発言の行が、画面の右に寄っているか。吹き出しで並ぶチャットでは、利用者自身の発言が右に寄る
nonisolated func isShiftedRight(lines: [RecognizedTextLine]) -> Bool {
    guard let minX = lines.map(\.boundingBox.minX).min(), let maxX = lines.map(\.boundingBox.maxX).max() else {
        return false
    }
    // 0.2: 右に寄った吹き出しは左に画面の幅の 2 割以上の余白を持つ。アイコンの右から始まる左寄せの発言 (左の余白は約 15%) と分けるための値。
    // 0.1: 左右の余白が同じくらいの行 (中央から少しずれて、中央の行として除かれなかった行) を利用者の発言にしないため、左の余白が右より 1 割以上大きいことも求める。
    // どちらも見積もりで、実際のスクリーンショットでは測っていない
    return minX >= 0.2 && minX - (1 - maxX) >= 0.1
}

/// 同じ段にある行ごとにまとめて返す。段は上から下の順、段の中の行は左から右の順
private nonisolated func rows(lines: [RecognizedTextLine]) -> [[RecognizedTextLine]] {
    lines
        .sorted { $0.boundingBox.midY < $1.boundingBox.midY }
        .reduce(into: [[RecognizedTextLine]]()) { rows, line in
            if let index = rows.firstIndex(where: { isInSameRow(line: $0[0], otherLine: line) }) {
                rows[index].append(line)
            } else {
                rows.append([line])
            }
        }
        .map { $0.sorted { $0.boundingBox.minX < $1.boundingBox.minX } }
}

/// キーボードが映っている時、キーボードとそのすぐ上の入力欄より上にある行だけを返す。映っていない時は lines をそのまま返す。
/// キーボードが出ると入力欄が画面の中ほどまで上がり、isInsideChatArea(line:) の下端では入力欄の文とキーを除けないため
private nonisolated func linesAboveKeyboard(lines: [RecognizedTextLine]) -> [RecognizedTextLine] {
    let keyRowTopEdges = rows(lines: lines).filter { isKeyRow(row: $0) }.map { $0[0].boundingBox.minY }
    // 2 段: キーの段が 1 つだけ見つかった画面 (1 文字の語が横に並んだ発言) をキーボードとみなさないため
    guard keyRowTopEdges.count >= 2 else {
        return lines
    }
    // キーの段の間隔は、一番下の 2 段から求める: キーボードは画面の下にあり、上の方にある 1 文字の語が並んだ発言 (「A B C」) をキーの段として
    // 間隔の計算に混ぜないため
    let keyRowPitch = keyRowTopEdges[keyRowTopEdges.count - 1] - keyRowTopEdges[keyRowTopEdges.count - 2]
    // キーの段の間隔 2 つぶん上までを除く: キーの 1 段目の上には、変換の候補の段と入力欄がキーの段とほぼ同じ間隔で並ぶ。
    // 実測では、キーの段の間隔は 0.0625、1 段目の上端は 0.688、変換の候補は 0.623、入力欄の文は 0.569、最後の発言の下端は 0.536 以下で、
    // 除く範囲の上端は 0.562〜0.563 になった (試すケースの録画を Vision で読んだ行: https://github.com/bannzai/poppo/actions/runs/47616081332 の
    // capture-video-case-keyboard-scroll-*.mp4 の 4 本)
    return lines.filter {
        $0.boundingBox.maxY <= keyboardTopEdge(keyRowTopEdges: keyRowTopEdges, keyRowPitch: keyRowPitch) - 2 * keyRowPitch
    }
}

/// キーボードの一番上のキーの段の上端 (画像の高さを 1 とした位置) を返す。一番下のキーの段から上へ、同じ間隔 (keyRowPitch) で並ぶ段をたどり、
/// 間隔が合わなくなった所で止める (それより上の段は、1 文字の語が並んだ発言とみなす)。keyRowTopEdges は、上から下に並んだキーの段の上端で、1 つ以上ある
private nonisolated func keyboardTopEdge(keyRowTopEdges: [CGFloat], keyRowPitch: CGFloat) -> CGFloat {
    zip(keyRowTopEdges.reversed(), keyRowTopEdges.reversed().dropFirst())
        // 0.25: 実測では、キーの段の間隔はどの段の間も 0.0625 で、ずれは 0.001 以内だった (linesAboveKeyboard(lines:) のコメントの 4 本)。
        // Vision の枠のぶれを見て広めにとり、段が 1 つ抜けた間隔 (2 倍) や、離れた発言との間隔を同じ間隔とみなさないための値
        .prefix { lowerRowTopEdge, upperRowTopEdge in abs((lowerRowTopEdge - upperRowTopEdge) - keyRowPitch) <= 0.25 * keyRowPitch }
        .last?.1 ?? keyRowTopEdges[keyRowTopEdges.count - 1]
}

/// 同じ段の行が、キーボードのキーの段か。Vision はキーを「Q」「W」のような 1 文字の行か、「V B N M」のように空白で区切った 1 行として返す
private nonisolated func isKeyRow(row: [RecognizedTextLine]) -> Bool {
    let words = row.flatMap { $0.text.split(separator: " ") }
    let keyCount = words.count { $0.count == 1 && $0.allSatisfy(\.isLetter) }
    // 3 つ: 「I」「a」のような 1 文字の語が 1〜2 つ入った発言の行をキーの段とみなさないため。
    // 半分より多い: 読み落としや読み違い (「123」「return」や記号) が混ざってもキーの段とみなし、1 文字の語を含む文をキーの段とみなさないため。
    // 実測では、キーの段は 4〜9 個の 1 文字の語と、0〜1 個のほかの語でできていた (linesAboveKeyboard(lines:) のコメントの 4 本)
    return keyCount >= 3 && keyCount * 2 > words.count
}

/// 行が、アプリのアイコンの名前が格子に並ぶ画面 (ホーム画面) のものか。チャットでない画面の文字を発言として返さないために使う
private nonisolated func showsIconGrid(lines: [RecognizedTextLine]) -> Bool {
    // 4 つ: iPhone のホーム画面は 1 段に 4 つのアイコンが並ぶ。
    // continuesRow の許す間より離れていること: 1 つの文が分かれて読まれた行を、別々のアイコンの名前とみなさないため
    let iconNameRows = rows(lines: lines).filter { row in
        row.count >= 4 && zip(row, row.dropFirst()).allSatisfy { !continuesRowHorizontally(leftLine: $0, line: $1) && $1.boundingBox.minX > $0.boundingBox.maxX }
    }
    return iconNameRows.indices.contains { index in
        iconNameRows[(index + 1)...].contains { otherRow in
            // 0.03: 格子に並ぶ名前は、段が違っても列ごとに中心がそろう。実測では、3 段 4 列の名前の中心のずれは列ごとに画面の幅の 0.5% 以内で、
            // 隣の列の中心とは 20% 以上離れていた (試すケースの録画を Vision で読んだ行: https://github.com/bannzai/poppo/actions/runs/47616081332 の
            // capture-video-case-home-english.mp4)。文字の長さの違いによる枠のぶれを見て広めにとった値
            otherRow.count == iconNameRows[index].count
                && zip(iconNameRows[index], otherRow).allSatisfy { abs($0.boundingBox.midX - $1.boundingBox.midX) <= 0.03 }
        }
    }
}

/// 行が、トークの一覧の画面 (相手の名前の右端に時刻や日付があり、下に最後の発言が 1〜2 行だけ出る項目が並ぶ) のものか。
/// チャットでない画面の文字を発言として返さないために使う
private nonisolated func showsConversationList(lines: [RecognizedTextLine]) -> Bool {
    let entries = lines.compactMap { nameLine in
        conversationListDateLine(nameLine: nameLine, lines: lines).map { (nameLine: nameLine, dateLine: $0) }
    }
    // 3 つ: 画面に項目が 1〜2 つだけ見つかった時は、発言の横の時刻がたまたま右端に来たチャットの画面かもしれないため
    return entries.count >= 3 && isAlignedInConversationList(edges: entries.map(\.nameLine.boundingBox.minX))
        && isAlignedInConversationList(edges: entries.map(\.dateLine.boundingBox.maxX))
}

/// 行がトークの一覧の項目の名前の行なら、同じ段の右端にある時刻や日付の行を返す。そうでなければ nil を返す。
/// 名前の行は項目の最初の行で、下に最後の発言の行が続き、上には続く行が無い。lines は、発言の並ぶ範囲の行
private nonisolated func conversationListDateLine(nameLine: RecognizedTextLine, lines: [RecognizedTextLine]) -> RecognizedTextLine? {
    guard lines.contains(where: { $0.boundingBox.minY > nameLine.boundingBox.minY && continuesMessage(previousLine: nameLine, line: $0) }),
        !lines.contains(where: { $0.boundingBox.minY < nameLine.boundingBox.minY && continuesMessage(previousLine: $0, line: nameLine) })
    else {
        return nil
    }
    return lines.first { dateLine in
        // 0.9: 時刻や日付は画面の右端に寄せて置かれる。実測では右端は 0.963 だった。吹き出しの横の送信時刻 (実測では右端は 0.897 以下) と分けるための値。
        // continuesRow の許す間より離れていること: 名前のすぐ右に時刻が出る見出し (Slack・Discord) を項目とみなさないため。
        // 実測は試すケースの録画を Vision で読んだ行 ( https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-case-chat-list-english.mp4 と
        // capture-video-case-group-bubble-group-english.mp4)
        isInSameRow(line: nameLine, otherLine: dateLine) && dateLine.boundingBox.maxX >= 0.9
            && dateLine.boundingBox.minX > nameLine.boundingBox.maxX && !continuesRowHorizontally(leftLine: nameLine, line: dateLine)
    }
}

/// トークの一覧の項目の端 (名前の左端か、時刻や日付の右端。画像の幅を 1 とした位置) がそろっているか
private nonisolated func isAlignedInConversationList(edges: [CGFloat]) -> Bool {
    guard let minEdge = edges.min(), let maxEdge = edges.max() else {
        return false
    }
    // 0.02: 項目の名前は左端が、時刻や日付は右端がそろう。実測では、6 つの項目の名前の左端は 0.192〜0.206、日付の右端はどれも 0.963 だった
    // (試すケースの録画を Vision で読んだ行: https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-case-chat-list-english.mp4)
    return maxEdge - minEdge <= 0.02
}

/// 行が、発言した人の名前と時刻の見出し (「Alice 10:42 AM」「luna_verde hoy a las 18:05」) の形か。
/// 時刻で終わり、その前に文字がある行と、同じ段のすぐ右に時刻だけの行がある行を見出しの形とみなす。
/// 時刻で終わる本文 (「See you at 10:30」) も見出しの形になるため、見出しとして扱うかは isSpeakerHeading(line:timeOnlyLines:headingNames:) が決める。
/// timeOnlyLines は、発言の並ぶ範囲の時刻だけの行
private nonisolated func hasSpeakerHeadingForm(line: RecognizedTextLine, timeOnlyLines: [RecognizedTextLine]) -> Bool {
    // 行の途中から後ろが時刻だけかを見る: Vision は「今日 18:07」の空白を落として「今日18:07」と読むことがあり、空白で区切った語では見分けられないため
    // (実測: https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-scroll-thread-dark-japanese.mp4)
    line.text.indices.dropFirst().contains { isTimeOnly(text: String(line.text[$0...])) }
        || timeOnlyLines.contains { continuesRow(leftLine: line, line: $0) }
}

/// 見出しの形の行の、時刻より前の文字 (発言した人の名前と、「今日」「Today at」のような日付の語) から空白を除いたものを返す。
/// 同じ人の見出しどうしを比べるために使う。空白を除くのは、Vision が同じ見出しの空白を読んだり落としたりするため。
/// 時刻が別の行として読まれた見出し (行の文字が時刻で終わらない) では、行の文字の全体から空白を除いたものを返す
private nonisolated func speakerHeadingName(line: RecognizedTextLine) -> String {
    String(line.text[..<(line.text.indices.dropFirst().first { isTimeOnly(text: String(line.text[$0...])) } ?? line.text.endIndex)])
        .filter { !$0.isWhitespace }
}

/// 見出しの形の行のうち、すぐ下に見出しの形でない行 (本文) が続くものを返す。
/// lines は、段をつないで上から下に並べた行。timeOnlyLines は、発言の並ぶ範囲の時刻だけの行
private nonisolated func speakerHeadingLinesWithBody(lines: [RecognizedTextLine], timeOnlyLines: [RecognizedTextLine]) -> [RecognizedTextLine] {
    zip(lines, lines.dropFirst())
        .filter { headingLine, bodyLine in
            hasSpeakerHeadingForm(line: headingLine, timeOnlyLines: timeOnlyLines) && !hasSpeakerHeadingForm(line: bodyLine, timeOnlyLines: timeOnlyLines)
                && (continuesMessage(previousLine: headingLine, line: bodyLine) || followsSpeakerHeading(headingLine: headingLine, line: bodyLine))
        }
        .map(\.0)
}

/// 名前と時刻の見出しで発言が始まる画面 (Slack・Discord) なら、見出しの左端 (画像の幅を 1 とした位置) を返す。そうでない画面では nil を返す。
/// 下に本文が続く見出しの形の行 (headingLinesWithBody) が、同じ左端に 2 つ以上ある画面を、見出しで発言が始まる画面とみなす
private nonisolated func speakerHeadingLeftEdge(headingLinesWithBody: [RecognizedTextLine]) -> CGFloat? {
    // 2 つ以上: 吹き出しの画面で、時刻で終わる発言の行 (「See you at 10:30」) が 1 つあっても、見出しで始まる画面とみなさないため
    guard
        headingLinesWithBody.indices.contains(where: { index in
            headingLinesWithBody[(index + 1)...].contains {
                isSameLeftEdge(leftEdge: headingLinesWithBody[index].boundingBox.minX, otherLeftEdge: $0.boundingBox.minX)
            }
        })
    else {
        return nil
    }
    return headingLinesWithBody.map(\.boundingBox.minX).min()
}

/// 見出しで発言が始まる画面で、行を発言の見出しとして扱うか。見出しの形で、時刻より前の文字が、下に本文が続く見出しのどれか (headingNames) と同じ行を見出しとして扱う。
/// 本文の最後の行が時刻で終わる時 (「tomorrow at 10:30」) に、その行を見出しとみなして発言から切り離さないため。
/// 時刻で終わる行が本文の途中にあり、下に本文が続く時は、その行自身が headingNames に入るため見出しとして扱われ、発言がそこで分かれる (見分ける手がかりが無い)
private nonisolated func isSpeakerHeading(line: RecognizedTextLine, timeOnlyLines: [RecognizedTextLine], headingNames: Set<String>) -> Bool {
    hasSpeakerHeadingForm(line: line, timeOnlyLines: timeOnlyLines) && headingNames.contains(speakerHeadingName(line: line))
}

/// 行が、見出しの行のすぐ下に続く本文の最初の行か。見出しで発言が始まる画面で、continuesMessage(previousLine:line:) が続きとみなさない行を見出しにつなぐために使う
private nonisolated func followsSpeakerHeading(headingLine: RecognizedTextLine, line: RecognizedTextLine) -> Bool {
    // 1.0: 見出しの文字は本文より小さく、Vision の枠も低くなるため、見出しと本文の間は continuesMessage の 0.75 を超えることがある。
    // 実測では、見出しとその下の行の間は低い方の行の高さの 0.81 倍までで、その次に広い間 (リアクションだけの発言の見出しと、次の発言の見出しの間) は 1.74 倍だった
    // (試すケースの録画を Vision で読んだ行 920 組: https://github.com/bannzai/poppo/actions/runs/47616081332 )
    line.boundingBox.minY - headingLine.boundingBox.maxY <= 1.0 * min(headingLine.boundingBox.height, line.boundingBox.height)
        && isSameLeftEdge(leftEdge: headingLine.boundingBox.minX, otherLeftEdge: line.boundingBox.minX)
}

/// 見出しで発言が始まる画面 (headingLeftEdge が nil でない) で、本文の無い見出しだけの発言と、上のバーに見出しが隠れた先頭の発言を除いて返す。
/// 本文の無い見出しは、文字として読めない発言 (リアクション・画像) の見出しか、本文が下の端の外にある発言の見出しで、翻訳する文が無い。
/// 見出しの無い先頭の発言は、始まりが上のバーに隠れていて、文の途中からしか読めていない。先頭の発言を除くのは、同じ名前の見出しが画面に 2 つ以上ある時だけにする。
/// headingLeftEdge が nil の時は messages をそのまま返す。messages は上から下に並んだ発言ごとの行。headingNames は、下に本文が続く見出しの、時刻より前の文字
private nonisolated func messagesRemovingHeadingLeftovers(
    messages: [[RecognizedTextLine]],
    headingLeftEdge: CGFloat?,
    timeOnlyLines: [RecognizedTextLine],
    headingNames: Set<String>
) -> [[RecognizedTextLine]] {
    guard let headingLeftEdge else {
        return messages
    }
    let messagesWithBody = messages.filter {
        !($0.count == 1 && isSpeakerHeading(line: $0[0], timeOnlyLines: timeOnlyLines, headingNames: headingNames)
            && isSameLeftEdge(leftEdge: headingLeftEdge, otherLeftEdge: $0[0].boundingBox.minX))
    }
    guard let firstLine = messagesWithBody.first?.first, !isSpeakerHeading(line: firstLine, timeOnlyLines: timeOnlyLines, headingNames: headingNames),
        isSameLeftEdge(leftEdge: headingLeftEdge, otherLeftEdge: firstLine.boundingBox.minX),
        // 同じ名前の見出しが 2 つ以上ある画面だけ: 吹き出しの画面で、時刻で終わる 1 行目を持つ発言 (「Lets meet at 10:30」「Lunch at 12:00」) が 2 つあると
        // 見出しで始まる画面とみなされ、全体が見えている先頭の吹き出しを除いてしまうため。同じ人の見出しは時刻より前の文字が同じになり、
        // 時刻で終わる本文の行どうしで同じになることは少ない。試すケースの録画 51 本では、この条件を足しても結果は変わらなかった
        // (Vision で読んだ行: https://github.com/bannzai/poppo/actions/runs/47616081332 )
        headingNames.contains(where: { headingName in
            messages.joined().count { hasSpeakerHeadingForm(line: $0, timeOnlyLines: timeOnlyLines) && speakerHeadingName(line: $0) == headingName } >= 2
        }),
        // 1.5: 見出しが上のバーに隠れた発言の、見えている最初の行は、発言の並ぶ範囲の上端から 1 行と行間ぶんより下には来ない。
        // 画面の途中にある、見出しの無い発言 (同じ人が続けて書いた発言) を除かないための値で、実際のスクリーンショットでは測っていない
        firstLine.boundingBox.minY - chatAreaTopEdge <= 1.5 * firstLine.boundingBox.height
    else {
        return messagesWithBody
    }
    return Array(messagesWithBody.dropFirst())
}

/// 吹き出しの上に出る、発言した人の名前だけの行 (グループのチャットで相手の吹き出しの上に小さく出る) を除いて返す。messages は上から下に並んだ発言ごとの行。
/// 1 行だけの発言のうち、すぐ下の発言が少し右から始まるものを名前の行の候補とし、候補が同じ左端に 2 つ以上ある時だけ除く
/// (1 つだけの時は、たまたま左端がずれて読まれた 1 行の発言かもしれないため残す)
private nonisolated func messagesRemovingSpeakerNameLabels(messages: [[RecognizedTextLine]]) -> [[RecognizedTextLine]] {
    let labelIndices = messages.indices.dropLast().filter { index in
        // 0.015〜0.04: 名前の行は吹き出しの枠の左端に、吹き出しの文は枠の内側の余白ぶん右に置かれる。実測では文の左端は名前より画面の幅の 1.8〜2.7% 右で、
        // 同じ側の吹き出しの文どうしの左端のずれは 1% 以内だった。
        // 2.0: 名前の行と吹き出しの文の間は、実測では低い方の行の高さの 1.3〜1.6 倍だった。離れた発言を名前の行の下の吹き出しとみなさないための値。
        // 実測は試すケースの録画を Vision で読んだ行 ( https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-case-group-bubble-group-*.mp4 の 4 本)
        messages[index].count == 1
            && (0.015...0.04).contains(messages[index + 1][0].boundingBox.minX - messages[index][0].boundingBox.minX)
            && (0...2.0 * min(messages[index][0].boundingBox.height, messages[index + 1][0].boundingBox.height))
                .contains(messages[index + 1][0].boundingBox.minY - messages[index][0].boundingBox.maxY)
    }
    guard
        labelIndices.contains(where: { index in
            labelIndices.contains {
                // 0.01: 名前の行は吹き出しの枠の左端にそろう。実測では名前の行の左端のずれは画面の幅の 0.4% 以内だった (上の 4 本)
                $0 > index && abs(messages[$0][0].boundingBox.minX - messages[index][0].boundingBox.minX) <= 0.01
            }
        })
    else {
        return messages
    }
    return messages.indices.filter { !labelIndices.contains($0) }.map { messages[$0] }
}
