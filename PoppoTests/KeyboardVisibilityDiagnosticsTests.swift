import Foundation
import Testing
import notify

@testable import Poppo

/// テストごとに重ならない Darwin notification の名前を返す処理を作る。
/// 本物の名前を使うと、テストを動かしている simulator の本体アプリ (テストのホスト) が受け取る登録と重なるため
func uniqueKeyboardVisibilityNotificationName() -> (KeyboardVisibilityEvent) -> String {
    let prefix = "com.bannzai.poppo.tests.\(UUID().uuidString)"
    return { "\(prefix).\($0.rawValue)" }
}

/// テストごとに重ならない、覆う範囲の合図の Darwin notification の名前を返す。重ならない名前にする理由は uniqueKeyboardVisibilityNotificationName と同じ
func uniqueKeyboardCoverageNotificationName() -> String {
    "com.bannzai.poppo.tests.\(UUID().uuidString).coverage"
}

/// recorder の記録が condition を満たすまで main queue を回して待つ。合図は main queue で届くため、待たずに見ると届く前の値を見る。
/// 2 秒で諦めて戻る (同じプロセスの中の合図は普通すぐ届き、届かない時にテストを長く止めないため)
func waitForKeyboardVisibilityDiagnostics(recorder: KeyboardVisibilityRecorder, condition: (KeyboardVisibilityDiagnostics) -> Bool) async {
    // 2 秒・10 ミリ秒ごと: 上の document コメントの理由で 2 秒を上限にし、届いた後の待ちを短くするため細かく見る
    for _ in 0..<200 where !condition(recorder.diagnostics) {
        try? await Task.sleep(for: .milliseconds(10))
    }
}

/// 出た・引っ込んだの合図を、種類ごとに回数と最後に受け取った時刻として数えること
@Test func keyboardVisibilityDiagnosticsCountsEachEventSeparately() {
    var diagnostics = KeyboardVisibilityDiagnostics()

    diagnostics.record(keyboardVisibilityEvent: .appeared, date: Date(timeIntervalSinceReferenceDate: 100))
    diagnostics.record(keyboardVisibilityEvent: .appeared, date: Date(timeIntervalSinceReferenceDate: 200))
    diagnostics.record(keyboardVisibilityEvent: .disappeared, date: Date(timeIntervalSinceReferenceDate: 150))

    #expect(diagnostics.appeared == KeyboardVisibilityEventDiagnostics(receivedCount: 2, lastReceivedAt: Date(timeIntervalSinceReferenceDate: 200)))
    #expect(diagnostics.disappeared == KeyboardVisibilityEventDiagnostics(receivedCount: 1, lastReceivedAt: Date(timeIntervalSinceReferenceDate: 150)))
}

/// 出ている合図は、出た・引っ込んだの合図と別に数え、一度も受け取っていない時は記録が無いこと
@Test func keyboardVisibilityDiagnosticsCountsShownSignalSeparately() {
    var diagnostics = KeyboardVisibilityDiagnostics()
    #expect(diagnostics.shown == nil)

    diagnostics.record(keyboardVisibilityEvent: .shown, date: Date(timeIntervalSinceReferenceDate: 100))
    diagnostics.record(keyboardVisibilityEvent: .shown, date: Date(timeIntervalSinceReferenceDate: 102))

    #expect(diagnostics.shown == KeyboardVisibilityEventDiagnostics(receivedCount: 2, lastReceivedAt: Date(timeIntervalSinceReferenceDate: 102)))
    #expect(diagnostics.appeared.receivedCount == 0)
    #expect(diagnostics.disappeared.receivedCount == 0)
}

/// 一度も合図を受け取っていない記録は、どちらも 0 回で時刻が無いこと
@Test func keyboardVisibilityDiagnosticsStartsEmpty() {
    let diagnostics = KeyboardVisibilityDiagnostics()

    #expect(diagnostics.appeared == KeyboardVisibilityEventDiagnostics(receivedCount: 0, lastReceivedAt: nil))
    #expect(diagnostics.disappeared == KeyboardVisibilityEventDiagnostics(receivedCount: 0, lastReceivedAt: nil))
}

