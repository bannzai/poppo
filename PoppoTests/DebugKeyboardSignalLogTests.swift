#if DEBUG
import Foundation
import Testing
import UIKit
import notify

@testable import Poppo

/// 控えた出来事を並べた文は、1 行に 1 つ「名前 時刻 (小数第 3 位まで)」で、控えた順に改行で区切ること。出来事が無い時は空の文
@Test(arguments: [
    ([], ""),
    ([DebugKeyboardSignalLogEntry(name: "appeared", receivedAt: Date(timeIntervalSince1970: 12.3456))], "appeared 12.346"),
    (
        [
            DebugKeyboardSignalLogEntry(name: "host-keyboard-will-show", receivedAt: Date(timeIntervalSince1970: 1)),
            DebugKeyboardSignalLogEntry(name: "shown", receivedAt: Date(timeIntervalSince1970: 3.0004)),
        ],
        "host-keyboard-will-show 1.000\nshown 3.000"
    ),
])
func debugKeyboardSignalLogTextListsEntriesInOrder(entries: [DebugKeyboardSignalLogEntry], text: String) {
    #expect(debugKeyboardSignalLogText(entries: entries) == text)
}

/// logger が控えた出来事の数が count になるまで、ほかの処理に譲って待つ。
/// 知らせと合図は main の queue に積まれてから控えられるため、届けた直後にはまだ控えていない。
/// 1000 回譲っても count にならない時はそのまま戻る (呼び出し側の #expect が失敗する)。
/// 1000: 控えるのは main の queue に積まれた処理 1 つで、数回譲れば終わる。Darwin notification は通知のサーバーを経て届くため、
/// 届くまでの回数が読めない分の余裕を持たせ、届かない時にテストが終わらなくならない回数にした (実測した回数ではない)
private func waitUntilRecorded(logger: DebugKeyboardSignalLogger, count: Int) async {
    for _ in 0..<1000 where logger.entries.count < count {
        await Task.yield()
    }
}

/// キーボードの出来事の控え (DebugKeyboardSignalLogger) のテスト。
/// どのテストも本体アプリの全体 (UIKit の知らせ) か端末の全体 (Darwin notification) に知らせを届けるため、
/// 別のテストが届けた知らせを控えないよう、1 つずつ順に動かす
@Suite(.serialized) struct DebugKeyboardSignalLoggerTests {
    /// 控え始める前の知らせは控えず、控え始めた後の知らせを 1 回につき 1 件控えること。start() を 2 回呼んでも、同じ知らせを 2 件控えないこと
    @Test func debugKeyboardSignalLoggerRecordsEachNotificationOnceAfterStart() async {
        let logger = DebugKeyboardSignalLogger()
        NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        #expect(logger.entries.isEmpty)

        logger.start()
        logger.start()
        NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        // 2: 二重に控える不具合があれば 2 件になるため、2 件になるか、譲る回数の上限まで待つ
        await waitUntilRecorded(logger: logger, count: 2)

        #expect(logger.entries.map(\.name) == ["host-keyboard-will-show"])
    }

    /// UIKit のキーボードの 4 つの知らせを、それぞれ決まった名前で、届いた順に控えること
    @Test func debugKeyboardSignalLoggerRecordsHostKeyboardNotificationsWithNames() async {
        let logger = DebugKeyboardSignalLogger()
        logger.start()

        for (index, notificationName) in [
            UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification,
            UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidHideNotification,
        ].enumerated() {
            NotificationCenter.default.post(name: notificationName, object: nil)
            await waitUntilRecorded(logger: logger, count: index + 1)
        }

        #expect(logger.entries.map(\.name) == ["host-keyboard-will-show", "host-keyboard-did-show", "host-keyboard-will-hide", "host-keyboard-did-hide"])
    }

    /// Poppo のキーボードの 3 つの合図 (Darwin notification) を、それぞれ合図の名前 (KeyboardVisibilityEvent の rawValue) で、届いた順に控えること。
    /// start() を 2 回呼んでも、同じ合図を 2 件控えないこと
    @Test func debugKeyboardSignalLoggerRecordsKeyboardVisibilitySignalsWithNames() async {
        let logger = DebugKeyboardSignalLogger()
        logger.start()
        logger.start()

        for (index, keyboardVisibilityEvent) in [KeyboardVisibilityEvent.appeared, .shown, .disappeared].enumerated() {
            notify_post(keyboardVisibilityEvent.darwinNotificationName)
            await waitUntilRecorded(logger: logger, count: index + 1)
        }
        // 4: 二重に控える不具合があれば 3 件を超えるため、超えるか、譲る回数の上限まで待つ
        await waitUntilRecorded(logger: logger, count: 4)

        #expect(logger.entries.map(\.name) == ["appeared", "shown", "disappeared"])
    }

    /// clear() は控えた出来事を消し、控えていない時に呼んでも何も起きないこと。消した後の知らせも控え続けること
    @Test func debugKeyboardSignalLoggerClearRemovesEntriesAndKeepsRecording() async {
        let logger = DebugKeyboardSignalLogger()
        logger.clear()
        #expect(logger.entries.isEmpty)

        logger.start()
        NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        await waitUntilRecorded(logger: logger, count: 1)
        #expect(logger.entries.count == 1)
        logger.clear()
        #expect(logger.entries.isEmpty)
        logger.clear()
        #expect(logger.entries.isEmpty)

        NotificationCenter.default.post(name: UIResponder.keyboardDidHideNotification, object: nil)
        await waitUntilRecorded(logger: logger, count: 1)
        #expect(logger.entries.map(\.name) == ["host-keyboard-did-hide"])
    }
}
#endif
