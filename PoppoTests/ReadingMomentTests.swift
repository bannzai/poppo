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

/// 会話の画面でメモを保存した時と同じに、directoryURL の時点 (id) のメモを memo に書き換える
private func updateReadingMomentMemo(id: UUID, memo: String, now: Date, directoryURL: URL) throws {
    try updateReadingMoment(id: id, now: now, directoryURL: directoryURL) { readingMoment in
        var updatedReadingMoment = readingMoment
        updatedReadingMoment.memo = memo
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

/// テストで比べる過去の読み取った時点を作る。
/// 訳した言語は、どの記録でも同じ es-Latn-ES にする (テストの端末の言語 (ja-JP・en-US) と違う言語にして、端末の言語の既定と見分けるため)
private func pastReadingMoment(
    chatTitle: String?,
    speakerNames: [String],
    // testReadAt: 読んだ時刻の順を見ないテストでは、どの記録も同じ時刻でよいため
    readAt: Date = testReadAt
) -> ReadingMoment {
    ReadingMoment(
        id: UUID(),
        readAt: readAt,
        chatTitleReadFromScreen: chatTitle,
        speakerNames: speakerNames,
        targetLanguageIdentifier: "es-Latn-ES",
        messages: [],
        replySuggestions: [],
        screenImage: nil,
        recordingPosition: nil,
        chatID: nil,
        memo: nil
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

/// 読み出す時点: 読んでから 14 日を過ぎた時点を除き (ちょうど 14 日は除き、その 1 秒前は残す)、新しい順に並べること
@Test func loadReadingMomentsDropsRecordsOlderThan14Days() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let now = testReadAt
    let fourteenDays: TimeInterval = 14 * 24 * 60 * 60
    let justKept = pastReadingMoment(chatTitle: "B", speakerNames: [], readAt: now.addingTimeInterval(-fourteenDays + 1))
    let newest = pastReadingMoment(chatTitle: "C", speakerNames: [], readAt: now)
    try saveReadingHistoryFile(
        value: [justKept, pastReadingMoment(chatTitle: "A", speakerNames: [], readAt: now.addingTimeInterval(-fourteenDays)), newest],
        fileURL: readingMomentsFileURL(directoryURL: directoryURL)
    )

    #expect(loadReadingMoments(directoryURL: directoryURL, now: now) == [newest, justKept])
}

/// 読み出す時点: 件数では減らさず、期間の中の時点は 200 件を超えても全部残すこと (足す前は 200 件までにしていた。見返すために 14 日分を残すため)
@Test func loadReadingMomentsKeepsMoreThan200RecordsWithinRetention() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let readingMoments = (0..<201).map {
        pastReadingMoment(chatTitle: "Chat \($0)", speakerNames: [], readAt: testReadAt.addingTimeInterval(-Double($0)))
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

/// 読み取りの画面で読み終えた時: 翻訳と返信案を出している時は、その翻訳と返信案と訳した言語を時点に書き足すこと。
/// 出していない時 (発言を読めなかった等) は時点を変えないこと
@Test func recordChatReadingContentAddsLoadedReadingOnly() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let readingMoment = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt,
        directoryURL: directoryURL
    )

    try recordChatReadingContent(
        readingMomentID: readingMoment.id, phase: .noMessages, targetLanguage: Locale.Language(identifier: "ja"), now: testReadAt, directoryURL: directoryURL
    )
    #expect(loadReadingMoments(directoryURL: directoryURL, now: testReadAt) == [readingMoment])

    try recordChatReadingContent(
        readingMomentID: readingMoment.id,
        phase: .loaded(
            messages: [TranslatedMessage(originalText: "Hello", translatedText: "こんにちは")],
            replySuggestions: [ReplySuggestion(text: "Hi there", meaning: "やあ")]
        ),
        targetLanguage: Locale.Language(identifier: "ja"),
        now: testReadAt,
        directoryURL: directoryURL
    )
    let recorded = try #require(loadReadingMoments(directoryURL: directoryURL, now: testReadAt).first)
    #expect(recorded.id == readingMoment.id)
    #expect(recorded.messages.map(\.originalText) == ["Hello"])
    #expect(recorded.messages.map(\.translatedText) == ["こんにちは"])
    #expect(recorded.replySuggestions.map(\.text) == ["Hi there"])
    #expect(recorded.targetLanguageIdentifier == Locale.Language(identifier: "ja").maximalIdentifier)
}

/// 書き換える記録が無い時 (消えた時) は、ほかの記録を書き換えず、記録を足さないこと
@Test func updateReadingMomentDoesNothingForMissingRecord() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let now = testReadAt
    let readingMoment = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now,
        directoryURL: directoryURL
    )

    try updateReadingMomentMemo(id: UUID(), memo: "返事する", now: now, directoryURL: directoryURL)

    #expect(loadReadingMoments(directoryURL: directoryURL, now: now) == [readingMoment])
}

