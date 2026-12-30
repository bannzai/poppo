import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import Poppo

/// 発言の原文 (texts) だけを持つ読み取った時点を作る。発言の訳文は原文の前に「訳:」を付けたもの。
/// 言語・関係・画像・動画の位置は持たない (この型の値を比べるテストで、比べない項目を固定するため)
private func readingMoment(
    chatTitle: String?,
    texts: [String],
    readAt: Date,
    // nil: チャットは upsertReadingMoment が画面から読んだ名前で決めるため
    chatID: UUID? = nil,
    // nil: メモを付けていない時点を既定にするため
    memo: String? = nil
) -> ReadingMoment {
    ReadingMoment(
        id: UUID(),
        readAt: readAt,
        chatTitleReadFromScreen: chatTitle,
        speakerNames: [],
        targetLanguageIdentifier: nil,
        messages: texts.map { TranslatedMessage(originalText: $0, translatedText: "訳: \($0)") },
        replySuggestions: [],
        screenImage: nil,
        recordingPosition: nil,
        chatID: chatID,
        memo: memo
    )
}

/// 全面を 1 つの明るさ (gray。0 が黒、1 が白) で塗った、縦横 width・height の画像を返す
func makeSolidImage(width: Int, height: Int, gray: CGFloat) throws -> CGImage {
    let context = try #require(
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    )
    context.setFillColor(CGColor(red: gray, green: gray, blue: gray, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return try #require(context.makeImage())
}

/// 足す前の読み取りの記録 (ScreenshotReadingChoice) の JSON を、読み取った時点として読めること。
/// 足した項目 (発言・返信案・画像・動画の位置・チャット・メモ) は空か nil として読み、チャットへ移した関係は読まない
@Test func legacyScreenshotReadingChoiceDecodesAsReadingMoment() throws {
    #expect(
        try JSONDecoder().decode(
            [ReadingMoment].self,
            from: Data(
                """
                [{"id":"00000000-0000-0000-0000-0000000000AA","readAt":800000000,"chatTitleReadFromScreen":"# design-review",\
                "speakerNames":["Mira Solberg"],"targetLanguageIdentifier":"es-Latn-ES","chatPartnerRelationship":"coworker"}]
                """.utf8
            )
        ) == [
            ReadingMoment(
                id: try #require(UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")),
                readAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
                chatTitleReadFromScreen: "# design-review",
                speakerNames: ["Mira Solberg"],
                targetLanguageIdentifier: "es-Latn-ES",
                messages: [],
                replySuggestions: [],
                screenImage: nil,
                recordingPosition: nil,
                chatID: nil,
                memo: nil
            )
        ]
    )
}

/// 足す前の記録のファイルを、履歴のディレクトリの読み取った時点の記録へ移すこと。移したファイルはバックアップから外れ、元のファイルは無くなること。
/// 読み取った時点の記録が既にある時は、上書きせずに前の記録の時点 (同じ id の時点が無いもの) を足し (前の記録を消さないため)、
/// 元のファイルを消すこと (残す期間と「全部消す」の外に残さないため)
@Test func legacyScreenshotReadingChoicesFileIsMergedWhenReadingMomentsFileExists() throws {
    let legacy = readingMoment(chatTitle: "# design-review", texts: [], readAt: testReadAt)
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let legacyFileURL = directoryURL.deletingLastPathComponent().appendingPathComponent("legacy-\(UUID().uuidString).json")
    try JSONEncoder().encode([legacy]).write(to: legacyFileURL)

    try migrateLegacyScreenshotReadingChoicesFile(legacyFileURL: legacyFileURL, directoryURL: directoryURL)

    #expect(loadReadingMoments(directoryURL: directoryURL, now: testReadAt) == [legacy])
    #expect(!FileManager.default.fileExists(atPath: legacyFileURL.path))
    #expect(try readingMomentsFileURL(directoryURL: directoryURL).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

    let olderLegacy = readingMoment(chatTitle: "Harbor Books", texts: [], readAt: testReadAt.addingTimeInterval(-60))
    try JSONEncoder().encode([legacy, olderLegacy]).write(to: legacyFileURL)
    try migrateLegacyScreenshotReadingChoicesFile(legacyFileURL: legacyFileURL, directoryURL: directoryURL)

    #expect(loadReadingMoments(directoryURL: directoryURL, now: testReadAt) == [legacy, olderLegacy])
    #expect(!FileManager.default.fileExists(atPath: legacyFileURL.path))
}

/// 足す前の記録のファイルが無い時は、何もしないこと (エラーも投げない)
@Test func legacyScreenshotReadingChoicesFileMigrationDoesNothingWithoutLegacyFile() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()

    try migrateLegacyScreenshotReadingChoicesFile(
        legacyFileURL: directoryURL.appendingPathComponent("missing-\(UUID().uuidString).json"),
        directoryURL: directoryURL
    )

    #expect(!FileManager.default.fileExists(atPath: readingMomentsFileURL(directoryURL: directoryURL).path))
}

/// 時点を保存すると、画面から読んだチャットの名前でチャットが決まること: 名前が同じ (空白・記号・大文字小文字の違いは無視) 時点は同じチャットに、
/// 違う名前は新しいチャットに入り、名前を読めなかった時点はチャットに入らないこと
@Test func upsertReadingMomentAssignsChatByTitleReadFromScreen() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let save = { (chatTitle: String?) in
        try upsertReadingMoment(
            readingMoment: readingMoment(chatTitle: chatTitle, texts: ["Hello"], readAt: testReadAt),
            screenImageFileImage: nil,
            now: testReadAt,
            directoryURL: directoryURL
        )
    }

    let first = try save("# design-review")
    #expect(try save("#Design Review").chatID == first.chatID)
    let otherChat = try save("Harbor Books")
    #expect(try save(nil).chatID == nil)

    let chats = loadChats(directoryURL: directoryURL)
    #expect(chats.map(\.title) == ["# design-review", "Harbor Books"])
    #expect(chats.map(\.id) == [first.chatID, otherChat.chatID])
    #expect(Set(loadReadingMoments(directoryURL: directoryURL, now: testReadAt).map(\.chatID)) == Set([first.chatID, otherChat.chatID, nil]))
}

/// 同じ id の時点を保存し直すと、時点は増えずに置き換わり、利用者が書き換えたチャットの名前を読み直した名前で戻さないこと
@Test func upsertReadingMomentReplacesSameIDAndKeepsRenamedChat() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let saved = try upsertReadingMoment(
        readingMoment: readingMoment(chatTitle: "# design-review", texts: ["Hello"], readAt: testReadAt),
        screenImageFileImage: nil,
        now: testReadAt,
        directoryURL: directoryURL
    )
    try renameChat(chatID: try #require(saved.chatID), title: "Design team", directoryURL: directoryURL)

    let replaced = try upsertReadingMoment(
        readingMoment: readingMomentReplacingReading(
            readingMoment: saved,
            readAt: testReadAt.addingTimeInterval(2),
            chatTitleReadFromScreen: "# design-review",
            speakerNames: [],
            targetLanguageIdentifier: "ja-Jpan-JP",
            messages: [TranslatedMessage(originalText: "Hello again", translatedText: "訳: Hello again")],
            replySuggestions: [],
            screenImage: .appContainerFile,
            recordingPosition: nil
        ),
        screenImageFileImage: nil,
        now: testReadAt.addingTimeInterval(2),
        directoryURL: directoryURL
    )

    #expect(loadReadingMoments(directoryURL: directoryURL, now: testReadAt.addingTimeInterval(2)) == [replaced])
    #expect(replaced.id == saved.id)
    #expect(replaced.messages.map(\.originalText) == ["Hello again"])
    #expect(loadChats(directoryURL: directoryURL).map(\.title) == ["Design team"])
}

/// 同じ時点を新しい画面で置き換える時: 読んだ内容 (時刻・名前・訳した言語・発言・返信案・画像・動画の位置) は新しいものになり、
/// id・チャット・メモは前の時点のまま残ること (利用者が付けたメモを消さないため)
@Test func readingMomentReplacingReadingKeepsIDChatAndMemo() {
    let previous = readingMoment(chatTitle: "# design-review", texts: ["Hello"], readAt: testReadAt, chatID: UUID(), memo: "金曜までに返事する")
    let recordingPosition = RecordingPosition(captureRecordingID: UUID(), secondsFromStart: 12)
    let replySuggestions = [ReplySuggestion(text: "Thanks!", meaning: "ありがとう")]

    #expect(
        readingMomentReplacingReading(
            readingMoment: previous,
            readAt: testReadAt.addingTimeInterval(10),
            chatTitleReadFromScreen: "#design-review",
            speakerNames: ["Mira Solberg"],
            targetLanguageIdentifier: "es-Latn-ES",
            messages: [TranslatedMessage(originalText: "Hello again", translatedText: "訳")],
            replySuggestions: replySuggestions,
            screenImage: .appContainerFile,
            recordingPosition: recordingPosition
        )
            == ReadingMoment(
                id: previous.id,
                readAt: testReadAt.addingTimeInterval(10),
                chatTitleReadFromScreen: "#design-review",
                speakerNames: ["Mira Solberg"],
                targetLanguageIdentifier: "es-Latn-ES",
                messages: [TranslatedMessage(originalText: "Hello again", translatedText: "訳")],
                replySuggestions: replySuggestions,
                screenImage: .appContainerFile,
                recordingPosition: recordingPosition,
                chatID: previous.chatID,
                memo: "金曜までに返事する"
            )
    )
}

