#if DEBUG
import SwiftUI

/// 開発用の通しの確認で流す、作り物のチャットの発言 (message) と、偽物の翻訳が返すその訳文 (translatedText)。古い順
private let debugKeyboardTranslationMessages: [(message: ClosedLoopChatMessage, translatedText: String)] = [
    (
        ClosedLoopChatMessage(speakerName: "Mia", timeText: "10:02", text: "Can you review the new onboarding flow today?", isFromUser: false),
        "今日、新しいオンボーディングの流れを見てもらえますか？"
    ),
    (
        ClosedLoopChatMessage(speakerName: "Ken", timeText: "10:03", text: "Sure, I will take a look after lunch.", isFromUser: true),
        "もちろん、昼食の後に見てみます。"
    ),
    (
        ClosedLoopChatMessage(speakerName: "Mia", timeText: "10:05", text: "Thanks. The second screen feels crowded to me.", isFromUser: false),
        "ありがとう。2 番目の画面は私には窮屈に感じます。"
    ),
    (
        ClosedLoopChatMessage(speakerName: "Leo", timeText: "10:06", text: "We could move the settings link to the last step.", isFromUser: false),
        "設定のリンクを最後の手順に移せるかもしれません。"
    ),
    (
        ClosedLoopChatMessage(speakerName: "Mia", timeText: "10:08", text: "Good idea.", isFromUser: false),
        "いい考えですね。"
    ),
    (
        ClosedLoopChatMessage(
            speakerName: "Leo",
            timeText: "10:09",
            text: "I will update the draft tonight and share it with the team tomorrow morning so we can review it together.",
            isFromUser: false
        ),
        "今夜、下書きを更新して、明日の朝にチームへ共有します。一緒に見直しましょう。"
    ),
]

/// 開発用の通しの確認で、偽物の返信案の生成が返す返信の文と、偽物の翻訳が返すその意味
private let debugKeyboardTranslationReplySuggestions = [
    ReplySuggestion(text: "Sounds good. I will check the draft tomorrow morning.", meaning: "いいですね。明日の朝、下書きを確認します。"),
    ReplySuggestion(text: "Thanks for the update.", meaning: "共有ありがとう。"),
]

/// 開発用の通しの確認で流す画面。古い順で、2 枚目は 1 枚目から下へスクロールした画面
/// (3 つ目と 4 つ目の発言が両方に映る。2 枚を選んで読ませた時に、同じ発言を 1 つにまとめるかを見るため)。
/// 2 枚目を、1 枚目から大きく変わった画面として残させるため (isScreenChangedLargely)、発言の長さをばらつかせ、2 枚目の最後を何行にもなる発言にしている:
/// 長さの近い 1 行の発言を 3 つずつ並べた時は、発言の行が 2 枚で同じ位置に重なり、2 枚目が残らなかった
/// (simtunnel の実測: 2026-12-16、GitHub Actions の run 49673958153。2 枚目を流して 30 秒待っても、残した画面は 1 枚のままだった)
private let debugKeyboardTranslationScreens = [debugKeyboardTranslationMessages.prefix(4), debugKeyboardTranslationMessages.suffix(4)].map {
    ClosedLoopScreen(chatTitle: "Design team", layout: .thread, messages: $0.map(\.message), draftText: "", keyboard: nil, isDarkMode: false)
}

/// 開発用の通しの確認の、偽物の翻訳と返信案の答え (発言の訳文と、返信の文とその意味)
private let debugKeyboardTranslationLanguageServices = ClosedLoopFakeLanguageServices(
    translations: Dictionary(
        uniqueKeysWithValues: debugKeyboardTranslationMessages.map { ($0.message.text, $0.translatedText) }
            + debugKeyboardTranslationReplySuggestions.map { ($0.text, $0.meaning) }
    ),
    replyTexts: debugKeyboardTranslationReplySuggestions.map(\.text)
)