/// 合図を記録するたびに保存し、同じ場所から作り直した recorder が続きから数えること (本体アプリを起動し直しても記録が残る)
@Test func keyboardVisibilityRecorderSavesAndContinuesFromSavedRecord() {
    let fileURL = temporaryFileURL()
    let recorder = KeyboardVisibilityRecorder(
        fileURL: fileURL,
        notificationName: uniqueKeyboardVisibilityNotificationName(),
        coverageNotificationName: uniqueKeyboardCoverageNotificationName(),
        coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(),
        now: { Date(timeIntervalSinceReferenceDate: 300) }
    )
    recorder.record(keyboardVisibilityEvent: .appeared)

    #expect(loadKeyboardVisibilityDiagnostics(fileURL: fileURL) == recorder.diagnostics)

    let restartedRecorder = KeyboardVisibilityRecorder(
        fileURL: fileURL,
        notificationName: uniqueKeyboardVisibilityNotificationName(),
        coverageNotificationName: uniqueKeyboardCoverageNotificationName(),
        coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(),
        now: { Date(timeIntervalSinceReferenceDate: 400) }
    )
    #expect(restartedRecorder.diagnostics.appeared.receivedCount == 1)
    restartedRecorder.record(keyboardVisibilityEvent: .appeared)

    #expect(restartedRecorder.diagnostics.appeared == KeyboardVisibilityEventDiagnostics(receivedCount: 2, lastReceivedAt: Date(timeIntervalSinceReferenceDate: 400)))
    #expect(loadKeyboardVisibilityDiagnostics(fileURL: fileURL) == restartedRecorder.diagnostics)
    #expect(restartedRecorder.saveFailureDescription == nil)
}

/// 記録として読めない中身のファイルからは、空の記録で始めること
@Test func keyboardVisibilityRecorderStartsEmptyFromUnreadableFile() throws {
    let fileURL = temporaryFileURL()
    try Data("not json".utf8).write(to: fileURL)

    #expect(
        KeyboardVisibilityRecorder(fileURL: fileURL, notificationName: uniqueKeyboardVisibilityNotificationName(), coverageNotificationName: uniqueKeyboardCoverageNotificationName(), coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(), now: { Date() }).diagnostics
            == KeyboardVisibilityDiagnostics()
    )
}

/// 保存できない場所では、記録は増やしたまま、保存の失敗の説明を残すこと
@Test func keyboardVisibilityRecorderKeepsCountWhenSavingFails() throws {
    // 置く場所のディレクトリの代わりにファイルを置き、ディレクトリを作れないようにする
    let blockingFileURL = temporaryFileURL()
    try Data().write(to: blockingFileURL)
    let recorder = KeyboardVisibilityRecorder(
        fileURL: blockingFileURL.appending(path: "keyboard-visibility-diagnostics.json"),
        notificationName: uniqueKeyboardVisibilityNotificationName(),
        coverageNotificationName: uniqueKeyboardCoverageNotificationName(),
        coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(),
        now: { Date(timeIntervalSinceReferenceDate: 500) }
    )

    recorder.record(keyboardVisibilityEvent: .disappeared)

    #expect(recorder.diagnostics.disappeared.receivedCount == 1)
    #expect(recorder.saveFailureDescription != nil)
}

/// 置く場所が無い (DEBUG 以外のビルド) recorder は、保存せずに画面に出す記録だけを増やすこと
@Test func keyboardVisibilityRecorderWithoutFileURLCountsWithoutSaving() {
    let recorder = KeyboardVisibilityRecorder(fileURL: nil, notificationName: uniqueKeyboardVisibilityNotificationName(), coverageNotificationName: uniqueKeyboardCoverageNotificationName(), coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(), now: { Date() })

    recorder.record(keyboardVisibilityEvent: .appeared)

    #expect(recorder.diagnostics.appeared.receivedCount == 1)
    #expect(recorder.saveFailureDescription == nil)
}

