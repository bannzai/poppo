import Foundation
import Testing
import notify

@testable import Poppo

// キーボードの「返信を書く」の頼みと、本体アプリが置く取り込みの状態の扱い (Shared/TranslationRequest.swift) を確かめる

/// 頼んだ時刻として使う時刻
private let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)

/// 頼んだ時刻 (requestedAt) より前に始めた取り込みの最中で、番号 received までの頼みを受け取り、番号 handled の頼みを扱い終えた状態
/// (failure は、扱い終えた頼みで読み取り結果を作れなかった理由。作れた時は nil)
private func capturingStatus(received: UInt64?, handled: UInt64?, failure: KeyboardTranslationFailure?) -> KeyboardCaptureStatus {
    KeyboardCaptureStatus(
        captureStartedAt: requestedAt.addingTimeInterval(-10),
        receivedTranslationRequestNumber: received,
        handledTranslationRequestNumber: handled,
        handledTranslationRequestFailure: failure
    )
}

/// 番号 5 の頼みを requestedAt に頼んで、本体アプリへ送れた状態
private let sentRequest = (number: UInt64(5), requestedAt: requestedAt, isSent: true)

/// 取り込み中で、キーボードがフルアクセスを許可されていない時は、頼んでいても頼んでいなくても「フルアクセスが要る」になること。
/// 取り込み中でない時は、フルアクセスが無くても「取り込み中でない」のままであること (取り込みを始める案内を先に出すため)
@Test func keyboardTranslationStateIsFullAccessRequiredWhileCapturingWithoutFullAccess() {
    for pendingRequest in [nil, sentRequest, (number: UInt64(5), requestedAt: requestedAt, isSent: false)] {
        #expect(
            keyboardTranslationState(
                captureStatus: capturingStatus(received: nil, handled: nil, failure: nil),
                hasFullAccess: false,
                pendingRequest: pendingRequest,
                now: requestedAt
            ) == .fullAccessRequired
        )
        #expect(keyboardTranslationState(captureStatus: nil, hasFullAccess: false, pendingRequest: pendingRequest, now: requestedAt) == .notCapturing)
    }
}

/// 状態のファイルが無い時と、本体アプリが取り込み中でない時は、頼んでいても頼んでいなくても「取り込み中でない」になること
@Test func keyboardTranslationStateIsNotCapturingWithoutCapture() {
    for captureStatus in [
        nil,
        KeyboardCaptureStatus(captureStartedAt: nil, receivedTranslationRequestNumber: 5, handledTranslationRequestNumber: 5, handledTranslationRequestFailure: nil),
    ] {
        #expect(keyboardTranslationState(captureStatus: captureStatus, hasFullAccess: true, pendingRequest: nil, now: requestedAt) == .notCapturing)
        #expect(keyboardTranslationState(captureStatus: captureStatus, hasFullAccess: true, pendingRequest: sentRequest, now: requestedAt) == .notCapturing)
    }
}

/// 取り込み中で頼んでいない時は、本体アプリが前の頼みで読み取り結果を作れなかった状態を置いていても「返信を書く」を押せること
/// (キーボードを開き直した時に、前の結果を出さない)
@Test func keyboardTranslationStateIsReadyWithoutPendingRequest() {
    #expect(keyboardTranslationState(captureStatus: capturingStatus(received: nil, handled: nil, failure: nil), hasFullAccess: true, pendingRequest: nil, now: requestedAt) == .ready)
    #expect(keyboardTranslationState(captureStatus: capturingStatus(received: 5, handled: 5, failure: .failed), hasFullAccess: true, pendingRequest: nil, now: requestedAt) == .ready)
}

/// キーボードが頼みを本体アプリへ送れなかった時は、時間を待たずに「送れなかった」になること (何も出さずに「返信を書く」を押せる状態へ戻さない)。
/// 本体アプリが同じ番号を扱い終えた状態を置いていても、送れていない頼みの結果としては出さないこと
@Test func keyboardTranslationStateIsNotSentWhenRequestCouldNotBePosted() {
    let unsentRequest = (number: UInt64(5), requestedAt: requestedAt, isSent: false)
    for captureStatus in [
        capturingStatus(received: nil, handled: nil, failure: nil),
        capturingStatus(received: 5, handled: 5, failure: nil),
    ] {
        #expect(keyboardTranslationState(captureStatus: captureStatus, hasFullAccess: true, pendingRequest: unsentRequest, now: requestedAt) == .notSent)
        #expect(
            keyboardTranslationState(
                captureStatus: captureStatus, hasFullAccess: true, pendingRequest: unsentRequest, now: requestedAt.addingTimeInterval(keyboardTranslationRequestTimeout + 1)
            ) == .notSent
        )
    }
}

/// 頼みを本体アプリがまだ受け取っていない間 (受け取った番号が無い・頼みの番号より小さい) は、
/// 頼んでから 5 秒の直前までは「翻訳中」、5 秒ちょうどからは「届いていない」になること。60 秒を過ぎても「応えない」ではなく「届いていない」のままであること
@Test func keyboardTranslationStateIsNotReceivedWhenAppDoesNotReceiveRequest() {
    for captureStatus in [
        capturingStatus(received: nil, handled: nil, failure: nil),
        capturingStatus(received: 4, handled: 4, failure: nil),
    ] {
        #expect(keyboardTranslationState(captureStatus: captureStatus, hasFullAccess: true, pendingRequest: sentRequest, now: requestedAt) == .translating)
        #expect(
            keyboardTranslationState(
                captureStatus: captureStatus, hasFullAccess: true, pendingRequest: sentRequest, now: requestedAt.addingTimeInterval(keyboardTranslationRequestReceiptTimeout - 0.001)
            ) == .translating
        )
        #expect(
            keyboardTranslationState(
                captureStatus: captureStatus, hasFullAccess: true, pendingRequest: sentRequest, now: requestedAt.addingTimeInterval(keyboardTranslationRequestReceiptTimeout)
            ) == .notReceived
        )
        #expect(
            keyboardTranslationState(
                captureStatus: captureStatus, hasFullAccess: true, pendingRequest: sentRequest, now: requestedAt.addingTimeInterval(keyboardTranslationRequestTimeout + 1)
            ) == .notReceived
        )
    }
}