/// 通しの確認で流す画面 (debugKeyboardTranslationScreens) を描き、流す順の画像にして返す。描けない画面があった時は nil
func renderDebugKeyboardTranslationFrameImages() async -> [CGImage]? {
    // Date(): 描く時の時刻は、キーボードの板に出す「何分前」の文にだけ使われる。流す画面はキーボードを描かないため、画像は時刻で変わらない
    let renderer = ClosedLoopFrameRenderer(screen: debugKeyboardTranslationScreens[0], keyboardReading: nil, now: Date())
    defer {
        renderer.invalidate()
    }
    var frameImages: [CGImage] = []
    for screen in debugKeyboardTranslationScreens {
        guard
            let frameImage = await renderer.renderFrame(
                screen: screen,
                keyboardReading: nil,
                keyboardScreens: [],
                keyboardScreenThumbnails: [:],
                now: Date()
            )
        else {
            return nil
        }
        frameImages.append(frameImage)
    }
    return frameImages
}

/// 映像を渡す間隔 (秒)。取り込みが動画に書く間隔 (2 秒に 1 枚) と同じにする。
/// 画面が変わらない間も渡し続けるのは、頼まれた時に読む「最後に受け取った映像」を、流している画面に保つため
private let debugKeyboardTranslationFrameInterval = 2.0

/// 開発用の通しの確認。作り物のチャットの画面を、取り込んだ映像として開発用の取り込みの controller へ流し続ける。
/// 動いている間は、本物のキーボードの「翻訳」の頼みがこの controller に届く (PoppoApp が宛先を差し替える)。
/// simulator では画面の取り込み・翻訳・返信案の生成が動かないため、差し替えるのは次の入力だけで、ほかは本体アプリと同じ処理を通す:
/// - 映像: ScreenCaptureKit の代わりに、描いたチャットの画面 (debugKeyboardTranslationScreens) を渡す
/// - 翻訳と返信案: Translation と Foundation Models の代わりに、決まった訳文と返信の文を返す
/// 文字の読み取り (Vision)・発言の抜き出し・画面を残す処理・頼みの受け取り (Darwin notification)・読み取り結果と状態の保存 (App Group) は本物で、
/// キーボード拡張はその保存先を読む。背面にいる本体アプリへ頼みが届くかと、背面での読み取りは、この確認では確かめられない。
/// 保存先は本物の取り込みと同じため、直近の取り込みの診断の記録はこの確認の記録に置き換わり、読み取った時点は履歴に残る
/// (取り込みの記録の書き出しに、頼みがどこまで進んだかが入ることを同じ流れで確かめるため)。
/// 同じ保存先に 2 つの controller が書かないよう、本体アプリの取り込みと同時には動かさない:
/// 本体アプリが取り込み中の時は始めず (start)、確認の画面を離れた時に止める (DebugKeyboardTranslationSessionView)
@Observable
final class DebugKeyboardTranslationSession {
    /// 動いている間の、開発用の取り込みの controller。動いていない時は nil
    private(set) var controller: ScreenCaptureController?
    /// 流している画面の番号 (0 から。debugKeyboardTranslationScreens の位置)
    private(set) var screenIndex = 0
    /// 流す画面を描けなかったか。描けなかった時は映像を流さない
    private(set) var failedToRenderScreens = false
    /// 流す画面を描いた画像 (流す順)。描き終えるまでと、動いていない時は nil
    @ObservationIgnored private var frameImages: [CGImage]?
    /// 映像を流し続ける処理。動いていない時は nil
    @ObservationIgnored private var emittingTask: Task<Void, Never>?

    /// 流す画面の数
    var screenCount: Int {
        debugKeyboardTranslationScreens.count
    }

