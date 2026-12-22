#if DEBUG
import AVFoundation
import Foundation
import Testing

@testable import Poppo

/// 書き出しのテストで使う、取り込みの記録の読み取った時点を作る。発言の原文 (text) と、訳文 (原文の前に「訳:」を付けたもの) を 1 つ持つ。
/// recordingPosition が nil の時点はスクリーンショットから読んだ時点
private func exportedReadingMoment(
    text: String,
    readAt: Date,
    screenImage: ScreenImage?,
    recordingPosition: RecordingPosition?,
    chatID: UUID
) -> ReadingMoment {
    ReadingMoment(
        id: UUID(),
        readAt: readAt,
        chatTitleReadFromScreen: "# design-review",
        speakerNames: ["Mira Solberg"],
        targetLanguageIdentifier: "ja",
        messages: [TranslatedMessage(originalText: text, translatedText: "訳: \(text)")],
        replySuggestions: [ReplySuggestion(text: "Sounds good", meaning: "いいですね")],
        screenImage: screenImage,
        recordingPosition: recordingPosition,
        chatID: chatID,
        memo: nil
    )
}

/// 書き出しの manifest.json に入れる、作り物の書き出した時の情報
private func sampleExportManifest(captureRecording: CaptureRecording, exportedAt: Date) -> CaptureRecordingExportManifest {
    CaptureRecordingExportManifest(
        captureRecording: captureRecording,
        exportedAt: exportedAt,
        appVersion: "1.0.0",
        appBuild: "15",
        deviceModel: "iPhone18,1",
        systemVersion: "Version 27.0 (Build 24A5279h)",
        note: "相手の発言が出なかった"
    )
}