/// 本体アプリが頼みを受け取ったが扱い終えていない間 (受け取った番号が頼みの番号以上で、扱い終えた番号が無い・頼みの番号より小さい) は、
/// 5 秒を過ぎても「届いていない」にせず、頼んでから 60 秒の直前までは「翻訳中」、60 秒ちょうどからは「応えない」になること
@Test func keyboardTranslationStateWaitsForReceivedRequestUntilTimeout() {
    for captureStatus in [
        capturingStatus(received: 5, handled: nil, failure: nil),
        capturingStatus(received: 6, handled: 4, failure: .failed),
    ] {
        #expect(keyboardTranslationState(captureStatus: captureStatus, hasFullAccess: true, pendingRequest: sentRequest, now: requestedAt) == .translating)
        #expect(
            keyboardTranslationState(
                captureStatus: captureStatus, hasFullAccess: true, pendingRequest: sentRequest, now: requestedAt.addingTimeInterval(keyboardTranslationRequestReceiptTimeout)
            ) == .translating
        )
        #expect(
            keyboardTranslationState(
                captureStatus: captureStatus, hasFullAccess: true, pendingRequest: sentRequest, now: requestedAt.addingTimeInterval(keyboardTranslationRequestTimeout - 0.001)
            ) == .translating
        )
        #expect(
            keyboardTranslationState(
                captureStatus: captureStatus, hasFullAccess: true, pendingRequest: sentRequest, now: requestedAt.addingTimeInterval(keyboardTranslationRequestTimeout)
            ) == .noResponse
        )
    }
}

/// 頼みを扱い終えた時は、読み取り結果を作れていれば「返信を書く」を押せる状態に戻り、作れていなければ、その理由つきの「作れなかった」になること。
/// 扱い終えた番号が頼みの番号より大きい (後の頼みを扱い終えた) 時は、作れたかが分からないため「返信を書く」を押せる状態にすること
@Test(arguments: KeyboardTranslationFailure.allCases)
func keyboardTranslationStateShowsResultOfHandledRequest(failure: KeyboardTranslationFailure) {
    // 時間切れの後でも、扱い終えていれば結果を出す
    let now = requestedAt.addingTimeInterval(keyboardTranslationRequestTimeout + 1)

    #expect(keyboardTranslationState(captureStatus: capturingStatus(received: 5, handled: 5, failure: nil), hasFullAccess: true, pendingRequest: sentRequest, now: now) == .ready)
    #expect(
        keyboardTranslationState(captureStatus: capturingStatus(received: 5, handled: 5, failure: failure), hasFullAccess: true, pendingRequest: sentRequest, now: now)
            == .noReadingSaved(failure)
    )
    #expect(keyboardTranslationState(captureStatus: capturingStatus(received: 6, handled: 6, failure: failure), hasFullAccess: true, pendingRequest: sentRequest, now: now) == .ready)
}

/// 今の取り込みを始める前に頼んだ頼み (前の取り込みの頼みで、本体アプリはもう扱わない) は、頼んでいないものとして「返信を書く」を押せる状態にし、
/// 始めた時刻ちょうどか後に頼んだ頼みは、扱い終えるまで「翻訳中」にすること。
/// キーボードが取り込みの止まったことを見ないまま次の取り込みが始まっても、前の頼みを待ち続けないため
@Test func keyboardTranslationStateIgnoresRequestFromBeforeCaptureStarted() {
    for (captureStartedAt, expectedState) in [
        (requestedAt.addingTimeInterval(0.001), KeyboardTranslationState.ready),
        (requestedAt, .translating),
        (requestedAt.addingTimeInterval(-0.001), .translating),
    ] {
        #expect(
            keyboardTranslationState(
                captureStatus: KeyboardCaptureStatus(
                    captureStartedAt: captureStartedAt, receivedTranslationRequestNumber: nil, handledTranslationRequestNumber: nil, handledTranslationRequestFailure: nil
                ),
                hasFullAccess: true,
                pendingRequest: sentRequest,
                now: requestedAt.addingTimeInterval(1)
            ) == expectedState
        )
    }
    // 時間切れの後も、前の取り込みの頼みについて「届いていない」「応えない」を出さない。送れなかった頼みでも「送れなかった」を出さない
    for isSent in [true, false] {
        #expect(
            keyboardTranslationState(
                captureStatus: KeyboardCaptureStatus(
                    captureStartedAt: requestedAt.addingTimeInterval(1),
                    receivedTranslationRequestNumber: nil,
                    handledTranslationRequestNumber: nil,
                    handledTranslationRequestFailure: nil
                ),
                hasFullAccess: true,
                pendingRequest: (number: UInt64(5), requestedAt: requestedAt, isSent: isSent),
                now: requestedAt.addingTimeInterval(keyboardTranslationRequestTimeout + 1)
            ) == .ready
        )
    }
}

/// キーボードが文を出して知らせる状態のすべて (フルアクセスが要る・頼めなかった・届いていない・応えがない・作れなかった (理由ごと))
private let keyboardTranslationFailureStates: [KeyboardTranslationState] =
    [.fullAccessRequired, .notSent, .notReceived, .noResponse] + KeyboardTranslationFailure.allCases.map { .noReadingSaved($0) }

/// フルアクセスが要る・頼めなかった・届いていない・応えがない・作れなかった (理由ごと) のどの状態でも、キーボードに出す文 (String Catalog のキーになる英語の文) が 2 行で、
/// 1 行目 (起きたこと) も 2 行目 (次にすること) も空でなく、状態ごとに違う文であること。
/// 知らせることが無い状態 (取り込み中でない・押せる・作っている間) では文を出さないこと
@Test func keyboardTranslationStatusTextTellsReasonAndNextActionForEachFailureState() throws {
    var keys: Set<String> = []
    for translationState in keyboardTranslationFailureStates {
        let key = try #require(keyboardTranslationStatusText(translationState: translationState)).key
        #expect(key.split(separator: "\n", omittingEmptySubsequences: false).count == 2, "\(translationState): \(key)")
        #expect(
            key.split(separator: "\n", omittingEmptySubsequences: false).allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
            "\(translationState): \(key)"
        )
        keys.insert(key)
    }
    #expect(keys.count == keyboardTranslationFailureStates.count)

    for translationState in [KeyboardTranslationState.notCapturing, .ready, .translating] {
        #expect(keyboardTranslationStatusText(translationState: translationState) == nil)
    }
}

/// キーボードに出す失敗の文のすべてに、キーボード拡張の String Catalog の日本語訳があり、日本語訳も 2 行 (起きたことと、次にすること) であること。
/// 訳が無い文は、日本語の端末で英語のまま出る
@Test func keyboardTranslationStatusTextHasJapaneseTranslationForEachFailureState() throws {
    let japaneseBundle = try #require(
        Bundle.main.builtInPlugInsURL
            .flatMap { Bundle(url: $0.appendingPathComponent("PoppoKeyboard.appex")) }
            .flatMap { $0.url(forResource: "ja", withExtension: "lproj") }
            .flatMap { Bundle(url: $0) }
    )
    for translationState in keyboardTranslationFailureStates {
        let key = try #require(keyboardTranslationStatusText(translationState: translationState)).key
        let japaneseFormat = japaneseBundle.localizedString(forKey: key, value: nil, table: nil)
        #expect(japaneseFormat != key, "\(translationState): 日本語訳が無い (\(key))")
        #expect(japaneseFormat.split(separator: "\n", omittingEmptySubsequences: false).count == 2, "\(translationState): \(japaneseFormat)")
    }
}

