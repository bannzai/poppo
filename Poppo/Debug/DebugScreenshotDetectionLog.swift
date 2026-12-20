#if DEBUG
import notify
import Photos
import SwiftUI
import UIKit

/// スクリーンショットを撮ったことを本体アプリが知った 1 つの出来事の記録。
/// キーボードを出している状態で撮ったスクリーンショットを、どの経路で検知できるかを実機で測るために残す
/// ( https://github.com/bannzai/poppo/issues/159#issuecomment-7884434187 )
nonisolated struct DebugScreenshotDetectionLogEntry: Equatable, Sendable {
    /// 出来事の名前 (DebugScreenshotDetectionEvent の rawValue)
    let name: String
    /// 受け取った時の本体アプリの状態 (debugApplicationStateName(applicationState:) の名前)。背面で受け取れたかを読むために残す
    let applicationStateName: String
    /// 受け取った時刻
    let receivedAt: Date
}

/// スクリーンショットを撮ったことを本体アプリが知る経路
nonisolated enum DebugScreenshotDetectionEvent: String, CaseIterable {
    /// 本体アプリが、スクリーンショットを撮った知らせ (UIApplication.userDidTakeScreenshotNotification) を受け取った
    case appScreenshotNotification = "app-screenshot-notification"
    /// キーボード拡張が同じ知らせを受け取り、本体アプリへ Darwin notification (debugKeyboardScreenshotDarwinNotificationName) で知らせた
    case keyboardScreenshotNotification = "keyboard-screenshot-notification"
    /// 写真ライブラリが変わった知らせ (PHPhotoLibraryChangeObserver) を受け取った。スクリーンショットの保存のほか、写真の追加・削除でも届く
    case photoLibraryChange = "photo-library-change"
    /// 写真へのアクセスが許可されておらず、写真ライブラリが変わった知らせを受け取る登録をしなかった
    case photoLibraryNotAuthorized = "photo-library-not-authorized"
}

/// 本体アプリの状態 (applicationState) の、記録に書く名前を返す
nonisolated func debugApplicationStateName(applicationState: UIApplication.State) -> String {
    switch applicationState {
    case .active:
        return "active"
    case .inactive:
        return "inactive"
    case .background:
        return "background"
    @unknown default:
        return "unknown"
    }
}

/// スクリーンショットを撮ったことを本体アプリが知った出来事を、受け取った順に時刻と本体アプリの状態を付けて控える。
/// 本体アプリを起動した時から控え始め、本体アプリの画面の状態が変わるたびに start() を呼び直す
/// (起動した後に写真へのアクセスが許可された時に、写真ライブラリが変わった知らせを受け取り始めるため)
/// (取り込み中は本体アプリが背面にいて、開発者メニューを開いてから控え始めるのでは、背面で受け取れるかを測れないため)。
/// 受け取りの登録 (NotificationCenter の observer・notify_register_dispatch の token・写真ライブラリの observer) を持ち続けるため class にし、
/// PHPhotoLibraryChangeObserver が NSObjectProtocol を求めるため NSObject を継ぐ
@Observable
final class DebugScreenshotDetectionLogger: NSObject, PHPhotoLibraryChangeObserver {
    /// 控えた出来事。受け取った順。アプリを終了すると消える
    private(set) var entries: [DebugScreenshotDetectionLogEntry] = []
    /// 控え始めたか。控え始めた後の start() で、同じ知らせを 2 回控える登録をしないために持つ
    private var isStarted = false
    /// 本体アプリが受け取るスクリーンショットの知らせの登録。控え始めていない間は nil
    private var screenshotNotificationObserver: (any NSObjectProtocol)?
    /// キーボード拡張からの Darwin notification の受け取りの登録の token。控え始めていない間と、登録できなかった時は nil
    private var keyboardScreenshotNotifyToken: Int32?
    /// 本体アプリの今の状態を返す処理。出来事に付けて控える
    private let applicationState: @MainActor () -> UIApplication.State
    /// 写真ライブラリが変わった知らせを受け取る登録をしたか。許可された後の start() で 1 回だけ登録するために持つ
    private var isPhotoLibraryChangeObserverRegistered = false
    /// 写真へのアクセスの今の許可の状態を返す処理。許可されている時だけ、写真ライブラリが変わった知らせを受け取る登録をする
    private let photoLibraryAuthorizationStatus: () -> PHAuthorizationStatus
    /// 写真ライブラリが変わった知らせを受け取る登録をする処理。受け取る observer (この logger) を渡して呼ぶ
    private let registerPhotoLibraryChangeObserver: (any PHPhotoLibraryChangeObserver) -> Void