/// 画面の画像を渡して時点を保存すると、その時点の id の JPEG のファイルができ、バックアップから外れていること。
/// 見本のチャットの画面 (iPhone の画面の大きさ) で書いた 1 枚の大きさを、残す量の見積もりのためにテストの出力に出す
#if DEBUG
@MainActor @Test func upsertReadingMomentWritesScreenImageFile() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let image = try debugSampleChatScreenImage(sampleChat: .designReview)

    let fileURL = screenImageFileURL(
        readingMomentID: try upsertReadingMoment(
            readingMoment: readingMoment(chatTitle: "# design-review", texts: ["Hello"], readAt: testReadAt),
            screenImageFileImage: image,
            now: testReadAt,
            directoryURL: directoryURL
        ).id,
        directoryURL: directoryURL
    )
    let fileSize = try #require(try FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int)
    print("screenImageFileSize: \(fileSize) bytes (\(image.width)x\(image.height))")
    #expect(fileSize > 0)
    #expect(try fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    #expect(CGImageSourceCreateImageAtIndex(try #require(CGImageSourceCreateWithURL(fileURL as CFURL, nil)), 0, nil)?.width == image.width)
}
#endif

/// 記録のファイルを置き換えた時: 新しい中身になり、バックアップから外れたままで、置き換えに使った一時ファイルが残らないこと
@Test func saveReadingHistoryDataKeepsBackupExclusionWhenReplacingFile() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let fileURL = directoryURL.appendingPathComponent("record.json")

    try saveReadingHistoryData(data: Data("first".utf8), fileURL: fileURL)
    try saveReadingHistoryData(data: Data("second".utf8), fileURL: fileURL)

    #expect(try Data(contentsOf: fileURL) == Data("second".utf8))
    #expect(try fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directoryURL.path).filter { $0.hasSuffix(".staging") } == [])
}

/// 記録のファイルを置き換えられない時 (置き換える先が中身のあるディレクトリ): エラーを投げ、前の中身を残し、一時ファイルを残さないこと
@Test func saveReadingHistoryDataKeepsPreviousFileWhenReplaceFails() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let fileURL = directoryURL.appendingPathComponent("record.json")
    try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: true)
    try Data("kept".utf8).write(to: fileURL.appendingPathComponent("kept.txt"))

    #expect(throws: (any Error).self) {
        try saveReadingHistoryData(data: Data("new".utf8), fileURL: fileURL)
    }

    #expect(try Data(contentsOf: fileURL.appendingPathComponent("kept.txt")) == Data("kept".utf8))
    #expect(try FileManager.default.contentsOfDirectory(atPath: directoryURL.path).filter { $0.hasSuffix(".staging") } == [])
}

/// 時点を置き換える時に時点の記録を保存できない時: エラーを投げ、時点の画面の画像を前の画像のまま残し、新しい画像の一時ファイルを残さないこと
/// (前の発言と訳文のまま新しい画面を見せないため)
@Test func upsertReadingMomentKeepsPreviousScreenImageWhenRecordSaveFails() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let savedReadingMoment = try upsertReadingMoment(
        readingMoment: readingMoment(chatTitle: "# design-review", texts: ["Hello"], readAt: testReadAt),
        screenImageFileImage: try makeSolidImage(width: 10, height: 20, gray: 0.5),
        now: testReadAt,
        directoryURL: directoryURL
    )
    // 時点の記録のファイルを中身のあるディレクトリにして、置き換えられなくする
    let readingMomentsURL = readingMomentsFileURL(directoryURL: directoryURL)
    try FileManager.default.removeItem(at: readingMomentsURL)
    try FileManager.default.createDirectory(at: readingMomentsURL, withIntermediateDirectories: true)
    try Data("kept".utf8).write(to: readingMomentsURL.appendingPathComponent("kept.txt"))

    #expect(throws: (any Error).self) {
        try upsertReadingMoment(
            readingMoment: savedReadingMoment,
            screenImageFileImage: try makeSolidImage(width: 30, height: 40, gray: 0.5),
            now: testReadAt,
            directoryURL: directoryURL
        )
    }

    #expect(
        CGImageSourceCreateImageAtIndex(
            try #require(CGImageSourceCreateWithURL(screenImageFileURL(readingMomentID: savedReadingMoment.id, directoryURL: directoryURL) as CFURL, nil)),
            0,
            nil
        )?.width == 10
    )
    #expect(
        try FileManager.default.contentsOfDirectory(atPath: screenImagesDirectoryURL(directoryURL: directoryURL).path)
            .filter { $0.hasSuffix(".staging") } == []
    )
}

/// 残す期間を過ぎた記録を消す時: 期間を過ぎた時点と、時刻が今より後の時点、期間を過ぎた動画の記録を除き、
/// 時点が無くなったチャット、残す時点の無い画像、残す記録の無い動画のファイルを消すこと。
/// 残す時点のチャット・画像・動画と、セクション (チャットが無くなっても) は残すこと
@Test func removeExpiredReadingHistoryRemovesExpiredRecordsAndOrphanFiles() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let fifteenDaysAgo = testReadAt.addingTimeInterval(-15 * 24 * 60 * 60)
    let image = try makeSolidImage(width: 10, height: 20, gray: 0.5)
    // 3 つの時点を、upsertReadingMoment (保存する時にも期間で除く) を通さずにファイルへ直に書く
    let chats = ["Old chat", "Future chat", "# design-review"].map { Chat(id: UUID(), title: $0, titleReadFromScreen: $0, sectionID: nil) }
    let expired = readingMoment(chatTitle: chats[0].title, texts: ["Hello"], readAt: fifteenDaysAgo, chatID: chats[0].id)
    let future = readingMoment(chatTitle: chats[1].title, texts: ["Hello"], readAt: testReadAt.addingTimeInterval(60), chatID: chats[1].id)
    let kept = readingMoment(chatTitle: chats[2].title, texts: ["Hello"], readAt: testReadAt.addingTimeInterval(-60), chatID: chats[2].id)
    try saveReadingHistoryFile(value: [future, kept, expired], fileURL: readingMomentsFileURL(directoryURL: directoryURL))
    try saveReadingHistoryFile(value: chats, fileURL: chatsFileURL(directoryURL: directoryURL))
    for readingMoment in [expired, future, kept] {
        try writeScreenImageFile(image: image, fileURL: screenImageFileURL(readingMomentID: readingMoment.id, directoryURL: directoryURL))
    }
    let keptRecording = CaptureRecording(id: UUID(), startedAt: testReadAt.addingTimeInterval(-60))
    let expiredRecording = CaptureRecording(id: UUID(), startedAt: fifteenDaysAgo)
    try saveReadingHistoryFile(value: [keptRecording, expiredRecording], fileURL: captureRecordingsFileURL(directoryURL: directoryURL))
    for captureRecording in [keptRecording, expiredRecording] {
        try Data("video".utf8).write(to: captureRecordingFileURL(captureRecordingID: captureRecording.id, directoryURL: directoryURL))
    }
    // 記録に無い動画のファイル (記録を書いた後に本体アプリが終了して残ったもの)
    let orphanVideoFileURL = captureRecordingFileURL(captureRecordingID: UUID(), directoryURL: directoryURL)
    try Data("video".utf8).write(to: orphanVideoFileURL)
    let chatSection = try #require(try addChatSection(id: UUID(), name: "仕事", directoryURL: directoryURL))
    try moveChat(chatID: chats[0].id, sectionID: chatSection.id, directoryURL: directoryURL)

    try removeExpiredReadingHistory(now: testReadAt, directoryURL: directoryURL)

    #expect(try JSONDecoder().decode([ReadingMoment].self, from: Data(contentsOf: readingMomentsFileURL(directoryURL: directoryURL))) == [kept])
    #expect(loadChats(directoryURL: directoryURL) == [chats[2]])
    #expect(loadChatSections(directoryURL: directoryURL) == [chatSection])
    #expect(loadCaptureRecordings(directoryURL: directoryURL, now: testReadAt) == [keptRecording])
    let fileExists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
    #expect(fileExists(screenImageFileURL(readingMomentID: kept.id, directoryURL: directoryURL)))
    #expect(!fileExists(screenImageFileURL(readingMomentID: expired.id, directoryURL: directoryURL)))
    #expect(!fileExists(screenImageFileURL(readingMomentID: future.id, directoryURL: directoryURL)))
    #expect(fileExists(captureRecordingFileURL(captureRecordingID: keptRecording.id, directoryURL: directoryURL)))
    #expect(!fileExists(captureRecordingFileURL(captureRecordingID: expiredRecording.id, directoryURL: directoryURL)))
    #expect(!fileExists(orphanVideoFileURL))
}