    /// 通しの確認を始める: 開発用の取り込みの controller を作って取り込み中にし、1 枚目の画面から映像を流し始める。
    /// すでに動いている時と、本体アプリの取り込みの状態 (appScreenCaptureStatus) が取り込み中の時は何もしない
    /// (取り込み中に始めると、本体アプリの取り込みの読み取り結果・残した画面・キーボードに読ませる状態を、この確認の controller が消して書き換える)
    func start(appScreenCaptureStatus: ScreenCaptureStatus) {
        guard controller == nil, appScreenCaptureStatus != .capturing else {
            return
        }
        let source = ManualScreenCaptureSource()
        let controller = ScreenCaptureController(
            makeSource: { source },
            latestReadingFileURL: latestReadingFileURL(),
            keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL(),
            keyboardChatsFileURL: keyboardChatsFileURL(),
            keyboardScreensDirectoryURL: keyboardScreensDirectoryURL(),
            captureScreensDirectoryURL: captureScreensDirectoryURL(),
            waitForScreenSampleInterval: { try? await Task.sleep(for: .seconds(screenSampleInterval)) },
            diagnosticsFileURL: screenCaptureDiagnosticsFileURL(),
            readingHistoryDirectoryURL: readingHistoryDirectoryURL(),
            now: { Date() },
            recognizeTextLines: { try await recognizeTextLines(image: $0) },
            translateTexts: { texts, _ in
                texts.map { closedLoopFakeTranslation(originalText: $0, translations: debugKeyboardTranslationLanguageServices.translations) }
            },
            selectedReplyModel: { .onDevice },
            canGenerateReplies: { _ in true },
            generateReplyTexts: { _, _, _ in debugKeyboardTranslationLanguageServices.replyTexts },
            // 偽物の翻訳 (translateTexts) と偽物の返信案 (generateReplyTexts) を通すため、翻訳を作る方法は Translation にする
            selectedTranslationMethod: { .translationFramework },
            selectedTargetLanguage: { Locale.Language(identifier: "ja") },
            // 返信案は偽物が関係に関わらず同じ文を返すため、関係は使わない
            selectedChatPartnerRelationship: { nil },
            generateTranslationsAndReplies: { _, _, _, _ in throw CocoaError(.featureUnsupported) },
            // 文字の読み取り (Vision) を通すため、画像をモデルに直接渡す方法は使わない
            selectedChatReadingMethod: { .textRecognition },
            // false: 開発用の確認は、頼まれた時に作ることだけを確かめる (流す画面に Poppo のキーボードの印が映らず、先に作る処理は始まらない)
            prefetchesScreenTranslationOverlays: { false },
            recognizeCutOffMessageEdges: { await recognizeCutOffMessageEdges(image: $0, keyboardTopEdge: $1) },
            readChatFromImage: { _, _, _, _ in throw CocoaError(.featureUnsupported) }
        )
        controller.start()
        self.controller = controller
        screenIndex = 0
        failedToRenderScreens = false
        emittingTask = Task { [weak self] in
            guard let frameImages = await renderDebugKeyboardTranslationFrameImages() else {
                self?.failedToRenderScreens = true
                return
            }
            // 描いている間に止められた時は持たない (止めた後に、前の通しの画像を残さないため)
            guard !Task.isCancelled else {
                return
            }
            self?.frameImages = frameImages
            while !Task.isCancelled, let self {
                source.emit(image: frameImages[self.screenIndex], receivedAt: Date())
                try? await Task.sleep(for: .seconds(debugKeyboardTranslationFrameInterval))
            }
        }
    }

    /// 通しの確認を止める: 映像を流すのをやめ、開発用の取り込みを止める (キーボードが読む読み取り結果と取り込みの状態は、controller が消して書き直す)。
    /// 動いていない時は何もしない
    func stop() {
        emittingTask?.cancel()
        emittingTask = nil
        controller?.stop()
        controller = nil
        frameImages = nil
    }

    /// 利用者がスクリーンショットを撮ったことにして、流している画面の画像を、撮ったスクリーンショットとして controller に渡す
    /// (本体アプリが写真ライブラリの変化から見つけたスクリーンショットを渡すのと同じ入口 handleTakenScreenshot(image:takenAt:captureCount:) を通す。
    /// 写真ライブラリの変化の受け取りと、写真ライブラリからの読み出し (TakenScreenshotReceiver) は通らず、実機で確かめる)。
    /// 動いていない時・流す画面を描き終えていない時・controller が取り込み中でない時は何もしない
    func handleTakenScreenshotOfShownScreen() {
        guard let controller, let frameImages, let capturingCapture = controller.capturingCapture else {
            return
        }
        controller.handleTakenScreenshot(image: frameImages[screenIndex], takenAt: Date(), captureCount: capturingCapture.count)
    }

    /// 流す画面を次の画面に切り替える (最後の画面の次は 1 枚目に戻る)。動いていない時も番号は進むが、始める時に 1 枚目に戻る
    func showNextScreen() {
        screenIndex = (screenIndex + 1) % debugKeyboardTranslationScreens.count
    }
}

