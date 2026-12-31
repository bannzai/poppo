#if DEBUG
import SwiftUI

/// キーボードの「アプリで入力」の URL (replyGuidanceURL(chatID:)) を受け取った時に、そのチャットの返信の指示を書く表示を出す modifier。
/// どの画面へ進んでいても出せるよう、最初の画面の外側に付ける。履歴に無いチャットの URL と、ほかの URL では何も出さない
struct ReplyGuidanceURLAlertModifier: ViewModifier {
    /// 指示を書いているチャット。受け取る前は nil
    @State private var editingChat: Chat?
    /// 返信の指示を書く表示を出しているか
    @State private var isEditingReplyGuidance = false
    /// 入力中の返信の指示
    @State private var enteredReplyGuidance = ""
    /// 書いた指示を保存できなかったことを知らせる表示を出しているか
    @State private var isSaveFailurePresented = false

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                // キーボードが押す直前に保存した、書いている途中の文を、欄に出す前に取り込む。取り込めない時は頼みが残り、画面の状態が変わった時にもう一度扱われる
                try? applySharedKeyboardReplyGuidanceRequests()
                guard let chat = replyGuidanceEditingChat(url: url, directoryURL: readingHistoryDirectoryURL()) else {
                    return
                }
                editingChat = chat
                // 書いていない時は空の欄から書き始める
                enteredReplyGuidance = chat.replyGuidance ?? ""
                isEditingReplyGuidance = true
            }
            .replyGuidanceAlert(
                // ja: 「\(チャットの名前)」の返信の指示
                // ?? "": 表示を出す時は、必ずチャットを先に置く。表示を出していない間だけ空になる
                title: Text("Notes for replies in '\(Text(verbatim: editingChat?.title ?? ""))'"),
                isPresented: $isEditingReplyGuidance,
                enteredReplyGuidance: $enteredReplyGuidance
            ) {
                if let editingChat {
                    isSaveFailurePresented = !changeReadingHistory(directoryURL: readingHistoryDirectoryURL()) {
                        try saveReplyGuidanceEnteredInApp(
                            chatID: editingChat.id, enteredReplyGuidance: enteredReplyGuidance, changedAt: Date(), directoryURL: $0,
                            keyboardChatsFileURL: keyboardChatsFileURL())
                    }
                }
            }
            // ja: 履歴を変更できませんでした
            .alert(Text("Couldn't update your readings"), isPresented: $isSaveFailurePresented) {
            }
    }
}

/// url (キーボードの「アプリで入力」の URL) が指すチャットを、directoryURL の履歴から探して返す。
/// ほかの URL の時・履歴にそのチャットが無い時・directoryURL が nil の時は nil
nonisolated func replyGuidanceEditingChat(url: URL, directoryURL: URL?) -> Chat? {
    guard let directoryURL, let chatID = replyGuidanceChatID(url: url) else {
        return nil
    }
    return loadChats(directoryURL: directoryURL).first { $0.id == chatID }
}
#endif
