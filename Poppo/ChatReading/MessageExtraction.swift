import CoreGraphics
import Foundation

/// 読み取った文字から抜き出した 1 つの発言
nonisolated struct ExtractedMessage: Sendable, Equatable {
    /// 発言の文。複数の行にわたる発言は改行でつなぐ
    let text: String
    /// 利用者自身の発言か。右に寄った吹き出しの発言を利用者のものとして扱う
    let isFromUser: Bool
    /// 発言した人の名前。画面から読んだままの文字 (Vision の読み違えも直さない)。名前を画面から読めなかった発言は nil。
    /// 名前と時刻の見出しで始まる発言は見出しの名前、吹き出しの上の名前だけの行 (グループのトーク) の下の吹き出しはその行の名前。
    /// 見出しは text にも残る (見出しを本文と取り違えた時に、本文が名前に移って翻訳から消えないため)
    // nil: 名前を読まない画面と、名前を持たない作り方 (テストの発言) の既定。memberwise initializer で省けるよう var にする
    var speakerName: String? = nil
}

/// 画像から読んだ行を、チャットの発言にまとめる。画面の上から下の順に、発言ごとに 1 つ返す。発言に含めない行と返さない発言は extractMessageLines(lines:) と同じ
nonisolated func extractMessages(lines: [RecognizedTextLine]) -> [ExtractedMessage] {
    extractMessageLines(lines: lines).map(\.message)
}

/// 画像から読んだ行を、チャットの発言にまとめる。画面の上から下の順に、発言ごとに、発言 (message) と、その発言が画面で占める行
/// (lines。吹き出しの上の名前だけの行から名前を付けた発言は、その名前の行が先頭に入る。発言の文に含めない、URL のすぐ下のリンクの見出しと
/// 返信先の発言の引用の行も入る) の組を 1 つ返す。
/// 次の行は発言に含めない: 時刻だけの行、「既読」、時刻のすぐ上に積まれた短い印 (吹き出しの横の既読の印。言語を問わない)、
/// スレッドの返信の数、アイコンの丸を読んだ大きな 1〜2 文字、画面の中央に 1 行だけある行 (日付の区切り等)、キーボードとそのすぐ上の入力欄の行、
/// 行の末尾の編集済みの印、吹き出しの上の名前だけの行 (同じ左端に 2 つ以上ある時)、入力欄のすぐ上の iOS の「AutoFill」のボタンの行。
/// URL のすぐ下のリンクの見出し (題と配信元)、返信先の発言の引用、発言の間の知らせ (参加・取り消し)、入力欄のすぐ上の入力中の知らせも発言に含めない。
/// アプリのアイコンが並ぶ画面 (ホーム画面) と、トークの一覧の画面は、チャットの画面でないとみなして発言を 1 つも返さない。
/// 同じ段に横に並ぶ行は 1 行につなぐ。時刻だけの行は、すぐ下に本文が続く行 (名前) の右にある時だけつなぎ、名前と時刻の見出しにする
/// (吹き出しの横の送信時刻を本文につながないため)。
/// 上のバーにかかる発言と、上のバーのすぐ近くまで来ている発言は、端で切れているかもしれないため返さない。
/// 下の入力欄にあたる帯にかかる発言も、その下の段に別の文字 (入力欄の文言) がある時は返さない。無い時は、帯にかかる行が入力欄の文言かもしれないため、
/// その行だけを除いて上の行を発言として返す (帯にかかる行が、入力欄に打った文の一番下の行だった時は、打った文の上の行も返る)。
/// 下の段の文字が入力欄の文言かは見分けない: 帯にかかる入力欄の文言の下にボタンやタブの名前が読めた画面では、すぐ上の一番新しい発言を返さないことがある。
/// 名前と時刻の見出しが 2 つ以上ある画面 (Slack・Discord のように全員の発言が左に並ぶ画面) では、見出しから次の見出しの前までを 1 つの発言にし、
/// 見出しが見えていない一番上の本文 (見出しが上の帯に隠れている)、本文が見えていない一番下の見出し、本文の無い見出し (同じ名前の見出しが本文付きで画面にある時)、
/// リアクションの数、発言の下の返信の数も返さない。
/// 利用者自身の発言は左右の位置で見分けるため、全員の発言が左に並ぶ画面では、すべて相手の発言として返す
nonisolated func extractMessageLines(lines: [RecognizedTextLine]) -> [(message: ExtractedMessage, lines: [RecognizedTextLine])] {
    extractMessageLinesWithLayout(lines: lines).messages
}

/// extractMessageLines(lines:) の発言と行の組 (messages) に、その画面を見出しの画面 (名前と時刻の見出しが 2 つ以上あり、全員の発言が左に並ぶ画面) と
/// みなしたか (isHeaded) を添えて返す。見出しは、端に近いため発言として返さなかったものも数える
nonisolated func extractMessageLinesWithLayout(lines allLines: [RecognizedTextLine]) -> (
    isHeaded: Bool, messages: [(message: ExtractedMessage, lines: [RecognizedTextLine])]
) {
    let linesAboveKeyboard = linesAboveKeyboard(lines: allLines)
    // キーボードが出ていない画面でも、書きかけの文で入力欄が 2 行以上に伸びていると、伸びたぶんの行が入力欄の段 (chatAreaBottomEdge より下) より上に出る。
    // 入力欄の段の行から上へ、行の間を詰めて続く行を除く (キーボードが出ている時は、linesAboveKeyboard(lines:) と linesAboveKeyboardTopEdge が同じことをする)
    let inputBarAreaLines = linesAboveKeyboard.filter { $0.boundingBox.minY >= chatAreaBottomEdge }
    let lines = linesNotContinuingDraft(lines: linesAboveKeyboard.filter { $0.boundingBox.minY < chatAreaBottomEdge }, inputBarLines: inputBarAreaLines) + inputBarAreaLines
    guard !showsIconGrid(lines: lines.filter { isInsideChatArea(line: $0) }), !showsConversationList(lines: lines.filter { isInsideChatArea(line: $0) })
    else {
        return (false, [])
    }
    /// 下の帯にかかり、それより下の段に入力欄の段の行が無い行か。入力欄の文言そのものかもしれず、発言に入れない
    func isBottomEdgeLineWithoutInputBarTextBelow(line: RecognizedTextLine) -> Bool {
        line.boundingBox.minY < chatAreaBottomEdge && line.boundingBox.maxY > chatAreaBottomEdge
            && !inputBarAreaLines.contains { $0.boundingBox.minY >= line.boundingBox.maxY }
    }
    /// 発言の並ぶ範囲にかかる行から、発言でない印 (アイコン・既読・返信の数等) を除いた行。下の帯にかかる行を含む
    let chatAreaLines = lines.filter {
        // 上のバーと入力欄の段に丸ごと入る行は先に除く: 時刻で終わる最後の発言 (「See you at 11:00」) のすぐ下の入力欄の文言を、見出しの下の本文とみなさないため。
        // 上の帯にかかる行は残し、端で切れた発言を除く判定 (isAwayFromChatAreaEdges) に使う。
        // 下の帯にかかる行は、それより下の段に入力欄の段の行があれば、入力欄に隠れかけた発言の行として同じ判定に使う。無ければ (同じ高さに並ぶ
        // 送るボタンの名前だけの時を含む)、入力欄の文言そのものかもしれず、残すとすぐ上の一番新しい発言が、端で切れた発言として落ちるか、
        // 時刻で終わる時に見出しとみなされるため、keptLines で除く
        $0.boundingBox.maxY > chatAreaTopEdge && $0.boundingBox.minY < chatAreaBottomEdge
            && !isIconMarkOrReadReceipt(line: $0, lines: lines) && !isThreadReplyCount(text: $0.text) && !isAutoFillButton(line: $0, lines: lines)
    }
    let keptLines = chatAreaLines.filter { !isBottomEdgeLineWithoutInputBarTextBelow(line: $0) }
    let timeLines = keptLines.filter { isTimeOnly(text: $0.text) }
    let rowLines = linesWithHeaderTimes(
        // 編集済みの印は段をつないだ後で除く: 1 つの行が分かれて読まれた時に、行の途中の「(edited)」を末尾とみなして除かないため
        rowLines: linesJoinedInSameRow(lines: keptLines.filter { !isTimeOnly(text: $0.text) }).compactMap { lineRemovingEditedMark(line: $0) },
        timeLines: timeLines
    )
    .sorted { $0.boundingBox.minY < $1.boundingBox.minY }
    /// 行が名前と時刻の見出しか (時刻で終わり、すぐ下に本文が続く)。
    /// 時刻で終わる本文の行も見出しとみなされるが、すぐ上の行を見出しにしない例外は足さない: 時刻で終わる本文の最後の行の下の本物の見出しを
    /// 見出しでなくし、別の人の発言をつなぐため (分かれて渡る方が、つながって渡るより翻訳の外れが軽い)
    func isHeaderLine(line: RecognizedTextLine) -> Bool {
        isMessageHeader(text: line.text) && hasLineBelow(line: line, lines: rowLines)
    }
    // 2: 見出しが 1 つだけの画面は、吹き出しの中で時刻で終わって折り返した行 (「Meet at 10:45」の下に「near the gate」) と見分けられないため、
    // 吹き出しの画面として扱う。全員の発言が左に並ぶ画面に、本文の見える発言が 1 つしか映らない時は、見出しの無い一番上の本文と本文の隠れた一番下の見出しも渡る。
    // その画面では見出しの位置で発言を分けないため、見出しの左端が本文より 4% を超えて左にある時は見出しと本文が別の発言になり、
    // 前の本文が見出しのすぐ上に詰めて来た時は 1 つの発言につながって名前が付かない
    let isHeaded = rowLines.filter { isInsideChatArea(line: $0) && isHeaderLine(line: $0) }.count >= 2
    /// 下の帯にかかるため発言に入れない行。上の行が見出し・名前の行かを見分ける材料にだけ使う
    let bottomEdgeLines =
        chatAreaLines
        .filter { isBottomEdgeLineWithoutInputBarTextBelow(line: $0) && !isTimeOnly(text: $0.text) }
        .sorted { $0.boundingBox.minY < $1.boundingBox.minY }
    /// 見出しから発言した人の名前を付ける画面か。一番下の見出しの本文が帯にかかる時も、上の発言の名前を失わないよう、帯にかかる行も見出しの下の本文に数える。
    /// isHeaded には使わない: 時刻で終わる最後の発言と入力欄の文言の組も見出しに数えるため、発言を除く判定に使うとその発言が消える。
    /// 同じ理由で、吹き出しの画面でその組 (横に送信時刻が並ぶ最後の発言と入力欄の文言の組を含む) と、
    /// 時刻で終わって折り返した発言 (「Meet at 10:45」の下に「near the gate」) が並ぶと、時刻の前の文字が名前として付く
    let showsHeaderNames =
        // 名前と時刻が別々の行に読まれた一番下の見出しは、本文が帯にかかると rowLines では時刻がつながっていないため、帯にかかる行を足してつなぎ直して数える
        linesWithHeaderTimes(rowLines: rowLines + bottomEdgeLines, timeLines: timeLines).filter {
            isInsideChatArea(line: $0) && isMessageHeader(text: $0.text) && hasLineBelow(line: $0, lines: rowLines + bottomEdgeLines)
        }.count >= 2
    // 発言に入れない下の帯の行も後ろに足して渡す: 一番下の名前の行の下の本文が帯にかかった時も、その行を名前と見分けるため。
    // 後ろに足すため、返る位置は rowLines の添字のまま使える。
    // 名前の行の候補が 1 つだけの画面では、低く読まれた最後の発言と入力欄の文言の組と見分けられないため、名前は発言に残る。
    // 逆に、その最後の発言と同じ左端に別の候補がある画面では、最後の発言も名前とみなされて除かれる
    let speakerNameLabels =
        isHeaded
        ? []
        : speakerNameLabelIndices(lines: rowLines + bottomEdgeLines)
    let headerNames = Set(rowLines.filter { isHeaderLine(line: $0) }.map { messageHeaderName(text: $0.text) })
    let attachedLines = linkPreviewIndices(lines: rowLines)
        .union(isHeaded ? quotedLineIndices(lines: rowLines, headerNames: headerNames, isHeaderLine: isHeaderLine) : [])
    /// 発言ごとにまとめた行 (rowLines の添字つき)。名前だけの行・リンクの見出し・引用を除く前
    let groupedLines =
        rowLines
        .enumerated()
        .filter { index, line in
            // 本文の無い見出し (リアクション・画像だけの発言の見出し) は、同じ名前の見出しが本文付きで画面にある時だけ見出しと分かるため、その時だけ除く。
            // 時刻で終わる本文の行 (「tomorrow at 10:30」) を除かないため
            !(isHeaded && isMessageHeader(text: line.text) && !isHeaderLine(line: line)
                && headerNames.contains(messageHeaderName(text: line.text)))
        }
        // リアクションの数に似た短い行でも、見出しのすぐ下の行は本文 (「10分」のような短い答え) として残す
        .filter { index, line in
            !(isHeaded && isReactionCount(text: line.text) && !(index > 0 && isHeaderLine(line: rowLines[index - 1])))
        }
        // 名前だけの行 (speakerNameLabels) は、発言にまとめる時はその位置で発言を分け、まとめた後で除く:
        // 先に除くと、名前を挟んで並ぶ別の人の吹き出しどうしの行間が詰まって見え、1 つの発言につながるため
        .reduce(into: [[(offset: Int, element: RecognizedTextLine)]]()) { messageLines, indexedLine in
            if let previousLine = messageLines.last?.last?.element, !(isHeaded && isHeaderLine(line: indexedLine.element)),
                !speakerNameLabels.contains(indexedLine.offset),
                continuesMessage(previousLine: previousLine, line: indexedLine.element, isHeaded: isHeaded),
                !(!isHeaded && isGroupSpeakerName(line: indexedLine.element, previousLine: previousLine, lines: rowLines))
            {
                messageLines[messageLines.count - 1].append(indexedLine)
            } else {
                messageLines.append([indexedLine])
            }
        }
    // リンクの見出しと引用 (attachedLines) も、発言にまとめた後で除く: 先に除くと、引用を挟んだ見出しと本文の間が広く見え、発言が分かれるため
    let groupedMessageLines =
        groupedLines
        .map { $0.filter { !speakerNameLabels.contains($0.offset) && !attachedLines.contains($0.offset) } }
        .filter { !$0.isEmpty }
    // 吹き出しの上の名前だけの行は、引用を除く前の発言の 1 行目のすぐ上で探す: 引用を除いた後の 1 行目のすぐ上は引用の行になり、名前の行が見つからないため。
    // 引用を除いた後の 1 行目の rowLines の添字から、その発言の名前の行を引く。名前の行が指すのは、すぐ下の吹き出しだけ
    let speakerNameLabelLines = [Int: RecognizedTextLine](
        uniqueKeysWithValues: groupedMessageLines.compactMap { group in
            speakerNameLabels.contains(group[0].offset - 1)
                ? (
                    group[group.count - linesRemovingQuoteAboveReply(messageLines: group.map(\.element)).count].offset,
                    rowLines[group[0].offset - 1]
                )
                : nil
        }
    )
    let messageLines =
        groupedMessageLines
        .map { $0.map(\.element) }
        .map { isHeaded ? $0 : linesRemovingQuoteAboveReply(messageLines: $0) }
        .filter { isAwayFromChatAreaEdges(messageLines: $0) }
    // 入力中の知らせは、見出しだけの一番下の発言を除く前に除く: 本文の隠れた一番下の見出しのすぐ下に出ると、その見出しの本文としてまとまるため
    let messagesWithoutTypingNotice = messagesRemovingTypingNotice(messages: messageLines)
    return (
        isHeaded,
        (isHeaded ? headedMessageLines(messageLines: messagesWithoutTypingNotice) : messagesWithoutTypingNotice)
            .filter { !($0.count == 1 && isNotice(line: $0[0], isHeaded: isHeaded, timeLines: timeLines)) }
            // 中央にあるかは、段をつなぎ発言にまとめた後で見る: 名前の右の時刻や、右に寄った吹き出しの短い 2 行目は、
            // その行だけを見ると中央に来ることがあるため (見本の「hoy a las 18:15」の中心のずれは 0.3% 以内だった。CI の実測は isCentered(line:) のコメント)
            .filter { !($0.count == 1 && isCentered(line: $0[0])) }
            .map { messageLines in
                /// 見出しから名前を付ける発言か (吹き出しの上の名前だけの行を探さない)
                let isNamedByHeader = isHeaded || (showsHeaderNames && isHeaderLine(line: messageLines[0]))
                /// line が、この発言の 1 行目か
                func isFirstMessageLine(line: RecognizedTextLine) -> Bool {
                    line.text == messageLines[0].text && line.boundingBox == messageLines[0].boundingBox
                }
                /// 吹き出しの上の名前だけの行。無い発言は nil
                let speakerNameLabelLine = isNamedByHeader ? nil : rowLines.firstIndex { isFirstMessageLine(line: $0) }.flatMap { speakerNameLabelLines[$0] }
                return (
                    ExtractedMessage(
                        text: messageLines.map(\.text).joined(separator: "\n"),
                        isFromUser: isShiftedRight(lines: messageLines),
                        // 見出しの画面で、見出しでない行から始まる発言 (前後の発言から離れて読まれた、時刻で終わる本文の行) は、名前を付けない
                        speakerName: isNamedByHeader
                            ? (isHeaderLine(line: messageLines[0]) ? messageHeaderSpeakerName(text: messageLines[0].text) : nil)
                            : speakerNameLabelLine?.text.trimmingCharacters(in: .whitespaces)
                    ),
                    // 名前の行は、発言にまとめた行に入っていない時だけ先頭に足す。まとめた行のすぐ後に続くリンクの見出し (別の発言にまとまったもの) も足す (すぐ前の行は足さない: 前の発言の URL の見出しのことがある)
                    (groupedLines.first { $0.contains { isFirstMessageLine(line: $0.element) } }).map { group in
                        (speakerNameLabelLine.map { label in group.contains { $0.element.boundingBox == label.boundingBox } ? [] : [label] } ?? [])
                            + group.map(\.element)
                            + rowLines.indices[(group[group.count - 1].offset + 1)...].prefix { attachedLines.contains($0) }.map { rowLines[$0] }
                        // ?? messageLines: まとめた行は発言の 1 行目を必ず含むため使われない
                    } ?? messageLines
                )
            }
    )
}