/// 受け取りを始めた後に送られた Darwin notification の合図を、種類ごとに 1 回ずつ数えること
@Test func keyboardVisibilityRecorderReceivesPostedSignals() async {
    let notificationName = uniqueKeyboardVisibilityNotificationName()
    let recorder = KeyboardVisibilityRecorder(fileURL: nil, notificationName: notificationName, coverageNotificationName: uniqueKeyboardCoverageNotificationName(), coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(), now: { Date(timeIntervalSinceReferenceDate: 600) })
    recorder.startReceivingSignals()
    defer {
        recorder.stopReceivingSignals()
    }

    #expect(postDarwinNotification(notificationName: notificationName(.appeared)))
    await waitForKeyboardVisibilityDiagnostics(recorder: recorder) { $0.appeared.receivedCount == 1 }

    #expect(recorder.diagnostics.appeared == KeyboardVisibilityEventDiagnostics(receivedCount: 1, lastReceivedAt: Date(timeIntervalSinceReferenceDate: 600)))
    #expect(recorder.diagnostics.disappeared.receivedCount == 0)

    #expect(postDarwinNotification(notificationName: notificationName(.disappeared)))
    await waitForKeyboardVisibilityDiagnostics(recorder: recorder) { $0.disappeared.receivedCount == 1 }

    #expect(recorder.diagnostics.appeared.receivedCount == 1)
    #expect(recorder.diagnostics.disappeared.receivedCount == 1)
}

/// 受け取りを 2 回始めても、1 つの合図を 2 回数えないこと
@Test func keyboardVisibilityRecorderStartIsIdempotent() async {
    let notificationName = uniqueKeyboardVisibilityNotificationName()
    let recorder = KeyboardVisibilityRecorder(fileURL: nil, notificationName: notificationName, coverageNotificationName: uniqueKeyboardCoverageNotificationName(), coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(), now: { Date() })
    recorder.startReceivingSignals()
    recorder.startReceivingSignals()
    defer {
        recorder.stopReceivingSignals()
    }

    postDarwinNotification(notificationName: notificationName(.appeared))
    await waitForKeyboardVisibilityDiagnostics(recorder: recorder) { $0.appeared.receivedCount >= 2 }

    #expect(recorder.diagnostics.appeared.receivedCount == 1)
}

/// 受け取りをやめた後に送られた合図は数えないこと
@Test func keyboardVisibilityRecorderIgnoresSignalsAfterStop() async {
    let notificationName = uniqueKeyboardVisibilityNotificationName()
    let recorder = KeyboardVisibilityRecorder(fileURL: nil, notificationName: notificationName, coverageNotificationName: uniqueKeyboardCoverageNotificationName(), coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(), now: { Date() })
    recorder.startReceivingSignals()
    recorder.stopReceivingSignals()

    postDarwinNotification(notificationName: notificationName(.appeared))
    await waitForKeyboardVisibilityDiagnostics(recorder: recorder) { $0.appeared.receivedCount >= 1 }

    #expect(recorder.diagnostics.appeared.receivedCount == 0)
}

/// 出た・引っ込んだの合図は、それぞれ別の Darwin notification の名前で送ること (同じ名前では本体アプリが見分けられない)
@Test func keyboardVisibilityEventsUseDistinctNotificationNames() {
    #expect(KeyboardVisibilityEvent.appeared.darwinNotificationName != KeyboardVisibilityEvent.disappeared.darwinNotificationName)
}

/// 覆う範囲の 4 つの値を、0.1 point を 1 とする 16 bit の整数で、上位から上端・view の高さ・window の高さ・画面の高さの順に詰めること
@Test func keyboardCoveragePacksComponentsInOrder() {
    // 10・20・30・40 (0x000A・0x0014・0x001E・0x0028): 1・2・3・4 point を 0.1 point 単位にした値
    #expect(KeyboardCoverage(keyboardTopY: 1, viewHeight: 2, windowHeight: 3, screenHeight: 4).packedState == 0x000A_0014_001E_0028)
}

/// 詰めた値から取り出すと、詰める前の値 (0.1 point に丸めた値) に戻ること。負の値と端数も戻ること
@Test func keyboardCoverageRoundTripsThroughPackedState() {
    let keyboardCoverage = KeyboardCoverage(keyboardTopY: 526.333, viewHeight: 216, windowHeight: -12.5, screenHeight: 874)

    #expect(keyboardCoverage.keyboardTopY == 526.3)
    #expect(KeyboardCoverage(packedState: keyboardCoverage.packedState) == keyboardCoverage)
    #expect(KeyboardCoverage(packedState: keyboardCoverage.packedState)?.windowHeight == -12.5)
}

