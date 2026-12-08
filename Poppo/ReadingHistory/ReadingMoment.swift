import CoreGraphics
import Foundation

/// 読み取った時点。会話の画面の 1 ページになる、画面の画像と、その時に読んだ発言・翻訳・返信案の組。
/// 本体アプリの中 (端末) にだけ置き、読んでから 14 日が過ぎたものは消す。キーボードからは読まない
nonisolated struct ReadingMoment: Codable, Equatable, Identifiable, Sendable {
    /// 読み取った時点ごとに振る識別子。本体アプリの中に置く画面の画像のファイル名にも使う
    let id: UUID
    /// 画面を読んだ時刻
    let readAt: Date
    /// 画面の上部から読んだままのチャットの名前。読めなかった時は nil
    let chatTitleReadFromScreen: String?
    /// 発言の見出し行から読んだままの、発言した人の名前
    let speakerNames: [String]
    /// この読み取りで選ばれていた訳す先の言語。端末の言語へ訳す時は nil
    var targetLanguageIdentifier: String?
    /// この読み取りで選ばれていた相手との関係。未選択の時は nil
    var chatPartnerRelationship: ChatPartnerRelationship?
    /// その時に画面から読んだ発言と翻訳。画面の上から下の順。足す前に保存した記録は空
    let messages: [TranslatedMessage]
    /// その時に作った返信案。作れなかった時は空
    let replySuggestions: [ReplySuggestion]
    /// 読み取った時の画面の画像の置き場所。足す前に保存した記録は nil
    let screenImage: ScreenImage?
    /// 取り込みの動画の中の位置。スクリーンショットから読んだ時点は nil。
    /// 指している動画が先に消えた時も書き換えない (動画が無い時は「この時点の動画を見る」を出さない)
    let recordingPosition: RecordingPosition?
    /// どのチャットの読み取りか (Chat の id)。チャットの名前を読めなかった時は nil
    var chatID: UUID?
    /// 利用者がこの時点に付けたメモ。付けていない時は nil
    var memo: String?
    /// 取り込みで読んだ時点か。スクリーンショット・動画の場面から読んだ時点は false。
    /// 取り込みの時点は言語と関係を選ばずに残すため、スクリーンショットから読む時の既定の手がかりにしない (addScreenshotReadingMoment)
    let isReadByScreenCapture: Bool
}

nonisolated extension ReadingMoment {
    // 発言と返信案を足す前の記録 (ScreenshotReadingChoice として保存したもの) は、この 2 つのキーを持たないため、無い時は空として読む。
    // 合成される init(from:) は Optional でない配列のキーが無いとエラーにするため書く。memberwise initializer を残すため extension に置く
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        readAt = try container.decode(Date.self, forKey: .readAt)
        chatTitleReadFromScreen = try container.decodeIfPresent(String.self, forKey: .chatTitleReadFromScreen)
        speakerNames = try container.decode([String].self, forKey: .speakerNames)
        targetLanguageIdentifier = try container.decodeIfPresent(String.self, forKey: .targetLanguageIdentifier)
        chatPartnerRelationship = try container.decodeIfPresent(ChatPartnerRelationship.self, forKey: .chatPartnerRelationship)
        messages = try container.decodeIfPresent([TranslatedMessage].self, forKey: .messages) ?? []
        replySuggestions = try container.decodeIfPresent([ReplySuggestion].self, forKey: .replySuggestions) ?? []
        screenImage = try container.decodeIfPresent(ScreenImage.self, forKey: .screenImage)
        recordingPosition = try container.decodeIfPresent(RecordingPosition.self, forKey: .recordingPosition)
        chatID = try container.decodeIfPresent(UUID.self, forKey: .chatID)
        memo = try container.decodeIfPresent(String.self, forKey: .memo)
        // 取り込みで時点を残すより前の記録 (ScreenshotReadingChoice) はこのキーを持たず、どれもスクリーンショットから読んだもののため
        isReadByScreenCapture = try container.decodeIfPresent(Bool.self, forKey: .isReadByScreenCapture) ?? false
    }
}