/// 画面の画像から、上の端・下の端で途切れた発言を切り落とす位置 (画像の高さを 1 とした位置) を返す。切り落とさない側は nil。
/// lines は画面から読んだ行 (Poppo のキーボードが映った画面では、キーボードとそのすぐ上の入力欄の行を除いたもの)。
/// bottomEdge は、発言の並ぶ範囲の下の端 (キーボードが映っていない画面は chatAreaBottomEdge、映った画面は入力欄の上の端)。
/// 途切れた発言の行とみなすのは、全体が見えている発言 (extractMessageLines(lines:) が返した発言) の並びの外にある、発言として返らなかった行のうち、
/// 発言の並ぶ範囲の端 (上は chatAreaTopEdge、下は bottomEdge) のすぐ近くから始まる、1 つの発言ぶんの行 (cutOffMessageLinesFromEdge)。
/// 端から離れた行は途切れた発言とみなさない: 端で途切れた発言は、見えている行が端のすぐ近くまで来る。
/// 離れた行の先には文字の無いもの (全体が見えている写真だけの発言と、その見出し) がある。
/// 1 つの発言ぶんで止めるのは、発言として返らなかった行に、全体が見えている発言の行も混ざるため (発言の抜き出しは、端に近い発言や読み違えた発言を返さないことがある)。
/// top は、上の端から続く行の一番下の行と、すぐ下の行の間 (top より上を切り落とす)。bottom は、下の端から続く行の一番上の行と、すぐ上の行の間。
/// どちらも、途切れた行から cutOffMessageEdgeMarginLineCount 行ぶんより遠くへは置かない (すぐ隣の行との間に、文字の無い発言があることがあるため)。
/// 上の端では、吹き出しの横のアイコンと既読の印を除いた行で 1 つの発言ぶんをたどる (印は発言の行の間に挟まって並び、左端がそろわないため)。印のほかに途切れた行が無い時は、印の行を途切れた発言の行とみなす。
/// 上のバーと入力欄の段に丸ごと入る行・中央の行 (日付の区切り。左端のそろった行がすぐ上か下にある、折り返した発言の行は除く)・時刻だけの行・システムのキーボードの行・リアクションの数に似た短い行
/// (全体が見えている発言の最後の短い行「5pm」も、見出しの画面では発言の行として返らないため) は、途切れた発言とみなさない。
/// システムのキーボードが映った画面は、bottomEdge (chatAreaBottomEdge) がキーボードの中に来るため、下は切り落とされない。
/// 全体が見えている発言が 1 つも無い画面 (チャットでない画面を含む) は、どちらも nil。
/// 全体が見えている発言のリンクの見出しと返信先の引用は、その発言の行に数え、切り落とさない。
/// 発言として返らない行は、途切れた発言のほかにもある (発言の間の知らせ)。並びの外で上の端から続くそれらの行も切り落とす。
/// 見分けないもの: 文字の無い発言 (写真・スタンプ) が途切れているか。見出しの画面の上の端で、時刻で終わる本文の行から始まる途切れた発言 (見出しと見分けられず、残る)。
/// 上の端で途切れた発言の、時刻で終わる 2 行目からの本文の行 (見出しと見分けられず、その行から下が残る)。上の端で途切れた URL の発言の、行の高さより離れたリンクの見出し (残る)。
/// 下の端をまたぐ、2 行以上の本文の最後の時刻で終わる行 (本文の隠れた見出しと見分けられず、その 1 行を切り落とす。発言の抜き出しも、この発言を途切れた発言として返さない)。吹き出しの画面で、上の端のすぐ下 (行の高さの半分より近く) から始まる発言が途切れているか
/// (発言の抜き出しと同じく、途切れているとみなす)。下の端で、本文の途中の行の間で途切れた発言 (見えている最後の行が、全体が見えている発言の最後の行と見分けられないため、切り落とさない)
nonisolated func cutOffMessageEdges(lines: [RecognizedTextLine], bottomEdge: CGFloat) -> (top: CGFloat?, bottom: CGFloat?) {
    let (isHeaded, messages) = extractMessageLinesWithLayout(lines: lines)
    let messageLines = messages.flatMap(\.lines)
    guard let messagesTopEdge = messageLines.map(\.boundingBox.minY).min(), let messagesBottomEdge = messageLines.map(\.boundingBox.maxY).max() else {
        return (nil, nil)
    }
    /// システムのキーボードの行を除いた、発言の並ぶ範囲にかかる行のうち、時刻だけの行とリアクションの数に似た短い行を除いた行
    let chatAreaTextLines = linesAboveKeyboard(lines: lines).filter {
        $0.boundingBox.maxY > chatAreaTopEdge && $0.boundingBox.minY < chatAreaBottomEdge && !isTimeOnly(text: $0.text) && !isReactionCount(text: $0.text)
    }
    /// 途切れた発言の行の候補 (全体が見えている発言の行を含む)。中央の行は、左端のそろった行がすぐ上か下にある時 (折り返した発言の、中央に来た短い行) だけ入れる
    let cutOffCandidateLines = chatAreaTextLines.filter { line in
        !isCentered(line: line)
            || chatAreaTextLines.contains {
                $0.boundingBox != line.boundingBox
                    && abs($0.boundingBox.minX - line.boundingBox.minX) <= sameMessageMaxLeftEdgeGap
                    && $0.boundingBox.maxY > line.boundingBox.minY - line.boundingBox.height
                    && $0.boundingBox.minY < line.boundingBox.maxY + line.boundingBox.height
            }
    }
    /// 見出しの画面で、行が名前と時刻の見出しの段にあるか (時刻で終わる行か、同じ段の右に時刻で終わる行がある名前の行)
    func isHeaderRow(line: RecognizedTextLine) -> Bool {
        isHeaded
            && (isMessageHeader(text: line.text)
                || lines.contains { $0.boundingBox.minX >= line.boundingBox.maxX && isInSameRow(line: line, otherLine: $0) && isMessageHeader(text: $0.text) })
    }
    /// 途切れた発言の行の候補 (candidateLines) のうち、上の端で途切れた 1 つの発言の行
    func cutOffLinesFromTopEdge(candidateLines: [RecognizedTextLine]) -> [RecognizedTextLine] {
        cutOffMessageLinesFromEdge(
            lines: candidateLines.filter { $0.boundingBox.maxY <= messagesTopEdge }, chatAreaLines: cutOffCandidateLines, edge: chatAreaTopEdge, isTopEdge: true,
            isHeaded: isHeaded, isHeaderRow: isHeaderRow
        )
    }
    let cutOffTopLines = cutOffLinesFromTopEdge(candidateLines: cutOffCandidateLines.filter { !isIconMarkOrReadReceipt(line: $0, lines: lines) })
    return (
        // アイコンと既読の印を除くと途切れた発言の行が無い画面 (吹き出しの文がバーに隠れ、横の印だけが見えている) は、印を含めてたどる
        (cutOffTopLines.isEmpty ? cutOffLinesFromTopEdge(candidateLines: cutOffCandidateLines) : cutOffTopLines)
            .max { $0.boundingBox.maxY < $1.boundingBox.maxY }
            .map { cutOffLine in
                min(
                    // ?? messagesTopEdge: すぐ下の行は、途切れた発言とみなさない行 (日付の区切り) か、全体が見えている一番上の発言
                    (cutOffLine.boundingBox.maxY + (lines.map(\.boundingBox.minY).filter { $0 >= cutOffLine.boundingBox.maxY }.min() ?? messagesTopEdge)) / 2,
                    cutOffLine.boundingBox.maxY + cutOffMessageEdgeMarginLineCount * cutOffLine.boundingBox.height
                )
            },
        cutOffMessageLinesFromEdge(
            lines: cutOffCandidateLines.filter { $0.boundingBox.minY >= messagesBottomEdge }, chatAreaLines: cutOffCandidateLines, edge: bottomEdge, isTopEdge: false,
            isHeaded: isHeaded, isHeaderRow: isHeaderRow
        )
        .min { $0.boundingBox.minY < $1.boundingBox.minY }
        .map { cutOffLine in
            max(
                // ?? messagesBottomEdge: すぐ上の行は、途切れた発言とみなさない行か、全体が見えている一番下の発言
                ((lines.map(\.boundingBox.maxY).filter { $0 <= cutOffLine.boundingBox.minY }.max() ?? messagesBottomEdge) + cutOffLine.boundingBox.minY) / 2,
                cutOffLine.boundingBox.minY - cutOffMessageEdgeMarginLineCount * cutOffLine.boundingBox.height
            )
        }
    )
}

