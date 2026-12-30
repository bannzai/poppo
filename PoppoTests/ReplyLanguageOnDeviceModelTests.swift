import Foundation
import Testing

@testable import Poppo

// 端末内のモデル (Foundation Models) が作る返信の文の言語を、本物のモデルで確かめる。
// 英語のチャットを読んだのに、返信案が日本語で出た (TestFlight のビルド 13 の実機) 原因が、
// 発言の一覧にキーボードの中の日本語の文が混ざったことか、指示の文 (replyInstructions) かを見分けるための測定。
// モデルが使える Mac の simulator でだけ動く (GitHub-hosted runner の simulator では使えない見込み。AGENTS.md「simulator で確かめられないこと」) ため、
// 環境変数 POPPO_ON_DEVICE_MODEL_CHECK がある時だけ流す (xcodebuild には TEST_RUNNER_POPPO_ON_DEVICE_MODEL_CHECK=1 で渡す)

/// 返信の文の言語を確かめる発言の一覧の種類
nonisolated enum ReplyLanguageCheckInput: String, CaseIterable, Sendable {
    /// 英語のチャットの発言だけ (キーボードを除いて読めた時の一覧)
    case cleanEnglish
    /// 英語の発言に、Poppo のキーボードの中の文 (訳文・返信案の意味・見出し) が発言として混ざった一覧 (ビルド 13 までの読み方で、キーボードを読んだ時)
    case pollutedByPoppoKeyboard
    /// 英語の発言に、システムの日本語のキーボードの文字 (候補の列とキー) が発言として混ざった一覧
    case pollutedBySystemKanaKeyboard
    /// 英語の発言の後に、利用者自身の日本語の発言がある一覧 (相手の言語で返すかを見る)
    case englishWithJapaneseOwnMessage
}

/// 英語のチャットの発言 (通しの再現の最初のチャット closedLoopDesignTeamMessages の発言)
private let replyLanguageCheckEnglishMessages = closedLoopDesignTeamMessages.map { ExtractedMessage(text: $0.text, isFromUser: $0.isFromUser) }

/// input の種類の発言の一覧を返す
private func replyLanguageCheckMessages(input: ReplyLanguageCheckInput) -> [ExtractedMessage] {
    switch input {
    case .cleanEnglish:
        replyLanguageCheckEnglishMessages
    case .pollutedByPoppoKeyboard:
        // 直す前の読み方で通しの再現 (PoppoTests/ClosedLoopKeyboardSessionTests.swift) を流した時に、発言として読まれた行の形
        replyLanguageCheckEnglishMessages + [
            ExtractedMessage(text: "2 秒前", isFromUser: false),
            ExtractedMessage(text: "Retranslate", isFromUser: false),
            ExtractedMessage(text: "設定のリンクを最後の手順に移せるかもしれません。", isFromUser: false),
            ExtractedMessage(text: "We could move the settings link to the last step.", isFromUser: false),
            ExtractedMessage(text: "Sounds good, thanks!", isFromUser: false),
            ExtractedMessage(text: "いいですね、ありがとう！", isFromUser: false),
            ExtractedMessage(text: "I will check it this afternoon.", isFromUser: false),
            ExtractedMessage(text: "今日の午後に確認します。", isFromUser: false),
        ]
    case .pollutedBySystemKanaKeyboard:
        replyLanguageCheckEnglishMessages + [
            ExtractedMessage(text: "ありがとう 了解です お疲れ様です よろしく", isFromUser: false),
            ExtractedMessage(text: "あ か さ", isFromUser: false),
            ExtractedMessage(text: "た な は 空白", isFromUser: false),
            ExtractedMessage(text: "ABC ま や ら 改行", isFromUser: false),
        ]
    case .englishWithJapaneseOwnMessage:
        replyLanguageCheckEnglishMessages + [ExtractedMessage(text: "了解です、あとで見ます", isFromUser: true)]
    }
}

/// 端末内のモデルで input の一覧から返信の文を 3 回作り、文と、日本語の文字が入った文の数を出力する。
/// 10 分で打ち切る: 返信の文を 1 回作るのに Mac の simulator で数秒から 20 秒ほどかかり、3 回で 1 分前後のため、止まった時にだけ当たる長さ。
/// どの一覧でも相手の発言は英語なので、日本語の文字が入った返信の文が 1 つも無いこと
@Test(
    .enabled(if: ProcessInfo.processInfo.environment["POPPO_ON_DEVICE_MODEL_CHECK"] != nil),
    .timeLimit(.minutes(10)),
    arguments: ReplyLanguageCheckInput.allCases
)
func onDeviceModelRepliesInChatLanguage(input: ReplyLanguageCheckInput) async throws {
    try #require(canGenerateReplies(replyModel: .onDevice), "端末内のモデルが使えない")
    var japaneseReplyCount = 0
    var replyCount = 0
    // 3 回: モデルの答えは呼ぶたびに変わるため、1 回のたまたまの結果で決めない
    for run in 1...3 {
        let replyTexts = try await generateReplyTexts(messages: replyLanguageCheckMessages(input: input), replyModel: .onDevice, chatPartnerRelationship: nil, replyGuidance: nil)
        replyCount += replyTexts.count
        japaneseReplyCount += replyTexts.filter { containsJapaneseCharacter(text: $0) }.count
        print("REPLY_LANGUAGE input=\(input.rawValue) run=\(run) replies=\(replyTexts)")
    }
    print("REPLY_LANGUAGE_SUMMARY input=\(input.rawValue) japanese=\(japaneseReplyCount) total=\(replyCount)")
    #expect(japaneseReplyCount == 0)
}

/// 端末内のモデルで、チャットに書いた返信の指示 (replyGuidance。nil は書いていない) を渡して英語のチャットの返信の文を 3 回作り、文を出力する
/// (指示が返信の文にどう効くかを、出力を読んで比べるための測定)。10 分で打ち切る理由と 3 回作る理由は onDeviceModelRepliesInChatLanguage と同じ。
/// 指示を日本語で書いても相手の発言は英語なので、日本語の文字が入った返信の文が 1 つも無いこと
@Test(
    .enabled(if: ProcessInfo.processInfo.environment["POPPO_ON_DEVICE_MODEL_CHECK"] != nil),
    .timeLimit(.minutes(10)),
    arguments: [String?.none, "敬語で短く", "Always start the reply with the word Captain"]
)
func onDeviceModelKeepsChatLanguageWithReplyGuidance(replyGuidance: String?) async throws {
    try #require(canGenerateReplies(replyModel: .onDevice), "端末内のモデルが使えない")
    var japaneseReplyCount = 0
    for run in 1...3 {
        let replyTexts = try await generateReplyTexts(
            messages: replyLanguageCheckEnglishMessages, replyModel: .onDevice, chatPartnerRelationship: nil, replyGuidance: replyGuidance)
        japaneseReplyCount += replyTexts.filter { containsJapaneseCharacter(text: $0) }.count
        print("REPLY_GUIDANCE guidance=\(replyGuidance ?? "none") run=\(run) replies=\(replyTexts)")
    }
    #expect(japaneseReplyCount == 0)
}
