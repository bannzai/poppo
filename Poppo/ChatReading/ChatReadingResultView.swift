import SwiftUI

/// 読み取りの結果 (発言ごとの翻訳と、返信案) を出す画面。返信案はコピーできる
struct ChatReadingResultView: View {
    /// 画面の上から下の順の発言と、その翻訳
    let messages: [TranslatedMessage]
    /// 返信案。作れなかった時は空
    let replySuggestions: [ReplySuggestion]

    var body: some View {
        List {
            ChatReadingResultSections(messages: messages, replySuggestions: replySuggestions)
        }
        .poppoScreenBackground()
    }
}

/// 読み取りの結果の 2 つのセクション (発言ごとの翻訳と、返信案)。List の中に置く。
/// 読み取りの画面と、読み取った時点を見返す会話の画面の両方で使う。返信案はコピーできる
struct ChatReadingResultSections: View {
    /// 画面の上から下の順の発言と、その翻訳
    let messages: [TranslatedMessage]
    /// 返信案。作れなかった時は空
    let replySuggestions: [ReplySuggestion]
    /// 直前にコピーした返信案の、replySuggestions の中の位置。コピーするまでは nil
    @State private var copiedReplySuggestionIndex: Int?

    var body: some View {
        Section {
            ForEach(messages.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 4) {
                    if let speakerName = messages[index].speakerName {
                        Text(verbatim: speakerName)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.poppoSecondaryText)
                    }
                    Text(verbatim: messages[index].translatedText)
                    Text(verbatim: messages[index].originalText)
                        .font(.footnote)
                        .foregroundStyle(.poppoSecondaryText)
                }
            }
            .listRowBackground(Color.poppoSurface)
        } header: {
            // ja: 翻訳
            Text("Translation")
        }
        Section {
            if replySuggestions.isEmpty {
                // ja: 今この端末では返信案を作れません
                Text("Reply suggestions aren't available on this device right now")
                    .foregroundStyle(.poppoSecondaryText)
                    .listRowBackground(Color.poppoSurface)
            } else {
                ForEach(replySuggestions.indices, id: \.self) { index in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: replySuggestions[index].text)
                            Text(verbatim: replySuggestions[index].meaning)
                                .font(.footnote)
                                .foregroundStyle(.poppoSecondaryText)
                        }
                        Spacer()
                        Button {
                            copy(replySuggestion: replySuggestions[index], pasteboard: .general)
                            copiedReplySuggestionIndex = index
                        } label: {
                            if copiedReplySuggestionIndex == index {
                                // ja: コピーしました
                                Label("Copied", systemImage: "checkmark")
                            } else {
                                // ja: コピー
                                Label("Copy", systemImage: "doc.on.doc")
                            }
                        }
                        .buttonStyle(.borderless)
                        // 根で主な文の色を当てているため、押せる文の色を明示する (当てないと主な文の色で出て、押せると分からない)
                        .foregroundStyle(.poppoAccent)
                        .accessibilityIdentifier("reply_copy_button_\(index)")
                    }
                }
                .listRowBackground(Color.poppoSurface)
            }
        } header: {
            // ja: 返信案
            Text("Reply suggestions")
        }
    }
}