/// 利用者が入力したメモ (enteredMemo) を、時点に残すメモにして返す。前後の空白と改行を除き、何も残らない時は nil (メモを外す)
nonisolated func savedMemo(enteredMemo: String) -> String? {
    let trimmedMemo = enteredMemo.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmedMemo.isEmpty ? nil : trimmedMemo
}

/// 読み取った時の画面の画像の置き場所
nonisolated enum ScreenImage: Codable, Equatable, Sendable {
    /// 本体アプリの中に置いたファイル (取り込みで読んだ画面)。ファイル名は ReadingMoment の id から決まる
    case appContainerFile
    /// 写真ライブラリにある元のスクリーンショット。利用者が元の画像を消すと、画像は見られなくなる
    case photoLibraryAsset(localIdentifier: String)
}

/// 読み取った時点が、取り込みの動画のどこに当たるか
nonisolated struct RecordingPosition: Codable, Equatable, Sendable {
    /// どの取り込みの動画か (CaptureRecording の id)
    let captureRecordingID: UUID
    /// 動画の先頭から何秒の所か
    let secondsFromStart: Double
}

/// チャット。一覧の 1 行で、会話の画面 1 つに当たる
nonisolated struct Chat: Codable, Equatable, Identifiable, Sendable {
    /// チャットごとに振る識別子
    let id: UUID
    /// 一覧と会話の画面に出す名前。最初は画面の上部から読んだ文字で、利用者が書き換えられる
    var title: String
    /// 画面の上部から読んだままの名前。新しく読んだ画面がこのチャットのものかを比べるのに使う。title を書き換えても変えない
    let titleReadFromScreen: String
    /// 一覧のどのセクションに置くか (ChatSection の id)。置いていない時は nil で、一覧の先頭に並べる
    var sectionID: UUID?
}

/// 一覧のセクション。利用者が自由に作って、チャットを分ける (「Slack」「仕事」など)
nonisolated struct ChatSection: Codable, Equatable, Identifiable, Sendable {
    /// セクションごとに振る識別子
    let id: UUID
    /// 利用者が付けた名前
    var name: String
}

/// 取り込み 1 回の動画。取り込みを始めてから終わるまでを 1 本にする。始めてから 14 日が過ぎたものは消す
nonisolated struct CaptureRecording: Codable, Equatable, Identifiable, Sendable {
    /// 取り込みごとに振る識別子。動画のファイル名にも使う
    let id: UUID
    /// 取り込みを始めた時刻
    let startedAt: Date
}

/// 行から、画面の上部 (ナビゲーションバー) の左右の中央に出ているチャットの名前を読んで返す。
/// 中央に行が無い時 (名前を左に寄せて出すアプリ) は読まない (nil)。戻るボタンのラベル (「‹ Messages」) や右のボタンを名前にして、
/// 同じラベルを出す別の相手を同じチャットとみなさないため
nonisolated func chatTitleReadFromScreen(lines: [RecognizedTextLine]) -> String? {
    // 0.06: ステータスバー (時刻・電波・電池) の文字をチャットの名前にしないため、行の上下の中心がこれより下の行だけを見る。
    // ステータスバーの高さは Dynamic Island のある iPhone で 54pt (画面の高さ 874pt の 6.2%)、ノッチの iPhone で 47pt (844pt の 5.6%) で、
    // 文字の中心はその半分ほどの所に来る。見本の画像 (PoppoTests/ChatScreenSamples/) ではステータスバーの文字の中心が 3.3%、チャットの名前の中心が 8.8% にある
    lines
        .filter {
            $0.boundingBox.midY >= 0.06 && $0.boundingBox.minY < chatAreaTopEdge && !isTimeOnly(text: $0.text)
                // 0.15: ナビゲーションバーの題名は左右の中央に置かれ、行の枠の中心は幅によらず画面の中央に来る。
                // 左端の戻るボタン (中心は画面の幅の 2 割より左) と右端のボタン (8 割より右) を外し、枠のぶれを見込んで中央から 15% までを題名とみなす
                && abs($0.boundingBox.midX - 0.5) <= 0.15
                && !comparableClueText(text: $0.text).isEmpty
        }
        // 題名の下に小さく出る補助の行 (「オンライン」「3 人」) より、題名の方が上にあるため、最も上の行を名前とする
        .min { $0.boundingBox.minY < $1.boundingBox.minY }
        .map(\.text)
}