/// 取り込みを 1 つ選んで書き出すと、その取り込みの動画・読み取った時点 (動画に画面が入っていない時点を含め、読んだ時刻の古い順) とその画面の画像・チャットの記録・
/// 診断の記録・キーボードに渡した読み取り結果・書き出した時の情報が入ること。
/// 別の取り込みの時点と動画と画像とチャット、スクリーンショットから読んだ時点、前に書き出したファイルは入らないこと
@Test func captureRecordingExportContainsOnlySelectedRecording() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let chat = Chat(id: UUID(), title: "# design-review", titleReadFromScreen: "# design-review", sectionID: nil)
    let otherRecordingChat = Chat(id: UUID(), title: "# other-team", titleReadFromScreen: "# other-team", sectionID: nil)
    let selectedRecording = CaptureRecording(id: UUID(), startedAt: testReadAt)
    let otherRecording = CaptureRecording(id: UUID(), startedAt: testReadAt.addingTimeInterval(-600))
    let laterMoment = exportedReadingMoment(
        text: "Are you free on Friday?",
        readAt: testReadAt.addingTimeInterval(20),
        screenImage: .appContainerFile,
        recordingPosition: RecordingPosition(captureRecordingID: selectedRecording.id, secondsFromStart: 20),
        chatID: chat.id
    )
    let earlierMoment = exportedReadingMoment(
        text: "Hello",
        readAt: testReadAt.addingTimeInterval(5),
        screenImage: nil,
        recordingPosition: RecordingPosition(captureRecordingID: selectedRecording.id, secondsFromStart: 5),
        chatID: chat.id
    )
    // 動画が大きさの上限に達した後に読んだ時点 (動画の中の秒数が無い)
    let momentOutsideVideo = exportedReadingMoment(
        text: "See you then",
        readAt: testReadAt.addingTimeInterval(40),
        screenImage: .appContainerFile,
        recordingPosition: RecordingPosition(captureRecordingID: selectedRecording.id, secondsFromStart: nil),
        chatID: chat.id
    )
    let otherRecordingMoment = exportedReadingMoment(
        text: "Other capture",
        readAt: testReadAt.addingTimeInterval(-590),
        screenImage: .appContainerFile,
        recordingPosition: RecordingPosition(captureRecordingID: otherRecording.id, secondsFromStart: 10),
        chatID: otherRecordingChat.id
    )
    let screenshotMoment = exportedReadingMoment(
        text: "From screenshot", readAt: testReadAt.addingTimeInterval(30), screenImage: .appContainerFile, recordingPosition: nil, chatID: chat.id
    )
    try saveReadingHistoryFile(
        value: [momentOutsideVideo, laterMoment, otherRecordingMoment, earlierMoment, screenshotMoment],
        fileURL: readingMomentsFileURL(directoryURL: directoryURL)
    )
    try saveReadingHistoryFile(value: [chat, otherRecordingChat], fileURL: chatsFileURL(directoryURL: directoryURL))
    try saveReadingHistoryFile(value: [selectedRecording, otherRecording], fileURL: captureRecordingsFileURL(directoryURL: directoryURL))
    try Data("selected video".utf8).write(to: captureRecordingFileURL(captureRecordingID: selectedRecording.id, directoryURL: directoryURL))
    try Data("other video".utf8).write(to: captureRecordingFileURL(captureRecordingID: otherRecording.id, directoryURL: directoryURL))
    for readingMoment in [laterMoment, momentOutsideVideo, otherRecordingMoment, screenshotMoment] {
        try writeScreenImageFile(
            image: try makeSolidImage(width: 4, height: 4, gray: 0.5),
            fileURL: screenImageFileURL(readingMomentID: readingMoment.id, directoryURL: directoryURL)
        )
    }
    let screenCaptureDiagnosticsData = Data(#"{"receivedFrameCount": 3}"#.utf8)
    let keyboardVisibilityDiagnosticsFileURL = temporaryFileURL()
    try Data(#"{"keyboard": true}"#.utf8).write(to: keyboardVisibilityDiagnosticsFileURL)
    let latestReadingFileURL = temporaryFileURL()
    // 読んだ時刻を選んだ取り込みの時点 (laterMoment) と同じにする: その取り込みでキーボードに渡した読み取り結果だけを書き出しに入れるため
    try save(latestReading: sampleLatestReading(capturedAt: laterMoment.readAt, label: "latest"), fileURL: latestReadingFileURL)
    let exportDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "CaptureExportTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    // 前に書き出したファイル (消されること)
    try FileManager.default.createDirectory(at: exportDirectoryURL, withIntermediateDirectories: true)
    try Data("stale".utf8).write(to: exportDirectoryURL.appending(path: "stale.txt"))
    let manifest = sampleExportManifest(captureRecording: selectedRecording, exportedAt: testReadAt.addingTimeInterval(60))

    try writeCaptureRecordingExport(
        manifest: manifest,
        readingHistoryDirectoryURL: directoryURL,
        screenCaptureDiagnosticsData: screenCaptureDiagnosticsData,
        keyboardVisibilityDiagnosticsFileURL: keyboardVisibilityDiagnosticsFileURL,
        latestReadingFileURL: latestReadingFileURL,
        exportDirectoryURL: exportDirectoryURL
    )

    let exportedFileData = { (fileName: String) in try Data(contentsOf: exportDirectoryURL.appending(path: fileName)) }
    #expect(
        try FileManager.default.contentsOfDirectory(atPath: exportDirectoryURL.path).sorted()
            == [
                "capture.mov", "chats.json", "keyboard-visibility-diagnostics.json", "latest-reading.json", "manifest.json", "reading-moments.json",
                "screen-capture-diagnostics.json", "screen-images",
            ]
    )
    #expect(try JSONDecoder().decode(CaptureRecordingExportManifest.self, from: exportedFileData("manifest.json")) == manifest)
    #expect(try exportedFileData("capture.mov") == Data("selected video".utf8))
    #expect(try JSONDecoder().decode([ReadingMoment].self, from: exportedFileData("reading-moments.json")) == [earlierMoment, laterMoment, momentOutsideVideo])
    #expect(try JSONDecoder().decode([Chat].self, from: exportedFileData("chats.json")) == [chat])
    #expect(try exportedFileData("screen-capture-diagnostics.json") == screenCaptureDiagnosticsData)
    #expect(try exportedFileData("keyboard-visibility-diagnostics.json") == Data(contentsOf: keyboardVisibilityDiagnosticsFileURL))
    #expect(try exportedFileData("latest-reading.json") == Data(contentsOf: latestReadingFileURL))
    #expect(
        try FileManager.default.contentsOfDirectory(atPath: exportDirectoryURL.appending(path: "screen-images").path).sorted()
            == [laterMoment, momentOutsideVideo].map { screenImageFileURL(readingMomentID: $0.id, directoryURL: directoryURL).lastPathComponent }.sorted()
    )
}

