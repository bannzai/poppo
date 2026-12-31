#if DEBUG
import SwiftUI

/// キーボードの「アプリで入力」の URL (replyGuidanceURL(chatID:)) を受け取った時に、そのチャットの返信の指示を書く画面を出す modifier。
/// どの画面へ進んでいても出せるよう、最初の画面の外側に付ける。履歴に無いチャットの URL と、ほかの URL では何も出さない。
/// 書く画面を出している間に次の URL を受け取った時は、欄を、後から押した「アプリで入力」のチャットと文に替える (保存していない文は残らない)
struct ReplyGuidanceURLEditorModifier: ViewModifier {
    /// 返信の指示を書いているチャット。書く画面を出していない時は nil
    @State private var editingChat: Chat?
    /// 書く画面の欄の文
    @State private var enteredReplyGuidance = ""
    /// 書く画面の直前の「保存」で保存できなかったか
    @State private var failedToSave = false

    /// content に、URL の受け取りと、返信の指示を書く画面のシートを足した View を返す
    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                guard
                    let chat = replyGuidanceEditingChat(
                        url: url, requestsDirectoryURL: keyboardReplyGuidanceRequestsDirectoryURL(),
                        readingHistoryDirectoryURL: readingHistoryDirectoryURL(), keyboardChatsFileURL: keyboardChatsFileURL())
                else {
                    return
                }
                // 書いていない時は空の欄から書き始める
                enteredReplyGuidance = chat.replyGuidance ?? ""
                failedToSave = false
                editingChat = chat
            }
            .sheet(item: $editingChat) { chat in
                ReplyGuidanceEditorView(
                    chatTitle: chat.title, enteredReplyGuidance: $enteredReplyGuidance, failedToSave: $failedToSave,
                    onSave: {
                        changeReadingHistory(directoryURL: readingHistoryDirectoryURL()) {
                            try saveReplyGuidanceEnteredInApp(
                                chatID: chat.id, enteredReplyGuidance: enteredReplyGuidance, changedAt: Date(), directoryURL: $0,
                                keyboardChatsFileURL: keyboardChatsFileURL())
                        }
                    },
                    onClose: { editingChat = nil }
                )
                // シートは別の表示の階層に出るため、根で当てた見た目をここでも当てる
                .poppoThemed()
                // 下へなぞっただけで、書いた文が保存されずに消えないようにする。閉じるのは「キャンセル」と「保存」だけにする
                .interactiveDismissDisabled()
            }
    }
}

/// url (キーボードの「アプリで入力」の URL) が指すチャットを、readingHistoryDirectoryURL の履歴から探して返す。
/// 探す前に、キーボードが URL を開く直前に保存した文 (requestsDirectoryURL の頼み) を履歴に取り込み、keyboardChatsFileURL の一覧を書き直すため、返すチャットの指示はその文になる。
/// 取り込めない時は nil を返し、頼みは残る (画面の状態が変わった時にもう一度扱われる)。古い指示の画面で保存すると、残った頼みの文が失われるため。
/// ほかの URL の時・履歴にそのチャットが無い時・readingHistoryDirectoryURL が nil の時は nil
nonisolated func replyGuidanceEditingChat(
    url: URL, requestsDirectoryURL: URL?, readingHistoryDirectoryURL: URL?, keyboardChatsFileURL: URL?
) -> Chat? {
    guard let readingHistoryDirectoryURL, let chatID = replyGuidanceChatID(url: url) else {
        return nil
    }
    do {
        try applyKeyboardReplyGuidanceRequests(
            requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL,
            keyboardChatsFileURL: keyboardChatsFileURL)
    } catch {
        return nil
    }
    return loadChats(directoryURL: readingHistoryDirectoryURL).first { $0.id == chatID }
}

