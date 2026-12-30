import Foundation

/// キーボードの中で利用者が書いた、チャットの返信の指示 (Chat.replyGuidance) を本体アプリへ渡す頼み 1 つ。
/// キーボードが App Group に頼みごとに 1 つのファイルとして書き、本体アプリが読んでチャットに保存し、読んだファイルを消す。
/// 書くにはフルアクセスが要る (Apple の文書: フルアクセスの無いキーボードは「prevents writing to the containing app's shared group containers (reading is permitted)」
/// https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard )
nonisolated struct KeyboardReplyGuidanceRequest: Codable, Equatable, Sendable {
    /// 指示を書いたチャットの識別子 (Chat の id)
    let chatID: UUID
    /// 書いた指示。空にして保存した時 (指示を外す) は nil
    let replyGuidance: String?
    /// 利用者が保存を押した時刻。同じチャットに頼みが複数ある時に、新しい方を後から当てる順を決める
    let requestedAt: Date
}

/// キーボードが書いた返信の指示の頼みを置くディレクトリの場所を返す。キーボードが書き、本体アプリが読んで消す App Group の共有コンテナの中にある。
/// App Group を使えない時は nil
func keyboardReplyGuidanceRequestsDirectoryURL() -> URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?
        .appendingPathComponent("keyboard-reply-guidance-requests", isDirectory: true)
}

/// directoryURL の中の、頼み (request) のファイルの場所を返す。名前は、チャットの識別子と、保存を押した時刻 (2001-01-01 からの秒)。
/// 頼みごとに別のファイルにする (同じチャットに書き直した時に、本体アプリが読んでいる途中の前の頼みを置き換えないため。本体アプリは読んだ頼みのファイルだけを消す)
nonisolated func keyboardReplyGuidanceRequestFileURL(directoryURL: URL, request: KeyboardReplyGuidanceRequest) -> URL {
    directoryURL.appendingPathComponent("\(request.chatID.uuidString)-\(request.requestedAt.timeIntervalSinceReferenceDate).json")
}

/// request を directoryURL に保存する (ディレクトリが無ければ作る)。保存できなかった時はエラーを投げ、頼みのファイルを残さない。
/// 利用者が書いた文のため、バックアップから外す (履歴のチャットと同じ扱い)
nonisolated func saveKeyboardReplyGuidanceRequest(request: KeyboardReplyGuidanceRequest, directoryURL: URL) throws {
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    var fileURL = keyboardReplyGuidanceRequestFileURL(directoryURL: directoryURL, request: request)
    try JSONEncoder().encode(request).write(to: fileURL, options: .atomic)
    var resourceValues = URLResourceValues()
    resourceValues.isExcludedFromBackup = true
    do {
        try fileURL.setResourceValues(resourceValues)
    } catch {
        // 外せなかった頼みは消す: 保存できなかったと利用者に出すのに、残った頼みを本体アプリが後で保存しないようにする (消せない時も、元のエラーを投げる)
        try? FileManager.default.removeItem(at: fileURL)
        throw error
    }
}

/// directoryURL に保存してある返信の指示の頼みを、保存を押した時刻の古い順にすべて返す。ディレクトリが無い時は空。読めない中身のファイルは飛ばす
nonisolated func loadKeyboardReplyGuidanceRequests(directoryURL: URL) -> [KeyboardReplyGuidanceRequest] {
    // 空: ディレクトリがまだ無い (キーボードが 1 度も書いていない) 時は、頼みが無い
    ((try? FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)) ?? [])
        .compactMap { fileURL in (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(KeyboardReplyGuidanceRequest.self, from: $0) } }
        .sorted { $0.requestedAt < $1.requestedAt }
}

