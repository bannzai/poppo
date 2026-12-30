import Foundation
import Testing

@testable import Poppo

/// テストごとの、空の一時ディレクトリの場所を返す (ディレクトリは作らない)
private func temporaryDirectoryURL() -> URL {
    FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
}

/// 英字の並びは QWERTY の 3 行と、並びを替えるキーと空白の行で、大文字にする状態では英字が大文字になること。
/// 切り替えるキーは、システムが求めている時だけ、いちばん下の行に入ること
@Test func keyboardEnglishKeyRowsAreQwertyWithShiftAndSwitchKey() {
    let rows = keyboardEnglishKeyRows(isShowingSymbols: false, isShifted: false, needsInputModeSwitchKey: false)
    #expect(rows[0] == ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"].map { KeyboardTextKey.character($0) })
    #expect(rows[1] == ["a", "s", "d", "f", "g", "h", "j", "k", "l"].map { KeyboardTextKey.character($0) })
    #expect(rows[2] == [.shift] + ["z", "x", "c", "v", "b", "n", "m"].map { KeyboardTextKey.character($0) } + [.delete])
    #expect(rows[3] == [.symbols, .space])
    #expect(rows.count == 4)

    let shiftedRows = keyboardEnglishKeyRows(isShowingSymbols: false, isShifted: true, needsInputModeSwitchKey: true)
    #expect(shiftedRows[0].first == .character("Q"))
    #expect(shiftedRows[2] == [.shift] + ["Z", "X", "C", "V", "B", "N", "M"].map { KeyboardTextKey.character($0) } + [.delete])
    #expect(shiftedRows[3] == [.symbols, .switchKeyboard, .space])
}

/// 数字と記号の並びは、数字の行と記号の行で、英字の並びへ戻すキーを持ち、大文字にする状態で変わらないこと
@Test func keyboardEnglishKeyRowsShowDigitsAndSymbols() {
    let rows = keyboardEnglishKeyRows(isShowingSymbols: true, isShifted: false, needsInputModeSwitchKey: false)
    #expect(rows[0] == ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"].map { KeyboardTextKey.character($0) })
    #expect(rows[2].last == .delete)
    #expect(rows[3] == [.letters, .space])
    #expect(rows == keyboardEnglishKeyRows(isShowingSymbols: true, isShifted: true, needsInputModeSwitchKey: false))
    #expect(!rows.joined().contains(.shift))
}

/// キーを押した後の状態: 文字と空白は末尾に足し、消すキーは末尾の 1 文字を消し (空の時は空のまま)、英字を 1 つ足すと大文字にする状態が外れ、
/// 並びを替えるキーは並びだけを替え、切り替えるキーは何も変えないこと
@Test func keyboardTextInputAfterKeyAppendsDeletesAndSwitchesRows() {
    let input = KeyboardTextInput(text: "Hi", isShifted: false, isShowingSymbols: false)
    #expect(keyboardTextInputAfterKey(input: input, key: .character("!")).text == "Hi!")
    #expect(keyboardTextInputAfterKey(input: input, key: .space).text == "Hi ")
    #expect(keyboardTextInputAfterKey(input: input, key: .delete).text == "H")
    #expect(keyboardTextInputAfterKey(input: KeyboardTextInput(text: "", isShifted: false, isShowingSymbols: false), key: .delete).text == "")
    #expect(keyboardTextInputAfterKey(input: input, key: .shift) == KeyboardTextInput(text: "Hi", isShifted: true, isShowingSymbols: false))
    #expect(
        keyboardTextInputAfterKey(input: KeyboardTextInput(text: "", isShifted: true, isShowingSymbols: false), key: .character("K"))
            == KeyboardTextInput(text: "K", isShifted: false, isShowingSymbols: false))
    #expect(
        keyboardTextInputAfterKey(input: KeyboardTextInput(text: "", isShifted: true, isShowingSymbols: false), key: .space)
            == KeyboardTextInput(text: " ", isShifted: true, isShowingSymbols: false))
    #expect(keyboardTextInputAfterKey(input: input, key: .symbols) == KeyboardTextInput(text: "Hi", isShifted: false, isShowingSymbols: true))
    #expect(
        keyboardTextInputAfterKey(input: KeyboardTextInput(text: "Hi", isShifted: false, isShowingSymbols: true), key: .letters) == input)
    #expect(keyboardTextInputAfterKey(input: input, key: .switchKeyboard) == input)
}

