import SwiftUI

/// 本体アプリの最初の画面。読み取った時点の一覧を出し、チャットの会話の画面へ進む。
/// 初回の案内をまだ終えていない時は、その上に初回の案内を出す。
/// 下端に「スクリーンショットから読む」(直近のスクリーンショットを選ぶ画面へ進む) と取り込みを始める入口を出し、
/// 取り込み中はどの画面へ進んでも取り込み中の表示と停止の操作を出す
struct ContentView: View {
    /// 取り込みの状態
    @Environment(ScreenCaptureController.self) private var screenCaptureController
    /// 同意の画面を開いているか。入口を押した時に true にし、取り込みが始まった時に false にして閉じる
    @State private var isScreenCaptureConsentPresented = false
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
                            openConsent: { isScreenCaptureConsentPresented = true },
                            openScreenshots: { isRecentScreenshotsPresented = true }
                        )
                    }
                }
                // 同意の画面を開くかどうかを、入口 (取り込み中は画面から消える) ではなく、常に画面にあるこの view が持つ。
                // 入口の中のリンクで開くと、取り込みが始まって入口が消えた時に、開いた画面へ状態が届くかが入口の有無に左右される
                .navigationDestination(isPresented: $isScreenCaptureConsentPresented) {
                    ScreenCaptureConsentView(status: screenCaptureController.status, start: { screenCaptureController.start() })
                }
                .navigationDestination(isPresented: $isRecentScreenshotsPresented) {
                    RecentScreenshotsView()
                        .poppoScreenBackground()
                        // ja: スクリーンショット
                        .navigationTitle(Text("Screenshots"))
                }
                .onChange(of: screenCaptureController.status) {
                    if screenCaptureController.status == .capturing {
                        isScreenCaptureConsentPresented = false
                    }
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
            if screenCaptureController.status == .capturing {
                ScreenCaptureCapturingBar(
                    failedToStop: screenCaptureController.stopFailureDescription != nil,
                    stop: { screenCaptureController.stop() }
                )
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
        .environment(makeOnDeviceScreenCaptureController(latestReadingFileURL: nil, diagnosticsFileURL: nil, readingHistoryDirectoryURL: nil))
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
