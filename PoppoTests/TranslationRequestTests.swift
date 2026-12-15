import Foundation
import Testing
import notify

@testable import Poppo

// キーボードの「翻訳」の頼みと、本体アプリが置く取り込みの状態の扱い (Shared/TranslationRequest.swift) を確かめる

/// 頼んだ時刻として使う時刻
private let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)

/// 頼んだ時刻 (requestedAt) より前に始めた取り込みの最中で、番号 handled の頼みを扱い終えた状態 (saved は読み取り結果を保存したか)
private func capturingStatus(handled: UInt64?, saved: Bool) -> KeyboardCaptureStatus {
    KeyboardCaptureStatus(captureStartedAt: requestedAt.addingTimeInterval(-10), handledTranslationRequestNumber: handled, savedLatestReadingForHandledRequest: saved)
}

/// 状態のファイルが無い時と、本体アプリが取り込み中でない時は、頼んでいても頼んでいなくても「取り込み中でない」になること
@Test func keyboardTranslationStateIsNotCapturingWithoutCapture() {
    for captureStatus in [nil, KeyboardCaptureStatus(captureStartedAt: nil, handledTranslationRequestNumber: 5, savedLatestReadingForHandledRequest: true)] {
        #expect(keyboardTranslationState(captureStatus: captureStatus, pendingRequest: nil, now: requestedAt) == .notCapturing)
        #expect(keyboardTranslationState(captureStatus: captureStatus, pendingRequest: (number: 5, requestedAt: requestedAt), now: requestedAt) == .notCapturing)
    }
}

/// 取り込み中で頼んでいない時は、本体アプリが前の頼みで読み取り結果を作れなかった状態を置いていても「翻訳」を押せること
/// (キーボードを開き直した時に、前の結果を出さない)
@Test func keyboardTranslationStateIsReadyWithoutPendingRequest() {
    #expect(keyboardTranslationState(captureStatus: capturingStatus(handled: nil, saved: false), pendingRequest: nil, now: requestedAt) == .ready)
    #expect(keyboardTranslationState(captureStatus: capturingStatus(handled: 5, saved: false), pendingRequest: nil, now: requestedAt) == .ready)
}

/// 頼みを本体アプリがまだ扱い終えていない間 (扱い終えた番号が無い・頼みの番号より小さい) は、
/// 頼んでから 60 秒の直前までは「翻訳中」、60 秒ちょうどからは「応えない」になること
@Test func keyboardTranslationStateWaitsForUnhandledRequestUntilTimeout() {
    let pendingRequest = (number: UInt64(5), requestedAt: requestedAt)
    for captureStatus in [capturingStatus(handled: nil, saved: false), capturingStatus(handled: 4, saved: true)] {
        #expect(keyboardTranslationState(captureStatus: captureStatus, pendingRequest: pendingRequest, now: requestedAt) == .translating)
        #expect(
            keyboardTranslationState(captureStatus: captureStatus, pendingRequest: pendingRequest, now: requestedAt.addingTimeInterval(keyboardTranslationRequestTimeout - 0.001))
                == .translating
        )
        #expect(
            keyboardTranslationState(captureStatus: captureStatus, pendingRequest: pendingRequest, now: requestedAt.addingTimeInterval(keyboardTranslationRequestTimeout))
                == .noResponse
        )
    }
}

/// 頼みを扱い終えた時は、読み取り結果を保存していれば「翻訳」を押せる状態に戻り、保存していなければ「作れなかった」になること。
/// 扱い終えた番号が頼みの番号より大きい (後の頼みを扱い終えた) 時は、作れたかが分からないため「翻訳」を押せる状態にすること
@Test func keyboardTranslationStateShowsResultOfHandledRequest() {
    let pendingRequest = (number: UInt64(5), requestedAt: requestedAt)
    // 時間切れの後でも、扱い終えていれば結果を出す
    let now = requestedAt.addingTimeInterval(keyboardTranslationRequestTimeout + 1)

    #expect(keyboardTranslationState(captureStatus: capturingStatus(handled: 5, saved: true), pendingRequest: pendingRequest, now: now) == .ready)
    #expect(keyboardTranslationState(captureStatus: capturingStatus(handled: 5, saved: false), pendingRequest: pendingRequest, now: now) == .noReadingSaved)
    #expect(keyboardTranslationState(captureStatus: capturingStatus(handled: 6, saved: false), pendingRequest: pendingRequest, now: now) == .ready)
}

