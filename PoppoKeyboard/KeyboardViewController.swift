import SwiftUI
import UIKit
import notify

/// カスタムキーボードの入口。本体アプリが保存した読み取り結果を出す画面を載せ、返信案のタップを入力欄への入力につなぐ
final class KeyboardViewController: UIInputViewController {
    /// キーボードの画面を載せている controller。viewDidLoad で作るまでは nil
    private var hostingController: UIHostingController<KeyboardView>?
    /// 覆う範囲を渡す Darwin notification の状態の値を置くための token。最初に送る時に 1 回だけ登録する。登録できなかった時は nil のまま
    private var keyboardCoverageNotifyToken: Int32?
    /// 今の表示で最後に送った覆う範囲。同じ値を送り直さないために持つ。引っ込んだ時に nil に戻し、出るたびに最低 1 回は送る
    private var lastPostedKeyboardCoverage: KeyboardCoverage?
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
    #if DEBUG
    /// 頼みを本体アプリへ送れなかった時に、送る手順のどれが失敗したかの文 (translationRequestFailureDiagnosisText) を出す label。
    /// 開発者メニューのあるビルドのキーボードの下端に重ねる。送れなかった頼みがまだ無い間は nil
    private var translationRequestDiagnosisLabel: UILabel?
    #endif