/// 測れなかった値と、16 bit に詰められない値 (±3276.7 point の外) と、有限でない値は nil として詰めて取り出すこと
@Test func keyboardCoverageKeepsMissingAndOutOfRangeComponentsAsNil() {
    let keyboardCoverage = KeyboardCoverage(keyboardTopY: nil, viewHeight: 3276.8, windowHeight: .infinity, screenHeight: 3276.7)

    #expect(keyboardCoverage == KeyboardCoverage(keyboardTopY: nil, viewHeight: nil, windowHeight: nil, screenHeight: 3276.7))
    #expect(KeyboardCoverage(packedState: keyboardCoverage.packedState) == keyboardCoverage)
    #expect(KeyboardCoverage(keyboardTopY: -3276.8, viewHeight: -3276.7, windowHeight: nil, screenHeight: nil).keyboardTopY == nil)
    #expect(KeyboardCoverage(keyboardTopY: -3276.8, viewHeight: -3276.7, windowHeight: nil, screenHeight: nil).viewHeight == -3276.7)
}

/// 値を一度も置いていない Darwin notification の状態 (0) からは、覆う範囲を取り出さないこと
@Test func keyboardCoverageIsNilForUnsetState() {
    #expect(KeyboardCoverage(packedState: 0) == nil)
}

/// 覆う範囲の記録を足す前に保存した記録のファイルも、回数を保ったまま読めること (覆う範囲の記録は無いまま)
@Test func keyboardVisibilityDiagnosticsLoadsRecordSavedBeforeCoverage() throws {
    let fileURL = temporaryFileURL()
    // 覆う範囲の記録を足す前の形の JSON。出た合図 3 回・引っ込んだ合図 0 回
    try Data(#"{"appeared":{"receivedCount":3,"lastReceivedAt":100},"disappeared":{"receivedCount":0}}"#.utf8).write(to: fileURL)

    let diagnostics = try #require(loadKeyboardVisibilityDiagnostics(fileURL: fileURL))

    #expect(diagnostics.appeared == KeyboardVisibilityEventDiagnostics(receivedCount: 3, lastReceivedAt: Date(timeIntervalSinceReferenceDate: 100)))
    #expect(diagnostics.coverage == nil)
}

/// 状態の値を置いてから送った覆う範囲の合図を受け取り、読んだ状態の値と取り出した覆う範囲を記録して保存すること
@Test func keyboardVisibilityRecorderReceivesCoverageWithState() async throws {
    let fileURL = temporaryFileURL()
    let coverageNotificationName = uniqueKeyboardCoverageNotificationName()
    let recorder = KeyboardVisibilityRecorder(
        fileURL: fileURL,
        notificationName: uniqueKeyboardVisibilityNotificationName(),
        coverageNotificationName: coverageNotificationName,
        coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(),
        now: { Date(timeIntervalSinceReferenceDate: 700) }
    )
    recorder.startReceivingSignals()
    defer {
        recorder.stopReceivingSignals()
    }
    let keyboardCoverage = KeyboardCoverage(keyboardTopY: 526, viewHeight: 216, windowHeight: 300, screenHeight: 874)
    let notifyToken = try #require(registerDarwinNotificationStateToken(notificationName: coverageNotificationName))
    defer {
        notify_cancel(notifyToken)
    }

    #expect(setDarwinNotificationState(notifyToken: notifyToken, state: keyboardCoverage.packedState) == UInt32(NOTIFY_STATUS_OK))
    #expect(postDarwinNotification(notificationName: coverageNotificationName))
    await waitForKeyboardVisibilityDiagnostics(recorder: recorder) { $0.coverage?.receivedCount == 1 }

    #expect(
        recorder.diagnostics.coverage
            == KeyboardCoverageDiagnostics(
                receivedCount: 1,
                lastReceivedAt: Date(timeIntervalSinceReferenceDate: 700),
                lastReadStatus: UInt32(NOTIFY_STATUS_OK),
                lastState: keyboardCoverage.packedState
            )
    )
    #expect(recorder.diagnostics.coverage?.lastCoverage == keyboardCoverage)
    #expect(recorder.diagnostics.coverage?.lastStateWasNotSet == false)
    #expect(recorder.diagnostics.appeared.receivedCount == 0)
    #expect(loadKeyboardVisibilityDiagnostics(fileURL: fileURL) == recorder.diagnostics)
}