/// スクリーンショットから読んだ時点を足すと、読んだチャットの名前のチャットを作ってそのチャットに入れ、訳した言語・発言・返信案は空のまま足すこと
/// (読み終えた時に書き足すため)。記録を足す時に、残す期間を過ぎた記録を消すこと
@Test func addScreenshotReadingMomentAddsEmptyMomentToChatAndDropsExpiredRecords() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let now = testReadAt
    try saveReadingHistoryFile(
        value: [pastReadingMoment(chatTitle: "# design-review", speakerNames: [], readAt: now.addingTimeInterval(-15 * 24 * 60 * 60))],
        fileURL: readingMomentsFileURL(directoryURL: directoryURL)
    )

    let readingMoment = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: "# design-review", speakers: ["Mina Park"]),
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: now,
        directoryURL: directoryURL
    )

    #expect(readingMoment.chatTitleReadFromScreen == "# design-review")
    #expect(readingMoment.speakerNames == ["Mina Park"])
    #expect(readingMoment.targetLanguageIdentifier == nil)
    #expect(readingMoment.messages.isEmpty)
    #expect(readingMoment.chatID != nil)
    #expect(loadChats(directoryURL: directoryURL).map(\.id) == [readingMoment.chatID])
    #expect(try JSONDecoder().decode([ReadingMoment].self, from: Data(contentsOf: readingMomentsFileURL(directoryURL: directoryURL))) == [readingMoment])
}

/// スクリーンショットから読んだ時点は、本体アプリの中に置く画像を作れなかった時は画像の無い時点になり、
/// 写真ライブラリの画像は画像を渡さなくても識別子を残すこと (置かない画像を指す時点にせず、写真ライブラリの画像は後から開けるようにするため)
@Test func addScreenshotReadingMomentDropsAppContainerImageOnlyWhenImageIsMissing() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()

    #expect(
        try addScreenshotReadingMoment(
            lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
            screenImage: .appContainerFile,
            screenImageFileImage: nil,
            id: UUID(),
            now: testReadAt,
            directoryURL: directoryURL
        ).screenImage == nil
    )
    #expect(
        try addScreenshotReadingMoment(
            lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
            screenImage: .photoLibraryAsset(localIdentifier: "asset-1"),
            screenImageFileImage: nil,
            id: UUID(),
            now: testReadAt,
            directoryURL: directoryURL
        ).screenImage == .photoLibraryAsset(localIdentifier: "asset-1")
    )
    #expect(
        try addScreenshotReadingMoment(
            lines: chatScreenLines(chatTitle: "# design-review", speakers: []),
            screenImage: .appContainerFile,
            screenImageFileImage: makeSolidImage(width: 4, height: 4, gray: 0.5),
            id: UUID(),
            now: testReadAt,
            directoryURL: directoryURL
        ).screenImage == .appContainerFile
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

/// 記録が 2 件以上ある時に書き換えると、指定した id の記録だけが変わり、ほかの記録はそのままであること
@Test func updateReadingMomentChangesOnlyRecordWithGivenID() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let targetReadingMoment = pastReadingMoment(chatTitle: "# design-review", speakerNames: [])
    let otherReadingMoment = pastReadingMoment(chatTitle: "Harbor Books", speakerNames: [])
    try saveReadingHistoryFile(value: [targetReadingMoment, otherReadingMoment], fileURL: readingMomentsFileURL(directoryURL: directoryURL))

    try updateReadingMomentMemo(id: targetReadingMoment.id, memo: "返事する", now: testReadAt, directoryURL: directoryURL)

    let readingMoments = loadReadingMoments(directoryURL: directoryURL, now: testReadAt)
    #expect(readingMoments.first { $0.id == targetReadingMoment.id }?.memo == "返事する")
    #expect(readingMoments.first { $0.id == otherReadingMoment.id } == otherReadingMoment)
}

#if DEBUG
/// 開発者メニューの見本のチャットの画面を Vision の実物で読むと、上部から各見本のチャットの名前を読み、2 つの見本が別の相手になること
/// (simulator で相手を交互に読んで、チャットごとに選んだ言語と関係で読むことを確かめるための見本のため)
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

