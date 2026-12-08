import CoreGraphics
import Foundation
import Testing

@testable import Poppo

/// テストごとに別の、空の履歴のディレクトリを作って返す。ほかのテストと本体アプリの履歴を混ぜないため
func makeReadingHistoryDirectoryURL() throws -> URL {
    try prepareReadingHistoryDirectory(
        directoryURL: FileManager.default.temporaryDirectory.appendingPathComponent("ReadingHistoryTests-\(UUID().uuidString)", isDirectory: true)
    )
}

/// テストごとに別の、まだ無いディレクトリの下の場所を返す (書き込めない場所として使う)
private func makeMissingReadingHistoryDirectoryURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("ReadingHistoryTests-missing-\(UUID().uuidString)")
        .appendingPathComponent("reading-history", isDirectory: true)
}

/// 読み取りの画面で利用者が言語と関係を選び直した時と同じに、directoryURL の時点 (id) の言語と関係を書き換える
private func updateReadingMomentChoice(
    id: UUID,
    targetLanguageIdentifier: String?,
    chatPartnerRelationship: ChatPartnerRelationship?,
    now: Date,
    directoryURL: URL
) throws {
    try updateReadingMoment(id: id, now: now, directoryURL: directoryURL) { readingMoment in
        var updatedReadingMoment = readingMoment
        updatedReadingMoment.targetLanguageIdentifier = targetLanguageIdentifier
        updatedReadingMoment.chatPartnerRelationship = chatPartnerRelationship
        return updatedReadingMoment
    }
}

/// 文字の読み取りの偽物が返す、チャットの画面の行。ステータスバーの時刻と電波、上部のチャットの名前 (chatTitle。nil は上部に文字が無い画面)、
/// 発言ごとの見出し (speakers の名前と、その右に別の行として並ぶ時刻) と本文を、見本の画像 (PoppoTests/ChatScreenSamples/) と同じ並びで置く
private func chatScreenLines(chatTitle: String?, speakers: [String]) -> [RecognizedTextLine] {
    [
        RecognizedTextLine(text: "9:41", boundingBox: CGRect(x: 0.08, y: 0.025, width: 0.1, height: 0.02)),
        RecognizedTextLine(text: "5G", boundingBox: CGRect(x: 0.86, y: 0.025, width: 0.06, height: 0.02)),
    ]
        + (chatTitle.map { [RecognizedTextLine(text: $0, boundingBox: CGRect(x: 0.33, y: 0.078, width: 0.34, height: 0.02))] } ?? [])
        + speakers.enumerated().flatMap { index, speaker in
            threadMessageLines(name: speaker, time: "10:42 AM", body: "Message \(index)", top: 0.2 + 0.1 * CGFloat(index))
        }
}

/// 全員の発言が左に並ぶチャット (Slack) の 1 つの発言の行。名前 (name) と、その右に別の行として並ぶ時刻 (time) の見出しを top の高さに置き、
/// 本文 (body) をすぐ下に同じ左端で置く。位置は見本の画像 (chat-screen-sample-thread-light-english.png) の配置に合わせる
private func threadMessageLines(name: String, time: String, body: String, top: CGFloat) -> [RecognizedTextLine] {
    [
        RecognizedTextLine(text: name, boundingBox: CGRect(x: 0.16, y: top, width: 0.25, height: 0.02)),
        RecognizedTextLine(text: time, boundingBox: CGRect(x: 0.43, y: top, width: 0.12, height: 0.02)),
        RecognizedTextLine(text: body, boundingBox: CGRect(x: 0.16, y: top + 0.03, width: 0.6, height: 0.02)),
    ]
}

/// テストの記録の、読んだ時刻の基準。値に意味は無く、テストの結果が実行した日時で変わらないよう固定する
let testReadAt = Date(timeIntervalSinceReferenceDate: 800_000_000)

/// テストで比べる過去の読み取った時点を作る。どの記録が選ばれたかは関係 (relationship) で見分ける。
/// 言語は、どの記録でも同じ es-Latn-ES にする (テストの端末の言語 (ja-JP・en-US) と違う言語にして、未選択と見分けるため)
private func pastReadingMoment(
    chatTitle: String?,
    speakerNames: [String],
    relationship: ChatPartnerRelationship?,
    // testReadAt: 読んだ時刻の順を見ないテストでは、どの記録も同じ時刻でよいため
    readAt: Date = testReadAt
) -> ReadingMoment {
    ReadingMoment(
        id: UUID(),
        readAt: readAt,
        chatTitleReadFromScreen: chatTitle,
        speakerNames: speakerNames,
        targetLanguageIdentifier: "es-Latn-ES",
        chatPartnerRelationship: relationship,
        messages: [],
        replySuggestions: [],
        screenImage: nil,
        recordingPosition: nil,
        chatID: nil,
        memo: nil,
        isReadByScreenCapture: false
    )
}

/// 画面の上部の段から、チャットの名前を読むこと。ステータスバーの時刻と電波、戻るボタンの「‹」はチャットの名前にしないこと
@Test func chatTitleIsReadFromNavigationBarExcludingStatusBarAndBackButton() {
    #expect(
        chatTitleReadFromScreen(
            lines: chatScreenLines(chatTitle: "# design-review", speakers: [])
                + [RecognizedTextLine(text: "‹", boundingBox: CGRect(x: 0.03, y: 0.078, width: 0.03, height: 0.02))]
        ) == "# design-review"
    )
}

/// 上部の段に文字が無く、ステータスバーにだけ文字がある画面では、チャットの名前を読まない (nil) こと。
/// ステータスバーの文字を名前にすると、どの画面も同じチャットになってしまうため
@Test func chatTitleIsNilWhenOnlyStatusBarHasText() {
    #expect(chatTitleReadFromScreen(lines: chatScreenLines(chatTitle: nil, speakers: ["Mira Solberg"])) == nil)
}

/// 上部の段の境目: 行の上下の中心がステータスバーの範囲 (6% より上) の行は名前にせず、すぐ下の行は名前にすること。
/// 発言の並ぶ範囲 (上端 12%) から始まる行は名前にせず、その直前から始まる行は名前にすること
@Test func chatTitleBoundariesAreStatusBarAndChatArea() {
    let line = { (text: String, minY: CGFloat) in RecognizedTextLine(text: text, boundingBox: CGRect(x: 0.3, y: minY, width: 0.4, height: 0.02)) }

    // 高さ 0.02 の行の上下の中心は minY + 0.01
    #expect(chatTitleReadFromScreen(lines: [line("Carrier name", 0.049)]) == nil)
    #expect(chatTitleReadFromScreen(lines: [line("Harbor Books", 0.051)]) == "Harbor Books")
    #expect(chatTitleReadFromScreen(lines: [line("First message", 0.12)]) == nil)
    #expect(chatTitleReadFromScreen(lines: [line("Harbor Books", 0.119)]) == "Harbor Books")
}