/// キーボードに渡した読み取り結果は、読んだ時刻が選んだ取り込みの読み取った時点のどれとも同じでない時 (別の取り込みの時点の読み取り結果・
/// 開発者メニューで保存した見本) と、読めない時は書き出しに入れないこと
@Test(arguments: [
    (latestReadingCapturedAtOffset: TimeInterval(-590), isReadable: true),
    (latestReadingCapturedAtOffset: TimeInterval(100), isReadable: true),
    (latestReadingCapturedAtOffset: TimeInterval(20), isReadable: false),
])
func captureRecordingExportSkipsLatestReadingOfOtherReading(latestReadingCapturedAtOffset: TimeInterval, isReadable: Bool) throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    let selectedRecording = CaptureRecording(id: UUID(), startedAt: testReadAt)
    try saveReadingHistoryFile(
        value: [
            exportedReadingMoment(
                text: "Are you free on Friday?",
                readAt: testReadAt.addingTimeInterval(20),
                screenImage: nil,
                recordingPosition: RecordingPosition(captureRecordingID: selectedRecording.id, secondsFromStart: 20),
                chatID: UUID()
            ),
            exportedReadingMoment(
                text: "Other capture",
                readAt: testReadAt.addingTimeInterval(-590),
                screenImage: nil,
                recordingPosition: RecordingPosition(captureRecordingID: UUID(), secondsFromStart: 10),
                chatID: UUID()
            ),
        ],
        fileURL: readingMomentsFileURL(directoryURL: directoryURL)
    )
    let latestReadingFileURL = temporaryFileURL()
    if isReadable {
        try save(
            latestReading: sampleLatestReading(capturedAt: testReadAt.addingTimeInterval(latestReadingCapturedAtOffset), label: "latest"),
            fileURL: latestReadingFileURL
        )
    } else {
        try Data("not latest reading".utf8).write(to: latestReadingFileURL)
    }
    let exportDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "CaptureExportTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    try writeCaptureRecordingExport(
        manifest: sampleExportManifest(captureRecording: selectedRecording, exportedAt: testReadAt.addingTimeInterval(60)),
        readingHistoryDirectoryURL: directoryURL,
        screenCaptureDiagnosticsData: nil,
        keyboardVisibilityDiagnosticsFileURL: nil,
        latestReadingFileURL: latestReadingFileURL,
        exportDirectoryURL: exportDirectoryURL
    )

    #expect(!FileManager.default.fileExists(atPath: exportDirectoryURL.appending(path: "latest-reading.json").path))
}

/// 置き場所が無いもの (nil) と、ファイルが無いもの (取り込みを止めて消えたキーボードに渡した読み取り結果・消えた動画) は入れずに書き出せること
@Test func captureRecordingExportSkipsMissingFiles() throws {
    let exportDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "CaptureExportTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    try writeCaptureRecordingExport(
        manifest: sampleExportManifest(captureRecording: CaptureRecording(id: UUID(), startedAt: testReadAt), exportedAt: testReadAt),
        readingHistoryDirectoryURL: try makeReadingHistoryDirectoryURL(),
        screenCaptureDiagnosticsData: nil,
        keyboardVisibilityDiagnosticsFileURL: nil,
        latestReadingFileURL: temporaryFileURL(),
        exportDirectoryURL: exportDirectoryURL
    )

    #expect(
        try FileManager.default.contentsOfDirectory(atPath: exportDirectoryURL.path).sorted()
            == ["chats.json", "manifest.json", "reading-moments.json", "screen-images"]
    )
    #expect(try JSONDecoder().decode([ReadingMoment].self, from: Data(contentsOf: exportDirectoryURL.appending(path: "reading-moments.json"))) == [])
}

