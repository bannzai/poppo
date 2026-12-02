import Foundation
import notify

/// キーボードの出入りの合図 1 種類 (出た・出ている・引っ込んだのどれか) を、本体アプリが受け取った記録
struct KeyboardVisibilityEventDiagnostics: Codable, Equatable {
    /// 受け取った回数
    var receivedCount = 0
    /// 最後に受け取った時刻。一度も受け取っていない時は nil
    var lastReceivedAt: Date?
}

/// キーボードが画面を覆う範囲の合図を、本体アプリが受け取った記録。
/// 実機では診断の記録だけが手がかりのため、合図が届かないのか、届いたが値を読めないのかを見分けられる形で残す
struct KeyboardCoverageDiagnostics: Codable, Equatable {
    /// 受け取った回数
    var receivedCount = 0
    /// 最後に受け取った時刻
    var lastReceivedAt: Date?
    /// 最後に受け取った時に、Darwin notification の状態の値を読んだ notify_get_state の結果の status。NOTIFY_STATUS_OK (0) なら読めた
    var lastReadStatus: UInt32?
    /// 最後に受け取った時に読んだ状態の値 (64 bit)。読めなかった時は nil
    var lastState: UInt64?
    /// 受け取った合図のうち、キーボードが状態の値を置けなかった合図の回数
    var stateNotSetCount = 0

    /// lastState から取り出した覆う範囲。読めなかった時と、状態の値が 0 (キーボードが一度も値を置いていない) の時と、
    /// 最後に受け取った合図が、キーボードが値を置けなかった合図だった時は nil
    var lastCoverage: KeyboardCoverage? {
        lastState.flatMap { KeyboardCoverage(packedState: $0) }
    }

    /// 最後に受け取った合図が、キーボードが状態の値を置けなかった合図か。
    /// 置けなかった合図では状態の値を読まないため、受け取った記録があって読み取りの結果が無いことで表す
    var lastStateWasNotSet: Bool {
        receivedCount > 0 && lastReadStatus == nil
    }

    /// 覆う範囲の合図を date に受け取り、状態の値を読んだ結果が readStatus と state (読めなかった時は nil) だったことを記録する
    mutating func record(date: Date, readStatus: UInt32, state: UInt64?) {
        receivedCount += 1
        lastReceivedAt = date
        lastReadStatus = readStatus
        lastState = state
    }

    /// キーボードが状態の値を置けなかった合図を date に受け取ったことを記録する。前に読んだ値は今回の値ではないため消す
    mutating func recordStateNotSet(date: Date) {
        receivedCount += 1
        lastReceivedAt = date
        lastReadStatus = nil
        lastState = nil
        stateNotSetCount += 1
    }
}

/// キーボードの出入りの診断の記録。Poppo のキーボードが出た・出ている・引っ込んだ合図を、本体アプリが何回・最後にいつ受け取ったかを残す。
/// 実機で「本体アプリが背面にいる間も、キーボードの出入りを知れるか」を確かめるために使う。
/// 取り込みの診断の記録 (ScreenCaptureDiagnostics) と違い、取り込みを始めても消さない (取り込みの前に、本体アプリの入力欄で出入りを確かめるため)
struct KeyboardVisibilityDiagnostics: Codable, Equatable {
    /// キーボードが出た合図の記録
    var appeared = KeyboardVisibilityEventDiagnostics()
    /// キーボードが出ている合図 (出ている間、一定の間隔で届く) の記録。一度も受け取っていない時は nil
    /// (Optional にしているのは、この記録を足す前に保存した記録のファイルを読めるようにするため)
    var shown: KeyboardVisibilityEventDiagnostics?
    /// キーボードが引っ込んだ合図の記録
    var disappeared = KeyboardVisibilityEventDiagnostics()
    /// キーボードが画面を覆う範囲の合図の記録。一度も受け取っていない時は nil
    /// (Optional にしているのは、この記録を足す前に保存した記録のファイルを読めるようにするため)
    var coverage: KeyboardCoverageDiagnostics?

    /// keyboardVisibilityEvent の合図を date に受け取ったことを記録する
    mutating func record(keyboardVisibilityEvent: KeyboardVisibilityEvent, date: Date) {
        switch keyboardVisibilityEvent {
        case .appeared:
            appeared.receivedCount += 1
            appeared.lastReceivedAt = date
        case .shown:
            // 一度も受け取っていない時 (nil) は、受け取った回数 0 の記録から数え始める
            var shownDiagnostics = shown ?? KeyboardVisibilityEventDiagnostics()
            shownDiagnostics.receivedCount += 1
            shownDiagnostics.lastReceivedAt = date
            shown = shownDiagnostics
        case .disappeared:
            disappeared.receivedCount += 1
            disappeared.lastReceivedAt = date
        }
    }
}

