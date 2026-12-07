#if DEBUG
import notify
import SwiftUI
import UIKit

/// キーボードの出入りについて本体アプリが受け取った 1 つの出来事の記録。
/// 画面の録画と同じ時刻の出来事を、録画を取り込みの代わりに流す時に一緒に流すために残す (手順は PoppoTests/CaptureVideoSamples/README.md)
nonisolated struct DebugKeyboardSignalLogEntry: Equatable, Sendable {
    /// 出来事の名前。Poppo のキーボードの合図は KeyboardVisibilityEvent の rawValue、
    /// 本体アプリが UIKit から受け取ったキーボードの知らせは debugKeyboardSignalLogHostNotifications の名前
    let name: String
    /// 受け取った時刻
    let receivedAt: Date
}

/// 記録に残す、本体アプリが UIKit から受け取るキーボードの知らせと、記録に書く名前。
/// Poppo のキーボードの合図と別に残すのは、録画の映像と記録の時刻を合わせる目印にするため
/// (キーボードが動き始める映像と、動き始める知らせの時刻を合わせる。Poppo の合図そのものを目印にすると、合図と映像の前後を確かめられない)。
/// 標準のキーボードは Poppo の合図を送らないため、標準のキーボードの出入りの時刻もこの知らせで残す
private let debugKeyboardSignalLogHostNotifications: [(notificationName: Notification.Name, name: String)] = [
    (UIResponder.keyboardWillShowNotification, "host-keyboard-will-show"),
    (UIResponder.keyboardDidShowNotification, "host-keyboard-did-show"),
    (UIResponder.keyboardWillHideNotification, "host-keyboard-will-hide"),
    (UIResponder.keyboardDidHideNotification, "host-keyboard-did-hide"),
]

/// キーボードの出入りの出来事を、受け取った順に時刻付きで控える。開発者メニューを開いた時から控え始める。
/// 合図の受け取りの登録 (notify_register_dispatch の token と NotificationCenter の observer) を持ち続けるため class にしている。
/// 診断の記録 (KeyboardVisibilityRecorder) と別に登録するのは、診断の記録が回数と最後の時刻だけを持ち、出来事ごとの時刻を持たないため
@Observable
final class DebugKeyboardSignalLogger {
    /// 控えた出来事。受け取った順。アプリを終了すると消える
    private(set) var entries: [DebugKeyboardSignalLogEntry] = []
    /// Poppo のキーボードの合図の受け取りの登録の token。控え始めていない間は空
    private var notifyTokens: [Int32] = []
    /// UIKit のキーボードの知らせの受け取りの登録。控え始めていない間は空
    private var notificationObservers: [any NSObjectProtocol] = []

    /// 出来事を控え始める。既に控え始めている時は何もしない (同じ出来事を 2 回控えないため)。登録できなかった合図は控えず、エラーにもしない
    func start() {
        guard notifyTokens.isEmpty, notificationObservers.isEmpty else {
            return
        }
        notifyTokens = KeyboardVisibilityEvent.allCases.compactMap { keyboardVisibilityEvent in
            var notifyToken: Int32 = 0
            // UInt32(...): notify_register_dispatch は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
            return notify_register_dispatch(keyboardVisibilityEvent.darwinNotificationName, &notifyToken, DispatchQueue.main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.record(name: keyboardVisibilityEvent.rawValue)
                }
            } == UInt32(NOTIFY_STATUS_OK) ? notifyToken : nil
        }
        notificationObservers = debugKeyboardSignalLogHostNotifications.map { hostNotification in
            NotificationCenter.default.addObserver(forName: hostNotification.notificationName, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.record(name: hostNotification.name)
                }
            }
        }
    }

    /// 控えた出来事をすべて消す。控えていない時に実行しても何も起きない。受け取りの登録は残し、この後の出来事は控え続ける
    func clear() {
        entries = []
    }

    /// name の出来事を今の時刻に受け取ったものとして控える
    private func record(name: String) {
        entries.append(DebugKeyboardSignalLogEntry(name: name, receivedAt: Date()))
    }
}

/// 本体アプリで 1 つだけ使う、キーボードの出入りの出来事の控え。開発者メニューと、控えを見る画面が同じものを使う
let debugKeyboardSignalLogger = DebugKeyboardSignalLogger()

/// 控えた出来事 (entries) を、1 行に 1 つ「名前 時刻」の形で並べた文を返す。時刻は 1970-01-01 からの秒で、小数第 3 位まで。
/// 録画の映像の時刻と合わせるための数として読むため、日付の形にしない
nonisolated func debugKeyboardSignalLogText(entries: [DebugKeyboardSignalLogEntry]) -> String {
    entries.map { "\($0.name) \(String(format: "%.3f", $0.receivedAt.timeIntervalSince1970))" }.joined(separator: "\n")
}

/// 開発者メニューの、キーボードの出入りの出来事の控えを見る画面。控えた出来事を文として出し、消す操作を置く
struct DebugKeyboardSignalLogView: View {
    var body: some View {
        List {
            Section {
                Button {
                    debugKeyboardSignalLogger.clear()
                } label: {
                    Text(verbatim: "控えを消す")
                }
                .accessibilityIdentifier("debug_keyboard_signal_log_clear")
                LabeledContent {
                    Text(verbatim: "\(debugKeyboardSignalLogger.entries.count)")
                } label: {
                    Text(verbatim: "控えた出来事の数")
                }
                .accessibilityIdentifier("debug_keyboard_signal_log_count")
                Text(verbatim: debugKeyboardSignalLogText(entries: debugKeyboardSignalLogger.entries))
                    .font(.caption.monospaced())
                    .accessibilityIdentifier("debug_keyboard_signal_log")
            } footer: {
                Text(verbatim: "開発者メニューを開いた時から、Poppo のキーボードの合図 (appeared・shown・disappeared) と、本体アプリが受け取ったキーボードの知らせ (host- で始まる名前) を、受け取った順に時刻 (1970-01-01 からの秒) と並べる。画面を録画する前に消し、録画した後にここの文を写して、録画と一緒に流す (手順は PoppoTests/CaptureVideoSamples/README.md)")
            }
        }
        .navigationTitle(Text(verbatim: "キーボードの出来事の控え"))
    }
}
#endif
