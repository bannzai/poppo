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
/// 読み取った時点の記録としてディレクトリへ移す (読み取った時点の記録が既にある時は、その記録に足してから消す。migrateLegacyScreenshotReadingChoicesFile)。場所を作れない時と、バックアップから外せない時は nil を返す (残さない)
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
    // ディレクトリに付けた値は、中のファイルをまとめて外してよいことを示す (「To indicate the system can exclude a group of related files from iCloud Backup,
    // move those files into a directory and update the directory's isExcludedFromBackup resource value.」)。システムへの目安で、バックアップに入らない保証ではない
    // (「it's not a mechanism to guarantee those items never appear in a backup or on a restored device」)。保存で値が戻ることがあるため、ファイルにも書くたびに付ける
    // (「make sure you set an excluded file's resource values each time you save it」。saveReadingHistoryData)。
    // 3 つの引用の出典: https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup
    // 実機のバックアップと復元で、記録が入らないかは未確認 (テストは値が付くことだけを確かめる)
    try (directoryURL as NSURL).setResourceValue(true, forKey: .isExcludedFromBackupKey)
    return directoryURL
}

/// 足す前に読み取りの記録 (ScreenshotReadingChoice) を置いていたファイル (legacyFileURL) を、directoryURL の読み取った時点の記録のファイルへ移す。
/// 記録の中身は書き換えない (足した項目は、読む時に空として読む。ReadingMoment の init(from:))。
/// 読み取った時点の記録のファイルが既にある時は、前の記録のうち同じ id の時点が無いものを今の記録に足してから legacyFileURL を消す
/// (今の記録を上書きせず、前の記録も消さずに、残す期間と「全部消す」の外に前の記録のファイルを残さないため)。
/// legacyFileURL が無い時は何もしない。移せない時・読めない時・足せない時はエラーを投げる (legacyFileURL は残る)
nonisolated func migrateLegacyScreenshotReadingChoicesFile(legacyFileURL: URL, directoryURL: URL) throws {
    let readingMomentsURL = readingMomentsFileURL(directoryURL: directoryURL)
    guard FileManager.default.fileExists(atPath: legacyFileURL.path) else {
        return
    }
    guard !FileManager.default.fileExists(atPath: readingMomentsURL.path) else {
        guard
            let legacyReadingMoments = loadReadingHistoryFile(type: [ReadingMoment].self, fileURL: legacyFileURL),
            let readingMoments = loadReadingHistoryFile(type: [ReadingMoment].self, fileURL: readingMomentsURL)
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try saveReadingHistoryFile(
            value: readingMoments + legacyReadingMoments.filter { legacy in !readingMoments.contains { $0.id == legacy.id } },
            fileURL: readingMomentsURL
        )
        try FileManager.default.removeItem(at: legacyFileURL)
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
/// 書き込めない時と、バックアップから外せない時はエラーを投げる (前の中身はそのまま残る。saveReadingHistoryData)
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
/// 画像は時点の記録を保存できた後に置き換える (時点の記録を保存できなかった時に、前の発言と訳文のまま新しい画面を見せないため)。
/// 保存する時に、残す期間を過ぎた時点を記録から除く。保存できなかった時はエラーを投げる (時点の記録を保存できた後に画像を置き換えられなかった時は、
/// 記録は新しいまま画像だけが前のまま (足した時点は画像が無いまま) になる)
nonisolated func upsertReadingMoment(
    readingMoment: ReadingMoment,
    screenImageFileImage: CGImage?,
    now: Date,
    directoryURL: URL
) throws -> ReadingMoment {
    let screenImageFile = screenImageFileURL(readingMomentID: readingMoment.id, directoryURL: directoryURL)
    let stagedScreenImageFileURL = try screenImageFileImage.map {
        try stageReadingHistoryData(data: screenImageFileData(image: $0), fileURL: screenImageFile)
    }
    let savedReadingMoment: ReadingMoment
    do {
        savedReadingMoment = try saveReadingMomentRecord(readingMoment: readingMoment, now: now, directoryURL: directoryURL)
    } catch {
        // 消す: 置き換えなかった画像のファイルを残さないため (残っても、次に残す期間を過ぎた記録を消す時に、記録に無いファイルとして消える)
        try? stagedScreenImageFileURL.map { try FileManager.default.removeItem(at: $0) }
        throw error
    }
    try stagedScreenImageFileURL.map { try replaceReadingHistoryFile(stagedFileURL: $0, fileURL: screenImageFile) }
    return savedReadingMoment
}

/// readingMoment を directoryURL の読み取った時点の記録に保存して返す (画面の画像のファイルは書かない。upsertReadingMoment の記録の部分)。
/// chatID の決め方と、残す期間を過ぎた時点を除くことは upsertReadingMoment と同じ。保存できなかった時はエラーを投げる
private nonisolated func saveReadingMomentRecord(readingMoment: ReadingMoment, now: Date, directoryURL: URL) throws -> ReadingMoment {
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
/// どの取り込みで読んだかと動画の中の位置を recordingPosition に、読んだ時刻を readAt に、画面から読んだ名前を chatTitleReadFromScreen・speakerNames に置き換えた時点を返す。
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
    try saveReadingHistoryData(data: screenImageFileData(image: image), fileURL: fileURL)
}

/// image を、画面の画像のファイルに書く JPEG にして返す。JPEG にできない時はエラーを投げる
private nonisolated func screenImageFileData(image: CGImage) throws -> Data {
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
    return data as Data
}

/// data を fileURL に書き、端末のバックアップから外す。書けない時と外せない時はエラーを投げる (前の fileURL はそのまま残る)
nonisolated func saveReadingHistoryData(data: Data, fileURL: URL) throws {
    try replaceReadingHistoryFile(stagedFileURL: stageReadingHistoryData(data: data, fileURL: fileURL), fileURL: fileURL)
}

/// data を fileURL と同じディレクトリの一時ファイルに書いて端末のバックアップから外し、その一時ファイルの場所を返す (fileURL はまだ変えない)。
/// 書けない時と外せない時は、一時ファイルを消してエラーを投げる
nonisolated func stageReadingHistoryData(data: Data, fileURL: URL) throws -> URL {
    // 同じディレクトリ: 置き換え (rename(2)) は同じボリュームの中でしかできないため。名前の先頭の「.」と末尾の「.staging」で、記録のファイルと分ける
    let stagedFileURL = fileURL.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).staging")
    do {
        try data.write(to: stagedFileURL)
        try (stagedFileURL as NSURL).setResourceValue(true, forKey: .isExcludedFromBackupKey)
    } catch {
        // 消す: バックアップに入りうるファイルと、置き換えに使わないファイルを残さないため
        try? FileManager.default.removeItem(at: stagedFileURL)
        throw error
    }
    return stagedFileURL
}

/// stageReadingHistoryData で書いた一時ファイル (stagedFileURL) で fileURL を置き換える。置き換えられない時は、一時ファイルを消してエラーを投げる (前の fileURL はそのまま残る)
nonisolated func replaceReadingHistoryFile(stagedFileURL: URL, fileURL: URL) throws {
    // rename(2): 前のファイルを 1 回で置き換えるため、途中で本体アプリが終了しても前の記録か新しい記録のどちらかが残る
    // (macOS の man 2 rename: 「If new exists, it is first removed.」「must reside on the same file system」)。
    // バックアップから外す印は一時ファイルに付けたもので、名前を変えた後も残ることを ReadingHistoryStoreTests の
    // saveReadingHistoryDataKeepsBackupExclusionWhenReplacingFile で確かめている
    guard rename(stagedFileURL.path, fileURL.path) == 0 else {
        // 一時ファイルを消す前に errno を読む (消す処理が errno を書き換えるため)。
        // EIO: errno が POSIXErrorCode に無い値の時に、入出力の失敗として投げるため
        let renameError = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        try? FileManager.default.removeItem(at: stagedFileURL)
        throw renameError
    }
}

/// 取り込みの動画の記録 (captureRecording) を directoryURL に足す。足す時に、残す期間を過ぎた記録を除く。保存できなかった時はエラーを投げる
nonisolated func addCaptureRecording(captureRecording: CaptureRecording, now: Date, directoryURL: URL) throws {
    try saveReadingHistoryFile(
        value: [captureRecording] + loadCaptureRecordings(directoryURL: directoryURL, now: now).filter { $0.id != captureRecording.id },
        fileURL: captureRecordingsFileURL(directoryURL: directoryURL)
    )
}

/// directoryURL から、残す期間を過ぎた読み取った時点と取り込みの動画の記録を除き、画面から自動で作ったチャットのうちどの時点にも使われなくなったもの、
/// 残す時点の無い画面の画像のファイル、残す記録の無い動画のファイルを消す。
/// チャットを消すのは、チャットの名前が画面から読んだ相手の名前で、時点と同じ期間だけ残すため (利用者が付けた名前とセクションもその時に無くなる)。
/// 利用者が自分で足したチャット (titleReadFromScreen が nil) は、名前を利用者が付けたもので、時点が無くても消さない
/// (利用者が消す (deleteChatWithoutReadingMoments) か、「全部消す」まで残す)。
/// セクションは利用者が付けた名前だけで、画面から読んだものを含まないため消さない。
/// ファイルは記録に無いものをまとめて消す (記録を書いた後・ファイルを消す前に本体アプリが終了して残ったファイルも消すため)。
/// 消せなかった時はエラーを投げる (消せたものは消えたまま)
nonisolated func removeExpiredReadingHistory(now: Date, directoryURL: URL) throws {
    let readingMoments = loadReadingMoments(directoryURL: directoryURL, now: now)
    let captureRecordings = loadCaptureRecordings(directoryURL: directoryURL, now: now)
    try saveReadingHistoryFile(value: readingMoments, fileURL: readingMomentsFileURL(directoryURL: directoryURL))
    try saveReadingHistoryFile(value: captureRecordings, fileURL: captureRecordingsFileURL(directoryURL: directoryURL))
    try saveReadingHistoryFile(
        value: loadChats(directoryURL: directoryURL).filter { chat in
            chat.titleReadFromScreen == nil || readingMoments.contains { $0.chatID == chat.id }
        },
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

/// directoryURL に、利用者が自分で足すチャットを id で作って末尾に足して返す。title は名前、icon は選んだアイコン (選んでいない時は nil)、
/// targetLanguageIdentifier は発言を訳す先の言語 (Locale.Language の maximalIdentifier。選んでいない時は nil で、アプリ全体で選んでいる言語で訳す)、
/// chatPartnerRelationship は相手との関係 (nil は未選択)。セクションには置かない。同じ id のチャットが既にある時は、足さずにそのチャットを返す。
/// 前後の空白を除いて空になる名前の時は作らずに nil を返す。保存できなかった時はエラーを投げる
nonisolated func addChat(
    id: UUID,
    title: String,
    icon: ChatIcon?,
    targetLanguageIdentifier: String?,
    chatPartnerRelationship: ChatPartnerRelationship?,
    directoryURL: URL
) throws -> Chat? {
    let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedTitle.isEmpty else {
        return nil
    }
    let chats = loadChats(directoryURL: directoryURL)
    if let existingChat = chats.first(where: { $0.id == id }) {
        return existingChat
    }
    let chat = Chat(
        id: id,
        title: trimmedTitle,
        titleReadFromScreen: nil,
        sectionID: nil,
        targetLanguageIdentifier: targetLanguageIdentifier,
        chatPartnerRelationship: chatPartnerRelationship,
        icon: icon
    )
    try saveReadingHistoryFile(value: chats + [chat], fileURL: chatsFileURL(directoryURL: directoryURL))
    return chat
}

/// directoryURL のチャット (chatID) のアイコンを icon (nil は選んでいない。名前の頭文字を出す) にする。チャットが無い時は何もしない。
/// 保存できなかった時はエラーを投げる
nonisolated func changeChatIcon(chatID: UUID, icon: ChatIcon?, directoryURL: URL) throws {
    try changeChat(chatID: chatID, directoryURL: directoryURL) { $0.icon = icon }
}

/// directoryURL のチャット (chatID) を、読み取った時点が 1 つも無い時にだけ消す (利用者が自分で足したチャットを消す操作)。
/// 時点があるチャットは消さない (時点は残す期間を過ぎた時に消え、画面から自動で作ったチャットもその時に消える。removeExpiredReadingHistory)。
/// チャットが無い時は何もしない。保存できなかった時はエラーを投げる
nonisolated func deleteChatWithoutReadingMoments(chatID: UUID, now: Date, directoryURL: URL) throws {
    let chats = loadChats(directoryURL: directoryURL)
    guard chats.contains(where: { $0.id == chatID }),
        chatHasNoReadingMoments(chatID: chatID, readingMoments: loadReadingMoments(directoryURL: directoryURL, now: now))
    else {
        return
    }
    try saveReadingHistoryFile(value: chats.filter { $0.id != chatID }, fileURL: chatsFileURL(directoryURL: directoryURL))
}

/// 履歴 (readingHistoryDirectoryURL) のチャットの一覧を、キーボードの上の段に並べる一覧 (KeyboardChat) にして keyboardChatsFileURL に書く。
/// 並びは履歴のチャットの並びのまま。前の一覧は 1 回で置き換え (書いている途中のファイルをキーボードが読まない)、端末のバックアップから外す
/// (履歴のチャットの名前と同じ扱いにするため。saveReadingHistoryFile)。どちらかが nil の時 (履歴の場所を作れない・App Group を使えない) は何もしない。
/// 書けなかった時はエラーを投げる (キーボードには前の一覧が並んだままになる。一覧に無いチャットが選ばれた頼みは、
/// 選ばれていないものとして扱われる。selectedChatID(selectionState:chatIDs:))。
/// キーボードに渡すのは識別子・名前・アイコン・返信の指示 (訳す言語と相手との関係は、本体アプリが識別子から引くため渡さない)
nonisolated func saveKeyboardChats(readingHistoryDirectoryURL: URL?, keyboardChatsFileURL: URL?) throws {
    guard let readingHistoryDirectoryURL, let keyboardChatsFileURL else {
        return
    }
    try saveReadingHistoryFile(
        value: loadChats(directoryURL: readingHistoryDirectoryURL).map { KeyboardChat(id: $0.id, title: $0.title, icon: $0.icon, replyGuidance: $0.replyGuidance) },
        fileURL: keyboardChatsFileURL
    )
}

/// キーボードが書いた返信の指示の頼み (requestsDirectoryURL の KeyboardReplyGuidanceRequest) を、保存を押した時刻の古い順に履歴のチャットに保存し、
/// キーボードが読むチャットの一覧を書き直し (saveKeyboardChats)、最後に、扱った頼みのファイルを消す。指示は前後の空白と改行を除き、何も残らない時は外す (savedText)。
/// チャットの指示が、頼みの保存を押した時刻より後に書き換えられている時 (もう当てた頼み・後から本体アプリで書き直した) は、その頼みを保存せずに消す。
/// 頼みのチャットが履歴に無い時 (書いた後に消えた) も、保存せずに頼みを消す。扱っている間にキーボードが書いた頼みは別のファイルなので消さず、次に呼ばれた時に扱う。
/// どれかの場所が nil の時 (履歴の場所を作れない・App Group を使えない) は何もしない。頼みが無い時も何もしない。
/// 何度呼んでも、同じ頼みからは同じ結果になる。チャットの保存か一覧の書き直しに失敗した時はエラーを投げ、頼みはすべて残る
/// (次に呼ばれた時にもう一度扱う。その間に本体アプリで指示を書き直していれば、残った頼みは当てない)
nonisolated func applyKeyboardReplyGuidanceRequests(requestsDirectoryURL: URL?, readingHistoryDirectoryURL: URL?, keyboardChatsFileURL: URL?) throws {
    guard let requestsDirectoryURL, let readingHistoryDirectoryURL, let keyboardChatsFileURL else {
        return
    }
    let requests = loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL)
    guard !requests.isEmpty else {
        return
    }
    for request in requests
    where isKeyboardReplyGuidanceRequestNewer(
        request: request, chat: loadChats(directoryURL: readingHistoryDirectoryURL).first { $0.id == request.chatID })
    {
        try changeChatReplyGuidance(
            // ?? "": 指示を外す頼み (nil) は、空の文と同じく外す
            chatID: request.chatID, replyGuidance: savedText(enteredText: request.replyGuidance ?? ""), changedAt: request.requestedAt,
            directoryURL: readingHistoryDirectoryURL)
    }
    try saveKeyboardChats(readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    for request in requests {
        try FileManager.default.removeItem(at: keyboardReplyGuidanceRequestFileURL(directoryURL: requestsDirectoryURL, request: request))
    }
}

/// 本体アプリの欄に入力した返信の指示 (enteredReplyGuidance) を、directoryURL のチャット (chatID) に保存し、キーボードが読むチャットの一覧 (keyboardChatsFileURL) を書き直す。
/// 指示は前後の空白と改行を除き、何も残らない時は外す (savedText)。changedAt は保存した時刻。
/// 一覧をすぐ書き直すのは、本体アプリを前面にしたまま、本体アプリの入力欄で Poppo のキーボードを開いた時に、キーボードが古い指示から書き始めないようにするため。
/// 保存か書き直しに失敗した時はエラーを投げる
nonisolated func saveReplyGuidanceEnteredInApp(chatID: UUID, enteredReplyGuidance: String, changedAt: Date, directoryURL: URL, keyboardChatsFileURL: URL?) throws {
    try changeChatReplyGuidance(chatID: chatID, replyGuidance: savedText(enteredText: enteredReplyGuidance), changedAt: changedAt, directoryURL: directoryURL)
    try saveKeyboardChats(readingHistoryDirectoryURL: directoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
}

/// directoryURL (履歴の場所。作れない時は nil) の、チャット (chatID) に今書いてある返信の指示を返す。書いていない時・チャットが無い時・場所が無い時は nil。
/// 指示を書き直す欄を出す時に、保存してある今の指示から書き始めるために読む (キーボードからも書き換わるため、画面が前に読んだ値を使わない)
nonisolated func currentReplyGuidance(chatID: UUID, directoryURL: URL?) -> String? {
    directoryURL.flatMap { loadChats(directoryURL: $0).first { $0.id == chatID }?.replyGuidance }
}

/// キーボードが書いた頼み (request) を、チャット (chat。履歴に無い時は nil) に当てるかを返す。チャットの指示を最後に書き換えた時刻より後に保存を押した頼みと、
/// 1 度も書き換えていないチャットへの頼みは当てる。書き換えた時刻と同じかそれより前の頼み (もう当てた頼み・後から本体アプリで書き直す前の頼み) は当てない。
/// 履歴に無いチャットへの頼みは当てる扱いにする (保存の処理が、無いチャットには何もしない)
nonisolated func isKeyboardReplyGuidanceRequestNewer(request: KeyboardReplyGuidanceRequest, chat: Chat?) -> Bool {
    // ?? true: 1 度も書き換えていないチャット (時刻が無い) には、どの頼みも当てる
    chat?.replyGuidanceChangedAt.map { request.requestedAt > $0 } ?? true
}

/// 本体アプリとキーボードが実際に使う場所 (App Group の頼みのディレクトリ・履歴のディレクトリ・キーボードが読む一覧) で、
/// キーボードが書いた返信の指示の頼みを扱う (applyKeyboardReplyGuidanceRequests)
func applySharedKeyboardReplyGuidanceRequests() throws {
    try applyKeyboardReplyGuidanceRequests(
        requestsDirectoryURL: keyboardReplyGuidanceRequestsDirectoryURL(),
        readingHistoryDirectoryURL: readingHistoryDirectoryURL(),
        keyboardChatsFileURL: keyboardChatsFileURL()
    )
}

/// directoryURL のチャット (chatID) の、一覧と会話の画面に出す名前を title に書き換える。前後の空白を除いて空になる時と、チャットが無い時は何もしない。
/// 保存できなかった時はエラーを投げる
nonisolated func renameChat(chatID: UUID, title: String, directoryURL: URL) throws {
    let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedTitle.isEmpty else {
        return
    }
    try changeChat(chatID: chatID, directoryURL: directoryURL) { $0.title = trimmedTitle }
}

/// directoryURL のチャット (chatID) を、セクション (sectionID。nil はセクションに置かない) へ移す。チャットが無い時は何もしない。
/// 保存できなかった時はエラーを投げる
nonisolated func moveChat(chatID: UUID, sectionID: UUID?, directoryURL: URL) throws {
    try changeChat(chatID: chatID, directoryURL: directoryURL) { $0.sectionID = sectionID }
}

/// directoryURL のチャット (chatID) の、発言を訳す先の言語を targetLanguageIdentifier (Locale.Language の maximalIdentifier) にする。
/// 相手との関係は変えない。チャットが無い時は何もしない。保存できなかった時はエラーを投げる
nonisolated func changeChatTargetLanguage(chatID: UUID, targetLanguageIdentifier: String, directoryURL: URL) throws {
    try changeChat(chatID: chatID, directoryURL: directoryURL) { $0.targetLanguageIdentifier = targetLanguageIdentifier }
}

/// directoryURL のチャット (chatID) の相手との関係を chatPartnerRelationship (nil は未選択) にする。訳す先の言語は変えない。
/// チャットが無い時は何もしない。保存できなかった時はエラーを投げる
nonisolated func changeChatPartnerRelationship(chatID: UUID, chatPartnerRelationship: ChatPartnerRelationship?, directoryURL: URL) throws {
    try changeChat(chatID: chatID, directoryURL: directoryURL) { $0.chatPartnerRelationship = chatPartnerRelationship }
}

/// directoryURL のチャット (chatID) の返信の指示を replyGuidance (nil は書いていない) にし、書き換えた時刻を changedAt にする。ほかの項目は変えない。
/// チャットが無い時は何もしない。保存できなかった時はエラーを投げる
nonisolated func changeChatReplyGuidance(chatID: UUID, replyGuidance: String?, changedAt: Date, directoryURL: URL) throws {
    try changeChat(chatID: chatID, directoryURL: directoryURL) {
        $0.replyGuidance = replyGuidance
        $0.replyGuidanceChangedAt = changedAt
    }
}

/// directoryURL のチャット (chatID) を change で書き換えて保存する。ほかのチャットは変えない。チャットが無い時は何もしない。
/// 保存できなかった時はエラーを投げる
nonisolated private func changeChat(chatID: UUID, directoryURL: URL, change: (inout Chat) -> Void) throws {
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
            change(&changedChat)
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