/// 今の取り込みを始める前に頼んだ頼み (前の取り込みの頼みで、本体アプリはもう扱わない) は、頼んでいないものとして「翻訳」を押せる状態にし、
/// 始めた時刻ちょうどか後に頼んだ頼みは、扱い終えるまで「翻訳中」にすること。
/// キーボードが取り込みの止まったことを見ないまま次の取り込みが始まっても、前の頼みを待ち続けないため
@Test func keyboardTranslationStateIgnoresRequestFromBeforeCaptureStarted() {
    let pendingRequest = (number: UInt64(5), requestedAt: requestedAt)
    for (captureStartedAt, expectedState) in [
        (requestedAt.addingTimeInterval(0.001), KeyboardTranslationState.ready),
        (requestedAt, .translating),
        (requestedAt.addingTimeInterval(-0.001), .translating),
    ] {
        #expect(
            keyboardTranslationState(
                captureStatus: KeyboardCaptureStatus(captureStartedAt: captureStartedAt, handledTranslationRequestNumber: nil, savedLatestReadingForHandledRequest: false),
                pendingRequest: pendingRequest,
                now: requestedAt.addingTimeInterval(1)
            ) == expectedState
        )
    }
    // 時間切れの後も、前の取り込みの頼みについて「応えない」を出さない
    #expect(
        keyboardTranslationState(
            captureStatus: KeyboardCaptureStatus(captureStartedAt: requestedAt.addingTimeInterval(1), handledTranslationRequestNumber: nil, savedLatestReadingForHandledRequest: false),
            pendingRequest: pendingRequest,
            now: requestedAt.addingTimeInterval(keyboardTranslationRequestTimeout + 1)
        ) == .ready
    )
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

    let captureStatus = capturingStatus(handled: 1_796_624_008_402, saved: true)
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
/// Darwin notification は simulator の全体で共有されるため、翻訳の頼みを知らせるテストはこの 1 つだけにする (2 つあると、互いの頼みを受け取る)
@MainActor @Test func translationRequestReceiverHandlesOneRequestOnceAfterStartingTwice() async throws {
    let receiver = TranslationRequestReceiver()
    var receivedRequestNumbers: [UInt64] = []
    var receivedChatSelectionStates: [UInt64] = []
    var receivedScreenSelectionStates: [UInt64] = []
    receiver.start {
        receivedRequestNumbers.append($0)
        receivedChatSelectionStates.append($1)
        receivedScreenSelectionStates.append($2)
    }
    receiver.start {
        receivedRequestNumbers.append($0)
        receivedChatSelectionStates.append($1)
        receivedScreenSelectionStates.append($2)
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

/// 「翻訳」を押せるのは、作っている間でなく、読む画面がある時だけであること: 作っている間は、画面が選ばれていても押せない。
/// 画面が並んでいて 1 枚も選ばれていない間は押せない。画面が 1 枚も並んでいない時は押せる (最後に受け取った映像を読む)
@Test func canRequestKeyboardTranslationNeedsSelectedScreenAndNoPendingRequest() {
    let screens = [KeyboardScreen(number: 1, capturedAt: Date(timeIntervalSinceReferenceDate: 1))]

    #expect(canRequestKeyboardTranslation(translationState: .ready, screens: screens, selectedScreenNumbers: [1]))
    #expect(canRequestKeyboardTranslation(translationState: .ready, screens: [], selectedScreenNumbers: []))
    #expect(!canRequestKeyboardTranslation(translationState: .ready, screens: screens, selectedScreenNumbers: []))
    #expect(!canRequestKeyboardTranslation(translationState: .translating, screens: screens, selectedScreenNumbers: [1]))
    #expect(!canRequestKeyboardTranslation(translationState: .translating, screens: [], selectedScreenNumbers: []))
    // 作れなかった・応えが無かった後は、頼み直せる
    #expect(canRequestKeyboardTranslation(translationState: .noReadingSaved, screens: screens, selectedScreenNumbers: [1]))
    #expect(canRequestKeyboardTranslation(translationState: .noResponse, screens: screens, selectedScreenNumbers: [1]))
}

/// 画面の並びを出すのは、画面が 1 枚以上あり、取り込み中の時だけであること (取り込み中でない時は、前の取り込みの一覧が残っていても出さない)
@Test func showsKeyboardScreenListOnlyWhileCapturingWithScreens() {
    let screens = [KeyboardScreen(number: 1, capturedAt: Date(timeIntervalSinceReferenceDate: 1))]

    #expect(showsKeyboardScreenList(translationState: .ready, screens: screens))
    #expect(showsKeyboardScreenList(translationState: .translating, screens: screens))
    #expect(showsKeyboardScreenList(translationState: .noReadingSaved, screens: screens))
    #expect(!showsKeyboardScreenList(translationState: .notCapturing, screens: screens))
    #expect(!showsKeyboardScreenList(translationState: .ready, screens: []))
}