/// 行から、発言の見出し (名前と、そのすぐ右に別の行として並ぶ時刻) の名前を読んで、画面の上から下の順に返す。同じ名前は 1 つにまとめる。
/// 見出しとするのは、発言の並ぶ範囲の左寄りの行で、すぐ右に時刻で終わる行 (「10:42 AM」「hoy a las 18:05」) が並び、すぐ下に同じ左端の本文の行が続く行だけ。
/// 発言の本文を名前として残さないため、次の行は見出しにしない: 時刻で終わる 1 つの行 (「Meet me at 10:42」)、
/// 吹き出しの中で最後の行の右に時刻が付く行 (下に本文が続かない)、右に寄った利用者の発言の行。
/// 名前と時刻を Vision が 1 つの行として読んだ画面では、名前を読まない (本文の文と見分けられないため)
nonisolated func speakerNames(lines: [RecognizedTextLine]) -> [String] {
    let chatAreaLines = lines.filter { isInsideChatArea(line: $0) }
    return
        chatAreaLines
        .filter { nameLine in
            chatAreaLines.contains { timeLine in
                continuesRow(leftLine: nameLine, line: timeLine)
                    // 時刻の前の語は 3 語まで: 「hoy a las 18:05」のような時刻の書き方を通し、本文の文を時刻の行にしないため
                    && (0...3).contains { leadingWordCount in
                        isTimeOnly(text: timeLine.text.split(separator: " ").dropFirst(leadingWordCount).joined(separator: " "))
                    }
                    && !isShiftedRight(lines: [nameLine, timeLine])
            }
                && chatAreaLines.contains { bodyLine in
                    bodyLine.boundingBox.minY > nameLine.boundingBox.maxY && continuesMessage(previousLine: nameLine, line: bodyLine, isHeaded: false)
                }
        }
        .sorted { $0.boundingBox.minY < $1.boundingBox.minY }
        .map(\.text)
        .reduce(into: [String]()) { names, name in
            if !names.contains(where: { comparableClueText(text: $0) == comparableClueText(text: name) }) {
                names.append(name)
            }
        }
}

/// 手がかりの文字を、別のスクリーンショットから読んだ文字と比べられる形にして返す。文字と数字だけを残し、小文字にそろえる。
/// Vision が名前の間の空白を落とすことがあり (PoppoTests/ChatScreenSamples/chat-screen-samples.json の knownIssue)、
/// 戻るボタンの「‹」やチャンネルの「#」が名前と同じ行に読まれることがあるため
nonisolated func comparableClueText(text: String) -> String {
    String(text.lowercased().filter { $0.isLetter || $0.isNumber })
}

/// 新しく読んだ画面の手がかり (chatTitleReadFromScreen と speakerNames) に最も似ている過去の読み取った時点を pastReadingMoments から返す。
/// 似ているとするのは次の時: 両方でチャットの名前を読めた時はその名前が同じ。どちらかで名前を読めなかった時は、発言した人の名前の半分以上が同じ。
/// 似ている時点が複数ある時は、チャットの名前が同じものの中で新しいものを返す。チャットの名前が同じものが無い時は、
/// 発言した人の名前で似ているものの中で新しいものを返す。
/// 似ているものどうしで重なりの大きさを比べないのは、同じ相手で利用者が最後に選んだ選択を既定にするため
/// (選び直した時に書き換わるのはその読み取りの時点だけで、同じ相手の古い時点は前の選択のまま残る)。
/// 似ている時点が無い時は nil
nonisolated func mostSimilarReadingMoment(
    chatTitleReadFromScreen: String?,
    speakerNames: [String],
    pastReadingMoments: [ReadingMoment]
) -> ReadingMoment? {
    pastReadingMoments
        .compactMap { pastReadingMoment in
            clueSimilarity(
                chatTitles: (chatTitleReadFromScreen, pastReadingMoment.chatTitleReadFromScreen),
                speakerNames: (speakerNames, pastReadingMoment.speakerNames)
            ).map { (pastReadingMoment: pastReadingMoment, similarity: $0) }
        }
        .max { ($0.similarity, $0.pastReadingMoment.readAt) < ($1.similarity, $1.pastReadingMoment.readAt) }?
        .pastReadingMoment
}