/// 上部の段の時刻だけの行と、文字と数字の無い行 (「‹」だけ) は、チャットの名前にしないこと
@Test func chatTitleIgnoresTimeOnlyAndSymbolOnlyLines() {
    #expect(
        chatTitleReadFromScreen(lines: [RecognizedTextLine(text: "10:42 AM", boundingBox: CGRect(x: 0.3, y: 0.078, width: 0.4, height: 0.02))])
            == nil
    )
    #expect(
        chatTitleReadFromScreen(lines: [RecognizedTextLine(text: "‹ ‹", boundingBox: CGRect(x: 0.3, y: 0.078, width: 0.4, height: 0.02))])
            == nil
    )
}

/// 見出し (名前と、その右の時刻) から発言した人の名前を、画面の上から下の順に読み、同じ人 (空白と大文字小文字の違いを含む) は 1 つにまとめること。
/// 時刻の前に語が付く時刻の行 (「hoy a las 18:05」) も見出しの時刻として読み、名前には含めないこと
@Test func speakerNamesAreReadFromHeaderRowsWithoutDuplicates() {
    #expect(
        speakerNames(
            lines: threadMessageLines(name: "Mira Solberg", time: "10:42 AM", body: "Can someone review?", top: 0.2)
                + threadMessageLines(name: "水瀬 あおい", time: "14:05", body: "確認をお願いします。", top: 0.3)
                + threadMessageLines(name: "MiraSolberg", time: "10:47 AM", body: "Thanks!", top: 0.4)
                + threadMessageLines(name: "luna_verde", time: "hoy a las 18:05", body: "¿Alguien?", top: 0.5)
        ) == ["Mira Solberg", "水瀬 あおい", "luna_verde"]
    )
}

/// 時刻で終わる発言の本文を、名前として読まないこと: 1 つの行で時刻で終わる本文 (「Meet me at 10:42」)、
/// 吹き出しの中で最後の行の右に時刻が付く本文 (下に本文が続かない)、本文の右の行が 4 語以上の文で時刻で終わる時
@Test func speakerNamesIgnoreMessageBodiesEndingWithTime() {
    let line = { (text: String, x: CGFloat, y: CGFloat) in RecognizedTextLine(text: text, boundingBox: CGRect(x: x, y: y, width: 0.25, height: 0.02)) }

    // 1 つの行で時刻で終わる本文で、下に次の本文が続く
    #expect(speakerNames(lines: [line("Meet me at 10:42", 0.16, 0.2), line("See you", 0.16, 0.23)]).isEmpty)
    // 吹き出しの最後の行の右に時刻 (下に本文が続かない)
    #expect(speakerNames(lines: [line("Bonjour", 0.16, 0.2), line("10:42", 0.43, 0.2)]).isEmpty)
    // 残る経路の記録: 同じ吹き出しのすぐ下に次の吹き出しが詰めて並ぶと、位置と形では見出しと見分けられず名前として読む
    // (documents/DIRECTION.md の 2026-11-27 の行と、プライバシーポリシーの「発言の一部が含まれる場合」)。見分けられるようになったら、ここを空に直す
    #expect(speakerNames(lines: [line("Bonjour", 0.16, 0.2), line("10:42", 0.43, 0.2), line("See you", 0.16, 0.23)]) == ["Bonjour"])
    // 右の行が 4 語以上の文で時刻で終わる (時刻の行ではない)
    #expect(
        speakerNames(lines: [line("Mira Solberg", 0.16, 0.2), line("we can meet at 10:42", 0.43, 0.2), line("Body", 0.16, 0.23)]).isEmpty
    )
    // 時刻の前の語が 3 語なら時刻の行として読む (上の 4 語の場合と対になる境目)
    #expect(
        speakerNames(lines: [line("luna_verde", 0.16, 0.2), line("hoy a las 18:05", 0.43, 0.2), line("Body", 0.16, 0.23)]) == ["luna_verde"]
    )
}

/// 右に寄った利用者の発言の行と、発言の並ぶ範囲の外 (上部のバー) の行は、見出しの形でも名前として読まないこと
@Test func speakerNamesIgnoreUserMessagesAndRowsOutsideChatArea() {
    let line = { (text: String, x: CGFloat, y: CGFloat) in RecognizedTextLine(text: text, boundingBox: CGRect(x: x, y: y, width: 0.2, height: 0.02)) }

    #expect(speakerNames(lines: [line("Sure thing", 0.5, 0.2), line("10:42", 0.72, 0.2), line("See you", 0.5, 0.23)]).isEmpty)
    #expect(speakerNames(lines: [line("Mira Solberg", 0.16, 0.07), line("10:42", 0.38, 0.07), line("Body", 0.16, 0.1)]).isEmpty)
}

/// 手がかりの文字は、空白・記号・大文字小文字の違いを無視して比べられる形になること
@Test func comparableClueTextIgnoresSpacesSymbolsAndCase() {
    #expect(comparableClueText(text: "‹ # Design-Review") == comparableClueText(text: "#design review"))
    #expect(comparableClueText(text: "水瀬 あおい") == comparableClueText(text: "水瀬あおい"))
    #expect(comparableClueText(text: "# design-review") != comparableClueText(text: "# design"))
}

/// チャットの名前が一致する時: 発言した人の名前が違っても、その過去の記録を返すこと
@Test func mostSimilarChoiceMatchesSameChatTitle() {
    let sameChat = pastReadingMoment(chatTitle: "# design-review", speakerNames: ["Mira Solberg"], relationship: .coworker)

    #expect(
        mostSimilarReadingMoment(
            chatTitleReadFromScreen: "#design review",
            speakerNames: ["Priya Nakamoto"],
            pastReadingMoments: [pastReadingMoment(chatTitle: "Harbor Books", speakerNames: [], relationship: .stranger), sameChat]
        ) == sameChat
    )
}

/// チャットの名前が一致しない時: 発言した人が同じでも、別のチャットとして記録を返さない (nil) こと
@Test func mostSimilarChoiceDoesNotMatchDifferentChatTitleEvenWithSameSpeakers() {
    #expect(
        mostSimilarReadingMoment(
            chatTitleReadFromScreen: "# random",
            speakerNames: ["Mira Solberg", "Tobias Lindqvist"],
            pastReadingMoments: [pastReadingMoment(chatTitle: "# design-review", speakerNames: ["Mira Solberg", "Tobias Lindqvist"], relationship: .coworker)]
        ) == nil
    )
}