    /// applicationState は本体アプリの今の状態を返す処理、photoLibraryAuthorizationStatus は写真へのアクセスの今の許可の状態を返す処理、
    /// registerPhotoLibraryChangeObserver は写真ライブラリが変わった知らせを受け取る登録をする処理 (受け取る observer を渡して呼ぶ)
    init(
        applicationState: @escaping @MainActor () -> UIApplication.State,
        photoLibraryAuthorizationStatus: @escaping () -> PHAuthorizationStatus,
        registerPhotoLibraryChangeObserver: @escaping (any PHPhotoLibraryChangeObserver) -> Void
    ) {
        self.applicationState = applicationState
        self.photoLibraryAuthorizationStatus = photoLibraryAuthorizationStatus
        self.registerPhotoLibraryChangeObserver = registerPhotoLibraryChangeObserver
    }

    /// 出来事を控え始める。スクリーンショットの知らせとキーボードからの知らせの受け取りは、最初の 1 回だけ登録する (同じ出来事を 2 回控えないため)。
    /// 登録できなかった経路は控えず、エラーにもしない。
    /// 写真ライブラリが変わった知らせは、呼ばれるたびに許可の状態を確かめ、許可されていて、まだ登録していない時に登録する
    /// (起動した後に許可された時に受け取り始めるため)。許可されていない時は、許可を求めず (測定のために許可の画面を出さないため)、
    /// 最初の 1 回だけ、登録しなかったことを 1 件控える
    func start() {
        registerPhotoLibraryChangeObserverIfAuthorized(isFirstStart: !isStarted)
        guard !isStarted else {
            return
        }
        isStarted = true
        screenshotNotificationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.userDidTakeScreenshotNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.record(event: .appScreenshotNotification)
            }
        }
        var notifyToken: Int32 = 0
        // UInt32(...): notify_register_dispatch は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
        if notify_register_dispatch(
            debugKeyboardScreenshotDarwinNotificationName, &notifyToken, DispatchQueue.main,
            { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.record(event: .keyboardScreenshotNotification)
                }
            }) == UInt32(NOTIFY_STATUS_OK)
        {
            keyboardScreenshotNotifyToken = notifyToken
        }
    }

    /// 写真へのアクセスが許可されていて、まだ登録していない時に、写真ライブラリが変わった知らせを受け取る登録をする。
    /// 許可されていない時は登録せず、isFirstStart (最初の start() か) が true の時だけ、登録しなかったことを 1 件控える
    private func registerPhotoLibraryChangeObserverIfAuthorized(isFirstStart: Bool) {
        switch screenshotAccess(authorizationStatus: photoLibraryAuthorizationStatus()) {
        case .allowed, .limited:
            guard !isPhotoLibraryChangeObserverRegistered else {
                return
            }
            isPhotoLibraryChangeObserverRegistered = true
            registerPhotoLibraryChangeObserver(self)
        case .notRequested, .denied:
            if isFirstStart {
                record(event: .photoLibraryNotAuthorized)
            }
        }
    }

    /// 控えた出来事をすべて消す。控えていない時に実行しても何も起きない。受け取りの登録は残し、この後の出来事は控え続ける
    func clear() {
        entries = []
    }

    /// 写真ライブラリが変わった時に、写真ライブラリが決めた queue で呼ばれる (PHPhotoLibraryChangeObserver)。main へ移して控える
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in
            recordPhotoLibraryChange()
        }
    }

    /// 写真ライブラリが変わった知らせを受け取ったことを控える。photoLibraryDidChange が main へ移してから呼ぶ
    func recordPhotoLibraryChange() {
        record(event: .photoLibraryChange)
    }

    /// event の出来事を、今の時刻と本体アプリの今の状態で受け取ったものとして控える
    @MainActor
    private func record(event: DebugScreenshotDetectionEvent) {
        entries.append(
            DebugScreenshotDetectionLogEntry(name: event.rawValue, applicationStateName: debugApplicationStateName(applicationState: applicationState()), receivedAt: Date())
        )
    }
}

