import Foundation
import Testing
import UIKit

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
    /// 頼みの無い時に、url のチャットを readingHistoryDirectoryURL の履歴から探す
    func editingChat(url: URL, readingHistoryDirectoryURL: URL?) -> Chat? {
        replyGuidanceEditingChat(
            url: url, requestsDirectoryURL: nil, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: nil)
    }
    #expect(editingChat(url: replyGuidanceURL(chatID: chat.id), readingHistoryDirectoryURL: directoryURL)?.id == chat.id)
    #expect(editingChat(url: replyGuidanceURL(chatID: UUID()), readingHistoryDirectoryURL: directoryURL) == nil)
    #expect(editingChat(url: replyGuidanceURL(chatID: chat.id), readingHistoryDirectoryURL: nil) == nil)
    #expect(
        editingChat(
            url: try #require(URL(string: "com.bannzai.poppo://settings/\(chat.id.uuidString)")), readingHistoryDirectoryURL: directoryURL) == nil)
}

/// キーボードが URL を開く直前に保存した文が、本体アプリがまだ取り込んでいない頼みとして残っていても、返すチャットの指示に入っていて、履歴とキーボードの一覧にも保存されること
@Test func replyGuidanceEditingChatAppliesTextSavedByKeyboard() throws {
    let directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directoryURL) }
    let requestsDirectoryURL = directoryURL.appendingPathComponent("requests", isDirectory: true)
    let readingHistoryDirectoryURL = directoryURL.appendingPathComponent("history", isDirectory: true)
    let keyboardChatsFileURL = directoryURL.appendingPathComponent("keyboard-chats.json")
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let chat = try #require(
        try addChat(
            id: UUID(), title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL))
    try changeChatReplyGuidance(
        chatID: chat.id, replyGuidance: "Be polite", changedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: readingHistoryDirectoryURL)
    try saveKeyboardReplyGuidanceRequest(
        request: KeyboardReplyGuidanceRequest(
            chatID: chat.id, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1001)),
        directoryURL: requestsDirectoryURL)

    #expect(
        replyGuidanceEditingChat(
            url: replyGuidanceURL(chatID: chat.id), requestsDirectoryURL: requestsDirectoryURL,
            readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)?.replyGuidance == "Keep it short")
    #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first?.replyGuidance == "Keep it short")
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).first?.replyGuidance == "Keep it short")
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

/// キーボードが保存した文を履歴に取り込めない時は、古い指示のチャットを返さず、頼みが残って、取り込めるようになった後にその文のチャットを返すこと
@Test func replyGuidanceEditingChatKeepsRequestWhenHistoryIsNotWritable() throws {
    let directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let requestsDirectoryURL = directoryURL.appendingPathComponent("requests", isDirectory: true)
    let readingHistoryDirectoryURL = directoryURL.appendingPathComponent("history", isDirectory: true)
    /// 履歴のディレクトリに書けるかを切り替える
    func setHistoryWritable(isWritable: Bool) throws {
        try FileManager.default.setAttributes([.posixPermissions: isWritable ? 0o700 : 0o500], ofItemAtPath: readingHistoryDirectoryURL.path)
    }
    defer {
        try? setHistoryWritable(isWritable: true)
        try? FileManager.default.removeItem(at: directoryURL)
    }
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let chat = try #require(
        try addChat(
            id: UUID(), title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL))
    try saveKeyboardReplyGuidanceRequest(
        request: KeyboardReplyGuidanceRequest(chatID: chat.id, replyGuidance: "Keep it short", requestedAt: Date()), directoryURL: requestsDirectoryURL)
    /// キーボードの「アプリで入力」の URL が指すチャット
    func editingChat() -> Chat? {
        replyGuidanceEditingChat(
            url: replyGuidanceURL(chatID: chat.id), requestsDirectoryURL: requestsDirectoryURL,
            readingHistoryDirectoryURL: readingHistoryDirectoryURL,
            keyboardChatsFileURL: directoryURL.appendingPathComponent("keyboard-chats.json"))
    }

    try setHistoryWritable(isWritable: false)
    #expect(editingChat() == nil)
    try setHistoryWritable(isWritable: true)
    #expect(editingChat()?.replyGuidance == "Keep it short")
}

/// 言語を決めて作れる UITextInputMode。UITextInputMode は言語を渡して作れないため、class を継承して言語だけを替える
private final class FixedLanguageInputMode: UITextInputMode {
    /// primaryLanguage が返す言語
    private let fixedPrimaryLanguage: String

    // class は memberwise initializer が自動で作られないため書く
    init(fixedPrimaryLanguage: String) {
        self.fixedPrimaryLanguage = fixedPrimaryLanguage
        super.init()
    }

    // UITextInputMode が NSSecureCoding に準拠するため要る。テストでは復元しない
    required init?(coder: NSCoder) {
        nil
    }

    /// init に渡した言語
    override var primaryLanguage: String? { fixedPrimaryLanguage }
}

/// 本体アプリの書く画面が始めに出すキーボードに、Poppo と絵文字のキーボードを飛ばした先頭のものを選び、文を書くキーボードが無い時は選ばないこと
@Test func systemKeyboardInputModeSelectsFirstTextKeyboard() {
    let japanese = FixedLanguageInputMode(fixedPrimaryLanguage: "ja-JP")
    let poppoAndEmoji = [FixedLanguageInputMode(fixedPrimaryLanguage: "mul"), FixedLanguageInputMode(fixedPrimaryLanguage: "emoji")]
    #expect(
        systemKeyboardInputMode(activeInputModes: poppoAndEmoji + [japanese, FixedLanguageInputMode(fixedPrimaryLanguage: "en-US")]) === japanese)
    #expect(systemKeyboardInputMode(activeInputModes: poppoAndEmoji) == nil)
}