/// チャットの名前を読めず、発言した人の名前が一部だけ一致する時: 半分以上が同じなら記録を返し、半分より少なければ返さないこと
@Test func mostSimilarChoiceMatchesPartialSpeakersOnlyWhenHalfOrMoreOverlap() {
    let pastGroup = pastReadingMoment(chatTitle: nil, speakerNames: ["Mira Solberg", "Tobias Lindqvist"], relationship: .coworker)

    // 3 人のうち 2 人が同じ (2/3)
    #expect(
        mostSimilarReadingMoment(
            chatTitleReadFromScreen: nil,
            speakerNames: ["Mira Solberg", "Tobias Lindqvist", "Priya Nakamoto"],
            pastReadingMoments: [pastGroup]
        ) == pastGroup
    )
    // 2 人のうち 1 人が同じ (1/2。境目)
    #expect(
        mostSimilarReadingMoment(chatTitleReadFromScreen: nil, speakerNames: ["Mira Solberg"], pastReadingMoments: [pastGroup])
            == pastGroup
    )
    // 3 人のうち 1 人だけが同じ (1/3)
    #expect(
        mostSimilarReadingMoment(
            chatTitleReadFromScreen: nil,
            speakerNames: ["Mira Solberg", "Priya Nakamoto"],
            pastReadingMoments: [pastGroup]
        ) == nil
    )
    // 片方だけでチャットの名前を読めた時も、発言した人の名前で比べる
    #expect(
        mostSimilarReadingMoment(
            chatTitleReadFromScreen: "# design-review",
            speakerNames: ["Mira Solberg", "Tobias Lindqvist"],
            pastReadingMoments: [pastGroup]
        ) == pastGroup
    )
}

/// 手がかりが何も無い読み取りどうし (チャットの名前も発言した人の名前も読めない) は、似ているとしないこと
@Test func mostSimilarChoiceDoesNotMatchWhenNoClueIsRead() {
    #expect(
        mostSimilarReadingMoment(
            chatTitleReadFromScreen: nil,
            speakerNames: [],
            pastReadingMoments: [pastReadingMoment(chatTitle: nil, speakerNames: [], relationship: .coworker)]
        ) == nil
    )
}

/// 似ている記録が複数ある時: チャットの名前が同じ記録を、発言した人の名前だけが同じ記録より先に選び、
/// どちらも同じくらい似ている時は新しい記録を選ぶこと
@Test func mostSimilarChoicePrefersSameTitleThenNewest() {
    let newer = pastReadingMoment(chatTitle: "# design-review", speakerNames: [], relationship: .friendOrFamily, readAt: testReadAt.addingTimeInterval(100))

    #expect(
        mostSimilarReadingMoment(
            chatTitleReadFromScreen: "# design-review",
            speakerNames: ["Mira Solberg"],
            pastReadingMoments: [
                pastReadingMoment(chatTitle: "# design-review", speakerNames: [], relationship: .coworker, readAt: testReadAt),
                // 発言した人の名前だけが同じで、最も新しい記録
                pastReadingMoment(chatTitle: nil, speakerNames: ["Mira Solberg"], relationship: .stranger, readAt: testReadAt.addingTimeInterval(200)),
                newer,
            ]
        ) == newer
    )
}

/// 読み出す時点: 読んでから 14 日を過ぎた時点を除き (ちょうど 14 日は除き、その 1 秒前は残す)、新しい順に並べること
@Test func loadReadingMomentsDropsRecordsOlderThan14Days() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let now = testReadAt
    let fourteenDays: TimeInterval = 14 * 24 * 60 * 60
    let justKept = pastReadingMoment(chatTitle: "B", speakerNames: [], relationship: nil, readAt: now.addingTimeInterval(-fourteenDays + 1))
    let newest = pastReadingMoment(chatTitle: "C", speakerNames: [], relationship: nil, readAt: now)
    try saveReadingHistoryFile(
        value: [justKept, pastReadingMoment(chatTitle: "A", speakerNames: [], relationship: nil, readAt: now.addingTimeInterval(-fourteenDays)), newest],
        fileURL: readingMomentsFileURL(directoryURL: directoryURL)
    )

    #expect(loadReadingMoments(directoryURL: directoryURL, now: now) == [newest, justKept])
}

/// 読み出す時点: 件数では減らさず、期間の中の時点は 200 件を超えても全部残すこと (足す前は 200 件までにしていた。見返すために 14 日分を残すため)
@Test func loadReadingMomentsKeepsMoreThan200RecordsWithinRetention() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let readingMoments = (0..<201).map {
        pastReadingMoment(chatTitle: "Chat \($0)", speakerNames: [], relationship: nil, readAt: testReadAt.addingTimeInterval(-Double($0)))
    }
    try saveReadingHistoryFile(value: readingMoments, fileURL: readingMomentsFileURL(directoryURL: directoryURL))

    #expect(loadReadingMoments(directoryURL: directoryURL, now: testReadAt) == readingMoments)
}

/// 記録が無い時と、記録として読めない中身の時は、空の記録として読むこと
@Test func loadReadingMomentsIsEmptyWhenFileIsMissingOrBroken() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    #expect(loadReadingMoments(directoryURL: directoryURL, now: Date()).isEmpty)

    try Data("not json".utf8).write(to: readingMomentsFileURL(directoryURL: directoryURL))
    #expect(loadReadingMoments(directoryURL: directoryURL, now: Date()).isEmpty)
}

/// 相手 A で言語と関係を選び、相手 B で別のものを選んだ後に、A のスクリーンショットを読むと、A で選んだものが既定になること。
/// 直前に選んだもの (B の選択) ではないことで、相手ごとに覚えていることを確かめる
@Test func addChoiceUsesChoiceOfSameChatNotLastChoice() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let now = testReadAt
    _ = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: ["Mira Solberg"]),
        targetLanguageIdentifier: "en-Latn-US",
        chatPartnerRelationship: .coworker,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now,
        directoryURL: directoryURL
    )
    _ = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "Harbor Books", speakers: ["Harbor Books"]),
        targetLanguageIdentifier: "fr-Latn-FR",
        chatPartnerRelationship: .superiorOrClient,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now.addingTimeInterval(60),
        directoryURL: directoryURL
    )

    let choiceForA = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: ["Tobias Lindqvist"]),
        targetLanguageIdentifier: "fr-Latn-FR",
        chatPartnerRelationship: .superiorOrClient,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now.addingTimeInterval(120),
        directoryURL: directoryURL
    )

    #expect(choiceForA.targetLanguageIdentifier == "en-Latn-US")
    #expect(choiceForA.chatPartnerRelationship == .coworker)
    #expect(choiceForA.chatTitleReadFromScreen == "# design-review")
    #expect(choiceForA.speakerNames == ["Tobias Lindqvist"])
    #expect(loadReadingMoments(directoryURL: directoryURL, now: now.addingTimeInterval(120)).count == 3)
}

