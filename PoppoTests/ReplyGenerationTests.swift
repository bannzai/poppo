import Foundation
import FoundationModels
import PoppoClaude
import Testing

@testable import Poppo

/// 端末内は Foundation Models の端末内のモデル (SystemLanguageModel) を、Private Cloud Compute は
/// Apple のサーバーで動くモデル (PrivateCloudComputeLanguageModel) を指すこと。
/// 取り違えると、端末内を選んだのに発言を端末の外へ送る
@Test func languageModelMatchesReplyModel() {
    #expect(languageModel(replyModel: .onDevice, apiKeyKeychainService: "unused") is SystemLanguageModel)
    #expect(languageModel(replyModel: .onDevice, apiKeyKeychainService: "unused") is PrivateCloudComputeLanguageModel == false)
    #expect(languageModel(replyModel: .privateCloudCompute, apiKeyKeychainService: "unused") is PrivateCloudComputeLanguageModel)
    #expect(languageModel(replyModel: .privateCloudCompute, apiKeyKeychainService: "unused") is SystemLanguageModel == false)
}

/// OpenAI は OpenAI の接続先とモデルを、Gemini は Gemini の OpenAI 互換の接続先とモデルを指し、API キーはそれぞれ自分のモデルの分を、
/// 渡した Keychain の service から読むこと。取り違えると、選んだ提供元と違う提供元へ発言とキーを送る
@Test func languageModelForOpenAIAndGeminiPointsAtOwnEndpointModelAndAPIKey() throws {
    #expect(
        languageModel(replyModel: .openAI, apiKeyKeychainService: "service-a") as? ChatCompletionsLanguageModel
            == ChatCompletionsLanguageModel(
                baseURL: try #require(URL(string: "https://api.openai.com/v1")),
                modelName: "gpt-6-luna",
                apiKeyReplyModel: .openAI,
                apiKeyKeychainService: "service-a"
            )
    )
    #expect(
        languageModel(replyModel: .gemini, apiKeyKeychainService: "service-b") as? ChatCompletionsLanguageModel
            == ChatCompletionsLanguageModel(
                baseURL: try #require(URL(string: "https://generativelanguage.googleapis.com/v1beta/openai")),
                modelName: "gemini-3.5-flash-lite",
                apiKeyReplyModel: .gemini,
                apiKeyKeychainService: "service-b"
            )
    )
}

/// Claude は、Anthropic の API の接続先と Claude Haiku 5.5 を指し、owner が作った client ID の App Attest で認証すること (API キーを使わない)。
/// 取り違えると、別の workspace に請求が行くか、高いモデルで作る
@Test func languageModelForClaudeAuthenticatesByAppAttestWithClientID() throws {
    let claudeLanguageModel = try #require(
        languageModel(replyModel: .claude, apiKeyKeychainService: "unused") as? ClaudeLanguageModel
    )

    #expect(claudeLanguageModel.executorConfiguration.authMode == .appAttest(clientID: "clid_01CC3t6y8WKskisGqkiMy9o1"))
    #expect(claudeLanguageModel.model == .haiku5_5)
    #expect(claudeLanguageModel.baseURL == URL(string: "https://api.anthropic.com"))
    #expect(claudeLanguageModel.userProfileID == nil)
}

/// Claude は、端末が App Attest を使える時だけ返信案を作れると答えること (simulator は使えないので、作れないと答える)。
/// App Attest を使えることは、API キーが要るモデル (キーを保存していない OpenAI・Gemini) を作れると答える理由にならないこと
@Test func claudeCanGenerateRepliesOnlyWhenAppAttestIsSupported() {
    #expect(canGenerateReplies(replyModel: .claude, apiKeyKeychainService: "unused", isAppAttestSupported: false) == false)
    #expect(canGenerateReplies(replyModel: .claude, apiKeyKeychainService: "unused", isAppAttestSupported: true) == true)
    #expect(
        canGenerateReplies(
            replyModel: .openAI,
            apiKeyKeychainService: "ReplyGenerationTests-\(UUID().uuidString)",
            isAppAttestSupported: true
        ) == false
    )
    #expect(
        canGenerateReplies(
            replyModel: .gemini,
            apiKeyKeychainService: "ReplyGenerationTests-\(UUID().uuidString)",
            isAppAttestSupported: true
        ) == false
    )
}

/// 返信の文を作るモデルに渡す会話の文では、発言を渡した順に並べ、利用者自身の発言に「Me:」、相手の発言に「Them:」を付けること。
/// 自分の発言と相手の発言を、モデルが取り違えないようにする
@Test func replyPromptMarksEachMessageWithItsSpeaker() {
    #expect(
        replyPrompt(messages: [
            ExtractedMessage(text: "Are you free today?", isFromUser: false),
            ExtractedMessage(text: "Yes, after lunch", isFromUser: true),
            ExtractedMessage(text: "Great, see you then", isFromUser: false),
        ]) == "Them: Are you free today?\n\nMe: Yes, after lunch\n\nThem: Great, see you then\n\nWrite every reply in English, the language of the \"Them:\" lines."
    )
}