/// 頼みの番号から戻した時刻が、頼んだ時刻とミリ秒の単位で同じであること (診断の記録に、キーボードが頼んだ時刻として残す)
@Test func translationRequestDateRestoresRequestedTimeInMilliseconds() {
    let date = Date(timeIntervalSince1970: 1_796_624_008.402)
    #expect(abs(translationRequestDate(requestNumber: translationRequestNumber(date: date)).timeIntervalSince(date)) < 0.001)
    #expect(translationRequestDate(requestNumber: 1235) == Date(timeIntervalSince1970: 1.235))
}

/// 頼みの番号は、頼んだ時刻の 1970 年からのミリ秒 (四捨五入) で、後に頼んだものほど大きいこと。1970 年より前の時刻は 0 にすること
@Test func translationRequestNumberIsMillisecondsSince1970() {
    #expect(translationRequestNumber(date: Date(timeIntervalSince1970: 1.2345)) == 1235)
    #expect(translationRequestNumber(date: Date(timeIntervalSince1970: 1.2344)) == 1234)
    #expect(translationRequestNumber(date: Date(timeIntervalSince1970: 1.002)) > translationRequestNumber(date: Date(timeIntervalSince1970: 1.001)))
    #expect(translationRequestNumber(date: Date(timeIntervalSince1970: -1)) == 0)
}

/// 保存した取り込みの状態をそのまま読めること。ファイルが無い時と、壊れている時は nil を返すこと
@Test func keyboardCaptureStatusSavesAndLoads() throws {
    let fileURL = temporaryFileURL()
    #expect(loadKeyboardCaptureStatus(fileURL: fileURL) == nil)

    let captureStatus = capturingStatus(received: 1_796_624_008_403, handled: 1_796_624_008_402, failure: .untranslatableLanguage)
    try save(keyboardCaptureStatus: captureStatus, fileURL: fileURL)
    #expect(loadKeyboardCaptureStatus(fileURL: fileURL) == captureStatus)

    try Data("not a status".utf8).write(to: fileURL)
    #expect(loadKeyboardCaptureStatus(fileURL: fileURL) == nil)
}

/// 受け取りを 2 回始めても、キーボードの 1 回の頼み (postTranslationRequest) で onRequest が 1 回だけ呼ばれ、頼んだ時刻の番号と、選ばれているチャットの値と、
/// 選ばれている画面の値が渡ること。
/// アプリの .task が走り直した時に二重に登録すると、1 回押しただけで画面を 2 回読み、2 回目が押した後の画面で読み取り結果を入れ替えるため。
/// 状態の値を置くための token が無い時と、どれかの状態の値を置けない時 (取り消した token) は、頼みが false を返し、本体アプリに知らせないこと
/// (知らせると、前の頼みで選ばれていたチャットか画面で作るか、前の頼みの番号を読むため)。
/// キーボードが頼みの結果として見たものの知らせも、2 回始めても 1 回だけ届き、状態の値に載せた頼みの番号と見たものが渡ること。
/// 状態の値を置くための token が無い時と、状態の値を置けない時 (取り消した token) は、知らせないこと (本体アプリが前に置けた古い値を今回の値として読まないため)。
/// Darwin notification は simulator の全体で共有されるため、翻訳の頼みと、見たものの知らせを送るテストはこの 1 つだけにする (2 つあると、互いの知らせを受け取る)
@MainActor @Test func translationRequestReceiverHandlesOneRequestOnceAfterStartingTwice() async throws {
    let receiver = TranslationRequestReceiver()
    var receivedRequestNumbers: [UInt64] = []
    var receivedChatSelectionStates: [UInt64] = []
    var receivedScreenSelectionStates: [UInt64] = []
    var receivedOutcomeStates: [UInt64] = []
    // 2 回: 2 回目の start が受け取りの登録を足さないことを確かめるため
    for _ in 0..<2 {
        receiver.start(
            onRequest: {
                receivedRequestNumbers.append($0)
                receivedChatSelectionStates.append($1)
                receivedScreenSelectionStates.append($2)
            },
            onOutcome: { receivedOutcomeStates.append(keyboardTranslationOutcomeState(requestNumber: $0, outcome: $1)) }
        )
    }
    let selectedChatNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: keyboardSelectedChatDarwinNotificationName))
    defer { notify_cancel(selectedChatNotifyToken) }
    let selectedScreensNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: keyboardSelectedScreensDarwinNotificationName))
    defer { notify_cancel(selectedScreensNotifyToken) }
    let translationRequestNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: translationRequestDarwinNotificationName))
    defer { notify_cancel(translationRequestNotifyToken) }
    // 取り消した token では、状態の値を置けない (notify_set_state が NOTIFY_STATUS_OK のほかを返す)
    let cancelledNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: keyboardSelectedChatDarwinNotificationName))
    notify_cancel(cancelledNotifyToken)
    let failedRequestedAt = Date(timeIntervalSince1970: 1000)
    let selectedChatID = UUID()
    // 一番新しい画面の番号が 9 で、新しい方から 1 枚目と 3 枚目が選ばれている時の値。選ばれているチャットの値と取り違えていないことも分かる値にする
    let screenSelectionState: UInt64 = (9 << 32) | 0b101

    // 3 つの token のうち 1 つだけが無い・取り消されている組を、token ごとに確かめる
    let failingTokens: [(selectedChat: Int32?, selectedScreens: Int32?, translationRequest: Int32?)] = [
        (nil, selectedScreensNotifyToken, translationRequestNotifyToken),
        (selectedChatNotifyToken, nil, translationRequestNotifyToken),
        (selectedChatNotifyToken, selectedScreensNotifyToken, nil),
        (cancelledNotifyToken, selectedScreensNotifyToken, translationRequestNotifyToken),
        (selectedChatNotifyToken, cancelledNotifyToken, translationRequestNotifyToken),
        (selectedChatNotifyToken, selectedScreensNotifyToken, cancelledNotifyToken),
    ]
    for tokens in failingTokens {
        #expect(
            !postTranslationRequest(
                requestedAt: failedRequestedAt,
                selectedChatID: selectedChatID,
                screenSelectionState: screenSelectionState,
                selectedChatNotifyToken: tokens.selectedChat,
                selectedScreensNotifyToken: tokens.selectedScreens,
                translationRequestNotifyToken: tokens.translationRequest
            )
        )
    }
    // 0.5 秒: 知らせていれば main queue に届く時間 (下の、届いた後に 2 回目を待つ時間と同じ)
    try await Task.sleep(for: .milliseconds(500))
    #expect(receivedRequestNumbers.isEmpty)

    let requestedAt = Date(timeIntervalSince1970: 2000)
    #expect(
        postTranslationRequest(
            requestedAt: requestedAt,
            selectedChatID: selectedChatID,
            screenSelectionState: screenSelectionState,
            selectedChatNotifyToken: selectedChatNotifyToken,
            selectedScreensNotifyToken: selectedScreensNotifyToken,
            translationRequestNotifyToken: translationRequestNotifyToken
        )
    )
    // 2 秒: main queue に届く通知を待つ上限。届いた後も 0.5 秒待ち、2 回目が届かないことを確かめる
    for _ in 0..<20 where receivedRequestNumbers.isEmpty {
        try await Task.sleep(for: .milliseconds(100))
    }
    try await Task.sleep(for: .milliseconds(500))
    #expect(receivedRequestNumbers == [translationRequestNumber(date: requestedAt)])
    #expect(receivedChatSelectionStates == [chatSelectionState(chatID: selectedChatID)])
    #expect(receivedScreenSelectionStates == [screenSelectionState])

    // 選ばれているチャットを置けない頼みは、番号を先に「頼んでいない」の値にしたまま終わる (前の頼みの番号を、書きかけの値と組にして残さない)
    #expect(
        !postTranslationRequest(
            requestedAt: Date(timeIntervalSince1970: 3000),
            selectedChatID: UUID(),
            screenSelectionState: screenSelectionState,
            selectedChatNotifyToken: cancelledNotifyToken,
            selectedScreensNotifyToken: selectedScreensNotifyToken,
            translationRequestNotifyToken: translationRequestNotifyToken
        )
    )
    var requestNumberState: UInt64 = 1
    #expect(notify_get_state(translationRequestNotifyToken, &requestNumberState) == UInt32(NOTIFY_STATUS_OK))
    #expect(requestNumberState == translationRequestNumberNotRequested)

    let outcomeNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: keyboardTranslationOutcomeDarwinNotificationName))
    defer { notify_cancel(outcomeNotifyToken) }
    let outcomeState = keyboardTranslationOutcomeState(requestNumber: translationRequestNumber(date: requestedAt), outcome: .readingRead)
    #expect(!postKeyboardTranslationOutcome(outcomeState: outcomeState, notifyToken: nil))
    #expect(!postKeyboardTranslationOutcome(outcomeState: outcomeState, notifyToken: cancelledNotifyToken))
    // 0.5 秒: 知らせていれば main queue に届く時間 (上の、頼みを知らせていないことを確かめる時間と同じ)
    try await Task.sleep(for: .milliseconds(500))
    #expect(receivedOutcomeStates.isEmpty)

    #expect(postKeyboardTranslationOutcome(outcomeState: outcomeState, notifyToken: outcomeNotifyToken))
    // 2 秒: main queue に届く通知を待つ上限。届いた後も 0.5 秒待ち、2 回目が届かないことを確かめる (上の頼みの待ち方と同じ)
    for _ in 0..<20 where receivedOutcomeStates.isEmpty {
        try await Task.sleep(for: .milliseconds(100))
    }
    try await Task.sleep(for: .milliseconds(500))
    #expect(receivedOutcomeStates == [outcomeState])
}

