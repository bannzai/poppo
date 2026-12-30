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
    /// messages の訳文を作った訳す先の言語 (Locale.Language の maximalIdentifier)。訳文の無い時点 (読み終える前・読めなかった時点) は nil。
    /// 発言を足す前に保存した記録 (ScreenshotReadingChoice) は、その時に選ばれていた言語 (端末の言語の時は nil) を持つ。
    /// 訳す先の言語の選択はチャット (Chat) が持ち、この値は作った時の記録だけで、次の読み取りの選択には使わない
    let targetLanguageIdentifier: String?
    /// その時に画面から読んだ発言と翻訳。画面の上から下の順。足す前に保存した記録は空
    let messages: [TranslatedMessage]
    /// その時に作った返信案。作れなかった時は空
    let replySuggestions: [ReplySuggestion]
    /// 読み取った時の画面の画像の置き場所。足す前に保存した記録は nil
    let screenImage: ScreenImage?
    /// どの取り込みで読んだかと、その取り込みの動画の中の位置。スクリーンショットから読んだ時点は nil。
    /// 指している動画が先に消えた時も書き換えない (動画が無い時は「この時点の動画を見る」を出さない)
    let recordingPosition: RecordingPosition?
    /// どのチャットの読み取りか (Chat の id)。チャットの名前を読めなかった時は nil
    var chatID: UUID?
    /// 利用者がこの時点に付けたメモ。付けていない時は nil
    var memo: String?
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
        messages = try container.decodeIfPresent([TranslatedMessage].self, forKey: .messages) ?? []
        replySuggestions = try container.decodeIfPresent([ReplySuggestion].self, forKey: .replySuggestions) ?? []
        screenImage = try container.decodeIfPresent(ScreenImage.self, forKey: .screenImage)
        recordingPosition = try container.decodeIfPresent(RecordingPosition.self, forKey: .recordingPosition)
        chatID = try container.decodeIfPresent(UUID.self, forKey: .chatID)
        memo = try container.decodeIfPresent(String.self, forKey: .memo)
    }
}

/// 利用者が入力した文 (enteredText。時点のメモ・チャットの返信の指示) を、残す文にして返す。前後の空白と改行を除き、何も残らない時は nil (その項目を外す)
nonisolated func savedText(enteredText: String) -> String? {
    let trimmedText = enteredText.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmedText.isEmpty ? nil : trimmedText
}

/// 読み取った時の画面の画像の置き場所
nonisolated enum ScreenImage: Codable, Equatable, Sendable {
    /// 本体アプリの中に置いたファイル (取り込みで読んだ画面)。ファイル名は ReadingMoment の id から決まる
    case appContainerFile
    /// 写真ライブラリにある元のスクリーンショット。利用者が元の画像を消すと、画像は見られなくなる
    case photoLibraryAsset(localIdentifier: String)
}

/// 読み取った時点が、どの取り込みで読まれ、その取り込みの動画のどこに当たるか
nonisolated struct RecordingPosition: Codable, Equatable, Sendable {
    /// どの取り込みで読んだか (CaptureRecording の id。動画のファイル名にも使う)
    let captureRecordingID: UUID
    /// 動画の先頭から何秒の所か。その画面が動画に無い時 (動画が大きさの上限に達した・書けなくなった後や、動画を書く用意ができなかった時に読んだ時点、待っても動画に書けなかった画面を読んだ時点) は nil
    let secondsFromStart: Double?
}