/// 会話の文の最後で名指しする返信の言語は、相手の発言の言語であること。利用者自身の発言が別の言語 (日本語) でも、相手の発言の言語 (英語) を名指しする
@Test func replyLanguageInstructionNamesLanguageOfOtherPeoplesMessages() {
    #expect(
        replyLanguageInstruction(messages: [
            ExtractedMessage(text: "Can you review the new onboarding flow today?", isFromUser: false),
            ExtractedMessage(text: "了解です、あとで見ます。今日の午後に確認してから連絡します", isFromUser: true),
        ]) == "Write every reply in English, the language of the \"Them:\" lines."
    )
    #expect(
        replyLanguageInstruction(messages: [
            ExtractedMessage(text: "今日の午後に新しい画面の流れを確認してもらえますか？", isFromUser: false),
            ExtractedMessage(text: "Sure, I will take a look after lunch.", isFromUser: true),
        ]) == "Write every reply in Japanese, the language of the \"Them:\" lines."
    )
}

/// 相手の発言が無い時 (利用者自身の発言だけ・発言が無い) は、返信の言語を名指ししないこと
@Test func replyLanguageInstructionIsNilWithoutOtherPeoplesMessages() {
    #expect(replyLanguageInstruction(messages: [ExtractedMessage(text: "了解です、あとで見ます", isFromUser: true)]) == nil)
    #expect(replyLanguageInstruction(messages: []) == nil)
}

/// 相手の発言があっても、言語を確かに判定できない時 (絵文字と数字だけの発言・短い語だけの発言) は、返信の言語を名指ししないこと。
/// 短い語は、別の言語と判定されることがある (「ok」はポーランド語、「Hi」はカタルーニャ語と判定された) ため、確からしさが足りない時は名指ししない
@Test func replyLanguageInstructionIsNilWhenLanguageIsUndetermined() {
    #expect(replyLanguageInstruction(messages: [ExtractedMessage(text: "👍👍 123", isFromUser: false)]) == nil)
    for shortText in ["ok", "Hi", "lol", "Hello", "no"] {
        #expect(replyLanguageInstruction(messages: [ExtractedMessage(text: shortText, isFromUser: false)]) == nil, "\(shortText)")
    }
    // 短い語でも、いくつか重なって確かに判定できる時は名指しする
    #expect(
        replyLanguageInstruction(messages: ["Hi", "ok", "Thanks, see you tomorrow then!"].map { ExtractedMessage(text: $0, isFromUser: false) })
            == "Write every reply in English, the language of the \"Them:\" lines."
    )
}

/// 相手との関係が未選択の時は、モデルへの指示の文が、関係を選べるようにする前と同じ文 (replyInstructions) のままであること
@Test func replyInstructionsWithoutRelationshipAreUnchanged() {
    #expect(
        replyInstructions(chatPartnerRelationship: nil, replyGuidance: nil)
            == """
            You help a person reply in a chat. The chat is listed from oldest to newest. \
            Lines starting with "Me:" were written by the person you help. \
            Lines starting with "Them:" were written by other people. \
            Write replies that the person could send next in response to the latest "Them:" lines. \
            Write every reply in the same language as the "Them:" lines. \
            The replies are suggestions on the person's keyboard: tapping one sends it exactly as written. \
            Yes-or-no questions, including whether the person is free or willing, are decided by the person choosing a reply, \
            so offer both answers. \
            For anything else that only the person knows, do not write it or a blank for it; \
            the person will type it themselves, so suggest replies that work without it.
            """
    )
}

/// 相手との関係を選んだ時は、関係を選ばない時の指示の文に続けて、その関係と、関係に合う口調を求める文が入ること
@Test(arguments: [
    (ChatPartnerRelationship.friendOrFamily, "friends or family", "casual, friendly tone."),
    (.coworker, "coworkers", "friendly but professional tone."),
    (.superiorOrClient, "superiors or business clients", "polite, respectful tone."),
    (.stranger, "for the first time", "polite tone."),
])
func replyInstructionsWithRelationshipNameRelationshipAndTone(
    chatPartnerRelationship: ChatPartnerRelationship,
    relationshipText: String,
    toneText: String
) {
    let instructions = replyInstructions(chatPartnerRelationship: chatPartnerRelationship, replyGuidance: nil)

    #expect(instructions.hasPrefix(replyInstructions(chatPartnerRelationship: nil, replyGuidance: nil) + "\n"))
    #expect(instructions.contains(relationshipText))
    #expect(instructions.contains("Write the replies in a \(toneText)"))
}