/// 前に読んだことの無い相手のスクリーンショットでは、今選ばれている (直前に選んだ) 言語と関係が既定になり、そのまま記録されること
@Test func addChoiceUsesCurrentChoiceForUnknownChat() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let now = testReadAt
    _ = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        targetLanguageIdentifier: "en-Latn-US",
        chatPartnerRelationship: .coworker,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now,
        directoryURL: directoryURL
    )

    let choice = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "Harbor Books", speakers: []),
        targetLanguageIdentifier: "fr-Latn-FR",
        chatPartnerRelationship: .stranger,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now.addingTimeInterval(60),
        directoryURL: directoryURL
    )

    #expect(choice.targetLanguageIdentifier == "fr-Latn-FR")
    #expect(choice.chatPartnerRelationship == .stranger)
    #expect(loadReadingMoments(directoryURL: directoryURL, now: now.addingTimeInterval(60)).first == choice)
}

/// 似ている過去の記録で何も選んでいなかった (端末の言語・関係は未選択) 時は、今の選択ではなく未選択を既定にすること
@Test func addChoiceKeepsUnselectedChoiceOfSameChat() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let now = testReadAt
    _ = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        targetLanguageIdentifier: nil,
        chatPartnerRelationship: nil,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now,
        directoryURL: directoryURL
    )

    let choice = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        targetLanguageIdentifier: "fr-Latn-FR",
        chatPartnerRelationship: .stranger,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now.addingTimeInterval(60),
        directoryURL: directoryURL
    )

    #expect(choice.targetLanguageIdentifier == nil)
    #expect(choice.chatPartnerRelationship == nil)
}

/// 同じチャットを取り込みで読んだ時点 (言語と関係を選ばずに残す) が、スクリーンショットで読んだ時点より新しくても、
/// スクリーンショットで選んだ言語と関係を既定にすること。動画を残せなかった取り込みの時点 (動画の位置が無い) も既定にしないこと
@Test func addChoiceIgnoresNewerCaptureReadingOfSameChat() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    _ = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        targetLanguageIdentifier: "en-Latn-US",
        chatPartnerRelationship: .coworker,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt,
        directoryURL: directoryURL
    )
    for recordingPosition in [RecordingPosition(captureRecordingID: UUID(), secondsFromStart: 1), nil] {
        _ = try upsertReadingMoment(
            readingMoment: ReadingMoment(
                id: UUID(),
                readAt: testReadAt.addingTimeInterval(30),
                chatTitleReadFromScreen: "# design-review",
                speakerNames: [],
                targetLanguageIdentifier: nil,
                chatPartnerRelationship: nil,
                messages: [TranslatedMessage(originalText: "Hi", translatedText: "訳")],
                replySuggestions: [],
                screenImage: nil,
                recordingPosition: recordingPosition,
                chatID: nil,
                memo: nil,
                isReadByScreenCapture: true
            ),
            screenImageFileImage: nil,
            now: testReadAt.addingTimeInterval(30),
            directoryURL: directoryURL
        )
    }

    let choice = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        targetLanguageIdentifier: "fr-Latn-FR",
        chatPartnerRelationship: .stranger,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt.addingTimeInterval(60),
        directoryURL: directoryURL
    )

    #expect(choice.targetLanguageIdentifier == "en-Latn-US")
    #expect(choice.chatPartnerRelationship == .coworker)
    #expect(!choice.isReadByScreenCapture)
}

/// 取り込みで時点を残すより前の記録 (取り込みで読んだかのキーが無い) は、スクリーンショットから読んだ時点として読むこと
@Test func readingMomentWithoutCaptureKeyIsReadAsScreenshotReading() throws {
    #expect(
        try JSONDecoder().decode(
            [ReadingMoment].self,
            from: Data(#"[{"id":"00000000-0000-0000-0000-0000000000AB","readAt":800000000,"speakerNames":[]}]"#.utf8)
        ).map(\.isReadByScreenCapture) == [false]
    )
}

/// 利用者が既に選び直していた時 (usesMostSimilarReadingMoment が false) は、似ている記録があっても今の選択を既定にして記録すること
@Test func addChoiceIgnoresPastChoiceWhenUserAlreadyChose() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let now = testReadAt
    _ = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        targetLanguageIdentifier: "en-Latn-US",
        chatPartnerRelationship: .coworker,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now,
        directoryURL: directoryURL
    )

    let choice = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        targetLanguageIdentifier: "fr-Latn-FR",
        chatPartnerRelationship: .friendOrFamily,
        usesMostSimilarReadingMoment: false,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now.addingTimeInterval(60),
        directoryURL: directoryURL
    )

    #expect(choice.targetLanguageIdentifier == "fr-Latn-FR")
    #expect(choice.chatPartnerRelationship == .friendOrFamily)
}

/// 既定になった言語と関係を選び直すと、その読み取りの記録が書き換わり、次に同じ相手を読んだ時は選び直したものが既定になること
@Test func updatedChoiceBecomesDefaultForNextReadingOfSameChat() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let now = testReadAt
    let firstChoiceID = UUID()
    _ = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        targetLanguageIdentifier: "en-Latn-US",
        chatPartnerRelationship: .coworker,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: firstChoiceID,
        now: now,
        directoryURL: directoryURL
    )
    try updateReadingMomentChoice(
        id: firstChoiceID,
        targetLanguageIdentifier: "de-Latn-DE",
        chatPartnerRelationship: .superiorOrClient,
        now: now.addingTimeInterval(10),
        directoryURL: directoryURL
    )

    let nextChoice = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        targetLanguageIdentifier: "en-Latn-US",
        chatPartnerRelationship: .coworker,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now.addingTimeInterval(60),
        directoryURL: directoryURL
    )

    #expect(nextChoice.targetLanguageIdentifier == "de-Latn-DE")
    #expect(nextChoice.chatPartnerRelationship == .superiorOrClient)
}

/// 書き換える記録が無い時 (消えた時) は、ほかの記録を書き換えず、記録を足さないこと
@Test func updateChoiceDoesNothingForMissingRecord() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let now = testReadAt
    let choice = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        targetLanguageIdentifier: "en-Latn-US",
        chatPartnerRelationship: .coworker,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now,
        directoryURL: directoryURL
    )

    try updateReadingMomentChoice(
        id: UUID(),
        targetLanguageIdentifier: "de-Latn-DE",
        chatPartnerRelationship: .stranger,
        now: now,
        directoryURL: directoryURL
    )

    #expect(loadReadingMoments(directoryURL: directoryURL, now: now) == [choice])
}

