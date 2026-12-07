#if DEBUG
import Foundation
import Testing

@testable import Poppo

// 開発用のチャットの画面で、Poppo のキーボードと標準のキーボードを出し入れした録画を、録った時に本体アプリが受け取ったキーボードの合図と一緒に
// 取り込みの controller に流し、どの映像を読み、どの映像を読まなかったかを確かめる ( https://github.com/bannzai/poppo/issues/94 )。
// 録り方と、録画の時刻と合図の時刻の合わせ方は CaptureVideoSamples/README.md「キーボードを出し入れした録画」

/// 録画の見本の記録 (videoFileName) の、キーボードの出入りの出来事。記録に無い時はテストを失敗にする
private func keyboardEvents(videoFileName: String) throws -> [CaptureVideoSampleKeyboardEvent] {
    try #require(try captureVideoSamples().first { $0.videoFileName == videoFileName }?.keyboardEvents)
}

/// 録画の見本の記録 (videoFileName) の、Poppo のキーボードが映っている最初の映像の時刻。記録に無い時はテストを失敗にする
private func poppoKeyboardFirstShownSeconds(videoFileName: String) throws -> Double {
    try #require(try captureVideoSamples().first { $0.videoFileName == videoFileName }?.poppoKeyboardFirstShownSeconds)
}

/// 出来事 (keyboardEvents) のうち、名前が name のものの時刻 (録画の先頭からの秒)。録画の中の時刻の順
private func seconds(keyboardEvents: [CaptureVideoSampleKeyboardEvent], name: String) -> [Double] {
    keyboardEvents.filter { $0.name == name }.map(\.seconds)
}

/// 録画 (videoFileName) を、出来事 (keyboardEvents) のうちの Poppo のキーボードの合図と一緒に流した結果を返す。
/// 読んだ映像の時刻と翻訳に渡された原文を、合うケースでも標準出力に出す (CI のログで、どの映像を読んだかを確かめるため)。
/// label は、同じ録画を違う合図で流した時に、出力を見分ける名前
private func replayedKeyboardVideo(videoFileName: String, keyboardEvents: [CaptureVideoSampleKeyboardEvent], label: String) async throws -> CaptureVideoReplayResult {
    let result = try await replayCaptureVideo(
        videoFileURL: try captureVideoSampleFileURL(fileName: videoFileName),
        latestReadingFileURL: temporaryFileURL(),
        keyboardVisibilityEvents: keyboardEvents.compactMap { keyboardEvent in
            KeyboardVisibilityEvent(rawValue: keyboardEvent.name).map { (seconds: keyboardEvent.seconds, keyboardVisibilityEvent: $0) }
        }
    )
    print(
        """
        [keyboard-signal-replay] file=\(videoFileName) label=\(label) receivedFrames=\(result.diagnostics.map { String($0.receivedFrameCount) } ?? "診断の記録が無い") \
        readings=\(result.readingFrameSeconds) translated=\(result.translatedFrameSeconds)
          合図: \(keyboardEvents.map { "\($0.name)@\($0.seconds)" }.joined(separator: " "))
        \(zip(result.translatedFrameSeconds, result.translatedMessageTexts).map { "  \($0) 秒: \($1)" }.joined(separator: "\n"))
        """
    )
    return result
}

/// 流した結果 (result) を出す文。#expect が失敗した時に、読んだ映像の時刻と翻訳に渡された原文を出す
private func replayComment(result: CaptureVideoReplayResult) -> Comment {
    Comment(rawValue: "readings=\(result.readingFrameSeconds) translated=\(result.translatedFrameSeconds) texts=\(result.translatedMessageTexts)")
}