/// 絵文字のように複数の符号でできた 1 文字も、消すキーで 1 文字として消えること
@Test func keyboardTextInputAfterKeyDeletesWholeCharacter() {
    #expect(
        keyboardTextInputAfterKey(input: KeyboardTextInput(text: "a👨‍👩‍👧", isShifted: false, isShowingSymbols: false), key: .delete).text == "a")
}

/// 並びを替えるキーと切り替えるキーだけが決まった幅を持ち、ほかのキーは行の幅を分け合うこと
@Test func keyboardTextKeyFixedWidthIsOnlyForRowSwitchingKeys() {
    #expect(keyboardTextKeyFixedWidth(key: .symbols) == 56)
    #expect(keyboardTextKeyFixedWidth(key: .letters) == 56)
    #expect(keyboardTextKeyFixedWidth(key: .switchKeyboard) == 56)
    #expect(keyboardTextKeyFixedWidth(key: .character("a")) == nil)
    #expect(keyboardTextKeyFixedWidth(key: .space) == nil)
    #expect(keyboardTextKeyFixedWidth(key: .shift) == nil)
    #expect(keyboardTextKeyFixedWidth(key: .delete) == nil)
}

/// キーボードが書いた返信の指示の頼みを保存して読み出せ、同じチャットの頼みは書き直すと置き換わり、空の文は指示を外す頼み (nil) になること。
/// ディレクトリがまだ無い時は頼みが無いこと。場所が無い時は保存できないと答えること
@Test func saveReplyGuidanceWritesOneRequestPerChat() throws {
    let directoryURL = temporaryDirectoryURL()
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: directoryURL).isEmpty)
    let chatID = UUID()
    let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)

    #expect(saveReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", requestedAt: requestedAt, directoryURL: directoryURL))
    #expect(saveReplyGuidance(chatID: UUID(), replyGuidance: "", requestedAt: requestedAt, directoryURL: directoryURL))
    #expect(
        Set(loadKeyboardReplyGuidanceRequests(directoryURL: directoryURL).map(\.replyGuidance)) == ["Keep it short", nil])

    #expect(
        saveReplyGuidance(chatID: chatID, replyGuidance: "Be formal", requestedAt: Date(timeIntervalSinceReferenceDate: 1001), directoryURL: directoryURL))
    #expect(
        loadKeyboardReplyGuidanceRequests(directoryURL: directoryURL).first { $0.chatID == chatID }
            == KeyboardReplyGuidanceRequest(chatID: chatID, replyGuidance: "Be formal", requestedAt: Date(timeIntervalSinceReferenceDate: 1001)))
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: directoryURL).count == 2)

    #expect(!saveReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", requestedAt: requestedAt, directoryURL: nil))
}

/// 頼みのあるチャットだけ、指示が頼みの指示 (外す頼みは nil) になり、頼みの無いチャットと、名前・アイコンは変わらないこと
@Test func keyboardChatsApplyingReplyGuidanceRequestsOverridesOnlyRequestedChats() {
    let requestedChat = KeyboardChat(id: UUID(), title: "Mika", icon: .emoji(character: "🌿"), replyGuidance: "Old")
    let clearedChat = KeyboardChat(id: UUID(), title: "Jonas", icon: nil, replyGuidance: "Old")
    let untouchedChat = KeyboardChat(id: UUID(), title: "Harbor Books", icon: nil, replyGuidance: "Stays")
    let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)
    #expect(
        keyboardChatsApplyingReplyGuidanceRequests(
            chats: [requestedChat, clearedChat, untouchedChat],
            requests: [
                KeyboardReplyGuidanceRequest(chatID: requestedChat.id, replyGuidance: "New", requestedAt: requestedAt),
                KeyboardReplyGuidanceRequest(chatID: clearedChat.id, replyGuidance: nil, requestedAt: requestedAt),
                KeyboardReplyGuidanceRequest(chatID: UUID(), replyGuidance: "No chat", requestedAt: requestedAt),
            ]
        ) == [
            KeyboardChat(id: requestedChat.id, title: "Mika", icon: .emoji(character: "🌿"), replyGuidance: "New"),
            KeyboardChat(id: clearedChat.id, title: "Jonas", icon: nil, replyGuidance: nil),
            untouchedChat,
        ])
}

/// 本体アプリが頼みを扱うと、チャットに指示が保存され (前後の空白は除く。外す頼みは外す)、扱った頼みのファイルが消え、キーボードが読む一覧に指示が入ること。
/// 履歴に無いチャットの頼みは、保存せずに消すこと。もう一度呼んでも結果が変わらないこと
@Test func applyKeyboardReplyGuidanceRequestsSavesGuidanceAndRemovesRequests() throws {
    let requestsDirectoryURL = temporaryDirectoryURL()
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    let chatID = UUID()
    let clearedChatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    _ = try addChat(
        id: clearedChatID, title: "Jonas", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    try changeChatReplyGuidance(chatID: clearedChatID, replyGuidance: "Old", directoryURL: readingHistoryDirectoryURL)
    let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)
    #expect(saveReplyGuidance(chatID: chatID, replyGuidance: "  Keep it short ", requestedAt: requestedAt, directoryURL: requestsDirectoryURL))
    #expect(saveReplyGuidance(chatID: clearedChatID, replyGuidance: "", requestedAt: requestedAt, directoryURL: requestsDirectoryURL))
    #expect(saveReplyGuidance(chatID: UUID(), replyGuidance: "No chat", requestedAt: requestedAt, directoryURL: requestsDirectoryURL))

    for _ in 1...2 {
        try applyKeyboardReplyGuidanceRequests(
            requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
        #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first { $0.id == chatID }?.replyGuidance == "Keep it short")
        #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first { $0.id == clearedChatID }?.replyGuidance == nil)
        #expect(loadChats(directoryURL: readingHistoryDirectoryURL).count == 2)
        #expect(loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL).isEmpty)
        #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).first { $0.id == chatID }?.replyGuidance == "Keep it short")
    }
}

/// 頼みが無い時と、場所が無い時は、何もしない (キーボードが読む一覧も書かない) こと
@Test func applyKeyboardReplyGuidanceRequestsDoesNothingWithoutRequests() throws {
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    try applyKeyboardReplyGuidanceRequests(
        requestsDirectoryURL: temporaryDirectoryURL(), readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    try applyKeyboardReplyGuidanceRequests(requestsDirectoryURL: nil, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(!FileManager.default.fileExists(atPath: keyboardChatsFileURL.path))
}

/// 本体アプリが書くキーボードの一覧に、チャットの返信の指示が入り、指示のキーが無い古い一覧も読めること
@Test func keyboardChatsCarryReplyGuidance() throws {
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    try changeChatReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", directoryURL: readingHistoryDirectoryURL)
    try saveKeyboardChats(readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL) == [KeyboardChat(id: chatID, title: "Mika", icon: nil, replyGuidance: "Keep it short")])

    try Data(#"[{"id":"\#(chatID.uuidString)","title":"Mika"}]"#.utf8).write(to: keyboardChatsFileURL)
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL) == [KeyboardChat(id: chatID, title: "Mika", icon: nil)])
}

/// 返信の指示は、フルアクセスが無い時だけ書けず、取り込み中でない時や作っている間も書けること
@Test func canEditKeyboardReplyGuidanceExceptWithoutFullAccess() {
    #expect(!canEditKeyboardReplyGuidance(translationState: .fullAccessRequired))
    #expect(canEditKeyboardReplyGuidance(translationState: .ready))
    #expect(canEditKeyboardReplyGuidance(translationState: .translating))
    #expect(canEditKeyboardReplyGuidance(translationState: .notCapturing))
    #expect(canEditKeyboardReplyGuidance(translationState: .notSent))
}