/// 頼みの値の組の読み方: 番号・選ばれているチャット・選ばれている画面を読んで返すこと。選ばれているチャットと画面を読めない時は、
/// 選ばれていない・並んでいないものとして返すこと。番号を読めない時と、番号が「頼んでいない」の値の時は、頼みを扱わないこと
@Test func readTranslationRequestStatesReturnsStatesOfOneRequest() {
    #expect(
        readTranslationRequestStates(readRequestNumber: { 5 }, readChatSelectionState: { 7 }, readScreenSelectionState: { 9 })
            .map { [$0.requestNumber, $0.chatSelectionState, $0.screenSelectionState] } == [5, 7, 9]
    )
    #expect(
        readTranslationRequestStates(readRequestNumber: { 5 }, readChatSelectionState: { nil }, readScreenSelectionState: { nil })
            .map { [$0.requestNumber, $0.chatSelectionState, $0.screenSelectionState] }
            == [5, chatSelectionState(chatID: nil), keyboardScreenSelectionState(screens: [], selectedNumbers: [])]
    )
    #expect(readTranslationRequestStates(readRequestNumber: { nil }, readChatSelectionState: { 7 }, readScreenSelectionState: { 9 }) == nil)
    #expect(
        readTranslationRequestStates(
            readRequestNumber: { translationRequestNumberNotRequested },
            readChatSelectionState: { 7 },
            readScreenSelectionState: { 9 }
        ) == nil
    )
}

/// 頼みの値の組を読んでいる間に、キーボードが次の頼みの値を書いた時 (選ばれているチャットと画面を読んだ後に、番号が変わっている) は、頼みを扱わないこと
/// (前の頼みの番号と、次の頼みで選んだチャット・画面を組にして扱わないため)。変わった後の番号が、書いている途中の値でも、次の頼みの番号でも同じ
@Test(arguments: [translationRequestNumberNotRequested, 6])
func readTranslationRequestStatesIgnoresStatesWrittenDuringRead(requestNumberAfterSelectionsAreRead: UInt64) {
    var requestNumber: UInt64 = 5
    #expect(
        readTranslationRequestStates(
            readRequestNumber: { requestNumber },
            readChatSelectionState: { 7 },
            readScreenSelectionState: {
                // 選ばれている画面を読んだ直後に、キーボードが番号を書き換える
                requestNumber = requestNumberAfterSelectionsAreRead
                return 9
            }
        ) == nil
    )
}

/// 頼みの番号と、キーボードが見たものを状態の値に載せて戻すと、同じ番号と見たものが戻ること (見たものの種類ごと)。
/// 見たものが載っていない値 (キーボードが状態の値を置く前の 0・頼みの番号だけの値・どの見たものにも当たらない番号) からは、何も戻らないこと
/// (本体アプリが、キーボードが知らせていないものを診断の記録に残さないため)
@Test func keyboardTranslationOutcomeStateRestoresRequestNumberAndOutcome() {
    let requestNumber = translationRequestNumber(date: requestedAt)

    for outcome in KeyboardTranslationOutcome.allCases {
        let restored = keyboardTranslationOutcome(state: keyboardTranslationOutcomeState(requestNumber: requestNumber, outcome: outcome))
        #expect(restored?.requestNumber == requestNumber)
        #expect(restored?.outcome == outcome)
    }
    #expect(keyboardTranslationOutcome(state: 0)?.outcome == nil)
    #expect(keyboardTranslationOutcome(state: requestNumber)?.outcome == nil)
    // 7: どの見たものの番号 (stateCode) にも当たらない番号
    #expect(keyboardTranslationOutcome(state: (7 << keyboardTranslationOutcomeRequestNumberBitCount) | requestNumber)?.outcome == nil)
}

