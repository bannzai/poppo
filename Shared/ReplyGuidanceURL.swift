#if DEBUG
import Foundation

/// 本体アプリを開く URL スキーム。Config/Poppo-Info.plist の CFBundleURLSchemes に登録してある値と同じにする。
/// ほかのアプリのスキームと重ならないよう、bundle identifier にする
nonisolated let poppoURLScheme = "com.bannzai.poppo"

/// 本体アプリでチャットの返信の指示を書く画面を開く URL の host
nonisolated let replyGuidanceURLHost = "reply-guidance"

/// 本体アプリで、チャット (chatID) の返信の指示を書く画面を開く URL を返す (com.bannzai.poppo://reply-guidance/<チャットの識別子>)
nonisolated func replyGuidanceURL(chatID: UUID) -> URL {
    // URL に使える文字だけの決まった形のため、必ず作れる
    URL(string: "\(poppoURLScheme)://\(replyGuidanceURLHost)/\(chatID.uuidString)")!
}

/// 本体アプリが受け取った url から、返信の指示を書くチャットの識別子を取り出して返す。
/// ほかのスキーム・ほかの host の URL と、path がチャットの識別子 1 つでない URL の時は nil
nonisolated func replyGuidanceChatID(url: URL) -> UUID? {
    guard url.scheme == poppoURLScheme, url.host() == replyGuidanceURLHost, url.pathComponents.count == 2 else {
        return nil
    }
    return UUID(uuidString: url.lastPathComponent)
}
#endif
