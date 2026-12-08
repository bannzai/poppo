import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 読み取った時点と取り込みの動画を残す期間 (秒)。
/// 14 日: 読み取った内容を本体アプリの中に残す期間として owner が決めた値 (documents/DIRECTION.md「決めたこと」の 2026-11-19 の bannzai の行。
/// 取り込みの動画も同じ期間にすると 2026-12-07 に決めた。 https://github.com/bannzai/poppo/issues/10#issuecomment-7494679175 )
nonisolated let readingHistoryRetentionInterval: TimeInterval = 14 * 24 * 60 * 60

/// 読み取った時点・チャット・セクション・取り込みの動画の記録と、画面の画像・動画のファイルを置くディレクトリの場所を返す。
/// 本体アプリの Application Support の中で、キーボードと共有する場所 (App Group) には置かない。
/// ディレクトリを作り、端末のバックアップから外す。足す前に読み取りの記録を置いていたファイル (Application Support の screenshot-reading-choices.json) があれば、
/// 読み取った時点の記録としてディレクトリへ移す。場所を作れない時と、バックアップから外せない時は nil を返す (残さない)
func readingHistoryDirectoryURL() -> URL? {
    guard
        let applicationSupportURL = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ),
        let directoryURL = try? prepareReadingHistoryDirectory(
            directoryURL: applicationSupportURL.appendingPathComponent("reading-history", isDirectory: true)
        )
    else {
        return nil
    }
    // 移せない時は、前の記録が新しい場所に無いだけで (前の記録は発言を持たず、一覧と会話の画面に出ない)、新しい読み取りは残せるため、場所は返す
    try? migrateLegacyScreenshotReadingChoicesFile(
        legacyFileURL: applicationSupportURL.appendingPathComponent("screenshot-reading-choices.json"),
        directoryURL: directoryURL
    )
    return directoryURL
}