/// ディレクトリを zip にすると、zip の形 (先頭が PK\u{3}\u{4}) のファイルができ、中の各ファイルの名前がディレクトリの名前のフォルダの下に入ること。
/// 同じ場所にもう一度作ると、前のファイルを置き換えること
@Test func zipDirectoryWritesZipArchive() throws {
    let parentDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "ZipTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let directoryURL = parentDirectoryURL.appending(path: "export", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directoryURL.appending(path: "screen-images"), withIntermediateDirectories: true)
    try Data("manifest".utf8).write(to: directoryURL.appending(path: "manifest.json"))
    try Data("image".utf8).write(to: directoryURL.appending(path: "screen-images/a.jpg"))
    let zipFileURL = parentDirectoryURL.appending(path: "export.zip")
    try Data("stale".utf8).write(to: zipFileURL)

    try zipDirectory(directoryURL: directoryURL, zipFileURL: zipFileURL)

    let zipData = try Data(contentsOf: zipFileURL)
    #expect(zipData.prefix(4) == Data([0x50, 0x4B, 0x03, 0x04]))
    #expect(zipData.range(of: Data("export/manifest.json".utf8)) != nil)
    #expect(zipData.range(of: Data("export/screen-images/a.jpg".utf8)) != nil)
}

/// 取り込みの診断の記録の中身は、その記録が選んだ取り込みの記録の時だけ返し、別の取り込みの記録・どの取り込みか分からない記録
/// (この項目を足す前の版の記録)・読めない記録・場所が無い時は nil を返すこと
@Test func screenCaptureDiagnosticsDataOfCaptureRecordingMatchesCaptureRecordingID() throws {
    let captureRecordingID = UUID()
    let diagnosticsFileURL = { (captureRecordingID: UUID?) in
        let fileURL = temporaryFileURL()
        try save(
            screenCaptureDiagnostics: ScreenCaptureDiagnostics(
                startedAt: testReadAt, stoppedAt: nil, stopReason: nil, lastFrameReceivedAt: nil, receivedFrameCount: 3, captureRecordingID: captureRecordingID
            ),
            fileURL: fileURL
        )
        return fileURL
    }
    let selectedDiagnosticsFileURL = try diagnosticsFileURL(captureRecordingID)
    #expect(
        screenCaptureDiagnosticsDataOfCaptureRecording(captureRecordingID: captureRecordingID, diagnosticsFileURL: selectedDiagnosticsFileURL)
            == (try Data(contentsOf: selectedDiagnosticsFileURL))
    )
    #expect(screenCaptureDiagnosticsDataOfCaptureRecording(captureRecordingID: captureRecordingID, diagnosticsFileURL: try diagnosticsFileURL(UUID())) == nil)
    #expect(screenCaptureDiagnosticsDataOfCaptureRecording(captureRecordingID: captureRecordingID, diagnosticsFileURL: try diagnosticsFileURL(nil)) == nil)
    let unreadableFileURL = temporaryFileURL()
    try Data("not diagnostics".utf8).write(to: unreadableFileURL)
    #expect(screenCaptureDiagnosticsDataOfCaptureRecording(captureRecordingID: captureRecordingID, diagnosticsFileURL: unreadableFileURL) == nil)
    #expect(screenCaptureDiagnosticsDataOfCaptureRecording(captureRecordingID: captureRecordingID, diagnosticsFileURL: nil) == nil)
}

