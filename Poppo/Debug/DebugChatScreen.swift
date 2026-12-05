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

/// 開発用のチャットの画面の、発言の並べ方
nonisolated enum DebugChatScreenLayout: Sendable {
    /// 相手の発言を左、利用者自身の発言を右に寄せた吹き出しで並べる (LINE・iMessage の形)
    case bubble
    /// 全員の発言を左に並べ、発言ごとに名前と時刻の見出しを本文の上に出す (Slack・Discord の形)
    case thread
}

/// 全員の発言が左に並ぶ形 (DebugChatScreenLayout.thread) で、スクロールしながら録画する開発用のチャットの画面に上から順に出す発言。
/// 12 個: iPhone 17 の画面で、発言の並ぶ範囲の 1.5 倍ほどの高さになる数。一番上と一番下で止めた時に、どの発言もどちらかで全体が映る
/// (2 倍を超えると、どちらでも端で切れる発言が出る)。録り方は PoppoTests/CaptureVideoSamples/README.md
nonisolated let debugChatScrollThreadMessages = [
    DebugChatScreenMessage(speakerName: "Alice Moreau", text: "Morning! Did everyone get the agenda for today's sync?", isFromUser: false, translatedText: "おはよう！今日の打ち合わせの議題は届きましたか？"),
    DebugChatScreenMessage(speakerName: "Ben Carter", text: "Got it, thanks. I added two items about the release.", isFromUser: false, translatedText: "届きました、ありがとう。リリースについて 2 つ足しました。"),
    DebugChatScreenMessage(speakerName: "Chloe Park", text: "Can we move the sync to 3 PM? I have a dentist appointment.", isFromUser: false, translatedText: "打ち合わせを午後 3 時に移せますか？歯医者の予約があります。"),
    DebugChatScreenMessage(speakerName: "Alice Moreau", text: "Sure, 3 PM works for me.", isFromUser: false, translatedText: "いいですよ、午後 3 時で大丈夫です。"),
    DebugChatScreenMessage(speakerName: "Ben Carter", text: "Same here. I will update the invite.", isFromUser: false, translatedText: "私も大丈夫です。招待を直しておきます。"),
    DebugChatScreenMessage(speakerName: "Daniel Weber", text: "Quick question: is the staging server down for anyone else?", isFromUser: false, translatedText: "ちょっと質問です。ステージングのサーバーが落ちているのは私だけですか？"),
    DebugChatScreenMessage(speakerName: "Chloe Park", text: "It was restarted a few minutes ago. Try again now.", isFromUser: false, translatedText: "数分前に再起動されました。もう一度試してください。"),
    DebugChatScreenMessage(speakerName: "Daniel Weber", text: "Works now, thank you!", isFromUser: false, translatedText: "動きました、ありがとう！"),
    DebugChatScreenMessage(speakerName: "Alice Moreau", text: "Reminder: please review the design doc before Friday.", isFromUser: false, translatedText: "お知らせ: 金曜日までに設計の文書を読んでください。"),
    DebugChatScreenMessage(speakerName: "Ben Carter", text: "I left a few comments on the second section.", isFromUser: false, translatedText: "2 つ目の節にいくつかコメントを残しました。"),
    DebugChatScreenMessage(speakerName: "Chloe Park", text: "Thanks, I will reply to them this afternoon.", isFromUser: false, translatedText: "ありがとう、今日の午後に返事します。"),
    DebugChatScreenMessage(speakerName: "Daniel Weber", text: "Does anyone want to grab lunch together?", isFromUser: false, translatedText: "誰か一緒にお昼を食べに行きませんか？"),
]