/// directoryURL のディレクトリと、画面の画像・動画を置く下のディレクトリを作り (既にあれば何もしない)、directoryURL を端末のバックアップから外して返す。
/// 作れない時と、バックアップから外せない時はエラーを投げる
nonisolated func prepareReadingHistoryDirectory(directoryURL: URL) throws -> URL {
    for url in [directoryURL, screenImagesDirectoryURL(directoryURL: directoryURL), captureRecordingsDirectoryURL(directoryURL: directoryURL)] {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    // バックアップから外す: 記録には画面の画像と相手の発言が入り、端末の外へ出さないと決めているため。Application Support はそのままではバックアップされる
    // (「the contents of the Library directory (with the exception of the Caches subdirectory) are backed up by iTunes and iCloud」
    // https://developer.apple.com/library/archive/documentation/FileManagement/Conceptual/FileSystemProgrammingGuide/FileSystemOverview/FileSystemOverview.html )。
    // ディレクトリに付けると中身もまとめて外れる (「you can exclude the entire directory ... by setting the isExcludedFromBackup key on the directory」
    // https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup )。ファイルにも書くたびに付ける (saveReadingHistoryFile)
    try (directoryURL as NSURL).setResourceValue(true, forKey: .isExcludedFromBackupKey)
    return directoryURL
}

/// 足す前に読み取りの記録 (ScreenshotReadingChoice) を置いていたファイル (legacyFileURL) を、directoryURL の読み取った時点の記録のファイルへ移す。
/// 記録の中身は書き換えない (足した項目は、読む時に空として読む。ReadingMoment の init(from:))。
/// legacyFileURL が無い時と、読み取った時点の記録のファイルが既にある時は何もしない。移せない時はエラーを投げる
nonisolated func migrateLegacyScreenshotReadingChoicesFile(legacyFileURL: URL, directoryURL: URL) throws {
    let readingMomentsURL = readingMomentsFileURL(directoryURL: directoryURL)
    guard FileManager.default.fileExists(atPath: legacyFileURL.path), !FileManager.default.fileExists(atPath: readingMomentsURL.path) else {
        return
    }
    try FileManager.default.moveItem(at: legacyFileURL, to: readingMomentsURL)
    try (readingMomentsURL as NSURL).setResourceValue(true, forKey: .isExcludedFromBackupKey)
}

/// 読み取った時点の記録のファイルの場所
nonisolated func readingMomentsFileURL(directoryURL: URL) -> URL {
    directoryURL.appendingPathComponent("reading-moments.json")
}

/// チャットの記録のファイルの場所
nonisolated func chatsFileURL(directoryURL: URL) -> URL {
    directoryURL.appendingPathComponent("chats.json")
}

/// セクションの記録のファイルの場所
nonisolated func chatSectionsFileURL(directoryURL: URL) -> URL {
    directoryURL.appendingPathComponent("chat-sections.json")
}

/// 取り込みの動画の記録のファイルの場所
nonisolated func captureRecordingsFileURL(directoryURL: URL) -> URL {
    directoryURL.appendingPathComponent("capture-recordings.json")
}

/// 画面の画像のファイルを置くディレクトリの場所
nonisolated func screenImagesDirectoryURL(directoryURL: URL) -> URL {
    directoryURL.appendingPathComponent("screen-images", isDirectory: true)
}

/// 取り込みの動画のファイルを置くディレクトリの場所
nonisolated func captureRecordingsDirectoryURL(directoryURL: URL) -> URL {
    directoryURL.appendingPathComponent("capture-recordings", isDirectory: true)
}

/// 読み取った時点 (readingMomentID) の画面の画像のファイルの場所 (ScreenImage.appContainerFile の時に置く)
nonisolated func screenImageFileURL(readingMomentID: UUID, directoryURL: URL) -> URL {
    screenImagesDirectoryURL(directoryURL: directoryURL).appendingPathComponent("\(readingMomentID.uuidString).jpg")
}

/// 取り込みの動画 (captureRecordingID) のファイルの場所
nonisolated func captureRecordingFileURL(captureRecordingID: UUID, directoryURL: URL) -> URL {
    captureRecordingsDirectoryURL(directoryURL: directoryURL).appendingPathComponent("\(captureRecordingID.uuidString).mov")
}

/// date (読んだ時刻・取り込みを始めた時刻) の記録を、now の時点でまだ残すか。
/// 残す期間 (readingHistoryRetentionInterval) を過ぎた記録と、時刻が now より後の記録 (端末の時計を戻した時。いつ期間を過ぎるかを決められず、残り続けるため) は残さない
nonisolated func isRetainedInReadingHistory(date: Date, now: Date) -> Bool {
    (0..<readingHistoryRetentionInterval).contains(now.timeIntervalSince(date))
}

/// fileURL の JSON を Value として読んで返す。ファイルが無い時と、読めない中身の時は nil
nonisolated func loadReadingHistoryFile<Value: Decodable>(type: Value.Type, fileURL: URL) -> Value? {
    (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(type, from: $0) }
}

/// value を JSON にして fileURL に保存し、そのファイルを端末のバックアップから外す。前の中身は上書きされる。
/// 書き込めない時はエラーを投げる。バックアップから外せない時は、書いたファイルを消してからエラーを投げる
nonisolated func saveReadingHistoryFile<Value: Encodable>(value: Value, fileURL: URL) throws {
    try saveReadingHistoryData(data: JSONEncoder().encode(value), fileURL: fileURL)
}

/// directoryURL の読み取った時点のうち、残す期間の中のもの (isRetainedInReadingHistory) を新しい順に返す。
/// 保存していない時と、記録として読めない中身の時は空を返す
nonisolated func loadReadingMoments(directoryURL: URL, now: Date) -> [ReadingMoment] {
    // 空: 読めない中身は次に時点を足した時に上書きされる。前の時点を見返せないだけで、新しい読み取りは続けられるため
    (loadReadingHistoryFile(type: [ReadingMoment].self, fileURL: readingMomentsFileURL(directoryURL: directoryURL)) ?? [])
        .filter { isRetainedInReadingHistory(date: $0.readAt, now: now) }
        .sorted { $0.readAt > $1.readAt }
}

/// directoryURL のチャットを、足した順に返す。保存していない時と、読めない中身の時は空
nonisolated func loadChats(directoryURL: URL) -> [Chat] {
    // 空: チャットが読めない時は、時点を名前で分けずに一覧へ出す (読めない中身は次にチャットを足した時に上書きされる)
    loadReadingHistoryFile(type: [Chat].self, fileURL: chatsFileURL(directoryURL: directoryURL)) ?? []
}

/// directoryURL のセクションを、作った順に返す。保存していない時と、読めない中身の時は空
nonisolated func loadChatSections(directoryURL: URL) -> [ChatSection] {
    // 空: セクションが読めない時は、チャットをセクションに分けずに一覧の先頭に並べる
    loadReadingHistoryFile(type: [ChatSection].self, fileURL: chatSectionsFileURL(directoryURL: directoryURL)) ?? []
}

/// directoryURL の取り込みの動画の記録のうち、残す期間の中のもの (isRetainedInReadingHistory) を新しい順に返す。
/// 保存していない時と、読めない中身の時は空
nonisolated func loadCaptureRecordings(directoryURL: URL, now: Date) -> [CaptureRecording] {
    // 空: 記録が読めない時は「この時点の動画を見る」を出さないだけで、時点は見返せるため
    (loadReadingHistoryFile(type: [CaptureRecording].self, fileURL: captureRecordingsFileURL(directoryURL: directoryURL)) ?? [])
        .filter { isRetainedInReadingHistory(date: $0.startedAt, now: now) }
        .sorted { $0.startedAt > $1.startedAt }
}

/// readingMoment を directoryURL の読み取った時点に保存して返す。同じ id の時点があれば置き換え、無ければ足す。
/// readingMoment の chatID が nil で、画面から読んだチャットの名前がある時は、その名前のチャットを決めて (無ければ足して) chatID に入れる
/// (chatIDAddingChatIfNeeded)。screenImageFileImage があれば、その時点の画面の画像のファイルとして書く (前の画像は上書きされる)。
/// 保存する時に、残す期間を過ぎた時点を記録から除く。保存できなかった時はエラーを投げる
nonisolated func upsertReadingMoment(
    readingMoment: ReadingMoment,
    screenImageFileImage: CGImage?,
    now: Date,
    directoryURL: URL
) throws -> ReadingMoment {
    if let screenImageFileImage {
        try writeScreenImageFile(
            image: screenImageFileImage,
            fileURL: screenImageFileURL(readingMomentID: readingMoment.id, directoryURL: directoryURL)
        )
    }
    var savedReadingMoment = readingMoment
    if savedReadingMoment.chatID == nil {
        let chats = loadChats(directoryURL: directoryURL)
        let chatAssignment = chatIDAddingChatIfNeeded(
            chatTitleReadFromScreen: readingMoment.chatTitleReadFromScreen,
            chats: chats,
            newChatID: UUID()
        )
        if chatAssignment.chats != chats {
            try saveReadingHistoryFile(value: chatAssignment.chats, fileURL: chatsFileURL(directoryURL: directoryURL))
        }
        savedReadingMoment.chatID = chatAssignment.chatID
    }
    try saveReadingHistoryFile(
        value: [savedReadingMoment] + loadReadingMoments(directoryURL: directoryURL, now: now).filter { $0.id != readingMoment.id },
        fileURL: readingMomentsFileURL(directoryURL: directoryURL)
    )
    return savedReadingMoment
}

/// directoryURL の読み取った時点のうち id の時点を、update が返す時点に書き換えて保存する。id は書き換えない。
/// その時点が無い時 (残す期間を過ぎて消えた・全部消した) は何もしない。保存できなかった時はエラーを投げる
nonisolated func updateReadingMoment(
    id: UUID,
    now: Date,
    directoryURL: URL,
    update: (ReadingMoment) -> ReadingMoment
) throws {
    let readingMoments = loadReadingMoments(directoryURL: directoryURL, now: now)
    guard readingMoments.contains(where: { $0.id == id }) else {
        return
    }
    try saveReadingHistoryFile(
        value: readingMoments.map { $0.id == id ? update($0) : $0 },
        fileURL: readingMomentsFileURL(directoryURL: directoryURL)
    )
}

/// readingMoment の発言と返信案を messages・replySuggestions に、訳文を作った言語を targetLanguageIdentifier に、画面の画像を screenImage に、
/// 動画の中の位置を recordingPosition に、読んだ時刻を readAt に、画面から読んだ名前を chatTitleReadFromScreen・speakerNames に置き換えた時点を返す。
/// id・チャット・メモは readingMoment のまま (利用者が付けたメモを、同じ時点を新しい画面で置き換えた時に消さないため)
nonisolated func readingMomentReplacingReading(
    readingMoment: ReadingMoment,
    readAt: Date,
    chatTitleReadFromScreen: String?,
    speakerNames: [String],
    targetLanguageIdentifier: String?,
    messages: [TranslatedMessage],
    replySuggestions: [ReplySuggestion],
    screenImage: ScreenImage?,
    recordingPosition: RecordingPosition?
) -> ReadingMoment {
    ReadingMoment(
        id: readingMoment.id,
        readAt: readAt,
        chatTitleReadFromScreen: chatTitleReadFromScreen,
        speakerNames: speakerNames,
        targetLanguageIdentifier: targetLanguageIdentifier,
        messages: messages,
        replySuggestions: replySuggestions,
        screenImage: screenImage,
        recordingPosition: recordingPosition,
        chatID: readingMoment.chatID,
        memo: readingMoment.memo
    )
}

/// image を JPEG にして fileURL に書き、端末のバックアップから外す。前のファイルは上書きされる。書けない時はエラーを投げる
nonisolated func writeScreenImageFile(image: CGImage, fileURL: URL) throws {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    // 0.7: 画面の文字を見返せる画質のまま、1 枚の大きさを抑えるため (1.0 が最も高い画質で、下げるほど小さくなる)。
    // 見本の画面で測った 1 枚の大きさは ReadingHistoryStoreTests の screenImageFileSize が CI のログに出す
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try saveReadingHistoryData(data: data as Data, fileURL: fileURL)
}

/// data を fileURL に書き、端末のバックアップから外す。書けない時と外せない時はエラーを投げる (外せない時は書いたファイルを消す)
nonisolated func saveReadingHistoryData(data: Data, fileURL: URL) throws {
    // atomic: 書いている途中で本体アプリが終了しても、前の記録を壊さないため
    try data.write(to: fileURL, options: .atomic)
    do {
        // atomic の書き込みはファイルを置き換えるため、書くたびに付け直す
        try (fileURL as NSURL).setResourceValue(true, forKey: .isExcludedFromBackupKey)
    } catch {
        // 消す: バックアップに入りうるファイルを残さないため
        try? FileManager.default.removeItem(at: fileURL)
        throw error
    }
}

/// 取り込みの動画の記録 (captureRecording) を directoryURL に足す。足す時に、残す期間を過ぎた記録を除く。保存できなかった時はエラーを投げる
nonisolated func addCaptureRecording(captureRecording: CaptureRecording, now: Date, directoryURL: URL) throws {
    try saveReadingHistoryFile(
        value: [captureRecording] + loadCaptureRecordings(directoryURL: directoryURL, now: now).filter { $0.id != captureRecording.id },
        fileURL: captureRecordingsFileURL(directoryURL: directoryURL)
    )
}

/// directoryURL から、残す期間を過ぎた読み取った時点と取り込みの動画の記録を除き、どの時点にも使われなくなったチャット、
/// 残す時点の無い画面の画像のファイル、残す記録の無い動画のファイルを消す。
/// チャットを消すのは、チャットの名前が画面から読んだ相手の名前で、時点と同じ期間だけ残すため (利用者が付けた名前とセクションもその時に無くなる)。
/// セクションは利用者が付けた名前だけで、画面から読んだものを含まないため消さない。
/// ファイルは記録に無いものをまとめて消す (記録を書いた後・ファイルを消す前に本体アプリが終了して残ったファイルも消すため)。
/// 消せなかった時はエラーを投げる (消せたものは消えたまま)
nonisolated func removeExpiredReadingHistory(now: Date, directoryURL: URL) throws {
    let readingMoments = loadReadingMoments(directoryURL: directoryURL, now: now)
    let captureRecordings = loadCaptureRecordings(directoryURL: directoryURL, now: now)
    try saveReadingHistoryFile(value: readingMoments, fileURL: readingMomentsFileURL(directoryURL: directoryURL))
    try saveReadingHistoryFile(value: captureRecordings, fileURL: captureRecordingsFileURL(directoryURL: directoryURL))
    try saveReadingHistoryFile(
        value: loadChats(directoryURL: directoryURL).filter { chat in readingMoments.contains { $0.chatID == chat.id } },
        fileURL: chatsFileURL(directoryURL: directoryURL)
    )
    try removeFiles(
        directoryURL: screenImagesDirectoryURL(directoryURL: directoryURL),
        keeping: Set(readingMoments.map { screenImageFileURL(readingMomentID: $0.id, directoryURL: directoryURL).lastPathComponent })
    )
    try removeFiles(
        directoryURL: captureRecordingsDirectoryURL(directoryURL: directoryURL),
        keeping: Set(captureRecordings.map { captureRecordingFileURL(captureRecordingID: $0.id, directoryURL: directoryURL).lastPathComponent })
    )
}

/// directoryURL の中のファイルのうち、名前が keeping に無いものを消す。ディレクトリが無い時は何もしない。消せなかった時はエラーを投げる
private nonisolated func removeFiles(directoryURL: URL, keeping fileNames: Set<String>) throws {
    guard FileManager.default.fileExists(atPath: directoryURL.path) else {
        return
    }
    for fileURL in try FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)
    where !fileNames.contains(fileURL.lastPathComponent) {
        try FileManager.default.removeItem(at: fileURL)
    }
}