/// キーボードの出入りの診断の記録を fileURL に保存する。前に保存した記録は上書きされる。
/// 置く場所のディレクトリが無ければ作る。書き込めない時はエラーを投げる
func save(keyboardVisibilityDiagnostics: KeyboardVisibilityDiagnostics, fileURL: URL) throws {
    try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(keyboardVisibilityDiagnostics).write(to: fileURL, options: .atomic)
}

/// fileURL に保存してあるキーボードの出入りの診断の記録を返す。保存していない時と、記録として読めない中身の時は nil を返す
func loadKeyboardVisibilityDiagnostics(fileURL: URL) -> KeyboardVisibilityDiagnostics? {
    (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(KeyboardVisibilityDiagnostics.self, from: $0) }
}

/// キーボードの出入りの診断の記録を置くファイルの場所を返す。診断の記録は DEBUG ビルドでだけ保存するため、それ以外のビルドでは nil を返す
func keyboardVisibilityDiagnosticsFileURL() -> URL? {
    #if DEBUG
    return URL.applicationSupportDirectory.appending(path: "keyboard-visibility-diagnostics.json")
    #else
    return nil
    #endif
}

/// キーボードから届く出入りの合図を受け取り、診断の記録に足して保存し、onKeyboardVisibilityEvent に渡す。開発者メニューはこれの diagnostics を表示する。
/// 合図の受け取りの登録 (notify_register_dispatch の token) を持ち続けるため class にしている
@Observable
final class KeyboardVisibilityRecorder {
    /// 今までに受け取った合図の記録。作った時に fileURL から読み、合図を受け取るたびに増やす
    private(set) var diagnostics: KeyboardVisibilityDiagnostics
    /// 直前の記録の保存が失敗した時のエラーの説明。成功した時と、まだ保存していない時は nil
    private(set) var saveFailureDescription: String?

    /// 記録を置くファイルの場所。nil の時は保存せず、画面に出す記録だけを増やす
    private let fileURL: URL?
    /// 合図の種類ごとの Darwin notification の名前を返す
    private let notificationName: (KeyboardVisibilityEvent) -> String
    /// 覆う範囲の合図の Darwin notification の名前
    private let coverageNotificationName: String
    /// キーボードが状態の値を置けなかった合図の Darwin notification の名前
    private let coverageStateNotSetNotificationName: String
    /// 今の時刻を返す
    private let now: () -> Date
    /// 合図の受け取りの登録の token。受け取りを始めていない間は空
    private var notifyTokens: [Int32] = []
    /// 出入りの合図を受け取るたびに、その種類を渡して呼ぶ処理。本体アプリは、取り込んだ画面の読み取りを止める・再開するのに使う。
    /// 診断の記録 (保存は DEBUG ビルドだけ) と違い、どのビルドでも呼ぶ
    @ObservationIgnored var onKeyboardVisibilityEvent: ((KeyboardVisibilityEvent) -> Void)?

    /// fileURL は記録を置く場所 (nil なら保存しない)、notificationName は合図の種類ごとの Darwin notification の名前、
    /// coverageNotificationName は覆う範囲の合図の Darwin notification の名前、
    /// coverageStateNotSetNotificationName はキーボードが状態の値を置けなかった合図の Darwin notification の名前、now は今の時刻を返す処理。
    /// 前に保存した記録が fileURL にあれば、それを続きから数える
    init(
        fileURL: URL?,
        notificationName: @escaping (KeyboardVisibilityEvent) -> String,
        coverageNotificationName: String,
        coverageStateNotSetNotificationName: String,
        now: @escaping () -> Date
    ) {
        self.fileURL = fileURL
        self.notificationName = notificationName
        self.coverageNotificationName = coverageNotificationName
        self.coverageStateNotSetNotificationName = coverageStateNotSetNotificationName
        self.now = now
        // 空の記録: 保存した記録が無いのは、まだ 1 回も合図を受け取っていないことを表すため
        diagnostics = fileURL.flatMap { loadKeyboardVisibilityDiagnostics(fileURL: $0) } ?? KeyboardVisibilityDiagnostics()
    }