/// 記録を足す時に、残す期間を過ぎた記録を消すこと
@Test func addChoiceDropsExpiredRecords() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let now = testReadAt
    try saveReadingHistoryFile(
        value: [pastReadingMoment(chatTitle: "# design-review", speakerNames: [], relationship: .coworker, readAt: now.addingTimeInterval(-15 * 24 * 60 * 60))],
        fileURL: readingMomentsFileURL(directoryURL: directoryURL)
    )

    let choice = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        targetLanguageIdentifier: nil,
        chatPartnerRelationship: .stranger,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now,
        directoryURL: directoryURL
    )

    // 期間を過ぎた記録の選択 (仕事の仲間) は既定にならない
    #expect(choice.chatPartnerRelationship == .stranger)
    #expect(try JSONDecoder().decode([ReadingMoment].self, from: Data(contentsOf: readingMomentsFileURL(directoryURL: directoryURL))) == [choice])
}

/// 似ている記録が複数ある時: チャットの名前が同じ記録どうしでも、発言した人の名前だけで似ている記録どうしでも、
/// 重なりの大きさによらず新しい記録を選ぶこと (同じ相手で利用者が最後に選んだ選択を既定にするため)
@Test func mostSimilarChoicePrefersNewerRegardlessOfOverlap() {
    let newerWithSmallerOverlap = pastReadingMoment(
        chatTitle: "# design-review",
        speakerNames: ["Priya Nakamoto"],
        relationship: .stranger,
        readAt: testReadAt.addingTimeInterval(100)
    )
    #expect(
        mostSimilarReadingMoment(
            chatTitleReadFromScreen: "# design-review",
            speakerNames: ["Mira Solberg", "Tobias Lindqvist"],
            pastReadingMoments: [
                pastReadingMoment(
                    chatTitle: "# design-review",
                    speakerNames: ["Mira Solberg", "Tobias Lindqvist"],
                    relationship: .coworker,
                    readAt: testReadAt
                ),
                newerWithSmallerOverlap,
            ]
        ) == newerWithSmallerOverlap
    )

    // 2 人のうち 1 人が同じ (1/2) で、似ているが重なりが小さい新しい記録
    let namesOnlySmallerOverlapNewer = pastReadingMoment(
        chatTitle: nil,
        speakerNames: ["Mira Solberg"],
        relationship: .stranger,
        readAt: testReadAt.addingTimeInterval(100)
    )
    #expect(
        mostSimilarReadingMoment(
            chatTitleReadFromScreen: nil,
            speakerNames: ["Mira Solberg", "Tobias Lindqvist"],
            pastReadingMoments: [
                pastReadingMoment(
                    chatTitle: nil,
                    speakerNames: ["Mira Solberg", "Tobias Lindqvist"],
                    relationship: .coworker,
                    readAt: testReadAt
                ),
                namesOnlySmallerOverlapNewer,
            ]
        ) == namesOnlySmallerOverlapNewer
    )
}

/// 新しい読み取りでチャットの名前を読めず、過去の記録だけに名前がある時も、発言した人の名前で比べること
@Test func mostSimilarChoiceUsesSpeakersWhenOnlyPastChoiceHasTitle() {
    let pastWithTitle = pastReadingMoment(chatTitle: "# design-review", speakerNames: ["Mira Solberg", "Tobias Lindqvist"], relationship: .coworker)

    #expect(
        mostSimilarReadingMoment(
            chatTitleReadFromScreen: nil,
            speakerNames: ["Mira Solberg", "Tobias Lindqvist"],
            pastReadingMoments: [pastWithTitle]
        ) == pastWithTitle
    )
    #expect(
        mostSimilarReadingMoment(chatTitleReadFromScreen: nil, speakerNames: ["Priya Nakamoto"], pastReadingMoments: [pastWithTitle]) == nil
    )
}

/// 手がかりの文字は数字も残すこと (数字だけが違うチャンネルを同じ相手にしないため)
@Test func comparableClueTextKeepsDigits() {
    #expect(comparableClueText(text: "# team-1") != comparableClueText(text: "# team-2"))
    #expect(comparableClueText(text: "# team-1") == "team1")
}

/// 記録を書き込めない場所 (無いディレクトリ) では、時点を足す時と保存する時にエラーを投げること
@Test func readingMomentsThrowWhenFileCannotBeWritten() {
    let unwritableDirectoryURL = makeMissingReadingHistoryDirectoryURL()

    #expect(throws: (any Error).self) {
        try addScreenshotReadingMoment(
            lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
            targetLanguageIdentifier: nil,
            chatPartnerRelationship: nil,
            usesMostSimilarReadingMoment: true,
            screenImage: nil,
            screenImageFileImage: nil,
            id: UUID(),
            now: Date(),
            directoryURL: unwritableDirectoryURL
        )
    }
    #expect(throws: (any Error).self) {
        try saveReadingHistoryFile(value: [ReadingMoment](), fileURL: readingMomentsFileURL(directoryURL: unwritableDirectoryURL))
    }
}

/// 時点を足した後の、履歴のディレクトリと記録のファイルは、端末のバックアップから外れていること (記録には相手の名前が入り、端末の外へ出さないため)
@Test func savedReadingHistoryFilesAreExcludedFromBackup() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()

    _ = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        targetLanguageIdentifier: nil,
        chatPartnerRelationship: nil,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt,
        directoryURL: directoryURL
    )

    for url in [directoryURL, readingMomentsFileURL(directoryURL: directoryURL), chatsFileURL(directoryURL: directoryURL)] {
        #expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}

/// 過去の記録の既定を当てた時に読み取りを始め直すか: 言語だけが違う時・関係だけが違う時・両方違う時は始め直し、
/// どちらも同じ時は始め直さないこと
@Test func defaultChoiceRestartsReadingWhenLanguageOrRelationshipDiffers() {
    // 既定は es-Latn-ES と仕事の仲間 (pastReadingMoment の言語)
    let restarts = { (savedTargetLanguageIdentifier: String, chatPartnerRelationship: ChatPartnerRelationship?) in
        defaultChoiceRestartsChatReading(
            defaultReadingMoment: pastReadingMoment(chatTitle: "# design-review", speakerNames: [], relationship: .coworker),
            savedTargetLanguageIdentifier: savedTargetLanguageIdentifier,
            chatPartnerRelationship: chatPartnerRelationship,
            preferredLanguages: ["ja-JP"]
        )
    }

    #expect(restarts("fr-Latn-FR", .coworker))
    #expect(restarts("es-Latn-ES", .stranger))
    #expect(restarts("fr-Latn-FR", .stranger))
    #expect(!restarts("es-Latn-ES", .coworker))
}

/// 保存の書き方だけが違い、訳す先の言語が同じ時は始め直さないこと: 記録は未選択 (端末の言語へ訳す) で、今は端末の言語と同じ言語を選んでいる時と、
/// その逆の時。始め直すと見込んで読み取りを止めると、.task(id:) が動き直さず画面が読み取り中のまま止まるため
@Test func defaultChoiceDoesNotRestartReadingWhenOnlySavedFormDiffers() {
    var unselectedChoice = pastReadingMoment(chatTitle: "# design-review", speakerNames: [], relationship: nil)
    unselectedChoice.targetLanguageIdentifier = nil
    #expect(
        !defaultChoiceRestartsChatReading(
            defaultReadingMoment: unselectedChoice,
            savedTargetLanguageIdentifier: "en-Latn-US",
            chatPartnerRelationship: nil,
            preferredLanguages: ["en-US"]
        )
    )

    var deviceLanguageChoice = unselectedChoice
    deviceLanguageChoice.targetLanguageIdentifier = "en-Latn-US"
    #expect(
        !defaultChoiceRestartsChatReading(
            defaultReadingMoment: deviceLanguageChoice,
            savedTargetLanguageIdentifier: "",
            chatPartnerRelationship: nil,
            preferredLanguages: ["en-US"]
        )
    )
}

