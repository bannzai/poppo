#if DEBUG
import SwiftUI
import UIKit

/// 1 回の取り込みの記録の書き出しに入れる、書き出した時の情報 (書き出しの manifest.json)。
/// 書き出しを Mac で受け取った人が、どのビルドのどの端末の、いつの取り込みかと、owner が書いた一言を知るために使う
nonisolated struct CaptureRecordingExportManifest: Codable, Equatable {
    /// 書き出した取り込み
    let captureRecording: CaptureRecording
    /// 書き出した時刻
    let exportedAt: Date
    /// アプリのバージョン (CFBundleShortVersionString)。Info.plist に無い時は nil
    let appVersion: String?
    /// アプリのビルド番号 (CFBundleVersion)。Info.plist に無い時は nil
    let appBuild: String?
    /// 端末の機種の識別子 (uname の machine。「iPhone18,1」など。simulator では Mac の CPU の種類になる)
    let deviceModel: String
    /// OS のバージョン (ProcessInfo の operatingSystemVersionString。「Version 27.0 (Build 24A5279h)」など)
    let systemVersion: String
    /// owner が書いた、何が起きたかの一言。書かなかった時は空
    let note: String
}

/// 書き出しのディレクトリの中の、取り込みの動画のファイルの名前
nonisolated let captureRecordingExportVideoFileName = "capture.mov"

/// readingHistoryDirectoryURL の履歴にある取り込み (manifest.captureRecording) の記録を、exportDirectoryURL のディレクトリに書き出す
/// (ディレクトリが既にあれば消してから作る)。入れるものは次のとおりで、置き場所が無いものと、ファイルが無いものは入れない:
/// manifest.json (manifest)、capture.mov (取り込みの動画)、reading-moments.json (その取り込みで読んだ時点。動画に画面が入っていない時点も入れる。読んだ時刻の古い順)、
/// screen-images/ (その時点の画面の画像)、chats.json (reading-moments.json の時点のチャットの記録)、screen-capture-diagnostics.json (取り込みの診断の記録の中身。呼ぶ側が、その取り込みの記録の時だけ渡す)、
/// keyboard-visibility-diagnostics.json (キーボードの出入りの合図の記録。取り込みごとに分けず、端末で数え続けた合計)、
/// latest-reading.json (キーボードに渡した読み取り結果。読んだ時刻がその取り込みの読み取った時点のどれかと同じ時だけ入れる。取り込みを止めると消える)。
/// スクリーンショットから読んだ時点は入れない (owner が渡したいのは取り込みの記録のため)。
/// JSON は本体アプリが保存する形のまま (時刻は 2001-01-01 からの秒)。書けない時はエラーを投げる
nonisolated func writeCaptureRecordingExport(
    manifest: CaptureRecordingExportManifest,
    readingHistoryDirectoryURL: URL,
    screenCaptureDiagnosticsData: Data?,
    keyboardVisibilityDiagnosticsFileURL: URL?,
    latestReadingFileURL: URL?,
    exportDirectoryURL: URL
) throws {
    if FileManager.default.fileExists(atPath: exportDirectoryURL.path) {
        try FileManager.default.removeItem(at: exportDirectoryURL)
    }
    try FileManager.default.createDirectory(
        at: screenImagesDirectoryURL(directoryURL: exportDirectoryURL),
        withIntermediateDirectories: true
    )
    let encoder = JSONEncoder()
    // 整形する: Mac で受け取った人と agent が、そのまま読んで比べられるようにするため
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(manifest).write(to: exportDirectoryURL.appending(path: "manifest.json"))
    let readingMoments = loadReadingMoments(directoryURL: readingHistoryDirectoryURL, now: manifest.exportedAt)
        .filter { $0.recordingPosition?.captureRecordingID == manifest.captureRecording.id }
        .sorted { $0.readAt < $1.readAt }
    try encoder.encode(readingMoments).write(to: exportDirectoryURL.appending(path: "reading-moments.json"))
    try encoder.encode(
        loadChats(directoryURL: readingHistoryDirectoryURL).filter { chat in readingMoments.contains { $0.chatID == chat.id } }
    ).write(to: exportDirectoryURL.appending(path: "chats.json"))
    try screenCaptureDiagnosticsData?.write(to: exportDirectoryURL.appending(path: "screen-capture-diagnostics.json"))
    // 書き出しに写すファイルの元の場所 (nil は置き場所が無い) と、書き出しの中の場所の組。
    // 中の名前は元の場所によらず決める: 受け取った人が、どの書き出しでも同じ名前で読めるようにするため
    for case (let fileURL?, let exportFileURL) in [
        (
            captureRecordingFileURL(captureRecordingID: manifest.captureRecording.id, directoryURL: readingHistoryDirectoryURL),
            exportDirectoryURL.appending(path: captureRecordingExportVideoFileName)
        ),
        (keyboardVisibilityDiagnosticsFileURL, exportDirectoryURL.appending(path: "keyboard-visibility-diagnostics.json")),
        (
            latestReadingFileURL.flatMap { latestReadingFileURL in
                loadLatestReading(fileURL: latestReadingFileURL).flatMap { latestReading in
                    readingMoments.contains { $0.readAt == latestReading.capturedAt } ? latestReadingFileURL : nil
                }
            },
            exportDirectoryURL.appending(path: "latest-reading.json")
        ),
    ]
        + readingMoments.filter({ $0.screenImage == .appContainerFile }).map({
            (
                Optional(screenImageFileURL(readingMomentID: $0.id, directoryURL: readingHistoryDirectoryURL)),
                screenImageFileURL(readingMomentID: $0.id, directoryURL: exportDirectoryURL)
            )
        })
    where FileManager.default.fileExists(atPath: fileURL.path) {
        try FileManager.default.copyItem(at: fileURL, to: exportFileURL)
    }
}

