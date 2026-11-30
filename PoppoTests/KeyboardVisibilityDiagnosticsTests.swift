import Foundation
import Testing

@testable import Poppo

/// テストごとに重ならない Darwin notification の名前を返す処理を作る。
/// 本物の名前を使うと、テストを動かしている simulator の本体アプリ (テストのホスト) が受け取る登録と重なるため
func uniqueKeyboardVisibilityNotificationName() -> (KeyboardVisibilityEvent) -> String {
    let prefix = "com.bannzai.poppo.tests.\(UUID().uuidString)"
    return { "\(prefix).\($0.rawValue)" }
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
        now: { Date(timeIntervalSinceReferenceDate: 300) }
    )
    recorder.record(keyboardVisibilityEvent: .appeared)

    #expect(loadKeyboardVisibilityDiagnostics(fileURL: fileURL) == recorder.diagnostics)

    let restartedRecorder = KeyboardVisibilityRecorder(
        fileURL: fileURL,
        notificationName: uniqueKeyboardVisibilityNotificationName(),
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
        KeyboardVisibilityRecorder(fileURL: fileURL, notificationName: uniqueKeyboardVisibilityNotificationName(), now: { Date() }).diagnostics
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
        now: { Date(timeIntervalSinceReferenceDate: 500) }
    )

    recorder.record(keyboardVisibilityEvent: .disappeared)

    #expect(recorder.diagnostics.disappeared.receivedCount == 1)
    #expect(recorder.saveFailureDescription != nil)
}

/// 置く場所が無い (DEBUG 以外のビルド) recorder は、保存せずに画面に出す記録だけを増やすこと
@Test func keyboardVisibilityRecorderWithoutFileURLCountsWithoutSaving() {
    let recorder = KeyboardVisibilityRecorder(fileURL: nil, notificationName: uniqueKeyboardVisibilityNotificationName(), now: { Date() })

    recorder.record(keyboardVisibilityEvent: .appeared)

    #expect(recorder.diagnostics.appeared.receivedCount == 1)
    #expect(recorder.saveFailureDescription == nil)
}

/// 受け取りを始めた後に送られた Darwin notification の合図を、種類ごとに 1 回ずつ数えること
@Test func keyboardVisibilityRecorderReceivesPostedSignals() async {
    let notificationName = uniqueKeyboardVisibilityNotificationName()
    let recorder = KeyboardVisibilityRecorder(fileURL: nil, notificationName: notificationName, now: { Date(timeIntervalSinceReferenceDate: 600) })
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
    let recorder = KeyboardVisibilityRecorder(fileURL: nil, notificationName: notificationName, now: { Date() })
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
    let recorder = KeyboardVisibilityRecorder(fileURL: nil, notificationName: notificationName, now: { Date() })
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