/// 2 つの読み取りの手がかりが似ているかと、その強さを返す。似ていない時は nil。
/// チャットの名前が同じ時は 2、発言した人の名前だけで似ている時は 1 (名前が同じ時点を先に選び、同じ強さどうしは新しさで選ぶため)
private nonisolated func clueSimilarity(chatTitles: (String?, String?), speakerNames: ([String], [String])) -> Int? {
    switch (chatTitles.0.map { comparableClueText(text: $0) }, chatTitles.1.map { comparableClueText(text: $0) }) {
    case (let newTitle?, let pastTitle?):
        // 両方で名前を読めた時は名前で決める: 同じ人がいる別のチャンネルは別のチャットのため
        return newTitle == pastTitle ? 2 : nil
    default:
        // 0.5: 片方だけに出ている人より、両方に出ている人の方が多い時に同じ相手とみなす。
        // 1 人だけが重なる別の会話 (自分の名前だけが同じ等) を同じ相手にしないため
        return speakerNamesOverlap(speakerNames: speakerNames) >= 0.5 ? 1 : nil
    }
}

/// 2 つの読み取りの、発言した人の名前の重なり (両方にいる人の数 ÷ どちらかにいる人の数)。どちらも名前が無い時は 0
private nonisolated func speakerNamesOverlap(speakerNames: ([String], [String])) -> Double {
    let newNames = Set(speakerNames.0.map { comparableClueText(text: $0) }.filter { !$0.isEmpty })
    let pastNames = Set(speakerNames.1.map { comparableClueText(text: $0) }.filter { !$0.isEmpty })
    let allNames = newNames.union(pastNames)
    return allNames.isEmpty ? 0 : Double(newNames.intersection(pastNames).count) / Double(allNames.count)
}

/// 画面の上部から読んだチャットの名前 (chatTitleReadFromScreen) に当たるチャットの id と、そのチャットを足した後のチャットの一覧を返す。
/// 名前が同じ (comparableClueText で比べて同じ) チャットが chats にあればその id を返し、一覧は変えない。
/// 無ければ newChatID の新しいチャット (名前は読んだまま、セクションには置かない) を末尾に足す。
/// 名前を読めなかった時と、比べる文字が残らない名前の時は、チャットを決めずに nil と chats をそのまま返す
nonisolated func chatIDAddingChatIfNeeded(chatTitleReadFromScreen: String?, chats: [Chat], newChatID: UUID) -> (chatID: UUID?, chats: [Chat]) {
    guard let chatTitleReadFromScreen, case let comparableTitle = comparableClueText(text: chatTitleReadFromScreen), !comparableTitle.isEmpty else {
        return (nil, chats)
    }
    if let chat = chats.first(where: { comparableClueText(text: $0.titleReadFromScreen) == comparableTitle }) {
        return (chat.id, chats)
    }
    return (newChatID, chats + [Chat(id: newChatID, title: chatTitleReadFromScreen, titleReadFromScreen: chatTitleReadFromScreen, sectionID: nil)])
}

/// 一覧と会話の画面に出す読み取った時点か。発言が 1 つも無い時点 (発言を足す前に保存した記録・発言を読めなかった読み取り) は、
/// 見返す内容が無いため出さず、言語と関係の既定を選ぶ手がかりとしてだけ残す
nonisolated func isShownInReadingHistory(readingMoment: ReadingMoment) -> Bool {
    !readingMoment.messages.isEmpty
}