/// directoryURL のディレクトリを 1 つの zip にして zipFileURL に置く (前のファイルがあれば置き換える)。zip の中の最上位はディレクトリの名前のフォルダになる。
/// 外部のライブラリを足さずに作るため、NSFileCoordinator の forUploading を使う
/// (「If the item being read is a directory, the file coordinator creates a zip archive of that directory」
/// https://developer.apple.com/documentation/foundation/nsfilecoordinator/readingoptions/forUploading )。作れない時はエラーを投げる
nonisolated func zipDirectory(directoryURL: URL, zipFileURL: URL) throws {
    var coordinationError: NSError?
    var copyError: (any Error)?
    NSFileCoordinator().coordinate(readingItemAt: directoryURL, options: .forUploading, error: &coordinationError) { archiveURL in
        // 写す: forUploading が作る zip は、この処理の間だけ置かれる一時的なファイルのため
        do {
            if FileManager.default.fileExists(atPath: zipFileURL.path) {
                try FileManager.default.removeItem(at: zipFileURL)
            }
            try FileManager.default.copyItem(at: archiveURL, to: zipFileURL)
        } catch {
            copyError = error
        }
    }
    if let coordinationError {
        throw coordinationError
    }
    if let copyError {
        throw copyError
    }
}

/// この端末の機種の識別子 (uname の machine) を返す
nonisolated func deviceModelIdentifier() -> String {
    var systemInfo = utsname()
    uname(&systemInfo)
    return withUnsafeBytes(of: systemInfo.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

/// diagnosticsFileURL に保存してある取り込みの診断の記録が、captureRecordingID の取り込みの記録ならその中身を返し、
/// 別の取り込みの記録・どの取り込みの記録か分からない記録 (captureRecordingID が nil)・読めない時・diagnosticsFileURL が nil の時は nil を返す。
/// 診断の記録は直近の 1 回の取り込みの分だけを保存するため、前の取り込みを書き出す時に別の回の記録を入れないために使う。
/// 照合した中身そのものを返す: 書き出しの途中で次の取り込みが診断の記録を書き換えても、照合した後の中身を入れないため
func screenCaptureDiagnosticsDataOfCaptureRecording(captureRecordingID: UUID, diagnosticsFileURL: URL?) -> Data? {
    guard let diagnosticsData = diagnosticsFileURL.flatMap({ try? Data(contentsOf: $0) }),
        (try? JSONDecoder().decode(ScreenCaptureDiagnostics.self, from: diagnosticsData))?.captureRecordingID == captureRecordingID
    else {
        return nil
    }
    return diagnosticsData
}

/// exportsDirectoryURL の中を消してから、その下の exportName のフォルダに書き出しの中身を作り (writeCaptureRecordingExport)、
/// exportName.zip にして、zip の場所を返す。zip にした後のフォルダは消す。書けない時は exportsDirectoryURL を消してエラーを投げる
/// (途中まで書いた相手の発言・画面を、次に書き出すまで残さないため)。
/// 動画 (大きさの上限は captureVideoMaxFileSize) と画面の画像のコピーと zip の作成に時間がかかるため、MainActor の外で行う
@concurrent nonisolated func writeCaptureRecordingExportZip(
    manifest: CaptureRecordingExportManifest,
    readingHistoryDirectoryURL: URL,
    screenCaptureDiagnosticsData: Data?,
    keyboardVisibilityDiagnosticsFileURL: URL?,
    latestReadingFileURL: URL?,
    exportsDirectoryURL: URL,
    exportName: String
) async throws -> URL {
    if FileManager.default.fileExists(atPath: exportsDirectoryURL.path) {
        try FileManager.default.removeItem(at: exportsDirectoryURL)
    }
    let exportDirectoryURL = exportsDirectoryURL.appending(path: exportName, directoryHint: .isDirectory)
    let zipFileURL = exportsDirectoryURL.appending(path: "\(exportName).zip")
    do {
        try writeCaptureRecordingExport(
            manifest: manifest,
            readingHistoryDirectoryURL: readingHistoryDirectoryURL,
            screenCaptureDiagnosticsData: screenCaptureDiagnosticsData,
            keyboardVisibilityDiagnosticsFileURL: keyboardVisibilityDiagnosticsFileURL,
            latestReadingFileURL: latestReadingFileURL,
            exportDirectoryURL: exportDirectoryURL
        )
        try zipDirectory(directoryURL: exportDirectoryURL, zipFileURL: zipFileURL)
        try FileManager.default.removeItem(at: exportDirectoryURL)
    } catch {
        // 消せなかった時は残す: 次に書き出す時に消すため。投げるのは書き出しの失敗のほう
        try? FileManager.default.removeItem(at: exportsDirectoryURL)
        throw error
    }
    return zipFileURL
}

/// 書き出した zip を置く一時フォルダ (capture-exports)。書き出すたびと、書き出しに失敗した時と、共有の画面を閉じた時に中を消す
nonisolated func captureRecordingExportsDirectoryURL() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "capture-exports", directoryHint: .isDirectory)
}