/// 記録が 2 件以上ある時に書き換えると、指定した id の記録だけが変わり、ほかの記録はそのままであること
@Test func updateChoiceChangesOnlyRecordWithGivenID() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let targetChoice = pastReadingMoment(chatTitle: "# design-review", speakerNames: [], relationship: .coworker)
    let otherChoice = pastReadingMoment(chatTitle: "Harbor Books", speakerNames: [], relationship: .stranger)
    try saveReadingHistoryFile(value: [targetChoice, otherChoice], fileURL: readingMomentsFileURL(directoryURL: directoryURL))

    try updateReadingMomentChoice(
        id: targetChoice.id,
        targetLanguageIdentifier: "de-Latn-DE",
        chatPartnerRelationship: .superiorOrClient,
        now: testReadAt,
        directoryURL: directoryURL
    )

    let choices = loadReadingMoments(directoryURL: directoryURL, now: testReadAt)
    #expect(choices.first { $0.id == targetChoice.id }?.chatPartnerRelationship == .superiorOrClient)
    #expect(choices.first { $0.id == targetChoice.id }?.targetLanguageIdentifier == "de-Latn-DE")
    #expect(choices.first { $0.id == otherChoice.id } == otherChoice)
}

/// 読み取りの画面が文字を読み終えた時: 前に読んだ同じ相手の記録があれば、その言語と関係を既定にして読み取りを始め直すこと。
/// 2 回目に開いた同じ相手では、記録が足されて 2 件になること
@MainActor @Test func recordScreenshotReadingAppliesPastChoiceOfSameChatAndRestarts() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let lines = chatScreenLines(chatTitle: "# design-review", speakers: ["Mira Solberg"])
    let first = recordScreenshotReading(
        lines: lines,
        savedTargetLanguageIdentifier: "da-Latn-DK",
        chatPartnerRelationship: .coworker,
        hasUserChangedChoice: false,
        preferredLanguages: ["en-US"],
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt,
        directoryURL: directoryURL
    )
    #expect(first.readingMoment?.chatPartnerRelationship == .coworker)
    #expect(!first.restartsReading)

    let second = recordScreenshotReading(
        lines: lines,
        savedTargetLanguageIdentifier: "nl-Latn-NL",
        chatPartnerRelationship: .friendOrFamily,
        hasUserChangedChoice: false,
        preferredLanguages: ["en-US"],
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt.addingTimeInterval(60),
        directoryURL: directoryURL
    )

    #expect(second.readingMoment?.targetLanguageIdentifier == "da-Latn-DK")
    #expect(second.readingMoment?.chatPartnerRelationship == .coworker)
    #expect(second.restartsReading)
    #expect(loadReadingMoments(directoryURL: directoryURL, now: testReadAt.addingTimeInterval(60)).count == 2)
}

/// 利用者が文字を読み終える前に選び直していた時は、前に読んだ同じ相手の記録を当てず、今の選択で記録して始め直さないこと
@MainActor @Test func recordScreenshotReadingKeepsChoiceWhenUserAlreadyChose() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let lines = chatScreenLines(chatTitle: "# design-review", speakers: [])
    _ = recordScreenshotReading(
        lines: lines,
        savedTargetLanguageIdentifier: "da-Latn-DK",
        chatPartnerRelationship: .coworker,
        hasUserChangedChoice: false,
        preferredLanguages: ["en-US"],
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt,
        directoryURL: directoryURL
    )

    let reading = recordScreenshotReading(
        lines: lines,
        savedTargetLanguageIdentifier: "nl-Latn-NL",
        chatPartnerRelationship: .friendOrFamily,
        hasUserChangedChoice: true,
        preferredLanguages: ["en-US"],
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt.addingTimeInterval(60),
        directoryURL: directoryURL
    )

    #expect(reading.readingMoment?.targetLanguageIdentifier == "nl-Latn-NL")
    #expect(reading.readingMoment?.chatPartnerRelationship == .friendOrFamily)
    #expect(!reading.restartsReading)
}

/// 記録の場所が無い時と、記録を保存できない時は、記録を返さず (既定を当てず) 始め直さないこと。
/// 未選択 (空文字) の言語は、記録に未選択 (nil) として残すこと
@MainActor @Test func recordScreenshotReadingWithoutStorageKeepsCurrentChoice() throws {
    let lines = chatScreenLines(chatTitle: "# design-review", speakers: [])
    // 2 つ目: 無いディレクトリ (書き込めない場所)
    for directoryURL in [nil, makeMissingReadingHistoryDirectoryURL()] {
        let reading = recordScreenshotReading(
            lines: lines,
            savedTargetLanguageIdentifier: "",
            chatPartnerRelationship: .coworker,
            hasUserChangedChoice: false,
            preferredLanguages: ["en-US"],
            screenImage: nil,
            screenImageFileImage: nil,
            id: UUID(),
            now: testReadAt,
            directoryURL: directoryURL
        )
        #expect(reading.readingMoment == nil)
        #expect(!reading.restartsReading)
    }

    #expect(
        recordScreenshotReading(
            lines: lines,
            savedTargetLanguageIdentifier: "",
            chatPartnerRelationship: .coworker,
            hasUserChangedChoice: false,
            preferredLanguages: ["en-US"],
            screenImage: nil,
            screenImageFileImage: nil,
            id: UUID(),
            now: testReadAt,
            directoryURL: try makeReadingHistoryDirectoryURL()
        ).readingMoment?.targetLanguageIdentifier == nil
    )
}