/// 翻訳に渡された原文 (result) の行のうち、開発用のチャットの画面の発言の一部でないもの (標準のキーボードのキー・入力欄の文・画面の上のバーの文)。
/// 数え方は試すケースと同じ (compareChatReadingCase の発言でない文。4 文字より短い行は数えない)
private func nonMessageTextLines(result: CaptureVideoReplayResult, videoFileName: String) throws -> [String] {
    compareChatReadingCase(
        readings: zip(result.translatedFrameSeconds, result.translatedMessageTexts).map { seconds, passedTexts in
            // 映っている発言の正解は使わない (発言でない文の行だけを見る) ため、空にする
            ChatReadingCaseReading(
                checkpoint: CaptureVideoSampleCheckpoint(seconds: seconds, fullyShownMessageIndices: [], partlyShownMessageIndices: [], idealLines: nil),
                passedTexts: passedTexts
            )
        },
        sample: try #require(try captureVideoSamples().first { $0.videoFileName == videoFileName })
    ).nonMessageTextLines
}

/// 画面の正解の発言と、Poppo のキーボードに出ていた文 (訳文・返信案) を、翻訳に渡された原文 (result) と比べる
private func comparison(result: CaptureVideoReplayResult) -> CaptureVideoReplayComparison {
    compareCaptureVideoReplay(
        translatedMessageTexts: result.translatedMessageTexts,
        messages: debugChatScreenMessages,
        keyboardReading: debugChatScreenLatestReading(capturedAt: Date())
    )
}

// 0.5: キーボードが引っ込んだ後も入力欄のカーソルが約 0.5 秒ごとに点滅し、その度に映像が届くため、合図の後の最初の映像は 0.5 秒以内に届く
/// 読み取りを再開できるようになってから、最初の映像を読むまでの時間の上限 (秒)
private let firstReadingDelayLimit = 0.5

/// キーボードを出し入れした録画の記録の発言が、開発用のチャットの画面に出す発言 (debugChatScreenMessages) と一致すること。
/// 画面の発言を変えた時に、録画を録り直す必要があることを知らせるため
@Test func keyboardCaptureVideoSampleRecordsMatchDevChatScreenMessages() throws {
    let samples = try captureVideoSamples().filter { $0.keyboardEvents != nil }

    // 5: CaptureVideoSamples/README.md「キーボードを出し入れした録画」の表の録画の数
    #expect(samples.count == 5)
    for sample in samples {
        #expect(
            sample.messages == debugChatScreenMessages.map { CaptureVideoSampleMessage(speakerName: $0.speakerName, text: $0.text, isFromUser: $0.isFromUser) },
            "\(sample.videoFileName): 開発用のチャットの画面の発言を変えた時は、録画を録り直して記録を直す (手順は CaptureVideoSamples/README.md)"
        )
    }
}

/// Poppo のキーボードを約 15 秒出したままにしてから「Retranslate」で引っ込めた録画を流すと、
/// - Poppo のキーボードが映っている最初の映像から、引っ込んだ合図を受けるまでの映像を 1 枚も読まないこと (出したままの間に読み取りの回数が増えない)
/// - 引っ込んだ合図の後に届いた映像から読み直すこと (キーボードが出ている間に見送って持っていた映像は読まない)
/// - Poppo のキーボードに映っていた訳文・返信案が、発言として翻訳に渡らないこと
/// 5 分で打ち切る: devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation と同じく、simulator で Vision が固まった時に CI の制限時間まで待たないため
@Test(.timeLimit(.minutes(5)))
func poppoKeyboardShownForOverTenSecondsIsNotReadAndReadingRestartsFromFrameAfterDisappearedSignal() async throws {
    let videoFileName = "capture-video-keyboard-poppo-retranslate.mp4"
    let keyboardEvents = try keyboardEvents(videoFileName: videoFileName)
    let keyboardFirstShownSeconds = try poppoKeyboardFirstShownSeconds(videoFileName: videoFileName)
    let disappearedSeconds = try #require(seconds(keyboardEvents: keyboardEvents, name: KeyboardVisibilityEvent.disappeared.rawValue).first)
    let result = try await replayedKeyboardVideo(videoFileName: videoFileName, keyboardEvents: keyboardEvents, label: "recorded")
    let readingSecondsAfterDisappeared = result.readingFrameSeconds.filter { $0 > disappearedSeconds }

    // 10: issue #94 の確かめる項目「キーボードを出したまま 10 秒以上」
    #expect(disappearedSeconds - keyboardFirstShownSeconds >= 10)
    #expect(result.readingFrameSeconds.contains { $0 < keyboardFirstShownSeconds }, replayComment(result: result))
    #expect(result.readingFrameSeconds.filter { $0 >= keyboardFirstShownSeconds && $0 <= disappearedSeconds }.isEmpty, replayComment(result: result))
    #expect(try #require(readingSecondsAfterDisappeared.first) <= disappearedSeconds + firstReadingDelayLimit, replayComment(result: result))
    #expect(comparison(result: result).missingMessageTexts.isEmpty, replayComment(result: result))
    #expect(comparison(result: result).keyboardTextLines.isEmpty, replayComment(result: result))
    // 入力欄の上に出る iOS の「AutoFill」のボタンの文字が、発言として翻訳に渡る ( https://github.com/bannzai/poppo/issues/117 )。直した時に囲みを外す
    let nonMessageLines = try nonMessageTextLines(result: result, videoFileName: videoFileName)
    withKnownIssue("「AutoFill」のボタンの文字が発言として翻訳に渡る (https://github.com/bannzai/poppo/issues/117)", isIntermittent: false) {
        #expect(nonMessageLines.isEmpty, "発言でない文が渡った: \(nonMessageLines)")
    }
    #expect(result.diagnostics?.stopReason == nil)
}