/// 本体アプリで 1 つだけ使う、スクリーンショットを撮ったことを知った出来事の控え。起動した時に控え始め (PoppoApp)、開発者メニューの画面が同じものを見る
@MainActor let debugScreenshotDetectionLogger = DebugScreenshotDetectionLogger(
    applicationState: { UIApplication.shared.applicationState },
    photoLibraryAuthorizationStatus: { PHPhotoLibrary.authorizationStatus(for: .readWrite) },
    registerPhotoLibraryChangeObserver: { PHPhotoLibrary.shared().register($0) }
)

/// 控えた出来事 (entries) を、1 行に 1 つ「名前 本体アプリの状態 時刻」の形で並べた文を返す。時刻は 1970-01-01 からの秒で、小数第 3 位まで
nonisolated func debugScreenshotDetectionLogText(entries: [DebugScreenshotDetectionLogEntry]) -> String {
    entries.map { "\($0.name) \($0.applicationStateName) \(String(format: "%.3f", $0.receivedAt.timeIntervalSince1970))" }.joined(separator: "\n")
}

/// 開発者メニューの、スクリーンショットを撮ったことを知った出来事の控えを見る画面。控えた出来事を文として出し、消す操作を置く
struct DebugScreenshotDetectionLogView: View {
    /// キーボード拡張が App Group の共有の設定に残した、知らせを受け取った時刻。画面を開いた時と「控えを消す」を押した時に読み直す
    @State private var keyboardNotificationTimes: [Date] = []

    var body: some View {
        List {
            Section {
                Button {
                    debugScreenshotDetectionLogger.clear()
                    if let defaults = UserDefaults(suiteName: appGroupIdentifier) {
                        removeDebugKeyboardScreenshotNotificationTimes(defaults: defaults)
                    }
                    keyboardNotificationTimes = []
                } label: {
                    Text(verbatim: "控えを消す")
                }
                .accessibilityIdentifier("debug_screenshot_detection_log_clear")
                LabeledContent {
                    Text(verbatim: "\(debugScreenshotDetectionLogger.entries.count)")
                } label: {
                    Text(verbatim: "控えた出来事の数")
                }
                .accessibilityIdentifier("debug_screenshot_detection_log_count")
                Text(verbatim: debugScreenshotDetectionLogText(entries: debugScreenshotDetectionLogger.entries))
                    .font(.caption.monospaced())
                    .accessibilityIdentifier("debug_screenshot_detection_log")
            } footer: {
                Text(
                    verbatim:
                        "本体アプリを起動した時から、スクリーンショットを撮ったことを知った出来事を、受け取った順に「名前 本体アプリの状態 時刻 (1970-01-01 からの秒)」で並べる。\(DebugScreenshotDetectionEvent.appScreenshotNotification.rawValue) は本体アプリが受け取った知らせ、\(DebugScreenshotDetectionEvent.keyboardScreenshotNotification.rawValue) は Poppo のキーボードが受け取って本体アプリへ送った知らせ、\(DebugScreenshotDetectionEvent.photoLibraryChange.rawValue) は写真ライブラリが変わった知らせ (写真の追加・削除でも届く)。本体アプリの状態が \(debugApplicationStateName(applicationState: .background)) の行は、背面で受け取れたことを表す"
                )
            }
            Section {
                LabeledContent {
                    Text(verbatim: "\(keyboardNotificationTimes.count)")
                } label: {
                    Text(verbatim: "キーボードが受け取った知らせの数")
                }
                .accessibilityIdentifier("debug_screenshot_detection_keyboard_count")
                Text(verbatim: keyboardNotificationTimes.map { String(format: "%.3f", $0.timeIntervalSince1970) }.joined(separator: "\n"))
                    .font(.caption.monospaced())
                    .accessibilityIdentifier("debug_screenshot_detection_keyboard_times")
            } footer: {
                Text(
                    verbatim:
                        "Poppo のキーボードがスクリーンショットの知らせを受け取った時刻 (1970-01-01 からの秒)。キーボードが共有の設定に残したもので、本体アプリへの知らせが届かなくても、本体アプリを終了しても残る (フルアクセスが無い時は残らない)。この画面を開いた時に読む"
                )
            }
        }
        .navigationTitle(Text(verbatim: "スクリーンショットの検知の控え"))
        .onAppear {
            keyboardNotificationTimes = UserDefaults(suiteName: appGroupIdentifier).map { debugKeyboardScreenshotNotificationTimes(defaults: $0) } ?? []
        }
    }
}
#endif