/// キーボードが、最後に頼んだ頼みの結果として見たものの決まり方: 送れなかった・届いていない・応えが無い・作れなかった理由を読んだ は、キーボードに出している状態のとおり。
/// 本体アプリが作って扱い終えた頼みは、読み取り結果のファイルを読めたかで分かれること (読めない時は、保存まで進んだのにキーボードに出ない)。
/// 結果をまだ見ていない間 (取り込み中でない・フルアクセスが要る・作っている間・頼んでいない・最後に扱い終えたのが別の頼み) は、知らせるものが無いこと。
/// 今の取り込みを始める前に頼んだ頼みは、扱い終えた番号が同じでも、知らせるものが無いこと (始めた時刻ちょうどに頼んだ頼みは知らせる)
@Test func keyboardTranslationOutcomeTellsWhatKeyboardSawForLastRequest() {
    let pendingRequest = (number: UInt64(5), requestedAt: Date(timeIntervalSinceReferenceDate: 1000))
    /// 取り込みを startedAt (基準の時刻からの秒) に始め、handledRequestNumber の頼みを扱い終えた、本体アプリの状態
    func captureStatus(startedAt: TimeInterval, handledRequestNumber: UInt64?) -> KeyboardCaptureStatus {
        KeyboardCaptureStatus(
            captureStartedAt: Date(timeIntervalSinceReferenceDate: startedAt),
            receivedTranslationRequestNumber: handledRequestNumber,
            handledTranslationRequestNumber: handledRequestNumber,
            handledTranslationRequestFailure: nil
        )
    }
    for translationState in [KeyboardTranslationState.notCapturing, .fullAccessRequired, .translating] {
        #expect(
            keyboardTranslationOutcome(
                translationState: translationState,
                pendingRequest: pendingRequest,
                captureStatus: captureStatus(startedAt: 990, handledRequestNumber: 5),
                hasLatestReading: true
            ) == nil
        )
    }
    for (translationState, outcome) in [
        (.notSent, .notSent),
        (.notReceived, .notReceived),
        (.noResponse, .noResponse),
        (.noReadingSaved(.noMessages), .failureRead),
    ] as [(KeyboardTranslationState, KeyboardTranslationOutcome)] {
        #expect(
            keyboardTranslationOutcome(
                translationState: translationState,
                pendingRequest: pendingRequest,
                captureStatus: captureStatus(startedAt: 990, handledRequestNumber: nil),
                hasLatestReading: false
            ) == outcome
        )
    }

    for (startedAt, handledRequestNumber, hasLatestReading, outcome) in [
        (990, 5, true, .readingRead),
        (990, 5, false, .readingNotRead),
        (1000, 5, false, .readingNotRead),
        (1001, 5, false, nil),
        (1001, 5, true, nil),
        (990, 4, true, nil),
        (990, nil, true, nil),
    ] as [(TimeInterval, UInt64?, Bool, KeyboardTranslationOutcome?)] {
        #expect(
            keyboardTranslationOutcome(
                translationState: .ready,
                pendingRequest: pendingRequest,
                captureStatus: captureStatus(startedAt: startedAt, handledRequestNumber: handledRequestNumber),
                hasLatestReading: hasLatestReading
            ) == outcome,
            "\(startedAt) \(String(describing: handledRequestNumber)) \(hasLatestReading)"
        )
    }
    #expect(
        keyboardTranslationOutcome(
            translationState: .ready,
            pendingRequest: nil,
            captureStatus: captureStatus(startedAt: 990, handledRequestNumber: 5),
            hasLatestReading: true
        ) == nil
    )
    #expect(keyboardTranslationOutcome(translationState: .ready, pendingRequest: pendingRequest, captureStatus: nil, hasLatestReading: true) == nil)
}

#if DEBUG
/// 3 つの token がどれも無い時、診断の文は状態の値を置く手順に、登録を試し直した結果を付けた noToken を、番号を読む手順に noToken を出し、
/// 番号を置けていないため、知らせる手順は誰も受け取らない名前で試す
@Test func translationRequestFailureDiagnosisTextTellsNoTokenForEachMissingToken() {
    #expect(
        translationRequestFailureDiagnosisText(
            hasFullAccess: false,
            selectedChatID: nil,
            screenSelectionState: 0,
            selectedChatNotifyToken: nil,
            selectedScreensNotifyToken: nil,
            translationRequestNotifyToken: nil,
            postNotificationName: "com.bannzai.poppo.tests.failure-diagnosis-post"
        ) == "fullAccess=false setNumber=noToken(register=\(NOTIFY_STATUS_OK)) setChat=noToken(register=\(NOTIFY_STATUS_OK)) setScreens=noToken(register=\(NOTIFY_STATUS_OK)) getNumber=noToken post=probe:\(NOTIFY_STATUS_OK)"
    )
}

/// 3 つの token がどれも使える時、診断の文はどの手順も成功 (0) と伝え、番号の状態の値は頼みを表さない値に、チャットと画面の状態の値は渡した値になる
@Test func translationRequestFailureDiagnosisTextTellsStatusOfEachStepAndDoesNotLeaveRequestNumber() throws {
    // 頼みの名前の状態の値を書き換えないよう、このテストだけの名前で token を登録する。読む方の token は、置く方と別に登録して、置いた値が名前に残ったことを確かめる
    let numberNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-number"))
    defer { notify_cancel(numberNotifyToken) }
    let chatNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-chat"))
    defer { notify_cancel(chatNotifyToken) }
    let chatReadingNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-chat"))
    defer { notify_cancel(chatReadingNotifyToken) }
    let screensNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-screens"))
    defer { notify_cancel(screensNotifyToken) }
    let screensReadingNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-screens"))
    defer { notify_cancel(screensReadingNotifyToken) }
    // 送れなかった頼みの番号が残っている状態から始める
    setDarwinNotificationState(notifyToken: numberNotifyToken, state: 5)
    let selectedChatID = UUID()
    // 一番新しい画面の番号が 9 で、新しい方から 1 枚目と 3 枚目が選ばれている時の値。選ばれているチャットの値と取り違えていないことも分かる値にする
    let screenSelectionState: UInt64 = (9 << 32) | 0b101

    #expect(
        translationRequestFailureDiagnosisText(
            hasFullAccess: true,
            selectedChatID: selectedChatID,
            screenSelectionState: screenSelectionState,
            selectedChatNotifyToken: chatNotifyToken,
            selectedScreensNotifyToken: screensNotifyToken,
            translationRequestNotifyToken: numberNotifyToken,
            postNotificationName: "com.bannzai.poppo.tests.failure-diagnosis-post"
        ) == "fullAccess=true setNumber=\(NOTIFY_STATUS_OK) setChat=\(NOTIFY_STATUS_OK) setScreens=\(NOTIFY_STATUS_OK) getNumber=\(NOTIFY_STATUS_OK) post=\(NOTIFY_STATUS_OK)"
    )
    var numberState: UInt64 = 5
    notify_get_state(numberNotifyToken, &numberState)
    #expect(numberState == translationRequestNumberNotRequested)
    var chatState: UInt64 = 0
    notify_get_state(chatReadingNotifyToken, &chatState)
    #expect(chatState == chatSelectionState(chatID: selectedChatID))
    var screensState: UInt64 = 0
    notify_get_state(screensReadingNotifyToken, &screensState)
    #expect(screensState == screenSelectionState)
}