/// Poppo のキーボードを「Retranslate」で引っ込めた後、画面が動かず映像が 1 枚も届かない録画 (引っ込み切った所で切った録画) を流すと、
/// Poppo のキーボードが映っている最初の映像より後の映像を 1 枚も読まないこと (キーボードが出ている間に見送って持っていた映像を、引っ込んだ後に読み直さない)
/// 5 分で打ち切る: devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation と同じく、simulator で Vision が固まった時に CI の制限時間まで待たないため
@Test(.timeLimit(.minutes(5)))
func nothingIsReadAfterPoppoKeyboardDisappearsWhenNoFrameArrivesAfterDisappearedSignal() async throws {
    let videoFileName = "capture-video-keyboard-poppo-retranslate-still.mp4"
    let keyboardEvents = try keyboardEvents(videoFileName: videoFileName)
    let keyboardFirstShownSeconds = try poppoKeyboardFirstShownSeconds(videoFileName: videoFileName)
    let result = try await replayedKeyboardVideo(videoFileName: videoFileName, keyboardEvents: keyboardEvents, label: "recorded")

    #expect(result.readingFrameSeconds.contains { $0 < keyboardFirstShownSeconds }, replayComment(result: result))
    #expect(result.readingFrameSeconds.filter { $0 >= keyboardFirstShownSeconds }.isEmpty, replayComment(result: result))
    #expect(comparison(result: result).keyboardTextLines.isEmpty, replayComment(result: result))
    #expect(result.diagnostics?.stopReason == nil)
}