/// 共有の画面が閉じ終わった時に、書き出した zip の置き場 (exportsDirectoryURL) を消す。
/// isExporting は次の書き出しの途中か、exportedZipFile は今の共有の画面で渡す zip (閉じ終わって次が無い時は nil)。
/// 閉じる途中に押された次の書き出しの途中か、その zip が既にできている時は、次の書き出しのファイルを消さないために何もしない
/// (前の zip は次の書き出しが最初に消す)。消せなかった時は残す (次に書き出す時に消す)
func deleteCaptureRecordingExportsAfterSharing(isExporting: Bool, exportedZipFile: ExportedZipFile?, exportsDirectoryURL: URL) {
    guard !isExporting, exportedZipFile == nil else {
        return
    }
    try? FileManager.default.removeItem(at: exportsDirectoryURL)
}

/// 共有の画面から渡し終えた (取りやめた) 知らせが届いた後に、共有の画面で渡す zip を返す。
/// exportedZipFile は今の zip、completedExportedZipFileID は知らせを出した共有の画面の zip の id。
/// 同じ zip なら nil (共有の画面を閉じる)、次の書き出しの zip に替わっていればその zip のまま返す
func exportedZipFileAfterSharingCompletion(exportedZipFile: ExportedZipFile?, completedExportedZipFileID: UUID) -> ExportedZipFile? {
    exportedZipFile?.id == completedExportedZipFileID ? nil : exportedZipFile
}

/// 取り込みを始めた時刻 (startedAt) から、書き出しの名前 (poppo-capture-<時刻>。時刻は timeZone の時刻と、UTC との差) を返す
nonisolated func captureRecordingExportName(startedAt: Date, timeZone: TimeZone) -> String {
    "poppo-capture-\(startedAt.formatted(Date.ISO8601FormatStyle(timeSeparator: .omitted, timeZone: timeZone)))"
}

