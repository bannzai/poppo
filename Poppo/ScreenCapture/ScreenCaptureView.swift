import SwiftUI
import Translation

/// 取り込みを始める入口と、スクリーンショットから読む入口。最初の画面の下端に縦に並べて出す。直前の取り込みがエラーで止まった時はそのことも出す
struct ScreenCaptureEntryView: View {
    /// 今の取り込みの状態
    let status: ScreenCaptureStatus
    /// 取り込みが終わった時に、読み取り結果を削除できなかったか
    let failedToDeleteLatestReading: Bool
    /// 取り込みの入口を押した時に呼ぶ処理。まだ同意していなければ同意のアラートを出し、同意済みなら取り込みを始める
    let startScreenCapture: () -> Void
    /// スクリーンショットの入口を押した時に呼ぶ処理。直近のスクリーンショットを選ぶ画面を開く
    let openScreenshots: () -> Void
    /// 入口の記号を置く幅。縦に並べた 2 つの入口で、記号の幅が違っても文の書き出しをそろえるために同じ幅にする。
    /// 28: body の大きさの photo.on.rectangle (2 つの記号のうち広い方) が収まる幅。文字の大きさの設定に合わせて広げる
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 28

    var body: some View {
        VStack(spacing: 8) {
            if status == .failed {
                ScreenCaptureFailedText()
            }
            if failedToDeleteLatestReading {
                // ja: キーボードに出す翻訳を消せませんでした
                Text("Couldn't clear the translations shown on the keyboard")
                    .font(.footnote)
                    .foregroundStyle(.poppoError)
                    .accessibilityIdentifier("screen_capture_delete_failed")
            }
            // 12: 2 つの入口が別の操作だと分かるよう、文と文の間隔 (8) より広く空ける
            VStack(spacing: 12) {
                Button(action: openScreenshots) {
                    Label {
                        // ja: スクリーンショット
                        Text("Screenshot")
                    } icon: {
                        Image(systemName: "photo.on.rectangle")
                            .frame(width: iconWidth)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PoppoTintedButtonStyle())
                .accessibilityIdentifier("read_screenshot_link")
                Button(action: startScreenCapture) {
                    Label {
                        // ja: 画面の取り込み
                        Text("Screen capture")
                    } icon: {
                        Image(systemName: "record.circle")
                            .frame(width: iconWidth)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PoppoTintedButtonStyle())
                .accessibilityIdentifier("screen_capture_start_link")
            }
        }
        .padding()
        .background(.poppoBackground)
    }
}

/// 取り込み中であることと、停止の操作を出す帯。取り込み中は、本体アプリのどの画面でも下端に出す。
/// 直前の停止の操作で止められなかった時は、そのことも出す (停止の操作はそのまま出し、もう一度止められるようにする)
struct ScreenCaptureCapturingBar: View {
    /// 直前の停止の操作で、取り込みを止められなかったか
    let failedToStop: Bool
    /// 停止の操作をした時に呼ぶ処理。取り込みを止める
    let stop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if failedToStop {
                // ja: 画面の取り込みを止められませんでした
                Text("Couldn't stop screen capture")
                    .font(.footnote)
                    .foregroundStyle(.poppoError)
                    .accessibilityIdentifier("screen_capture_stop_failed")
            }
            HStack {
                Label {
                    // ja: 画面を取り込んでいます
                    Text("Capturing your screen")
                } icon: {
                    Image(systemName: "record.circle")
                        .foregroundStyle(.poppoError)
                }
                .accessibilityIdentifier("screen_capture_capturing_label")
                Spacer()
                Button(role: .destructive, action: stop) {
                    // ja: 停止
                    Text("Stop")
                }
                .buttonStyle(.poppoErrorFilled)
                .accessibilityIdentifier("screen_capture_stop_button")
            }
        }
        .padding()
        .background(.poppoSurface)
    }
}

/// 取り込みの間の翻訳に使う言語が端末に入っていないことと、ダウンロードの操作を出す帯。本体アプリのどの画面でも下端に出す
struct TranslationLanguageDownloadBar: View {
    /// 訳せなかった原文の言語
    let source: Locale.Language
    /// 訳す先の言語
    let target: Locale.Language
    /// 言語のダウンロードが終わった時に呼ぶ処理
    let finishDownload: @MainActor () -> Void
    /// 言語のダウンロードをシステムに頼むための設定。利用者がダウンロードを選ぶまでは nil
    @State private var languageDownloadConfiguration: TranslationSession.Configuration?

    var body: some View {
        // 文字を大きくする設定 (Dynamic Type) で帯が画面の高さに収まらない時も全文を読めるよう、見出しと説明だけを縦に送れるようにする。
        // ボタンは送らずに、いつも押せる位置に置く
        ViewThatFits(in: .vertical) {
            VStack(alignment: .leading, spacing: 8) {
                explanation
                downloadButton
            }
            VStack(alignment: .leading, spacing: 8) {
                ScrollView {
                    explanation
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                // 文の続きがあることを伝える
                .scrollIndicatorsFlash(onAppear: true)
                // システムは送れる範囲の端の文字をぼかす。送れる高さが 1〜2 行しか無い時に、ぼけた行が読めなくなるため消す
                .scrollEdgeEffectHidden(true, for: .all)
                downloadButton
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.poppoSurface)
        // ダウンロードを利用者が取りやめた時と、まだダウンロードの途中の時は、帯を残す
        .languageDownloadTask(configuration: languageDownloadConfiguration, finish: finishDownload)
    }

    /// 言語が足りないことを伝える見出しと、ダウンロードの後にすることの説明。文は省略せず、要る高さのまま出す
    private var explanation: some View {
        VStack(alignment: .leading, spacing: 8) {
            // ja: 翻訳用の言語が必要です
            Text("Translation language needed")
                .font(.headline)
            // ja: 言語をダウンロードしてからキーボードでもう一度「返信を書く」を押してください
            Text("Download the language and tap '\(Text("Write a reply"))' on the keyboard again")
                .font(.footnote)
                .foregroundStyle(.poppoSecondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 言語のダウンロードをシステムに頼むボタン。文は省略せず、要る高さのまま出す
    private var downloadButton: some View {
        Button {
            languageDownloadConfiguration = nextLanguageDownloadConfiguration(
                current: languageDownloadConfiguration,
                source: source,
                target: target
            )
        } label: {
            // ja: 言語をダウンロード
            Text("Download language")
        }
        .buttonStyle(.poppoAccentFilled)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("screen_capture_language_download_button")
    }
}

/// 取り込みがエラーで始められなかった、または止まったことを伝える文
private struct ScreenCaptureFailedText: View {
    var body: some View {
        // ja: エラーで画面の取り込みが止まりました
        Text("Screen capture stopped because of an error")
            .font(.footnote)
            .foregroundStyle(.poppoError)
            .accessibilityIdentifier("screen_capture_failed")
    }
}
