#if DEBUG
import Foundation
import notify
import Photos
import Testing
import UIKit

@testable import Poppo

/// 控えた出来事を、1 行に 1 つ「名前 本体アプリの状態 時刻」の形で、控えた順に並べること。時刻は 1970-01-01 からの秒を小数第 3 位に丸めること。
/// 出来事が無い時は空の文になること
@Test(arguments: [
    ([], ""),
    (
        [
            DebugScreenshotDetectionLogEntry(name: "app-screenshot-notification", applicationStateName: "active", receivedAt: Date(timeIntervalSince1970: 12.3456)),
            DebugScreenshotDetectionLogEntry(name: "photo-library-change", applicationStateName: "background", receivedAt: Date(timeIntervalSince1970: 13)),
        ],
        "app-screenshot-notification active 12.346\nphoto-library-change background 13.000"
    ),
])
func debugScreenshotDetectionLogTextListsEntriesInOrder(entries: [DebugScreenshotDetectionLogEntry], text: String) {
    #expect(debugScreenshotDetectionLogText(entries: entries) == text)
}

/// キーボードが知らせを受け取った時刻を共有の設定に残すと、受け取った順に読めること。1 つも残していない時は空であること。消すと空に戻ること
@Test func debugKeyboardScreenshotNotificationTimesAreKeptInOrderUntilRemoved() throws {
    let suiteName = "DebugScreenshotDetectionLogTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    #expect(debugKeyboardScreenshotNotificationTimes(defaults: defaults).isEmpty)

    appendDebugKeyboardScreenshotNotificationTime(defaults: defaults, receivedAt: Date(timeIntervalSince1970: 10))
    appendDebugKeyboardScreenshotNotificationTime(defaults: defaults, receivedAt: Date(timeIntervalSince1970: 20))
    #expect(debugKeyboardScreenshotNotificationTimes(defaults: defaults) == [Date(timeIntervalSince1970: 10), Date(timeIntervalSince1970: 20)])

    removeDebugKeyboardScreenshotNotificationTimes(defaults: defaults)
    removeDebugKeyboardScreenshotNotificationTimes(defaults: defaults)
    #expect(debugKeyboardScreenshotNotificationTimes(defaults: defaults).isEmpty)
}

/// 本体アプリの状態ごとに、記録に書く名前が違うこと
@Test func debugApplicationStateNameTellsEachStateApart() {
    #expect(debugApplicationStateName(applicationState: .active) == "active")
    #expect(debugApplicationStateName(applicationState: .inactive) == "inactive")
    #expect(debugApplicationStateName(applicationState: .background) == "background")
}

/// logger が控えた出来事の数が count になるまで、10 ミリ秒ずつ待つ。
/// 知らせは main の queue に積まれてから、Darwin notification は端末の通知のサーバーを経てから控えられるため、届けた直後にはまだ控えていない。
/// 2 秒待っても count にならない時はそのまま戻る (呼び出し側の #expect が失敗する)。
/// 200 回 (2 秒): 同じ端末の中で届く通知を待つのに十分長く、届かない時 (二重に控えないことを確かめる待ちを含む) にテストを長く止めない時間として決めた (実測した値ではない)
private func waitUntilRecorded(logger: DebugScreenshotDetectionLogger, count: Int) async {
    for _ in 0..<200 where logger.entries.count < count {
        try? await Task.sleep(for: .milliseconds(10))
    }
}