/// 番号の状態の値を置けない時 (取り消した token)、診断の文は番号の手順に成功でない status を出し、チャットと画面の状態の値を書き換えずに skipped と伝え、知らせる手順は誰も受け取らない名前で試す
@Test func translationRequestFailureDiagnosisTextSkipsSelectionWhenRequestNumberCannotBeCleared() throws {
    let chatNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-skipped-chat"))
    defer { notify_cancel(chatNotifyToken) }
    let screensNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-skipped-screens"))
    defer { notify_cancel(screensNotifyToken) }
    // 取り消した token では、状態の値を置けない (notify_set_state が NOTIFY_STATUS_OK のほかを返す)
    let cancelledNumberNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-skipped-number"))
    notify_cancel(cancelledNumberNotifyToken)
    let cancelledStatus = setDarwinNotificationState(notifyToken: cancelledNumberNotifyToken, state: 0)
    try #require(cancelledStatus != NOTIFY_STATUS_OK)
    // 前の頼みのチャットと画面の値が残っている状態から始める
    setDarwinNotificationState(notifyToken: chatNotifyToken, state: 11)
    setDarwinNotificationState(notifyToken: screensNotifyToken, state: 12)
    var readState: UInt64 = 0

    #expect(
        translationRequestFailureDiagnosisText(
            hasFullAccess: false,
            selectedChatID: UUID(),
            screenSelectionState: 3,
            selectedChatNotifyToken: chatNotifyToken,
            selectedScreensNotifyToken: screensNotifyToken,
            translationRequestNotifyToken: cancelledNumberNotifyToken,
            postNotificationName: "com.bannzai.poppo.tests.failure-diagnosis-post"
        ) == "fullAccess=false setNumber=\(cancelledStatus) setChat=skipped setScreens=skipped getNumber=\(notify_get_state(cancelledNumberNotifyToken, &readState)) post=probe:\(NOTIFY_STATUS_OK)"
    )
    var chatState: UInt64 = 0
    notify_get_state(chatNotifyToken, &chatState)
    #expect(chatState == 11)
    var screensState: UInt64 = 0
    notify_get_state(screensNotifyToken, &screensState)
    #expect(screensState == 12)
}

/// 番号を頼みを表さない値に置けて、画面の状態の値だけを置けない時 (取り消した token)、診断の文は画面の手順にだけ成功でない status を出す
@Test func translationRequestFailureDiagnosisTextTellsFailedStatusOnlyForStepThatFailed() throws {
    let numberNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-failed-step-number"))
    defer { notify_cancel(numberNotifyToken) }
    let chatNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-failed-step-chat"))
    defer { notify_cancel(chatNotifyToken) }
    // 取り消した token では、状態の値を置けない (notify_set_state が NOTIFY_STATUS_OK のほかを返す)
    let cancelledScreensNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-failed-step-screens"))
    notify_cancel(cancelledScreensNotifyToken)
    let cancelledStatus = setDarwinNotificationState(notifyToken: cancelledScreensNotifyToken, state: 0)
    try #require(cancelledStatus != NOTIFY_STATUS_OK)

    #expect(
        translationRequestFailureDiagnosisText(
            hasFullAccess: true,
            selectedChatID: nil,
            screenSelectionState: 3,
            selectedChatNotifyToken: chatNotifyToken,
            selectedScreensNotifyToken: cancelledScreensNotifyToken,
            translationRequestNotifyToken: numberNotifyToken,
            postNotificationName: "com.bannzai.poppo.tests.failure-diagnosis-post"
        ) == "fullAccess=true setNumber=\(NOTIFY_STATUS_OK) setChat=\(NOTIFY_STATUS_OK) setScreens=\(cancelledStatus) getNumber=\(NOTIFY_STATUS_OK) post=\(NOTIFY_STATUS_OK)"
    )
}

/// チャットの token が無い時 (postTranslationRequest が何も置かずに終わる時)、診断の文はチャットの手順を noToken (登録を試し直した結果つき)、番号と画面を置く手順を skipped にし、知らせる手順は誰も受け取らない名前で試し、
/// 本体アプリがまだ読んでいない前の頼みの番号を書き換えない
@Test func translationRequestFailureDiagnosisTextLeavesRequestNumberWhenChatTokenIsMissing() throws {
    let numberNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-missing-selection-number"))
    defer { notify_cancel(numberNotifyToken) }
    let screensNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-missing-selection-screens"))
    defer { notify_cancel(screensNotifyToken) }
    // 前の頼みの番号と画面の値が残っている状態から始める
    setDarwinNotificationState(notifyToken: numberNotifyToken, state: 5)
    setDarwinNotificationState(notifyToken: screensNotifyToken, state: 12)

    #expect(
        translationRequestFailureDiagnosisText(
            hasFullAccess: false,
            selectedChatID: UUID(),
            screenSelectionState: 3,
            selectedChatNotifyToken: nil,
            selectedScreensNotifyToken: screensNotifyToken,
            translationRequestNotifyToken: numberNotifyToken,
            postNotificationName: "com.bannzai.poppo.tests.failure-diagnosis-post"
        ) == "fullAccess=false setNumber=skipped setChat=noToken(register=\(NOTIFY_STATUS_OK)) setScreens=skipped getNumber=\(NOTIFY_STATUS_OK) post=probe:\(NOTIFY_STATUS_OK)"
    )
    var numberState: UInt64 = 0
    notify_get_state(numberNotifyToken, &numberState)
    #expect(numberState == 5)
    var screensState: UInt64 = 0
    notify_get_state(screensNotifyToken, &screensState)
    #expect(screensState == 12)
}