/// 状態の値が置かれないまま届いた覆う範囲の合図も数え、読んだ値 (0) を残して、覆う範囲は無いと記録すること
/// (実機で、合図は届いたがキーボードが状態の値を置けていないことを見分けるため)
@Test func keyboardVisibilityRecorderCountsCoverageSignalWithoutState() async {
    let coverageNotificationName = uniqueKeyboardCoverageNotificationName()
    let recorder = KeyboardVisibilityRecorder(
        fileURL: nil,
        notificationName: uniqueKeyboardVisibilityNotificationName(),
        coverageNotificationName: coverageNotificationName,
        coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(),
        now: { Date(timeIntervalSinceReferenceDate: 800) }
    )
    recorder.startReceivingSignals()
    defer {
        recorder.stopReceivingSignals()
    }

    #expect(postDarwinNotification(notificationName: coverageNotificationName))
    await waitForKeyboardVisibilityDiagnostics(recorder: recorder) { $0.coverage?.receivedCount == 1 }

    #expect(recorder.diagnostics.coverage?.receivedCount == 1)
    #expect(recorder.diagnostics.coverage?.lastState == 0)
    #expect(recorder.diagnostics.coverage?.lastCoverage == nil)
}

/// 受け取りをやめた後に送られた覆う範囲の合図は数えないこと
@Test func keyboardVisibilityRecorderIgnoresCoverageSignalsAfterStop() async {
    let coverageNotificationName = uniqueKeyboardCoverageNotificationName()
    let recorder = KeyboardVisibilityRecorder(
        fileURL: nil,
        notificationName: uniqueKeyboardVisibilityNotificationName(),
        coverageNotificationName: coverageNotificationName,
        coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(),
        now: { Date() }
    )
    recorder.startReceivingSignals()
    recorder.stopReceivingSignals()

    postDarwinNotification(notificationName: coverageNotificationName)
    await waitForKeyboardVisibilityDiagnostics(recorder: recorder) { $0.coverage != nil }

    #expect(recorder.diagnostics.coverage == nil)
}

/// 覆う範囲の合図を受け取りを 2 回始めても、1 つの合図を 2 回数えないこと
@Test func keyboardVisibilityRecorderCountsCoverageOnceWhenStartedTwice() async {
    let coverageNotificationName = uniqueKeyboardCoverageNotificationName()
    let recorder = KeyboardVisibilityRecorder(
        fileURL: nil,
        notificationName: uniqueKeyboardVisibilityNotificationName(),
        coverageNotificationName: coverageNotificationName,
        coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(),
        now: { Date() }
    )
    recorder.startReceivingSignals()
    recorder.startReceivingSignals()
    defer {
        recorder.stopReceivingSignals()
    }

    postDarwinNotification(notificationName: coverageNotificationName)
    await waitForKeyboardVisibilityDiagnostics(recorder: recorder) { ($0.coverage?.receivedCount ?? 0) >= 2 }

    #expect(recorder.diagnostics.coverage?.receivedCount == 1)
}

/// 覆う範囲の合図は、出入りの合図のどちらとも違う Darwin notification の名前で送ること
@Test func keyboardCoverageUsesNotificationNameDistinctFromVisibilityEvents() {
    #expect(!KeyboardVisibilityEvent.allCases.map(\.darwinNotificationName).contains(keyboardCoverageDarwinNotificationName))
}

/// キーボードが状態の値を置けなかった合図を受け取ったら、置けなかった回数を数え、前に読んだ値を今回の値として残さないこと
@Test func keyboardVisibilityRecorderClearsPreviousCoverageWhenStateNotSet() async throws {
    let coverageNotificationName = uniqueKeyboardCoverageNotificationName()
    let coverageStateNotSetNotificationName = uniqueKeyboardCoverageNotificationName()
    let recorder = KeyboardVisibilityRecorder(
        fileURL: nil,
        notificationName: uniqueKeyboardVisibilityNotificationName(),
        coverageNotificationName: coverageNotificationName,
        coverageStateNotSetNotificationName: coverageStateNotSetNotificationName,
        now: { Date(timeIntervalSinceReferenceDate: 900) }
    )
    recorder.startReceivingSignals()
    defer {
        recorder.stopReceivingSignals()
    }
    let notifyToken = try #require(registerDarwinNotificationStateToken(notificationName: coverageNotificationName))
    defer {
        notify_cancel(notifyToken)
    }
    setDarwinNotificationState(
        notifyToken: notifyToken,
        state: KeyboardCoverage(keyboardTopY: 526, viewHeight: 216, windowHeight: 300, screenHeight: 874).packedState
    )
    postDarwinNotification(notificationName: coverageNotificationName)
    await waitForKeyboardVisibilityDiagnostics(recorder: recorder) { $0.coverage?.receivedCount == 1 }

    #expect(postDarwinNotification(notificationName: coverageStateNotSetNotificationName))
    await waitForKeyboardVisibilityDiagnostics(recorder: recorder) { $0.coverage?.receivedCount == 2 }

    #expect(
        recorder.diagnostics.coverage
            == KeyboardCoverageDiagnostics(
                receivedCount: 2,
                lastReceivedAt: Date(timeIntervalSinceReferenceDate: 900),
                lastReadStatus: nil,
                lastState: nil,
                stateNotSetCount: 1
            )
    )
    #expect(recorder.diagnostics.coverage?.lastStateWasNotSet == true)
    #expect(recorder.diagnostics.coverage?.lastCoverage == nil)
}