/// 開発用の通しの確認の画面。入力欄で本物のキーボード (Poppo) を出し、「翻訳」を押してから翻訳と返信案がキーボードに出るまでを確かめる。
/// 下に、キーボードが読んでいる状態 (取り込みと頼みの状態・読み取り結果・残した画面) と、頼みがどこまで進んだかの診断の記録を出す。
/// この画面を離れた時に確認を止める: 本体アプリの取り込みを始める操作は最初の画面にあり、この画面を出している間は押せないため、
/// 確認が動いている間に本体アプリの取り込みは始まらない
struct DebugKeyboardTranslationSessionView: View {
    /// 本体アプリの取り込みの状態。取り込み中は確認を始められないようにする
    @Environment(ScreenCaptureController.self) private var screenCaptureController
    /// 開発用の通しの確認。アプリの入口で 1 つだけ持つ (キーボードの頼みの宛先を、動いている間だけこの確認にするため)
    @Environment(DebugKeyboardTranslationSession.self) private var session
    /// 入力欄に入っている文。キーボードの返信案をタップすると、その文が入る
    @State private var enteredText = ""

    var body: some View {
        List {
            Section {
                TextField(text: $enteredText) {
                    Text(verbatim: "ここをタップしてキーボードを出す")
                }
                .accessibilityIdentifier("debug_keyboard_translation_input")
                LabeledContent {
                    Text(verbatim: enteredText.isEmpty ? "(空)" : enteredText)
                        .accessibilityIdentifier("debug_keyboard_translation_entered_text")
                } label: {
                    Text(verbatim: "入力欄の文")
                }
            }
            Section {
                if session.controller == nil {
                    Button {
                        session.start(appScreenCaptureStatus: screenCaptureController.status)
                    } label: {
                        Text(verbatim: "作り物のチャットの画面を流し始める")
                    }
                    .disabled(screenCaptureController.status == .capturing)
                    .accessibilityIdentifier("debug_keyboard_translation_start")
                    if screenCaptureController.status == .capturing {
                        Text(verbatim: "画面の取り込み中は始められない。取り込みを止めてから始める")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("debug_keyboard_translation_start_blocked")
                    }
                } else {
                    Button {
                        session.showNextScreen()
                    } label: {
                        Text(verbatim: "次の画面を流す (スクロールした画面)")
                    }
                    .accessibilityIdentifier("debug_keyboard_translation_next_screen")
                    Button {
                        session.handleTakenScreenshotOfShownScreen()
                    } label: {
                        Text(verbatim: "スクリーンショットを撮ったことにする (流している画面を読む)")
                    }
                    .accessibilityIdentifier("debug_keyboard_translation_taken_screenshot")
                    Button(role: .destructive) {
                        session.stop()
                    } label: {
                        Text(verbatim: "流すのを止める")
                    }
                    .accessibilityIdentifier("debug_keyboard_translation_stop")
                }
                LabeledContent {
                    Text(verbatim: debugKeyboardTranslationSessionStatusText(session: session))
                        .accessibilityIdentifier("debug_keyboard_translation_session_status")
                } label: {
                    Text(verbatim: "流している画面")
                }
            } footer: {
                Text(
                    verbatim:
                        "画面の取り込みの代わりに、作り物のチャットの画面を読み取りの流れへ流す。翻訳と返信案は決まった文を返す。"
                        + "「スクリーンショットを撮ったことにする」は、キーボードの「翻訳」を押さずに、流している画面を撮ったスクリーンショットとして読ませる (写真ライブラリの変化の受け取りは通らない)。"
                        + "本体アプリは前面のままのため、背面で頼みが届くかと、背面での読み取りは実機で確かめる。"
                        + "本物の取り込みと同じ場所に書くため、直近の取り込みの診断の記録はこの確認の記録に置き換わり、読み取った時点は履歴に残る。"
                        + "同じ場所に書くため、画面の取り込み中は始められず、この画面を離れると止まる。"
                        + "作り物の画面はチャットの名前を左に寄せて出すため名前を読めず、キーボードの左でチャットを選んでいない時は、名前を読めなかった時点として残る"
                )
            }
            Section {
                // 1 秒: キーボードが読み取り結果と取り込みの状態を読み直す間隔と同じにし、キーボードと同じ時に同じ中身を出すため
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    DebugKeyboardSharedStateRows(
                        captureStatus: keyboardCaptureStatusFileURL().flatMap { loadKeyboardCaptureStatus(fileURL: $0) },
                        latestReading: latestReadingFileURL().flatMap { loadLatestReading(fileURL: $0) },
                        keyboardScreenCount: keyboardScreensDirectoryURL().map { loadKeyboardScreens(directoryURL: $0).count }
                    )
                }
            } header: {
                Text(verbatim: "キーボードが読む場所の中身")
            }
            if let diagnostics = session.controller?.diagnostics {
                Section {
                    DebugScreenCaptureDiagnosticsRows(diagnostics: diagnostics)
                } header: {
                    Text(verbatim: "流している取り込みの診断の記録")
                }
            }
        }
        .navigationTitle(Text(verbatim: "キーボードの翻訳の通し"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            session.stop()
        }
    }
}