/// 関係ごとの指示の文はどれも違うこと (別の関係を選んでも同じ口調の返信案にならないようにする)
@Test func replyInstructionsDifferForEachRelationship() {
    #expect(
        Set(([nil] + ChatPartnerRelationship.allCases).map { replyInstructions(chatPartnerRelationship: $0, replyGuidance: nil) }).count
            == ChatPartnerRelationship.allCases.count + 1
    )
}

/// 発言が無い時は、会話の文が空になること
@Test func replyPromptIsEmptyWithoutMessages() {
    #expect(replyPrompt(messages: []) == "")
}

/// 翻訳と返信の文を 1 回で作る時の指示の文は、返信の文の指示 (相手との関係を含む) に続けて、発言を訳す先の言語の英語の名前で指定し、
/// 発言ごとに 1 つずつ同じ順に訳すこと・複数の行にわたる発言を 1 つとして訳すこと・話し手の印を訳文に入れないこと・既に訳す先の言語の発言はそのまま写すこと・
/// 返信の文の意味を訳す先の言語で書くことを求めること
@Test func translationAndReplyInstructionsAppendTranslationRequestInTargetLanguage() {
    #expect(
        translationAndReplyInstructions(targetLanguage: Locale.Language(identifier: "ja"), chatPartnerRelationship: .coworker, replyGuidance: nil)
            == replyInstructions(chatPartnerRelationship: .coworker, replyGuidance: nil) + "\n" + """
                Also translate every chat message into Japanese, one translation for each message, in the same order as the chat. \
                Each message starts with "Me:" or "Them:" and may span several lines; translate those lines together as one message. \
                Do not include the "Me:" or "Them:" label in the translations. \
                If a message is already written in Japanese, copy it as it is. \
                For each reply, also write what the reply means in Japanese.
                """
    )
}

/// 訳す先の言語が違えば、指示の文で指定する言語の名前も変わること (選んだ言語へ訳させるため)
@Test func translationAndReplyInstructionsNameEachTargetLanguage() {
    #expect(
        translationAndReplyInstructions(targetLanguage: Locale.Language(identifier: "fr"), chatPartnerRelationship: nil, replyGuidance: nil)
            .contains("Also translate every chat message into French,")
    )
}

/// モデルが返した JSON (出力の形 GeneratedTranslationsAndReplies) から、訳文を返った順に、返信案を文と意味の組にして取り出すこと
@Test func translatedTextsAndReplySuggestionsAreReadFromModelOutput() throws {
    let extracted = translatedTextsAndReplySuggestions(
        generated: try GeneratedTranslationsAndReplies(
            GeneratedContent(
                json: #"""
                    {"translations":["今日空いてる?","うん、お昼の後なら"],
                     "replies":[{"text":"Great","meaning":"いいね"},{"text":"See you","meaning":"またね"},{"text":"Maybe","meaning":"たぶん"}]}
                    """#
            )
        )
    )

    #expect(extracted.translatedTexts == ["今日空いてる?", "うん、お昼の後なら"])
    #expect(extracted.replySuggestions.map(\.text) == ["Great", "See you", "Maybe"])
    #expect(extracted.replySuggestions.map(\.meaning) == ["いいね", "またね", "たぶん"])
}

/// 返信の指示を書いたチャットでは、指示の文の後ろに、その指示に従わせる文が足され、書いていない時は足されないこと。
/// 関係も選んである時は、口調の文の後ろに足されること
@Test func replyInstructionsAppendReplyGuidance() throws {
    let guidanceInstruction = try #require(replyGuidanceInstruction(replyGuidance: "Keep it short"))
    #expect(guidanceInstruction.hasSuffix("Note: Keep it short"))
    #expect(replyGuidanceInstruction(replyGuidance: nil) == nil)
    #expect(replyInstructions(chatPartnerRelationship: nil, replyGuidance: nil) == replyInstructions)
    #expect(replyInstructions(chatPartnerRelationship: nil, replyGuidance: "Keep it short") == replyInstructions + "\n" + guidanceInstruction)
    #expect(
        replyInstructions(chatPartnerRelationship: .coworker, replyGuidance: "Keep it short")
            == replyInstructions(chatPartnerRelationship: .coworker, replyGuidance: nil) + "\n" + guidanceInstruction)
    #expect(
        translationAndReplyInstructions(targetLanguage: Locale.Language(identifier: "ja"), chatPartnerRelationship: nil, replyGuidance: "Keep it short")
            .contains(guidanceInstruction))
    #expect(
        imageChatReadingInstructions(targetLanguage: Locale.Language(identifier: "ja"), chatPartnerRelationship: nil, replyGuidance: "Keep it short")
            .hasSuffix("\n" + guidanceInstruction))
    #expect(
        !imageChatReadingInstructions(targetLanguage: Locale.Language(identifier: "ja"), chatPartnerRelationship: nil, replyGuidance: nil)
            .contains("Note:"))
}