/// lines のうち、発言の並ぶ範囲の端 (edge。画像の高さを 1 とした位置) で途切れた 1 つの発言の行を返す。isTopEdge は、edge が上の端か (false なら下の端)。
/// chatAreaLines は、発言の並ぶ範囲の行 (全体が見えている発言の行を含む。隠れかけた行かを、隣の行の高さと比べて決めるのに使う)。
/// isHeaded は、見出しの画面 (extractMessageLinesWithLayout(lines:) の isHeaded) か。
/// isHeaderRow は、行が名前と時刻の見出しの段にあるかを返す (見出しの無い画面では、どの行にも false)。
/// 端に一番近い行と端との間が cutOffMessageEdgeGapLineCount 行ぶんより空いている時は、空を返す。
/// 上の端: 端に一番近い行から下へ、同じ発言の続きの行を、見出しの段の行の手前まで取る。端に一番近い行が見出しの段で、バーに隠れかけていない時は空
/// (見出しから始まる発言は、上が途切れていない)。隠れかけた見出し (画面の内側のすぐ隣の行の高さの cutOffClippedLineHeightRatio 倍より低く読まれた行) は、途切れた発言の行として取る。
/// 見出しの画面で、上の端をまたぐ行より左から始まる行がすぐ下にある時は、またぐ行を、バーに半分隠れて読み違えた見出しの時刻とみなし、すぐ下の行を同じ発言の本文として取る。
/// 見出しの画面で、端に一番近い行と同じ段の行 (名前と時刻が別々の行に読まれた見出し) は、同じ発言の行として取り、本文は、名前と時刻のどちらかの続きなら取る。
/// 端に一番近い行が見出しの段でない時は、同じ段の見出しを取らない (見出しの右に、見出しより少し上から始まる別の文字がある、全体が見えている発言)。
/// 下の端: 端に一番近い行が、見出しの段の行 (本文が隠れた見出し。すぐ上に行間を空けずに見出しの段の行がある時は、時刻で終わる本文の行とみなして空を返す) か、
/// 隠れかけて低く読まれた行の時だけ取る
/// (端のすぐ上で終わる本文の行は、全体が見えている一番新しい発言の最後の行かもしれないため、切り落とさない)。
/// 低く読まれた行は、その行だけを返す (上の行と同じ発言かは決められない)。本文の隠れた見出しは、その見出しの行だけを返す (見出しは発言の始まり)
private nonisolated func cutOffMessageLinesFromEdge(
    lines: [RecognizedTextLine], chatAreaLines: [RecognizedTextLine], edge: CGFloat, isTopEdge: Bool, isHeaded: Bool,
    isHeaderRow: (RecognizedTextLine) -> Bool
) -> [RecognizedTextLine] {
    let linesFromEdge = lines.sorted { isTopEdge ? $0.boundingBox.minY < $1.boundingBox.minY : $0.boundingBox.maxY > $1.boundingBox.maxY }
    guard let nearestLine = linesFromEdge.first,
        (isTopEdge ? nearestLine.boundingBox.minY - edge : edge - nearestLine.boundingBox.maxY) <= cutOffMessageEdgeGapLineCount * nearestLine.boundingBox.height
    else {
        return []
    }
    /// 端に一番近い行が、バーに隠れかけて低く読まれた行か (画面の内側のすぐ隣の行より低い)
    let isNearestLineClipped =
        chatAreaLines
        .filter { isTopEdge ? $0.boundingBox.minY >= nearestLine.boundingBox.maxY : $0.boundingBox.maxY <= nearestLine.boundingBox.minY }
        .min {
            abs($0.boundingBox.midY - nearestLine.boundingBox.midY) < abs($1.boundingBox.midY - nearestLine.boundingBox.midY)
        }
        .map { nearestLine.boundingBox.height < cutOffClippedLineHeightRatio * $0.boundingBox.height } == true
    if isTopEdge {
        // 見出しから始まる発言は、見出しが隠れかけていなければ、上が途切れていない
        guard !isHeaderRow(nearestLine) || isNearestLineClipped else {
            return []
        }
    } else {
        // 下の端のすぐ上で終わる本文の行 (文字の枠が端の見積もりを少しまたぐ行を含む) は、全体が見えている一番新しい発言の最後の行かもしれない。
        // 途切れていると分かる時だけ切り落とす
        guard isHeaderRow(nearestLine) || isNearestLineClipped else {
            return []
        }
        // 見出しの段の行のすぐ上の行も見出しの段の時は、時刻で終わる本文の行 (「See you at 11:00」) で、全体が見えている発言の最後の行かもしれない
        if !isNearestLineClipped, linesFromEdge.count >= 2, !isInSameRow(line: nearestLine, otherLine: linesFromEdge[1]), isHeaderRow(linesFromEdge[1]),
            nearestLine.boundingBox.minY - linesFromEdge[1].boundingBox.maxY
                < sameMessageMaxGapRatio * max(nearestLine.boundingBox.height, linesFromEdge[1].boundingBox.height)
        {
            return []
        }
        // 低く読まれた行は、その行だけを返す: 短い小文字だけの行は隠れていなくても低く読まれるため、上の行まで取ると、全体が見えている発言を失うことがある
        if isNearestLineClipped {
            return [nearestLine]
        }
    }
    /// 上下に並ぶ 2 行 (upperLine が上) が、同じ発言の続きか。見出しの段の行のすぐ下の行は、左端がそろっていなくても続きとする (同じ段に名前と時刻が並ぶため)。
    /// 上の端をまたぐ行 (バーに半分隠れて読み違えた見出しの時刻) と、それより左から始まるすぐ下の行 (本文) も、左端がそろっていなくても続きとする。
    /// continuesMessage(previousLine:line:isHeaded:) は使わない: 見出しの段かどうかを、この画面の見出しの判定 (isHeaderRow) で決めるため
    func continues(upperLine: RecognizedTextLine, lowerLine: RecognizedTextLine) -> Bool {
        lowerLine.boundingBox.minY - upperLine.boundingBox.maxY < sameMessageMaxGapRatio * max(upperLine.boundingBox.height, lowerLine.boundingBox.height)
            && (isHeaderRow(upperLine) || abs(lowerLine.boundingBox.minX - upperLine.boundingBox.minX) <= sameMessageMaxLeftEdgeGap
                || (isHeaded && isTopEdge && upperLine.boundingBox.minY < edge && lowerLine.boundingBox.minX < upperLine.boundingBox.minX))
    }
    return linesFromEdge.dropFirst().reduce(into: (lines: [nearestLine], isContinuing: true)) { continuing, line in
        continuing.isContinuing =
            continuing.isContinuing
            && (isTopEdge
                ? (isHeaded && isInSameRow(line: nearestLine, otherLine: line) && (isHeaderRow(nearestLine) || !isHeaderRow(line)))
                    || (!isHeaderRow(line)
                        && continuing.lines.contains {
                            isInSameRow(line: $0, otherLine: continuing.lines[continuing.lines.count - 1]) && continues(upperLine: $0, lowerLine: line)
                        })
                : !isHeaderRow(continuing.lines[continuing.lines.count - 1])
                    && continues(upperLine: line, lowerLine: continuing.lines[continuing.lines.count - 1]))
        if continuing.isContinuing {
            continuing.lines.append(line)
        }
    }
    .lines
}

/// 同じ発言の行の左端のずれとして許す幅 (画面の幅を 1 とした値)
// 0.04: 同じ発言の行は左端がそろうため、文字認識の枠のぶれとして画面の幅の 4% までを同じ左端とみなす。見積もりで、実際のスクリーンショットでは測っていない
nonisolated let sameMessageMaxLeftEdgeGap: CGFloat = 0.04

/// バーに隠れかけて、文字の一部だけが読まれた行とみなす、隣の行の高さに対する高さの割合の上限
// 0.7: 見本の録画を Vision で読んだ実測 (2026-12-24、手元の Mac の simulator) で、入力欄に隠れかけた見出しの行の高さは 0.011、すぐ上の本文の行は 0.023 だった (約 0.5 倍)。
// 同じ大きさの文字の行の高さのぶれ (同じ実測で 0.017〜0.023。約 0.75 倍) とは分ける
nonisolated let cutOffClippedLineHeightRatio: CGFloat = 0.7

/// 端で途切れた発言の、端に一番近い行と、発言の並ぶ範囲の端との間として許す、行の高さの数
// 3: 本文の隠れた見出しは、隠れた本文の 1 行目との行間ぶん (行の高さの 1 倍前後) だけ端から離れる。発言の並ぶ範囲の端は見積もり
// (chatAreaTopEdge・chatAreaBottomEdge・inputBarHeightAboveKeyboard) で、バーの実際の端と行の高さの 1〜2 倍ずれることがあるため、そのぶんを足した。実機では測っていない
nonisolated let cutOffMessageEdgeGapLineCount: CGFloat = 3

/// 切り落とす位置を、途切れた発言の行から離してよい間の上限 (行の高さの数)
// 1.5: 吹き出しの中の文字と吹き出しの縁の間 (行の高さの半分前後) と、吹き出しどうしの間の半分を含めた見積もり。実機では測っていない
nonisolated let cutOffMessageEdgeMarginLineCount: CGFloat = 1.5