/// Poppo のキーボードを地球儀のキーで標準のキーボードに切り替えた録画を流すと、Poppo のキーボードが出ている間は読まず、
/// 切り替えた時の引っ込んだ合図のすぐ後の映像 (標準のキーボードが出ている画面) から読み直すこと。
/// 標準のキーボードのキーの文字が、発言として翻訳に渡らないことも確かめる
/// 5 分で打ち切る: devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation と同じく、simulator で Vision が固まった時に CI の制限時間まで待たないため
@Test(.timeLimit(.minutes(5)))
func readingRestartsWhenPoppoKeyboardIsSwitchedToStandardKeyboard() async throws {
    let videoFileName = "capture-video-keyboard-poppo-switch.mp4"
    let keyboardEvents = try keyboardEvents(videoFileName: videoFileName)
    let keyboardFirstShownSeconds = try poppoKeyboardFirstShownSeconds(videoFileName: videoFileName)
    let disappearedSeconds = try #require(seconds(keyboardEvents: keyboardEvents, name: KeyboardVisibilityEvent.disappeared.rawValue).first)
    let result = try await replayedKeyboardVideo(videoFileName: videoFileName, keyboardEvents: keyboardEvents, label: "recorded")

    #expect(result.readingFrameSeconds.contains { $0 < keyboardFirstShownSeconds }, replayComment(result: result))
    #expect(result.readingFrameSeconds.filter { $0 >= keyboardFirstShownSeconds && $0 <= disappearedSeconds }.isEmpty, replayComment(result: result))
    #expect(try #require(result.readingFrameSeconds.first { $0 > disappearedSeconds }) <= disappearedSeconds + firstReadingDelayLimit, replayComment(result: result))
    #expect(comparison(result: result).missingMessageTexts.isEmpty, replayComment(result: result))
    #expect(comparison(result: result).keyboardTextLines.isEmpty, replayComment(result: result))
    // 入力欄の上に出る iOS の「AutoFill」のボタンの文字が、発言として翻訳に渡る ( https://github.com/bannzai/poppo/issues/117 )。直した時に囲みを外す
    let nonMessageLines = try nonMessageTextLines(result: result, videoFileName: videoFileName)
    withKnownIssue("「AutoFill」のボタンの文字が発言として翻訳に渡る (https://github.com/bannzai/poppo/issues/117)", isIntermittent: false) {
        #expect(nonMessageLines.isEmpty, "発言でない文が渡った: \(nonMessageLines)")
    }
    #expect(result.diagnostics?.stopReason == nil)
}

/// Poppo のキーボードを標準のキーボードに切り替えた録画を、引っ込んだ合図を取りこぼしたことにして (引っ込んだ合図を除いて) 流すと、
/// 最後の出ている合図から keyboardShownSignalTimeout 秒経つまで読まず、経った後に読み直すこと。
/// 引っ込んだ合図が届かない場合 (キーボード拡張が止められた等) を simulator で起こせなかったため、録った合図から引っ込んだ合図だけを除いて作る
/// 5 分で打ち切る: devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation と同じく、simulator で Vision が固まった時に CI の制限時間まで待たないため
@Test(.timeLimit(.minutes(5)))
func readingRestartsAfterTimeoutWhenDisappearedSignalIsLost() async throws {
    let videoFileName = "capture-video-keyboard-poppo-switch.mp4"
    let keyboardEvents = try keyboardEvents(videoFileName: videoFileName).filter { $0.name != KeyboardVisibilityEvent.disappeared.rawValue }
    let keyboardFirstShownSeconds = try poppoKeyboardFirstShownSeconds(videoFileName: videoFileName)
    let lastShownSeconds = try #require(seconds(keyboardEvents: keyboardEvents, name: KeyboardVisibilityEvent.shown.rawValue).last)
    let result = try await replayedKeyboardVideo(videoFileName: videoFileName, keyboardEvents: keyboardEvents, label: "without-disappeared")

    // 0.2: 止める時間が終わった時に読むのは、持っていた最後の映像か、その時に届いた映像で、持っていた映像は少し前のことがあるため (映像の間隔は 0.1 秒以上)
    #expect(
        result.readingFrameSeconds.filter { $0 >= keyboardFirstShownSeconds && $0 < lastShownSeconds + keyboardShownSignalTimeout - 0.2 }.isEmpty,
        replayComment(result: result)
    )
    #expect(
        try #require(result.readingFrameSeconds.first { $0 >= keyboardFirstShownSeconds }) <= lastShownSeconds + keyboardShownSignalTimeout + firstReadingDelayLimit,
        replayComment(result: result)
    )
    #expect(comparison(result: result).keyboardTextLines.isEmpty, replayComment(result: result))
    #expect(result.diagnostics?.stopReason == nil)
}