/// 開発用の通しの確認が流している画面を表す文を返す (動いていない・描けなかった・何枚目を流しているか)
private func debugKeyboardTranslationSessionStatusText(session: DebugKeyboardTranslationSession) -> String {
    guard session.controller != nil else {
        return "流していない"
    }
    guard !session.failedToRenderScreens else {
        return "画面を描けなかった"
    }
    return "\(session.screenIndex + 1) 枚目 (全 \(session.screenCount) 枚)"
}

/// キーボードが読む場所 (App Group) に今置いてある中身を、開発用の通しの確認の画面の行として出す
private struct DebugKeyboardSharedStateRows: View {
    /// 取り込みと翻訳の頼みの状態。ファイルが無い・読めない時は nil
    let captureStatus: KeyboardCaptureStatus?
    /// 読み取り結果。置いていない時は nil
    let latestReading: LatestReading?
    /// キーボードに並べるために残してある画面の数。置き場が無い時は nil
    let keyboardScreenCount: Int?

    var body: some View {
        LabeledContent {
            Text(verbatim: captureStatus?.captureStartedAt == nil ? "取り込み中でない" : "取り込み中")
                .accessibilityIdentifier("debug_keyboard_translation_shared_capture")
        } label: {
            Text(verbatim: "取り込み")
        }
        LabeledContent {
            Text(verbatim: debugKeyboardTranslationRequestNumberText(requestNumber: captureStatus?.receivedTranslationRequestNumber))
                .accessibilityIdentifier("debug_keyboard_translation_shared_received_request")
        } label: {
            Text(verbatim: "受け取った頼み")
        }
        LabeledContent {
            Text(verbatim: debugKeyboardTranslationRequestNumberText(requestNumber: captureStatus?.handledTranslationRequestNumber))
                .accessibilityIdentifier("debug_keyboard_translation_shared_handled_request")
        } label: {
            Text(verbatim: "扱い終えた頼み")
        }
        LabeledContent {
            // 「なし」: 扱い終えた頼みで読み取り結果を作れた時と、まだ扱い終えていない時
            Text(verbatim: captureStatus?.handledTranslationRequestFailure?.rawValue ?? "なし")
                .accessibilityIdentifier("debug_keyboard_translation_shared_failure")
        } label: {
            Text(verbatim: "扱い終えた頼みで作れなかった理由")
        }
        LabeledContent {
            // 「なし」: 読み取り結果のファイルが置かれていない時 (まだ読んでいない・作れなかった・取り込みを止めて消した)
            Text(verbatim: latestReading.map { "発言 \($0.messages.count)・返信案 \($0.replySuggestions.count)" } ?? "なし")
                .accessibilityIdentifier("debug_keyboard_translation_shared_latest_reading")
        } label: {
            Text(verbatim: "読み取り結果")
        }
        LabeledContent {
            // 「置き場が無い」: App Group の共有コンテナを使えず、0 枚と区別して出すため
            Text(verbatim: keyboardScreenCount.map { "\($0) 枚" } ?? "置き場が無い")
                .accessibilityIdentifier("debug_keyboard_translation_shared_screen_count")
        } label: {
            Text(verbatim: "残した画面")
        }
    }
}

/// 頼みの番号 (頼んだ時刻のミリ秒) を、頼んだ時刻の文にして返す。頼みが無い時 (nil) は「なし」。
/// 日付を省いて時刻だけにする: 日付まで出すと行の幅に収まらず、見出しと値が縦に並んで読みにくかった (この確認は数分で終わり、日付で見分ける場面が無い)
private func debugKeyboardTranslationRequestNumberText(requestNumber: UInt64?) -> String {
    requestNumber.map { translationRequestDate(requestNumber: $0).formatted(date: .omitted, time: .standard) } ?? "なし"
}
#endif