/// 書き出しの名前の時刻は、渡した時間帯の時刻と UTC との差で書くこと (端末の時刻で出す一覧と同じ時刻で見分けるため)
@Test(arguments: [
    (TimeZone(identifier: "Asia/Tokyo")!, "poppo-capture-2026-05-09T151320+0900"),
    (TimeZone(secondsFromGMT: 0)!, "poppo-capture-2026-05-09T061320Z"),
])
func captureRecordingExportNameUsesTimeZone(timeZone: TimeZone, expectedExportName: String) {
    #expect(captureRecordingExportName(startedAt: testReadAt, timeZone: timeZone) == expectedExportName)
}

/// 書き出しを zip にすると、書き出しの場所 (exportsDirectoryURL) の下に exportName.zip ができ、その場所を返すこと。
/// 前に書き出したもの (同じ場所の別の名前の zip) と、zip にする前のディレクトリは残らないこと
@Test func writeCaptureRecordingExportZipReplacesPreviousExports() async throws {
    let exportsDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "CaptureExportsTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: exportsDirectoryURL, withIntermediateDirectories: true)
    try Data("stale".utf8).write(to: exportsDirectoryURL.appending(path: "poppo-capture-previous.zip"))

    let zipFileURL = try await writeCaptureRecordingExportZip(
        manifest: sampleExportManifest(captureRecording: CaptureRecording(id: UUID(), startedAt: testReadAt), exportedAt: testReadAt),
        readingHistoryDirectoryURL: try makeReadingHistoryDirectoryURL(),
        screenCaptureDiagnosticsData: nil,
        keyboardVisibilityDiagnosticsFileURL: nil,
        latestReadingFileURL: nil,
        exportsDirectoryURL: exportsDirectoryURL,
        exportName: "poppo-capture-current"
    )

    #expect(zipFileURL == exportsDirectoryURL.appending(path: "poppo-capture-current.zip"))
    #expect(try FileManager.default.contentsOfDirectory(atPath: exportsDirectoryURL.path) == ["poppo-capture-current.zip"])
    let zipData = try Data(contentsOf: zipFileURL)
    #expect(zipData.prefix(4) == Data([0x50, 0x4B, 0x03, 0x04]))
    #expect(zipData.range(of: Data("poppo-capture-current/manifest.json".utf8)) != nil)
}

/// 書き出しの途中で失敗すると、書き出しの場所 (exportsDirectoryURL) ごと消してエラーを投げること
/// (途中まで書いた相手の発言・画面を残さないため)。取り込みの動画を読めないファイルにして、写すところで失敗させる
@Test func writeCaptureRecordingExportZipRemovesExportsWhenWritingFails() async throws {
    let readingHistoryDirectoryURL = try makeReadingHistoryDirectoryURL()
    let captureRecording = CaptureRecording(id: UUID(), startedAt: testReadAt)
    let videoFileURL = captureRecordingFileURL(captureRecordingID: captureRecording.id, directoryURL: readingHistoryDirectoryURL)
    try FileManager.default.createDirectory(at: videoFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("unreadable video".utf8).write(to: videoFileURL)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: videoFileURL.path)
    let exportsDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "CaptureExportsTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    await #expect(throws: (any Error).self) {
        try await writeCaptureRecordingExportZip(
            manifest: sampleExportManifest(captureRecording: captureRecording, exportedAt: testReadAt),
            readingHistoryDirectoryURL: readingHistoryDirectoryURL,
            screenCaptureDiagnosticsData: nil,
            keyboardVisibilityDiagnosticsFileURL: nil,
            latestReadingFileURL: nil,
            exportsDirectoryURL: exportsDirectoryURL,
            exportName: "poppo-capture-current"
        )
    }
    #expect(!FileManager.default.fileExists(atPath: exportsDirectoryURL.path))
}