/// チャットの名前も発言した人の名前も読めない読み取りも、時点として足すこと (翻訳と返信案を一覧で見返すため)。
/// チャットには入れず (chatID が nil)、チャットも作らないこと
@Test func addReadingMomentKeepsRecordWithoutAnyClueWithoutChat() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()

    let noClue = try addScreenshotReadingMoment(
        lines: chatScreenLines(chatTitle: nil, speakers: []),
        screenImage: nil,
        screenImageFileImage: nil,
        id: UUID(),
        now: testReadAt,
        directoryURL: directoryURL
    )
    #expect(noClue.chatID == nil)
    #expect(loadReadingMoments(directoryURL: directoryURL, now: testReadAt) == [noClue])
    #expect(loadChats(directoryURL: directoryURL).isEmpty)
}

/// 時点を足す時に、残す期間を過ぎた時点をファイルから消すこと (読み出す時に除くだけでなく、ファイルの中からも消える)
@Test func addReadingMomentRemovesExpiredRecordsFromFile() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let kept = pastReadingMoment(chatTitle: "Harbor Books", speakerNames: [], readAt: testReadAt.addingTimeInterval(-60))
    try saveReadingHistoryFile(
        value: [
            kept,
            pastReadingMoment(chatTitle: "# design-review", speakerNames: [], readAt: testReadAt.addingTimeInterval(-15 * 24 * 60 * 60)),
        ],
        fileURL: readingMomentsFileURL(directoryURL: directoryURL)
    )

    // 左の式を先に評価するため、時点を足した後のファイルを読む
    #expect(
        [
            try addScreenshotReadingMoment(
                lines: chatScreenLines(chatTitle: nil, speakers: []),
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

/// 読んだ時刻が今より後の時点 (端末の時計を戻した時) は残さず、ちょうど今の時点は残すこと (境目の対)
@Test func loadReadingMomentsDropsRecordsReadInTheFuture() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let readNow = pastReadingMoment(chatTitle: "A", speakerNames: [], readAt: testReadAt)
    try saveReadingHistoryFile(
        value: [readNow, pastReadingMoment(chatTitle: "B", speakerNames: [], readAt: testReadAt.addingTimeInterval(1))],
        fileURL: readingMomentsFileURL(directoryURL: directoryURL)
    )

    #expect(loadReadingMoments(directoryURL: directoryURL, now: testReadAt) == [readNow])
}

/// テストのチャットを作る。言語 (targetLanguageIdentifier) と関係 (chatPartnerRelationship) は、選んでいない時は nil
private func testChat(titleReadFromScreen: String, targetLanguageIdentifier: String?, chatPartnerRelationship: ChatPartnerRelationship?) -> Chat {
    Chat(
        id: UUID(),
        title: titleReadFromScreen,
        titleReadFromScreen: titleReadFromScreen,
        sectionID: nil,
        targetLanguageIdentifier: targetLanguageIdentifier,
        chatPartnerRelationship: chatPartnerRelationship
    )
}

/// チャットの名前は、空白・記号・大文字小文字の違いを無視して同じものを当てること。名前が違う時と、名前を読めなかった時は当てないこと
@Test func chatMatchingTitleMatchesComparableTitleOnly() {
    let designReview = testChat(titleReadFromScreen: "# design-review", targetLanguageIdentifier: nil, chatPartnerRelationship: nil)
    let chats = [testChat(titleReadFromScreen: "Harbor Books", targetLanguageIdentifier: nil, chatPartnerRelationship: nil), designReview]

    #expect(chatMatchingTitle(chatTitleReadFromScreen: "Design Review", chats: chats) == designReview)
    #expect(chatMatchingTitle(chatTitleReadFromScreen: "# design-reviews", chats: chats) == nil)
    #expect(chatMatchingTitle(chatTitleReadFromScreen: nil, chats: chats) == nil)
}

/// 訳す先の言語: 名前に当たるチャットで言語を選んでいる時はその言語、チャットで選んでいない時・当たるチャットが無い時・
/// 名前を読めなかった時はアプリ全体の言語を使うこと
@Test func readingTargetLanguageUsesChatLanguageThenAppLanguage() {
    let appTargetLanguage = Locale.Language(identifier: "ja")
    let chats = [
        testChat(titleReadFromScreen: "# design-review", targetLanguageIdentifier: "de-Latn-DE", chatPartnerRelationship: nil),
        testChat(titleReadFromScreen: "Harbor Books", targetLanguageIdentifier: nil, chatPartnerRelationship: .stranger),
    ]

    #expect(
        readingTargetLanguage(selectedChatID: nil, chatTitleReadFromScreen: "# design-review", chats: chats, appTargetLanguage: appTargetLanguage).maximalIdentifier
            == "de-Latn-DE"
    )
    #expect(readingTargetLanguage(selectedChatID: nil, chatTitleReadFromScreen: "Harbor Books", chats: chats, appTargetLanguage: appTargetLanguage) == appTargetLanguage)
    #expect(readingTargetLanguage(selectedChatID: nil, chatTitleReadFromScreen: "# general", chats: chats, appTargetLanguage: appTargetLanguage) == appTargetLanguage)
    #expect(readingTargetLanguage(selectedChatID: nil, chatTitleReadFromScreen: nil, chats: chats, appTargetLanguage: appTargetLanguage) == appTargetLanguage)
}