    /// keyboardVisibilityEvent の合図を今の時刻に受け取ったことを記録に足し、fileURL があれば保存し、onKeyboardVisibilityEvent に渡す。
    /// 保存できなかった時は、エラーの説明を saveFailureDescription に入れる (記録は増やしたまま。onKeyboardVisibilityEvent にも渡す)
    func record(keyboardVisibilityEvent: KeyboardVisibilityEvent) {
        diagnostics.record(keyboardVisibilityEvent: keyboardVisibilityEvent, date: now())
        saveDiagnostics()
        onKeyboardVisibilityEvent?(keyboardVisibilityEvent)
    }

    /// 覆う範囲の合図を今の時刻に受け取り、状態の値を読んだ結果が readStatus と state (読めなかった時は nil) だったことを記録に足し、fileURL があれば保存する
    func recordCoverage(readStatus: UInt32, state: UInt64?) {
        // 一度も受け取っていない時 (nil) は、受け取った回数 0 の記録から数え始める
        var coverageDiagnostics = diagnostics.coverage ?? KeyboardCoverageDiagnostics()
        coverageDiagnostics.record(date: now(), readStatus: readStatus, state: state)
        diagnostics.coverage = coverageDiagnostics
        saveDiagnostics()
    }

    /// キーボードが状態の値を置けなかった合図を今の時刻に受け取ったことを記録に足し、fileURL があれば保存する
    func recordCoverageStateNotSet() {
        // 一度も受け取っていない時 (nil) は、受け取った回数 0 の記録から数え始める
        var coverageDiagnostics = diagnostics.coverage ?? KeyboardCoverageDiagnostics()
        coverageDiagnostics.recordStateNotSet(date: now())
        diagnostics.coverage = coverageDiagnostics
        saveDiagnostics()
    }

    /// 今の記録を fileURL に保存する。fileURL が nil の時は何もしない。
    /// 保存できなかった時は、エラーの説明を saveFailureDescription に入れる (記録は増やしたまま)
    private func saveDiagnostics() {
        guard let fileURL else {
            return
        }
        do {
            try save(keyboardVisibilityDiagnostics: diagnostics, fileURL: fileURL)
            saveFailureDescription = nil
        } catch {
            saveFailureDescription = error.localizedDescription
        }
    }

    /// 合図の受け取りを始める。合図は main queue で受け取って記録する。
    /// 既に始めている時は何もしない (同じ合図を 2 回数えないため)。登録できなかった合図は受け取らず、エラーにもしない
    func startReceivingSignals() {
        guard notifyTokens.isEmpty else {
            return
        }
        for keyboardVisibilityEvent in KeyboardVisibilityEvent.allCases {
            var notifyToken: Int32 = 0
            // status: 式を if の条件に畳むと、条件の中の closure を swift-format の lint が通さないため変数に置く
            let status = notify_register_dispatch(notificationName(keyboardVisibilityEvent), &notifyToken, DispatchQueue.main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.record(keyboardVisibilityEvent: keyboardVisibilityEvent)
                }
            }
            // UInt32(...): notify_register_dispatch は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
            if status == UInt32(NOTIFY_STATUS_OK) {
                notifyTokens.append(notifyToken)
            }
        }
        var coverageNotifyToken: Int32 = 0
        // status: 上の合図の登録と同じ理由で変数に置く
        let coverageStatus = notify_register_dispatch(coverageNotificationName, &coverageNotifyToken, DispatchQueue.main) { [weak self] notifyToken in
            var state: UInt64 = 0
            let readStatus = notify_get_state(notifyToken, &state)
            MainActor.assumeIsolated {
                self?.recordCoverage(readStatus: readStatus, state: readStatus == UInt32(NOTIFY_STATUS_OK) ? state : nil)
            }
        }
        if coverageStatus == UInt32(NOTIFY_STATUS_OK) {
            notifyTokens.append(coverageNotifyToken)
        }
        var coverageStateNotSetNotifyToken: Int32 = 0
        // status: 上の合図の登録と同じ理由で変数に置く
        let coverageStateNotSetStatus = notify_register_dispatch(
            coverageStateNotSetNotificationName,
            &coverageStateNotSetNotifyToken,
            DispatchQueue.main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.recordCoverageStateNotSet()
            }
        }
        if coverageStateNotSetStatus == UInt32(NOTIFY_STATUS_OK) {
            notifyTokens.append(coverageStateNotSetNotifyToken)
        }
    }

    /// 合図の受け取りをやめる。受け取りを始めていない時は何もしない
    func stopReceivingSignals() {
        for notifyToken in notifyTokens {
            notify_cancel(notifyToken)
        }
        notifyTokens = []
    }
}
