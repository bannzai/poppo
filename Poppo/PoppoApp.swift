import FoundationModels
import SwiftUI

/// 本体アプリの入口。ホーム画面から開いた時の最初の画面を出す
@main
struct PoppoApp: App {
    /// 取り込みの状態。どの画面へ進んでも取り込み中の表示と停止の操作を出せるよう、アプリの入口で 1 つだけ持つ
    @State private var screenCaptureController = makeOnDeviceScreenCaptureController(
        latestReadingFileURL: latestReadingFileURL(),
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL(),
        keyboardChatsFileURL: keyboardChatsFileURL(),
        keyboardScreensDirectoryURL: keyboardScreensDirectoryURL(),
        captureScreensDirectoryURL: captureScreensDirectoryURL(),
        diagnosticsFileURL: screenCaptureDiagnosticsFileURL(),
        readingHistoryDirectoryURL: readingHistoryDirectoryURL()
    )
    /// キーボードの出入りと覆う範囲の合図の受け取りと記録。記録は開発者メニューが表示する
    @State private var keyboardVisibilityRecorder = KeyboardVisibilityRecorder(
        fileURL: keyboardVisibilityDiagnosticsFileURL(),
        notificationName: { $0.darwinNotificationName },
        coverageNotificationName: keyboardCoverageDarwinNotificationName,
        coverageStateNotSetNotificationName: keyboardCoverageStateNotSetDarwinNotificationName,
        now: { Date() }
    )

    /// キーボードの「返信を書く」の頼みの受け取り。.task が走り直しても二重に登録しないよう、アプリの入口で 1 つだけ持つ
    @State private var translationRequestReceiver = TranslationRequestReceiver()

    /// キーボードが、見ている画面に訳文を重ねた画像を頼んだ知らせの受け取り。Darwin notification の登録を二重にしないよう、アプリの入口で 1 つだけ持つ
    @State private var screenTranslationOverlayRequestReceiver = ScreenTranslationOverlayRequestReceiver()
    /// キーボードで訳す範囲を動かした知らせを受け取るもの
    @State private var screenCropRangeRequestReceiver = ScreenCropRangeRequestReceiver()
    /// キーボードの中で返信の指示を書いた知らせを受け取るもの
    @State private var keyboardReplyGuidanceRequestReceiver = KeyboardReplyGuidanceRequestReceiver()
    /// 取り込み中に利用者が撮ったスクリーンショットの受け取り。写真ライブラリの observer を二重に登録しないよう、アプリの入口で 1 つだけ持つ
    @State private var takenScreenshotReceiver = TakenScreenshotReceiver()

    #if DEBUG
    /// 開発用の通しの確認 (作り物のチャットの画面を流し、本物のキーボードの「返信を書く」から結果が出るまでを確かめる)。
    /// 動いている間だけキーボードの頼みの宛先にするため、アプリの入口で 1 つだけ持つ
    @State private var debugKeyboardTranslationSession = DebugKeyboardTranslationSession()
    #endif

    /// 本体アプリの画面の状態 (前面で操作できる・前面だが操作できない・背面)
    @Environment(\.scenePhase) private var scenePhase