    override func viewDidLoad() {
        super.viewDidLoad()

        let hosting = UIHostingController(rootView: keyboardView())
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
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        postKeyboardVisibilitySignalIfNeeded(moment: .willAppear)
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

    // isolated: MainActor の上にある keyboardCoverageNotifyToken・translationRequestNotifyToken・selectedChatNotifyToken・selectedScreensNotifyToken・translationOutcomeNotifyToken と keyboardShownSignalTimer を読むため。token は整数で ARC では解除されないため、作り直された時に登録を残さない。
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
        keyboardShownSignalTimer?.invalidate()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        postKeyboardVisibilitySignalIfNeeded(moment: .didAppear)
        postKeyboardCoverageIfChanged()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        keyboardShownSignalTimer?.invalidate()
        keyboardShownSignalTimer = nil
        postKeyboardVisibilitySignalIfNeeded(moment: .didDisappear)
        lastPostedKeyboardCoverage = nil
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        postKeyboardVisibilitySignalIfNeeded(moment: .layout)
        // 出ている間にキーボードの高さが変わった時 (画面の向きの変更等) にも送る。window に載る前のレイアウトでは送らない
        guard view.window != nil, lastPostedKeyboardCoverage != nil else {
            return
        }
        postKeyboardCoverageIfChanged()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()

        // needsInputModeSwitchKey をレイアウトのたびに読み直す。Xcode のキーボードのテンプレート
        // (Custom Keyboard Extension の KeyboardViewController.swift) が viewWillLayoutSubviews で読んでいるのに合わせた。
        // 値が変わった時だけ画面を作り直す (毎回作り直すと、作り直しがまたレイアウトを起こす)
        guard let hostingController, hostingController.rootView.needsInputModeSwitchKey != needsInputModeSwitchKey else {
            return
        }
        hostingController.rootView = keyboardView()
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

    /// キーボードが画面を覆う範囲を測り、今の表示で最後に送った値と違う時だけ、Darwin notification の状態の値に置いて本体アプリへの合図を送る。
    /// 状態の値を置けなかった時は、置けなかったことを表す別の名前の合図を送る (本体アプリの診断の記録で、合図は届いたが値を置けなかったことを見分けるため。
    /// 同じ名前で送ると、本体アプリは前に置けた古い値を今回の値として読む)。
    /// 受け取って記録するのは開発者メニューのあるビルドの本体アプリだけのため、送るのも DEBUG の条件でコンパイルしたビルドだけにする
    private func postKeyboardCoverageIfChanged() {
        #if DEBUG
        let keyboardCoverage = measureKeyboardCoverage()
        guard keyboardCoverage != lastPostedKeyboardCoverage else {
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
        lastPostedKeyboardCoverage = keyboardCoverage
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

    /// 今の needsInputModeSwitchKey の値で、キーボードの画面を作って返す
    private func keyboardView() -> KeyboardView {
        KeyboardView(
            needsInputModeSwitchKey: needsInputModeSwitchKey,
            onSwitchKeyboard: { [weak self] in self?.advanceToNextInputMode() },
            latestReadingFileURL: latestReadingFileURL(),
            keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL(),
            keyboardChatsFileURL: keyboardChatsFileURL(),
            keyboardScreensDirectoryURL: keyboardScreensDirectoryURL(),
            onInsertText: { [weak self] in self?.textDocumentProxy.insertText($0) },
            onRequestTranslation: { [weak self] in
                // ?? false: この controller がもう無い時は、頼みを送れなかったものとして返す (キーボードが作っている表示のまま待ち続けないため)
                self?.requestTranslation(requestedAt: $0, selectedChatID: $1, screenSelectionState: $2) ?? false
            },
            onTranslationOutcome: { [weak self] in self?.postTranslationOutcome(outcomeState: $0) }
        )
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

    /// 本体アプリに、選ばれている画面の翻訳と返信案を頼み、頼めた時に true を返す
    /// (postTranslationRequest(requestedAt:selectedChatID:screenSelectionState:selectedChatNotifyToken:selectedScreensNotifyToken:translationRequestNotifyToken:))。
    /// requestedAt は頼んだ時刻、selectedChatID は選ばれているチャットの識別子 (選ばれていない時は nil)、screenSelectionState は選ばれている画面を表す値
    /// (keyboardScreenSelectionState(screens:selectedNumbers:))。
    /// 状態の値を置くための token をまだ登録していない時は、頼む前に登録して覚える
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
            text: isSent ? nil : translationRequestFailureDiagnosisText(selectedChatID: selectedChatID, screenSelectionState: screenSelectionState)
        )
        #endif
        return isSent
    }

    #if DEBUG
    /// 頼みを本体アプリへ送れなかった後に、送る手順 (token の登録・状態の値を置く・知らせる) を 1 つずつ試し直し、それぞれの結果を 1 つの文にして返す。
    /// 実機のキーボードでどの手順が失敗するかを、キーボードの画面で読むための文 (キーボードは共有の場所に書けず、状態の値も置けない時は本体アプリの診断の記録に残せないため)。
    /// selectedChatID と screenSelectionState は、送れなかった頼みで置こうとした値。
    /// 番号の状態の値には頼みを表さない値 (translationRequestNumberNotRequested) を置き、知らせは誰も受け取らない名前 (translationRequestPostProbeDarwinNotificationName) で送るため、
    /// 本体アプリは頼みとして扱わない。status は notify.h の NOTIFY_STATUS_* の数 (0 が成功、7 が NOTIFY_STATUS_NOT_AUTHORIZED)
    private func translationRequestFailureDiagnosisText(selectedChatID: UUID?, screenSelectionState: UInt64) -> String {
        var readState: UInt64 = 0
        return [
            "fullAccess=\(hasFullAccess)",
            "setNumber=\(translationRequestNotifyToken.map { String(setDarwinNotificationState(notifyToken: $0, state: translationRequestNumberNotRequested)) } ?? "noToken")",
            "setChat=\(selectedChatNotifyToken.map { String(setDarwinNotificationState(notifyToken: $0, state: chatSelectionState(chatID: selectedChatID))) } ?? "noToken")",
            "setScreens=\(selectedScreensNotifyToken.map { String(setDarwinNotificationState(notifyToken: $0, state: screenSelectionState)) } ?? "noToken")",
            "getNumber=\(translationRequestNotifyToken.map { String(notify_get_state($0, &readState)) } ?? "noToken")",
            "post=\(notify_post(translationRequestPostProbeDarwinNotificationName))",
        ].joined(separator: " ")
    }

    /// 頼みを送れなかった時の診断の文 (text) を、キーボードの下端の label に出す。text が nil の時 (送れた時) は label を隠す
    private func showTranslationRequestDiagnosis(text: String?) {
        if translationRequestDiagnosisLabel == nil, text != nil {
            let label = UILabel()
            label.translatesAutoresizingMaskIntoConstraints = false
            label.numberOfLines = 0
            label.font = .monospacedSystemFont(ofSize: UIFont.smallSystemFontSize, weight: .regular)
            label.textColor = .systemOrange
            label.isUserInteractionEnabled = false
            label.accessibilityIdentifier = "debug_keyboard_translation_request_diagnosis"
            view.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
                label.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
                label.bottomAnchor.constraint(equalTo: view.layoutMarginsGuide.bottomAnchor),
            ])
            translationRequestDiagnosisLabel = label
        }
        translationRequestDiagnosisLabel?.text = text
        translationRequestDiagnosisLabel?.isHidden = text == nil
    }
    #endif
}