/// Poppo のキーボードの訳文と返信案の一覧に指を付けたまま 8.8 秒動かし続けた録画を流すと、
/// - 録った合図で、出ている合図が keyboardShownSignalTimeout 秒より短い間隔で届き続けていること (指で動かしている間もキーボード拡張が合図を送る)
/// - 最初の合図から引っ込んだ合図まで、映像を 1 枚も読まないこと
/// 5 分で打ち切る: devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation と同じく、simulator で Vision が固まった時に CI の制限時間まで待たないため
@Test(.timeLimit(.minutes(5)))
func readingStaysPausedWhilePoppoKeyboardListIsDragged() async throws {
    let videoFileName = "capture-video-keyboard-poppo-drag.mp4"
    let keyboardEvents = try keyboardEvents(videoFileName: videoFileName)
    let keyboardVisibilityEventSeconds = keyboardEvents.filter { KeyboardVisibilityEvent(rawValue: $0.name) != nil }.map(\.seconds)
    let firstSignalSeconds = try #require(keyboardVisibilityEventSeconds.first)
    let disappearedSeconds = try #require(seconds(keyboardEvents: keyboardEvents, name: KeyboardVisibilityEvent.disappeared.rawValue).first)
    let result = try await replayedKeyboardVideo(videoFileName: videoFileName, keyboardEvents: keyboardEvents, label: "recorded")

    #expect(zip(keyboardVisibilityEventSeconds, keyboardVisibilityEventSeconds.dropFirst()).allSatisfy { $1 - $0 < keyboardShownSignalTimeout })
    #expect(result.readingFrameSeconds.contains { $0 < firstSignalSeconds }, replayComment(result: result))
    #expect(result.readingFrameSeconds.filter { $0 >= firstSignalSeconds && $0 <= disappearedSeconds }.isEmpty, replayComment(result: result))
    #expect(try #require(result.readingFrameSeconds.first { $0 > disappearedSeconds }) <= disappearedSeconds + firstReadingDelayLimit, replayComment(result: result))
    #expect(comparison(result: result).missingMessageTexts.isEmpty, replayComment(result: result))
    #expect(comparison(result: result).keyboardTextLines.isEmpty, replayComment(result: result))
    #expect(result.diagnostics?.stopReason == nil)
}

/// 標準のキーボードを出し入れした録画を流すと、Poppo のキーボードの合図は届かず、標準のキーボードが出ている間も読み取りが止まらないこと。
/// 標準のキーボードのキーの文字が、発言として翻訳に渡らないことも確かめる
/// 5 分で打ち切る: devChatScreenCaptureVideoPassesAllMessagesAndNoKeyboardTextsToTranslation と同じく、simulator で Vision が固まった時に CI の制限時間まで待たないため
@Test(.timeLimit(.minutes(5)))
func readingContinuesWhileStandardKeyboardIsShownAndKeyTextsAreNotPassedToTranslation() async throws {
    let videoFileName = "capture-video-keyboard-standard.mp4"
    let keyboardEvents = try keyboardEvents(videoFileName: videoFileName)
    let keyboardDidShowSeconds = try #require(seconds(keyboardEvents: keyboardEvents, name: "host-keyboard-did-show").first)
    let keyboardWillHideSeconds = try #require(seconds(keyboardEvents: keyboardEvents, name: "host-keyboard-will-hide").first)
    let result = try await replayedKeyboardVideo(videoFileName: videoFileName, keyboardEvents: keyboardEvents, label: "recorded")

    #expect(keyboardEvents.allSatisfy { KeyboardVisibilityEvent(rawValue: $0.name) == nil })
    // 2: 標準のキーボードが出切ってから引っ込み始めるまで約 7.3 秒あり、読み取りは screenReadingInterval (2 秒) ごとのため、止まっていなければ 2 回以上読む
    #expect(result.readingFrameSeconds.filter { $0 > keyboardDidShowSeconds && $0 < keyboardWillHideSeconds }.count >= 2, replayComment(result: result))
    #expect(comparison(result: result).missingMessageTexts.isEmpty, replayComment(result: result))
    #expect(try nonMessageTextLines(result: result, videoFileName: videoFileName).isEmpty, replayComment(result: result))
    #expect(result.diagnostics?.stopReason == nil)
}
#endif