/// チャット。一覧の 1 行で、会話の画面 1 つに当たる。画面の上部から読んだ名前で自動で作るものと、利用者が本体アプリで自分で足すものがある
nonisolated struct Chat: Codable, Equatable, Identifiable, Sendable {
    /// チャットごとに振る識別子
    let id: UUID
    /// 一覧と会話の画面に出す名前。画面から自動で作ったチャットは、最初は画面の上部から読んだ文字。利用者が書き換えられる
    var title: String
    /// 画面の上部から読んだままの名前。新しく読んだ画面がこのチャットのものかを比べるのに使う。title を書き換えても変えない。
    /// 利用者が自分で足したチャットは nil で、画面と比べるのには title を使う (chatMatchingTitle)。
    /// nil のチャットは、読み取った時点が無くても残す (removeExpiredReadingHistory)
    let titleReadFromScreen: String?
    /// 一覧のどのセクションに置くか (ChatSection の id)。置いていない時は nil で、一覧の先頭に並べる
    var sectionID: UUID?
    /// このチャットの発言を訳す先の言語 (Locale.Language の maximalIdentifier)。このチャットで選んでいない時は nil で、
    /// アプリ全体で選んでいる言語で訳す (readingTargetLanguage(selectedChatID:chatTitleReadFromScreen:chats:appTargetLanguage:))。
    // nil: 足す前に保存したチャットと、新しく足したチャットの既定。Codable が作る読み込みはキーの無い Optional を nil にし、memberwise initializer で省けるよう var にする
    var targetLanguageIdentifier: String? = nil
    /// このチャットの相手との関係。返信案の口調にだけ使う。未選択の時は nil
    /// (アプリ全体で選んでいる関係は使わない。readingChatPartnerRelationship(selectedChatID:chatTitleReadFromScreen:chats:appChatPartnerRelationship:))。
    // nil: 足す前に保存したチャットと、新しく足したチャットの既定 (targetLanguageIdentifier と同じ理由で var にする)
    var chatPartnerRelationship: ChatPartnerRelationship? = nil
    /// 利用者が選んだアイコン。選んでいない時は nil で、名前の頭文字を出す (ChatIconView)。
    // nil: 足す前に保存したチャットと、画面から自動で作ったチャットの既定 (targetLanguageIdentifier と同じ理由で var にする)
    var icon: ChatIcon? = nil
    /// 利用者がこのチャットに書いた返信の指示 (例: 「敬語で短く」)。返信案を作るモデルへの指示の文に足す (replyGuidanceInstruction(replyGuidance:))。
    /// 書いていない時は nil。本体アプリのチャットのメニューか、Poppo のキーボードの中 (KeyboardReplyGuidanceRequest で本体アプリに渡る) から書く
    // nil: 足す前に保存したチャットと、新しく足したチャットの既定 (targetLanguageIdentifier と同じ理由で var にする)
    var replyGuidance: String? = nil
    /// 返信の指示を最後に書き換えた時刻 (本体アプリで保存した時刻か、キーボードで保存を押した時刻)。1 度も書き換えていない時は nil。
    /// キーボードが書いた頼みのうち、この時刻より後に保存を押したものだけを当てる (もう当てた頼みと、後から本体アプリで書き直す前の頼みで、指示を戻さないため)
    // nil: 足す前に保存したチャットと、新しく足したチャットの既定 (targetLanguageIdentifier と同じ理由で var にする)
    var replyGuidanceChangedAt: Date? = nil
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

/// 画面の上部から読んだチャットの名前 (chatTitleReadFromScreen) に当たるチャットの id と、そのチャットを足した後のチャットの一覧を返す。
/// 名前が同じ (comparableClueText で比べて同じ) チャットが chats にあればその id を返し、一覧は変えない。
/// 無ければ newChatID の新しいチャット (名前は読んだまま、セクションには置かない) を末尾に足す。
/// 名前を読めなかった時と、比べる文字が残らない名前の時は、チャットを決めずに nil と chats をそのまま返す
nonisolated func chatIDAddingChatIfNeeded(chatTitleReadFromScreen: String?, chats: [Chat], newChatID: UUID) -> (chatID: UUID?, chats: [Chat]) {
    guard let chatTitleReadFromScreen, !comparableClueText(text: chatTitleReadFromScreen).isEmpty else {
        return (nil, chats)
    }
    if let chat = chatMatchingTitle(chatTitleReadFromScreen: chatTitleReadFromScreen, chats: chats) {
        return (chat.id, chats)
    }
    return (newChatID, chats + [Chat(id: newChatID, title: chatTitleReadFromScreen, titleReadFromScreen: chatTitleReadFromScreen, sectionID: nil)])
}

/// 画面の上部から読んだチャットの名前 (chatTitleReadFromScreen) に当たるチャットを chats から返す。
/// 画面から読んだままの名前 (Chat.titleReadFromScreen。利用者が自分で足したチャットは title) が comparableClueText で比べて同じものを当たるとする。
/// 当たるチャットが 2 つ以上ある時は、chats の先に並ぶ方を返す。
/// 名前を読めなかった時・比べる文字が残らない名前の時・当たるチャットが無い時は nil
nonisolated func chatMatchingTitle(chatTitleReadFromScreen: String?, chats: [Chat]) -> Chat? {
    guard let chatTitleReadFromScreen, case let comparableTitle = comparableClueText(text: chatTitleReadFromScreen), !comparableTitle.isEmpty else {
        return nil
    }
    return chats.first { comparableClueText(text: $0.titleReadFromScreen ?? $0.title) == comparableTitle }
}

/// 読み取りの設定 (訳す先の言語・相手との関係) と入れ先に使うチャットを chats から返す。selectedChatID はキーボードで選ばれているチャットの識別子
/// (選ばれていない時と、スクリーンショットから読む時は nil)、chatTitleReadFromScreen はその読み取りで画面から読んだチャットの名前 (読めなかった時は nil)。
/// 選ばれているチャットが chats にある時は、画面から読んだ名前が違ってもそのチャットを返す (利用者が自分で選んだものを、自動の判定で上書きしないため)。
/// 選ばれていない時と、選ばれているチャットが chats に無い時 (選んだ後に消えた) は、名前に当たるチャット (chatMatchingTitle)。どちらも無い時は nil
nonisolated func readingChat(selectedChatID: UUID?, chatTitleReadFromScreen: String?, chats: [Chat]) -> Chat? {
    chats.first { $0.id == selectedChatID } ?? chatMatchingTitle(chatTitleReadFromScreen: chatTitleReadFromScreen, chats: chats)
}

/// 読み取りで発言を訳す先の言語を返す。selectedChatID と chatTitleReadFromScreen は、読み取りに使うチャットを決める手がかり (readingChat)、
/// chats は履歴のチャット、appTargetLanguage はアプリ全体で選んでいる言語 (selectedTargetLanguage(userDefaults:preferredLanguages:))。
/// 読み取りに使うチャットで言語を選んでいる時はその言語、それ以外は appTargetLanguage
nonisolated func readingTargetLanguage(
    selectedChatID: UUID?,
    chatTitleReadFromScreen: String?,
    chats: [Chat],
    appTargetLanguage: Locale.Language
) -> Locale.Language {
    readingChat(selectedChatID: selectedChatID, chatTitleReadFromScreen: chatTitleReadFromScreen, chats: chats)?.targetLanguageIdentifier
        .map { Locale.Language(identifier: $0) } ?? appTargetLanguage
}

/// 読み取りで返信案を作るモデルに渡す、利用者がチャットに書いた返信の指示を返す (nil は書いていない)。selectedChatID と chatTitleReadFromScreen は、
/// 読み取りに使うチャットを決める手がかり (readingChat)、chats は履歴のチャット。読み取りに使うチャットの指示を返し、チャットが無い時は nil
/// (指示はチャットごとに書くもので、アプリ全体の値は無い)
nonisolated func readingReplyGuidance(selectedChatID: UUID?, chatTitleReadFromScreen: String?, chats: [Chat]) -> String? {
    readingChat(selectedChatID: selectedChatID, chatTitleReadFromScreen: chatTitleReadFromScreen, chats: chats)?.replyGuidance
}

/// 読み取りで返信案の口調に使う相手との関係を返す (nil は未選択)。selectedChatID と chatTitleReadFromScreen は、読み取りに使うチャットを決める手がかり
/// (readingChat)、chats は履歴のチャット、appChatPartnerRelationship はアプリ全体で選んでいる関係 (selectedChatPartnerRelationship(userDefaults:))。
/// キーボードで選ばれているチャットが chats にある時は、そのチャットで選んだ関係を使う (未選択なら未選択)。
/// 選ばれていない時は、チャットの名前を読めたなら、その名前に当たるチャットで選んだ関係だけを使い、チャットで未選択の時と、まだチャットが無い
/// (初めて読んだ相手) 時は未選択にする (関係は相手ごとに違うため、ほかの相手に選んだ関係を当てない)。
/// 選ばれているチャットが無く、名前も読めなかった時だけ appChatPartnerRelationship を使う
nonisolated func readingChatPartnerRelationship(
    selectedChatID: UUID?,
    chatTitleReadFromScreen: String?,
    chats: [Chat],
    appChatPartnerRelationship: ChatPartnerRelationship?
) -> ChatPartnerRelationship? {
    if let selectedChat = chats.first(where: { $0.id == selectedChatID }) {
        return selectedChat.chatPartnerRelationship
    }
    guard let chatTitleReadFromScreen, !comparableClueText(text: chatTitleReadFromScreen).isEmpty else {
        return appChatPartnerRelationship
    }
    return chatMatchingTitle(chatTitleReadFromScreen: chatTitleReadFromScreen, chats: chats)?.chatPartnerRelationship
}

/// 一覧と会話の画面に出す読み取った時点か。発言が 1 つも無い時点 (発言を足す前に保存した記録・読み終える前の時点・発言を読めなかった読み取り) は、
/// 見返す内容が無いため出さない
nonisolated func isShownInReadingHistory(readingMoment: ReadingMoment) -> Bool {
    !readingMoment.messages.isEmpty
}

/// スクリーンショットから読んだ行 (lines) の手がかり (チャットの名前・発言した人の名前) で、新しい読み取った時点を directoryURL の履歴に足して返す。
/// 返す時点の chatID は、読んだチャットの名前のチャット (無ければ足したチャット。upsertReadingMoment)。
/// 発言・返信案・訳した言語は、読み終えた時に updateReadingMoment で書き足す (足す時は空)。
/// screenImage は画面の画像の置き場所、screenImageFileImage は本体アプリの中に置く画像 (screenImage が appContainerFile の時に渡す)。
/// screenImage が appContainerFile で screenImageFileImage が nil (画像を作れなかった) の時は、画像の無い時点として残す
/// (置かない画像を指す時点にしないため)。写真ライブラリの画像 (photoLibraryAsset) は、画像を渡さなくても識別子を残す。
/// 保存できなかった時はエラーを投げる
nonisolated func addScreenshotReadingMoment(
    lines: [RecognizedTextLine],
    screenImage: ScreenImage?,
    screenImageFileImage: CGImage?,
    id: UUID,
    now: Date,
    directoryURL: URL
) throws -> ReadingMoment {
    try upsertReadingMoment(
        readingMoment: ReadingMoment(
            id: id,
            readAt: now,
            chatTitleReadFromScreen: chatTitleReadFromScreen(lines: lines),
            speakerNames: speakerNames(lines: lines),
            targetLanguageIdentifier: nil,
            messages: [],
            replySuggestions: [],
            screenImage: screenImage == .appContainerFile && screenImageFileImage == nil ? nil : screenImage,
            recordingPosition: nil,
            chatID: nil,
            memo: nil
        ),
        screenImageFileImage: screenImageFileImage,
        now: now,
        directoryURL: directoryURL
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
    if readsOtherChat(previousReadingMoment: previousReadingMoment, chatTitleReadFromScreen: chatTitleReadFromScreen) {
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

/// 新しく読んだ画面 (chatTitleReadFromScreen) が、前に残した時点 (previousReadingMoment) と別のチャットか。両方で読めたチャットの名前が違う時だけ true。
/// 片方で名前を読めなかった時は、名前では比べず false (同じチャットでも映像によって名前の行を読めないことがあり、読めなかっただけで時点を分けないため)
nonisolated func readsOtherChat(previousReadingMoment: ReadingMoment, chatTitleReadFromScreen: String?) -> Bool {
    chatTitleReadFromScreen.flatMap { newTitle in
        previousReadingMoment.chatTitleReadFromScreen.map { comparableClueText(text: $0) != comparableClueText(text: newTitle) }
    } == true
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

/// 一覧のセクション (sectionID。nil はセクションに置かない一覧の先頭) に並べるチャットを返す。
/// 一覧と会話の画面に出す時点 (isShownInReadingHistory) があるチャットを、最後に読んだ時点の新しい順に並べ、
/// その後に、時点が 1 つも無い、利用者が自分で足したチャット (titleReadFromScreen が nil) を chats の順に並べる。
/// 画面から自動で作ったチャットで時点が 1 つも無いものは並べない (開いても見返す内容が無く、次に期間を過ぎた記録を消す時に消えるため)
nonisolated func chatsInReadingHistorySection(sectionID: UUID?, chats: [Chat], readingMoments: [ReadingMoment]) -> [Chat] {
    chats
        .filter { $0.sectionID == sectionID }
        .compactMap { chat in
            latestShownReadingMoment(chatID: chat.id, readingMoments: readingMoments).map { (chat: chat, latestReadAt: $0.readAt) }
        }
        .sorted { $0.latestReadAt > $1.latestReadAt }
        .map(\.chat)
        + chats.filter {
            $0.sectionID == sectionID && $0.titleReadFromScreen == nil
                && latestShownReadingMoment(chatID: $0.id, readingMoments: readingMoments) == nil
        }
}

/// 最初の画面の一覧に出すものがあるか。一覧と会話の画面に出す時点 (isShownInReadingHistory) が 1 つでもある時と、
/// 利用者が自分で足したチャット (titleReadFromScreen が nil。時点が無くても一覧に並べる) がある時に true を返す。
/// false の時、最初の画面は一覧の代わりに、まだ読み取りが無い案内を出す
nonisolated func hasChatsShownInReadingHistory(chats: [Chat], readingMoments: [ReadingMoment]) -> Bool {
    readingMoments.contains { isShownInReadingHistory(readingMoment: $0) } || chats.contains { $0.titleReadFromScreen == nil }
}

/// 最初の画面の上のタブに並べるチャットを返す。一覧に並ぶチャット (chatsInReadingHistorySection) を、一覧の上からの順
/// (セクションに置いていないチャット、作ったセクション (chatSections) の順) に左から並べる。
/// 一覧に並ばないチャット (画面から自動で作ったチャットで時点が 1 つも無いもの) はタブにも並べない
nonisolated func chatsInReadingHistoryTabs(chats: [Chat], chatSections: [ChatSection], readingMoments: [ReadingMoment]) -> [Chat] {
    ([nil] + chatSections.map { Optional($0.id) })
        .flatMap { chatsInReadingHistorySection(sectionID: $0, chats: chats, readingMoments: readingMoments) }
}

/// 最初の画面のタブで、履歴を読み直した後に見せるチャットの id を返す。nil は一覧のタブ。
/// 選んでいたチャット (selectedChatID) がタブに並んでいれば (tabChats) そのまま、
/// 並ばなくなった時 (チャットを消した・残す期間を過ぎた・全部消した) と選んでいなかった時は nil
nonisolated func retainedReadingHistoryTabChatID(selectedChatID: UUID?, tabChats: [Chat]) -> UUID? {
    tabChats.contains { $0.id == selectedChatID } ? selectedChatID : nil
}

/// チャット (chatID) の時点のうち、一覧と会話の画面に出すもの (isShownInReadingHistory) で最も新しいものを返す。無い時は nil
nonisolated func latestShownReadingMoment(chatID: UUID, readingMoments: [ReadingMoment]) -> ReadingMoment? {
    readingMoments
        .filter { $0.chatID == chatID && isShownInReadingHistory(readingMoment: $0) }
        .max { $0.readAt < $1.readAt }
}

/// チャット (chatID) に、残す期間の中の時点 (readingMoments) が 1 つも無いか。一覧と会話の画面に出さない時点 (発言の無い時点) も数える。
/// 「チャットを消す」を出すかと、消してよいか (deleteChatWithoutReadingMoments) を、同じ条件で決めるのに使う
nonisolated func chatHasNoReadingMoments(chatID: UUID, readingMoments: [ReadingMoment]) -> Bool {
    !readingMoments.contains { $0.chatID == chatID }
}

/// readingMoment を入れるチャット (chatID) が chats に無い時 (キーボードで選んだ後に、利用者が本体アプリで消した) は、chatID を nil にした時点を返す。
/// chats にある時と、もともと nil の時は readingMoment のまま返す。時点を新しく保存する直前に通す
/// (消えたチャットの識別子を持つ時点は、一覧のどこにも出ないため。nil にした時点は、保存する時に画面から読んだ名前のチャットに入る: upsertReadingMoment)
nonisolated func readingMomentInExistingChat(readingMoment: ReadingMoment, chats: [Chat]) -> ReadingMoment {
    guard !chats.contains(where: { $0.id == readingMoment.chatID }) else {
        return readingMoment
    }
    var readingMomentWithoutChat = readingMoment
    readingMomentWithoutChat.chatID = nil
    return readingMomentWithoutChat
}

/// 会話の画面で横に送って見返す、チャット (chatID) の時点を、古い順 (左から右へ時間が進む順) に返す。一覧と会話の画面に出さない時点は除く
nonisolated func readingMomentsOfChat(chatID: UUID, readingMoments: [ReadingMoment]) -> [ReadingMoment] {
    readingMoments
        .filter { $0.chatID == chatID && isShownInReadingHistory(readingMoment: $0) }
        .sorted { $0.readAt < $1.readAt }
}

/// 会話の画面で、時点 (readingMoments) を読み直した後に見せる時点の id を返す。見せていた時点 (selectedReadingMomentID) が残っていればそのまま、
/// 無くなった時 (残す期間を過ぎた・nil) は最も新しい時点 (readingMoments の最後。古い順のため)、時点が無い時は nil
nonisolated func retainedReadingMomentID(selectedReadingMomentID: UUID?, readingMoments: [ReadingMoment]) -> UUID? {
    readingMoments.contains { $0.id == selectedReadingMomentID } ? selectedReadingMomentID : readingMoments.last?.id
}

/// チャットの名前を読めなかった時点 (chatID が nil) のうち、一覧と会話の画面に出すものを、新しい順に返す。
/// 一覧では、チャットの行の後に、時点ごとの行として並べる
nonisolated func readingMomentsWithoutChat(readingMoments: [ReadingMoment]) -> [ReadingMoment] {
    readingMoments
        .filter { $0.chatID == nil && isShownInReadingHistory(readingMoment: $0) }
        .sorted { $0.readAt > $1.readAt }
}
