#if DEBUG
import CoreGraphics
import Foundation

/// 読み取った時点の見本を directoryURL の履歴に足し、見本のセクション「仕事」を作ってチャット「# design-review」をそこへ移す。
/// simulator では取り込みが始まらず、何日も前の時点も作れないため、一覧・会話の画面の横送り・検索・セクション・14 日の消去を確かめる状態を作る。
/// 足すのは次の時点 (now からの時刻):
/// - 「# design-review」: 6 日前・2 日前・1 時間前の 3 つ (会話の画面の横送り)。1 時間前の時点には見本のメモを付け、
///   取り込みで読んだ時点として見本の取り込みの動画の 4 秒の位置を持たせる (「この時点の動画を見る」を simulator で確かめるため)
/// - 「Harbor Books」: 3 時間前の 1 つ
/// - チャットの名前を読めなかった時点: 30 分前の 1 つ (一覧の「名前を読めなかった時点」の行)
/// - 15 日前の「# design-review」の時点: 1 つ (残す期間を過ぎているため、足した直後に消え、一覧に出ない)
/// 画面の画像は見本のチャットの画面を描いて本体アプリの中に置く。時点の保存は本物の読み取りと同じ upsertReadingMoment を通す
/// (チャットは画面から読んだ名前で決まる)。何度押しても、前に入れた見本の時点を同じ id で置き換えるため、見本の時点は増えない
/// (チャットの名前とセクションは、前に入れたものを使う)。見本の動画は、本物の取り込みと同じ CaptureVideoRecorder で書き直す。保存できない時はエラーを投げる
@MainActor func addDebugReadingHistorySamples(now: Date, directoryURL: URL) async throws {
    let designReviewImage = try debugSampleChatScreenImage(sampleChat: .designReview)
    let harborBooksImage = try debugSampleChatScreenImage(sampleChat: .harborBooks)
    // 4 秒前に始めた取り込み: 1 時間前の時点が動画の 4 秒の位置になるため
    try addCaptureRecording(
        captureRecording: CaptureRecording(id: debugSampleCaptureRecordingID, startedAt: now.addingTimeInterval(-60 * 60 - 4)),
        now: now,
        directoryURL: directoryURL
    )
    let recorder = CaptureVideoRecorder(
        fileURL: captureRecordingFileURL(captureRecordingID: debugSampleCaptureRecordingID, directoryURL: directoryURL),
        maxFileSize: captureVideoMaxFileSize
    )
    // 0 秒に「Harbor Books」、2 秒に「# design-review」の画面を映し、6 秒で閉じる (4 秒の位置で「# design-review」の画面が見える)。
    // 5 秒: 1 枚の符号化を待つ上限。見本を入れる操作が止まって見えない長さとして置いた (1 枚の符号化にかかる時間は測っていない)
    guard
        await recorder.appendWaitingForWriter(image: harborBooksImage, secondsFromStart: 0, timeout: .seconds(5)),
        await recorder.appendWaitingForWriter(image: designReviewImage, secondsFromStart: 2, timeout: .seconds(5))
    else {
        throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "見本の動画に画面を書けない: \(String(describing: recorder.stopReason))"])
    }
    await recorder.finish(secondsFromStart: 6)
    if case .failed(let description) = recorder.stopReason {
        throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "見本の動画を書けない: \(description)"])
    }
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

/// 利用者が自分で足したチャットの見本 2 つ (絵文字のアイコンの「Mika」と、色つきの頭文字のアイコンの「取引先 佐藤さん」) を directoryURL の履歴に足し、
/// キーボードの上の段に並べるチャットの一覧 (keyboardChatsFileURL。nil なら置かない) を書き直す。
/// 本体アプリの一覧のアイコンと、キーボードの上の段のチャットの並びを simulator で確かめる状態を作る。
/// 見本の id は決まった値で、何度押しても増えない (前に入れた見本の名前・アイコンを変えていた時は、変えたままにする)。保存できない時はエラーを投げる
nonisolated func addDebugUserMadeChatSamples(directoryURL: URL, keyboardChatsFileURL: URL?) throws {
    _ = try addChat(
        id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 1)),
        title: "Mika",
        icon: .emoji(character: "🌸"),
        targetLanguageIdentifier: Locale.Language(identifier: "ja").maximalIdentifier,
        chatPartnerRelationship: .friendOrFamily,
        directoryURL: directoryURL
    )
    _ = try addChat(
        id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 2)),
        title: "取引先 佐藤さん",
        icon: .coloredInitial(color: .blue),
        targetLanguageIdentifier: Locale.Language(identifier: "en").maximalIdentifier,
        chatPartnerRelationship: .superiorOrClient,
        directoryURL: directoryURL
    )
    try saveKeyboardChats(readingHistoryDirectoryURL: directoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
}

/// 見本の取り込みの動画の記録の id。何度足しても同じ記録と動画のファイルを置き換える
private nonisolated let debugSampleCaptureRecordingID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1))

/// 見本の読み取った時点と、その画面の画像に描く見本のチャット (画像を置かない時点は nil)。now からの時刻で作る。
/// id は見本ごとに決まった値にし、何度足しても同じ時点を置き換えるようにする
private nonisolated func debugReadingMomentSamples(now: Date) -> [(readingMoment: ReadingMoment, sampleChat: DebugSampleChat?)] {
    [
        // 15 日前: 残す期間 (14 日) を 1 日過ぎた時点
        (
            id: "00000000-0000-0000-0000-000000000001", secondsAgo: 15 * 24 * 60 * 60, sampleChat: DebugSampleChat?.some(.designReview), memo: String?.none,
            recordingSecondsFromStart: Double?.none
        ),
        (id: "00000000-0000-0000-0000-000000000002", secondsAgo: 6 * 24 * 60 * 60, sampleChat: .designReview, memo: nil, recordingSecondsFromStart: nil),
        (id: "00000000-0000-0000-0000-000000000003", secondsAgo: 2 * 24 * 60 * 60, sampleChat: .designReview, memo: nil, recordingSecondsFromStart: nil),
        (id: "00000000-0000-0000-0000-000000000004", secondsAgo: 60 * 60, sampleChat: .designReview, memo: "金曜までに返事する", recordingSecondsFromStart: 4),
        (id: "00000000-0000-0000-0000-000000000005", secondsAgo: 3 * 60 * 60, sampleChat: .harborBooks, memo: nil, recordingSecondsFromStart: nil),
        (id: "00000000-0000-0000-0000-000000000006", secondsAgo: 30 * 60, sampleChat: nil, memo: nil, recordingSecondsFromStart: nil),
    ]
    .compactMap { sample in
        UUID(uuidString: sample.id).map { id in
            (
                readingMoment: ReadingMoment(
                    id: id,
                    readAt: now.addingTimeInterval(-Double(sample.secondsAgo)),
                    chatTitleReadFromScreen: sample.sampleChat?.title,
                    speakerNames: sample.sampleChat?.messages.map { String($0.header.split(separator: " ").dropLast(2).joined(separator: " ")) } ?? [],
                    // 見本の訳文 (「(見本の訳)」を付けた文) は日本語へ訳した体で作るため
                    targetLanguageIdentifier: Locale.Language(identifier: "ja").maximalIdentifier,
                    messages: (sample.sampleChat?.messages.map(\.body) ?? ["Are you joining the standup tomorrow?"]).map { body in
                        TranslatedMessage(originalText: body, translatedText: "(見本の訳) \(body)")
                    },
                    replySuggestions: [ReplySuggestion(text: "Thanks, I will check it.", meaning: "ありがとう、確認します")],
                    screenImage: sample.sampleChat.map { _ in .appContainerFile },
                    recordingPosition: sample.recordingSecondsFromStart.map {
                        RecordingPosition(captureRecordingID: debugSampleCaptureRecordingID, secondsFromStart: $0)
                    },
                    chatID: nil,
                    memo: sample.memo
                ),
                sampleChat: sample.sampleChat
            )
        }
    }
}
#endif