/// 吹き出しの形 (DebugChatScreenLayout.bubble) で、スクロールしながら録画する開発用のチャットの画面に上から順に出す発言。
/// 14 個: iPhone 17 の画面で、発言の並ぶ範囲の 1.5 倍ほどの高さになる数 (理由は debugChatScrollThreadMessages と同じ)
nonisolated let debugChatScrollBubbleMessages = [
    DebugChatScreenMessage(speakerName: debugChatScreenPartnerName, text: "Hey, are you free this weekend?", isFromUser: false, translatedText: "ねえ、今週末は空いてる？"),
    DebugChatScreenMessage(speakerName: debugChatScreenUserName, text: "I think so. What's the plan?", isFromUser: true, translatedText: "たぶん空いてるよ。どうするの？"),
    DebugChatScreenMessage(speakerName: debugChatScreenPartnerName, text: "There is a food market near the river on Saturday.", isFromUser: false, translatedText: "土曜日に川の近くで食べ物の市場があるの。"),
    DebugChatScreenMessage(speakerName: debugChatScreenPartnerName, text: "They have fresh bread and good coffee.", isFromUser: false, translatedText: "焼きたてのパンとおいしいコーヒーがあるよ。"),
    DebugChatScreenMessage(speakerName: debugChatScreenUserName, text: "Sounds great! What time does it open?", isFromUser: true, translatedText: "いいね！何時に開くの？"),
    DebugChatScreenMessage(speakerName: debugChatScreenPartnerName, text: "It opens at nine in the morning.", isFromUser: false, translatedText: "朝 9 時に開くよ。"),
    DebugChatScreenMessage(speakerName: debugChatScreenPartnerName, text: "Let's go early before it gets crowded.", isFromUser: false, translatedText: "混む前に早めに行こう。"),
    DebugChatScreenMessage(speakerName: debugChatScreenUserName, text: "Okay. Should I bring anything?", isFromUser: true, translatedText: "わかった。何か持っていこうか？"),
    DebugChatScreenMessage(speakerName: debugChatScreenPartnerName, text: "Maybe a bag for the vegetables.", isFromUser: false, translatedText: "野菜を入れる袋があるといいかも。"),
    DebugChatScreenMessage(speakerName: debugChatScreenUserName, text: "Got it. I will meet you at the bridge.", isFromUser: true, translatedText: "了解。橋のところで会おう。"),
    DebugChatScreenMessage(speakerName: debugChatScreenPartnerName, text: "Perfect. My brother might join us too.", isFromUser: false, translatedText: "完璧。弟も来るかもしれない。"),
    DebugChatScreenMessage(speakerName: debugChatScreenUserName, text: "The more the merrier!", isFromUser: true, translatedText: "人数が多いほど楽しいね！"),
    DebugChatScreenMessage(speakerName: debugChatScreenPartnerName, text: "See you on Saturday then.", isFromUser: false, translatedText: "じゃあ土曜日にね。"),
    DebugChatScreenMessage(speakerName: debugChatScreenUserName, text: "See you!", isFromUser: true, translatedText: "またね！"),
]

/// 全員の発言が左に並ぶ形 (DebugChatScreenLayout.thread) の画面で、上から index 番目 (0 から) の発言の見出しに出す時刻
nonisolated func debugChatThreadMessageTime(index: Int) -> String {
    // 10:30 から 1 分ずつ: 発言ごとに違う時刻を出し、名前と時刻の見出しの形にするため。どの時刻でも見出しの形は同じ
    "10:\(30 + index) AM"
}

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

/// 開発用のチャットの画面。正解のデータの発言 (messages) を layout の形で並べ、下に文字入力欄を置く。
/// 画面を録画し、取り込みの代わりに読み取りの流れへ流す動画を作るために使う (手順は PoppoTests/CaptureVideoSamples/README.md)。
/// 上部の保存の操作で、debugChatScreenMessages の会話の読み取り結果をキーボードが読む場所に保存する (キーボードに、この会話の訳と返信案を出すため)
struct DebugChatScreenView: View {
    /// 画面に上から順に出す発言
    let messages: [DebugChatScreenMessage]
    /// 発言の並べ方
    let layout: DebugChatScreenLayout
    /// 入力欄に入力している文。録画のためにキーボードを出すだけで、送らない
    @State private var enteredText = ""
    /// 直前の保存の結果を表す文。まだ保存していない時は nil。
    /// 発言の並ぶ範囲に出すと録画で発言として読まれるため、画面の上部 (発言の抜き出しが読まない段) の保存の操作の文として出す
    @State private var savingResultText: String?

    var body: some View {
        ScrollView {
            // 12・14・10・18: 一般的なチャットアプリの吹き出しに近い間隔と角丸にし、録画を実際のチャットの画面に近い見た目で読み取りに通すため。
            // 値を変えると録画の映像が変わるため、変えた時は録画を録り直す (PoppoTests/CaptureVideoSamples/README.md)
            switch layout {
            case .bubble:
                VStack(spacing: 12) {
                    ForEach(Array(messages.enumerated()), id: \.offset) { _, message in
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
            case .thread:
                // 16・36・10・2・6: Slack・Discord の発言の間隔・アイコンの大きさ・アイコンと本文の間・見出しと本文の間・名前と時刻の間に近づけ、
                // 全員の発言が左に並ぶ画面に近い見た目で読み取りに通すため。
                // 値を変えると録画の映像が変わるため、変えた時は録画を録り直す (PoppoTests/CaptureVideoSamples/README.md)
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(messages.enumerated()), id: \.offset) { index, message in
                        HStack(alignment: .top, spacing: 10) {
                            // アイコンは文字を入れない丸にする (文字を入れると、アイコンの文字が発言として読まれるため)。
                            // 0.4: 背景と区別できる薄い色にし、アイコンらしく見せるため。濃さは読み取りに関わらない
                            Circle()
                                .fill(Color.accentColor.opacity(0.4))
                                .frame(width: 36, height: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(verbatim: message.speakerName)
                                        .bold()
                                    Text(verbatim: debugChatThreadMessageTime(index: index))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Text(verbatim: message.text)
                            }
                            // 0: 本文が画面の右端まで届く長さの時に、余白を取らず本文に幅を譲るため
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding()
            }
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
