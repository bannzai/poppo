import Foundation
import Testing

@testable import Poppo

// キーボードの「翻訳」の頼みと、本体アプリが置く取り込みの状態の扱い (Shared/TranslationRequest.swift) を確かめる

/// 取り込み中で、番号 handled の頼みを扱い終えた状態 (saved は読み取り結果を保存したか)
private func capturingStatus(handled: UInt64?, saved: Bool) -> KeyboardCaptureStatus {
    KeyboardCaptureStatus(isCapturing: true, handledTranslationRequestNumber: handled, savedLatestReadingForHandledRequest: saved)
}

/// 頼んだ時刻として使う時刻
private let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)

/// 状態のファイルが無い時と、本体アプリが取り込み中でない時は、頼んでいても頼んでいなくても「取り込み中でない」になること
@Test func keyboardTranslationStateIsNotCapturingWithoutCapture() {
    for captureStatus in [nil, KeyboardCaptureStatus(isCapturing: false, handledTranslationRequestNumber: 5, savedLatestReadingForHandledRequest: true)] {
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

/// 取り込み中でない状態になった時だけ、キーボードが覚えている頼みを忘れ、ほかの状態では覚えたままにすること
@Test func keptTranslationRequestForgetsRequestOnlyWhenNotCapturing() {
    let pendingRequest = (number: UInt64(5), requestedAt: requestedAt)
    #expect(keptTranslationRequest(pendingRequest: pendingRequest, translationState: .notCapturing) == nil)
    for translationState in [KeyboardTranslationState.ready, .translating, .noReadingSaved, .noResponse] {
        #expect(keptTranslationRequest(pendingRequest: pendingRequest, translationState: translationState)?.number == 5)
    }
}

/// 頼んだ後に取り込みが止まり (本体アプリはその頼みを扱わない)、次に取り込みを始めた時に、
/// 前の頼みを待ち続けて「翻訳中」にならず「翻訳」を押せる状態になること
@Test func keyboardTranslationStateIsReadyAfterCaptureRestartsFollowingPendingRequest() {
    #expect(
        keyboardTranslationState(
            captureStatus: capturingStatus(handled: nil, saved: false),
            pendingRequest: keptTranslationRequest(
                pendingRequest: (number: UInt64(5), requestedAt: requestedAt),
                translationState: keyboardTranslationState(
                    captureStatus: KeyboardCaptureStatus(isCapturing: false, handledTranslationRequestNumber: 5, savedLatestReadingForHandledRequest: false),
                    pendingRequest: (number: UInt64(5), requestedAt: requestedAt),
                    now: requestedAt
                )
            ),
            now: requestedAt.addingTimeInterval(1)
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
