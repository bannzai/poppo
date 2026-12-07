#if DEBUG
import Foundation
import Testing
import UIKit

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

/// 本体アプリにキーボードの出始めの知らせを 1 回届け、logger がそれを控え終える (控えた数が count になる) まで待つ。
/// 知らせは main の queue で控えるため、控え終えるまで他の処理に譲る。100 回譲っても控えない時はそのまま戻る (呼び出し側の #expect が失敗する)
private func postKeyboardWillShowNotification(logger: DebugKeyboardSignalLogger, count: Int) async {
    NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil)
    for _ in 0..<100 where logger.entries.count < count {
        await Task.yield()
    }
}

/// キーボードの出来事の控え (DebugKeyboardSignalLogger) のテスト。
/// どのテストも本体アプリの全体に同じ知らせを届けるため、別のテストが届けた知らせを控えないよう、1 つずつ順に動かす
@Suite(.serialized) struct DebugKeyboardSignalLoggerTests {
    /// 控え始める前の知らせは控えず、控え始めた後の知らせを 1 回につき 1 件控えること。start() を 2 回呼んでも、同じ知らせを 2 件控えないこと
    @Test func debugKeyboardSignalLoggerRecordsEachNotificationOnceAfterStart() async {
        let logger = DebugKeyboardSignalLogger()
        NotificationCenter.default.post(name: UIResponder.keyboardWillShowNotification, object: nil)
        #expect(logger.entries.isEmpty)

        logger.start()
        logger.start()
        await postKeyboardWillShowNotification(logger: logger, count: 1)
        // 2 件目が後から足されないことを確かめるため、控え終えた後にもう一度譲る
        await Task.yield()

        #expect(logger.entries.map(\.name) == ["host-keyboard-will-show"])
    }

    /// clear() は控えた出来事を消し、控えていない時に呼んでも何も起きないこと。消した後の知らせも控え続けること
    @Test func debugKeyboardSignalLoggerClearRemovesEntriesAndKeepsRecording() async {
        let logger = DebugKeyboardSignalLogger()
        logger.clear()
        #expect(logger.entries.isEmpty)

        logger.start()
        await postKeyboardWillShowNotification(logger: logger, count: 1)
        #expect(logger.entries.count == 1)
        logger.clear()
        #expect(logger.entries.isEmpty)
        logger.clear()
        #expect(logger.entries.isEmpty)

        await postKeyboardWillShowNotification(logger: logger, count: 1)
        #expect(logger.entries.map(\.name) == ["host-keyboard-will-show"])
    }
}
#endif