#if DEBUG
/// 開発者メニューの見本のチャットの画面を Vision の実物で読むと、上部から各見本のチャットの名前を読み、2 つの見本が別の相手になること
/// (simulator で相手を交互に読んで、既定が相手ごとに変わることを確かめるための見本のため)
@MainActor @Test(.timeLimit(.minutes(1))) func debugSampleChatScreensAreReadAsDifferentChats() async throws {
    var chatTitles: [String] = []
    for sampleChat in DebugSampleChat.allCases {
        let chatTitle = try #require(
            chatTitleReadFromScreen(lines: try await recognizeTextLines(image: try debugSampleChatScreenImage(sampleChat: sampleChat)))
        )
        #expect(comparableClueText(text: chatTitle) == comparableClueText(text: sampleChat.title))
        chatTitles.append(comparableClueText(text: chatTitle))
    }
    #expect(Set(chatTitles).count == DebugSampleChat.allCases.count)
}
#endif

/// 見出しの形の行 (名前と右の時刻) の下に行があっても、同じ発言の続きでない時 (行間が離れている・左端がずれている) は名前として読まないこと。
/// すぐ下に同じ左端で続く時は読むこと (境目の対)
@Test func speakerNamesRequireBodyLineContinuingBelowHeader() {
    let line = { (text: String, x: CGFloat, y: CGFloat) in RecognizedTextLine(text: text, boundingBox: CGRect(x: x, y: y, width: 0.25, height: 0.02)) }
    let header = [line("Mira Solberg", 0.16, 0.2), line("10:42 AM", 0.43, 0.2)]

    // 行間 0.05 (行の高さ 0.02 を超える)
    #expect(speakerNames(lines: header + [line("Body", 0.16, 0.27)]).isEmpty)
    // 左端が 0.1 ずれる (0.04 を超える)
    #expect(speakerNames(lines: header + [line("Body", 0.26, 0.23)]).isEmpty)
    // 行間 0.01・左端が同じ
    #expect(speakerNames(lines: header + [line("Body", 0.16, 0.23)]) == ["Mira Solberg"])
}

/// 端末に保存してある訳す先の言語を記録に残す形: 空文字 (未選択) は nil、選んだ言語はそのまま
@Test func recordedTargetLanguageIdentifierTreatsEmptyAsUnselected() {
    #expect(recordedTargetLanguageIdentifier(savedIdentifier: "") == nil)
    #expect(recordedTargetLanguageIdentifier(savedIdentifier: "da-Latn-DK") == "da-Latn-DK")
}

/// 上部の段の題名は左右の中央の行から読むこと: 中央の短い名前 (「Bob」) を、左の長い戻るボタンのラベル (「‹ Messages」) より先に選ぶこと。
/// 題名の下に出る補助の行 (「online」) より上の題名を選ぶこと。中央に行が無い (名前を左に寄せる) 画面では読まないこと
@Test func chatTitleIsCenteredTopmostNavigationLine() {
    let line = { (text: String, x: CGFloat, y: CGFloat, width: CGFloat) in
        RecognizedTextLine(text: text, boundingBox: CGRect(x: x, y: y, width: width, height: 0.02))
    }

    #expect(chatTitleReadFromScreen(lines: [line("‹ Messages", 0.03, 0.07, 0.25), line("Bob", 0.46, 0.07, 0.08)]) == "Bob")
    #expect(chatTitleReadFromScreen(lines: [line("online", 0.44, 0.095, 0.12), line("Bob", 0.46, 0.07, 0.08)]) == "Bob")
    #expect(chatTitleReadFromScreen(lines: [line("‹", 0.03, 0.07, 0.03), line("Bob Smith", 0.15, 0.07, 0.2)]) == nil)
}

/// 中央とみなす範囲の境目: 行の枠の中心が画面の中央から 0.15 以内なら題名にし、それより外なら題名にしないこと
@Test func chatTitleCenterBoundary() {
    let line = { (midX: CGFloat) in RecognizedTextLine(text: "Harbor Books", boundingBox: CGRect(x: midX - 0.1, y: 0.07, width: 0.2, height: 0.02)) }

    #expect(chatTitleReadFromScreen(lines: [line(0.649)]) == "Harbor Books")
    #expect(chatTitleReadFromScreen(lines: [line(0.651)]) == nil)
    #expect(chatTitleReadFromScreen(lines: [line(0.351)]) == "Harbor Books")
    #expect(chatTitleReadFromScreen(lines: [line(0.349)]) == nil)
}

/// 行が画面の下の発言から順に渡されても、発言した人の名前は画面の上から下の順に返すこと
@Test func speakerNamesAreOrderedFromTopToBottom() {
    #expect(
        speakerNames(
            lines: threadMessageLines(name: "Priya Nakamoto", time: "11:02 AM", body: "Later message", top: 0.5)
                + threadMessageLines(name: "Mira Solberg", time: "10:42 AM", body: "Earlier message", top: 0.2)
        ) == ["Mira Solberg", "Priya Nakamoto"]
    )
}

/// 同じチャットで、発言した人の重なりが大きい古い記録があっても、後の読み取りで選び直した選択が次の既定になること
/// ({a, b, c} を P で読む → {b, d} を読んで Q に選び直す → {a, b, c} を読み直すと Q)
@Test func reselectedChoiceWinsOverOlderRecordWithLargerOverlapInSameChat() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let threeSpeakers = chatScreenLines(chatTitle: "# general", speakers: ["luna_verde", "ElZorroAzul", "Marisol77"])
    _ = try addScreenshotReadingMoment(
        lines: threeSpeakers,
        targetLanguageIdentifier: "da-Latn-DK",
        chatPartnerRelationship: .coworker,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt,
        directoryURL: directoryURL
    )
    let secondID = UUID()
    _ = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# general", speakers: ["ElZorroAzul", "Kenji Sato"]),
        targetLanguageIdentifier: "da-Latn-DK",
        chatPartnerRelationship: .coworker,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: secondID,
        now: testReadAt.addingTimeInterval(60),
        directoryURL: directoryURL
    )
    try updateReadingMomentChoice(
        id: secondID,
        targetLanguageIdentifier: "nl-Latn-NL",
        chatPartnerRelationship: .friendOrFamily,
        now: testReadAt.addingTimeInterval(70),
        directoryURL: directoryURL
    )

    let third = try addScreenshotReadingMoment(
        lines: threeSpeakers,
        targetLanguageIdentifier: "nl-Latn-NL",
        chatPartnerRelationship: .friendOrFamily,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt.addingTimeInterval(120),
        directoryURL: directoryURL
    )

    #expect(third.targetLanguageIdentifier == "nl-Latn-NL")
    #expect(third.chatPartnerRelationship == .friendOrFamily)
}