/// directoryURL の 4 つの記録 (読み取った時点・チャット・セクション・取り込みの動画) と、画面の画像・動画のファイルをすべて消す (利用者の「全部消す」)。
/// ディレクトリそのものは、空にして残す (次の読み取りをそのまま残せるように)。消せなかった時はエラーを投げる
nonisolated func deleteAllReadingHistory(directoryURL: URL) throws {
    for fileURL in try FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil) {
        try FileManager.default.removeItem(at: fileURL)
    }
    _ = try prepareReadingHistoryDirectory(directoryURL: directoryURL)
}

/// directoryURL の履歴に operation を行い、できたかを返す。directoryURL が nil (履歴の場所を作れない) の時と、operation がエラーを投げた時は false。
/// 一覧と会話の画面が、操作の後に失敗の表示を出すかを決めるのに使う
func changeReadingHistory(directoryURL: URL?, operation: (URL) throws -> Void) -> Bool {
    guard let directoryURL else {
        return false
    }
    do {
        try operation(directoryURL)
        return true
    } catch {
        return false
    }
}

/// directoryURL のチャット (chatID) の、一覧と会話の画面に出す名前を title に書き換える。前後の空白を除いて空になる時と、チャットが無い時は何もしない。
/// 保存できなかった時はエラーを投げる
nonisolated func renameChat(chatID: UUID, title: String, directoryURL: URL) throws {
    let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let chats = loadChats(directoryURL: directoryURL)
    guard !trimmedTitle.isEmpty, chats.contains(where: { $0.id == chatID }) else {
        return
    }
    try saveReadingHistoryFile(
        value: chats.map { chat in
            guard chat.id == chatID else {
                return chat
            }
            var renamedChat = chat
            renamedChat.title = trimmedTitle
            return renamedChat
        },
        fileURL: chatsFileURL(directoryURL: directoryURL)
    )
}