/// 相手との関係: 名前を読めた時は、当たるチャットで選んだ関係だけを使い、チャットで未選択の時と、まだチャットが無い (初めて読んだ相手の) 時は
/// アプリ全体の関係を使わずに未選択にすること。名前を読めなかった時と、比べる文字が残らない名前の時だけアプリ全体の関係を使うこと
@Test func readingChatPartnerRelationshipUsesAppRelationshipOnlyWithoutChatTitle() {
    let chats = [
        testChat(titleReadFromScreen: "# design-review", targetLanguageIdentifier: nil, chatPartnerRelationship: .coworker),
        testChat(titleReadFromScreen: "Harbor Books", targetLanguageIdentifier: "de-Latn-DE", chatPartnerRelationship: nil),
    ]

    #expect(readingChatPartnerRelationship(selectedChatID: nil, chatTitleReadFromScreen: "# design-review", chats: chats, appChatPartnerRelationship: .friendOrFamily) == .coworker)
    #expect(readingChatPartnerRelationship(selectedChatID: nil, chatTitleReadFromScreen: "Harbor Books", chats: chats, appChatPartnerRelationship: .friendOrFamily) == nil)
    #expect(readingChatPartnerRelationship(selectedChatID: nil, chatTitleReadFromScreen: "# general", chats: chats, appChatPartnerRelationship: .friendOrFamily) == nil)
    #expect(readingChatPartnerRelationship(selectedChatID: nil, chatTitleReadFromScreen: nil, chats: chats, appChatPartnerRelationship: .friendOrFamily) == .friendOrFamily)
    #expect(readingChatPartnerRelationship(selectedChatID: nil, chatTitleReadFromScreen: "#", chats: chats, appChatPartnerRelationship: .friendOrFamily) == .friendOrFamily)
}

/// 利用者が自分で足したチャット (画面から読んだままの名前が無い) は、付けた名前で画面の名前と比べること。
/// 同じ名前に当たるチャットが 2 つある時は、先に並ぶ方を当てること
@Test func chatMatchingTitleMatchesUserMadeChatByItsTitle() {
    let userMadeChat = Chat(id: UUID(), title: "Harbor Books", titleReadFromScreen: nil, sectionID: nil)
    let renamedChat = Chat(id: UUID(), title: "本屋", titleReadFromScreen: "Harbor Books", sectionID: nil)

    #expect(chatMatchingTitle(chatTitleReadFromScreen: "‹ harbor books", chats: [userMadeChat]) == userMadeChat)
    #expect(chatMatchingTitle(chatTitleReadFromScreen: "本屋", chats: [renamedChat]) == nil)
    #expect(chatMatchingTitle(chatTitleReadFromScreen: "Harbor Books", chats: [renamedChat, userMadeChat]) == renamedChat)
    #expect(chatMatchingTitle(chatTitleReadFromScreen: "Mira Solberg", chats: [userMadeChat]) == nil)
}