/// スクリーンショットの検知の控え (DebugScreenshotDetectionLogger) のテスト。
/// どのテストも本体アプリの全体 (UIKit の知らせ) か端末の全体 (Darwin notification) に知らせを届けるため、
/// 別のテストが届けた知らせを控えないよう、1 つずつ順に動かす。
/// 写真ライブラリが変わった知らせを受け取る登録は、テストの処理に差し替える (本物の知らせは、端末の写真を変えないと届かず、テストで起こせない)
@Suite(.serialized) struct DebugScreenshotDetectionLoggerTests {
    /// 控え始める前の知らせは控えないこと。控え始めた時に、写真へのアクセスが許可されていないことを 1 件控えること。
    /// 控え始めた後の、本体アプリへのスクリーンショットの知らせと、キーボードからの Darwin notification を、それぞれの名前と、渡した本体アプリの状態で控えること。
    /// start() を 2 回呼んでも、同じ知らせを 2 件控えないこと
    @Test func debugScreenshotDetectionLoggerRecordsEachNotificationOnceWithApplicationState() async {
        let logger = DebugScreenshotDetectionLogger(
            applicationState: { .background },
            photoLibraryAuthorizationStatus: { .denied },
            registerPhotoLibraryChangeObserver: { _ in }
        )
        NotificationCenter.default.post(name: UIApplication.userDidTakeScreenshotNotification, object: nil)
        #expect(logger.entries.isEmpty)

        logger.start()
        logger.start()
        NotificationCenter.default.post(name: UIApplication.userDidTakeScreenshotNotification, object: nil)
        await waitUntilRecorded(logger: logger, count: 2)
        notify_post(debugKeyboardScreenshotDarwinNotificationName)
        // 4: 二重に控える不具合があれば 4 件以上になるため、4 件になるか、待つ時間の上限まで待つ
        await waitUntilRecorded(logger: logger, count: 4)

        #expect(logger.entries.map(\.name) == ["photo-library-not-authorized", "app-screenshot-notification", "keyboard-screenshot-notification"])
        #expect(logger.entries.map(\.applicationStateName) == ["background", "background", "background"])
    }

    /// 控えを消すと出来事が無くなり、その後の知らせは控え続けること
    @Test func debugScreenshotDetectionLoggerClearRemovesEntriesAndKeepsRecording() async {
        let logger = DebugScreenshotDetectionLogger(
            applicationState: { .active },
            photoLibraryAuthorizationStatus: { .notDetermined },
            registerPhotoLibraryChangeObserver: { _ in }
        )
        logger.start()
        #expect(logger.entries.map(\.name) == ["photo-library-not-authorized"])
        logger.clear()
        #expect(logger.entries.isEmpty)

        NotificationCenter.default.post(name: UIApplication.userDidTakeScreenshotNotification, object: nil)
        await waitUntilRecorded(logger: logger, count: 1)

        #expect(logger.entries.map(\.name) == ["app-screenshot-notification"])
    }

    /// 写真へのアクセスが許可されていない間は、写真ライブラリが変わった知らせを受け取る登録をせず、登録しなかったことを最初の 1 回だけ控えること。
    /// 控え始めた後に許可された時は、次の start() で 1 回だけ登録し、その後の start() では登録し直さないこと
    @Test func debugScreenshotDetectionLoggerRegistersPhotoLibraryObserverOnceAfterAuthorization() {
        var authorizationStatus = PHAuthorizationStatus.notDetermined
        var registeredCount = 0
        let logger = DebugScreenshotDetectionLogger(
            applicationState: { .active },
            photoLibraryAuthorizationStatus: { authorizationStatus },
            registerPhotoLibraryChangeObserver: { _ in registeredCount += 1 }
        )

        logger.start()
        logger.start()
        #expect(registeredCount == 0)
        #expect(logger.entries.map(\.name) == ["photo-library-not-authorized"])

        authorizationStatus = .authorized
        logger.start()
        logger.start()
        #expect(registeredCount == 1)
        #expect(logger.entries.map(\.name) == ["photo-library-not-authorized"])
    }

    /// 写真へのアクセスが、すべての写真に許可されている時も、選んだ写真だけに許可されている時も、控え始めた時に写真ライブラリが変わった知らせを受け取る登録を
    /// 1 回して、登録しなかったことは控えないこと。知らせを受け取ったことを、名前と本体アプリの状態で控えること
    @Test(arguments: [PHAuthorizationStatus.authorized, .limited])
    func debugScreenshotDetectionLoggerRegistersPhotoLibraryObserverWhenAuthorized(authorizationStatus: PHAuthorizationStatus) {
        var registeredCount = 0
        let logger = DebugScreenshotDetectionLogger(
            applicationState: { .background },
            photoLibraryAuthorizationStatus: { authorizationStatus },
            registerPhotoLibraryChangeObserver: { _ in registeredCount += 1 }
        )

        logger.start()
        #expect(registeredCount == 1)
        #expect(logger.entries.isEmpty)

        logger.recordPhotoLibraryChange()
        #expect(logger.entries.map(\.name) == ["photo-library-change"])
        #expect(logger.entries.map(\.applicationStateName) == ["background"])
    }
}
#endif
