import SwiftUI
import UIKit
import notify

/// カスタムキーボードの入口。本体アプリが保存した読み取り結果を出す画面を載せ、返信案のタップを入力欄への入力につなぐ
final class KeyboardViewController: UIInputViewController {
    /// キーボードの画面を載せている controller。viewDidLoad で作るまでは nil
    private var hostingController: UIHostingController<KeyboardView>?
    /// 覆う範囲を渡す Darwin notification の状態の値を置くための token。最初に送る時に 1 回だけ登録する。登録できなかった時は nil のまま
    private var keyboardCoverageNotifyToken: Int32?
    /// システムから読んだ、切り替えるキーの要否と画面の高さ。キーボードの画面 (KeyboardView) が監視する
    private let keyboardSystemState = KeyboardSystemState()
    /// 返信の指示を書く画面を出しているかの状態。向きを変えて作り直された時は、前の controller の書いている途中の指示を引き継ぐ
    private let replyGuidanceEditing = KeyboardReplyGuidanceEditing.takingOverPrevious(now: .now)
    /// 測った覆う範囲を送るかを、view の出入りの時点ごとに決める状態。同じ値を送り直さないために持つ
    private var keyboardCoverageSignalGate = KeyboardCoverageSignalGate()
    /// keyboardShownSignalInterval 秒ごとに、出入りの合図を決める状態 (keyboardVisibilitySignalGate) に .tick を渡す timer。
    /// viewWillAppear で作り、viewDidDisappear で止める。画面に出ない表示の間も動くが、出ている合図 (KeyboardVisibilityEvent.shown) を送るのは画面に出ている時だけ。
    /// viewWillAppear より前と viewDidDisappear の後は nil
    private var keyboardShownSignalTimer: Timer?
    /// 出入りの合図のうち何を送るかを、view の出入りの時点ごとに決める状態。画面に出ていない間は appeared・shown を送らないために持つ
    private var keyboardVisibilitySignalGate = KeyboardVisibilitySignalGate()
    /// 翻訳の頼みの番号を状態の値に載せるための、Darwin notification の状態の token。まだ頼んでいない間は nil
    private var translationRequestNotifyToken: Int32?
    /// 選ばれているチャットを状態の値に載せるための、Darwin notification の状態の token。まだ頼んでいない間は nil
    private var selectedChatNotifyToken: Int32?
    /// 選ばれている画面を状態の値に載せるための、Darwin notification の状態の token。まだ頼んでいない間は nil
    private var selectedScreensNotifyToken: Int32?
    /// 頼みの結果として見たものを状態の値に載せるための、Darwin notification の状態の token。まだ知らせていない間と、登録できなかった時は nil
    private var translationOutcomeNotifyToken: Int32?
    /// 画面に訳文を重ねた画像の頼み (keyboardScreenTranslationOverlayRequestDarwinNotificationName) の状態の値を置くための token。登録していない間は nil
    private var screenTranslationOverlayRequestNotifyToken: Int32?
    /// 画面の訳す範囲を動かした知らせ (keyboardScreenCropRangeRequestDarwinNotificationName) の状態の値を置くための token。登録していない間は nil
    private var screenCropRangeRequestNotifyToken: Int32?
    #if DEBUG
    /// 頼みを本体アプリへ送れなかった時に、送る手順のどれが失敗したかの文 (translationRequestFailureDiagnosisText) を出す label。
    /// 開発者メニューのあるビルドのキーボードの下端に重ねる。送れなかった頼みがまだ無い間は nil
    private var translationRequestDiagnosisLabel: UILabel?
    /// スクリーンショットを撮った知らせ (UIApplication.userDidTakeScreenshotNotification) の受け取りの登録。
    /// キーボードを出している状態で撮ったスクリーンショットをキーボード拡張が検知できるかを、実機で測るために登録する
    /// ( https://github.com/bannzai/poppo/issues/159#issuecomment-7884434187 )。画面を読み込む前は nil
    private var screenshotNotificationObserver: (any NSObjectProtocol)?
    /// このキーボードが受け取った、スクリーンショットを撮った知らせの数
    private var screenshotNotificationCount = 0
    /// 受け取ったスクリーンショットの知らせの数を出す label。開発者メニューのあるビルドのキーボードの上端に重ねる。まだ 1 つも受け取っていない間は nil
    private var screenshotNotificationLabel: UILabel?
    #endif