/// 取り込み (captureRecording) の記録を、一時フォルダの capture-exports の下に 1 つの zip として書き出し、その場所を返す。
/// 書き出す前に capture-exports の中を消す (前に書き出したファイルを残さないため)。
/// 取り込みの診断の記録は、その取り込みの記録の時だけ入れる (screenCaptureDiagnosticsDataOfCaptureRecording)。
/// 書いている途中の動画は閉じ終えるまで待つ (screenCaptureController.captureVideoFinishTask)。書けない時はエラーを投げる
@MainActor
func exportCaptureRecording(
    captureRecording: CaptureRecording,
    note: String,
    screenCaptureController: ScreenCaptureController,
    readingHistoryDirectoryURL: URL
) async throws -> URL {
    await screenCaptureController.captureVideoFinishTask?.value
    return try await writeCaptureRecordingExportZip(
        manifest: CaptureRecordingExportManifest(
            captureRecording: captureRecording,
            exportedAt: Date(),
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            appBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
            deviceModel: deviceModelIdentifier(),
            systemVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        ),
        readingHistoryDirectoryURL: readingHistoryDirectoryURL,
        screenCaptureDiagnosticsData: screenCaptureDiagnosticsDataOfCaptureRecording(
            captureRecordingID: captureRecording.id, diagnosticsFileURL: screenCaptureDiagnosticsFileURL()
        ),
        keyboardVisibilityDiagnosticsFileURL: keyboardVisibilityDiagnosticsFileURL(),
        latestReadingFileURL: latestReadingFileURL(),
        exportsDirectoryURL: captureRecordingExportsDirectoryURL(),
        // 端末の時間帯: 受け取った人が、書き出しの画面の一覧 (端末の時刻で出す) と同じ時刻で取り込みを見分けられるようにするため
        exportName: captureRecordingExportName(startedAt: captureRecording.startedAt, timeZone: .current)
    )
}

/// 開発者メニューの、1 回の取り込みの記録を zip に書き出して共有の画面を出す画面
struct DebugCaptureRecordingExportView: View {
    /// 取り込みの状態。取り込み中は書き出させないことと、書いている途中の動画を待つことに使う
    @Environment(ScreenCaptureController.self) private var screenCaptureController
    /// 残っている取り込み。新しい順。画面を開いた時に読む
    @State private var captureRecordings: [CaptureRecording] = []
    /// 取り込みごとの、読み取った時点の数 (CaptureRecording の id ごと)。captureRecordings と同じ時に読む
    @State private var readingMomentCounts: [UUID: Int] = [:]
    /// 書き出す取り込みの id。画面を開いた時は最も新しい取り込み
    @State private var selectedCaptureRecordingID: UUID?
    /// owner が書く、何が起きたかの一言。書き出しの manifest.json に入れる。どこにも保存しない
    @State private var note = ""
    /// 書き出している間は true
    @State private var isExporting = false
    /// 書き出した zip。共有の画面を出している間は nil でない
    @State private var exportedZipFile: ExportedZipFile?
    /// 直前の書き出しが失敗した時のエラーの説明。成功した時と、まだ書き出していない時は nil
    @State private var exportError: String?

    var body: some View {
        List {
            Section {
                if captureRecordings.isEmpty {
                    Text(verbatim: "残っている取り込みなし")
                        .accessibilityIdentifier("debug_capture_export_no_recordings")
                } else {
                    Picker(selection: $selectedCaptureRecordingID) {
                        ForEach(captureRecordings) { captureRecording in
                            // 0: 読み取った時点が 1 つも無い取り込みは readingMomentCounts に入らないため
                            Text(verbatim: "\(captureRecording.startedAt.formatted(date: .numeric, time: .standard)) から (読み取った時点 \(readingMomentCounts[captureRecording.id] ?? 0))")
                                .tag(Optional(captureRecording.id))
                        }
                    } label: {
                        Text(verbatim: "書き出す取り込み")
                    }
                    .pickerStyle(.inline)
                    // 書き出しの間は選び直せなくする: 書き出しは始めた時に選んでいた取り込みを書くため、選び直すと画面と書き出す取り込みが食い違う
                    .disabled(isExporting)
                    .accessibilityIdentifier("debug_capture_export_recording_picker")
                }
            } footer: {
                Text(verbatim: "取り込みを始めてから止めるまでが 1 つ。始めてから 14 日を過ぎた取り込みは残っていない")
            }
            Section {
                TextField(text: $note, axis: .vertical) {
                    Text(verbatim: "何が起きたか (書き出しに入る)")
                }
                // 3...8: 空でも 3 行の高さで出して、何行か書けることが分かるようにし、長く書いた時は 8 行で止めて書き出すボタンを画面に残すため
                .lineLimit(3...8)
                // 書き出しの間は書き足せなくする: 一言は書き出しを始めた時の文を manifest.json に書くため、書き足した分は入らない
                .disabled(isExporting)
                .accessibilityIdentifier("debug_capture_export_note")
                Button {
                    Task {
                        await export()
                    }
                } label: {
                    Text(verbatim: "書き出して共有")
                }
                .disabled(selectedCaptureRecordingID == nil || isExporting || screenCaptureController.status == .capturing)
                .accessibilityIdentifier("debug_capture_export_share")
                if isExporting {
                    ProgressView()
                        .accessibilityIdentifier("debug_capture_export_exporting")
                }
                if screenCaptureController.status == .capturing {
                    Text(verbatim: "取り込み中は書き出せない (動画を書き終えていないため)。止めてから書き出す")
                        .accessibilityIdentifier("debug_capture_export_capturing")
                }
                if let exportError {
                    Text(verbatim: exportError)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("debug_capture_export_error")
                }
            } footer: {
                Text(verbatim: "動画・読み取った時点と画面の画像・チャットの記録・診断の記録・ビルドと端末の情報を 1 つの zip にする (キーボードに渡した読み取り結果は、取り込みを止めると消えるため、ふつうは入らない)。相手の名前と発言・画面が入るため、リポジトリと issue・PR には入れない")
            }
        }
        .navigationTitle(Text(verbatim: "取り込みの記録の書き出し"))
        // inline: 大きな題名では「取り込みの記録の書き出し」が iPhone の幅で切れるため (Devin の iPhone 18 Pro の simulator で実測)
        .navigationBarTitleDisplayMode(.inline)
        // 書き出しの間は戻れなくする: 戻ると共有の画面が出ず、閉じた時に消す処理も動かないため、zip が一時フォルダに残る
        .navigationBarBackButtonHidden(isExporting)
        .onAppear {
            reloadCaptureRecordings()
        }
        .sheet(
            item: $exportedZipFile,
            onDismiss: {
                deleteCaptureRecordingExportsAfterSharing(
                    isExporting: isExporting, exportedZipFile: exportedZipFile, exportsDirectoryURL: captureRecordingExportsDirectoryURL()
                )
            },
            content: { exportedZipFile in
                DebugActivityView(activityItems: [exportedZipFile.fileURL]) {
                    self.exportedZipFile = exportedZipFileAfterSharingCompletion(
                        exportedZipFile: self.exportedZipFile, completedExportedZipFileID: exportedZipFile.id
                    )
                }
            }
        )
    }