/// スクリーンショットから読んだ行 (lines) の手がかりと、この読み取りの既定にする言語と関係で、新しい読み取った時点を directoryURL の履歴に足して返す。
/// usesMostSimilarReadingMoment が true で、過去の時点に手がかりが似ているもの (mostSimilarReadingMoment) がある時は、その時点の言語と関係を既定にする。
/// 似ているものが無い時と、usesMostSimilarReadingMoment が false の時 (利用者が既に選び直した時) は、今選ばれている言語と関係
/// (targetLanguageIdentifier・chatPartnerRelationship) を既定にする。発言と返信案は、読み終えた時に updateReadingMoment で書き足す (足す時は空)。
/// screenImage は画面の画像の置き場所、screenImageFileImage は本体アプリの中に置く画像 (screenImage が appContainerFile の時に渡す)。
/// 保存できなかった時はエラーを投げる (既定は返さない)
nonisolated func addScreenshotReadingMoment(
    lines: [RecognizedTextLine],
    targetLanguageIdentifier: String?,
    chatPartnerRelationship: ChatPartnerRelationship?,
    usesMostSimilarReadingMoment: Bool,
    screenImage: ScreenImage?,
    screenImageFileImage: CGImage?,
    id: UUID,
    now: Date,
    directoryURL: URL
) throws -> ReadingMoment {
    let chatTitle = chatTitleReadFromScreen(lines: lines)
    let names = speakerNames(lines: lines)
    // 似ている時点の言語と関係は、未選択 (nil) もそのまま既定にする (その相手では何も選んでいなかったため)
    let (defaultTargetLanguageIdentifier, defaultChatPartnerRelationship) =
        (usesMostSimilarReadingMoment
        ? mostSimilarReadingMoment(
            chatTitleReadFromScreen: chatTitle,
            speakerNames: names,
            // 取り込みの時点は言語と関係を選ばずに残すため、既定の手がかりにしない
            pastReadingMoments: loadReadingMoments(directoryURL: directoryURL, now: now).filter { !$0.isReadByScreenCapture }
        )
        : nil)
        .map { ($0.targetLanguageIdentifier, $0.chatPartnerRelationship) } ?? (targetLanguageIdentifier, chatPartnerRelationship)
    return try upsertReadingMoment(
        readingMoment: ReadingMoment(
            id: id,
            readAt: now,
            chatTitleReadFromScreen: chatTitle,
            speakerNames: names,
            targetLanguageIdentifier: defaultTargetLanguageIdentifier,
            chatPartnerRelationship: defaultChatPartnerRelationship,
            messages: [],
            replySuggestions: [],
            screenImage: screenImage,
            recordingPosition: nil,
            chatID: nil,
            memo: nil,
            isReadByScreenCapture: false
        ),
        screenImageFileImage: screenImageFileImage,
        now: now,
        directoryURL: directoryURL
    )
}

/// 読み取りの画面が文字を読み終えた時に、読み取った時点を足し、その画面で既定にする時点 (言語と関係) と、読み取りを始め直すかを返す。
/// directoryURL が nil (履歴の場所を作れない) の時と、保存できなかった時は、時点 nil と「始め直さない」を返す (今の選択のまま読む。既定を選べないだけで翻訳と返信案は出せるため)。
/// hasUserChangedChoice が true (利用者がこの画面で既に選び直した) の時は、過去の時点を当てない。
/// 始め直すのは、時点の言語と関係が今の選択 (savedTargetLanguageIdentifier は端末に保存してある書き方のまま。未選択は空文字) と違い、
/// 読み取りのタスクの id が変わる時 (defaultChoiceRestartsChatReading)。
/// screenImage・screenImageFileImage は addScreenshotReadingMoment と同じ
func recordScreenshotReading(
    lines: [RecognizedTextLine],
    savedTargetLanguageIdentifier: String,
    chatPartnerRelationship: ChatPartnerRelationship?,
    hasUserChangedChoice: Bool,
    preferredLanguages: [String],
    screenImage: ScreenImage?,
    screenImageFileImage: CGImage?,
    id: UUID,
    now: Date,
    directoryURL: URL?
) -> (readingMoment: ReadingMoment?, restartsReading: Bool) {
    guard
        let readingMoment = directoryURL.flatMap({
            try? addScreenshotReadingMoment(
                lines: lines,
                targetLanguageIdentifier: recordedTargetLanguageIdentifier(savedIdentifier: savedTargetLanguageIdentifier),
                chatPartnerRelationship: chatPartnerRelationship,
                usesMostSimilarReadingMoment: !hasUserChangedChoice,
                screenImage: screenImage,
                screenImageFileImage: screenImageFileImage,
                id: id,
                now: now,
                directoryURL: $0
            )
        })
    else {
        return (readingMoment: nil, restartsReading: false)
    }
    return (
        readingMoment: readingMoment,
        restartsReading: defaultChoiceRestartsChatReading(
            defaultReadingMoment: readingMoment,
            savedTargetLanguageIdentifier: savedTargetLanguageIdentifier,
            chatPartnerRelationship: chatPartnerRelationship,
            preferredLanguages: preferredLanguages
        )
    )
}