/// 共有の画面が閉じ終わった時、次の書き出しが無ければ書き出しの置き場を消し、次の書き出しの途中か、
/// 閉じる途中に押された次の書き出しの zip が閉じ終わる前にできている時は、置き場の zip を残すこと
@Test(arguments: [
    (isExporting: false, hasNextZipFile: false, keepsZipFile: false),
    (isExporting: true, hasNextZipFile: false, keepsZipFile: true),
    (isExporting: false, hasNextZipFile: true, keepsZipFile: true),
])
func deleteCaptureRecordingExportsAfterSharingKeepsNextExport(isExporting: Bool, hasNextZipFile: Bool, keepsZipFile: Bool) throws {
    let exportsDirectoryURL = FileManager.default.temporaryDirectory.appending(path: "CaptureExportsTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: exportsDirectoryURL, withIntermediateDirectories: true)
    let zipFileURL = exportsDirectoryURL.appending(path: "poppo-capture-current.zip")
    try Data("zip".utf8).write(to: zipFileURL)

    deleteCaptureRecordingExportsAfterSharing(
        isExporting: isExporting,
        exportedZipFile: hasNextZipFile ? ExportedZipFile(fileURL: zipFileURL) : nil,
        exportsDirectoryURL: exportsDirectoryURL
    )

    #expect(FileManager.default.fileExists(atPath: zipFileURL.path) == keepsZipFile)
    #expect(FileManager.default.fileExists(atPath: exportsDirectoryURL.path) == keepsZipFile)
}

/// 共有の画面から渡し終えた知らせが届くと、その画面の zip なら共有の画面を閉じ (nil)、
/// 次の書き出しの zip に替わった後に前の画面の知らせが届いた時は、次の zip の共有の画面を閉じないこと。
/// 既に閉じている時は閉じたままにすること
@Test func exportedZipFileAfterSharingCompletionClosesOnlyCompletedZipFile() {
    // 同じ取り込みを続けて書き出すと zip の場所は同じになるため、場所の同じ 2 つで比べる
    let zipFileURL = FileManager.default.temporaryDirectory.appending(path: "poppo-capture-current.zip")
    let previousZipFile = ExportedZipFile(fileURL: zipFileURL)
    let nextZipFile = ExportedZipFile(fileURL: zipFileURL)
    #expect(exportedZipFileAfterSharingCompletion(exportedZipFile: previousZipFile, completedExportedZipFileID: previousZipFile.id) == nil)
    #expect(exportedZipFileAfterSharingCompletion(exportedZipFile: nextZipFile, completedExportedZipFileID: previousZipFile.id)?.id == nextZipFile.id)
    #expect(exportedZipFileAfterSharingCompletion(exportedZipFile: nil, completedExportedZipFileID: previousZipFile.id) == nil)
}

/// Mac で受け取った書き出しを確かめるために、開発用のチャットの画面の録画を、履歴を残す場所を渡して取り込みの controller に流し、
/// 残った取り込みを書き出して zip にし、POPPO_CAPTURE_EXPORT_OUTPUT_DIR の下の poppo-capture-export に置く (poppo-capture-export に前にあったファイルは消す)。
/// 環境変数 POPPO_CAPTURE_EXPORT_OUTPUT_DIR がある時だけ流す (simulator のテストから Mac のディレクトリへ書くため。xcodebuild には TEST_RUNNER_ を付けて渡す)。
/// 展開した動画を読み取りに流すのは capturedExportVideoReplaysDevChatMessages
@Test(
    .enabled(if: ProcessInfo.processInfo.environment["POPPO_CAPTURE_EXPORT_OUTPUT_DIR"] != nil),
    .timeLimit(.minutes(5))
)
func writeCaptureRecordingExportForMacRoundTrip() async throws {
    // 渡されたディレクトリの下に分ける: 書き出しは置き場のディレクトリを丸ごと消して作り直すため、渡されたディレクトリのほかのファイルを消さない
    let exportsDirectoryURL = URL(filePath: try #require(ProcessInfo.processInfo.environment["POPPO_CAPTURE_EXPORT_OUTPUT_DIR"]), directoryHint: .isDirectory)
        .appending(path: "poppo-capture-export", directoryHint: .isDirectory)
    let directoryURL = try makeReadingHistoryDirectoryURL()
    // 今の時刻: 読み取った時点の時刻は流し始めた時刻からの時刻になり、14 日より前の時点は書き出しに入らないため
    let startedAt = Date()
    let videoFileURL = try captureVideoSampleFileURL(fileName: "capture-video-dev-chat-with-keyboard.mp4")
    _ = try await replayCaptureVideo(
        videoFileURL: videoFileURL,
        latestReadingFileURL: temporaryFileURL(),
        translationRequestSeconds: try await captureVideoReplayTranslationRequestSeconds(videoFileURL: videoFileURL),
        startedAt: startedAt,
        readingHistoryDirectoryURL: directoryURL
    )
    // 本体アプリの書き出しと同じ関数で書く: アプリが作る zip をそのまま Mac で展開して確かめるため
    let zipFileURL = try await writeCaptureRecordingExportZip(
        manifest: sampleExportManifest(
            captureRecording: try #require(loadCaptureRecordings(directoryURL: directoryURL, now: startedAt.addingTimeInterval(60 * 60)).first),
            exportedAt: startedAt.addingTimeInterval(60)
        ),
        readingHistoryDirectoryURL: directoryURL,
        screenCaptureDiagnosticsData: nil,
        keyboardVisibilityDiagnosticsFileURL: nil,
        latestReadingFileURL: nil,
        exportsDirectoryURL: exportsDirectoryURL,
        exportName: "poppo-capture-round-trip"
    )
    #expect(zipFileURL == exportsDirectoryURL.appending(path: "poppo-capture-round-trip.zip"))
    print("CAPTURE_EXPORT_ROUND_TRIP: \(try Data(contentsOf: zipFileURL).count) bytes written to \(zipFileURL.path)")
}

/// Mac で展開した書き出しの動画 (POPPO_CAPTURE_EXPORT_VIDEO_FILE。writeCaptureRecordingExportForMacRoundTrip が書いたもの) を、
/// 取り込みの代わりに流すと、開発用のチャットの画面の正解の発言がすべて翻訳に渡されること。
/// 書き出した動画が、そのまま読み取りに流せる形であることを確かめる。環境変数 POPPO_CAPTURE_EXPORT_VIDEO_FILE がある時だけ流す
@Test(
    .enabled(if: ProcessInfo.processInfo.environment["POPPO_CAPTURE_EXPORT_VIDEO_FILE"] != nil),
    .timeLimit(.minutes(5))
)
func capturedExportVideoReplaysDevChatMessages() async throws {
    let videoFileURL = URL(filePath: try #require(ProcessInfo.processInfo.environment["POPPO_CAPTURE_EXPORT_VIDEO_FILE"]))
    let result = try await replayCaptureVideo(
        videoFileURL: videoFileURL,
        latestReadingFileURL: temporaryFileURL(),
        translationRequestSeconds: try await captureVideoReplayTranslationRequestSeconds(videoFileURL: videoFileURL),
        startedAt: Date(timeIntervalSinceReferenceDate: 0),
        readingHistoryDirectoryURL: nil
    )
    let comparison = compareCaptureVideoReplay(
        translatedMessageTexts: result.translatedMessageTexts,
        messages: debugChatScreenMessages,
        keyboardReading: debugChatScreenLatestReading(capturedAt: Date())
    )
    #expect(!result.translatedMessageTexts.isEmpty)
    #expect(comparison.missingMessageTexts.isEmpty, "翻訳に渡されなかった発言: \(comparison.missingMessageTexts)")
    print(
        "CAPTURE_EXPORT_REPLAY: \(try await AVURLAsset(url: videoFileURL).load(.duration).seconds) seconds, "
            + "\(result.translatedMessageTexts.count) translated readings, missing \(comparison.missingMessageTexts.count)"
    )
}
#endif