    /// 残っている取り込みと、取り込みごとの読み取った時点の数を読み直す。選んでいた取り込みが無くなった時は、最も新しい取り込みを選ぶ
    private func reloadCaptureRecordings() {
        guard let directoryURL = readingHistoryDirectoryURL() else {
            captureRecordings = []
            readingMomentCounts = [:]
            selectedCaptureRecordingID = nil
            return
        }
        captureRecordings = loadCaptureRecordings(directoryURL: directoryURL, now: Date())
        readingMomentCounts = Dictionary(
            grouping: loadReadingMoments(directoryURL: directoryURL, now: Date()).compactMap(\.recordingPosition?.captureRecordingID),
            by: { $0 }
        ).mapValues(\.count)
        if !captureRecordings.contains(where: { $0.id == selectedCaptureRecordingID }) {
            selectedCaptureRecordingID = captureRecordings.first?.id
        }
    }

    /// 選んでいる取り込みを書き出し、共有の画面を出す。書き出せなかった時はエラーの説明を exportError に入れる。書き出している途中に呼ばれた時は何もしない
    private func export() async {
        guard !isExporting, let captureRecording = captureRecordings.first(where: { $0.id == selectedCaptureRecordingID }) else {
            return
        }
        isExporting = true
        defer {
            isExporting = false
        }
        do {
            guard let directoryURL = readingHistoryDirectoryURL() else {
                throw CocoaError(.fileNoSuchFile)
            }
            exportedZipFile = ExportedZipFile(
                fileURL: try await exportCaptureRecording(
                    captureRecording: captureRecording,
                    note: note,
                    screenCaptureController: screenCaptureController,
                    readingHistoryDirectoryURL: directoryURL
                )
            )
            exportError = nil
        } catch {
            exportError = error.localizedDescription
        }
    }
}

/// 書き出した zip。共有の画面を sheet(item:) で出すために Identifiable にしている
struct ExportedZipFile: Identifiable {
    /// zip の場所
    let fileURL: URL
    /// 書き出すたびに別のものとして共有の画面を出し直すための識別子
    let id = UUID()
}

/// システムの共有の画面 (UIActivityViewController)。AirDrop などで activityItems を渡す
struct DebugActivityView: UIViewControllerRepresentable {
    /// 渡すもの (ファイルの場所など)
    let activityItems: [Any]
    /// 共有の画面が閉じた時 (渡し終えた時と、取りやめた時) に呼ぶ
    let onComplete: @MainActor () -> Void

    /// activityItems を渡す共有の画面を作る
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let activityViewController = UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
        activityViewController.completionWithItemsHandler = { _, _, _, _ in
            Task { @MainActor in
                onComplete()
            }
        }
        return activityViewController
    }

    /// 共有の画面は作った後に変えない
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif
