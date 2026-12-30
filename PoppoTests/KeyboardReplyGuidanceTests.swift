import Foundation
import Testing
import notify

@testable import Poppo

/// テストが頼みを書く時に送る知らせの名前。本物の名前 (keyboardReplyGuidanceRequestDarwinNotificationName) と別にする
/// (Darwin notification は simulator の全体で共有され、本物の名前で送ると、並行して動く、知らせの受け取りのテストに届く)
private let testNotificationName = "com.bannzai.poppo.tests.keyboard-reply-guidance-request"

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

/// キーボードが書いた返信の指示の頼みを保存して読み出せ、空の文は指示を外す頼み (nil) になること。同じチャットに書き直した頼みは、前の頼みを置き換えず、
/// 保存を押した時刻の古い順に並ぶこと。ディレクトリがまだ無い時は頼みが無いこと
@Test func saveReplyGuidanceWritesEachRequestInOrder() throws {
    let directoryURL = temporaryDirectoryURL()
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: directoryURL).isEmpty)
    let chatID = UUID()
    let clearedChatID = UUID()

    #expect(
        saveReplyGuidance(chatID: chatID, replyGuidance: "Be formal", requestedAt: Date(timeIntervalSinceReferenceDate: 1002), directoryURL: directoryURL, notificationName: testNotificationName))
    #expect(
        saveReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: directoryURL, notificationName: testNotificationName))
    #expect(saveReplyGuidance(chatID: clearedChatID, replyGuidance: "", requestedAt: Date(timeIntervalSinceReferenceDate: 1001), directoryURL: directoryURL, notificationName: testNotificationName))
    #expect(
        loadKeyboardReplyGuidanceRequests(directoryURL: directoryURL) == [
            KeyboardReplyGuidanceRequest(chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000)),
            KeyboardReplyGuidanceRequest(chatID: clearedChatID, replyGuidance: nil, requestedAt: Date(timeIntervalSinceReferenceDate: 1001)),
            KeyboardReplyGuidanceRequest(chatID: chatID, replyGuidance: "Be formal", requestedAt: Date(timeIntervalSinceReferenceDate: 1002)),
        ])
}

/// 場所が無い時と、場所に書けない時 (ディレクトリを作る所がファイル) は、保存できないと答えること
@Test func saveReplyGuidanceFailsWithoutWritableDirectory() throws {
    #expect(!saveReplyGuidance(chatID: UUID(), replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: nil, notificationName: testNotificationName))
    let fileURL = temporaryDirectoryURL().appendingPathExtension("txt")
    try Data().write(to: fileURL)
    #expect(
        !saveReplyGuidance(
            chatID: UUID(), replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000),
            directoryURL: fileURL.appendingPathComponent("requests", isDirectory: true), notificationName: testNotificationName))
}

/// 頼みを書けた時は、渡した名前の知らせを送り、書けなかった時は送らないこと
@Test func saveReplyGuidancePostsNotificationOnlyWhenRequestIsSaved() throws {
    // このテストだけの名前: ほかのテストが送る知らせを数えないため
    let notificationName = "com.bannzai.poppo.tests.keyboard-reply-guidance-request.\(UUID().uuidString)"
    var notifyToken: Int32 = 0
    #expect(notify_register_check(notificationName, &notifyToken) == UInt32(NOTIFY_STATUS_OK))
    defer { notify_cancel(notifyToken) }
    var isPosted: Int32 = 0
    // 登録した直後の 1 回目は、送られていなくても 1 を返すため、読み捨てる (notify_check の仕様)
    notify_check(notifyToken, &isPosted)

    #expect(!saveReplyGuidance(chatID: UUID(), replyGuidance: "Keep it short", requestedAt: Date(), directoryURL: nil, notificationName: notificationName))
    notify_check(notifyToken, &isPosted)
    #expect(isPosted == 0)

    #expect(
        saveReplyGuidance(
            chatID: UUID(), replyGuidance: "Keep it short", requestedAt: Date(), directoryURL: temporaryDirectoryURL(), notificationName: notificationName))
    notify_check(notifyToken, &isPosted)
    #expect(isPosted != 0)
}

/// 指示を書き直す欄に出す今の指示は、履歴に保存してある指示で、書いていない時・チャットが無い時・場所が無い時は nil であること
@Test func currentReplyGuidanceReadsSavedGuidance() throws {
    let directoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    #expect(currentReplyGuidance(chatID: chatID, directoryURL: directoryURL) == nil)
    try changeChatReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", changedAt: Date(timeIntervalSinceReferenceDate: 500), directoryURL: directoryURL)
    #expect(currentReplyGuidance(chatID: chatID, directoryURL: directoryURL) == "Keep it short")
    #expect(currentReplyGuidance(chatID: UUID(), directoryURL: directoryURL) == nil)
    #expect(currentReplyGuidance(chatID: chatID, directoryURL: nil) == nil)
}

/// 読めない中身のファイルが混ざっていても、読める頼みは読めること
@Test func loadKeyboardReplyGuidanceRequestsSkipsUnreadableFiles() throws {
    let directoryURL = temporaryDirectoryURL()
    let chatID = UUID()
    #expect(saveReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: directoryURL, notificationName: testNotificationName))
    try Data("broken".utf8).write(to: directoryURL.appendingPathComponent("broken.json"))
    #expect(
        loadKeyboardReplyGuidanceRequests(directoryURL: directoryURL)
            == [KeyboardReplyGuidanceRequest(chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000))])
}

/// 頼みのあるチャットだけ、指示が、いちばん新しい頼みの指示 (外す頼みは nil) になり、頼みの無いチャットと、名前・アイコンは変わらないこと
@Test func keyboardChatsApplyingReplyGuidanceRequestsOverridesOnlyRequestedChats() {
    let requestedChat = KeyboardChat(id: UUID(), title: "Mika", icon: .emoji(character: "🌿"), replyGuidance: "Old")
    let clearedChat = KeyboardChat(id: UUID(), title: "Jonas", icon: nil, replyGuidance: "Old")
    let untouchedChat = KeyboardChat(id: UUID(), title: "Harbor Books", icon: nil, replyGuidance: "Stays")
    let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)
    #expect(
        keyboardChatsApplyingReplyGuidanceRequests(
            chats: [requestedChat, clearedChat, untouchedChat],
            requests: [
                KeyboardReplyGuidanceRequest(chatID: requestedChat.id, replyGuidance: "Older", requestedAt: Date(timeIntervalSinceReferenceDate: 999)),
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
/// 同じチャットの頼みが 2 つある時は、新しい頼みの指示が残ること。履歴に無いチャットの頼みは、保存せずに消すこと。もう一度呼んでも結果が変わらないこと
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
    try changeChatReplyGuidance(chatID: clearedChatID, replyGuidance: "Old", changedAt: Date(timeIntervalSinceReferenceDate: 500), directoryURL: readingHistoryDirectoryURL)
    let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)
    #expect(
        saveReplyGuidance(chatID: chatID, replyGuidance: "Older", requestedAt: Date(timeIntervalSinceReferenceDate: 999), directoryURL: requestsDirectoryURL, notificationName: testNotificationName))
    #expect(saveReplyGuidance(chatID: chatID, replyGuidance: "  Keep it short ", requestedAt: requestedAt, directoryURL: requestsDirectoryURL, notificationName: testNotificationName))
    #expect(saveReplyGuidance(chatID: clearedChatID, replyGuidance: "", requestedAt: requestedAt, directoryURL: requestsDirectoryURL, notificationName: testNotificationName))
    #expect(saveReplyGuidance(chatID: UUID(), replyGuidance: "No chat", requestedAt: requestedAt, directoryURL: requestsDirectoryURL, notificationName: testNotificationName))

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

/// 頼みが無い時と、3 つの場所のどれかが無い時は、何もしない (キーボードが読む一覧も書かず、頼みも消さない) こと
@Test func applyKeyboardReplyGuidanceRequestsDoesNothingWithoutRequestsOrLocations() throws {
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    try applyKeyboardReplyGuidanceRequests(
        requestsDirectoryURL: temporaryDirectoryURL(), readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(!FileManager.default.fileExists(atPath: keyboardChatsFileURL.path))

    let requestsDirectoryURL = temporaryDirectoryURL()
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    #expect(saveReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: requestsDirectoryURL, notificationName: testNotificationName))
    try applyKeyboardReplyGuidanceRequests(requestsDirectoryURL: nil, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    try applyKeyboardReplyGuidanceRequests(requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: nil, keyboardChatsFileURL: keyboardChatsFileURL)
    try applyKeyboardReplyGuidanceRequests(requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: nil)
    #expect(!FileManager.default.fileExists(atPath: keyboardChatsFileURL.path))
    #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first?.replyGuidance == nil)
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL).count == 1)
}

/// キーボードが読む一覧を書き直せなかった時 (書く所がファイルの下) は、エラーを投げ、頼みが残ること。書けるようになってからもう一度呼ぶと、
/// 一覧に指示が入り、頼みが消えること (頼みを先に消すと、一覧が古い指示のまま直らない)
@Test func applyKeyboardReplyGuidanceRequestsKeepsRequestsWhenKeyboardChatsCannotBeSaved() throws {
    let requestsDirectoryURL = temporaryDirectoryURL()
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    #expect(saveReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: requestsDirectoryURL, notificationName: testNotificationName))
    let blockingFileURL = temporaryDirectoryURL().appendingPathExtension("txt")
    try Data().write(to: blockingFileURL)

    #expect(throws: (any Error).self) {
        try applyKeyboardReplyGuidanceRequests(
            requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL,
            keyboardChatsFileURL: blockingFileURL.appendingPathComponent("keyboard-chats.json"))
    }
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL).count == 1)

    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    try applyKeyboardReplyGuidanceRequests(
        requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).first?.replyGuidance == "Keep it short")
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL).isEmpty)
}

/// 一覧を書き直せずに頼みが残った後、本体アプリで指示を書き直した時は、残った頼みをもう一度扱っても、書き直した指示が残ること (古い頼みで戻さない)。
/// 残った頼みは消えること
@Test func applyKeyboardReplyGuidanceRequestsDoesNotRevertGuidanceEditedAfterRequest() throws {
    let requestsDirectoryURL = temporaryDirectoryURL()
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    #expect(saveReplyGuidance(chatID: chatID, replyGuidance: "From keyboard", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: requestsDirectoryURL, notificationName: testNotificationName))
    let blockingFileURL = temporaryDirectoryURL().appendingPathExtension("txt")
    try Data().write(to: blockingFileURL)
    #expect(throws: (any Error).self) {
        try applyKeyboardReplyGuidanceRequests(
            requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL,
            keyboardChatsFileURL: blockingFileURL.appendingPathComponent("keyboard-chats.json"))
    }
    #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first?.replyGuidance == "From keyboard")
    #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first?.replyGuidanceChangedAt == Date(timeIntervalSinceReferenceDate: 1000))

    try changeChatReplyGuidance(
        chatID: chatID, replyGuidance: "Edited in app", changedAt: Date(timeIntervalSinceReferenceDate: 1010), directoryURL: readingHistoryDirectoryURL)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    try applyKeyboardReplyGuidanceRequests(
        requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first?.replyGuidance == "Edited in app")
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).first?.replyGuidance == "Edited in app")
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL).isEmpty)
}

/// 頼みは、チャットの指示を最後に書き換えた時刻より後に保存を押した時と、1 度も書き換えていないチャット・履歴に無いチャットへの頼みの時に当てること。
/// 書き換えた時刻と同じ時刻の頼み (もう当てた頼み) と、それより前の頼みは当てないこと
@Test func isKeyboardReplyGuidanceRequestNewerComparesWithLastChange() {
    let request = KeyboardReplyGuidanceRequest(chatID: UUID(), replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000))
    let chat = { (changedAt: Date?) in
        Chat(id: request.chatID, title: "Mika", titleReadFromScreen: nil, sectionID: nil, replyGuidanceChangedAt: changedAt)
    }
    #expect(isKeyboardReplyGuidanceRequestNewer(request: request, chat: chat(Date(timeIntervalSinceReferenceDate: 999))))
    #expect(!isKeyboardReplyGuidanceRequestNewer(request: request, chat: chat(Date(timeIntervalSinceReferenceDate: 1000))))
    #expect(!isKeyboardReplyGuidanceRequestNewer(request: request, chat: chat(Date(timeIntervalSinceReferenceDate: 1001))))
    #expect(isKeyboardReplyGuidanceRequestNewer(request: request, chat: chat(nil)))
    #expect(isKeyboardReplyGuidanceRequestNewer(request: request, chat: nil))
}

/// 頼みのファイルは、利用者が書いた文のため、バックアップから外れていること
@Test func keyboardReplyGuidanceRequestFileIsExcludedFromBackup() throws {
    let directoryURL = temporaryDirectoryURL()
    let request = KeyboardReplyGuidanceRequest(chatID: UUID(), replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000))
    try saveKeyboardReplyGuidanceRequest(request: request, directoryURL: directoryURL)
    #expect(
        try keyboardReplyGuidanceRequestFileURL(directoryURL: directoryURL, request: request)
            .resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
}

/// キーの accessibilityIdentifier の末尾は、文字のキーは文字そのもの、ほかのキーは種類ごとの決まった語であること
@Test func keyboardTextKeyIdentifierSuffixNamesEachKey() {
    #expect(keyboardTextKeyIdentifierSuffix(key: .character("a")) == "a")
    #expect(keyboardTextKeyIdentifierSuffix(key: .character("!")) == "!")
    #expect(
        [KeyboardTextKey.shift, .delete, .space, .symbols, .letters, .switchKeyboard].map { keyboardTextKeyIdentifierSuffix(key: $0) }
            == ["shift", "delete", "space", "symbols", "letters", "switch_keyboard"])
}

/// 返信の指示の頼みを書いた知らせは、受け取りを 2 回始めても 1 回だけ届くこと
@MainActor @Test func keyboardReplyGuidanceRequestReceiverHandlesOneNotificationOnceAfterStartingTwice() async throws {
    let receiver = KeyboardReplyGuidanceRequestReceiver()
    var receivedCount = 0
    // 2 回: 2 回目の start が受け取りの登録を足さないことを確かめるため
    for _ in 0..<2 {
        receiver.start { receivedCount += 1 }
    }
    #expect(postDarwinNotification(notificationName: keyboardReplyGuidanceRequestDarwinNotificationName))
    // 知らせは main の queue に届くため、届くまで待つ (100 回 × 20 ミリ秒 = 2 秒まで: 手元の simulator では 0.1 秒以内に届く。届かない時にテストを止めないための上限)
    for _ in 0..<100 where receivedCount == 0 {
        try await Task.sleep(for: .milliseconds(20))
    }
    // 2 つ目が遅れて届かないことを見るために少し待つ (0.2 秒: 1 つ目が届くまでの時間より長い)
    try await Task.sleep(for: .milliseconds(200))
    #expect(receivedCount == 1)
}

/// 本体アプリが書くキーボードの一覧に、チャットの返信の指示が入り、指示のキーが無い古い一覧も読めること
@Test func keyboardChatsCarryReplyGuidance() throws {
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    try changeChatReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", changedAt: Date(timeIntervalSinceReferenceDate: 500), directoryURL: readingHistoryDirectoryURL)
    try saveKeyboardChats(readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL) == [KeyboardChat(id: chatID, title: "Mika", icon: nil, replyGuidance: "Keep it short")])

    try Data(#"[{"id":"\#(chatID.uuidString)","title":"Mika"}]"#.utf8).write(to: keyboardChatsFileURL)
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL) == [KeyboardChat(id: chatID, title: "Mika", icon: nil)])
}

/// 本体アプリの欄で保存した返信の指示は、前後の空白を除いてチャットに入り、書き換えた時刻が残り、キーボードが読む一覧にもすぐ入ること。
/// 空にして保存すると、チャットと一覧の両方で指示が外れること
@Test func saveReplyGuidanceEnteredInAppUpdatesChatAndKeyboardChats() throws {
    let directoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)

    try saveReplyGuidanceEnteredInApp(
        chatID: chatID, enteredReplyGuidance: " Keep it short\n", changedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: directoryURL,
        keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(loadChats(directoryURL: directoryURL).first?.replyGuidance == "Keep it short")
    #expect(loadChats(directoryURL: directoryURL).first?.replyGuidanceChangedAt == Date(timeIntervalSinceReferenceDate: 1000))
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).first?.replyGuidance == "Keep it short")

    try saveReplyGuidanceEnteredInApp(
        chatID: chatID, enteredReplyGuidance: " ", changedAt: Date(timeIntervalSinceReferenceDate: 1001), directoryURL: directoryURL,
        keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(loadChats(directoryURL: directoryURL).first?.replyGuidance == nil)
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL) == [KeyboardChat(id: chatID, title: "Mika", icon: nil)])
}

/// キーボードが一覧を読む時、頼みを先に読み、その後に一覧を読むこと: 頼みを読んだ後に、本体アプリが頼みをチャットに保存して一覧を書き直し、頼みを消しても、
/// 新しい指示が出ること (一覧を先に読むと、古い一覧と、消えた後の頼みを読んで、古い指示が出る)
@Test func loadKeyboardChatsApplyingReplyGuidanceRequestsReadsRequestsBeforeChats() throws {
    let requestsDirectoryURL = temporaryDirectoryURL()
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    try saveKeyboardChats(readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(
        saveReplyGuidance(
            chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: requestsDirectoryURL,
            notificationName: testNotificationName))

    let chats = try loadKeyboardChatsApplyingReplyGuidanceRequests(requests: loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL)) {
        // 頼みを読んだ後・一覧を読む前に、本体アプリが頼みを扱い終える
        try? applyKeyboardReplyGuidanceRequests(
            requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
        return loadKeyboardChats(fileURL: keyboardChatsFileURL)
    }
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL).isEmpty)
    #expect(chats.map(\.replyGuidance) == ["Keep it short"])
    #expect(
        loadKeyboardChatsApplyingReplyGuidanceRequests(requestsDirectoryURL: requestsDirectoryURL, chatsFileURL: keyboardChatsFileURL).map(\.replyGuidance)
            == ["Keep it short"])
    #expect(loadKeyboardChatsApplyingReplyGuidanceRequests(requestsDirectoryURL: nil, chatsFileURL: nil).isEmpty)
}