/// 画面の token が無い時 (postTranslationRequest が何も置かずに終わる時)、診断の文は画面の手順を noToken (登録を試し直した結果つき)、番号とチャットを置く手順を skipped にし、知らせる手順は誰も受け取らない名前で試し、
/// 本体アプリがまだ読んでいない前の頼みの番号を書き換えない
@Test func translationRequestFailureDiagnosisTextLeavesRequestNumberWhenScreensTokenIsMissing() throws {
    let numberNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-missing-screens-number"))
    defer { notify_cancel(numberNotifyToken) }
    let chatNotifyToken = try #require(registerDarwinNotificationStateToken(notificationName: "com.bannzai.poppo.tests.failure-diagnosis-missing-screens-chat"))
    defer { notify_cancel(chatNotifyToken) }
    // 前の頼みの番号とチャットの値が残っている状態から始める
    setDarwinNotificationState(notifyToken: numberNotifyToken, state: 5)
    setDarwinNotificationState(notifyToken: chatNotifyToken, state: 11)

    #expect(
        translationRequestFailureDiagnosisText(
            hasFullAccess: false,
            selectedChatID: UUID(),
            screenSelectionState: 3,
            selectedChatNotifyToken: chatNotifyToken,
            selectedScreensNotifyToken: nil,
            translationRequestNotifyToken: numberNotifyToken,
            postNotificationName: "com.bannzai.poppo.tests.failure-diagnosis-post"
        ) == "fullAccess=false setNumber=skipped setChat=skipped setScreens=noToken(register=\(NOTIFY_STATUS_OK)) getNumber=\(NOTIFY_STATUS_OK) post=probe:\(NOTIFY_STATUS_OK)"
    )
    var numberState: UInt64 = 0
    notify_get_state(numberNotifyToken, &numberState)
    #expect(numberState == 5)
    var chatState: UInt64 = 0
    notify_get_state(chatNotifyToken, &chatState)
    #expect(chatState == 11)
}
#endif

/// 「返信を書く」は、作っている間の頼んだ画面と、フルアクセスを許可されていない間・取り込みが止まっている間だけ押せないこと。
/// 作っている間も、ほかの画面は押せること (作れなかった後・届かなかった後は、頼んだ画面ももう一度押せる)
@Test func canRequestKeyboardReplyExceptOnRequestedScreenWhileTranslatingOrWithoutFullAccess() {
    #expect(!canRequestKeyboardReply(translationState: .translating, isRequestedScreen: true))
    #expect(canRequestKeyboardReply(translationState: .translating, isRequestedScreen: false))
    #expect(!canRequestKeyboardReply(translationState: .fullAccessRequired, isRequestedScreen: true))
    #expect(!canRequestKeyboardReply(translationState: .fullAccessRequired, isRequestedScreen: false))
    #expect(!canRequestKeyboardReply(translationState: .notCapturing, isRequestedScreen: true))
    #expect(!canRequestKeyboardReply(translationState: .notCapturing, isRequestedScreen: false))
    for isRequestedScreen in [true, false] {
        #expect(canRequestKeyboardReply(translationState: .ready, isRequestedScreen: isRequestedScreen))
        #expect(canRequestKeyboardReply(translationState: .notSent, isRequestedScreen: isRequestedScreen))
        #expect(canRequestKeyboardReply(translationState: .notReceived, isRequestedScreen: isRequestedScreen))
        #expect(canRequestKeyboardReply(translationState: .noResponse, isRequestedScreen: isRequestedScreen))
        #expect(canRequestKeyboardReply(translationState: .noReadingSaved(.noMessages), isRequestedScreen: isRequestedScreen))
    }
}

/// 残した画面についての頼みは、取り込みが止まっている間とフルアクセスを許可されていない間だけ出せないこと (作っている間・作れなかった後は出せる)
@Test func canRequestKeyboardScreenWorkOnlyWhileCapturingWithFullAccess() {
    #expect(!canRequestKeyboardScreenWork(translationState: .notCapturing))
    #expect(!canRequestKeyboardScreenWork(translationState: .fullAccessRequired))
    #expect(canRequestKeyboardScreenWork(translationState: .ready))
    #expect(canRequestKeyboardScreenWork(translationState: .translating))
    #expect(canRequestKeyboardScreenWork(translationState: .notReceived))
    #expect(canRequestKeyboardScreenWork(translationState: .noReadingSaved(.noMessages)))
}

/// 返信案の表示は、開いていて取り込み中の時だけ重ねて出すこと (開いたまま取り込みが止まった時は出さず、取り込みを始める案内を隠さない)
@Test func showsKeyboardRepliesOnlyWhileOpenedAndCapturing() {
    #expect(showsKeyboardReplies(isOpened: true, translationState: .ready))
    #expect(showsKeyboardReplies(isOpened: true, translationState: .translating))
    #expect(showsKeyboardReplies(isOpened: true, translationState: .noResponse))
    #expect(!showsKeyboardReplies(isOpened: true, translationState: .notCapturing))
    #expect(!showsKeyboardReplies(isOpened: false, translationState: .ready))
}

/// 押した画面に出す読み取り結果は、いちばん新しい読み取り結果が、押した頼みで出来たもの (読んだ時刻が同じ) の時だけであること。
/// まだ出来ていない時・作れなかった時 (時刻が nil)・後から別の読み取り結果に入れ替わった時・読み取り結果が無い時は nil
@Test func keyboardReplyResultReadingIsLatestReadingOnlyWhenMadeByRequest() {
    let capturedAt = Date(timeIntervalSinceReferenceDate: 1000)
    let latestReading = LatestReading(capturedAt: capturedAt, messages: [], replySuggestions: [])
    #expect(keyboardReplyResultReading(latestReading: latestReading, resultCapturedAt: capturedAt)?.capturedAt == capturedAt)
    #expect(keyboardReplyResultReading(latestReading: latestReading, resultCapturedAt: nil) == nil)
    #expect(keyboardReplyResultReading(latestReading: latestReading, resultCapturedAt: capturedAt.addingTimeInterval(-5)) == nil)
    #expect(keyboardReplyResultReading(latestReading: nil, resultCapturedAt: capturedAt) == nil)
    #expect(keyboardReplyResultReading(latestReading: nil, resultCapturedAt: nil) == nil)
}