/// 読み取りに使うチャット: キーボードで選ばれているチャットが履歴にある時は、画面から読んだ名前が別のチャットに当たってもそのチャットを使うこと。
/// 選ばれていない時と、選ばれているチャットが履歴に無い時 (選んだ後に消えた) は、画面から読んだ名前に当たるチャットを使うこと
@Test func readingChatPrefersSelectedChatOverChatMatchingTitle() {
    let selectedChat = Chat(id: UUID(), title: "Mika", titleReadFromScreen: nil, sectionID: nil)
    let titledChat = testChat(titleReadFromScreen: "Harbor Books", targetLanguageIdentifier: nil, chatPartnerRelationship: nil)
    let chats = [titledChat, selectedChat]

    #expect(readingChat(selectedChatID: selectedChat.id, chatTitleReadFromScreen: "Harbor Books", chats: chats) == selectedChat)
    #expect(readingChat(selectedChatID: selectedChat.id, chatTitleReadFromScreen: nil, chats: chats) == selectedChat)
    #expect(readingChat(selectedChatID: nil, chatTitleReadFromScreen: "Harbor Books", chats: chats) == titledChat)
    #expect(readingChat(selectedChatID: UUID(), chatTitleReadFromScreen: "Harbor Books", chats: chats) == titledChat)
    #expect(readingChat(selectedChatID: UUID(), chatTitleReadFromScreen: "Mira Solberg", chats: chats) == nil)
    #expect(readingChat(selectedChatID: nil, chatTitleReadFromScreen: nil, chats: chats) == nil)
}

/// 訳す先の言語: キーボードで選ばれているチャットで言語を選んでいる時は、画面から読んだ名前のチャットの言語ではなく、その言語を使うこと。
/// 選ばれているチャットで言語を選んでいない時は、画面から読んだ名前のチャットの言語ではなく、アプリ全体の言語を使うこと。
/// 選ばれているチャットが履歴に無い時は、画面から読んだ名前のチャットの言語を使うこと
@Test func readingTargetLanguageUsesSelectedChatLanguage() {
    let appTargetLanguage = Locale.Language(identifier: "ja")
    let selectedChat = Chat(id: UUID(), title: "Mika", titleReadFromScreen: nil, sectionID: nil, targetLanguageIdentifier: "fr-Latn-FR")
    let selectedChatWithoutLanguage = Chat(id: UUID(), title: "Team", titleReadFromScreen: nil, sectionID: nil)
    let chats = [
        testChat(titleReadFromScreen: "Harbor Books", targetLanguageIdentifier: "de-Latn-DE", chatPartnerRelationship: nil),
        selectedChat,
        selectedChatWithoutLanguage,
    ]

    #expect(
        readingTargetLanguage(selectedChatID: selectedChat.id, chatTitleReadFromScreen: "Harbor Books", chats: chats, appTargetLanguage: appTargetLanguage)
            .maximalIdentifier == "fr-Latn-FR"
    )
    #expect(
        readingTargetLanguage(
            selectedChatID: selectedChatWithoutLanguage.id,
            chatTitleReadFromScreen: "Harbor Books",
            chats: chats,
            appTargetLanguage: appTargetLanguage
        ) == appTargetLanguage
    )
    #expect(
        readingTargetLanguage(selectedChatID: UUID(), chatTitleReadFromScreen: "Harbor Books", chats: chats, appTargetLanguage: appTargetLanguage)
            .maximalIdentifier == "de-Latn-DE"
    )
}

/// 相手との関係: キーボードで選ばれているチャットが履歴にある時は、画面から読んだ名前のチャットの関係でもアプリ全体の関係でもなく、
/// 選ばれているチャットの関係 (未選択なら未選択) を使うこと。名前を読めなかった画面でも同じにすること。
/// 選ばれているチャットが履歴に無い時は、選ばれていない時と同じに決めること
@Test func readingChatPartnerRelationshipUsesSelectedChatRelationship() {
    let selectedChat = Chat(id: UUID(), title: "Mika", titleReadFromScreen: nil, sectionID: nil, chatPartnerRelationship: .friendOrFamily)
    let selectedChatWithoutRelationship = Chat(id: UUID(), title: "Team", titleReadFromScreen: nil, sectionID: nil)
    let chats = [
        testChat(titleReadFromScreen: "Harbor Books", targetLanguageIdentifier: nil, chatPartnerRelationship: .coworker),
        selectedChat,
        selectedChatWithoutRelationship,
    ]

    #expect(
        readingChatPartnerRelationship(selectedChatID: selectedChat.id, chatTitleReadFromScreen: "Harbor Books", chats: chats, appChatPartnerRelationship: .stranger)
            == .friendOrFamily
    )
    #expect(
        readingChatPartnerRelationship(selectedChatID: selectedChat.id, chatTitleReadFromScreen: nil, chats: chats, appChatPartnerRelationship: .stranger)
            == .friendOrFamily
    )
    #expect(
        readingChatPartnerRelationship(
            selectedChatID: selectedChatWithoutRelationship.id,
            chatTitleReadFromScreen: "Harbor Books",
            chats: chats,
            appChatPartnerRelationship: .stranger
        ) == nil
    )
    #expect(
        readingChatPartnerRelationship(
            selectedChatID: selectedChatWithoutRelationship.id,
            chatTitleReadFromScreen: nil,
            chats: chats,
            appChatPartnerRelationship: .stranger
        ) == nil
    )
    #expect(
        readingChatPartnerRelationship(selectedChatID: UUID(), chatTitleReadFromScreen: "Harbor Books", chats: chats, appChatPartnerRelationship: .stranger)
            == .coworker
    )
    #expect(
        readingChatPartnerRelationship(selectedChatID: UUID(), chatTitleReadFromScreen: nil, chats: chats, appChatPartnerRelationship: .stranger) == .stranger
    )
}