/// directoryURL のチャット (chatID) を、セクション (sectionID。nil はセクションに置かない) へ移す。チャットが無い時は何もしない。
/// 保存できなかった時はエラーを投げる
nonisolated func moveChat(chatID: UUID, sectionID: UUID?, directoryURL: URL) throws {
    let chats = loadChats(directoryURL: directoryURL)
    guard chats.contains(where: { $0.id == chatID }) else {
        return
    }
    try saveReadingHistoryFile(
        value: chats.map { chat in
            guard chat.id == chatID else {
                return chat
            }
            var movedChat = chat
            movedChat.sectionID = sectionID
            return movedChat
        },
        fileURL: chatsFileURL(directoryURL: directoryURL)
    )
}

/// directoryURL のチャット (chatID) の、発言を訳す先の言語を targetLanguageIdentifier (Locale.Language の maximalIdentifier) にする。
/// 相手との関係は変えない。チャットが無い時は何もしない。保存できなかった時はエラーを投げる
nonisolated func changeChatTargetLanguage(chatID: UUID, targetLanguageIdentifier: String, directoryURL: URL) throws {
    let chats = loadChats(directoryURL: directoryURL)
    guard chats.contains(where: { $0.id == chatID }) else {
        return
    }
    try saveReadingHistoryFile(
        value: chats.map { chat in
            guard chat.id == chatID else {
                return chat
            }
            var changedChat = chat
            changedChat.targetLanguageIdentifier = targetLanguageIdentifier
            return changedChat
        },
        fileURL: chatsFileURL(directoryURL: directoryURL)
    )
}