/// 取り込み中に読んだ画面を、今の取り込みで前に残した読み取った時点とどう扱うか
nonisolated enum CaptureReadingMomentAction: Equatable {
    /// 新しい読み取った時点として足す
    case add
    /// 前の時点を、同じ id のまま新しく読んだ内容に置き換える
    case replace
    /// まだ残さない。前の時点を残したまま、新しく読んだ内容を、次に時点を作る時か取り込みが終わる時まで持つ
    case hold
}

/// 取り込み中に読んだ画面 (chatTitleReadFromScreen と messages) を、今の取り込みで前に残した読み取った時点 (previousReadingMoment。まだ無い時は nil) に対して
/// どう扱うか (会話が大きく変わったか) を返す。
/// - 前の時点が無い時と、両方で読めたチャットの名前が違う時 (別のチャットに移った) は足す
/// - 前の時点の発言がすべて新しい画面にもある時 (新しい発言が増えただけ・同じ画面) は置き換える (置き換えても見返せなくなる発言が無いため)
/// - 前の時点の発言の半分以上が新しい画面に無い時 (スクロールした・新しい発言に押し出された) は足す
/// - それ以外 (前の時点の発言の一部だけが画面から消えた) は持つ
/// 発言は原文を comparableClueText で比べる (同じ発言でも、映像ごとに文字の読み取りの空白や記号の読み方が変わることがあるため)
nonisolated func captureReadingMomentAction(
    previousReadingMoment: ReadingMoment?,
    chatTitleReadFromScreen: String?,
    messages: [TranslatedMessage]
) -> CaptureReadingMomentAction {
    guard let previousReadingMoment else {
        return .add
    }
    // 片方で名前を読めなかった時は、名前では比べない: 同じチャットでも映像によって名前の行を読めないことがあり、読めなかっただけで時点を分けないため
    if chatTitleReadFromScreen.flatMap({ newTitle in
        previousReadingMoment.chatTitleReadFromScreen.map { comparableClueText(text: $0) != comparableClueText(text: newTitle) }
    }) == true {
        return .add
    }
    let newTexts = Set(messages.map { comparableClueText(text: $0.originalText) })
    let lostCount = previousReadingMoment.messages.filter { !newTexts.contains(comparableClueText(text: $0.originalText)) }.count
    if lostCount == 0 {
        return .replace
    }
    // 半分: 前の時点を置き換えずに持つ間は、前の時点の発言が画面に半分以上残っている。続けてスクロールした時も、
    // 半分が消えた時点で新しい時点を作れば、その画面は前の時点に残った発言とその後の発言を含むため、間の発言を見返せなくなることがない
    // (前の時点を毎回置き換えると、少しずつスクロールした時に前の発言が消えていくため置き換えない)
    return lostCount * 2 >= previousReadingMoment.messages.count ? .add : .hold
}