    /// キーボードの「返信を書く」の頼みと、キーボードが頼みの結果として見たものの知らせを扱わせる取り込みの controller。本体アプリの controller を返す。
    /// DEBUG ビルドで開発用の通しの確認が動いている間だけ、その確認の controller を返す
    /// (確認は本体アプリの取り込み中には始まらず、確認の画面を離れると止まるため、その間、本体アプリの controller は取り込み中でない。
    /// 取り込み中でない controller に頼みを渡すと「取り込み中でない」と書いて、確認の controller が書いた状態を消す)
    private var translationRequestController: ScreenCaptureController {
        #if DEBUG
        if let debugController = debugKeyboardTranslationSession.controller {
            return debugController
        }
        #endif
        return screenCaptureController
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(screenCaptureController)
                .environment(keyboardVisibilityRecorder)
                #if DEBUG
            .environment(debugKeyboardTranslationSession)
            .modifier(ReplyGuidanceURLEditorModifier())
                #endif
                .poppoThemed()
                .task {
                    // 開いた画面に関わらず起動した時から受け取る (取り込み中は、本体アプリは背面にいるため)
                    keyboardVisibilityRecorder.startReceivingSignals()
                    translationRequestReceiver.start(
                        onRequest: {
                            translationRequestController.handleTranslationRequest(requestNumber: $0, chatSelectionState: $1, screenSelectionState: $2)
                        },
                        onOutcome: { translationRequestController.recordKeyboardTranslationOutcome(requestNumber: $0, outcome: $1) }
                    )
                }
                .onChange(of: scenePhase, initial: true) {
                    screenCaptureController.handle(scenePhase: scenePhase)
                    screenTranslationOverlayRequestReceiver.start { translationRequestController.handleScreenTranslationOverlayRequest(screenNumber: $0, isPrefetch: false) }
                    screenCropRangeRequestReceiver.start {
                        translationRequestController.handleScreenCropRangeRequest(screenNumber: $0, topEdge: $1, bottomEdge: $2)
                    }
                    // 起動した時と、画面の状態が変わるたびに呼ぶ (起動した後に写真へのアクセスが許可された時に、受け取り始めるため)
                    takenScreenshotReceiver.start(
                        capturingCapture: { translationRequestController.capturingCapture },
                        onScreenshot: { translationRequestController.handleTakenScreenshot(image: $0, takenAt: $1, captureCount: $2) }
                    )
                    #if DEBUG
                    // 起動した時に控え始め、画面の状態が変わるたびに呼び直す (起動した後に写真へのアクセスが許可された時に、写真ライブラリの変化を受け取り始めるため)
                    debugScreenshotDetectionLogger.start()
                    #endif
                    // キーボードの中で書いた返信の指示を、知らせが届いた時にチャットへ保存する (取り込み中は、本体アプリは背面にいる)。
                    // 保存できない時は頼みを残す: 次の知らせと、下の、画面の状態が変わった時にもう一度扱うため
                    keyboardReplyGuidanceRequestReceiver.start {
                        try? applySharedKeyboardReplyGuidanceRequests()
                    }
                    // 本体アプリが動いていない間にキーボードが書いた頼み (知らせを受け取れなかった) を、起動した時と画面の状態が変わるたびに扱う。
                    // 保存できない時は頼みを残す: 次に画面の状態が変わった時にもう一度扱うため
                    try? applySharedKeyboardReplyGuidanceRequests()
                    // 起動した時と、本体アプリの画面の状態が変わるたびに書き直す: 本体アプリでチャットを足す・名前やアイコンを変える・消す操作は、
                    // 前面にいる間に行われ、キーボードは本体アプリが前面を離れてから開かれるため、離れる時に書けば、キーボードが読む一覧は今のチャットに合う。
                    // 背面で画面を読んでチャットが足された時は、読んだ時に書き直す (ScreenCaptureController)
                    // 書けない時は前の一覧のままにする: 次に画面から離れた時・戻った時・時点を保存した時に書き直すため
                    try? saveKeyboardChats(readingHistoryDirectoryURL: readingHistoryDirectoryURL(), keyboardChatsFileURL: keyboardChatsFileURL())
                }
        }
    }
}