/// 名前と時刻の見出し (text) から、発言した人の名前を読んだままの形 (空白を残す) で返す。見出しでない時と、時刻の前に文字が無い時は nil。
/// 時刻の前の日の言葉 (「Today at」「hoy a las」「Aujourd'hui à」「今日」等) は名前に入れない
nonisolated func messageHeaderSpeakerName(text: String) -> String? {
    guard let timeRange = messageHeaderTimeRange(text: text) else {
        return nil
    }
    // 日の言葉は、試すケースの録画の見出し (Discord・LINE に似せた画面。CaptureVideoSamples/capture-video-samples.json) に出る書き方と、その前の日の書き方。
    // ここに無い書き方の見出しでは、日の言葉も名前として出る (読んだ文字を出すだけで、発言の区切りと翻訳には効かない)
    let name = String(text[..<timeRange.lowerBound])
        .replacing(#/\s*(today at|yesterday at|hoy a las|ayer a las|aujourd['’]hui à|hier à|今日|昨日)\s*$/#.ignoresCase(), with: "")
        .trimmingCharacters(in: .whitespaces)
    return name.isEmpty ? nil : name
}

/// 名前と時刻の見出しが 2 つ以上ある画面で、上から順に並んだ発言ごとの行 (messageLines) から、発言として返すものだけを返す。
/// 見出し・本文に続く最後の行が返信の数の発言はその行を除き、見出しで始まらない一番上の発言 (見出しが上の帯に隠れた本文) と、
/// 見出しだけの一番下の発言 (本文が下の帯に隠れた見出し) を除く
private nonisolated func headedMessageLines(messageLines: [[RecognizedTextLine]]) -> [[RecognizedTextLine]] {
    let withoutCounts =
        messageLines
        // 3 行以上 (見出し・本文・返信の数) の時だけ除く: 見出しと 1 行だけの本文 (「5 minutes」) を返信の数と取り違えないため
        .map { $0.count >= 3 && isCountLabel(text: $0[$0.count - 1].text) ? Array($0.dropLast()) : $0 }
    let withoutTop = withoutCounts.first.map { isMessageHeader(text: $0[0].text) } == false ? Array(withoutCounts.dropFirst()) : withoutCounts
    return withoutTop.last.map { $0.count == 1 && isMessageHeader(text: $0[0].text) } == true ? Array(withoutTop.dropLast()) : withoutTop
}

/// 発言の並ぶ範囲の上端 (画像の高さを 1 とした位置)。これより上はステータスバーとナビゲーションバー (相手やチャンネルの名前) の段
// 0.12: ステータスバーとナビゲーションバーを発言に混ぜないため。iPhone の画面の高さ (約 870pt) に対する
// 上のバーの高さ (約 100pt) からの見積もりで、実際のスクリーンショットでは測っていない
nonisolated let chatAreaTopEdge: CGFloat = 0.12

/// 行が、発言の並ぶ範囲 (上のバーと下の入力欄を除いた範囲) に収まっているか
nonisolated func isInsideChatArea(line: RecognizedTextLine) -> Bool {
    line.boundingBox.minY >= chatAreaTopEdge && line.boundingBox.maxY <= chatAreaBottomEdge
}

/// 発言の並ぶ範囲の下端 (画像の高さを 1 とした位置)。これより下は入力欄の段
// 0.9: 入力欄の文言 (「メッセージを入力」等) を最後の発言として読まないため。
// iPhone の画面の高さ (約 870pt) に対する入力欄の高さ (約 85pt) からの見積もりで、実際のスクリーンショットでは測っていない
nonisolated let chatAreaBottomEdge: CGFloat = 0.9

/// 1 つの発言の行 (messageLines) が、発言の並ぶ範囲に収まり、範囲の上端から行の高さの半分以上離れているか。
/// スクロールの途中や、画面の上端で発言の一部が上のバーに隠れていると、見えている行だけが渡るため、上端にかかる発言を除くために使う。
/// 下端は範囲に収まるかだけを見る: 一番下の発言 (いちばん新しい発言) は入力欄のすぐ上に止まることが多く、下端から離れていることを求めると、
/// 全体が見えている一番新しい発言が渡らず、返信案が古い発言に向くため。下の入力欄に隠れて切れた発言は渡ることがある (スクロールが続けば、全体が映った映像で全体が渡る。画面が止まっている間は切れたまま渡る)
nonisolated func isAwayFromChatAreaEdges(messageLines: [RecognizedTextLine]) -> Bool {
    guard let firstLine = messageLines.first else {
        return false
    }
    // 0.5: 端で切れた発言は、見えている行が帯のすぐ際に来る (隠れた行の行間ぶんしか空かない)。行の高さの半分より近い発言を除く。
    // スクロールの録画 12 本を Vision で読んだ実測では、上端で切れた発言は 0.5 ですべて除かれた (CI の実測: https://github.com/bannzai/poppo/actions/runs/47491012214)。
    // 試すケースの録画 (#108 で作った 51 本) の文字の行の正解 (CaptureVideoSamples/capture-video-samples.json の idealLines) に手元で当てると、
    // 上端から 0.5 より近くで全体が見えていた発言が 3 本の 5 つの映像で落ちる。端で切れた発言を渡さない方を優先した
    return messageLines.allSatisfy { isInsideChatArea(line: $0) }
        && firstLine.boundingBox.minY - chatAreaTopEdge >= 0.5 * firstLine.boundingBox.height
}

/// 文字が時刻だけ (例: 「10:42」「10:42 AM」「午後3:41」) か。発言の横や下に出る送信時刻を発言に含めないために使う
nonisolated func isTimeOnly(text: String) -> Bool {
    text.trimmingCharacters(in: .whitespaces).wholeMatch(of: #/((午前|午後)\s?)?\d{1,2}:\d{2}(\s?[AaPp][Mm])?/#) != nil
}

/// 文字が「既読」だけ (例: 「既読」「既読 2」) か。利用者の吹き出しの横に出る既読の印を発言に含めないために使う。
/// この判定は語だけで見て位置を見ない (吹き出しの横の印は、吹き出しの幅によって左右の位置が変わるため)。
/// 「Read」「Leído」のような語によらない既読の印は、時刻との位置の関係で isMarkStackedOnTime(line:lines:) が見分ける
private nonisolated func isReadReceipt(text: String) -> Bool {
    text.trimmingCharacters(in: .whitespaces).wholeMatch(of: #/既読(\s?\d+)?/#) != nil
}

/// 時刻で終わる文字 (見出しの形) の、時刻より前の文字 (発言した人の名前と、「今日」「Today at」のような日付の語) から空白を除いたものを返す。
/// 同じ人の見出しどうしを比べるために使う。空白を除くのは、Vision が同じ見出しの空白を読んだり落としたりするため。時刻で終わらない文字は、全体から空白を除いて返す
private nonisolated func messageHeaderName(text: String) -> String {
    String(text[..<(messageHeaderTimeRange(text: text)?.lowerBound ?? text.endIndex)]).filter { !$0.isWhitespace }
}

/// 文字がスレッドの返信の数だけ (例: 「3 replies」「1 reply」「3 respuestas」「3 réponses」「3件の返信」) か。発言の下に出る返信の数を発言の最後の行にしないために使う。
/// 位置では見分けない: 返信の数は本文と左端がそろい、行間も本文の行と変わらないため
private nonisolated func isThreadReplyCount(text: String) -> Bool {
    text.trimmingCharacters(in: .whitespaces).wholeMatch(of: #/\d+\s?(repl(y|ies)|respuestas?|réponses?|件の返信)/#.ignoresCase()) != nil
}

/// 文字が、名前と時刻の見出し (例: 「Alice 10:42 AM」「森川 遥 今日 18:10」「hoy a las 18:15」) のように時刻で終わるか。
/// 全員の発言が左に並ぶ画面で、発言の区切りを見分けるために使う。時刻で終わる本文 (「Let's meet at 10:45」) と見分けるため、
/// 発言の区切りにするのは、すぐ下に本文が続く行だけにする (hasLineBelow(line:lines:))
nonisolated func isMessageHeader(text: String) -> Bool {
    messageHeaderTimeRange(text: text) != nil
}

/// 文字が時刻で終わる時、末尾の時刻 (「10:42」「10:42 AM」「10:42 a.m.」) の範囲を返す。時刻で終わらなければ nil を返す
private nonisolated func messageHeaderTimeRange(text: String) -> Range<String.Index>? {
    text.firstMatch(of: #/\d{1,2}:\d{2}(\s?[AaPp]\.?\s?[Mm]\.?)?\s*$/#)?.range
}

/// 文字が、リアクションの数 (例: 「•2」「👍 3」) のように、数字を含む 4 文字以下の短い行か。
/// 見出しのある画面で、発言の下に並ぶリアクションを発言に含めないために使う (吹き出しの画面では、短い発言「10分」を落とさないため使わない)
private nonisolated func isReactionCount(text: String) -> Bool {
    // 4: リアクションは絵文字か記号 1〜2 文字と数 1〜2 桁。Vision は絵文字を別の字 (「炸」「餅」等) に読むことがある。
    // スクロールの録画 8 本 (見出しのある画面) を Vision で読んだ実測では、リアクションの行は空白を除いて 1〜3 文字だった
    // (CI の実測: https://github.com/bannzai/poppo/actions/runs/47491012214 )
    let characters = text.filter { !$0.isWhitespace }
    return characters.count <= 4 && characters.contains { $0.isNumber }
}

/// 文字が、返信の数 (例: 「3 respuestas」「3 réponses」「12 replies」) のように、数と 1 語だけの行か。
/// 見出しのある画面で、発言の最後の行に付いた返信の数を除くために使う。言語ごとの語の一覧を持たず、どの言語の返信の数も同じ形で見分ける。
/// 本文の最後の行が「5 minutes」のような数と 1 語だけの行の時も除かれる
private nonisolated func isCountLabel(text: String) -> Bool {
    text.trimmingCharacters(in: .whitespaces).wholeMatch(of: #/\d+\s?\p{L}+/#) != nil
}

/// 行が、アイコンの丸や画像を読んだ文字 (例: 「●」「■」) か。空白を除いて 2 文字以下で、画面の行の高さの中央値の 1.5 倍以上の高さで、すぐ横に名前や本文の行が並ぶ行をそう見なす
private nonisolated func isIconMark(line: RecognizedTextLine, lines: [RecognizedTextLine]) -> Bool {
    let heights = lines.map(\.boundingBox.height).sorted()
    // 1.5: アイコンは本文の 2 行ぶんほどの丸で、読んだ枠も本文の行より高い。
    // スクロールの録画 12 本を Vision で読んだ実測では、アイコンを読んだ行の高さは中央値の 1.89 倍以上、本文の 1〜2 文字の行 (「よ。」「て。」等) は 1.37 倍以下だった
    // (CI の実測: https://github.com/bannzai/poppo/actions/runs/47491012214 )
    return line.text.filter { !$0.isWhitespace }.count <= 2 && !heights.isEmpty && line.boundingBox.height >= 1.5 * heights[heights.count / 2]
        && hasLineBeside(line: line, lines: lines, minY: line.boundingBox.minY, maxY: line.boundingBox.maxY)
}

/// minY から maxY の高さの範囲に、line のすぐ左か右に並ぶ別の行 (時刻だけの行と既読の印を除く) があるか。
/// アイコンの丸と既読の印は、すぐ横に名前や吹き出しの行が並ぶ。大きく描かれた絵文字 1 つの発言や、吹き出しの中の短い本文は横に何も並ばないため、
/// それらをアイコンや印と取り違えないために使う
private nonisolated func hasLineBeside(line: RecognizedTextLine, lines: [RecognizedTextLine], minY: CGFloat, maxY: CGFloat) -> Bool {
    lines.contains {
        // 既読の印 (「既読」の語か、時刻の上に右端をそろえて積まれた行) は横の行に数えない: 利用者の大きな絵文字 1 つの発言の横に既読の印が並んでも、
        // 絵文字をアイコンとみなさないため
        $0.boundingBox != line.boundingBox && !isTimeOnly(text: $0.text) && !isReadReceipt(text: $0.text)
            && !isStackedOnTime(line: $0, lines: lines)
            && $0.boundingBox.minY < maxY && $0.boundingBox.maxY > minY
            && ((0...sameRowMaxGap).contains($0.boundingBox.minX - line.boundingBox.maxX)
                || (0...sameRowMaxGap).contains(line.boundingBox.minX - $0.boundingBox.maxX))
    }
}

/// lines のうち、line のすぐ下に続き、左右が line と重なり、line とほぼ同じか左から始まる行があるか (名前と時刻の見出しの下の本文)。
/// 吹き出しの横の送信時刻・時刻で終わる 1 行の発言と、見出しを見分けるために使う
private nonisolated func hasLineBelow(line: RecognizedTextLine, lines: [RecognizedTextLine]) -> Bool {
    lines.contains {
        // midY: 文字認識の枠のぶれで見出しと本文の枠が少し重なっても (CI の実測で 0.01% の重なり)、下に続く行とみなす。line 自身と上の行は除く
        $0.boundingBox.minY > line.boundingBox.midY
            && $0.boundingBox.minY - line.boundingBox.maxY < sameMessageMaxGapRatio * max(line.boundingBox.height, $0.boundingBox.height)
            && $0.boundingBox.minX < line.boundingBox.maxX && line.boundingBox.minX < $0.boundingBox.maxX
            // 0.06: 本文は見出しと左端がそろうか、見出しより左から始まる。アイコンの読み方で見出しの左端が本文より左にずれた画面では、
            // 本文が 4.8% 右から始まった (CI の実測: https://github.com/bannzai/poppo/actions/runs/47491012214 の Discord 風・日本語)。
            // 右に寄った吹き出し (利用者の発言) が左の吹き出しのすぐ下に来ても、左の吹き出しを見出しとみなさないための値
            && $0.boundingBox.minX <= line.boundingBox.minX + 0.06
    }
}

/// 段をつないだ行 (rowLines) に、時刻だけの行 (timeLines) を、同じ段のすぐ左にある行のうち、すぐ下に重なる行が続く行 (名前と時刻の見出しの名前) にだけつないで返す。
/// 吹き出しの横の送信時刻は、吹き出しの最後の行の横に来て下に続く行が無いため、つながずに除かれる
private nonisolated func linesWithHeaderTimes(rowLines: [RecognizedTextLine], timeLines: [RecognizedTextLine]) -> [RecognizedTextLine] {
    rowLines.map { rowLine in
        guard hasLineBelow(line: rowLine, lines: rowLines) else {
            return rowLine
        }
        return
            timeLines
            .filter { continuesRow(leftLine: rowLine, line: $0) }
            .reduce(rowLine) { RecognizedTextLine(text: $0.text + " " + $1.text, boundingBox: $0.boundingBox.union($1.boundingBox)) }
    }
}

/// 行が、時刻だけの行のすぐ上に右端をそろえて積まれ、すぐ横に吹き出しの行が並ぶ、時刻の幅の 2 倍以下の幅の印 (吹き出しの横の既読の印: 「Read」「Leído」「Lu」「既読」) か。
/// 言語ごとの語の一覧を持たず、時刻との位置の関係で見分ける
private nonisolated func isMarkStackedOnTime(line: RecognizedTextLine, lines: [RecognizedTextLine]) -> Bool {
    // 2.0: 既読の印は時刻と同じくらいの幅の短い語。吹き出しの中の右下に時刻がある画面 (WhatsApp の形) では、時刻のすぐ上に本文の行が右端をそろえて来るため、
    // 時刻の幅の 2 倍より広い行は印とみなさない。それより狭い本文 (「OK」「Merci」) は、横に吹き出しの行が並ばないことで印と見分ける (hasLineBeside)。
    // スクロールの録画の吹き出しの画面 4 本を Vision で読んだ実測では、印の幅は時刻の幅の 0.53〜1.38 倍だった。静止画の見本の吹き出しの中に時刻がある画面では、時刻の上の本文の行は時刻の幅の 5.1 倍以上だった
    // (CI の実測: https://github.com/bannzai/poppo/actions/runs/47491012214 ・ https://github.com/bannzai/poppo/actions/runs/47494770999 )
    lines.contains {
        isStacked(line: line, timeLine: $0)
            && line.boundingBox.width <= 2.0 * $0.boundingBox.width
            && hasLineBeside(line: line, lines: lines, minY: line.boundingBox.minY, maxY: $0.boundingBox.maxY)
    }
}

/// 行が、吹き出しの横に並ぶ、発言の文でない印 (アイコンの丸を読んだ文字か、既読の印) か
private nonisolated func isIconMarkOrReadReceipt(line: RecognizedTextLine, lines: [RecognizedTextLine]) -> Bool {
    isIconMark(line: line, lines: lines) || isReadReceipt(text: line.text) || isMarkStackedOnTime(line: line, lines: lines)
}

/// 行が、時刻だけの行のすぐ上に右端をそろえて積まれているか (幅と横の行は見ない)。横に並ぶ行が既読の印かを見分けるために使う
private nonisolated func isStackedOnTime(line: RecognizedTextLine, lines: [RecognizedTextLine]) -> Bool {
    lines.contains { isStacked(line: line, timeLine: $0) }
}

/// line が、時刻だけの行 timeLine のすぐ上に右端をそろえて積まれているか
private nonisolated func isStacked(line: RecognizedTextLine, timeLine: RecognizedTextLine) -> Bool {
    // 0.015: 既読の印と時刻は右端をそろえて 2 段に積まれる。文字認識の枠のぶれとして画面の幅の 1.5% までを同じ右端とみなす。
    // -0.01...0.02: 印のすぐ下 (行間なし) に時刻が来る。枠のぶれで少し重なっても積まれた行とみなす。
    // スクロールの録画の吹き出しの画面 4 本を Vision で読んだ実測では、右端のずれは 0.5% 以内、印の下端と時刻の上端の間は 0〜0.6% だった
    // (CI の実測: https://github.com/bannzai/poppo/actions/runs/47491012214 )
    isTimeOnly(text: timeLine.text) && abs(timeLine.boundingBox.maxX - line.boundingBox.maxX) <= 0.015
        && (-0.01...0.02).contains(timeLine.boundingBox.minY - line.boundingBox.maxY)
}

/// 1 行だけの発言の行が、発言の間に出る知らせ (「Sam Rivera joined #lake-trip.」「Nora unsent a message.」) か。
/// 知らせは画面の中央に置かれるが、長い知らせは左端が発言の左端の近くまで来て isCentered(line:) の左の余白の条件に合わないため、
/// 見出しのある画面では見出しで始まらないことを、吹き出しの画面では横に送信時刻が無いことを、代わりの手がかりにする。
/// timeLines は、発言の並ぶ範囲の時刻だけの行
private nonisolated func isNotice(line: RecognizedTextLine, isHeaded: Bool, timeLines: [RecognizedTextLine]) -> Bool {
    // 0.15: 発言の左端 (左の余白は約 15%) より左から始まる行は知らせとみなさない。
    // 実測では、知らせ 8 つの中心のずれは画面の幅の 0.9% 以内、左端は 0.154〜0.276 だった
    // (試すケースの録画を Vision で読んだ行: https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-case-rich-*.mp4)
    guard hasCenteredMidX(line: line), line.boundingBox.minX >= 0.15 else {
        return false
    }
    if isHeaded {
        return !isMessageHeader(text: line.text)
    }
    // 0.2: 吹き出しの画面では、左寄せの吹き出しの文の左端 (実測では 0.154〜0.164) から始まる行を知らせとみなさない。
    // 幅の広い 1 行の吹き出しは中心が中央に来ることがあり、横の時刻を読み落とすと知らせと見分けられないため。
    // 左端が 0.168 だった日本語の取り消しの知らせ (上の録画の capture-video-case-rich-bubble-green-japanese.mp4) は除けなくなる
    guard line.boundingBox.minX >= 0.2 else {
        return false
    }
    // 2 つ以上: 吹き出しの横に送信時刻を出さない画面では、横に時刻が無いことが知らせの手がかりにならないため。
    // 横の時刻: 吹き出しの送信時刻は、吹き出しの最後の行の横か、行の高さぶんまで下に出る (実測では、時刻の中心は最後の行の上端から下端 + 行の高さの 0.8 倍までにあった)
    return timeLines.count >= 2
        && !timeLines.contains {
            (line.boundingBox.minY...(line.boundingBox.maxY + line.boundingBox.height)).contains($0.boundingBox.midY)
        }
}

/// 一番下の行が入力中の知らせ (「Aiko Brandt is typing...」) の時、それを除いて返す。messages は上から下に並んだ発言ごとの行。
/// 入力中の知らせは入力欄のすぐ上に、発言の左端より左の画面の端から出る。「...」か「…」で終わり、左端が画面の端に近く、ほかのどの行より左にある一番下の行を、
/// 入力中の知らせとみなす (書き方は言語ごとに違うため、語では見分けない)
private nonisolated func messagesRemovingTypingNotice(messages: [[RecognizedTextLine]]) -> [[RecognizedTextLine]] {
    guard let lastLine = messages.last?.last,
        lastLine.text.trimmingCharacters(in: .whitespaces).wholeMatch(of: #/.+(\.\.\.|…)/#) != nil,
        // 0.05: 実測では、入力中の知らせの左端は 0.037〜0.042、発言の行の左端は 0.149 以上で、10% 以上離れていた。
        // 「...」で終わる発言を、文字認識の枠のぶれ (同じ発言の行の左端のずれは 4% まで) で知らせとみなさないための値
        // (試すケースの録画を Vision で読んだ行: https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-case-burst-*.mp4 の 3 本)
        (messages.joined().dropLast().map(\.boundingBox.minX).min() ?? 0) - lastLine.boundingBox.minX >= 0.05,
        // 0.1: 入力中の知らせはアイコンの列より左の画面の端から出る (実測の左端は上の 3 本で 0.037〜0.042)。相手の発言の左端 (左の余白は約 15%) より左だけを見て、
        // 上に利用者の右寄せの吹き出しだけが並ぶ画面で、「...」で終わる相手の一番新しい発言を知らせとみなさないための値
        lastLine.boundingBox.minX <= 0.1
    else {
        return messages
    }
    return (messages.dropLast() + [Array(messages[messages.count - 1].dropLast())]).filter { !$0.isEmpty }
}

/// 行が、入力欄のすぐ上に出る iOS の「AutoFill」のボタンの文字か。lines は、キーボードとそのすぐ上の入力欄の行を除いた、画面の行。
/// 文字が「AutoFill」で、入力欄の段 (chatAreaBottomEdge より下) を除いた中で一番下にあり、同じ段にほかの行が無い行を、ボタンとみなす。
/// 同じ段の行 (「AutoFill」と「is enabled」が別々に読まれた 1 行の発言) と、枠が重なるほど近い下の行は、ほかの行の上下の中央が line の上端より下にあるかで見分ける
/// 発言にまとめる前に除く: 最後の発言のすぐ下に出ると、その発言の続きの行としてまとまるため。
/// 一番下の行だけを見て、それより上の「AutoFill」という発言は残す。一番新しい発言が「AutoFill」だけの時は、その発言も渡らない。
/// 位置と大きさだけでは見分けない: 実測では、ボタンの文字の高さ (0.013〜0.019) は発言の行 (0.020〜0.022) より低いが差が小さく、
/// 左端 (0.084〜0.089) も相手の発言の左端 (0.070〜0.075) と近かった (Poppo のキーボードを出した 2 本の録画を Vision で読んだ行:
/// https://github.com/bannzai/poppo/actions/runs/47844169072 の capture-video-keyboard-poppo-retranslate.mp4 と capture-video-keyboard-poppo-switch.mp4)。
/// 文字は英語の端末の表示で、ほかの言語の端末の文字は確かめていない
private nonisolated func isAutoFillButton(line: RecognizedTextLine, lines: [RecognizedTextLine]) -> Bool {
    line.text.trimmingCharacters(in: .whitespaces) == "AutoFill"
        && !lines.contains {
            $0.boundingBox != line.boundingBox && $0.boundingBox.midY > line.boundingBox.minY && $0.boundingBox.minY < chatAreaBottomEdge
        }
}

/// リンクの見出し (URL の下に出る、リンク先の題と配信元の行) の、lines の中の位置を返す。lines は、段をつないで上から下に並べた行。
/// 「://」を含む行のすぐ下に続く、その行より少し右から始まり、右端がその行より左にある行を、リンクの見出しとみなす
private nonisolated func linkPreviewIndices(lines: [RecognizedTextLine]) -> Set<Int> {
    Set(
        lines.indices.filter { lines[$0].text.contains("://") }.flatMap { urlIndex in
            lines.indices.dropFirst(urlIndex + 1).prefix { index in
                // 0.015〜0.045: リンクの見出しは、枠の内側の余白ぶん本文より右に置かれる。実測では、題と配信元の左端は URL の行より画面の幅の 1.9〜3.3% 右だった。
                // 2.0: URL の行と題の間、題と配信元の間は、実測では高い方の行の高さの 1.3 倍までだった。離れた発言を見出しとみなさないための値。
                // 実測は試すケースの録画を Vision で読んだ行 ( https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-case-rich-*.mp4)
                // 時刻で終わる行 (発言の見出しの形) で止める: 見出しと本文が URL の行より少し右から始まる画面で、後の発言を見出しとして続けて除かないため
                !isMessageHeader(text: lines[index].text)
                    && (0.015...0.045).contains(lines[index].boundingBox.minX - lines[urlIndex].boundingBox.minX)
                    // 0.02: リンクの見出しは枠の内側に置かれ、右端も URL の行より左に来る。実測では URL の行の右端より画面の幅の 3.7% 以上左だった。
                    // 右寄せの吹き出しが続く画面で、右端がそろう次の吹き出しの文を見出しとみなさないための値 (同じ録画)
                    && lines[urlIndex].boundingBox.maxX - lines[index].boundingBox.maxX >= 0.02
                    && lines[index].boundingBox.minY - lines[index - 1].boundingBox.maxY
                        < 2.0 * max(lines[index].boundingBox.height, lines[index - 1].boundingBox.height)
            }
        }
    )
}

/// 見出しのある画面で、見出しのすぐ下に出る引用 (返信先の発言の写し。「| Jonas Pike: We're planning the lake trip.」) の行の、lines の中の位置を返す。
/// 見出しのすぐ下の行が「名前:」で始まり、その名前が画面の見出しのどれかの名前の始まりと同じ時、その行と、下に続く字下げされた行を引用とみなす。
/// 引用のすぐ下に同じ発言の本文が無い時は返さない (「名前:」で始まる本文だけの発言を消さないため)。
/// lines は、段をつないで上から下に並べた行。headerNames は見出しの、時刻より前の文字 (空白を除いたもの)。isHeaderLine は行が見出しかを返す
private nonisolated func quotedLineIndices(
    lines: [RecognizedTextLine],
    headerNames: Set<String>,
    isHeaderLine: (RecognizedTextLine) -> Bool
) -> Set<Int> {
    Set(
        lines.indices.dropFirst().filter { isHeaderLine(lines[$0 - 1]) && !isHeaderLine(lines[$0]) }.flatMap { firstIndex -> [Int] in
            // 行の頭の縦の線 (引用の印) は、Vision が「|」「｜」として読むことがある。
            // 名前は 2 文字以上: 「A: 」のような 1 文字の書き出し (箇条書きの記号や略号) を名前とみなさないため。日本語の名前は姓だけでも 2 文字ある
            guard
                let quotedName = lines[firstIndex].text.firstMatch(of: #/^[|｜\s]*([^:：]{2,}?)\s*[:：]/#).map({ String($0.1).filter { !$0.isWhitespace } }),
                headerNames.contains(where: { $0.hasPrefix(quotedName) })
            else {
                return []
            }
            let quotedIndices =
                [firstIndex]
                + lines.indices.dropFirst(firstIndex + 1).prefix { index in
                    // 0.015: 引用の 2 行目からは、見出しより字下げされている。実測では見出しの左端より画面の幅の 1.9% 右だった
                    // (試すケースの録画を Vision で読んだ行: https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-case-rich-thread-dark-spanish.mp4)
                    !isHeaderLine(lines[index]) && lines[index].boundingBox.minX - lines[firstIndex - 1].boundingBox.minX >= 0.015
                }
            // 引用のすぐ下の行が、同じ発言の本文 (見出しでなく、引用の最後の行から離れていない行) の時だけ引用とみなす。
            // 離れた別の発言を本文と取り違えて、引用の形をした唯一の本文を除かないため
            return lines.indices.contains(quotedIndices[quotedIndices.count - 1] + 1)
                && !isHeaderLine(lines[quotedIndices[quotedIndices.count - 1] + 1])
                && lines[quotedIndices[quotedIndices.count - 1] + 1].boundingBox.minY - lines[quotedIndices[quotedIndices.count - 1]].boundingBox.maxY
                    < sameMessageMaxGapRatio
                    * max(lines[quotedIndices[quotedIndices.count - 1]].boundingBox.height, lines[quotedIndices[quotedIndices.count - 1] + 1].boundingBox.height)
                ? quotedIndices : []
        }
    )
}

/// 吹き出しの画面で、1 つの発言の行 (messageLines) の頭にある引用 (返信先の発言の写し) の行を除いて返す。
/// 引用は吹き出しの中で返信の文より少し右から始まるため、頭の何行かが残りの行より字下げされ、残りの行の左端がそろっている時、頭の行を引用とみなす
private nonisolated func linesRemovingQuoteAboveReply(messageLines: [RecognizedTextLine]) -> [RecognizedTextLine] {
    guard
        let replyStartIndex = messageLines.indices.dropFirst().first(where: { index in
            guard let replyLeftEdge = messageLines[index...].map(\.boundingBox.minX).min() else {
                return false
            }
            // 0.02〜0.04: 引用は返信の文より、枠の内側の余白ぶん右に置かれる。実測では画面の幅の 2.4〜3.3% 右だった。
            // 0.015: 同じ発言の行の左端のずれ。実測では、読み取りの枠のぶれによる左端のずれは 1.4% までだった。
            // 実測は試すケースの録画を Vision で読んだ行 ( https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-case-rich-bubble-green-*.mp4)
            return messageLines[..<index].allSatisfy { (0.02...0.04).contains($0.boundingBox.minX - replyLeftEdge) }
                && messageLines[index...].allSatisfy { $0.boundingBox.minX - replyLeftEdge <= 0.015 }
        })
    else {
        return messageLines
    }
    return Array(messageLines[replyStartIndex...])
}

/// 行が、画面の左右の中央にあるか。日付の区切り (「Today」「今日」) のように、発言の並びの外に置かれる行を発言に含めないために使う
private nonisolated func isCentered(line: RecognizedTextLine) -> Bool {
    // 0.25: 発言は左 (アイコンの右。左の余白は約 15%) か右 (右端の近くまで届く) から始まり、左の余白が 25% 以上で中心が中央に来ることは無いため。
    // 画面の幅いっぱいに近い発言の行 (左の余白が小さく、中心がたまたま中央に近い) を除かないための値。
    // どちらも見本の画像の元の HTML (documents/design/chat-screen-samples/) の配置からの見積もり。
    // 見本の画像を Vision で読んだ実測では、日付の区切り 2 つの中心のずれは 0.3% 以内、1 行だけの発言で左の余白が 25% 以上のものの中心のずれは 12% 以上だった
    // (CI の実測: https://github.com/bannzai/poppo/actions/runs/45587820896 )
    hasCenteredMidX(line: line) && line.boundingBox.minX >= 0.25
}

/// 行の枠の中心が、画面の左右の中央にあるか。中央に置かれる行 (日付の区切り・発言の間の知らせ) を見分ける isCentered(line:)・isNotice(line:isHeaded:timeLines:) が使う
private nonisolated func hasCenteredMidX(line: RecognizedTextLine) -> Bool {
    // 0.02: 中央に置かれた行の枠の中心は画面の中央に来るため、文字認識の枠のぶれとして画面の幅の 2% までを中央とみなす。
    // 見本の画像を Vision で読んだ実測では日付の区切り 2 つの中心のずれは 0.3% 以内 (isCentered(line:) のコメントの実測)、
    // 試すケースの録画では知らせ 8 つの中心のずれは 0.9% 以内だった (isNotice(line:isHeaded:timeLines:) のコメントの実測)
    abs(line.boundingBox.midX - 0.5) <= 0.02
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

/// 横に並ぶ 2 行を同じ段とみなす間の上限 (画像の幅を 1 とした値)。名前と時刻の間 (continuesRow(leftLine:line:)) と、
/// アイコン・既読の印とすぐ横の行の間 (hasLineBeside(line:lines:minY:maxY:)) に使う
// 0.06: 名前と時刻の間は空白 1〜2 文字ぶん (見本の HTML では 8px の余白と空白 1 文字で約 12px、画面の幅の約 3%)。枠のぶれを見て 2 倍までを続きとみなす。
// 左右に分かれた吹き出しのように、離れて並ぶ行をつながないための値。
// スクロールの録画 12 本と静止画の見本 6 枚を Vision で読んだ実測では、アイコンと名前の間、既読の印と吹き出しの間は、どれも画面の幅の 3% 以内だった
// (CI の実測: https://github.com/bannzai/poppo/actions/runs/47491012214 ・ https://github.com/bannzai/poppo/actions/runs/47494770999 )
nonisolated let sameRowMaxGap: CGFloat = 0.06

/// 上下に続く 2 行を同じ発言の続きとみなす行間の上限 (高い方の行の高さに対する倍率)。continuesMessage(previousLine:line:isHeaded:) と、
/// 見出しの下に本文が続くかの判定 (hasLineBelow(line:lines:)) に使う
// 1.0: 同じ発言の中の行間は行の高さより小さく、別の人の発言の間は行の高さより大きく空く。
// スクロールの録画 12 本を Vision で読んだ実測では、同じ発言の中の行間は高い方の行の高さの 0.84 倍以下、見出しの無い所の別の人の発言の間は 1.3 倍以上だった
// (CI の実測: https://github.com/bannzai/poppo/actions/runs/47491012214 )
nonisolated let sameMessageMaxGapRatio: CGFloat = 1.0

/// グループのチャットの吹き出しの上に出る発言した人の名前の行とみなす高さの上限 (吹き出しの本文の行の高さに対する倍率)。
/// isGroupSpeakerName(line:previousLine:lines:) は名前のすぐ上の吹き出し、speakerNameLabelIndices(lines:) はすぐ下の吹き出しの本文と比べる
// 0.85: 名前の字は本文より小さい。グループの吹き出しの見本 4 本の文字の行の正解では、名前の行の高さは本文の行の 0.74 倍だった
// (見本: capture-video-case-group-bubble-group-*.mp4 の idealLines。CI の実測: https://github.com/bannzai/poppo/actions/runs/47491012214 )
private nonisolated let speakerNameMaxHeightRatio: CGFloat = 0.85

/// 吹き出しの画面で、line が、グループのチャットの吹き出しの上に出る発言した人の名前 (「早瀬 陸」) か。
/// 名前は本文より小さい字で、すぐ上の吹き出し (previousLine) の下に行の高さより狭い間で来るため、行間だけでは前の吹き出しの続きと見分けられない。
/// 本文より低く、すぐ下に、名前より少し右から始まる高い行 (名前の下の吹き出しの本文) が続く行を名前とみなす
private nonisolated func isGroupSpeakerName(line: RecognizedTextLine, previousLine: RecognizedTextLine, lines: [RecognizedTextLine]) -> Bool {
    // 0.01...0.04: 吹き出しの本文は、名前より吹き出しの余白ぶん右から始まる (speakerNameMaxHeightRatio と同じ見本で 2%)。吹き出しの中で低く読まれた短い行 (「nueva」) は、
    // 下の行と左端がそろう (スクロールの録画の Vision の読み取りで 0%) ため、名前とみなさない
    // (見本: capture-video-case-group-bubble-group-*.mp4 の idealLines。CI の実測: https://github.com/bannzai/poppo/actions/runs/47491012214 )
    line.boundingBox.height < speakerNameMaxHeightRatio * previousLine.boundingBox.height
        && lines.contains {
            $0.boundingBox.minY > line.boundingBox.midY
                && $0.boundingBox.minY - line.boundingBox.maxY < sameMessageMaxGapRatio * max(line.boundingBox.height, $0.boundingBox.height)
                && $0.boundingBox.minX < line.boundingBox.maxX && line.boundingBox.minX < $0.boundingBox.maxX
                && (0.01...0.04).contains($0.boundingBox.minX - line.boundingBox.minX) && $0.boundingBox.height > line.boundingBox.height
        }
}

/// 吹き出しの画面で、吹き出しの上に出る発言した人の名前だけの行 (グループのチャットで相手の吹き出しの上に小さく出る) の、lines の中の位置を返す。
/// 名前の行は翻訳する文ではないため、発言に含めないために使う。すぐ下の行が少し右から始まる、その行より低い行を名前の行の候補とし、候補が同じ左端に 2 つ以上ある時だけ返す
/// (1 つだけの時は、たまたま低く読まれて左端がずれた 1 行の発言かもしれないため残す)。lines は、段をつないで上から下に並べた行
private nonisolated func speakerNameLabelIndices(lines: [RecognizedTextLine]) -> Set<Int> {
    let candidateIndices = lines.indices.dropLast().filter { index in
        // すぐ上の吹き出しではなく下の吹き出しの本文と比べるのは、画面の一番上の名前の行には、すぐ上の吹き出しが無いため。
        // 0.015〜0.04: 名前の行は吹き出しの枠の左端に、吹き出しの文は枠の内側の余白ぶん右に置かれる。実測では文の左端は名前より画面の幅の 1.8〜2.7% 右で、
        // 同じ側の吹き出しの文どうしの左端のずれは 1% 以内だった。
        // 2.0: 名前の行と吹き出しの文の間は、実測では低い方の行の高さの 1.3〜1.6 倍だった。離れた発言を名前の行の下の吹き出しとみなさないための値。
        // 実測は試すケースの録画を Vision で読んだ行 ( https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-case-group-bubble-group-*.mp4 の 4 本)
        lines[index].boundingBox.height < speakerNameMaxHeightRatio * lines[index + 1].boundingBox.height
            && (0.015...0.04).contains(lines[index + 1].boundingBox.minX - lines[index].boundingBox.minX)
            && (0...2.0 * min(lines[index].boundingBox.height, lines[index + 1].boundingBox.height))
                .contains(lines[index + 1].boundingBox.minY - lines[index].boundingBox.maxY)
    }
    return Set(
        candidateIndices.filter { index in
            candidateIndices.contains {
                // 0.01: 名前の行は吹き出しの枠の左端にそろう。実測では名前の行の左端のずれは画面の幅の 0.4% 以内だった
                // (試すケースの録画を Vision で読んだ行: https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-case-group-bubble-group-*.mp4 の 4 本)
                $0 != index && abs(lines[$0].boundingBox.minX - lines[index].boundingBox.minX) <= 0.01
            }
        }
    )
}

/// 行が、左にある行と同じ段の続き (すぐ右に並ぶ) か
nonisolated func continuesRow(leftLine: RecognizedTextLine, line: RecognizedTextLine) -> Bool {
    // 0.5: 名前と時刻は文字の大きさが違っても同じ段に並び、枠の上下の中心が近い。次の段の行は中心が行の高さ以上ずれるため、
    // 低い方の行の高さの半分までを同じ段とみなす。
    // -0.02: 枠のぶれで隣の行と少し重なっても続きとみなす。大きく重なる行 (別の段の行) はつながない。
    // どれも見本の画像の元の HTML (documents/design/chat-screen-samples/) の配置からの見積もり。
    // 見本の画像を Vision で読んだ実測では、名前と時刻の 4 組の間は -0.5%〜2.3%、上下の中心のずれは低い方の行の高さの 15% 以内だった
    // (CI の実測: https://github.com/bannzai/poppo/actions/runs/45587820896 )
    isInSameRow(line: leftLine, otherLine: line) && continuesRowHorizontally(leftLine: leftLine, line: line)
}

/// 上下に続く 2 行が、同じ発言の続きか。isHeaded は、名前と時刻の見出しが 2 つ以上ある画面か。
/// 見出しのある画面では、見出しのすぐ下の本文を、左端がそろっていなくても見出しの続きとする (アイコンの読み方で見出しの左端がずれるため)
nonisolated func continuesMessage(previousLine: RecognizedTextLine, line: RecognizedTextLine, isHeaded: Bool) -> Bool {
    // 高い方の行の高さと比べるのは、吹き出しの短い 2 行目 (「grano.」) の枠が低く読まれ、低い方と比べると同じ発言を分けてしまうため。
    line.boundingBox.minY - previousLine.boundingBox.maxY < sameMessageMaxGapRatio * max(previousLine.boundingBox.height, line.boundingBox.height)
        && ((isHeaded && isMessageHeader(text: previousLine.text))
            || abs(line.boundingBox.minX - previousLine.boundingBox.minX) <= sameMessageMaxLeftEdgeGap)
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

/// 行の末尾の編集済みの印 (「(edited)」「(editado)」「(modifié)」「（編集済み）」) を除いた行を返す。印だけの行は nil を返す。
/// 編集済みの印は本文の最後の行の末尾か、次の行に出て、発言の文ではないため
private nonisolated func lineRemovingEditedMark(line: RecognizedTextLine) -> RecognizedTextLine? {
    let text = line.text.replacing(#/\s*[(（](edited|editado|modifié|編集済み)[)）]\s*$/#.ignoresCase(), with: "")
    return text.isEmpty ? nil : RecognizedTextLine(text: text, boundingBox: line.boundingBox)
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

/// システムのキーボードが映っている時、キーボードとそのすぐ上の入力欄より上にある行だけを返す。映っていない時は lines をそのまま返す。
/// キーボードが出ると入力欄が画面の中ほどまで上がり、isInsideChatArea(line:) の下端では入力欄の文とキーを除けないため
private nonisolated func linesAboveKeyboard(lines: [RecognizedTextLine]) -> [RecognizedTextLine] {
    let keyRowTopEdges = rows(lines: lines).filter { isKeyRow(row: $0) }.map { $0[0].boundingBox.minY }
    // 2 段: キーの段が 1 つだけ見つかった画面 (1 文字の語が横に並んだ発言) をキーボードとみなさないため
    guard keyRowTopEdges.count >= 2 else {
        return lines
    }
    // キーの段の間隔は、一番下の 2 段から求める: キーボードは画面の下にあり、上の方にある 1 文字の語が並んだ発言 (「A B C」) をキーの段として
    // 間隔の計算に混ぜないため
    // 一番下の 2 段の間が実測の間隔 (0.0625) の何段ぶんかを丸めて求め、1 段ぶんの間隔に直す: 間の段を読み落として 2 段ぶんの間を 1 段ぶんとみなすと、
    // 除く範囲が広がってキーボードより上の発言まで除くため。0.0625 は下のコメントの 4 本の実測で、ほかの大きさの端末では測っていない
    let lastKeyRowGap = keyRowTopEdges[keyRowTopEdges.count - 1] - keyRowTopEdges[keyRowTopEdges.count - 2]
    let keyRowPitch = lastKeyRowGap / max(1, (lastKeyRowGap / 0.0625).rounded())
    // キーの段の間隔 2 つぶん上までを除く: キーの 1 段目の上には、変換の候補の段と入力欄がキーの段とほぼ同じ間隔で並ぶ。
    // 実測では、キーの段の間隔は 0.0625、1 段目の上端は 0.688、変換の候補は 0.623、入力欄の文は 0.569、最後の発言の下端は 0.536 以下で、
    // 除く範囲の上端は 0.562〜0.563 になった (試すケースの録画を Vision で読んだ行: https://github.com/bannzai/poppo/actions/runs/47616081332 の
    // capture-video-case-keyboard-scroll-*.mp4 の 4 本)
    let topKeyRowTopEdge = topKeyRowTopEdge(keyRowTopEdges: keyRowTopEdges, keyRowPitch: keyRowPitch, lines: lines)
    return linesAboveInputBar(lines: lines, inputBarBottomEdge: topKeyRowTopEdge, inputBarTopEdge: topKeyRowTopEdge - 2 * keyRowPitch)
}

/// 2 つの段の間を、キーの段の間隔の整数倍とみなす差の上限 (段の間隔に対する倍率)。topKeyRowTopEdge(keyRowTopEdges:keyRowPitch:lines:) と
/// keyboardTopEdge(keyRowTopEdges:keyRowPitch:) に使う
// 0.25: 実測では、キーの段の間隔はどの段の間も 0.0625 で、ずれは 0.001 以内だった (linesAboveKeyboard(lines:) のコメントの 4 本)。
// Vision の枠のぶれを見て広めにとる
private nonisolated let keyRowPitchTolerance: CGFloat = 0.25

/// キーボードのキーの 1 段目の上端 (画像の高さを 1 とした位置) を返す。keyRowTopEdges は、上から下に並んだ、キーの段として読めた段の上端で、1 つ以上ある。
/// lines は画面から読んだすべての行。
/// キーの段として読めた一番上の段が 1 段目とは限らない: Vision はキーの文字を一部しか読まないことがあり、1 段目で読めた文字が 2 つ以下だと、
/// その段はキーの段とみなされない (通しの再現の画面 (PoppoTests/ClosedLoopKeyboardSessionTests.swift の typeWithSystemQwerty) の実測では、
/// 1 段目で読めたのは「t」「e」の 2 文字だけで、2 段目が一番上のキーの段になり、入力欄の文が発言として残った)。
/// 暗い外観では「q」を「9」と読み、1 段目が「t」「9」になった。
/// そのため、読めた一番上の段のちょうど 1 段ぶん上に、1 文字の語 (英字か数字。1 文字の漢字やかなが並ぶ変換の候補の列を数えないため) が 2 つ以上あり、それだけでできた段がある間は、その段もキーの段として上へたどる
private nonisolated func topKeyRowTopEdge(keyRowTopEdges: [CGFloat], keyRowPitch: CGFloat, lines: [RecognizedTextLine]) -> CGFloat {
    let singleLetterRowTopEdges = rows(lines: lines)
        .map { row in (topEdge: row[0].boundingBox.minY, words: row.flatMap { $0.text.split(separator: " ") }) }
        // 2 つ以上: 1 文字の語が 1 つだけの段 (予測の候補の列の「I」) を、キーの段と数えないため
        .filter { row in row.words.count >= 2 && row.words.allSatisfy { $0.count == 1 && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } } }
        .map(\.topEdge)
    // 2 段まで: 文字のキーは 3 段 (日本語のかな入力は 4 段) で、キーの段として 2 段以上読めた後に、読めていない段は多くて 2 段
    return (0..<2).reduce(keyboardTopEdge(keyRowTopEdges: keyRowTopEdges, keyRowPitch: keyRowPitch)) { topEdge, _ in
        singleLetterRowTopEdges.first { abs((topEdge - $0) / keyRowPitch - 1) <= keyRowPitchTolerance } ?? topEdge
    }
}

/// キーボードの一番上のキーの段の上端 (画像の高さを 1 とした位置) を返す。一番下のキーの段から上へ、段の間隔 (keyRowPitch) の 1〜3 段ぶんの間で並ぶ段をたどり、
/// 間が合わなくなった所で止める (それより上の段は、1 文字の語が並んだ発言とみなす)。keyRowTopEdges は、上から下に並んだキーの段の上端で、1 つ以上ある
private nonisolated func keyboardTopEdge(keyRowTopEdges: [CGFloat], keyRowPitch: CGFloat) -> CGFloat {
    let bottomRowTopEdge = keyRowTopEdges[keyRowTopEdges.count - 1]
    return zip(keyRowTopEdges.reversed(), keyRowTopEdges.reversed().dropFirst())
        .prefix { lowerRowTopEdge, upperRowTopEdge in
            // 段の間隔の整数倍と比べるのは、間の段を読み落とした間 (2〜3 段ぶん) も同じキーボードの段とみなすため。
            // 一番下の段から 3 段ぶんまで: 文字のキーは 3 段 (数字の段があれば 4 段) で、それより上の 1 文字の語が並んだ行は発言とみなすため
            abs((lowerRowTopEdge - upperRowTopEdge) / keyRowPitch - ((lowerRowTopEdge - upperRowTopEdge) / keyRowPitch).rounded())
                <= keyRowPitchTolerance
                && (1 - keyRowPitchTolerance...3 + keyRowPitchTolerance).contains((bottomRowTopEdge - upperRowTopEdge) / keyRowPitch)
        }
        .last?.1 ?? bottomRowTopEdge
}

/// 同じ段の行が、キーボードのキーの段か。Vision はキーを「Q」「W」のような 1 文字の行か、「V B N M」のように空白で区切った 1 行として返す
private nonisolated func isKeyRow(row: [RecognizedTextLine]) -> Bool {
    let words = row.flatMap { $0.text.split(separator: " ") }
    let keyCount = words.count { $0.count == 1 && $0.allSatisfy(\.isLetter) }
    // 3 つ: 「I」「a」のような 1 文字の語が 1〜2 つ入った発言の行をキーの段とみなさないため。
    // 半分より多い: 読み落としや読み違い (「123」「return」や記号) が混ざってもキーの段とみなし、1 文字の語を含む文をキーの段とみなさないため。
    // 実測では、キーの段は 4〜9 個の 1 文字の語と、0〜1 個のほかの語でできていた (linesAboveKeyboard(lines:) のコメントの 4 本)
    // 0.4: キーの段は画面の幅いっぱいに並ぶ。実測では、キーの段として読まれた行の左端から右端までは画面の幅の 43.5% 以上だった (同じ 4 本)。
    // 1 文字の語が並んだ短い発言 (「A B C」) をキーの段とみなさないための値
    return keyCount >= 3 && keyCount * 2 > words.count && (row.map(\.boundingBox.maxX).max() ?? 0) - (row.map(\.boundingBox.minX).min() ?? 0) >= 0.4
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
/// 時刻や日付の行の右端が吹き出しの文の届かない所まで画面の端に寄っているか、行の文字が時刻や日付と読める時だけ、一覧とみなす。
/// 右端でも、数字の並んだ時刻や日付の形でも見分けられない時は、すべての行が日付と読めても、日付と読めない右の吹き出しの返事が 1 つでもあれば一覧とみなさない。
/// チャットでない画面の文字を発言として返さないために使う
private nonisolated func showsConversationList(lines: [RecognizedTextLine]) -> Bool {
    let entries = lines.compactMap { nameLine in
        conversationListDateLine(nameLine: nameLine, lines: lines).map { (nameLine: nameLine, dateLine: $0) }
    }
    // 3 つ: 画面に項目が 1〜2 つだけ見つかった時は、発言の横の時刻がたまたま右端に来たチャットの画面かもしれないため
    return entries.count >= 3 && isAlignedInConversationList(edges: entries.map(\.nameLine.boundingBox.minX))
        && isAlignedInConversationList(edges: entries.map(\.dateLine.boundingBox.maxX))
        // 右に寄った短い吹き出し (「OK」) が左の吹き出しと同じ段に並ぶ画面を、日付の並ぶ一覧とみなさないための条件。
        // 0.95: 吹き出しの文は、枠の余白ぶん画面の端から離れる。録画の見本の文字の行の正解 (CaptureVideoSamples/capture-video-samples.json の idealLines) では、
        // 右の吹き出しの文の右端は 0.940 以下、一覧の日付の右端は 0.960 だった。
        // 日付の右に山形の印が並ぶなどで右端が 0.95 に届かない一覧は、時刻か日付の形 (「9:18 AM」「12/1/26」「12月1日」「1.12.26」) の行が 1 つでもあるか、
        // すべての行が日付と読め (「Yesterday」「Dec 1」「2d」)、日付と読めない右の吹き出しの返事が 1 つも無い時に一覧とみなす。
        // 「.」が 1 つだけの数字は、「1.5」のような返事と分けられないため日付の形に入れない。
        // 日付と読めることをすべての行に求めるのは、返事が「Today」のような日付の語の時に、残りの返事で吹き出しと分けるため
        && (entries.allSatisfy { $0.dateLine.boundingBox.maxX >= 0.95 }
            || entries.contains { $0.dateLine.text.contains(#/\d\s?[:\/月]\s?\d|\d\s?\.\s?\d+\s?\.\s?\d/#) }
            || (entries.allSatisfy { isDateText(text: $0.dateLine.text) } && !lines.contains { isRightBubbleReply(line: $0, lines: lines) }))
}

/// 行が、右に寄った吹き出しの、日付と読めない返事か。返事の一部が日付の語 (「2d」) と読めるチャットを、日付の並ぶ一覧と分けるために使う
private nonisolated func isRightBubbleReply(line: RecognizedTextLine, lines: [RecognizedTextLine]) -> Bool {
    // 0.5: 一覧の名前と最後の発言は画面の左から始まるため、右の半分から始まる行だけを見る。
    // 日付の右端と同じ値 (conversationListDateRightEdge) で見ること: 右の吹き出しの右端はそろうため、日付と読めた返事と同じく右の端に届く行だけを返事とみなし、
    // 一覧の右寄りのタブなどの文字を返事とみなさないため。
    // 文字を含むこと: 一覧の日付の下に出る未読の数 (「3」「99+」) を返事とみなさないため。
    // 同じ段の左の行に続かないこと: 一覧の最後の発言が 2 つに分かれて読まれた右の部分を返事とみなさないため
    line.boundingBox.minX >= 0.5 && line.boundingBox.maxX >= conversationListDateRightEdge && line.text.contains(where: \.isLetter) && !isDateText(text: line.text)
        && !lines.contains { $0.boundingBox.minX < line.boundingBox.minX && isInSameRow(line: $0, otherLine: line) && continuesRowHorizontally(leftLine: $0, line: line) }
}

/// 文字の全体が、時刻や日付として読めるか。端末の言語によらず、見本の画面の 4 つの言語 (英語・日本語・スペイン語・フランス語) の
/// 日の語・曜日と、「2d」「3時間前」のような経った時間も日付と読む
private nonisolated func isDateText(text: String) -> Bool {
    // NSDataDetector が読める言語は端末の言語の設定で変わる。実測 (macOS 27) では、言語を英語にすると「Yesterday」「Tuesday」「Dec 1」は日付と読み、
    // 「昨日」「12月1日」は読まなかった。「OK」「10」「了解」は、日本語でも英語でも読まなかった。「2d」「2日前」「Mon」「Just now」は、どちらでも読まなかった
    let textRange = NSRange(text.startIndex..., in: text)
    // 短い略記 (「2d」「1mo」) でない経った時間に「ago」「前」などを求めるのは、「5 min」「2時間」のような返事が並ぶチャットを一覧とみなさないため
    return conversationListDateWords.contains(normalizedDateWord(text: text))
        || text.wholeMatch(
            of:
                #/
                \d+\s?([smhdwyj]|mo)
                |(\d+\s?|an?\s)([smhdwy]|mo|secs?|seconds?|mins?|minutes?|hrs?|hours?|days?|wks?|weeks?|months?|yrs?|years?)\sago|just\snow
                |\d+\s?(秒|分|時間|日|週間|[かヶカヵケ]月|年)前|たった今
                |hace\s(\d+|una?)\s?([smhd]|seg|min|sem|segundos?|minutos?|horas?|días?|semanas?|mes(es)?|años?)\.?|ahora\smismo
                |il\sy\sa\s(\d+|une?)\s?([smhj]|min|sem|secondes?|minutes?|heures?|jours?|semaines?|mois|ans?)\.?|à\sl['’]instant
            /#.ignoresCase()
        ) != nil
        || (try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue))?.firstMatch(in: text, range: textRange)?.range == textRange
}

/// トークの一覧の日付に出る、今・今日・昨日・一昨日と曜日 (略記を含む) の語。normalizedDateWord(text:) でそろえた形で持つ
private nonisolated let conversationListDateWords: Set<String> = Set(
    // closure の引数と返す型を書いているのは、書かないと型の検査が時間切れになるため (CodeQL のビルドで実際に失敗した)
    ["en", "ja", "es", "fr"].flatMap { (languageIdentifier: String) -> [String] in
        let locale = Locale(identifier: languageIdentifier)
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let dayFormatter = RelativeDateTimeFormatter()
        dayFormatter.locale = locale
        dayFormatter.dateTimeStyle = .named
        return calendar.weekdaySymbols + calendar.shortWeekdaySymbols
            + [DateComponents(day: -2), DateComponents(day: -1), DateComponents(day: 0), DateComponents(second: 0)]
            .map { (dateComponents: DateComponents) -> String in dayFormatter.localizedString(from: dateComponents) }
    }
    .map { normalizedDateWord(text: $0) }
    // 1 文字の語 (「月」「火」「今」) は、1 文字の返事と分けられないため除く
    .filter { $0.count > 1 }
)

/// 日付の語を、大文字と小文字・略記の「.」 (「lun.」)・アポストロフィの形の違いを無くした形にして返す
private nonisolated func normalizedDateWord(text: String) -> String {
    text.lowercased().replacing("’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: "."))
}

/// トークの一覧の時刻や日付とみなす行の、右端の下限 (画像の幅を 1 とした位置)。右端がこれより左の行は、画面の右の端に届いていないとみなす
// 0.9: 時刻や日付は画面の右端に寄せて置かれる。実測では右端は 0.963 だった。吹き出しの横の送信時刻 (実測では右端は 0.897 以下) と分けるための値。
// 実測は試すケースの録画を Vision で読んだ行 ( https://github.com/bannzai/poppo/actions/runs/47616081332 の capture-video-case-chat-list-english.mp4 と
// capture-video-case-group-bubble-group-english.mp4)
private nonisolated let conversationListDateRightEdge: CGFloat = 0.9

/// 行がトークの一覧の項目の名前の行なら、同じ段の右端にある時刻や日付の行を返す。そうでなければ nil を返す。
/// 名前の行は項目の最初の行で、下に最後の発言の行が続き、上には続く行が無い。lines は、発言の並ぶ範囲の行
private nonisolated func conversationListDateLine(nameLine: RecognizedTextLine, lines: [RecognizedTextLine]) -> RecognizedTextLine? {
    guard lines.contains(where: { $0.boundingBox.minY > nameLine.boundingBox.minY && continuesMessage(previousLine: nameLine, line: $0, isHeaded: false) }),
        !lines.contains(where: { $0.boundingBox.minY < nameLine.boundingBox.minY && continuesMessage(previousLine: $0, line: nameLine, isHeaded: false) })
    else {
        return nil
    }
    return lines.first { dateLine in
        // continuesRow の許す間より離れていること: 名前のすぐ右に時刻が出る見出し (Slack・Discord) を項目とみなさないため。
        // 0.2: 時刻や日付は短い。conversationListDateRightEdge と同じ録画の実測では幅は 0.117〜0.160 だった (「12/1/26」「Yesterday」)。
        // 左の吹き出しと同じ段にある右の吹き出しの文を、項目の日付とみなさないための値 (日付の書き方は言語ごとに違うため、1 つの項目だけを見るここでは文字で見分けない)
        isInSameRow(line: nameLine, otherLine: dateLine) && dateLine.boundingBox.maxX >= conversationListDateRightEdge && dateLine.boundingBox.width <= 0.2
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

/// 2 つの行が同じ段にあるか (上下の中心が近いか)。値の根拠は continuesRow(leftLine:line:) のコメント
private nonisolated func isInSameRow(line: RecognizedTextLine, otherLine: RecognizedTextLine) -> Bool {
    abs(otherLine.boundingBox.midY - line.boundingBox.midY) <= 0.5 * min(line.boundingBox.height, otherLine.boundingBox.height)
}

/// 行が、左にある行のすぐ右から始まるか (上下の位置は見ない)。値の根拠は continuesRow(leftLine:line:) のコメント
private nonisolated func continuesRowHorizontally(leftLine: RecognizedTextLine, line: RecognizedTextLine) -> Bool {
    (-0.02...sameRowMaxGap).contains(line.boundingBox.minX - leftLine.boundingBox.maxX)
}