/// 押した記録は、扱い終えた時 (.ready) に、最後に扱い終えた頼みが自分の頼みで、押した後に読まれた読み取り結果があれば、その読んだ時刻を覚えること。
/// 扱い終えた時に、別の頼みが後から扱われていた時は、押していない記録になること。自分の頼みが扱い終えたのに、その読み取り結果をまだ読めていない時
/// (押す前の読み取り結果しか無い・読み取り結果が無い) は、変わらないこと (次の読み直しで覚える)。
/// 作っている間・作れなかった時は変わらず、覚えた後は読み取り結果が入れ替わっても変わらないこと。取り込み中でない時は、押していない記録になること
@Test func keyboardReplyRequestAfterUpdateRemembersOwnResultOrForgetsRequest() {
    let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)
    let reading = { (offset: TimeInterval) in LatestReading(capturedAt: requestedAt.addingTimeInterval(offset), messages: [], replySuggestions: []) }
    let updated = { (resultCapturedAt: Date?, translationState: KeyboardTranslationState, isLastHandledRequestOwn: Bool, latestReading: LatestReading?) in
        keyboardReplyRequestAfterUpdate(
            replyRequest: (2, requestedAt, resultCapturedAt), translationState: translationState, isLastHandledRequestOwn: isLastHandledRequestOwn,
            latestReading: latestReading)
    }
    #expect(updated(nil, .ready, true, reading(3)) == (2, requestedAt, requestedAt.addingTimeInterval(3)))
    #expect(updated(nil, .ready, true, reading(0)) == (2, requestedAt, requestedAt))
    #expect(updated(nil, .ready, false, reading(3)) == (nil, nil, nil))
    #expect(updated(nil, .ready, true, reading(-5)) == (2, requestedAt, nil))
    #expect(updated(nil, .ready, true, nil) == (2, requestedAt, nil))
    #expect(updated(nil, .ready, false, nil) == (nil, nil, nil))
    #expect(updated(nil, .translating, true, reading(3)) == (2, requestedAt, nil))
    #expect(updated(nil, .noResponse, false, reading(3)) == (2, requestedAt, nil))
    #expect(updated(nil, .noReadingSaved(.noMessages), true, reading(-5)) == (2, requestedAt, nil))
    #expect(updated(requestedAt.addingTimeInterval(3), .ready, false, reading(9)) == (2, requestedAt, requestedAt.addingTimeInterval(3)))
    #expect(updated(requestedAt.addingTimeInterval(3), .translating, false, nil) == (2, requestedAt, requestedAt.addingTimeInterval(3)))
    #expect(updated(nil, .notCapturing, true, reading(3)) == (nil, nil, nil))
    #expect(updated(requestedAt.addingTimeInterval(3), .notCapturing, true, reading(3)) == (nil, nil, nil))
    #expect(
        keyboardReplyRequestAfterUpdate(replyRequest: (nil, nil, nil), translationState: .ready, isLastHandledRequestOwn: true, latestReading: reading(3))
            == (nil, nil, nil))
}

/// 結果まで送る画面は、頼みの結果が新しく出た時 (頼みの状態が、作っている状態のほかの状態に変わった・状態が変わらないまま、頼みで出来た
/// 読み取り結果を覚えた) に、見ている画面に結果を出していれば、その画面であること。
/// ほかの画面を見ている時と、結果が新しく出ていない時 (状態も読んだ時刻も変わらない・作っている状態への変わり方 など) は、送らないこと
@Test func keyboardScreenNumberRevealingReplyResultIsShownScreenWhenResultAppears() {
    let capturedAt = Date(timeIntervalSinceReferenceDate: 100)
    let revealing = {
        (
            oldTranslationState: KeyboardTranslationState, translationState: KeyboardTranslationState, oldResultCapturedAt: Date?,
            resultCapturedAt: Date?, showsReplyResultOnShownScreen: Bool
        ) in
        keyboardScreenNumberRevealingReplyResult(
            oldTranslationState: oldTranslationState, translationState: translationState, oldResultCapturedAt: oldResultCapturedAt,
            resultCapturedAt: resultCapturedAt, isNewlyRequested: false, shownScreenNumber: 3, showsReplyResultOnShownScreen: showsReplyResultOnShownScreen)
    }
    #expect(revealing(.translating, .ready, nil, capturedAt, true) == 3)
    #expect(revealing(.translating, .ready, nil, nil, true) == 3)
    #expect(revealing(.translating, .noReadingSaved(.noMessages), nil, nil, true) == 3)
    #expect(revealing(.translating, .noResponse, nil, nil, true) == 3)
    #expect(revealing(.ready, .notSent, nil, nil, true) == 3)
    #expect(revealing(.noResponse, .ready, nil, capturedAt, true) == 3)
    #expect(revealing(.ready, .ready, nil, capturedAt, true) == 3)
    #expect(revealing(.translating, .ready, nil, capturedAt, false) == nil)
    #expect(revealing(.ready, .notSent, nil, nil, false) == nil)
    #expect(revealing(.noResponse, .ready, nil, capturedAt, false) == nil)
    #expect(revealing(.ready, .ready, nil, nil, true) == nil)
    #expect(revealing(.ready, .ready, capturedAt, capturedAt, true) == nil)
    #expect(revealing(.ready, .ready, capturedAt, nil, true) == nil)
    #expect(revealing(.notSent, .notSent, nil, nil, true) == nil)
    #expect(revealing(.noResponse, .ready, nil, nil, true) == 3)
    #expect(revealing(.noResponse, .noReadingSaved(.noMessages), nil, nil, true) == 3)
    #expect(revealing(.ready, .noReadingSaved(.noMessages), nil, nil, true) == 3)
    #expect(revealing(.noResponse, .noReadingSaved(.noMessages), nil, nil, false) == nil)
    #expect(revealing(.noResponse, .noResponse, nil, nil, true) == nil)
    #expect(revealing(.ready, .translating, nil, nil, true) == nil)
    #expect(revealing(.translating, .translating, nil, nil, true) == nil)
}

/// 「返信を書く」を新しく押して、その頼みを送れなかった時は、前の頼みも送れておらず頼みの状態が変わらなくても、見ている画面に送ること。
/// 新しく押していない時 (画面を横に送っただけの時など)・新しく押して頼みを送れた時 (作っている状態になる)・ほかの画面を見ている時は、送らないこと
@Test func keyboardScreenNumberRevealingReplyResultIsShownScreenWhenNewRequestIsNotSentAgain() {
    let revealing = {
        (
            oldTranslationState: KeyboardTranslationState, translationState: KeyboardTranslationState, isNewlyRequested: Bool,
            showsReplyResultOnShownScreen: Bool
        ) in
        keyboardScreenNumberRevealingReplyResult(
            oldTranslationState: oldTranslationState, translationState: translationState, oldResultCapturedAt: nil, resultCapturedAt: nil,
            isNewlyRequested: isNewlyRequested, shownScreenNumber: 3, showsReplyResultOnShownScreen: showsReplyResultOnShownScreen)
    }
    #expect(revealing(.notSent, .notSent, true, true) == 3)
    #expect(revealing(.notSent, .notSent, false, true) == nil)
    #expect(revealing(.notSent, .notSent, true, false) == nil)
    #expect(revealing(.notSent, .translating, true, true) == nil)
    #expect(revealing(.translating, .translating, true, true) == nil)
}

/// 最後に送った画面にだけ送った回数の合計を渡し、ほかの画面と、まだ 1 度も送っていない時は 0 を渡すこと
@Test func keyboardReplyResultRevealCountIsTotalOnlyForLastRevealedScreen() {
    #expect(keyboardReplyResultRevealCount(replyResultReveal: (3, 2), screenNumber: 3) == 2)
    #expect(keyboardReplyResultRevealCount(replyResultReveal: (3, 2), screenNumber: 4) == 0)
    #expect(keyboardReplyResultRevealCount(replyResultReveal: (nil, 0), screenNumber: 3) == 0)
}