/// 本体アプリが置いたチャットの一覧 (chats) に、キーボードが書いてまだ本体アプリが扱っていない返信の指示の頼み (requests。保存を押した時刻の古い順) を当てた一覧を返す。
/// 頼みのあるチャットは、指示を、いちばん新しい頼みの指示にする (保存を押した直後から、キーボードに書いた指示が出るようにする)。頼みの無いチャットはそのまま
nonisolated func keyboardChatsApplyingReplyGuidanceRequests(chats: [KeyboardChat], requests: [KeyboardReplyGuidanceRequest]) -> [KeyboardChat] {
    chats.map { chat in
        requests.last { $0.chatID == chat.id }.map { KeyboardChat(id: chat.id, title: chat.title, icon: chat.icon, replyGuidance: $0.replyGuidance) } ?? chat
    }
}

/// キーボードに出すチャットの一覧を読んで返す: 本体アプリが置いた一覧 (chatsFileURL) に、まだ扱われていない返信の指示の頼み (requestsDirectoryURL) を当てたもの。
/// 頼みを読んだ後に、一覧を読む。本体アプリは、一覧を書き直してから頼みを消すため、この順なら、読んでいる間に本体アプリが両方を終えても、
/// 古い一覧に頼みを当て損ねた古い指示を返さない (頼みが残っていれば当たり、消えていれば、後から読む一覧はもう新しい)。
/// 場所が nil の時 (App Group を使えない) は、頼みは無いもの・一覧は空として扱う
nonisolated func loadKeyboardChatsApplyingReplyGuidanceRequests(requestsDirectoryURL: URL?, chatsFileURL: URL?) -> [KeyboardChat] {
    loadKeyboardChatsApplyingReplyGuidanceRequests(
        // 場所が無い時は空: 書いた頼みが無く、本体アプリが置いた一覧の指示をそのまま出す
        requests: requestsDirectoryURL.map { loadKeyboardReplyGuidanceRequests(directoryURL: $0) } ?? [],
        // 一覧を読めない時は空: チャットの並びを出さず、チャットを選ばせない
        loadChats: { chatsFileURL.map { loadKeyboardChats(fileURL: $0) } ?? [] }
    )
}

/// 先に読んだ頼み (requests) を、その後に loadChats で読むチャットの一覧に当てて返す (頼みを読んだ後に一覧を読む順を、引数の形で決める。
/// テストが、頼みを読んだ後に本体アプリが一覧を書き直して頼みを消す場合を、loadChats の中で起こして確かめる)
nonisolated func loadKeyboardChatsApplyingReplyGuidanceRequests(requests: [KeyboardReplyGuidanceRequest], loadChats: () -> [KeyboardChat]) -> [KeyboardChat] {
    keyboardChatsApplyingReplyGuidanceRequests(chats: loadChats(), requests: requests)
}

/// キーボードが、返信の指示の頼みを書いたことを本体アプリに知らせる Darwin notification の名前。
/// 状態の値は使わない (指示の文は 64 ビットに載らないため、ファイルに書いてから、書いたことだけを知らせる)
let keyboardReplyGuidanceRequestDarwinNotificationName = "com.bannzai.poppo.keyboard-reply-guidance-request"

/// キーボードの中で書いた、チャット (chatID) の返信の指示 (replyGuidance。空の文は指示を外す) を、本体アプリへ渡す頼みにして directoryURL に書き、
/// 書いたことを notificationName の Darwin notification で本体アプリに知らせる (キーボードは keyboardReplyGuidanceRequestDarwinNotificationName を渡す)。
/// requestedAt は保存を押した時刻。頼みを書けた時に true を返す
/// (知らせを送れなくても true: 本体アプリは、次に起動した時・画面の状態が変わった時にも頼みを読む)。
/// directoryURL が nil の時 (App Group を使えない) と、書けなかった時 (フルアクセスが無い など) は false
func saveReplyGuidance(chatID: UUID, replyGuidance: String, requestedAt: Date, directoryURL: URL?, notificationName: String) -> Bool {
    guard let directoryURL,
        (try? saveKeyboardReplyGuidanceRequest(
            request: KeyboardReplyGuidanceRequest(chatID: chatID, replyGuidance: replyGuidance.isEmpty ? nil : replyGuidance, requestedAt: requestedAt),
            directoryURL: directoryURL
        )) != nil
    else {
        return false
    }
    postDarwinNotification(notificationName: notificationName)
    return true
}
