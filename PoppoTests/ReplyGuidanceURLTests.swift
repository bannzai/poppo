import Foundation
import Testing

@testable import Poppo

/// キーボードが開く URL から、作る時に渡したチャットの識別子を取り出せること。URL の形は、開く側と受け取る側の版が違っても読めるよう、決まった文であること
@Test func replyGuidanceChatIDReadsChatIDFromReplyGuidanceURL() throws {
    let chatID = try #require(UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"))
    #expect(replyGuidanceURL(chatID: chatID).absoluteString == "com.bannzai.poppo://reply-guidance/E621E1F8-C36C-495A-93FC-0C247A3E6E5F")
    #expect(replyGuidanceChatID(url: replyGuidanceURL(chatID: chatID)) == chatID)
}

/// チャットの識別子の無い URL・識別子でない文の URL・後ろに余分な path のある URL・ほかの host の URL・ほかのスキームの URL からは、識別子を取り出さないこと
@Test(arguments: [
    "com.bannzai.poppo://reply-guidance",
    "com.bannzai.poppo://reply-guidance/",
    "com.bannzai.poppo://reply-guidance/Mika",
    "com.bannzai.poppo://reply-guidance/extra/E621E1F8-C36C-495A-93FC-0C247A3E6E5F",
    "com.bannzai.poppo://settings/E621E1F8-C36C-495A-93FC-0C247A3E6E5F",
    "https://reply-guidance/E621E1F8-C36C-495A-93FC-0C247A3E6E5F",
])
func replyGuidanceChatIDIgnoresOtherURLs(urlText: String) throws {
    #expect(replyGuidanceChatID(url: try #require(URL(string: urlText))) == nil)
}

/// 本体アプリの Info.plist に、キーボードが開く URL のスキームが登録してあること (登録が無いと、本体アプリは開かない)
@Test func replyGuidanceURLSchemeIsRegisteredInInfoPlist() throws {
    #expect(
        try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])
            .contains { ($0["CFBundleURLSchemes"] as? [String])?.contains(poppoURLScheme) == true })
}

/// 履歴にあるチャットの URL ではそのチャットを返し、履歴に無いチャットの URL と、ほかの host の URL では返さないこと
@Test func replyGuidanceEditingChatFindsOnlyChatsInHistory() throws {
    let directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directoryURL) }
    let chat = try #require(
        try addChat(
            id: UUID(), title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL))
    #expect(replyGuidanceEditingChat(url: replyGuidanceURL(chatID: chat.id), directoryURL: directoryURL)?.id == chat.id)
    #expect(replyGuidanceEditingChat(url: replyGuidanceURL(chatID: UUID()), directoryURL: directoryURL) == nil)
    #expect(replyGuidanceEditingChat(url: replyGuidanceURL(chatID: chat.id), directoryURL: nil) == nil)
    #expect(
        replyGuidanceEditingChat(url: try #require(URL(string: "com.bannzai.poppo://settings/\(chat.id.uuidString)")), directoryURL: directoryURL) == nil)
}

/// 本体アプリの書く画面が始めに出すキーボードに、Poppo のキーボード・絵文字のキーボード・言語の分からないキーボードを選ばないこと
@Test func isSystemKeyboardLanguageExcludesPoppoAndEmojiKeyboards() throws {
    #expect(isSystemKeyboardLanguage(primaryLanguage: "ja-JP"))
    #expect(isSystemKeyboardLanguage(primaryLanguage: "en-US"))
    #expect(!isSystemKeyboardLanguage(primaryLanguage: "emoji"))
    #expect(!isSystemKeyboardLanguage(primaryLanguage: nil))
    // Poppo のキーボードの言語は、本体アプリに入っている拡張の Info.plist から読む
    #expect(
        !isSystemKeyboardLanguage(
            primaryLanguage: try #require(
                (Bundle(url: try #require(Bundle.main.builtInPlugInsURL).appendingPathComponent("PoppoKeyboard.appex"))?
                    .object(forInfoDictionaryKey: "NSExtension") as? NSDictionary)?
                    .value(forKeyPath: "NSExtensionAttributes.PrimaryLanguage") as? String)))
}