/// 置けなかった合図の後に、値を置いた合図を受け取ったら、置けなかった印を消して今回の値を残すこと (置けなかった回数は保つ)
@Test func keyboardCoverageDiagnosticsRecordsStateAfterStateNotSet() {
    var coverageDiagnostics = KeyboardCoverageDiagnostics()
    let keyboardCoverage = KeyboardCoverage(keyboardTopY: 1, viewHeight: 2, windowHeight: 3, screenHeight: 4)

    coverageDiagnostics.recordStateNotSet(date: Date(timeIntervalSinceReferenceDate: 1))
    coverageDiagnostics.record(date: Date(timeIntervalSinceReferenceDate: 2), readStatus: 0, state: keyboardCoverage.packedState)

    #expect(coverageDiagnostics.lastStateWasNotSet == false)
    #expect(coverageDiagnostics.stateNotSetCount == 1)
    #expect(coverageDiagnostics.lastCoverage == keyboardCoverage)
    #expect(coverageDiagnostics.receivedCount == 2)
}

/// 置けなかった合図は、覆う範囲の合図・出入りの合図のどれとも違う Darwin notification の名前で送ること
@Test func keyboardCoverageStateNotSetUsesDistinctNotificationName() {
    #expect(
        !(KeyboardVisibilityEvent.allCases.map(\.darwinNotificationName) + [keyboardCoverageDarwinNotificationName])
            .contains(keyboardCoverageStateNotSetDarwinNotificationName)
    )
}

/// 状態の値を置けた時 (notify_set_state の結果が OK) だけ覆う範囲の合図の名前を返し、token を登録できなかった時と、
/// 置くのに失敗した時は、置けなかった合図の名前を返すこと
@Test func keyboardCoverageNotificationNameDependsOnStateSetStatus() {
    #expect(keyboardCoverageNotificationName(stateSetStatus: UInt32(NOTIFY_STATUS_OK)) == keyboardCoverageDarwinNotificationName)
    #expect(keyboardCoverageNotificationName(stateSetStatus: nil) == keyboardCoverageStateNotSetDarwinNotificationName)
    #expect(keyboardCoverageNotificationName(stateSetStatus: UInt32(NOTIFY_STATUS_INVALID_TOKEN)) == keyboardCoverageStateNotSetDarwinNotificationName)
}

/// 一度も合図を受け取っていない記録は、読み取りの結果が無くても、置けなかった合図を受け取ったとは扱わないこと
@Test func keyboardCoverageDiagnosticsWithoutSignalIsNotStateNotSet() {
    #expect(KeyboardCoverageDiagnostics().lastStateWasNotSet == false)
}

/// 状態の値を読めた時は OK の status と置いた値を返し、取り消した token で読めなかった時は OK 以外の status を返して値を nil にすること
@Test func readDarwinNotificationStateReturnsNilStateOnFailure() throws {
    let notifyToken = try #require(registerDarwinNotificationStateToken(notificationName: uniqueKeyboardCoverageNotificationName()))
    setDarwinNotificationState(notifyToken: notifyToken, state: 7)
    let succeededReadResult = readDarwinNotificationState(notifyToken: notifyToken)
    #expect(succeededReadResult.status == UInt32(NOTIFY_STATUS_OK))
    #expect(succeededReadResult.state == 7)

    notify_cancel(notifyToken)
    let failedReadResult = readDarwinNotificationState(notifyToken: notifyToken)
    #expect(failedReadResult.status != UInt32(NOTIFY_STATUS_OK))
    #expect(failedReadResult.state == nil)
}