/// 取り込み中に持っておいた画面の発言 (heldMessages) のうち、前に残した時点の発言 (previousMessages) にも、
/// 新しく読んだ画面の発言 (newMessages) にも無いものがあるか。ある時は、新しい画面を扱う前に、持っておいた画面を時点として残す
/// (大きくスクロールした・別のチャットに移った・スクロールを戻した時に、持っておいた画面にしか映らなかった発言を見返せなくしないため)。
/// 発言は captureReadingMomentAction と同じく原文を comparableClueText で比べる
nonisolated func heldMessagesWouldBeLost(heldMessages: [TranslatedMessage], previousMessages: [TranslatedMessage], newMessages: [TranslatedMessage]) -> Bool {
    let keptTexts = Set((previousMessages + newMessages).map { comparableClueText(text: $0.originalText) })
    return heldMessages.contains { !keptTexts.contains(comparableClueText(text: $0.originalText)) }
}

/// 履歴 (読み取った時点) を検索し、query が発言の原文・訳文・メモ・チャットの名前 (利用者が付けた名前と、画面から読んだ名前) のどれかに含まれる時点を、新しい順に返す。
/// 大文字と小文字は区別しない。query が空白だけの時は空を返す。一覧と会話の画面に出さない時点 (isShownInReadingHistory) は返さない
nonisolated func searchReadingMoments(query: String, readingMoments: [ReadingMoment], chats: [Chat]) -> [ReadingMoment] {
    let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedQuery.isEmpty else {
        return []
    }
    return
        readingMoments
        .filter { readingMoment in
            isShownInReadingHistory(readingMoment: readingMoment)
                && (readingMoment.messages.flatMap { [$0.originalText, $0.translatedText] }
                    + [readingMoment.memo, readingMoment.chatTitleReadFromScreen].compactMap { $0 }
                    + chats.filter { $0.id == readingMoment.chatID }.map(\.title))
                    .contains { $0.localizedStandardContains(trimmedQuery) }
        }
        .sorted { $0.readAt > $1.readAt }
}

/// 一覧のセクション (sectionID。nil はセクションに置かない一覧の先頭) に並べるチャットを、最後に読んだ時点の新しい順に返す。
/// 一覧と会話の画面に出す時点 (isShownInReadingHistory) が 1 つも無いチャットは並べない (開いても見返す内容が無いため)
nonisolated func chatsInReadingHistorySection(sectionID: UUID?, chats: [Chat], readingMoments: [ReadingMoment]) -> [Chat] {
    chats
        .filter { $0.sectionID == sectionID }
        .compactMap { chat in
            latestShownReadingMoment(chatID: chat.id, readingMoments: readingMoments).map { (chat: chat, latestReadAt: $0.readAt) }
        }
        .sorted { $0.latestReadAt > $1.latestReadAt }
        .map(\.chat)
}

/// チャット (chatID) の時点のうち、一覧と会話の画面に出すもの (isShownInReadingHistory) で最も新しいものを返す。無い時は nil
nonisolated func latestShownReadingMoment(chatID: UUID, readingMoments: [ReadingMoment]) -> ReadingMoment? {
    readingMoments
        .filter { $0.chatID == chatID && isShownInReadingHistory(readingMoment: $0) }
        .max { $0.readAt < $1.readAt }
}

/// 会話の画面で横に送って見返す、チャット (chatID) の時点を、古い順 (左から右へ時間が進む順) に返す。一覧と会話の画面に出さない時点は除く
nonisolated func readingMomentsOfChat(chatID: UUID, readingMoments: [ReadingMoment]) -> [ReadingMoment] {
    readingMoments
        .filter { $0.chatID == chatID && isShownInReadingHistory(readingMoment: $0) }
        .sorted { $0.readAt < $1.readAt }
}

/// チャットの名前を読めなかった時点 (chatID が nil) のうち、一覧と会話の画面に出すものを、新しい順に返す。
/// 一覧では、チャットの行の後に、時点ごとの行として並べる
nonisolated func readingMomentsWithoutChat(readingMoments: [ReadingMoment]) -> [ReadingMoment] {
    readingMoments
        .filter { $0.chatID == nil && isShownInReadingHistory(readingMoment: $0) }
        .sorted { $0.readAt > $1.readAt }
}