/// 利用者が自分で足すチャット: 前後の空白を除いた名前・選んだアイコン・言語・関係で、画面から読んだままの名前を持たないチャットを末尾に足すこと。
/// 同じ id で 2 回足しても 1 つだけにし、前のチャットを変えないこと。空白だけの名前では足さずに nil を返すこと
@Test func addChatAppendsUserMadeChatOnce() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let existingChat = Chat(id: UUID(), title: "Harbor Books", titleReadFromScreen: "Harbor Books", sectionID: nil)
    try saveReadingHistoryFile(value: [existingChat], fileURL: chatsFileURL(directoryURL: directoryURL))
    let chatID = UUID()
    let expectedChat = Chat(
        id: chatID,
        title: "Mika",
        titleReadFromScreen: nil,
        sectionID: nil,
        targetLanguageIdentifier: "fr-Latn-FR",
        chatPartnerRelationship: .friendOrFamily,
        icon: .emoji(character: "🌸")
    )

    #expect(
        try addChat(
            id: chatID,
            title: "  Mika\n",
            icon: .emoji(character: "🌸"),
            targetLanguageIdentifier: "fr-Latn-FR",
            chatPartnerRelationship: .friendOrFamily,
            directoryURL: directoryURL
        ) == expectedChat
    )
    #expect(loadChats(directoryURL: directoryURL) == [existingChat, expectedChat])

    #expect(
        try addChat(id: chatID, title: "Other", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
            == expectedChat
    )
    #expect(loadChats(directoryURL: directoryURL) == [existingChat, expectedChat])

    #expect(try addChat(id: UUID(), title: " \n", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL) == nil)
    #expect(loadChats(directoryURL: directoryURL) == [existingChat, expectedChat])
}

/// 残す期間を過ぎた記録を消す時: 利用者が自分で足したチャットは、読み取った時点が 1 つも無くても残し、
/// 画面から自動で作ったチャットは、時点が無ければ消すこと
@Test func removeExpiredReadingHistoryKeepsUserMadeChatWithoutReadingMoments() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let userMadeChat = try #require(
        try addChat(id: UUID(), title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    )
    try saveReadingHistoryFile(
        value: [Chat(id: UUID(), title: "Harbor Books", titleReadFromScreen: "Harbor Books", sectionID: nil), userMadeChat],
        fileURL: chatsFileURL(directoryURL: directoryURL)
    )

    try removeExpiredReadingHistory(now: testReadAt, directoryURL: directoryURL)

    #expect(loadChats(directoryURL: directoryURL) == [userMadeChat])
}

/// チャットのアイコンの書き換え: 選んだチャットのアイコンだけを変え、選んでいない状態 (nil) にも戻せること。無いチャットでは何も変えないこと
@Test func changeChatIconChangesOnlyIconOfOneChat() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let chat = Chat(id: UUID(), title: "Design team", titleReadFromScreen: "# design-review", sectionID: nil, targetLanguageIdentifier: "de-Latn-DE")
    let otherChat = Chat(id: UUID(), title: "Mika", titleReadFromScreen: nil, sectionID: nil, icon: .emoji(character: "🌸"))
    try saveReadingHistoryFile(value: [chat, otherChat], fileURL: chatsFileURL(directoryURL: directoryURL))

    try changeChatIcon(chatID: chat.id, icon: .coloredInitial(color: .purple), directoryURL: directoryURL)
    #expect(
        loadChats(directoryURL: directoryURL) == [
            Chat(
                id: chat.id,
                title: "Design team",
                titleReadFromScreen: "# design-review",
                sectionID: nil,
                targetLanguageIdentifier: "de-Latn-DE",
                icon: .coloredInitial(color: .purple)
            ),
            otherChat,
        ]
    )

    try changeChatIcon(chatID: chat.id, icon: nil, directoryURL: directoryURL)
    try changeChatIcon(chatID: UUID(), icon: .emoji(character: "🎉"), directoryURL: directoryURL)
    #expect(loadChats(directoryURL: directoryURL) == [chat, otherChat])
}

/// チャットを消す操作: 読み取った時点が 1 つも無いチャットだけを消し、時点があるチャットと、ほかのチャットは残すこと。無いチャットでは何も変えないこと
@Test func deleteChatWithoutReadingMomentsDeletesOnlyChatWithoutMoments() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let emptyChat = try #require(
        try addChat(id: UUID(), title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    )
    let chatWithMoment = try #require(
        try addChat(id: UUID(), title: "Team", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    )
    _ = try upsertReadingMoment(
        readingMoment: readingMoment(chatTitle: "Harbor Books", texts: ["Hello"], readAt: testReadAt, chatID: chatWithMoment.id),
        screenImageFileImage: nil,
        now: testReadAt,
        directoryURL: directoryURL
    )

    try deleteChatWithoutReadingMoments(chatID: chatWithMoment.id, now: testReadAt, directoryURL: directoryURL)
    try deleteChatWithoutReadingMoments(chatID: UUID(), now: testReadAt, directoryURL: directoryURL)
    #expect(loadChats(directoryURL: directoryURL) == [emptyChat, chatWithMoment])

    try deleteChatWithoutReadingMoments(chatID: emptyChat.id, now: testReadAt, directoryURL: directoryURL)
    #expect(loadChats(directoryURL: directoryURL) == [chatWithMoment])
}

/// チャットに時点が無いかの判定 (「チャットを消す」を出す条件): 会話の画面に出さない時点 (発言の無い時点) だけがあるチャットも、時点があるものとすること
/// (消す操作 deleteChatWithoutReadingMoments が消さないチャットに、消す操作を出さないため)。ほかのチャットの時点は数えず、時点が無い時は無いとすること。
/// 発言の無い時点だけがあるチャットは、消す操作でも消えないこと
@Test func chatHasNoReadingMomentsCountsMomentsWithoutMessages() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let chat = try #require(
        try addChat(id: UUID(), title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    )
    let momentWithoutMessages = readingMoment(chatTitle: "Mika", texts: [], readAt: testReadAt, chatID: chat.id)
    #expect(readingMomentsOfChat(chatID: chat.id, readingMoments: [momentWithoutMessages]).isEmpty)
    #expect(!chatHasNoReadingMoments(chatID: chat.id, readingMoments: [momentWithoutMessages]))
    #expect(chatHasNoReadingMoments(chatID: chat.id, readingMoments: [readingMoment(chatTitle: "Team", texts: ["Hello"], readAt: testReadAt, chatID: UUID())]))
    #expect(chatHasNoReadingMoments(chatID: chat.id, readingMoments: []))

    _ = try upsertReadingMoment(readingMoment: momentWithoutMessages, screenImageFileImage: nil, now: testReadAt, directoryURL: directoryURL)
    try deleteChatWithoutReadingMoments(chatID: chat.id, now: testReadAt, directoryURL: directoryURL)
    #expect(loadChats(directoryURL: directoryURL) == [chat])
}

/// 時点を入れるチャットがまだあるかの確かめ (readingMomentInExistingChat): 一覧にあるチャットの時点はそのまま返し、一覧に無いチャット (消された) の時点は
/// チャットを決めていない時点にして返すこと (消えたチャットの識別子を持つ時点を残さないため)。もともとチャットを決めていない時点はそのまま返すこと
@Test func readingMomentInExistingChatClearsOnlyMissingChat() {
    let chat = Chat(id: UUID(), title: "Mika", titleReadFromScreen: nil, sectionID: nil)
    let momentInChat = readingMoment(chatTitle: "Mika", texts: ["Hello"], readAt: testReadAt, chatID: chat.id)
    let momentWithoutChat = readingMoment(chatTitle: "Mika", texts: ["Hello"], readAt: testReadAt, chatID: nil)
    #expect(readingMomentInExistingChat(readingMoment: momentInChat, chats: [chat]) == momentInChat)
    #expect(readingMomentInExistingChat(readingMoment: momentInChat, chats: []).chatID == nil)
    #expect(readingMomentInExistingChat(readingMoment: momentInChat, chats: []).messages == momentInChat.messages)
    #expect(readingMomentInExistingChat(readingMoment: momentWithoutChat, chats: [chat]) == momentWithoutChat)
}

/// キーボードで選んだチャット (chatID を入れた時点) は、画面から読んだ名前が別でも、その名前のチャットを新しく作らず、選んだチャットに入れること
@Test func upsertReadingMomentKeepsGivenChatWithoutAddingChatForScreenTitle() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let selectedChat = try #require(
        try addChat(id: UUID(), title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    )

    #expect(
        try upsertReadingMoment(
            readingMoment: readingMoment(chatTitle: "Harbor Books", texts: ["Hello"], readAt: testReadAt, chatID: selectedChat.id),
            screenImageFileImage: nil,
            now: testReadAt,
            directoryURL: directoryURL
        ).chatID == selectedChat.id
    )
    #expect(loadChats(directoryURL: directoryURL) == [selectedChat])
}