/// 本体アプリが使う取り込みの状態を作って返す。取り込みの実体と、取り込んだ画面を読む処理 (文字の読み取り・翻訳・返信案の生成) には、
/// 本物を使う (返信案は選ばれているモデルで、翻訳は選ばれている方法で、訳す先の言語と相手との関係と返信の指示は、キーボードで選ばれているチャットか読んだ画面のチャットのもので作る)。latestReadingFileURL は読み取り結果を置く場所、
/// keyboardCaptureStatusFileURL はキーボードに読ませる取り込みと翻訳の頼みの状態を置く場所、
/// keyboardChatsFileURL はキーボードの上の段に並べるチャットの一覧を置く場所、
/// keyboardScreensDirectoryURL と captureScreensDirectoryURL は、取り込み中に大きく変わった画面の小さい画像と一覧、元の大きさの画面を置く場所 (どちらかが nil なら残さない)、
/// diagnosticsFileURL は診断の記録を置く場所、
/// readingHistoryDirectoryURL は読み取った時点と取り込みの動画を残す場所 (nil なら残さない)、
/// apiKeyKeychainService は、API キーが要るモデルのキーを保存してある Keychain の service (画像をモデルに渡す方法では使わない)。
/// canReadImage と generateChatReading は、モデルが今画面の画像から読み取れるかを返す処理と、画像・モデル・指示の文を受け取ってモデルが返した値を返す処理
/// (画像を受け付けるモデルは simulator で使えないため、テストで差し替える)
func makeOnDeviceScreenCaptureController(
    latestReadingFileURL: URL?,
    keyboardCaptureStatusFileURL: URL?,
    keyboardChatsFileURL: URL?,
    keyboardScreensDirectoryURL: URL?,
    captureScreensDirectoryURL: URL?,
    diagnosticsFileURL: URL?,
    readingHistoryDirectoryURL: URL?,
    // replyModelAPIKeyKeychainService: 開発者メニューで入力したキーの保存先。テストだけが、ほかの保存先を渡す
    apiKeyKeychainService: String = replyModelAPIKeyKeychainService,
    canReadImage: @escaping @MainActor (ReplyModel) -> Bool = { canReadImage(replyModel: $0) },
    generateChatReading: @escaping @MainActor (CGImage, ReplyModel, String) async throws -> GeneratedContent = {
        try await generateChatReading(image: $0, replyModel: $1, instructions: $2, apiKeyKeychainService: replyModelAPIKeyKeychainService)
    }
) -> ScreenCaptureController {
    ScreenCaptureController(
        makeSource: makeScreenCaptureSource,
        latestReadingFileURL: latestReadingFileURL,
        keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL,
        keyboardChatsFileURL: keyboardChatsFileURL,
        keyboardScreensDirectoryURL: keyboardScreensDirectoryURL,
        captureScreensDirectoryURL: captureScreensDirectoryURL,
        // try?: 待つ間に予約が止められた時 (取り込みが終わった等) は、待ち終えたものとして返し、予約の側で止められたことを確かめる
        waitForScreenSampleInterval: { try? await Task.sleep(for: .seconds(screenSampleInterval)) },
        diagnosticsFileURL: diagnosticsFileURL,
        readingHistoryDirectoryURL: readingHistoryDirectoryURL,
        now: { Date() },
        recognizeTextLines: { try await recognizeTextLines(image: $0) },
        translateTexts: { try await translateOnDevice(texts: $0, targetLanguage: $1) },
        selectedReplyModel: { selectedReplyModel(userDefaults: .standard) },
        canGenerateReplies: { canGenerateReplies(replyModel: $0, apiKeyKeychainService: apiKeyKeychainService) },
        generateReplyTexts: {
            try await generateReplyTexts(
                messages: $0, replyModel: $1, chatPartnerRelationship: $2, replyGuidance: $3, apiKeyKeychainService: apiKeyKeychainService)
        },
        selectedTranslationMethod: { selectedTranslationMethod(userDefaults: .standard) },
        selectedTargetLanguage: { selectedTargetLanguage(userDefaults: .standard, preferredLanguages: Locale.preferredLanguages) },
        selectedChatPartnerRelationship: { selectedChatPartnerRelationship(userDefaults: .standard) },
        generateTranslationsAndReplies: {
            try await generateTranslationsAndRepliesIfTranslatable(
                messages: $0, targetLanguage: $2, chatPartnerRelationship: $3, replyGuidance: $4, replyModel: $1,
                apiKeyKeychainService: apiKeyKeychainService)
        },
        selectedChatReadingMethod: { selectedChatReadingMethod(userDefaults: .standard) },
        prefetchesScreenTranslationOverlays: { prefetchesScreenTranslationOverlays(userDefaults: .standard) },
        recognizeCutOffMessageEdges: { await recognizeCutOffMessageEdges(image: $0, keyboardTopEdge: $1) },
        readChatFromImage: {
            try await readChat(
                image: $0, replyModel: $1, targetLanguage: $2, chatPartnerRelationship: $3, replyGuidance: $4,
                canReadImage: canReadImage, generateChatReading: generateChatReading)
        }
    )
}

/// 診断の記録を置くファイルの場所を返す。診断の記録は DEBUG ビルドでだけ保存するため、それ以外のビルドでは nil を返す
func screenCaptureDiagnosticsFileURL() -> URL? {
    #if DEBUG
    return URL.applicationSupportDirectory.appending(path: "screen-capture-diagnostics.json")
    #else
    return nil
    #endif
}
