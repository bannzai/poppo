import SwiftUI

extension View {
    /// チャットの返信の指示を書く表示を付けて返す。title は見出し、isPresented は出しているか、enteredReplyGuidance は欄の文、
    /// save は「保存」を押した時に呼ぶ処理 (空の文の保存は、指示を外す)
    func replyGuidanceAlert(title: Text, isPresented: Binding<Bool>, enteredReplyGuidance: Binding<String>, save: @escaping () -> Void) -> some View {
        alert(title, isPresented: isPresented) {
            // ja: 例: 敬語で短く
            TextField(text: enteredReplyGuidance, prompt: Text("Example: keep it short and polite")) {
                // ja: 返信の指示
                Text("Notes for replies")
            }
            .accessibilityIdentifier("reading_moment_reply_guidance_field")
            Button(action: save) {
                // ja: 保存
                Text("Save")
            }
            .accessibilityIdentifier("reading_moment_reply_guidance_save")
            Button(role: .cancel) {
            } label: {
                // ja: キャンセル
                Text("Cancel")
            }
        } message: {
            // ja: このチャットの返信案を作る時に従う指示を書けます (例: 敬語で短く)。次に読んだ時から使います
            Text("Write notes to follow when suggesting replies in this chat, such as “keep it short and polite”. Used from your next reading")
        }
    }
}