/// directoryURL のチャット (chatID) の相手との関係を chatPartnerRelationship (nil は未選択) にする。訳す先の言語は変えない。
/// チャットが無い時は何もしない。保存できなかった時はエラーを投げる
nonisolated func changeChatPartnerRelationship(chatID: UUID, chatPartnerRelationship: ChatPartnerRelationship?, directoryURL: URL) throws {
    let chats = loadChats(directoryURL: directoryURL)
    guard chats.contains(where: { $0.id == chatID }) else {
        return
    }
    try saveReadingHistoryFile(
        value: chats.map { chat in
            guard chat.id == chatID else {
                return chat
            }
            var changedChat = chat
            changedChat.chatPartnerRelationship = chatPartnerRelationship
            return changedChat
        },
        fileURL: chatsFileURL(directoryURL: directoryURL)
    )
}

/// directoryURL に、名前が name のセクションを id で作って末尾に足す。前後の空白を除いて空になる名前の時は作らずに nil を返す。
/// 保存できなかった時はエラーを投げる
nonisolated func addChatSection(id: UUID, name: String, directoryURL: URL) throws -> ChatSection? {
    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedName.isEmpty else {
        return nil
    }
    let chatSection = ChatSection(id: id, name: trimmedName)
    try saveReadingHistoryFile(
        value: loadChatSections(directoryURL: directoryURL) + [chatSection],
        fileURL: chatSectionsFileURL(directoryURL: directoryURL)
    )
    return chatSection
}

/// directoryURL のセクション (sectionID) を消し、そこに置いていたチャットをセクションに置かない (一覧の先頭) に戻す。
/// 保存できなかった時はエラーを投げる
nonisolated func deleteChatSection(sectionID: UUID, directoryURL: URL) throws {
    try saveReadingHistoryFile(
        value: loadChats(directoryURL: directoryURL).map { chat in
            guard chat.sectionID == sectionID else {
                return chat
            }
            var movedChat = chat
            movedChat.sectionID = nil
            return movedChat
        },
        fileURL: chatsFileURL(directoryURL: directoryURL)
    )
    try saveReadingHistoryFile(
        value: loadChatSections(directoryURL: directoryURL).filter { $0.id != sectionID },
        fileURL: chatSectionsFileURL(directoryURL: directoryURL)
    )
}
