#if DEBUG
import CoreGraphics
import Foundation

/// 読み取った時点の見本を directoryURL の履歴に足し、見本のセクション「仕事」を作ってチャット「# design-review」をそこへ移す。
/// simulator では取り込みが始まらず、何日も前の時点も作れないため、一覧・会話の画面の横送り・検索・セクション・14 日の消去を確かめる状態を作る。
/// 足すのは次の時点 (now からの時刻):
/// - 「# design-review」: 6 日前・2 日前・1 時間前の 3 つ (会話の画面の横送り)。1 時間前の時点には見本のメモを付ける
/// - 「Harbor Books」: 3 時間前の 1 つ
/// - チャットの名前を読めなかった時点: 30 分前の 1 つ (一覧の「名前を読めなかった時点」の行)
/// - 15 日前の「# design-review」の時点: 1 つ (残す期間を過ぎているため、足した直後に消え、一覧に出ない)
/// 画面の画像は見本のチャットの画面を描いて本体アプリの中に置く。時点の保存は本物の読み取りと同じ upsertReadingMoment を通す
/// (チャットは画面から読んだ名前で決まる)。何度押しても、前に入れた見本の時点を同じ id で置き換えるため、見本の時点は増えない
/// (チャットの名前とセクションは、前に入れたものを使う)。保存できない時はエラーを投げる
@MainActor func addDebugReadingHistorySamples(now: Date, directoryURL: URL) throws {
    let designReviewImage = try debugSampleChatScreenImage(sampleChat: .designReview)
    let harborBooksImage = try debugSampleChatScreenImage(sampleChat: .harborBooks)
    for sample in debugReadingMomentSamples(now: now) {
        _ = try upsertReadingMoment(
            readingMoment: sample.readingMoment,
            screenImageFileImage: sample.sampleChat.map { $0 == .designReview ? designReviewImage : harborBooksImage },
            now: now,
            directoryURL: directoryURL
        )
    }
    try removeExpiredReadingHistory(now: now, directoryURL: directoryURL)
    if let designReviewChat = loadChats(directoryURL: directoryURL).first(where: { $0.titleReadFromScreen == DebugSampleChat.designReview.title }) {
        try moveChat(
            chatID: designReviewChat.id,
            // 名前: 見本のセクションが既にあれば作り直さない (押すたびに同じ名前のセクションが増えないため)
            sectionID: loadChatSections(directoryURL: directoryURL).first { $0.name == "仕事" }?.id
                ?? addChatSection(id: UUID(), name: "仕事", directoryURL: directoryURL)?.id,
            directoryURL: directoryURL
        )
    }
}

/// 見本の読み取った時点と、その画面の画像に描く見本のチャット (画像を置かない時点は nil)。now からの時刻で作る。
/// id は見本ごとに決まった値にし、何度足しても同じ時点を置き換えるようにする
private nonisolated func debugReadingMomentSamples(now: Date) -> [(readingMoment: ReadingMoment, sampleChat: DebugSampleChat?)] {
    [
        // 15 日前: 残す期間 (14 日) を 1 日過ぎた時点
        (id: "00000000-0000-0000-0000-000000000001", secondsAgo: 15 * 24 * 60 * 60, sampleChat: DebugSampleChat?.some(.designReview), memo: String?.none),
        (id: "00000000-0000-0000-0000-000000000002", secondsAgo: 6 * 24 * 60 * 60, sampleChat: .designReview, memo: nil),
        (id: "00000000-0000-0000-0000-000000000003", secondsAgo: 2 * 24 * 60 * 60, sampleChat: .designReview, memo: nil),
        (id: "00000000-0000-0000-0000-000000000004", secondsAgo: 60 * 60, sampleChat: .designReview, memo: "金曜までに返事する"),
        (id: "00000000-0000-0000-0000-000000000005", secondsAgo: 3 * 60 * 60, sampleChat: .harborBooks, memo: nil),
        (id: "00000000-0000-0000-0000-000000000006", secondsAgo: 30 * 60, sampleChat: nil, memo: nil),
    ]
    .compactMap { sample in
        UUID(uuidString: sample.id).map { id in
            (
                readingMoment: ReadingMoment(
                    id: id,
                    readAt: now.addingTimeInterval(-Double(sample.secondsAgo)),
                    chatTitleReadFromScreen: sample.sampleChat?.title,
                    speakerNames: sample.sampleChat?.messages.map { String($0.header.split(separator: " ").dropLast(2).joined(separator: " ")) } ?? [],
                    targetLanguageIdentifier: nil,
                    chatPartnerRelationship: nil,
                    messages: (sample.sampleChat?.messages.map(\.body) ?? ["Are you joining the standup tomorrow?"]).map { body in
                        TranslatedMessage(originalText: body, translatedText: "(見本の訳) \(body)")
                    },
                    replySuggestions: [ReplySuggestion(text: "Thanks, I will check it.", meaning: "ありがとう、確認します")],
                    screenImage: sample.sampleChat.map { _ in .appContainerFile },
                    recordingPosition: nil,
                    chatID: nil,
                    memo: sample.memo,
                    isReadByScreenCapture: false
                ),
                sampleChat: sample.sampleChat
            )
        }
    }
}
#endif