/// 返信の指示を、Poppo でないキーボードで書く画面。出るとすぐに欄にカーソルが入る
struct ReplyGuidanceEditorView: View {
    /// 指示を書くチャットの名前
    let chatTitle: String
    /// 欄の文
    @Binding var enteredReplyGuidance: String
    /// 直前の「保存」で保存できなかったか。その時は画面を閉じず、文を残してその旨を出す
    @Binding var failedToSave: Bool
    /// 欄の文を保存する処理。保存できたかを返す
    let onSave: () -> Bool
    /// この画面を閉じる処理。「キャンセル」を押した時と、保存できた時に呼ぶ
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            // 8: 説明・保存できなかった旨の文・欄が別のかたまりに見える間隔
            VStack(alignment: .leading, spacing: 8) {
                // ja: このチャットの返信案を作る時に従う指示を書けます (例: 敬語で短く)。次に読んだ時から使います
                Text("Write notes to follow when suggesting replies in this chat, such as “keep it short and polite”. Used from your next reading")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if failedToSave {
                    // ja: 履歴を変更できませんでした
                    Text("Couldn't update your readings")
                        .font(.footnote)
                        .foregroundStyle(.poppoError)
                        .accessibilityIdentifier("reply_guidance_editor_save_failed")
                }
                SystemKeyboardTextView(text: $enteredReplyGuidance)
            }
            .padding()
            .poppoScreenBackground()
            // 題と、どのチャットの指示かを分ける: 1 つの題に「「チャットの名前」の返信の指示」と並べると、名前が長い時に「返信の指示」の方が切れる
            // (キーボードの中の同じ見出しで、owner が 2026-12-31 に実機で見た)
            // ja: 返信の指示
            .navigationTitle(Text("Notes for replies"))
            .navigationSubtitle(Text(verbatim: chatTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onClose) {
                        // ja: キャンセル
                        Text("Cancel")
                    }
                    .accessibilityIdentifier("reply_guidance_editor_cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        failedToSave = !onSave()
                        if !failedToSave {
                            onClose()
                        }
                    } label: {
                        // ja: 保存
                        Text("Save")
                    }
                    .accessibilityIdentifier("reply_guidance_editor_save")
                }
            }
        }
    }
}

/// 始めに Poppo でないキーボードを出す、複数行の文の欄。text は欄の文
private struct SystemKeyboardTextView: UIViewRepresentable {
    /// 欄の文
    @Binding var text: String

    /// 欄の文の変化を text に書く delegate。UITextView が delegate に class を求めるため class にする
    final class Coordinator: NSObject, UITextViewDelegate {
        /// 欄の文
        var text: Binding<String>

        // class は memberwise initializer が自動で作られないため書く
        init(text: Binding<String>) {
            self.text = text
        }

        /// 利用者が書き換えた後の textView の文を、欄の文 (text) に書く
        func textViewDidChange(_ textView: UITextView) {
            text.wrappedValue = textView.text
        }
    }

    /// 欄の文の変化を受け取る delegate を作って返す
    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    /// 文の入っていない欄を作って返す。文は、続けて呼ばれる updateUIView が入れる
    func makeUIView(context: Context) -> SystemKeyboardUITextView {
        let textView = SystemKeyboardUITextView()
        textView.delegate = context.coordinator
        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.backgroundColor = .clear
        textView.accessibilityIdentifier = "reply_guidance_editor_text"
        return textView
    }

    /// textView の文を、欄の文 (text) に合わせる
    func updateUIView(_ textView: SystemKeyboardUITextView, context: Context) {
        context.coordinator.text = $text
        // 変換の途中の文を消さないよう、欄の外で文が替わった時だけ入れ直す
        if textView.text != text {
            textView.text = text
        }
    }
}

/// 始めに Poppo でないキーボードを出し、画面に出るとすぐにカーソルが入る UITextView。
/// iOS は前に使ったキーボードを出すため、「アプリで入力」を押した直後は Poppo のキーボードが出てしまう
private final class SystemKeyboardUITextView: UITextView {
    /// 始めに出すキーボード。文を書くキーボードが端末に無い時は、iOS が選ぶもの
    override var textInputMode: UITextInputMode? {
        systemKeyboardInputMode(activeInputModes: UITextInputMode.activeInputModes) ?? super.textInputMode
    }

    /// 画面に出た時に、欄にカーソルを入れる
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            becomeFirstResponder()
        }
    }
}

/// 端末で使えるキーボード (activeInputModes) のうち、文を書くキーボードで先頭のもの。無い時は nil
func systemKeyboardInputMode(activeInputModes: [UITextInputMode]) -> UITextInputMode? {
    activeInputModes.first { isSystemKeyboardLanguage(primaryLanguage: $0.primaryLanguage) }
}

/// キーボードの言語 (UITextInputMode.primaryLanguage) が、文を書くキーボードのものか。
/// Poppo のキーボード (PoppoKeyboard-Info.plist の PrimaryLanguage) と、絵文字のキーボードは false。
/// 絵文字のキーボードの言語が "emoji" なのは、iOS 27.0 の simulator の UITextInputMode.activeInputModes で確かめた (2026-12-31)
nonisolated func isSystemKeyboardLanguage(primaryLanguage: String?) -> Bool {
    primaryLanguage != nil && primaryLanguage != "mul" && primaryLanguage != "emoji"
}
#endif