/// 状態の値を読めなかった覆う範囲の合図は、受け取った回数と失敗した status を残し、前に読んだ値を今回の値として残さず、
/// キーボードが値を置けなかった合図とは扱わないこと。その記録を保存すること
@Test func keyboardVisibilityRecorderRecordsCoverageReadFailure() {
    let fileURL = temporaryFileURL()
    let recorder = KeyboardVisibilityRecorder(
        fileURL: fileURL,
        notificationName: uniqueKeyboardVisibilityNotificationName(),
        coverageNotificationName: uniqueKeyboardCoverageNotificationName(),
        coverageStateNotSetNotificationName: uniqueKeyboardCoverageNotificationName(),
        now: { Date(timeIntervalSinceReferenceDate: 1000) }
    )
    recorder.recordCoverage(
        readStatus: UInt32(NOTIFY_STATUS_OK),
        state: KeyboardCoverage(keyboardTopY: 526, viewHeight: 216, windowHeight: 300, screenHeight: 874).packedState
    )

    recorder.recordCoverage(readStatus: UInt32(NOTIFY_STATUS_INVALID_TOKEN), state: nil)

    #expect(
        recorder.diagnostics.coverage
            == KeyboardCoverageDiagnostics(
                receivedCount: 2,
                lastReceivedAt: Date(timeIntervalSinceReferenceDate: 1000),
                lastReadStatus: UInt32(NOTIFY_STATUS_INVALID_TOKEN),
                lastState: nil,
                stateNotSetCount: 0
            )
    )
    #expect(recorder.diagnostics.coverage?.lastCoverage == nil)
    #expect(recorder.diagnostics.coverage?.lastStateWasNotSet == false)
    #expect(loadKeyboardVisibilityDiagnostics(fileURL: fileURL) == recorder.diagnostics)
}

#if DEBUG
/// 開発者メニューの「状態の値の読み取り」の文は、受け取っていない・読めた (16 進)・読めなかった (status)・キーボードが値を置けなかったを見分けられること
@Test func debugKeyboardCoverageStateTextDistinguishesReadResults() {
    #expect(debugKeyboardCoverageStateText(coverageDiagnostics: nil) == "なし")

    var coverageDiagnostics = KeyboardCoverageDiagnostics()
    coverageDiagnostics.record(date: Date(timeIntervalSinceReferenceDate: 1), readStatus: 0, state: 0xD48_0D48_2224)
    #expect(debugKeyboardCoverageStateText(coverageDiagnostics: coverageDiagnostics) == "0xD480D482224")

    coverageDiagnostics.record(date: Date(timeIntervalSinceReferenceDate: 2), readStatus: 0, state: 0)
    #expect(debugKeyboardCoverageStateText(coverageDiagnostics: coverageDiagnostics) == "0x0")

    coverageDiagnostics.record(date: Date(timeIntervalSinceReferenceDate: 3), readStatus: 2, state: nil)
    #expect(debugKeyboardCoverageStateText(coverageDiagnostics: coverageDiagnostics) == "読めない (status 2)")

    coverageDiagnostics.recordStateNotSet(date: Date(timeIntervalSinceReferenceDate: 4))
    #expect(debugKeyboardCoverageStateText(coverageDiagnostics: coverageDiagnostics) == "キーボードが値を置けなかった")
}

/// 開発者メニューの「覆う高さ」は画面の高さから上端を引いた値で、どちらかを測れなかった時は値が無いこと
@Test func debugKeyboardCoveredHeightSubtractsTopFromScreenHeight() {
    #expect(debugKeyboardCoveredHeight(keyboardCoverage: KeyboardCoverage(keyboardTopY: 526.5, viewHeight: 216, windowHeight: 300, screenHeight: 874)) == 347.5)
    #expect(debugKeyboardCoveredHeight(keyboardCoverage: KeyboardCoverage(keyboardTopY: 0, viewHeight: 216, windowHeight: 300, screenHeight: 874)) == 874)
    #expect(debugKeyboardCoveredHeight(keyboardCoverage: KeyboardCoverage(keyboardTopY: nil, viewHeight: 216, windowHeight: 300, screenHeight: 874)) == nil)
    #expect(debugKeyboardCoveredHeight(keyboardCoverage: KeyboardCoverage(keyboardTopY: 526.5, viewHeight: 216, windowHeight: 300, screenHeight: nil)) == nil)
}
#endif
