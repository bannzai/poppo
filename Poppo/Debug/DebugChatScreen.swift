#if DEBUG
import SwiftUI

/// 開発用のチャットの画面に出す 1 つの発言と、その発言の訳。画面に出す発言の正解 (翻訳に回るべき文と発言者) で、
/// 画面を録画した動画を取り込みの代わりに流すテスト (PoppoTests/CaptureVideoReplayTests.swift) が、翻訳に渡された原文と比べる
nonisolated struct DebugChatScreenMessage: Sendable {
    /// 発言した人の名前。利用者自身の発言では debugChatScreenUserName
    let speakerName: String
    /// 画面に出す発言の文
    let text: String
    /// 利用者自身の発言か。true の発言は右に寄った吹き出しで出す
    let isFromUser: Bool
    /// 発言の訳。キーボードに出す読み取り結果の訳文として保存する
    let translatedText: String
}

/// 開発用のチャットの画面の相手の名前。画面の上部に出す
nonisolated let debugChatScreenPartnerName = "Lena Hartmann"

/// 開発用のチャットの画面で、利用者自身を指す名前。画面には出さず、正解のデータの発言者として使う
nonisolated let debugChatScreenUserName = "Me"

/// 開発用のチャットの画面に上から順に出す発言。
/// 4 つ: Poppo のキーボード (高さ 340pt) を出したままでも、iPhone 17 の画面でキーボードより上にすべての発言が収まる数
nonisolated let debugChatScreenMessages = [
    DebugChatScreenMessage(
        speakerName: debugChatScreenPartnerName,
        text: "Are we still on for dinner on Friday?",
        isFromUser: false,
        translatedText: "金曜日の夕食の予定はまだ大丈夫ですか？"
    ),
    DebugChatScreenMessage(
        speakerName: debugChatScreenPartnerName,
        text: "I booked a table at the Italian place.",
        isFromUser: false,
        translatedText: "イタリアンのお店に席を予約しました。"
    ),
    DebugChatScreenMessage(
        speakerName: debugChatScreenUserName,
        text: "Yes! What time should we meet?",
        isFromUser: true,
        translatedText: "はい！何時に会いましょうか？"
    ),
    DebugChatScreenMessage(
        speakerName: debugChatScreenPartnerName,
        text: "Let's meet at the station at seven.",
        isFromUser: false,
        translatedText: "7 時に駅で会いましょう。"
    ),
]

/// 開発用のチャットの画面の会話に対する返信案。キーボードに出す読み取り結果の返信案として保存する
nonisolated let debugChatScreenReplySuggestions = [
    ReplySuggestion(text: "Great, see you at the station!", meaning: "いいですね、駅で会いましょう！"),
    ReplySuggestion(text: "Could we meet a little later instead?", meaning: "代わりに少し遅くに会えますか？"),
    ReplySuggestion(text: "Thanks for booking the table.", meaning: "席を予約してくれてありがとうございます。"),
]

/// 開発用のチャットの画面の会話を読んだ時の読み取り結果 (発言ごとの原文と訳と、返信案)。capturedAt は読んだ時刻。
/// 画面を録画する時にキーボードへ出す内容で、録画を流すテストは、翻訳の偽物がこの訳と返信案を返す
nonisolated func debugChatScreenLatestReading(capturedAt: Date) -> LatestReading {
    LatestReading(
        capturedAt: capturedAt,
        messages: debugChatScreenMessages.map { TranslatedMessage(originalText: $0.text, translatedText: $0.translatedText) },
        replySuggestions: debugChatScreenReplySuggestions
    )
}

/// 開発用のチャットの画面。正解のデータ (debugChatScreenMessages) の発言を吹き出しで並べ、下に文字入力欄を置く。
/// 入力欄で Poppo のキーボードを出したまま画面を録画し、取り込みの代わりに読み取りの流れへ流す動画を作るために使う (手順は PoppoTests/CaptureVideoSamples/README.md)。
/// 上部の保存の操作で、この会話の読み取り結果をキーボードが読む場所に保存する (キーボードに、この会話の訳と返信案を出すため)
struct DebugChatScreenView: View {
    /// 入力欄に入力している文。録画のためにキーボードを出すだけで、送らない
    @State private var enteredText = ""
    /// 直前の保存の結果を表す文。まだ保存していない時は nil。
    /// 発言の並ぶ範囲に出すと録画で発言として読まれるため、画面の上部 (発言の抜き出しが読まない段) の保存の操作の文として出す
    @State private var savingResultText: String?

    var body: some View {
        ScrollView {
            // 12・14・10・18: 一般的なチャットアプリの吹き出しに近い間隔と角丸にし、録画を実際のチャットの画面に近い見た目で読み取りに通すため。
            // 値を変えると録画の映像が変わるため、変えた時は録画を録り直す (PoppoTests/CaptureVideoSamples/README.md)
            VStack(spacing: 12) {
                ForEach(Array(debugChatScreenMessages.enumerated()), id: \.offset) { _, message in
                    HStack {
                        if message.isFromUser {
                            // 60: 右に寄った吹き出しの左に画面の幅の 2 割ほどの余白を残し、発言の抜き出しが利用者自身の発言と見分けられるようにするため
                            // (isShiftedRight(lines:) は左の余白が画面の幅の 2 割以上の行を右に寄った発言とみなす)
                            Spacer(minLength: 60)
                        }
                        Text(verbatim: message.text)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .foregroundStyle(message.isFromUser ? Color.white : Color.primary)
                            .background(
                                message.isFromUser ? Color.blue : Color(.secondarySystemBackground),
                                in: .rect(cornerRadius: 18)
                            )
                        if !message.isFromUser {
                            // 60: 左に寄った吹き出しが画面の右端まで届かないようにし、右に寄った発言と見分けられるようにするため
                            Spacer(minLength: 60)
                        }
                    }
                }
            }
            .padding()
        }
        .safeAreaInset(edge: .bottom) {
            TextField(text: $enteredText) {
                Text(verbatim: "Message")
            }
            .textFieldStyle(.roundedBorder)
            .padding()
            .background(.bar)
            .accessibilityIdentifier("debug_dev_chat_text_field")
        }
        .navigationTitle(Text(verbatim: debugChatScreenPartnerName))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button {
                saveLatestReading()
            } label: {
                // 保存していない間は、押すと保存する操作であることを出す
                Text(verbatim: savingResultText ?? "保存")
            }
            .accessibilityIdentifier("debug_dev_chat_save_reading")
        }
    }

    /// この会話の読み取り結果を、今読んだものとしてキーボードが読む場所に保存し、結果を savingResultText に入れる。
    /// 何度実行しても、最後に保存した 1 つだけが残る
    private func saveLatestReading() {
        guard let fileURL = latestReadingFileURL() else {
            savingResultText = "App Group なし"
            return
        }
        do {
            try save(latestReading: debugChatScreenLatestReading(capturedAt: Date()), fileURL: fileURL)
            savingResultText = "保存済み"
        } catch {
            savingResultText = "保存に失敗: \((error as NSError).domain) \((error as NSError).code)"
        }
    }
}
#endif