/// アイコンを足す前に保存したチャット (chats.json に icon のキーが無い) は、アイコンを選んでいない (nil) として読み、ほかの項目はそのまま読むこと。
/// 保存してあるアイコンの 2 つの形 (絵文字・色つきの頭文字) と、画面から読んだままの名前が無いチャットを読めること
@Test func chatsSavedBeforeIconAreReadWithoutIconAndSavedIconsAreRead() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let chatIDs = [UUID(), UUID(), UUID()]
    try Data(
        #"""
        [
          {"id":"\#(chatIDs[0].uuidString)","title":"Design team","titleReadFromScreen":"# design-review","targetLanguageIdentifier":"de-Latn-DE","chatPartnerRelationship":"coworker"},
          {"id":"\#(chatIDs[1].uuidString)","title":"Mika","icon":{"emoji":{"character":"🌸"}}},
          {"id":"\#(chatIDs[2].uuidString)","title":"Team","icon":{"coloredInitial":{"color":"blue"}}}
        ]
        """#.utf8
    ).write(to: chatsFileURL(directoryURL: directoryURL))

    #expect(
        loadChats(directoryURL: directoryURL) == [
            Chat(
                id: chatIDs[0],
                title: "Design team",
                titleReadFromScreen: "# design-review",
                sectionID: nil,
                targetLanguageIdentifier: "de-Latn-DE",
                chatPartnerRelationship: .coworker
            ),
            Chat(id: chatIDs[1], title: "Mika", titleReadFromScreen: nil, sectionID: nil, icon: .emoji(character: "🌸")),
            Chat(id: chatIDs[2], title: "Team", titleReadFromScreen: nil, sectionID: nil, icon: .coloredInitial(color: .blue)),
        ]
    )
}

/// 動画の記録を読み出す時: 始めてから 14 日を過ぎたものを除き (ちょうど 14 日は除き、その 1 秒前は残す)、新しい順に並べること
@Test func loadCaptureRecordingsDropsRecordingsOlderThan14Days() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let justKept = CaptureRecording(id: UUID(), startedAt: testReadAt.addingTimeInterval(-readingHistoryRetentionInterval + 1))
    let newest = CaptureRecording(id: UUID(), startedAt: testReadAt)
    try addCaptureRecording(captureRecording: justKept, now: testReadAt, directoryURL: directoryURL)
    try addCaptureRecording(
        captureRecording: CaptureRecording(id: UUID(), startedAt: testReadAt.addingTimeInterval(-readingHistoryRetentionInterval)),
        now: testReadAt,
        directoryURL: directoryURL
    )
    try addCaptureRecording(captureRecording: newest, now: testReadAt, directoryURL: directoryURL)

    #expect(loadCaptureRecordings(directoryURL: directoryURL, now: testReadAt) == [newest, justKept])
}

/// 全部消すと、時点・チャット・セクション・動画の記録と、画像・動画のファイルがすべて無くなり、
/// 空のディレクトリ (バックアップから外れたまま) が残って次の時点を保存できること
@Test func deleteAllReadingHistoryRemovesEverythingAndKeepsDirectoryUsable() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let saved = try upsertReadingMoment(
        readingMoment: readingMoment(chatTitle: "# design-review", texts: ["Hello"], readAt: testReadAt),
        screenImageFileImage: try makeSolidImage(width: 10, height: 20, gray: 0.5),
        now: testReadAt,
        directoryURL: directoryURL
    )
    _ = try addChatSection(id: UUID(), name: "仕事", directoryURL: directoryURL)
    let captureRecording = CaptureRecording(id: UUID(), startedAt: testReadAt)
    try addCaptureRecording(captureRecording: captureRecording, now: testReadAt, directoryURL: directoryURL)
    try Data("video".utf8).write(to: captureRecordingFileURL(captureRecordingID: captureRecording.id, directoryURL: directoryURL))

    try deleteAllReadingHistory(directoryURL: directoryURL)

    #expect(loadReadingMoments(directoryURL: directoryURL, now: testReadAt).isEmpty)
    #expect(loadChats(directoryURL: directoryURL).isEmpty)
    #expect(loadChatSections(directoryURL: directoryURL).isEmpty)
    #expect(loadCaptureRecordings(directoryURL: directoryURL, now: testReadAt).isEmpty)
    #expect(!FileManager.default.fileExists(atPath: screenImageFileURL(readingMomentID: saved.id, directoryURL: directoryURL).path))
    #expect(try FileManager.default.contentsOfDirectory(atPath: screenImagesDirectoryURL(directoryURL: directoryURL).path).isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: captureRecordingsDirectoryURL(directoryURL: directoryURL).path).isEmpty)
    #expect(try directoryURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

    _ = try upsertReadingMoment(
        readingMoment: readingMoment(chatTitle: "Harbor Books", texts: ["Hi"], readAt: testReadAt),
        screenImageFileImage: try makeSolidImage(width: 10, height: 20, gray: 0.5),
        now: testReadAt,
        directoryURL: directoryURL
    )
    #expect(loadReadingMoments(directoryURL: directoryURL, now: testReadAt).count == 1)
}

/// チャットの名前の書き換え: 前後の空白を除いた名前にし、画面から読んだ名前は変えないこと。空白だけの名前と、無いチャットでは何も変えないこと
@Test func renameChatTrimsTitleAndIgnoresBlankTitleOrMissingChat() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let chatID = try #require(
        try upsertReadingMoment(
            readingMoment: readingMoment(chatTitle: "# design-review", texts: ["Hello"], readAt: testReadAt),
            screenImageFileImage: nil,
            now: testReadAt,
            directoryURL: directoryURL
        ).chatID
    )

    try renameChat(chatID: chatID, title: "  Design team \n", directoryURL: directoryURL)
    #expect(loadChats(directoryURL: directoryURL) == [Chat(id: chatID, title: "Design team", titleReadFromScreen: "# design-review", sectionID: nil)])

    try renameChat(chatID: chatID, title: "   ", directoryURL: directoryURL)
    try renameChat(chatID: UUID(), title: "Other", directoryURL: directoryURL)
    #expect(loadChats(directoryURL: directoryURL).map(\.title) == ["Design team"])
}

/// チャットの言語と関係の書き換え: 言語を書き換えると関係はそのまま、関係を書き換えると言語はそのままで、ほかのチャットは変わらないこと。
/// 関係は未選択 (nil) にも戻せること。無いチャットでは何も変えないこと
@Test func changeChatReadingChoicesChangeOnlyOneFieldOfOneChat() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let save = { (chatTitle: String) in
        try #require(
            try upsertReadingMoment(
                readingMoment: readingMoment(chatTitle: chatTitle, texts: ["Hello"], readAt: testReadAt),
                screenImageFileImage: nil,
                now: testReadAt,
                directoryURL: directoryURL
            ).chatID
        )
    }
    let chatID = try save("# design-review")
    let otherChatID = try save("Harbor Books")
    let otherChat = loadChats(directoryURL: directoryURL).first { $0.id == otherChatID }

    try changeChatPartnerRelationship(chatID: chatID, chatPartnerRelationship: .coworker, directoryURL: directoryURL)
    try changeChatTargetLanguage(chatID: chatID, targetLanguageIdentifier: "de-Latn-DE", directoryURL: directoryURL)
    #expect(loadChats(directoryURL: directoryURL).first { $0.id == chatID }?.chatPartnerRelationship == .coworker)
    #expect(loadChats(directoryURL: directoryURL).first { $0.id == chatID }?.targetLanguageIdentifier == "de-Latn-DE")

    try changeChatPartnerRelationship(chatID: chatID, chatPartnerRelationship: nil, directoryURL: directoryURL)
    #expect(loadChats(directoryURL: directoryURL).first { $0.id == chatID }?.chatPartnerRelationship == nil)
    #expect(loadChats(directoryURL: directoryURL).first { $0.id == chatID }?.targetLanguageIdentifier == "de-Latn-DE")
    #expect(loadChats(directoryURL: directoryURL).first { $0.id == otherChatID } == otherChat)

    let chats = loadChats(directoryURL: directoryURL)
    try changeChatTargetLanguage(chatID: UUID(), targetLanguageIdentifier: "fr-Latn-FR", directoryURL: directoryURL)
    try changeChatPartnerRelationship(chatID: UUID(), chatPartnerRelationship: .stranger, directoryURL: directoryURL)
    #expect(loadChats(directoryURL: directoryURL) == chats)
}

/// セクション: 名前の前後の空白を除いて作り、空白だけの名前では作らないこと。チャットをセクションへ移せて、
/// セクションを消すとそこにあったチャットはセクションに置かない状態に戻り、ほかのセクションのチャットはそのままであること
@Test func chatSectionsCanBeAddedMovedIntoAndDeleted() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let save = { (chatTitle: String) in
        try #require(
            try upsertReadingMoment(
                readingMoment: readingMoment(chatTitle: chatTitle, texts: ["Hello"], readAt: testReadAt),
                screenImageFileImage: nil,
                now: testReadAt,
                directoryURL: directoryURL
            ).chatID
        )
    }
    let designReviewID = try save("# design-review")
    let harborBooksID = try save("Harbor Books")

    #expect(try addChatSection(id: UUID(), name: "  ", directoryURL: directoryURL) == nil)
    let work = try #require(try addChatSection(id: UUID(), name: " 仕事 ", directoryURL: directoryURL))
    let shopping = try #require(try addChatSection(id: UUID(), name: "買い物", directoryURL: directoryURL))
    #expect(work.name == "仕事")
    #expect(loadChatSections(directoryURL: directoryURL) == [work, shopping])

    try moveChat(chatID: designReviewID, sectionID: work.id, directoryURL: directoryURL)
    try moveChat(chatID: harborBooksID, sectionID: shopping.id, directoryURL: directoryURL)
    try deleteChatSection(sectionID: work.id, directoryURL: directoryURL)

    #expect(loadChatSections(directoryURL: directoryURL) == [shopping])
    #expect(loadChats(directoryURL: directoryURL).map(\.sectionID) == [nil, shopping.id])
}

/// 取り込み中に読んだ画面の扱い: 前の時点が無い時と、両方で読めたチャットの名前が違う時は足すこと。
/// 片方で名前を読めなかった時は名前で分けず、発言で決めること
@Test func captureReadingMomentActionAddsForFirstScreenOrDifferentChat() {
    let previous = readingMoment(chatTitle: "# design-review", texts: ["A", "B"], readAt: testReadAt)
    let messages = previous.messages

    #expect(captureReadingMomentAction(previousReadingMoment: nil, chatTitleReadFromScreen: "# design-review", messages: messages) == .add)
    #expect(captureReadingMomentAction(previousReadingMoment: previous, chatTitleReadFromScreen: "# random", messages: messages) == .add)
    #expect(captureReadingMomentAction(previousReadingMoment: previous, chatTitleReadFromScreen: "#Design Review", messages: messages) == .replace)
    #expect(captureReadingMomentAction(previousReadingMoment: previous, chatTitleReadFromScreen: nil, messages: messages) == .replace)
}

/// 前の時点の名前を読めず、新しい画面の名前を読めた時は、名前では分けずに発言で決めること (同じ発言なら置き換え、すべて消えたら足す)
@Test func captureReadingMomentActionUsesMessagesWhenPreviousTitleIsMissing() {
    let previous = readingMoment(chatTitle: nil, texts: ["A", "B"], readAt: testReadAt)

    #expect(captureReadingMomentAction(previousReadingMoment: previous, chatTitleReadFromScreen: "# random", messages: previous.messages) == .replace)
    #expect(
        captureReadingMomentAction(
            previousReadingMoment: previous,
            chatTitleReadFromScreen: "# random",
            messages: [TranslatedMessage(originalText: "C", translatedText: "")]
        ) == .add
    )
}

/// 読んだ名前のチャットが一覧にあればその id を返して一覧を変えず (記号と大文字小文字の違いは同じ名前とみなす)、無ければ新しいチャットを末尾に足すこと。
/// 名前を読めなかった時と、記号だけで比べる文字が残らない名前の時は、チャットを決めないこと
@Test func chatIDAddingChatIfNeededFindsOrAddsChatByComparableTitle() {
    let existingChat = Chat(id: UUID(), title: "デザインの相談", titleReadFromScreen: "# design-review", sectionID: nil)
    let newChatID = UUID()

    let sameChat = chatIDAddingChatIfNeeded(chatTitleReadFromScreen: "#Design Review", chats: [existingChat], newChatID: newChatID)
    #expect(sameChat.chatID == existingChat.id)
    #expect(sameChat.chats == [existingChat])
    let newChat = chatIDAddingChatIfNeeded(chatTitleReadFromScreen: "# random", chats: [existingChat], newChatID: newChatID)
    #expect(newChat.chatID == newChatID)
    #expect(newChat.chats == [existingChat, Chat(id: newChatID, title: "# random", titleReadFromScreen: "# random", sectionID: nil)])
    for chatTitleReadFromScreen in [nil, "###", " "] {
        let noChat = chatIDAddingChatIfNeeded(chatTitleReadFromScreen: chatTitleReadFromScreen, chats: [existingChat], newChatID: newChatID)
        #expect(noChat.chatID == nil)
        #expect(noChat.chats == [existingChat])
    }
}

/// 取り込み中に読んだ画面の扱い: 前の時点の発言がすべて残る時 (新しい発言が下に増えた・同じ画面) は置き換え、
/// 前の時点の発言の半分以上が消えた時は足し、半分より少なく消えた時は持つこと (半分ちょうどが境目)
@Test func captureReadingMomentActionDependsOnHowManyPreviousMessagesAreLost() {
    let action = { (texts: [String]) in
        captureReadingMomentAction(
            previousReadingMoment: readingMoment(chatTitle: nil, texts: ["A", "B", "C", "D"], readAt: testReadAt),
            chatTitleReadFromScreen: nil,
            messages: texts.map { TranslatedMessage(originalText: $0, translatedText: "") }
        )
    }

    #expect(action(["A", "B", "C", "D"]) == .replace)
    // 空白と記号の読み方が違っても同じ発言とみなす
    #expect(action(["A.", " B", "C", "D", "E"]) == .replace)
    // 4 つのうち 1 つが消えた
    #expect(action(["B", "C", "D", "E"]) == .hold)
    // 4 つのうち 2 つが消えた (半分ちょうど)
    #expect(action(["C", "D", "E", "F"]) == .add)
    #expect(action(["E", "F"]) == .add)
}

/// 持っておいた画面にしか映らなかった発言がある時だけ、持っておいた画面も時点として残すこと:
/// 持っておいた画面の発言がすべて前の時点か新しい画面にある時は残さない
@Test func heldMessagesWouldBeLostOnlyWhenHeldScreenHasMessagesNotKeptElsewhere() {
    let messages = { (texts: [String]) in texts.map { TranslatedMessage(originalText: $0, translatedText: "") } }

    #expect(heldMessagesWouldBeLost(heldMessages: messages(["B", "C", "D", "E"]), previousMessages: messages(["A", "B", "C", "D"]), newMessages: messages(["F", "G"])))
    #expect(!heldMessagesWouldBeLost(heldMessages: messages(["B", "C", "D", "E"]), previousMessages: messages(["A", "B", "C", "D"]), newMessages: messages(["E", "F"])))
    #expect(!heldMessagesWouldBeLost(heldMessages: messages(["B", "C"]), previousMessages: messages(["A", "B", "C", "D"]), newMessages: []))
}

/// 検索: 発言の原文・訳文・メモ・画面から読んだ名前・利用者が付けたチャットの名前のどれかに含まれる時点を、大文字小文字を区別せず、新しい順に返すこと。
/// 空白だけの検索語では何も返さず、発言の無い時点 (一覧に出さない) は返さないこと
@Test func searchReadingMomentsMatchesMessagesMemoAndChatNames() {
    let chat = Chat(id: UUID(), title: "Design team", titleReadFromScreen: "# design-review", sectionID: nil)
    let byOriginal = readingMoment(chatTitle: nil, texts: ["Lunch tomorrow?"], readAt: testReadAt)
    let byMemo = readingMoment(chatTitle: nil, texts: ["Hello"], readAt: testReadAt.addingTimeInterval(10), memo: "Lunch の店を探す")
    let byChatTitle = readingMoment(chatTitle: "# design-review", texts: ["Hello"], readAt: testReadAt.addingTimeInterval(20), chatID: chat.id)
    let search = { (query: String) in
        searchReadingMoments(
            query: query,
            readingMoments: [byOriginal, byMemo, byChatTitle, readingMoment(chatTitle: "Lunch club", texts: [], readAt: testReadAt.addingTimeInterval(30))],
            chats: [chat]
        )
    }

    #expect(search("LUNCH") == [byMemo, byOriginal])
    // 訳文 (「訳: Lunch tomorrow?」) で当たる
    #expect(search("訳: lunch") == [byOriginal])
    #expect(search("design team") == [byChatTitle])
    #expect(search("design-review") == [byChatTitle])
    #expect(search("  ").isEmpty)
    #expect(search("dinner").isEmpty)
}

/// 一覧のセクションに並べるチャット: そのセクションのチャットだけを、最後に読んだ時点の新しい順に並べ、
/// 画面から読んだ名前で作られたチャットのうち、発言のある時点が 1 つも無いものは並べないこと。利用者が自分で足したチャットは、時点が無くても、
/// 時点のあるチャットの後に並べること。会話の画面の時点は古い順で、名前を読めなかった時点は新しい順に並べること
@Test func readingHistoryListHelpersFilterAndOrderMoments() {
    let section = ChatSection(id: UUID(), name: "仕事")
    let olderChat = Chat(id: UUID(), title: "A", titleReadFromScreen: "A", sectionID: nil)
    let newerChat = Chat(id: UUID(), title: "B", titleReadFromScreen: "B", sectionID: nil)
    let emptyChat = Chat(id: UUID(), title: "C", titleReadFromScreen: "C", sectionID: nil)
    let sectionChat = Chat(id: UUID(), title: "D", titleReadFromScreen: "D", sectionID: section.id)
    let olderChatFirst = readingMoment(chatTitle: "A", texts: ["1"], readAt: testReadAt, chatID: olderChat.id)
    let olderChatLatest = readingMoment(chatTitle: "A", texts: ["2"], readAt: testReadAt.addingTimeInterval(10), chatID: olderChat.id)
    let withoutChatOlder = readingMoment(chatTitle: nil, texts: ["5"], readAt: testReadAt)
    let withoutChatNewer = readingMoment(chatTitle: nil, texts: ["6"], readAt: testReadAt.addingTimeInterval(5))
    let readingMoments = [
        olderChatFirst,
        olderChatLatest,
        // olderChat の一番新しい時点だが、発言が無い
        readingMoment(chatTitle: "A", texts: [], readAt: testReadAt.addingTimeInterval(100), chatID: olderChat.id),
        readingMoment(chatTitle: "B", texts: ["3"], readAt: testReadAt.addingTimeInterval(20), chatID: newerChat.id),
        readingMoment(chatTitle: "C", texts: [], readAt: testReadAt.addingTimeInterval(30), chatID: emptyChat.id),
        readingMoment(chatTitle: "D", texts: ["4"], readAt: testReadAt, chatID: sectionChat.id),
        withoutChatOlder,
        withoutChatNewer,
        readingMoment(chatTitle: nil, texts: [], readAt: testReadAt.addingTimeInterval(6)),
    ]
    let chats = [olderChat, newerChat, emptyChat, sectionChat]

    #expect(chatsInReadingHistorySection(sectionID: nil, chats: chats, readingMoments: readingMoments) == [newerChat, olderChat])
    #expect(chatsInReadingHistorySection(sectionID: section.id, chats: chats, readingMoments: readingMoments) == [sectionChat])
    // 利用者が自分で足したチャットは、時点が無くても、時点のあるチャットの後に、履歴の並びの順で並べる (セクションに置いたものはそのセクションに)
    let userMadeChats = ["E", "F"].map { Chat(id: UUID(), title: $0, titleReadFromScreen: nil, sectionID: nil) }
    let userMadeSectionChat = Chat(id: UUID(), title: "G", titleReadFromScreen: nil, sectionID: section.id)
    let userMadeChatWithMoment = Chat(id: UUID(), title: "H", titleReadFromScreen: nil, sectionID: nil)
    #expect(
        chatsInReadingHistorySection(
            sectionID: nil,
            chats: userMadeChats + [userMadeSectionChat, userMadeChatWithMoment] + chats,
            readingMoments: readingMoments + [readingMoment(chatTitle: nil, texts: ["7"], readAt: testReadAt.addingTimeInterval(15), chatID: userMadeChatWithMoment.id)]
        ) == [newerChat, userMadeChatWithMoment, olderChat] + userMadeChats
    )
    #expect(
        chatsInReadingHistorySection(sectionID: section.id, chats: userMadeChats + [userMadeSectionChat] + chats, readingMoments: readingMoments)
            == [sectionChat, userMadeSectionChat]
    )
    #expect(latestShownReadingMoment(chatID: olderChat.id, readingMoments: readingMoments) == olderChatLatest)
    #expect(latestShownReadingMoment(chatID: emptyChat.id, readingMoments: readingMoments) == nil)
    #expect(readingMomentsOfChat(chatID: olderChat.id, readingMoments: readingMoments) == [olderChatFirst, olderChatLatest])
    #expect(readingMomentsWithoutChat(readingMoments: readingMoments) == [withoutChatNewer, withoutChatOlder])
}

/// 最初の画面に一覧を出すか: 発言のある時点が 1 つでもある時と、時点が無くても利用者が自分で足したチャットがある時は出すこと。
/// 何も無い時と、発言の無い時点・画面から自動で作ったチャットしか無い時は出さず、まだ読み取りが無い案内を出すこと
/// (自分で足したチャットを数えないと、チャットを足しても最初の画面が空の案内のままになる)
@Test func hasChatsShownInReadingHistoryCountsShownMomentsAndUserMadeChats() {
    let autoChat = Chat(id: UUID(), title: "A", titleReadFromScreen: "A", sectionID: nil)
    let userMadeChat = Chat(id: UUID(), title: "Mika", titleReadFromScreen: nil, sectionID: nil)
    let emptyReadingMoment = readingMoment(chatTitle: "A", texts: [], readAt: testReadAt, chatID: autoChat.id)
    let shownReadingMoment = readingMoment(chatTitle: "A", texts: ["1"], readAt: testReadAt, chatID: autoChat.id)

    #expect(!hasChatsShownInReadingHistory(chats: [], readingMoments: []))
    #expect(!hasChatsShownInReadingHistory(chats: [autoChat], readingMoments: [emptyReadingMoment]))
    #expect(hasChatsShownInReadingHistory(chats: [autoChat], readingMoments: [emptyReadingMoment, shownReadingMoment]))
    #expect(hasChatsShownInReadingHistory(chats: [autoChat, userMadeChat], readingMoments: [emptyReadingMoment]))
    #expect(hasChatsShownInReadingHistory(chats: [userMadeChat], readingMoments: []))
    // チャットに入っていない時点 (名前を読めなかった画面) だけでも出す
    #expect(hasChatsShownInReadingHistory(chats: [], readingMoments: [readingMoment(chatTitle: nil, texts: ["1"], readAt: testReadAt)]))
}

/// 最初の画面の上のタブに並べるチャット: 一覧の上からの順 (セクションに置いていないチャットが先で、次に作った順のセクション。
/// それぞれの中は一覧と同じで、最後に読んだ時点の新しい順の後に、時点の無い自分で足したチャット) に並べること。
/// 画面から自動で作ったチャットで発言のある時点が無いものは、一覧と同じく並べないこと
@Test func chatsInReadingHistoryTabsFollowListOrderAcrossSections() {
    let firstSection = ChatSection(id: UUID(), name: "Work")
    let secondSection = ChatSection(id: UUID(), name: "Friends")
    let olderChat = Chat(id: UUID(), title: "A", titleReadFromScreen: "A", sectionID: nil)
    let newerChat = Chat(id: UUID(), title: "B", titleReadFromScreen: "B", sectionID: nil)
    let emptyAutoChat = Chat(id: UUID(), title: "C", titleReadFromScreen: "C", sectionID: nil)
    let userMadeChat = Chat(id: UUID(), title: "Mika", titleReadFromScreen: nil, sectionID: nil)
    let firstSectionChat = Chat(id: UUID(), title: "D", titleReadFromScreen: "D", sectionID: firstSection.id)
    let secondSectionChat = Chat(id: UUID(), title: "E", titleReadFromScreen: nil, sectionID: secondSection.id)
    let readingMoments = [
        readingMoment(chatTitle: "A", texts: ["1"], readAt: testReadAt, chatID: olderChat.id),
        readingMoment(chatTitle: "B", texts: ["2"], readAt: testReadAt.addingTimeInterval(10), chatID: newerChat.id),
        readingMoment(chatTitle: "C", texts: [], readAt: testReadAt.addingTimeInterval(20), chatID: emptyAutoChat.id),
        // セクションのチャットの時点が最も新しくても、セクションに置いていないチャットの後に並べる
        readingMoment(chatTitle: "D", texts: ["3"], readAt: testReadAt.addingTimeInterval(30), chatID: firstSectionChat.id),
    ]

    #expect(
        chatsInReadingHistoryTabs(
            // 履歴の並び (足した順) がタブの順と違うようにしておく
            chats: [secondSectionChat, firstSectionChat, userMadeChat, emptyAutoChat, olderChat, newerChat],
            chatSections: [firstSection, secondSection],
            readingMoments: readingMoments
        ) == [newerChat, olderChat, userMadeChat, firstSectionChat, secondSectionChat]
    )
    #expect(chatsInReadingHistoryTabs(chats: [emptyAutoChat], chatSections: [firstSection], readingMoments: readingMoments).isEmpty)
}

/// 最初の画面のタブで読み直した後: 選んでいたチャットがタブに並んでいればそのまま見せ、並ばなくなった時 (消した・期間を過ぎた) と
/// 選んでいなかった時は「すべて」(nil) を見せること (消えたチャットの会話の画面を出し続けない)
@Test func retainedReadingHistoryTabChatIDKeepsListedChatOrFallsBackToAll() {
    let listedChat = Chat(id: UUID(), title: "A", titleReadFromScreen: "A", sectionID: nil)
    let otherChat = Chat(id: UUID(), title: "B", titleReadFromScreen: nil, sectionID: nil)

    #expect(retainedReadingHistoryTabChatID(selectedChatID: listedChat.id, tabChats: [otherChat, listedChat]) == listedChat.id)
    #expect(retainedReadingHistoryTabChatID(selectedChatID: listedChat.id, tabChats: [otherChat]) == nil)
    #expect(retainedReadingHistoryTabChatID(selectedChatID: listedChat.id, tabChats: []) == nil)
    #expect(retainedReadingHistoryTabChatID(selectedChatID: nil, tabChats: [otherChat, listedChat]) == nil)
}

/// 会話の画面で読み直した後: 見せていた時点が残っていればそのまま、無くなった時は最も新しい時点 (古い順の最後)、時点が無い時は nil を見せること
@Test func retainedReadingMomentIDKeepsSelectionOrFallsBackToLatest() {
    let older = readingMoment(chatTitle: "A", texts: ["1"], readAt: testReadAt)
    let newer = readingMoment(chatTitle: "A", texts: ["2"], readAt: testReadAt.addingTimeInterval(10))

    #expect(retainedReadingMomentID(selectedReadingMomentID: older.id, readingMoments: [older, newer]) == older.id)
    #expect(retainedReadingMomentID(selectedReadingMomentID: UUID(), readingMoments: [older, newer]) == newer.id)
    #expect(retainedReadingMomentID(selectedReadingMomentID: nil, readingMoments: [older, newer]) == newer.id)
    #expect(retainedReadingMomentID(selectedReadingMomentID: older.id, readingMoments: []) == nil)
}

/// 取り込みの動画の中の時点の位置: 書けている間は受け取った時刻の秒数を返すこと。書けなくなった (やめた) 後は、
/// 最後に書いた画面までの時刻だけ秒数を返し、その後に受け取った画面と、recorder が無い時は秒数を返さないこと (動画にその画面が無いため)。
/// どの場合も取り込みの id は返すこと (書き出しで、その取り込みで読んだ時点を集めるため)
@Test(.timeLimit(.minutes(1))) func captureVideoRecordingPositionHasNoSecondsAfterRecorderStops() async throws {
    let captureRecording = CaptureRecording(id: UUID(), startedAt: testReadAt)
    let recorder = CaptureVideoRecorder(
        fileURL: captureRecordingFileURL(captureRecordingID: captureRecording.id, directoryURL: try makeReadingHistoryDirectoryURL()),
        maxFileSize: captureVideoMaxFileSize
    )
    let image = try makeSolidImage(width: 1206, height: 2622, gray: 0.2)
    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 0, timeout: .seconds(5)))
    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 2, timeout: .seconds(5)))

    #expect(
        captureVideoRecordingPosition(captureRecording: captureRecording, recorder: recorder, shownAt: testReadAt.addingTimeInterval(3))
            == RecordingPosition(captureRecordingID: captureRecording.id, secondsFromStart: 3)
    )
    recorder.cancel()
    #expect(
        captureVideoRecordingPosition(captureRecording: captureRecording, recorder: recorder, shownAt: testReadAt.addingTimeInterval(2))
            == RecordingPosition(captureRecordingID: captureRecording.id, secondsFromStart: 2)
    )
    #expect(
        captureVideoRecordingPosition(captureRecording: captureRecording, recorder: recorder, shownAt: testReadAt.addingTimeInterval(3))
            == RecordingPosition(captureRecordingID: captureRecording.id, secondsFromStart: nil)
    )
    #expect(
        captureVideoRecordingPosition(captureRecording: captureRecording, recorder: nil, shownAt: testReadAt.addingTimeInterval(1))
            == RecordingPosition(captureRecordingID: captureRecording.id, secondsFromStart: nil)
    )
}

/// 動画の縦横: 長い辺を 1280 までに縮めて縦横の比を保ち、縦横を 2 の倍数にそろえること。小さい画面は縮めないこと
@Test func captureVideoSizeFitsLongEdgeAndKeepsEvenDimensions() {
    // iPhone 17 の画面の画素 (1206 x 2622)
    #expect(captureVideoSize(imageWidth: 1206, imageHeight: 2622) == (width: 588, height: 1280))
    #expect(captureVideoSize(imageWidth: 2622, imageHeight: 1206) == (width: 1280, height: 588))
    #expect(captureVideoSize(imageWidth: 1280, imageHeight: 720) == (width: 1280, height: 720))
    #expect(captureVideoSize(imageWidth: 101, imageHeight: 201) == (width: 100, height: 200))
}

/// 動画を書くと、再生できる .mov のファイル (映像の track があり、長さが閉じた秒数) ができ、バックアップから外れていること。
/// 前に書いた画面より前の秒数の画面は書かないこと。書いた動画の大きさを、残す量の見積もりのためにテストの出力に出す
@Test(.timeLimit(.minutes(1))) func captureVideoRecorderWritesPlayableMovie() async throws {
    let fileURL = captureRecordingFileURL(captureRecordingID: UUID(), directoryURL: try makeReadingHistoryDirectoryURL())
    let recorder = CaptureVideoRecorder(fileURL: fileURL, maxFileSize: captureVideoMaxFileSize)

    for index in 0..<5 {
        recorder.append(image: try makeSolidImage(width: 1206, height: 2622, gray: CGFloat(index) / 5), secondsFromStart: Double(index) * 2)
    }
    // 前に書いた画面 (8 秒) より前の秒数
    recorder.append(image: try makeSolidImage(width: 1206, height: 2622, gray: 1), secondsFromStart: 3)
    await recorder.finish(secondsFromStart: 10)

    #expect(recorder.stopReason == .finished)
    let asset = AVURLAsset(url: fileURL)
    #expect(try await asset.load(.duration).seconds == 10)
    #expect(try await #require(try await asset.loadTracks(withMediaType: .video).first).load(.naturalSize) == CGSize(width: 588, height: 1280))
    #expect(try fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    print("captureVideoFileSize: \(try #require(try FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int)) bytes (10 seconds)")
}

/// 動画を閉じる前にアプリが終了しても、最後に渡した画面の 12 秒前までの動画が残って再生できること。
/// 取り込みを始めて 30 秒ほどで終了した時 (最後の画面が 28 秒) と、1 分ほどで終了した時 (58 秒) を確かめる。
/// 閉じていない書きかけのファイルを別の場所に写して、アプリが終了した後に残るファイルの代わりにする
@Test(.timeLimit(.minutes(1)), arguments: [28.0, 58.0])
func captureVideoRecorderLeavesPlayableMovieWithoutFinishing(lastSecondsFromStart: Double) async throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let fileURL = captureRecordingFileURL(captureRecordingID: UUID(), directoryURL: directoryURL)
    let recorder = CaptureVideoRecorder(fileURL: fileURL, maxFileSize: captureVideoMaxFileSize)
    defer {
        recorder.cancel()
    }
    for (index, secondsFromStart) in stride(from: 0, through: lastSecondsFromStart, by: 2).enumerated() {
        // 5 秒: 1 枚の符号化を待つ上限。テストの上限 (1 分) の中に収まる長さとして置いた
        #expect(
            await recorder.appendWaitingForWriter(
                image: try makeSolidImage(width: 1206, height: 2622, gray: CGFloat(index % 2)),
                secondsFromStart: secondsFromStart,
                timeout: .seconds(5)
            )
        )
    }

    // 12 秒: 書き出しの間隔 (CaptureVideoRecorder の movieFragmentInterval) に、画面 1 枚の間隔 (2 秒) を足した長さ
    let requiredSeconds = lastSecondsFromStart - 12
    var playableSeconds = 0.0
    // 書き出しは別のスレッドで後から行われるため、最大 10 秒 (0.5 秒 × 20 回) 待つ
    for _ in 0..<20 where playableSeconds < requiredSeconds {
        try await Task.sleep(for: .milliseconds(500))
        let copiedFileURL = directoryURL.appending(path: "\(UUID().uuidString).mov")
        try FileManager.default.copyItem(at: fileURL, to: copiedFileURL)
        let asset = AVURLAsset(url: copiedFileURL)
        guard let duration = try? await asset.load(.duration), (try? await videoFrameImage(asset: asset, seconds: requiredSeconds, maximumSize: .zero)) != nil else {
            continue
        }
        playableSeconds = duration.seconds
    }

    #expect(recorder.stopReason == nil)
    #expect(playableSeconds >= requiredSeconds)
}

/// 書いた動画のファイルが大きさの上限に達したら、それ以降の画面を書かずに大きさの上限で止まったと知らせること。
/// 閉じた後も、止まった理由は上限のまま残ること
@Test(.timeLimit(.minutes(1))) func captureVideoRecorderStopsAtMaxFileSize() async throws {
    let fileURL = captureRecordingFileURL(captureRecordingID: UUID(), directoryURL: try makeReadingHistoryDirectoryURL())
    // 1 バイト: ファイルに何かが書かれた後の最初の画面で上限に達する
    let recorder = CaptureVideoRecorder(fileURL: fileURL, maxFileSize: 1)

    // 40 秒分: 動画は 10 秒ごとにファイルへ書き出される (CaptureVideoRecorder の movieFragmentInterval) ため、書き出しを何回かはさむ
    for index in 0..<20 {
        // AVAssetWriter は画面の符号化とファイルへの書き出しを別のスレッドで後から行い、その間に渡した画面は受け取らないため、
        // 受け取られるまで同じ画面を渡し直す (受け取られなかった画面を飛ばすと、残りの画面がすべて受け取られずに終わることがある)。
        // 5 秒: 1 枚の符号化を待つ上限。テストの上限 (1 分) の中に収まる長さとして置いた
        _ = await recorder.appendWaitingForWriter(
            image: try makeSolidImage(width: 1206, height: 2622, gray: CGFloat(index % 2)),
            secondsFromStart: Double(index) * 2,
            timeout: .seconds(5)
        )
        if recorder.stopReason != nil {
            break
        }
        // 次の画面を渡す前に、ファイルに書かれるか 0.5 秒たつまで待つ (上限に達するのは、ファイルに何かが書かれた後に受け取られた画面のため)
        try await waitUntilFileHasBytes(fileURL: fileURL, timeout: .milliseconds(500))
    }
    let stopReasonBeforeFinish = recorder.stopReason
    await recorder.finish(secondsFromStart: 20)

    #expect(stopReasonBeforeFinish == .reachedMaxFileSize)
    #expect(recorder.stopReason == .reachedMaxFileSize)
}

/// fileURL のファイルに 1 バイト以上が書かれるまで、最大 timeout だけ待つ。時間内に書かれなくてもエラーにしない
private func waitUntilFileHasBytes(fileURL: URL, timeout: Duration) async throws {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if ((try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int) ?? 0) > 0 {
            return
        }
        // 50 ミリ秒: 待つ上限 (0.5 秒) の中で 10 回見直すため
        try await Task.sleep(for: .milliseconds(50))
    }
}

/// 書いている途中でやめると、書いた所までのファイルが消え、その後に画面を渡してもファイルを作り直さないこと
@Test(.timeLimit(.minutes(1))) func captureVideoRecorderCancelRemovesFileAndStopsWriting() async throws {
    let fileURL = captureRecordingFileURL(captureRecordingID: UUID(), directoryURL: try makeReadingHistoryDirectoryURL())
    let recorder = CaptureVideoRecorder(fileURL: fileURL, maxFileSize: captureVideoMaxFileSize)
    recorder.append(image: try makeSolidImage(width: 1206, height: 2622, gray: 0.2), secondsFromStart: 0)
    #expect(FileManager.default.fileExists(atPath: fileURL.path))

    recorder.cancel()
    recorder.append(image: try makeSolidImage(width: 1206, height: 2622, gray: 0.4), secondsFromStart: 2)
    await recorder.finish(secondsFromStart: 4)

    #expect(recorder.stopReason == .cancelled)
    #expect(!FileManager.default.fileExists(atPath: fileURL.path))
}

/// 待っても書けなかった画面 (後の秒数の画面が先に書かれた 1 秒の画面) の時刻には、動画の中の秒数を返さないこと
/// (その秒数の動画には、前に書いた 0 秒の別の画面が映るため)。書けた画面の時刻と、最後に書いた画面と同じ秒数で書き直そうとした時刻には、秒数を返すこと
@Test(.timeLimit(.minutes(1))) func captureVideoRecordingPositionHasNoSecondsForScreenNotWritten() async throws {
    let captureRecording = CaptureRecording(id: UUID(), startedAt: testReadAt)
    let recorder = CaptureVideoRecorder(
        fileURL: captureRecordingFileURL(captureRecordingID: captureRecording.id, directoryURL: try makeReadingHistoryDirectoryURL()),
        maxFileSize: captureVideoMaxFileSize
    )
    let image = try makeSolidImage(width: 1206, height: 2622, gray: 0.2)
    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 0, timeout: .seconds(5)))
    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 2, timeout: .seconds(5)))
    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 1, timeout: .milliseconds(100)) == false)
    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 2, timeout: .milliseconds(100)) == false)

    #expect(
        [0.0, 1.0, 2.0].map {
            captureVideoRecordingPosition(captureRecording: captureRecording, recorder: recorder, shownAt: testReadAt.addingTimeInterval($0)).secondsFromStart
        } == [0, nil, 2]
    )
}

/// 待っても書けなかった画面 (待つ時間が 0 の 1 秒の画面) を、後から同じ秒数で書けた時は、その時刻に動画の中の秒数を返すこと
/// (待つ時間を過ぎた画面は、取り込みの controller が、翻訳を頼まれた時・次の映像が届いた時・取り込みが終わる時に書き直すため)
@Test(.timeLimit(.minutes(1))) func captureVideoRecordingPositionHasSecondsForScreenWrittenAfterWaitingFailed() async throws {
    let captureRecording = CaptureRecording(id: UUID(), startedAt: testReadAt)
    let recorder = CaptureVideoRecorder(
        fileURL: captureRecordingFileURL(captureRecordingID: captureRecording.id, directoryURL: try makeReadingHistoryDirectoryURL()),
        maxFileSize: captureVideoMaxFileSize
    )
    let image = try makeSolidImage(width: 1206, height: 2622, gray: 0.2)
    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 0, timeout: .seconds(5)))
    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 1, timeout: .zero) == false)
    #expect(
        captureVideoRecordingPosition(captureRecording: captureRecording, recorder: recorder, shownAt: testReadAt.addingTimeInterval(1)).secondsFromStart == nil
    )

    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 1, timeout: .seconds(5)))
    #expect(
        captureVideoRecordingPosition(captureRecording: captureRecording, recorder: recorder, shownAt: testReadAt.addingTimeInterval(1)).secondsFromStart == 1
    )
}

/// 受け取られるまで書き直す書き方: 書けた画面には true を返すこと。前と同じ秒数の画面と、やめた後の画面には false を返すこと
@Test(.timeLimit(.minutes(1))) func captureVideoRecorderAppendWaitingForWriterReportsWhetherWritten() async throws {
    let recorder = CaptureVideoRecorder(
        fileURL: captureRecordingFileURL(captureRecordingID: UUID(), directoryURL: try makeReadingHistoryDirectoryURL()),
        maxFileSize: captureVideoMaxFileSize
    )
    let image = try makeSolidImage(width: 1206, height: 2622, gray: 0.2)

    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 0, timeout: .seconds(5)))
    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 2, timeout: .seconds(5)))
    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 2, timeout: .milliseconds(100)) == false)
    recorder.cancel()
    #expect(await recorder.appendWaitingForWriter(image: image, secondsFromStart: 4, timeout: .seconds(5)) == false)
}

/// 入力したメモは前後の空白と改行を除いて残し、何も残らない時はメモを外すこと。間の空白と改行は残すこと
@Test func savedTextTrimsWhitespaceAndRemovesEmptyText() {
    #expect(savedText(enteredText: "  金曜までに返事する \n") == "金曜までに返事する")
    #expect(savedText(enteredText: "1 行目\n2 行目") == "1 行目\n2 行目")
    #expect(savedText(enteredText: " \n\t") == nil)
    #expect(savedText(enteredText: "") == nil)
}

/// 履歴を変える操作は、場所があり操作がエラーを投げない時だけできたと返すこと。場所が無い時は操作を呼ばないこと
@Test func changeReadingHistoryReportsWhetherOperationSucceeded() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    var operatedDirectoryURLs: [URL] = []

    #expect(changeReadingHistory(directoryURL: directoryURL) { operatedDirectoryURLs.append($0) })
    #expect(!changeReadingHistory(directoryURL: directoryURL) { _ in throw CocoaError(.fileWriteUnknown) })
    #expect(!changeReadingHistory(directoryURL: nil) { operatedDirectoryURLs.append($0) })
    #expect(operatedDirectoryURLs == [directoryURL])
}

/// 最初の画面の秒数が負の時 (端末の時計が取り込みを始めた時刻より戻った時) は書かず、ファイルを作らないこと
@Test func captureVideoRecorderDoesNotWriteNegativeSecondsFirstImage() async throws {
    let fileURL = captureRecordingFileURL(captureRecordingID: UUID(), directoryURL: try makeReadingHistoryDirectoryURL())
    let recorder = CaptureVideoRecorder(fileURL: fileURL, maxFileSize: captureVideoMaxFileSize)

    recorder.append(image: try makeSolidImage(width: 1206, height: 2622, gray: 0.2), secondsFromStart: -1)
    await recorder.finish(secondsFromStart: 10)

    #expect(!FileManager.default.fileExists(atPath: fileURL.path))
}

/// 一度も画面を書かずに閉じた時は、動画のファイルを作らないこと
@Test func captureVideoRecorderWithoutImagesDoesNotCreateFile() async throws {
    let fileURL = captureRecordingFileURL(captureRecordingID: UUID(), directoryURL: try makeReadingHistoryDirectoryURL())
    await CaptureVideoRecorder(fileURL: fileURL, maxFileSize: captureVideoMaxFileSize).finish(secondsFromStart: 10)

    #expect(!FileManager.default.fileExists(atPath: fileURL.path))
}

/// チャットの返信の指示を書き換えると、そのチャットの指示だけが変わり、nil を渡すと外れること。古い保存データ (指示のキーが無い) は nil として読めること
@Test func changeChatReplyGuidanceChangesOnlyThatChat() throws {
    let directoryURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    let chatID = UUID()
    let otherChatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: .coworker, directoryURL: directoryURL)
    _ = try addChat(id: otherChatID, title: "Jonas", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    #expect(loadChats(directoryURL: directoryURL).map(\.replyGuidance) == [nil, nil])

    try changeChatReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", changedAt: Date(timeIntervalSinceReferenceDate: 500), directoryURL: directoryURL)
    #expect(loadChats(directoryURL: directoryURL).first { $0.id == chatID }?.replyGuidance == "Keep it short")
    #expect(loadChats(directoryURL: directoryURL).first { $0.id == chatID }?.chatPartnerRelationship == .coworker)
    #expect(loadChats(directoryURL: directoryURL).first { $0.id == otherChatID }?.replyGuidance == nil)

    try changeChatReplyGuidance(chatID: chatID, replyGuidance: nil, changedAt: Date(timeIntervalSinceReferenceDate: 500), directoryURL: directoryURL)
    #expect(loadChats(directoryURL: directoryURL).first { $0.id == chatID }?.replyGuidance == nil)

    #expect(
        try JSONDecoder().decode(Chat.self, from: Data(#"{"id":"\#(chatID.uuidString)","title":"Mika"}"#.utf8)).replyGuidance == nil)
}