/// チャットの名前も発言した人の名前も読めない読み取りも、時点として足すこと (翻訳と返信案を一覧で見返すため)。
/// 既定は今の選択で、チャットには入れない (chatID が nil)。手がかりの無い時点は、次の読み取りの既定には使われないこと
@Test func addReadingMomentKeepsRecordWithoutAnyClueWithoutChat() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()

    let noClue = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: nil, speakers: []),
        targetLanguageIdentifier: "da-Latn-DK",
        chatPartnerRelationship: .coworker,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt,
        directoryURL: directoryURL
    )
    #expect(noClue.targetLanguageIdentifier == "da-Latn-DK")
    #expect(noClue.chatPartnerRelationship == .coworker)
    #expect(noClue.chatID == nil)
    #expect(loadReadingMoments(directoryURL: directoryURL, now: testReadAt) == [noClue])
    #expect(loadChats(directoryURL: directoryURL).isEmpty)

    let next = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: nil, speakers: []),
        targetLanguageIdentifier: "nl-Latn-NL",
        chatPartnerRelationship: .stranger,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt.addingTimeInterval(60),
        directoryURL: directoryURL
    )
    #expect(next.targetLanguageIdentifier == "nl-Latn-NL")
    #expect(next.chatPartnerRelationship == .stranger)
}

/// 時点を足す時に、残す期間を過ぎた時点をファイルから消すこと (読み出す時に除くだけでなく、ファイルの中からも消える)
@Test func addReadingMomentRemovesExpiredRecordsFromFile() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let kept = pastReadingMoment(chatTitle: "Harbor Books", speakerNames: [], relationship: .stranger, readAt: testReadAt.addingTimeInterval(-60))
    try saveReadingHistoryFile(
        value: [
            kept,
            pastReadingMoment(chatTitle: "# design-review", speakerNames: [], relationship: .coworker, readAt: testReadAt.addingTimeInterval(-15 * 24 * 60 * 60)),
        ],
        fileURL: readingMomentsFileURL(directoryURL: directoryURL)
    )

    // 左の式を先に評価するため、時点を足した後のファイルを読む
    #expect(
        [
            try addScreenshotReadingMoment(
                lines: chatScreenLines(chatTitle: nil, speakers: []),
                targetLanguageIdentifier: nil,
                chatPartnerRelationship: nil,
                usesMostSimilarReadingMoment: true,
                screenImage: nil,
                screenImageFileImage: nil,
                id: UUID(),
                now: testReadAt,
                directoryURL: directoryURL
            ),
            kept,
        ] == (try JSONDecoder().decode([ReadingMoment].self, from: Data(contentsOf: readingMomentsFileURL(directoryURL: directoryURL))))
    )
}

/// チャットの名前を読めない画面で、発言した人の重なりが大きい古い記録があっても、後の読み取りで選び直した選択が次の既定になること
/// ({A, B} を P で読む → {A, B, C} を読んで Q に選び直す → {A, B} を読み直すと Q)
@Test func reselectedChoiceWinsOverOlderRecordWithLargerOverlapWithoutTitle() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let twoSpeakers = chatScreenLines(chatTitle: nil, speakers: ["luna_verde", "ElZorroAzul"])
    _ = try addScreenshotReadingMoment(
        lines: twoSpeakers,
        targetLanguageIdentifier: "da-Latn-DK",
        chatPartnerRelationship: .coworker,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt,
        directoryURL: directoryURL
    )
    let secondID = UUID()
    _ = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: nil, speakers: ["luna_verde", "ElZorroAzul", "Marisol77"]),
        targetLanguageIdentifier: "da-Latn-DK",
        chatPartnerRelationship: .coworker,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: secondID,
        now: testReadAt.addingTimeInterval(60),
        directoryURL: directoryURL
    )
    try updateReadingMomentChoice(
        id: secondID,
        targetLanguageIdentifier: "nl-Latn-NL",
        chatPartnerRelationship: .friendOrFamily,
        now: testReadAt.addingTimeInterval(70),
        directoryURL: directoryURL
    )

    let third = try addScreenshotReadingMoment(
        lines: twoSpeakers,
        targetLanguageIdentifier: "nl-Latn-NL",
        chatPartnerRelationship: .friendOrFamily,
        usesMostSimilarReadingMoment: true,
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt.addingTimeInterval(120),
        directoryURL: directoryURL
    )

    #expect(third.targetLanguageIdentifier == "nl-Latn-NL")
    #expect(third.chatPartnerRelationship == .friendOrFamily)
}

/// 読んだ時刻が今より後の時点 (端末の時計を戻した時) は残さず、ちょうど今の時点は残すこと (境目の対)
@Test func loadReadingMomentsDropsRecordsReadInTheFuture() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let readNow = pastReadingMoment(chatTitle: "A", speakerNames: [], relationship: nil, readAt: testReadAt)
    try saveReadingHistoryFile(
        value: [readNow, pastReadingMoment(chatTitle: "B", speakerNames: [], relationship: nil, readAt: testReadAt.addingTimeInterval(1))],
        fileURL: readingMomentsFileURL(directoryURL: directoryURL)
    )

    #expect(loadReadingMoments(directoryURL: directoryURL, now: testReadAt) == [readNow])
}

/// チャットの名前が同じ古い記録と、チャットの名前が無く発言した人が同じ新しい記録がある時: チャットの名前を読めた読み取りは古い記録を選び、
/// チャットの名前を読めなかった読み取りは新しい記録を選ぶこと (名前を読めなかった記録が同じチャットか別のチャットかを見分けられないため。
/// documents/DIRECTION.md の 2026-11-27 の行)
@Test func titleMatchBeatsNewerNamesOnlyRecordOnlyWhenTitleIsRead() {
    let sameTitleOlder = pastReadingMoment(chatTitle: "# general", speakerNames: ["luna_verde", "ElZorroAzul"], relationship: .coworker, readAt: testReadAt)
    let namesOnlyNewer = pastReadingMoment(
        chatTitle: nil,
        speakerNames: ["luna_verde", "ElZorroAzul"],
        relationship: .friendOrFamily,
        readAt: testReadAt.addingTimeInterval(100)
    )

    #expect(
        mostSimilarReadingMoment(
            chatTitleReadFromScreen: "# general",
            speakerNames: ["luna_verde", "ElZorroAzul"],
            pastReadingMoments: [sameTitleOlder, namesOnlyNewer]
        ) == sameTitleOlder
    )
    #expect(
        mostSimilarReadingMoment(
            chatTitleReadFromScreen: nil,
            speakerNames: ["luna_verde", "ElZorroAzul"],
            pastReadingMoments: [sameTitleOlder, namesOnlyNewer]
        ) == namesOnlyNewer
    )
}
