import SwiftUI

/// 本体アプリの下端に、言語のダウンロードの帯か取り込み中の帯のどちらかを出すかを返す。
/// isMissingTranslationLanguages は、取り込みの間の翻訳に使う言語が端末に入っていないか、status は取り込みの状態
func showsScreenCaptureBars(isMissingTranslationLanguages: Bool, status: ScreenCaptureStatus) -> Bool {
    isMissingTranslationLanguages || status == .capturing
}

/// 本体アプリの最初の画面。読み取った時点の一覧を出し、チャットの会話の画面へ進む。
/// 初回の案内をまだ終えていない時は、その上に初回の案内を出す。
/// 下端に「スクリーンショット」(直近のスクリーンショットを選ぶ画面へ進む) と「画面の取り込み」(取り込みを始める) の入口を出し、
/// 初めて取り込みを始める時だけ同意のアラートを出す。取り込み中はどの画面へ進んでも取り込み中の表示と停止の操作を出す。
/// 取り込みの間の翻訳が、訳す言語が端末に無いために失敗した後は、どの画面へ進んでも言語のダウンロードの操作を出す
struct ContentView: View {
    /// 取り込みの状態
    @Environment(ScreenCaptureController.self) private var screenCaptureController
    /// 同意のアラートを出しているか。まだ同意していない時に入口を押すと true にする
    @State private var isScreenCaptureConsentAlertPresented = false
    /// 直近のスクリーンショットを選ぶ画面を開いているか
    @State private var isRecentScreenshotsPresented = false
    /// 初回の案内を出しているか。起動した時にまだ案内を終えていなければ true で始め、案内を終えた時に false にして閉じる
    @State private var isOnboardingPresented = shouldShowOnboarding(userDefaults: .standard)

    var body: some View {
        NavigationStack {
            ReadingHistoryView()
                .poppoScreenBackground()
                .navigationTitle(Text(verbatim: "Poppo"))
                .safeAreaInset(edge: .bottom) {
                    if screenCaptureController.status != .capturing {
                        ScreenCaptureEntryView(
                            status: screenCaptureController.status,
                            failedToDeleteLatestReading: screenCaptureController.failedToDeleteLatestReading,
                            startScreenCapture: {
                                if shouldAskScreenCaptureConsent(userDefaults: .standard) {
                                    isScreenCaptureConsentAlertPresented = true
                                } else {
                                    screenCaptureController.start()
                                }
                            },
                            openScreenshots: { isRecentScreenshotsPresented = true }
                        )
                    }
                }
                // ja: 画面の取り込み
                .alert(Text("Screen capture"), isPresented: $isScreenCaptureConsentAlertPresented) {
                    Button {
                        agreeToScreenCapture(userDefaults: .standard)
                        screenCaptureController.start()
                    } label: {
                        // ja: 同意して始める
                        Text("Agree and start")
                    }
                    .accessibilityIdentifier("screen_capture_consent_button")
                    Button(role: .cancel) {
                    } label: {
                        // ja: キャンセル
                        Text("Cancel")
                    }
                } message: {
                    // ja: 取り込み中は他のアプリを含む画面全体の文字を読み取ります
                    //
                    // 動画と読み取った画面はこの端末に14日間残り外へは送りません
                    Text("All text on your screen including other apps is read while capturing\n\nThe video and the screens read stay on this device for 14 days and never leave it")
                }
                .navigationDestination(isPresented: $isRecentScreenshotsPresented) {
                    RecentScreenshotsView()
                        .poppoScreenBackground()
                        // ja: スクリーンショット
                        .navigationTitle(Text("Screenshots"))
                }
                #if DEBUG
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        DebugMenuView()
                    } label: {
                        Image(systemName: "ladybug")
                    }
                    .accessibilityIdentifier("debug_menu_button")
                }
            }
                #endif
        }
        .safeAreaInset(edge: .bottom) {
            // どちらの帯も出さない時は、余白だけが残らないよう VStack ごと置かない
            if showsScreenCaptureBars(
                isMissingTranslationLanguages: screenCaptureController.missingTranslationLanguages != nil,
                status: screenCaptureController.status
            ) {
                // 0: 2 つの帯がそれぞれ内側の余白を持つため
                VStack(spacing: 0) {
                    if let missingTranslationLanguages = screenCaptureController.missingTranslationLanguages {
                        TranslationLanguageDownloadBar(
                            source: missingTranslationLanguages.source,
                            target: missingTranslationLanguages.target,
                            finishDownload: {
                                screenCaptureController.finishLanguageDownload(
                                    source: missingTranslationLanguages.source,
                                    target: missingTranslationLanguages.target
                                )
                            }
                        )
                    }
                    if screenCaptureController.status == .capturing {
                        ScreenCaptureCapturingBar(
                            failedToStop: screenCaptureController.stopFailureDescription != nil,
                            stop: { screenCaptureController.stop() }
                        )
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $isOnboardingPresented) {
            OnboardingView(finish: {
                finishOnboarding(userDefaults: .standard)
                isOnboardingPresented = false
            })
        }
    }
}

#Preview {
    ContentView()
        .environment(
            makeOnDeviceScreenCaptureController(
                latestReadingFileURL: nil,
                keyboardCaptureStatusFileURL: nil,
                keyboardChatsFileURL: nil,
                keyboardScreensDirectoryURL: nil,
                captureScreensDirectoryURL: nil,
                diagnosticsFileURL: nil,
                readingHistoryDirectoryURL: nil
            )
        )
        .environment(
            KeyboardVisibilityRecorder(
                fileURL: nil,
                notificationName: { $0.darwinNotificationName },
                coverageNotificationName: keyboardCoverageDarwinNotificationName,
                coverageStateNotSetNotificationName: keyboardCoverageStateNotSetDarwinNotificationName,
                now: { Date() }
            )
        )
}