    override func viewDidLoad() {
        super.viewDidLoad()

        let hosting = UIHostingController(rootView: keyboardView())
        // 中身の高さが変わった時 (利用者が板の高さを切り替えた時) に、キーボードの高さを中身に合わせ直させる。
        // 設定しないと、開いたまま中身だけが高くなり、上の段がキーボードの外にはみ出して見えなくなる (2026-12-31 に iOS 27.0 の simulator で確かめた)
        hosting.sizingOptions = .intrinsicContentSize
        addChild(hosting)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        hosting.view.backgroundColor = .clear
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        hosting.didMove(toParent: self)
        hostingController = hosting
        #if DEBUG
        // assumeIsolated: queue に main を渡すため、block は main thread で呼ばれる
        screenshotNotificationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.userDidTakeScreenshotNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.recordScreenshotNotification()
            }
        }
        #endif
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateKeyboardSystemState()
        postKeyboardVisibilitySignalIfNeeded(moment: .willAppear)
        postKeyboardCoverageIfNeeded(moment: .willAppear)
        keyboardShownSignalTimer?.invalidate()
        // assumeIsolated: timer を main の run loop に置くため、block は main thread で呼ばれる
        let keyboardShownSignalTimer = Timer(timeInterval: keyboardShownSignalInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.postKeyboardVisibilitySignalIfNeeded(moment: .tick)
            }
        }
        // .common: 既定のモードだけに置くと、キーボードの中の一覧を指で動かしている間 (run loop が tracking のモード) は呼ばれず、
        // 出ている合図が途絶えて、本体アプリの診断の記録にキーボードが引っ込んだように残るため
        RunLoop.main.add(keyboardShownSignalTimer, forMode: .common)
        self.keyboardShownSignalTimer = keyboardShownSignalTimer
    }

    // isolated: MainActor の上にある、この controller が持つ Darwin notification の token と keyboardShownSignalTimer を読むため。token は整数で ARC では解除されないため、作り直された時に登録を残さない。
    // timer は run loop が持ち続けるため、止めないと解放された後も動き続ける
    isolated deinit {
        if let keyboardCoverageNotifyToken {
            notify_cancel(keyboardCoverageNotifyToken)
        }
        if let translationRequestNotifyToken {
            notify_cancel(translationRequestNotifyToken)
        }
        if let selectedChatNotifyToken {
            notify_cancel(selectedChatNotifyToken)
        }
        if let selectedScreensNotifyToken {
            notify_cancel(selectedScreensNotifyToken)
        }
        if let translationOutcomeNotifyToken {
            notify_cancel(translationOutcomeNotifyToken)
        }
        if let screenTranslationOverlayRequestNotifyToken {
            notify_cancel(screenTranslationOverlayRequestNotifyToken)
        }
        if let screenCropRangeRequestNotifyToken {
            notify_cancel(screenCropRangeRequestNotifyToken)
        }
        keyboardShownSignalTimer?.invalidate()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        postKeyboardVisibilitySignalIfNeeded(moment: .didAppear)
        postKeyboardCoverageIfNeeded(moment: .didAppear)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        replyGuidanceEditing.keyboardWillDisappear(now: .now)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        keyboardShownSignalTimer?.invalidate()
        keyboardShownSignalTimer = nil
        postKeyboardVisibilitySignalIfNeeded(moment: .didDisappear)
        postKeyboardCoverageIfNeeded(moment: .didDisappear)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        postKeyboardVisibilitySignalIfNeeded(moment: .layout)
        postKeyboardCoverageIfNeeded(moment: .layout)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // needsInputModeSwitchKey と画面の高さをレイアウトのたびに読み直す。Xcode のキーボードのテンプレート
        // (Custom Keyboard Extension の KeyboardViewController.swift) が needsInputModeSwitchKey を viewWillLayoutSubviews で読んでいるのに合わせた
        updateKeyboardSystemState()
    }

    /// 今の needsInputModeSwitchKey と画面の高さを読み、キーボードの画面が監視している状態 (keyboardSystemState) に渡す
    private func updateKeyboardSystemState() {
        keyboardSystemState.update(
            needsInputModeSwitchKey: needsInputModeSwitchKey,
            measuredScreenHeight: view.window?.windowScene?.screen.bounds.height
        )
    }

    /// view の出入りの時点 (moment) で、キーボードが出た・出ている・引っ込んだことを、本体アプリへの合図として送る。
    /// 画面に出ていない間は appeared・shown を送らない (KeyboardVisibilitySignalGate)。
    /// 本体アプリはこの合図を診断の記録に残し、実機でキーボードの出入りを確かめるのに使うため、利用者に配るビルドでも送る
    private func postKeyboardVisibilitySignalIfNeeded(moment: KeyboardViewLifecycleMoment) {
        guard
            let keyboardVisibilityEvent = keyboardVisibilitySignalGate.signal(
                moment: moment,
                isOnScreen: isKeyboardViewOnScreen(isInWindow: view.window != nil, safeAreaBottomInset: view.safeAreaInsets.bottom)
            )
        else {
            return
        }
        postDarwinNotification(notificationName: keyboardVisibilityEvent.darwinNotificationName)
    }

    /// view の出入りの時点 (moment) で、キーボードが画面を覆う範囲を測り、送ると決まった時だけ (KeyboardCoverageSignalGate)、
    /// Darwin notification の状態の値に置いて本体アプリへの合図を送る。
    /// 状態の値を置けなかった時は、置けなかったことを表す別の名前の合図を送る (本体アプリの診断の記録で、合図は届いたが値を置けなかったことを見分けるため。
    /// 同じ名前で送ると、本体アプリは前に置けた古い値を今回の値として読む)。
    /// 受け取って記録するのは開発者メニューのあるビルドの本体アプリだけのため、送るのも DEBUG の条件でコンパイルしたビルドだけにする
    private func postKeyboardCoverageIfNeeded(moment: KeyboardViewLifecycleMoment) {
        #if DEBUG
        guard
            let keyboardCoverage = keyboardCoverageSignalGate.coverageToPost(
                moment: moment,
                isInWindow: view.window != nil,
                keyboardCoverage: measureKeyboardCoverage()
            )
        else {
            return
        }
        if keyboardCoverageNotifyToken == nil {
            keyboardCoverageNotifyToken = registerDarwinNotificationStateToken(notificationName: keyboardCoverageDarwinNotificationName)
        }
        postDarwinNotification(
            notificationName: keyboardCoverageNotificationName(
                stateSetStatus: keyboardCoverageNotifyToken.map {
                    setDarwinNotificationState(notifyToken: $0, state: keyboardCoverage.packedState)
                }
            )
        )
        #endif
    }

    /// キーボードが画面を覆う範囲を、測り方の候補ごとに測って返す。キーボードの view が window に載っていない時と、画面が取れない時は、その値を nil にする
    private func measureKeyboardCoverage() -> KeyboardCoverage {
        let screen = view.window?.windowScene?.screen
        return KeyboardCoverage(
            keyboardTopY: screen.map { Double(view.convert(view.bounds, to: $0.coordinateSpace).minY) },
            viewHeight: view.bounds.height,
            windowHeight: view.window.map { Double($0.bounds.height) },
            screenHeight: screen.map { Double($0.bounds.height) }
        )
    }

    /// キーボードの画面を作って返す
    private func keyboardView() -> KeyboardView {
        KeyboardView(
            systemState: keyboardSystemState,
            replyGuidanceEditing: replyGuidanceEditing,
            onSwitchKeyboard: { [weak self] in self?.advanceToNextInputMode() },
            onDismissKeyboard: { [weak self] in self?.dismissKeyboard() },
            latestReadingFileURL: latestReadingFileURL(),
            keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL(),
            keyboardChatsFileURL: keyboardChatsFileURL(),
            keyboardScreensDirectoryURL: keyboardScreensDirectoryURL(),
            keyboardReplyGuidanceRequestsDirectoryURL: keyboardReplyGuidanceRequestsDirectoryURL(),
            // ?? false: この controller がもう無い時は、「返信を書く」を押しても頼みを送れないため、許可されていないものとして返す
            hasFullAccess: { [weak self] in self?.isFullAccessGrantedOrNotNeeded ?? false },
            onInsertText: { [weak self] in self?.textDocumentProxy.insertText($0) },
            onRequestTranslation: { [weak self] in
                // ?? false: この controller がもう無い時は、頼みを送れなかったものとして返す (キーボードが作っている表示のまま待ち続けないため)
                self?.requestTranslation(requestedAt: $0, selectedChatID: $1, screenSelectionState: $2) ?? false
            },
            onRequestScreenTranslationOverlay: { [weak self] in
                // ?? false: この controller がもう無い時は、頼みを送れなかったものとして返す (キーボードが待っている表示のまま待ち続けないため)
                self?.requestScreenTranslationOverlay(screenNumber: $0) ?? false
            },
            onRequestScreenCropRange: { [weak self] in
                // ?? false: この controller がもう無い時は、知らせを送れなかったものとして返す
                self?.requestScreenCropRange(screenNumber: $0, topEdge: $1, bottomEdge: $2) ?? false
            },
            onTranslationOutcome: { [weak self] in self?.postTranslationOutcome(outcomeState: $0) },
            onSaveReplyGuidance: {
                saveReplyGuidance(
                    chatID: $0, replyGuidance: $1, requestedAt: Date(), directoryURL: keyboardReplyGuidanceRequestsDirectoryURL(),
                    notificationName: keyboardReplyGuidanceRequestDarwinNotificationName)
            }
        )
    }

    /// 本体アプリに、番号 screenNumber の画面の訳す範囲を、利用者が動かした端 (topEdge・bottomEdge。画面の高さを 1 とした位置) にするよう頼み、頼めた時に true を返す
    /// (postKeyboardScreenCropRangeRequest(screenNumber:topEdge:bottomEdge:notifyToken:))。状態の値を置くための token をまだ登録していない時は、頼む前に登録して覚える
    private func requestScreenCropRange(screenNumber: UInt32, topEdge: Double, bottomEdge: Double) -> Bool {
        if screenCropRangeRequestNotifyToken == nil {
            screenCropRangeRequestNotifyToken = registerDarwinNotificationStateToken(notificationName: keyboardScreenCropRangeRequestDarwinNotificationName)
        }
        return postKeyboardScreenCropRangeRequest(
            screenNumber: screenNumber, topEdge: topEdge, bottomEdge: bottomEdge, notifyToken: screenCropRangeRequestNotifyToken)
    }

    /// 本体アプリに、番号 screenNumber の画面の文字に訳文を重ねた画像を頼み、頼めた時に true を返す
    /// (postKeyboardScreenTranslationOverlayRequest(screenNumber:notifyToken:))。状態の値を置くための token をまだ登録していない時は、頼む前に登録して覚える
    private func requestScreenTranslationOverlay(screenNumber: UInt32) -> Bool {
        if screenTranslationOverlayRequestNotifyToken == nil {
            screenTranslationOverlayRequestNotifyToken = registerDarwinNotificationStateToken(
                notificationName: keyboardScreenTranslationOverlayRequestDarwinNotificationName)
        }
        return postKeyboardScreenTranslationOverlayRequest(screenNumber: screenNumber, notifyToken: screenTranslationOverlayRequestNotifyToken)
    }

    /// 頼みの結果として見たものを載せた状態の値 (outcomeState。keyboardTranslationOutcomeState(requestNumber:outcome:)) を本体アプリに知らせる
    /// (postKeyboardTranslationOutcome(outcomeState:notifyToken:))。知らせられなかった時も何もしない (診断の記録に残らないだけで、キーボードの表示は変わらない)。
    /// 状態の値を置くための token をまだ登録していない時は、知らせる前に登録して覚える
    private func postTranslationOutcome(outcomeState: UInt64) {
        if translationOutcomeNotifyToken == nil {
            translationOutcomeNotifyToken = registerDarwinNotificationStateToken(notificationName: keyboardTranslationOutcomeDarwinNotificationName)
        }
        postKeyboardTranslationOutcome(outcomeState: outcomeState, notifyToken: translationOutcomeNotifyToken)
    }

    /// キーボードの画面 (KeyboardView) に、フルアクセスを許可されているかとして返す値。実機では hasFullAccess。
    /// simulator では、許可されていなくても true (simulator は sandbox を掛けず、フルアクセスの無いキーボードも本体アプリへ頼みを知らせられる。
    /// RequestsOpenAccess が false だった時に、simulator の本物のキーボードの「返信を書く」で頼みが届いた: https://github.com/bannzai/poppo/pull/166 。
    /// 設定で許可していない simulator の通しの確認で「返信を書く」を押せなくしないため)
    private var isFullAccessGrantedOrNotNeeded: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        hasFullAccess
        #endif
    }

    /// 本体アプリに、選ばれている画面の翻訳と返信案を頼み、頼めた時に true を返す
    /// (postTranslationRequest(requestedAt:selectedChatID:screenSelectionState:selectedChatNotifyToken:selectedScreensNotifyToken:translationRequestNotifyToken:))。
    /// requestedAt は頼んだ時刻、selectedChatID は選ばれているチャットの識別子 (選ばれていない時は nil)、screenSelectionState は選ばれている画面を表す値
    /// (keyboardScreenSelectionState(screens:selectedNumbers:))。
    /// 状態の値を置くための token をまだ登録していない時は、頼む前に登録して覚える。
    /// 開発者メニューのあるビルドでは、頼めなかった時に、手順ごとの結果の文 (translationRequestFailureDiagnosisText。番号の状態の値を頼みを表さない値に置き直し、置けた時だけ頼みの名前で知らせる)
    /// をキーボードの下端の label に出し、頼めた時はその label を隠す
    private func requestTranslation(requestedAt: Date, selectedChatID: UUID?, screenSelectionState: UInt64) -> Bool {
        if selectedScreensNotifyToken == nil {
            selectedScreensNotifyToken = registerDarwinNotificationStateToken(notificationName: keyboardSelectedScreensDarwinNotificationName)
        }
        if selectedChatNotifyToken == nil {
            selectedChatNotifyToken = registerDarwinNotificationStateToken(notificationName: keyboardSelectedChatDarwinNotificationName)
        }
        if translationRequestNotifyToken == nil {
            translationRequestNotifyToken = registerDarwinNotificationStateToken(notificationName: translationRequestDarwinNotificationName)
        }
        let isSent = postTranslationRequest(
            requestedAt: requestedAt,
            selectedChatID: selectedChatID,
            screenSelectionState: screenSelectionState,
            selectedChatNotifyToken: selectedChatNotifyToken,
            selectedScreensNotifyToken: selectedScreensNotifyToken,
            translationRequestNotifyToken: translationRequestNotifyToken
        )
        #if DEBUG
        showTranslationRequestDiagnosis(
            text: isSent
                ? nil
                : translationRequestFailureDiagnosisText(
                    hasFullAccess: hasFullAccess,
                    selectedChatID: selectedChatID,
                    screenSelectionState: screenSelectionState,
                    selectedChatNotifyToken: selectedChatNotifyToken,
                    selectedScreensNotifyToken: selectedScreensNotifyToken,
                    translationRequestNotifyToken: translationRequestNotifyToken,
                    postNotificationName: translationRequestDarwinNotificationName
                )
        )
        #endif
        return isSent
    }

    #if DEBUG
    /// 頼みを送れなかった時の診断の文 (text) を、キーボードの下端の label に出す。text が nil の時 (送れた時) は label を隠す
    private func showTranslationRequestDiagnosis(text: String?) {
        if translationRequestDiagnosisLabel == nil, text != nil {
            let label = makeDebugDiagnosisLabel(accessibilityIdentifier: "debug_keyboard_translation_request_diagnosis")
            label.bottomAnchor.constraint(equalTo: view.layoutMarginsGuide.bottomAnchor).isActive = true
            translationRequestDiagnosisLabel = label
        }
        translationRequestDiagnosisLabel?.text = text
        translationRequestDiagnosisLabel?.isHidden = text == nil
    }

    /// スクリーンショットを撮った知らせをキーボード拡張が受け取った時に呼ぶ。受け取った時刻を App Group の共有の設定に残し
    /// (本体アプリの開発者メニューで読む。場所が無い時は残さない)、受け取った数を数えてキーボードの上端の label に出し、
    /// 本体アプリへ Darwin notification (debugKeyboardScreenshotDarwinNotificationName) で知らせる。
    /// label に出すのは、フルアクセスが無く本体アプリへ知らせられない時にも、キーボードが受け取ったことを画面で読めるようにするため
    private func recordScreenshotNotification() {
        if let defaults = UserDefaults(suiteName: appGroupIdentifier) {
            appendDebugKeyboardScreenshotNotificationTime(defaults: defaults, receivedAt: Date())
        }
        screenshotNotificationCount += 1
        if screenshotNotificationLabel == nil {
            let label = makeDebugDiagnosisLabel(accessibilityIdentifier: "debug_keyboard_screenshot_notification_count")
            label.topAnchor.constraint(equalTo: view.layoutMarginsGuide.topAnchor).isActive = true
            screenshotNotificationLabel = label
        }
        screenshotNotificationLabel?.text =
            "screenshotNotification=\(screenshotNotificationCount) post=\(postDarwinNotification(notificationName: debugKeyboardScreenshotDarwinNotificationName))"
    }

    /// 開発者メニューのあるビルドのキーボードに重ねる、診断の文の label を作り、キーボードの左右の余白に合わせて置いて返す
    /// (上下の位置は呼び出し側が決める)。accessibilityIdentifier は label に付ける識別子。タップは下のキーボードの画面へ通す
    private func makeDebugDiagnosisLabel(accessibilityIdentifier: String) -> UILabel {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.numberOfLines = 0
        label.font = .monospacedSystemFont(ofSize: UIFont.smallSystemFontSize, weight: .regular)
        label.textColor = .systemOrange
        label.isUserInteractionEnabled = false
        label.accessibilityIdentifier = accessibilityIdentifier
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
        ])
        return label
    }
    #endif
}