/// 言語と関係を足す前に保存したチャット (chats.json にキーが無い) は、どちらも選んでいない (nil) として読むこと
@Test func chatsSavedBeforeReadingChoicesAreReadAsUnselected() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let chatID = UUID()
    try Data(
        #"[{"id":"\#(chatID.uuidString)","title":"Harbor Books","titleReadFromScreen":"Harbor Books"}]"#.utf8
    ).write(to: chatsFileURL(directoryURL: directoryURL))

    let chats = loadChats(directoryURL: directoryURL)
    #expect(chats.map(\.id) == [chatID])
    #expect(chats.first?.targetLanguageIdentifier == nil)
    #expect(chats.first?.chatPartnerRelationship == nil)
}

/// 言語と関係を時点ごとに持っていた頃に保存した時点 (chatPartnerRelationship・isReadByScreenCapture のキーがある) も読めること
@Test func readingMomentsSavedWithChoicesPerMomentAreStillRead() throws {
    let readingMoment = pastReadingMoment(chatTitle: "Harbor Books", speakerNames: [])
    #expect(
        try JSONDecoder().decode(
            ReadingMoment.self,
            from: JSONSerialization.data(
                withJSONObject: try #require(
                    try JSONSerialization.jsonObject(with: JSONEncoder().encode(readingMoment)) as? [String: Any]
                ).merging(["chatPartnerRelationship": "coworker", "isReadByScreenCapture": true]) { $1 }
            )
        ) == readingMoment
    )
}

/// 読み取りに使う返信の指示は、キーボードで選ばれているチャットの指示、選ばれていない時は画面から読んだ名前に当たるチャットの指示で、
/// チャットが無い時と、チャットに書いていない時は nil であること
@Test func readingReplyGuidanceIsGuidanceOfReadingChat() {
    let selectedChat = Chat(id: UUID(), title: "Mika", titleReadFromScreen: nil, sectionID: nil, replyGuidance: "Keep it short")
    let chatWithoutGuidance = Chat(id: UUID(), title: "Jonas", titleReadFromScreen: nil, sectionID: nil)
    let chats = [
        selectedChat, Chat(id: UUID(), title: "Harbor Books", titleReadFromScreen: "Harbor Books", sectionID: nil, replyGuidance: "Be formal"), chatWithoutGuidance,
    ]
    #expect(readingReplyGuidance(selectedChatID: selectedChat.id, chatTitleReadFromScreen: "Harbor Books", chats: chats) == "Keep it short")
    #expect(readingReplyGuidance(selectedChatID: nil, chatTitleReadFromScreen: "Harbor Books", chats: chats) == "Be formal")
    #expect(readingReplyGuidance(selectedChatID: chatWithoutGuidance.id, chatTitleReadFromScreen: "Harbor Books", chats: chats) == nil)
    #expect(readingReplyGuidance(selectedChatID: nil, chatTitleReadFromScreen: "Unknown", chats: chats) == nil)
    #expect(readingReplyGuidance(selectedChatID: nil, chatTitleReadFromScreen: nil, chats: chats) == nil)
}

/// 入力した返信の指示は、前後の空白と改行を除いて残し、何も残らない時は外す (nil) こと
@Test func savedReplyGuidanceTrimsAndDropsEmptyText() {
    #expect(savedReplyGuidance(enteredReplyGuidance: "  Keep it short\n") == "Keep it short")
    #expect(savedReplyGuidance(enteredReplyGuidance: " \n ") == nil)
    #expect(savedReplyGuidance(enteredReplyGuidance: "") == nil)
}
