import SwiftUI
import Testing
import UIKit
import os

@testable import Poppo

// キーボードの画面 (KeyboardView) で「返信を書く」を押し、頼みの結果とボタンが見える所まで自動で送られることを確かめる

/// view とその中の view から、向きの合う UIScrollView をすべて返す。isVertical が true の時は中身が上下に、false の時は左右に収まらないもの
private func scrollViews(view: UIView, isVertical: Bool) -> [UIScrollView] {
    let descendantScrollViews = view.subviews.flatMap { scrollViews(view: $0, isVertical: isVertical) }
    guard let scrollView = view as? UIScrollView,
        isVertical ? scrollView.contentSize.height > scrollView.bounds.height : scrollView.contentSize.width > scrollView.bounds.width
    else {
        return descendantScrollViews
    }
    return [scrollView] + descendantScrollViews
}

/// 画面の上での範囲が screenFrame の要素が、keyboardView の左右の真ん中にあるか (今見えている 1 枚の画面のものか) を返す
private func isInShownPage(screenFrame: CGRect, keyboardView: UIView) -> Bool {
    // 1: 横に送り終えた位置の端数の誤差
    abs(screenFrame.midX - UIAccessibility.convertToScreenCoordinates(keyboardView.bounds, in: keyboardView).midX) < 1
}

/// keyboardView で今見えている 1 枚の画面の、上下に送る UIScrollView を返す。無い時は nil
private func shownPageScrollView(keyboardView: UIView) -> UIScrollView? {
    scrollViews(view: keyboardView, isVertical: true).first {
        isInShownPage(screenFrame: UIAccessibility.convertToScreenCoordinates($0.bounds, in: $0), keyboardView: keyboardView)
    }
}

/// scrollView が下の端まで送られているかを返す
private func isScrolledToBottom(scrollView: UIScrollView) -> Bool {
    // 1: 送り終えた位置の端数の誤差
    scrollView.contentOffset.y >= scrollView.contentSize.height - scrollView.bounds.height - 1
}

/// element とその中の読み上げの要素から、読み上げの文 (accessibilityLabel。無い要素は nil) を isMatching に渡して true のものをすべて返す
private func accessibilityElements(element: NSObject, isMatching: (String?) -> Bool) -> [NSObject] {
    // ?? []: 中に要素の無いものは、自分だけを調べる
    (isMatching(element.accessibilityLabel) ? [element] : [])
        + ((element.accessibilityElements ?? []).compactMap { $0 as? NSObject } + ((element as? UIView)?.subviews ?? []))
        .flatMap { accessibilityElements(element: $0, isMatching: isMatching) }
}

/// element とその中の読み上げの要素から、読み上げの文 (accessibilityLabel) が label のものをすべて返す
private func accessibilityElements(element: NSObject, label: String) -> [NSObject] {
    accessibilityElements(element: element) { $0 == label }
}

/// UI の自動操作の設定を入れている最中のテストの数と、最初のテストが入れる前の設定の値。
/// テストは並行して動くため、1 つのテストが終わった時に設定を戻すと、まだ動いているほかのテストの読み上げの要素が消えて、ボタンを押せなくなる
/// (2026-12-31 に、この設定を使うテストを 4 つ同時に流して、1 つが時間の上限まで待ち続けることを確かめた)。数が 0 に戻った時にだけ、元の値に戻す
private let accessibilityAutomationUsers = OSAllocatedUnfairLock(initialState: (count: 0, wasEnabled: Int32(0)))

/// UI の自動操作の設定を入れて operation を呼び、この設定を使っているテストがほかに無くなった時に、元の値に戻す。設定を入れないと SwiftUI の読み上げの要素が作られず、
/// ボタンを押せない (iOS 27 の simulator で、設定を入れる前は 0 個で、入れた後に作られることを確かめた)。
/// 公開の API が無いため、テストの中だけで libAccessibility の関数を名前で呼ぶ
private func withAccessibilityAutomation(operation: () async throws -> Void) async throws {
    let library = try #require(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW))
    let setAutomationEnabled = unsafeBitCast(
        try #require(dlsym(library, "_AXSSetAutomationEnabled")), to: (@convention(c) (Int32) -> Void).self)
    let isAutomationEnabled = unsafeBitCast(try #require(dlsym(library, "_AXSAutomationEnabled")), to: (@convention(c) () -> Int32).self)
    accessibilityAutomationUsers.withLock { users in
        if users.count == 0 {
            users.wasEnabled = isAutomationEnabled()
            setAutomationEnabled(1)
        }
        users.count += 1
    }
    defer {
        accessibilityAutomationUsers.withLock { users in
            users.count -= 1
            if users.count == 0 {
                setAutomationEnabled(users.wasEnabled)
            }
        }
    }
    try await operation()
}

/// condition が true になるまで待つ。ならないままの時は、呼び出し側のテストの制限時間で落ちる
private func wait(condition: () -> Bool) async throws {
    while !condition() {
        // 20 ミリ秒: 画面の更新に main thread を空ける間隔
        try await Task.sleep(for: .milliseconds(20))
    }
}

/// keyboardView で今見えている画面の「返信を書く」を返す。まだ読み上げの要素が作られていない時は nil
private func shownWriteReplyButton(keyboardView: UIView) -> NSObject? {
    // 端末の言語の訳で出るため、画面と同じ Bundle の訳で探す
    accessibilityElements(element: keyboardView, label: String(localized: "Write a reply", bundle: .main)).first {
        isInShownPage(screenFrame: $0.accessibilityFrame, keyboardView: keyboardView)
    }
}

/// keyboardView で今見えている画面の、読み上げの文が (画面と同じ Bundle の訳で) key で終わるボタンを返す。無い時は nil。
/// 終わりで比べるのは、待っている印のあるボタンの読み上げの文が、印の文 (「進行中」など) を前に付けた文になるため
/// (2026-12-31 に iOS 27.0 の simulator で、作っている間のボタンの文が「進行中、Writing replies」になることを確かめた)
private func shownButton(keyboardView: UIView, key: String.LocalizationValue) -> NSObject? {
    // ?? false: 読み上げの文の無い要素は当たらない
    accessibilityElements(element: keyboardView) { $0?.hasSuffix(String(localized: key, bundle: .main)) ?? false }.first {
        isInShownPage(screenFrame: $0.accessibilityFrame, keyboardView: keyboardView)
    }
}

/// keyboardView で今見えている画面の「返信を書く」が出るのを待って押す
private func pressWriteReply(keyboardView: UIView) async throws {
    try await wait { shownWriteReplyButton(keyboardView: keyboardView) != nil }
    #expect(try #require(shownWriteReplyButton(keyboardView: keyboardView)).accessibilityActivate())
}

/// 取り込み中で、残した画面が 2 枚ある (番号 1 と 2) キーボードの画面を出して operation を呼ぶ。onRequestTranslation は「返信を書く」で、頼んだ時刻を渡して呼ぶ処理
/// (本体アプリへ頼みを送れたかを返す)。operation には、画面と、キーボードが読む読み取り結果・取り込みの状態のファイルの場所を渡す (テストが、本体アプリの代わりに書く)。高さの選択は、テストごとの UserDefaults に置く (ほかのテストと共有しない)
private func withTwoScreenKeyboardView(
    onRequestTranslation: @escaping (_ requestedAt: Date) -> Bool,
    operation: (UIView, _ latestReadingFileURL: URL, _ keyboardCaptureStatusFileURL: URL) async throws -> Void
) async throws {
    try await withKeyboardView(
        screenNumbers: [1, 2],
        hasScreenFiles: false,
        keyboardCaptureStatus: KeyboardCaptureStatus(
            captureStartedAt: Date(),
            // 本体アプリが、どの頼みも受け取ったことにする (遠い先の時刻の頼みの番号は、テストが送るどの頼みの番号よりも大きい): 受け取っていない頼みは
            // 5 秒で「届いていない」に替わって、作っている状態が終わる。受け取った頼みは、60 秒まで作っている状態が続き、その間のボタンを確かめられる。
            // 送れなかった頼みは、受け取ったかを見ない
            receivedTranslationRequestNumber: translationRequestNumber(date: .distantFuture),
            handledTranslationRequestNumber: nil,
            handledTranslationRequestFailure: nil
        ),
        onInsertText: { _ in },
        onRequestTranslation: onRequestTranslation,
        onRequestScreenTranslationOverlay: { _ in false },
        operation: operation
    )
}

/// 残した画面が screenNumbers の画面のキーボードの画面を出して operation を呼ぶ。hasScreenFiles が true の時は、画面ごとに、大きく出す画像と訳す範囲のファイルを置く。
/// keyboardCaptureStatus は本体アプリが置く取り込みの状態 (nil は置かない = 取り込み中でない)、onInsertText は返信案をタップした時に、その文を渡して呼ぶ処理、onRequestTranslation は「返信を書く」で、頼んだ時刻を渡して呼ぶ処理
/// (本体アプリへ頼みを送れたかを返す)、onRequestScreenTranslationOverlay は、訳文を重ねた画像を本体アプリに頼む処理 (頼みを知らせられたかを返す)。
/// operation には、画面と、キーボードが読む読み取り結果・取り込みの状態のファイルの場所を渡す (テストが、本体アプリの代わりに書く)。高さの選択は、テストごとの UserDefaults に置く (ほかのテストと共有しない)
private func withKeyboardView(
    screenNumbers: [UInt32],
    hasScreenFiles: Bool,
    keyboardCaptureStatus: KeyboardCaptureStatus?,
    onInsertText: @escaping (String) -> Void,
    onRequestTranslation: @escaping (_ requestedAt: Date) -> Bool,
    onRequestScreenTranslationOverlay: @escaping (UInt32) -> Bool,
    operation: (UIView, _ latestReadingFileURL: URL, _ keyboardCaptureStatusFileURL: URL) async throws -> Void
) async throws {
    let directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directoryURL) }
    try JSONEncoder().encode(screenNumbers.map { KeyboardScreen(number: $0, capturedAt: Date()) }).write(to: keyboardScreensListFileURL(directoryURL: directoryURL))
    if hasScreenFiles {
        for screenNumber in screenNumbers {
            // 40×80: 縦長の画面の形の、小さい画像 (中身は見ない)
            try #require(UIGraphicsImageRenderer(size: CGSize(width: 40, height: 80)).image { _ in }.jpegData(compressionQuality: 1))
                .write(to: keyboardScreenLargeImageFileURL(directoryURL: directoryURL, number: screenNumber))
            // 0.1〜0.3: 2 本の線が、送らなくても板の中に見える位置 (画像は板より縦に長い)
            try JSONEncoder().encode(KeyboardScreenCropRange(topEdge: 0.1, bottomEdge: 0.3, visibleBottomEdge: 1))
                .write(to: keyboardScreenCropRangeFileURL(directoryURL: directoryURL, number: screenNumber))
        }
    }
    let keyboardCaptureStatusFileURL = directoryURL.appendingPathComponent("keyboard-capture-status.json")
    let latestReadingFileURL = directoryURL.appendingPathComponent("latest-reading.json")
    if let keyboardCaptureStatus {
        try save(keyboardCaptureStatus: keyboardCaptureStatus, fileURL: keyboardCaptureStatusFileURL)
    }
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardView(
                systemState: KeyboardSystemState(),
                replyGuidanceEditing: KeyboardReplyGuidanceEditing(),
                onSwitchKeyboard: {},
                onDismissKeyboard: {},
                latestReadingFileURL: latestReadingFileURL,
                keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL,
                keyboardChatsFileURL: nil,
                keyboardScreensDirectoryURL: directoryURL,
                keyboardReplyGuidanceRequestsDirectoryURL: nil,
                hasFullAccess: { true },
                onInsertText: onInsertText,
                onRequestTranslation: { requestedAt, _, _ in onRequestTranslation(requestedAt) },
                onRequestScreenTranslationOverlay: onRequestScreenTranslationOverlay,
                onRequestScreenCropRange: { _, _, _ in false },
                onTranslationOutcome: { _ in },
                onSaveReplyGuidance: { _, _ in false }
            )
            .defaultAppStorage(try #require(UserDefaults(suiteName: "poppo-tests-\(UUID().uuidString)"))),
            // 393: iPhone 16 の画面の幅 (pt)。画像がこの幅いっぱいに出て、中身がキーボードの高さに収まらず、下へ送る余地ができる
            size: CGSize(width: 393, height: keyboardPanelHeight),
            operation: { try await operation($0, latestReadingFileURL, keyboardCaptureStatusFileURL) }
        )
    }
}

/// keyboardView の横に送る UIScrollView を、指で送ったように 2 枚目の画面へ送り、見えている画面が firstPageScrollView のものから替わり、
/// 上の段の「何枚目か」も 2 枚目になるのを待つ (位置が替わった直後は、画面が見ている画面の番号をまだ更新していないことがあり、その間に「返信を書く」を押しても送られない。iOS 27.0 の simulator で確かめた)
private func scrollToSecondPage(keyboardView: UIView, firstPageScrollView: UIScrollView) async throws {
    let pagerScrollView = try #require(scrollViews(view: keyboardView, isVertical: false).first)
    // 指で送ったことを delegate に知らせる: 位置を変えるだけでは、SwiftUI の scrollPosition が見ている画面の番号を更新しない (iOS 27 の simulator で確かめた)
    pagerScrollView.delegate?.scrollViewWillBeginDragging?(pagerScrollView)
    pagerScrollView.setContentOffset(CGPoint(x: pagerScrollView.bounds.width, y: 0), animated: false)
    pagerScrollView.delegate?.scrollViewDidEndDragging?(pagerScrollView, willDecelerate: false)
    // ?? false: 真ん中に画面が無い間 (横に送っている途中) は、まだ替わっていないとして待つ
    try await wait {
        (shownPageScrollView(keyboardView: keyboardView).map { $0 !== firstPageScrollView } ?? false)
            && !accessibilityElements(element: keyboardView, label: "2 / 2").isEmpty
    }
}

/// 画面 A で「返信を書く」を押して頼みを送れなかった後、画面 B に移ってもう一度押して同じく送れなかった時に、画面 B が下の端まで自動で送られること。
/// 画面 B に移っただけでは送られないこと
@Test(.timeLimit(.minutes(1))) func keyboardScreenIsScrolledToReplyResultWhenRequestIsNotSentAgainOnAnotherScreen() async throws {
    var requestCount = 0
    try await withTwoScreenKeyboardView(
        onRequestTranslation: { _ in
            requestCount += 1
            return false
        },
        operation: { view, _, _ in
            try await wait { shownPageScrollView(keyboardView: view) != nil }
            let firstPageScrollView = try #require(shownPageScrollView(keyboardView: view))
            #expect(!isScrolledToBottom(scrollView: firstPageScrollView))
            try await pressWriteReply(keyboardView: view)
            try await wait { isScrolledToBottom(scrollView: firstPageScrollView) }

            try await scrollToSecondPage(keyboardView: view, firstPageScrollView: firstPageScrollView)
            let secondPageScrollView = try #require(shownPageScrollView(keyboardView: view))
            // 1.5 秒: キーボードが 1 秒ごとに表示を更新するのを 1 回以上挟んでも、送られないことを見る
            try await Task.sleep(for: .milliseconds(1500))
            #expect(!isScrolledToBottom(scrollView: secondPageScrollView))
            try await pressWriteReply(keyboardView: view)
            try await wait { isScrolledToBottom(scrollView: secondPageScrollView) }
            #expect(requestCount == 2)
        })
}

/// 画面 A で「返信を書く」を押して作っている間 (頼みを送れて、本体アプリがまだ扱い終えていない)、画面 A のボタンは押せず、
/// 画面 B のボタンは押せて、押すと 2 つ目の頼みが送られること。その後、本体アプリが 1 つ目の頼みを扱い終えても、どの画面にも結果が出ず、
/// 2 つ目の頼みを扱い終えると、画面 B にだけ結果が出て、見ている画面 A は送られないこと (本体アプリの代わりに、テストが読み取り結果と取り込みの状態を書く)。
/// 画面 B のボタンは、横へ送らずに、読み上げの要素から直接押す: このテストの送り方 (位置を書き換えて delegate に知らせる) では、待っている印が動いている間、
/// 横の位置が 1 枚目に戻った (2026-12-31 に iOS 27.0 の simulator で確かめた。指で送った時にも戻るかは、simulator では作っている状態を保てず、確かめていない)
@Test(.timeLimit(.minutes(1))) func keyboardWriteReplyCanBePressedOnAnotherScreenWhileWriting() async throws {
    var requestedAts: [Date] = []
    try await withTwoScreenKeyboardView(
        onRequestTranslation: {
            requestedAts.append($0)
            return true
        },
        operation: { view, latestReadingFileURL, keyboardCaptureStatusFileURL in
            try await wait { shownPageScrollView(keyboardView: view) != nil }
            try await pressWriteReply(keyboardView: view)
            // 作っている間は、文が「返信を作っています」に替わり、押せない印 (notEnabled) が付く
            try await wait { shownButton(keyboardView: view, key: "Writing replies")?.accessibilityTraits.contains(.notEnabled) == true }
            #expect(requestedAts.count == 1)

            // 見えていない方の画面 (画面 B) の「返信を書く」
            let otherPageButton = try #require(
                accessibilityElements(element: view, label: String(localized: "Write a reply", bundle: .main)).first {
                    !isInShownPage(screenFrame: $0.accessibilityFrame, keyboardView: view)
                })
            #expect(!otherPageButton.accessibilityTraits.contains(.notEnabled))
            #expect(otherPageButton.accessibilityActivate())
            try await wait { requestedAts.count == 2 }

            // 本体アプリが 1 つ目の頼みを扱い終える: 2 つ目の頼みを待っている間で、どの画面にも結果を出さない
            try saveHandledReply(
                replyText: "First reply", requestedAt: requestedAts[0], latestReadingFileURL: latestReadingFileURL,
                keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL)
            // 1.5 秒: キーボードが 1 秒ごとに表示を更新するのを 1 回以上挟んでも、出ないことを見る
            try await Task.sleep(for: .milliseconds(1500))
            #expect(replyElements(keyboardView: view, replyText: "First reply").isEmpty)

            // 本体アプリが 2 つ目の頼みを扱い終える: 画面 B (見えていない方) にだけ結果が出る
            try saveHandledReply(
                replyText: "Second reply", requestedAt: requestedAts[1], latestReadingFileURL: latestReadingFileURL,
                keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL)
            try await wait { !replyElements(keyboardView: view, replyText: "Second reply").isEmpty }
            #expect(
                replyElements(keyboardView: view, replyText: "Second reply").allSatisfy {
                    !isInShownPage(screenFrame: $0.accessibilityFrame, keyboardView: view)
                })
            #expect(replyElements(keyboardView: view, replyText: "First reply").isEmpty)
            // 1.5 秒: キーボードが 1 秒ごとに表示を更新するのを 1 回以上挟んでも、見ている画面 A が、画面 B の結果のために送られないことを見る
            try await Task.sleep(for: .milliseconds(1500))
            #expect(!isScrolledToBottom(scrollView: try #require(shownPageScrollView(keyboardView: view))))
        })
}

/// 本体アプリが、時刻 requestedAt に頼まれた頼みを扱い終えたことにする: 返信案 (replyText) が 1 つの読み取り結果と、その頼みを扱い終えた取り込みの状態を書く
private func saveHandledReply(replyText: String, requestedAt: Date, latestReadingFileURL: URL, keyboardCaptureStatusFileURL: URL) throws {
    try saveLatestReading(replyTexts: [replyText], fileURL: latestReadingFileURL)
    try saveHandledCaptureStatus(requestedAt: requestedAt, failure: nil, fileURL: keyboardCaptureStatusFileURL)
}

/// 本体アプリが今読んだことにして、返信案の文が replyTexts の読み取り結果を fileURL に書く (空は、返信案を作れなかった読み取り結果)
private func saveLatestReading(replyTexts: [String], fileURL: URL) throws {
    try save(
        latestReading: LatestReading(
            capturedAt: Date(),
            messages: [TranslatedMessage(originalText: "Are you free today?", translatedText: "今日は空いていますか？")],
            replySuggestions: replyTexts.map { ReplySuggestion(text: $0, meaning: "返信の意味") }
        ),
        fileURL: fileURL
    )
}

/// 本体アプリが、時刻 requestedAt に頼まれた頼みを扱い終えた取り込みの状態を fileURL に書く。failure は読み取り結果を作れなかった理由 (作れた時は nil)
private func saveHandledCaptureStatus(requestedAt: Date, failure: KeyboardTranslationFailure?, fileURL: URL) throws {
    try save(
        keyboardCaptureStatus: KeyboardCaptureStatus(
            // 取り込みを始めた時刻は、どの頼みよりも前にする (頼みが、この取り込みのものとして扱われる)
            captureStartedAt: Date(timeIntervalSinceReferenceDate: 0),
            receivedTranslationRequestNumber: translationRequestNumber(date: .distantFuture),
            handledTranslationRequestNumber: translationRequestNumber(date: requestedAt),
            handledTranslationRequestFailure: failure
        ),
        fileURL: fileURL
    )
}

/// keyboardView の中の、読み上げの文に返信案の文 (replyText) を含む要素をすべて返す
private func replyElements(keyboardView: UIView, replyText: String) -> [NSObject] {
    // ?? false: 読み上げの文の無い要素は当たらない
    accessibilityElements(element: keyboardView) { $0?.contains(replyText) ?? false }
}

/// keyboardView で今見えている画面の「返信を書く」を押し、作っている間の表示 (「返信を作っています」) に替わるのを待つ
private func pressWriteReplyAndWaitForWriting(keyboardView: UIView) async throws {
    try await pressWriteReply(keyboardView: keyboardView)
    try await wait { shownButton(keyboardView: keyboardView, key: "Writing replies") != nil }
}

/// 要素 elements が、画面の上のいくつの場所にあるかを返す。読み上げの要素の木とビューの木の両方をたどるため、同じ場所の要素が 2 回見つかることがあり、
/// 要素の数では数えられない (iOS 27.0 の simulator で確かめた)
private func placeCount(elements: [NSObject]) -> Int {
    Set(elements.map { NSCoder.string(for: $0.accessibilityFrame) }).count
}

/// 端末で返信案を作れないことを知らせる文の要素を、keyboardView の中からすべて返す
private func noRepliesNotices(keyboardView: UIView) -> [NSObject] {
    accessibilityElements(element: keyboardView, label: String(localized: "Reply suggestions aren't available on this device right now", bundle: .main))
}

/// 画面に発言が無くて作れなかった理由の文の要素を、keyboardView の中からすべて返す
private func noMessagesNotices(keyboardView: UIView) -> [NSObject] {
    accessibilityElements(
        keyboardView: keyboardView,
        firstLineOfKey: "No chat text found on your screen\nShow the messages and tap '\(String(localized: "Write a reply", bundle: .main))' again")
}

/// 作っている間は、見ている画面が送られず、中身の高さも変わらない (結果の場所を取らない) こと。頼みを扱い終えると、返信案が「返信を書く」の上に出て、下の端まで自動で送られること
@Test(.timeLimit(.minutes(1))) func keyboardShowsReplyAboveButtonAndScrollsToItWhenRequestIsHandled() async throws {
    var requestedAts: [Date] = []
    try await withTwoScreenKeyboardView(
        onRequestTranslation: {
            requestedAts.append($0)
            return true
        },
        operation: { view, latestReadingFileURL, keyboardCaptureStatusFileURL in
            try await wait { shownPageScrollView(keyboardView: view) != nil }
            let pageScrollView = try #require(shownPageScrollView(keyboardView: view))
            let contentHeightBeforeRequest = pageScrollView.contentSize.height
            try await pressWriteReplyAndWaitForWriting(keyboardView: view)
            // 1.5 秒: キーボードが 1 秒ごとに表示を更新するのを 1 回以上挟んでも、送られないことを見る
            try await Task.sleep(for: .milliseconds(1500))
            #expect(!isScrolledToBottom(scrollView: pageScrollView))
            #expect(pageScrollView.contentSize.height == contentHeightBeforeRequest)

            try saveHandledReply(
                replyText: "Own reply", requestedAt: requestedAts[0], latestReadingFileURL: latestReadingFileURL,
                keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL)
            try await wait { !replyElements(keyboardView: view, replyText: "Own reply").isEmpty && isScrolledToBottom(scrollView: pageScrollView) }
            #expect(
                try #require(replyElements(keyboardView: view, replyText: "Own reply").first).accessibilityFrame.maxY
                    <= #require(shownWriteReplyButton(keyboardView: view)).accessibilityFrame.minY)
        })
}

/// 頼みを扱い終えたが返信案を作れなかった時も、その理由が出て、下の端まで自動で送られること (読み取り結果が届かないため、状態が変わったことだけで送る)
@Test(.timeLimit(.minutes(1))) func keyboardScrollsToFailureReasonWhenRequestIsHandledWithoutReading() async throws {
    var requestedAts: [Date] = []
    try await withTwoScreenKeyboardView(
        onRequestTranslation: {
            requestedAts.append($0)
            return true
        },
        operation: { view, _, keyboardCaptureStatusFileURL in
            try await pressWriteReplyAndWaitForWriting(keyboardView: view)
            let pageScrollView = try #require(shownPageScrollView(keyboardView: view))
            #expect(!isScrolledToBottom(scrollView: pageScrollView))

            try saveHandledCaptureStatus(requestedAt: requestedAts[0], failure: .noMessages, fileURL: keyboardCaptureStatusFileURL)
            try await wait { !noMessagesNotices(keyboardView: view).isEmpty && isScrolledToBottom(scrollView: pageScrollView) }
        })
}

/// 押した処理の中で本体アプリが頼みを扱い終えた時 (作っている状態を通らず、頼みの状態が変わらない) も、返信案が出て、下の端まで自動で送られること。
/// 読み取り結果の読んだ時刻は頼んでいる最中の時刻で、押した時刻を頼んだ後に記録すると、押す前の読み取り結果として扱われて出ない
@Test(.timeLimit(.minutes(1))) func keyboardShowsReplyHandledWhileRequestIsBeingSent() async throws {
    // 画面を出した後に決まる、読み取り結果と取り込みの状態のファイルの場所
    var fileURLs: (latestReading: URL, keyboardCaptureStatus: URL)?
    try await withTwoScreenKeyboardView(
        onRequestTranslation: { requestedAt in
            do {
                try saveHandledReply(
                    replyText: "Immediate reply", requestedAt: requestedAt, latestReadingFileURL: #require(fileURLs).latestReading,
                    keyboardCaptureStatusFileURL: #require(fileURLs).keyboardCaptureStatus)
            } catch {
                Issue.record(error)
            }
            return true
        },
        operation: { view, latestReadingFileURL, keyboardCaptureStatusFileURL in
            fileURLs = (latestReadingFileURL, keyboardCaptureStatusFileURL)
            try await wait { shownPageScrollView(keyboardView: view) != nil }
            let pageScrollView = try #require(shownPageScrollView(keyboardView: view))
            #expect(!isScrolledToBottom(scrollView: pageScrollView))
            try await pressWriteReply(keyboardView: view)
            try await wait { !replyElements(keyboardView: view, replyText: "Immediate reply").isEmpty && isScrolledToBottom(scrollView: pageScrollView) }
        })
}

/// 自分の頼みより後の頼み (撮ったスクリーンショットなど) が扱い終えられていた時は、その読み取り結果の返信案を、押した画面に出さないこと
@Test(.timeLimit(.minutes(1))) func keyboardDoesNotShowReplyOfLaterRequestOnRequestedScreen() async throws {
    var requestedAts: [Date] = []
    try await withTwoScreenKeyboardView(
        onRequestTranslation: {
            requestedAts.append($0)
            return true
        },
        operation: { view, latestReadingFileURL, keyboardCaptureStatusFileURL in
            try await pressWriteReplyAndWaitForWriting(keyboardView: view)
            try saveHandledReply(
                // 1 秒後: 自分の頼みと番号が違う、後の頼みにする
                replyText: "Other reply", requestedAt: requestedAts[0].addingTimeInterval(1), latestReadingFileURL: latestReadingFileURL,
                keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL)
            try await wait { shownWriteReplyButton(keyboardView: view) != nil }
            // 1.5 秒: キーボードが 1 秒ごとに表示を更新するのを 1 回以上挟んでも、出ないことを見る
            try await Task.sleep(for: .milliseconds(1500))
            #expect(replyElements(keyboardView: view, replyText: "Other reply").isEmpty)
        })
}

/// 同じ画面で続けて頼みを送れなかった時は、上へ送り直した後でも、押すたびに下の端まで自動で送られること。
/// 別の画面で押して最後の送り先が移った時は、前の画面は送られないこと
@Test(.timeLimit(.minutes(1))) func keyboardScreenIsScrolledOnEveryRevealButNotWhenRevealMovesToAnotherScreen() async throws {
    try await withTwoScreenKeyboardView(
        onRequestTranslation: { _ in false },
        operation: { view, _, _ in
            try await wait { shownPageScrollView(keyboardView: view) != nil }
            let firstPageScrollView = try #require(shownPageScrollView(keyboardView: view))
            try await pressWriteReply(keyboardView: view)
            try await wait { isScrolledToBottom(scrollView: firstPageScrollView) }

            try await scrollToTop(scrollView: firstPageScrollView)
            try await pressWriteReply(keyboardView: view)
            try await wait { isScrolledToBottom(scrollView: firstPageScrollView) }

            try await scrollToTop(scrollView: firstPageScrollView)
            try await scrollToSecondPage(keyboardView: view, firstPageScrollView: firstPageScrollView)
            let secondPageScrollView = try #require(shownPageScrollView(keyboardView: view))
            #expect(!isScrolledToBottom(scrollView: secondPageScrollView))
            try await pressWriteReply(keyboardView: view)
            try await wait { isScrolledToBottom(scrollView: secondPageScrollView) }
            // 1 枚目の画面が作り直されずに残っていること (残っていない時は、送られないことを確かめられない)
            #expect(firstPageScrollView.window != nil)
            #expect(!isScrolledToBottom(scrollView: firstPageScrollView))
        })
}

/// scrollView を、指で送ったように上の端へ送り、送った位置が画面の更新を挟んでも変わらないことを確かめる
private func scrollToTop(scrollView: UIScrollView) async throws {
    // 指で送ったことを delegate に知らせる: 位置を変えるだけでは、SwiftUI の scrollPosition が下の端を指したままになる
    scrollView.delegate?.scrollViewWillBeginDragging?(scrollView)
    scrollView.setContentOffset(.zero, animated: false)
    scrollView.delegate?.scrollViewDidEndDragging?(scrollView, willDecelerate: false)
    // 1.5 秒: キーボードが 1 秒ごとに表示を更新するのを 1 回以上挟んでも、下の端へ戻らないことを見る
    try await Task.sleep(for: .milliseconds(1500))
    try #require(!isScrolledToBottom(scrollView: scrollView))
}

/// 押した頼みを扱い終えても、その読み取り結果をまだ読めない間は、返信案も、作れないことを知らせる文も出さないこと。
/// 返信案が空の読み取り結果が届くと、作れないことを知らせる文を出すこと
@Test(.timeLimit(.minutes(1))) func keyboardShowsNoRepliesNoticeOnlyAfterReadingWithoutRepliesArrives() async throws {
    var requestedAts: [Date] = []
    try await withTwoScreenKeyboardView(
        onRequestTranslation: {
            requestedAts.append($0)
            return true
        },
        operation: { view, latestReadingFileURL, keyboardCaptureStatusFileURL in
            try await pressWriteReplyAndWaitForWriting(keyboardView: view)
            try saveHandledCaptureStatus(requestedAt: requestedAts[0], failure: nil, fileURL: keyboardCaptureStatusFileURL)
            try await wait { shownWriteReplyButton(keyboardView: view) != nil }
            #expect(noRepliesNotices(keyboardView: view).isEmpty)

            try saveLatestReading(replyTexts: [], fileURL: latestReadingFileURL)
            try await wait { !noRepliesNotices(keyboardView: view).isEmpty }
        })
}

/// 作れなかった理由が出ている時に、前に出来た読み取り結果を重ねて開くと、理由に加えて、返信案があれば返信案を出し、
/// 返信案が空でも、端末で作れないことを知らせる文は出さないこと (理由と 2 つ並べない)
@Test(.timeLimit(.minutes(1)), arguments: [["Earlier reply"], []])
func keyboardReplySheetShowsFailureReasonWithoutNoRepliesNotice(replyTexts: [String]) async throws {
    var requestedAts: [Date] = []
    try await withTwoScreenKeyboardView(
        onRequestTranslation: {
            requestedAts.append($0)
            return true
        },
        operation: { view, latestReadingFileURL, keyboardCaptureStatusFileURL in
            try saveLatestReading(replyTexts: replyTexts, fileURL: latestReadingFileURL)
            try await pressWriteReplyAndWaitForWriting(keyboardView: view)
            try saveHandledCaptureStatus(requestedAt: requestedAts[0], failure: .noMessages, fileURL: keyboardCaptureStatusFileURL)
            // 押した画面に出る理由
            try await wait { placeCount(elements: noMessagesNotices(keyboardView: view)) == 1 }
            #expect(replyElements(keyboardView: view, replyText: "Earlier reply").isEmpty)

            try await press(keyboardView: view, key: "Reply suggestions")
            // 押した画面と、重ねた表示の両方に出る理由
            try await wait { placeCount(elements: noMessagesNotices(keyboardView: view)) == 2 }
            #expect(replyElements(keyboardView: view, replyText: "Earlier reply").isEmpty == replyTexts.isEmpty)
            #expect(noRepliesNotices(keyboardView: view).isEmpty)
        })
}

/// 返信案をタップすると、その文を入力欄に入れること。重ねた表示の返信案をタップした時は重ねた表示を閉じ、押した画面の返信案をタップした時は閉じないこと
@Test(.timeLimit(.minutes(1))) func keyboardClosesReplySheetOnlyWhenReplyInSheetIsTapped() async throws {
    var requestedAts: [Date] = []
    var insertedTexts: [String] = []
    try await withKeyboardView(
        screenNumbers: [1],
        hasScreenFiles: false,
        keyboardCaptureStatus: KeyboardCaptureStatus(
            captureStartedAt: Date(), receivedTranslationRequestNumber: translationRequestNumber(date: .distantFuture), handledTranslationRequestNumber: nil, handledTranslationRequestFailure: nil),
        onInsertText: { insertedTexts.append($0) },
        onRequestTranslation: {
            requestedAts.append($0)
            return true
        },
        onRequestScreenTranslationOverlay: { _ in false },
        operation: { view, latestReadingFileURL, keyboardCaptureStatusFileURL in
            try await pressWriteReplyAndWaitForWriting(keyboardView: view)
            try saveHandledReply(
                replyText: "Own reply", requestedAt: requestedAts[0], latestReadingFileURL: latestReadingFileURL,
                keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL)
            try await wait { placeCount(elements: replyElements(keyboardView: view, replyText: "Own reply")) == 1 }
            let screenReplyElement = try #require(replyElements(keyboardView: view, replyText: "Own reply").first)

            try await press(keyboardView: view, key: "Reply suggestions")
            try await wait { placeCount(elements: replyElements(keyboardView: view, replyText: "Own reply")) == 2 }
            #expect(screenReplyElement.accessibilityActivate())
            try await wait { insertedTexts == ["Own reply"] }
            // 1.5 秒: キーボードが 1 秒ごとに表示を更新するのを 1 回以上挟んでも、閉じないことを見る
            try await Task.sleep(for: .milliseconds(1500))
            #expect(element(keyboardView: view, key: "Close") != nil)

            #expect(
                try #require(
                    replyElements(keyboardView: view, replyText: "Own reply").first { $0.accessibilityFrame != screenReplyElement.accessibilityFrame }
                ).accessibilityActivate())
            try await wait { element(keyboardView: view, key: "Close") == nil }
            #expect(insertedTexts == ["Own reply", "Own reply"])
        })
}

/// 上の段の高さを切り替えるボタンを押すたびに、板を高くしているかの選択が替わり、ボタンの読み上げの文が替わること (高さ 874pt の画面)。
/// 2 つの高さが同じになる低い画面 (高さ 667pt) では、ボタンが出ないこと (選択はテストごとの UserDefaults に置く)
@Test(.timeLimit(.minutes(1)), arguments: [874, 667] as [CGFloat])
func keyboardHeightToggleButtonSwitchesExpandedSelection(screenHeight: CGFloat) async throws {
    let userDefaults = try #require(UserDefaults(suiteName: "poppo-tests-\(UUID().uuidString)"))
    let systemState = KeyboardSystemState()
    systemState.update(needsInputModeSwitchKey: false, measuredScreenHeight: screenHeight)
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardView(
                systemState: systemState,
                replyGuidanceEditing: KeyboardReplyGuidanceEditing(),
                onSwitchKeyboard: {},
                onDismissKeyboard: {},
                latestReadingFileURL: nil,
                keyboardCaptureStatusFileURL: nil,
                keyboardChatsFileURL: nil,
                keyboardScreensDirectoryURL: nil,
                keyboardReplyGuidanceRequestsDirectoryURL: nil,
                hasFullAccess: { true },
                onInsertText: { _ in },
                onRequestTranslation: { _, _, _ in false },
                onRequestScreenTranslationOverlay: { _ in false },
                onRequestScreenCropRange: { _, _, _ in false },
                onTranslationOutcome: { _ in },
                onSaveReplyGuidance: { _, _ in false }
            )
            .defaultAppStorage(userDefaults),
            // 393: iPhone 16 の画面の幅 (pt)。高さは、高くした時の板が収まる高さ
            size: CGSize(width: 393, height: keyboardPanelExpandedHeight)
        ) { view in
            // 閉じるボタンは、どの高さの画面でも出る
            try await wait { element(keyboardView: view, key: "Hide the keyboard") != nil }
            guard canToggleKeyboardPanelHeight(fileURL: nil, screenHeight: screenHeight) else {
                // 2 つの高さが同じになる低い画面では、切り替えるボタンを出さない
                #expect(element(keyboardView: view, key: "Make the keyboard taller") == nil)
                return
            }
            try await press(keyboardView: view, key: "Make the keyboard taller")
            try await wait { element(keyboardView: view, key: "Make the keyboard shorter") != nil }
            #expect(userDefaults.bool(forKey: keyboardPanelIsExpandedUserDefaultsKey))
            try await press(keyboardView: view, key: "Make the keyboard shorter")
            try await wait { element(keyboardView: view, key: "Make the keyboard taller") != nil }
            #expect(!userDefaults.bool(forKey: keyboardPanelIsExpandedUserDefaultsKey))
        }
    }
}

/// keyboardView の中の、読み上げの文が (画面と同じ Bundle の訳で) key の要素を返す。無い時は nil
private func element(keyboardView: UIView, key: String.LocalizationValue) -> NSObject? {
    accessibilityElements(element: keyboardView, label: String(localized: key, bundle: .main)).first
}

/// keyboardView の中の、読み上げの文が key の要素が出るのを待って押す
private func press(keyboardView: UIView, key: String.LocalizationValue) async throws {
    try await wait { element(keyboardView: keyboardView, key: key) != nil }
    #expect(try #require(element(keyboardView: keyboardView, key: key)).accessibilityActivate())
}

/// チャットが 1 つ (chat) ある一覧と、選んだチャット (selectedChatID。nil は選んでいない) で、キーボードの画面を出して operation を呼ぶ。
/// hasFullAccess はフルアクセスがあるか、pendingRequests は本体アプリがまだ扱っていない返信の指示の頼み、onDismissKeyboard は閉じるボタンで呼ぶ処理、onSaveReplyGuidance は「保存」で、キーボードが頼みを読むディレクトリの場所を添えて呼ぶ処理。選んだチャットは、テストごとの UserDefaults に置く (ほかのテストと共有しない)
private func withKeyboardView(
    chat: KeyboardChat,
    selectedChatID: UUID?,
    hasFullAccess: Bool,
    pendingRequests: [KeyboardReplyGuidanceRequest],
    preferredLanguages: [String],
    onDismissKeyboard: @escaping () -> Void,
    onSaveReplyGuidance: @escaping (_ requestsDirectoryURL: URL, _ chatID: UUID, _ replyGuidance: String) -> Bool,
    // 既定は書く画面を出していない状態: 引き継ぎを確かめるテストだけが、引き継いだ状態を渡す
    replyGuidanceEditing: KeyboardReplyGuidanceEditing = KeyboardReplyGuidanceEditing(),
    operation: (UIView) async throws -> Void
) async throws {
    let directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directoryURL) }
    let keyboardChatsFileURL = directoryURL.appendingPathComponent("keyboard-chats.json")
    try JSONEncoder().encode([chat]).write(to: keyboardChatsFileURL)
    let requestsDirectoryURL = directoryURL.appendingPathComponent("requests", isDirectory: true)
    for request in pendingRequests {
        try saveKeyboardReplyGuidanceRequest(request: request, directoryURL: requestsDirectoryURL)
    }
    // テストごとの UserDefaults: 選んだチャットを共有の UserDefaults に置くと、並行して動くほかのテストが書き換えて、チャットを選んでいない扱いになる
    let userDefaults = try #require(UserDefaults(suiteName: "poppo-tests-\(UUID().uuidString)"))
    // ?? "": 選んでいない時は、キーボードが選んでいない時に置く空の文にする
    userDefaults.set(selectedChatID?.uuidString ?? "", forKey: keyboardSelectedChatIDUserDefaultsKey)
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardView(
                systemState: KeyboardSystemState(),
                replyGuidanceEditing: replyGuidanceEditing,
                onSwitchKeyboard: {},
                onDismissKeyboard: onDismissKeyboard,
                latestReadingFileURL: nil,
                keyboardCaptureStatusFileURL: nil,
                keyboardChatsFileURL: keyboardChatsFileURL,
                keyboardScreensDirectoryURL: nil,
                keyboardReplyGuidanceRequestsDirectoryURL: requestsDirectoryURL,
                hasFullAccess: { hasFullAccess },
                onInsertText: { _ in },
                onRequestTranslation: { _, _, _ in false },
                onRequestScreenTranslationOverlay: { _ in false },
                onRequestScreenCropRange: { _, _, _ in false },
                onTranslationOutcome: { _ in },
                onSaveReplyGuidance: { onSaveReplyGuidance(requestsDirectoryURL, $0, $1) }
            )
            .environment(\.keyboardPreferredLanguages, preferredLanguages)
            .defaultAppStorage(userDefaults),
            // 393: iPhone 16 の画面の幅 (pt)
            size: CGSize(width: 393, height: keyboardPanelHeight),
            operation: operation
        )
    }
}

/// 端末の言語が日本語の時は、書く画面が日本語の並びで開き、行のキー・「゛゜小」・確定・空白・削除を押すと、書いた文が保存の処理に渡ること (確定していない読みは、ひらがなのまま渡る)。
/// 英字の並びへ替えると日本語の行のキーが消え、日本語の並びへ戻すと出ること
@Test(.timeLimit(.minutes(1))) func keyboardReplyGuidanceEditorSavesTextTypedWithKanaKeys() async throws {
    let chat = KeyboardChat(id: UUID(), title: "Mika", icon: nil)
    var savedReplyGuidances: [String] = []
    try await withKeyboardView(
        chat: chat, selectedChatID: chat.id, hasFullAccess: true, pendingRequests: [], preferredLanguages: ["ja-JP"], onDismissKeyboard: {},
        onSaveReplyGuidance: { _, _, replyGuidance in
            savedReplyGuidances.append(replyGuidance)
            return true
        },
        operation: { view in
            try await press(keyboardView: view, key: "Notes for replies")
            try await press(keyboardView: view, key: "た")
            try await press(keyboardView: view, key: "は")
            try await press(keyboardView: view, key: "Dakuten, handakuten, or small kana")
            try await press(keyboardView: view, key: "Confirm")
            try await press(keyboardView: view, key: "space")
            try await press(keyboardView: view, key: "、")
            try await press(keyboardView: view, key: "な")
            try await press(keyboardView: view, key: "Delete")
            try await press(keyboardView: view, key: "ABC")
            try await wait { element(keyboardView: view, key: "た") == nil }
            try await press(keyboardView: view, key: "a")
            try await press(keyboardView: view, key: "Japanese keys")
            try await press(keyboardView: view, key: "わ")
            try await press(keyboardView: view, key: "Save")
            #expect(savedReplyGuidances == ["たば 、aわ"])
        })
}

/// 書いている途中の返信の指示を、次に作られるキーボードの画面が引き継ぐかを確かめるテスト。引き継ぐ元 (`KeyboardReplyGuidanceEditing` が最後に作った状態) はテストの間で共有されるため、1 つずつ動かす
@Suite(.serialized) struct KeyboardReplyGuidanceEditingTests {
    /// 向きを変えた時のように、前のキーボードの画面が引っ込み始めてから 2 秒以内に次の画面が作られると、次の画面でも同じチャットの書く画面が開いていて、書いている途中の文が残ること。
    /// 「キャンセル」で閉じて開き直すと、書いている途中の文は残っていないこと。閉じた後に作られた画面では、書く画面が開いていないこと
    @Test(.timeLimit(.minutes(1))) func keyboardReplyGuidanceDraftSurvivesRotation() async throws {
        let chat = KeyboardChat(id: UUID(), title: "Mika", icon: nil)
        /// 書く画面の欄に value の文が出ているか
        let isShowingText = { (view: UIView, value: String) in accessibilityElements(element: view) { _ in true }.contains { $0.accessibilityValue == value } }
        /// 書く画面の状態に editing を渡したキーボードの画面を出して operation を呼ぶ
        @MainActor func showKeyboard(editing: KeyboardReplyGuidanceEditing, operation: @MainActor (UIView) async throws -> Void) async throws {
            try await withKeyboardView(
                chat: chat, selectedChatID: chat.id, hasFullAccess: true, pendingRequests: [], preferredLanguages: ["ja-JP"], onDismissKeyboard: {},
                onSaveReplyGuidance: { _, _, _ in false }, replyGuidanceEditing: editing, operation: operation)
        }
        let editingBeforeRotation = KeyboardReplyGuidanceEditing.takingOverPrevious(now: .now)
        // 前に動いたテストの書いている途中の指示を引き継いでいても、書く画面を出していない状態から始める
        editingBeforeRotation.draft = nil
        try await showKeyboard(editing: editingBeforeRotation) { view in
            try await press(keyboardView: view, key: "Notes for replies")
            try await press(keyboardView: view, key: "か")
            try await press(keyboardView: view, key: "さ")
            try await wait { isShowingText(view, "かさ") }
        }
        let rotatedAt = ContinuousClock.now
        editingBeforeRotation.keyboardWillDisappear(now: rotatedAt)
        try await showKeyboard(editing: .takingOverPrevious(now: rotatedAt.advanced(by: .seconds(2)))) { view in
            try await wait { isShowingText(view, "かさ") }
            try await press(keyboardView: view, key: "た")
            try await wait { isShowingText(view, "かさた") }
            try await press(keyboardView: view, key: "Cancel")
            try await wait { element(keyboardView: view, key: "Cancel") == nil }
            try await press(keyboardView: view, key: "Notes for replies")
            try await wait { element(keyboardView: view, key: "Cancel") != nil }
            #expect(!isShowingText(view, "かさた"))
            try await press(keyboardView: view, key: "Cancel")
        }
        #expect(KeyboardReplyGuidanceEditing.takingOverPrevious(now: .now).draft == nil)
    }

    /// 前のキーボードの画面がまだ引っ込んでいない時は書いている途中の指示を引き継ぎ、引っ込み始めてから 2 秒を過ぎた時は、前の状態が残っていても引き継がないこと
    @Test func keyboardReplyGuidanceDraftIsDroppedAfterKeyboardWasClosed() {
        let closedAt = ContinuousClock.now
        KeyboardReplyGuidanceEditing.takingOverPrevious(now: closedAt).draft = KeyboardReplyGuidanceDraft(chatID: UUID(), input: KeyboardTextInput(text: "Hi", isShifted: false, layout: .letters))
        let closedEditing = KeyboardReplyGuidanceEditing.takingOverPrevious(now: closedAt)
        #expect(closedEditing.draft?.input.text == "Hi")

        closedEditing.keyboardWillDisappear(now: closedAt)
        #expect(KeyboardReplyGuidanceEditing.takingOverPrevious(now: closedAt.advanced(by: .milliseconds(2001))).draft == nil)
        #expect(closedEditing.draft != nil)
    }
}

/// 書いている途中の指示のチャットが一覧に無い時は、書く画面を出さないこと
@Test(.timeLimit(.minutes(1))) func keyboardHidesReplyGuidanceEditorWhenDraftChatIsMissing() async throws {
    let chat = KeyboardChat(id: UUID(), title: "Mika", icon: nil)
    let editing = KeyboardReplyGuidanceEditing()
    editing.draft = KeyboardReplyGuidanceDraft(chatID: UUID(), input: KeyboardTextInput(text: "Hi", isShifted: false, layout: .letters))
    try await withKeyboardView(
        chat: chat, selectedChatID: chat.id, hasFullAccess: true, pendingRequests: [], preferredLanguages: ["ja-JP"], onDismissKeyboard: {},
        onSaveReplyGuidance: { _, _, _ in false }, replyGuidanceEditing: editing,
        operation: { view in
            try await wait { element(keyboardView: view, key: "Notes for replies") != nil }
            #expect(element(keyboardView: view, key: "Cancel") == nil)
        })
}

/// 日本語のキーで打つと変換の候補が並び、候補を押すと、漢字の文が確定して候補が消え、保存の処理に漢字の文が渡ること
@Test(.timeLimit(.minutes(1))) func keyboardReplyGuidanceEditorSavesSelectedKanjiCandidate() async throws {
    let chat = KeyboardChat(id: UUID(), title: "Mika", icon: nil)
    var savedReplyGuidances: [String] = []
    try await withKeyboardView(
        chat: chat, selectedChatID: chat.id, hasFullAccess: true, pendingRequests: [], preferredLanguages: ["ja-JP"], onDismissKeyboard: {},
        onSaveReplyGuidance: { _, _, replyGuidance in
            savedReplyGuidances.append(replyGuidance)
            return true
        },
        operation: { view in
            try await press(keyboardView: view, key: "Notes for replies")
            try await press(keyboardView: view, key: "か")
            try await press(keyboardView: view, key: "さ")
            try await wait { element(keyboardView: view, key: "傘") != nil }
            try await press(keyboardView: view, key: "傘")
            try await wait { element(keyboardView: view, key: "傘") == nil }
            try await press(keyboardView: view, key: "Save")
            #expect(savedReplyGuidances == ["傘"])
        })
}

/// 変換の候補が欄の幅に収まらない時は横に送れて、送った後に続けて打つと、新しい候補の列が先頭から出ること
@Test(.timeLimit(.minutes(1))) func keyboardKanaCandidatesReturnToFirstCandidateAfterTyping() async throws {
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardReplyGuidanceEditorView(
                draft: KeyboardReplyGuidanceDraft(chatID: UUID(), input: KeyboardTextInput(text: "", isShifted: false, layout: .kana)),
                chatTitle: "Mika", needsInputModeSwitchKey: false, onSwitchKeyboard: {}, onSave: { _ in false }, onClose: {}
            ),
            size: CGSize(width: 375, height: keyboardPanelHeight)
        ) { view in
            try await press(keyboardView: view, key: "か")
            try await wait { !scrollViews(view: view, isVertical: false).isEmpty }
            let candidatesScrollView = try #require(scrollViews(view: view, isVertical: false).first)
            candidatesScrollView.setContentOffset(
                CGPoint(x: candidatesScrollView.contentSize.width - candidatesScrollView.bounds.width, y: 0), animated: false)
            #expect(candidatesScrollView.contentOffset.x > 0)
            try await press(keyboardView: view, key: "さ")
            try await wait { element(keyboardView: view, key: "傘") != nil }
            try await wait { scrollViews(view: view, isVertical: false).first?.contentOffset.x == 0 }
        }
    }
}

/// 書く画面の例の文は、確定した文と読みの両方が空の時だけ出て、どちらかがある時は書いた文が出ること
@Test(
    .timeLimit(.minutes(1)),
    arguments: [
        KeyboardTextInput(text: "", reading: "", isShifted: false, layout: .letters),
        KeyboardTextInput(text: "", reading: "mikan", isShifted: false, layout: .letters),
        KeyboardTextInput(text: "mikan", reading: "", isShifted: false, layout: .letters),
    ])
func keyboardReplyGuidanceEditorShowsExampleOnlyWithoutText(input: KeyboardTextInput) async throws {
    let lines = try await withDisplayedView(
        rootView: KeyboardReplyGuidanceEditorView(
            draft: KeyboardReplyGuidanceDraft(chatID: UUID(), input: input),
            chatTitle: "Test", needsInputModeSwitchKey: false, onSwitchKeyboard: {}, onSave: { _ in false }, onClose: {}),
        size: CGSize(width: 375, height: keyboardPanelHeight)
    ) { view in
        try await recognizedLines(view: view).map(\.text)
    }
    let isEmpty = input.text.isEmpty && input.reading.isEmpty
    // 例の文は、端末の言語の訳で出る
    #expect(lines.contains { $0.contains("敬語") || $0.contains("polite") } == isEmpty, "\(lines)")
    #expect(lines.contains { $0.contains("mikan") } == !isEmpty, "\(lines)")
}

/// LicensesView を sheet で出す画面
private struct LicensesSheetHost: View {
    /// sheet を出しているか。始めは true: メニューを開かずに、出た後の画面から確かめるため
    @State var isShowingLicenses = true

    var body: some View {
        Color.clear.sheet(isPresented: $isShowingLicenses) { LicensesView() }
    }
}

/// view とその中から、押すとメニューが開く、ナビゲーションバーのボタンを返す。まだ無い時は nil
private func navigationBarMenuButton(view: UIView) -> UIControl? {
    if let control = view as? UIControl, control.showsMenuAsPrimaryAction {
        return control
    }
    return view.subviews.lazy.compactMap { navigationBarMenuButton(view: $0) }.first
}

/// button を押してメニューを開き、題が key の項目を実行してメニューを閉じる。
/// メニューの項目は開くまで作られず、開いた項目の表示は読み上げの操作 (accessibilityActivate) では押せないため
/// (2026-12-31 に iOS 27.0 の simulator で確かめた)、開いているメニューから項目を取り出して実行する
private func openMenuAndPerformAction(button: UIControl, key: String.LocalizationValue) async throws {
    let title = String(localized: key, bundle: .main)
    let interaction = try #require(button.contextMenuInteraction)
    var action: UIAction?
    button.performPrimaryAction()
    try await wait {
        interaction.updateVisibleMenu { menu in
            action = menuAction(menu: menu, title: title)
            return menu
        }
        return action != nil
    }
    try #require(action).performWithSender(nil, target: nil)
    interaction.dismissMenu()
}

/// menu とその中のメニューから、題が title の項目を返す。無い時は nil
private func menuAction(menu: UIMenu, title: String) -> UIAction? {
    menu.children.lazy.compactMap { child in
        if let submenu = child as? UIMenu {
            return menuAction(menu: submenu, title: title)
        }
        return (child as? UIAction).flatMap { $0.title == title ? $0 : nil }
    }.first
}

/// 本体アプリの最初の画面の右上のメニューの「ライセンス」を押すと、ライセンスの画面が出ること
@Test(.timeLimit(.minutes(1))) func readingHistoryMenuOpensLicenses() async throws {
    let licensesText = try #require(thirdPartyLicensesText())
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: NavigationStack { ReadingHistoryView() }
                .environment(makeScreenCaptureControllerWithoutFiles()),
            size: CGSize(width: 375, height: 667)
        ) { view in
            let window = try #require(view.window)
            try await wait { navigationBarMenuButton(view: window) != nil }
            try await openMenuAndPerformAction(button: try #require(navigationBarMenuButton(view: window)), key: "Licenses")
            try await wait { !accessibilityElements(element: window, label: licensesText).isEmpty }
        }
    }
}

/// 書いている文の読み上げの値が、確定した文に読みをつないだ文になること
@Test(.timeLimit(.minutes(1))) func keyboardReplyGuidanceEditorReadsConfirmedTextAndReading() async throws {
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardReplyGuidanceEditorView(
                draft: KeyboardReplyGuidanceDraft(chatID: UUID(), input: KeyboardTextInput(text: "敬語で", reading: "みじかく", isShifted: false, layout: .kana)),
                chatTitle: "Mika", needsInputModeSwitchKey: false, onSwitchKeyboard: {}, onSave: { _ in false }, onClose: {}
            ),
            size: CGSize(width: 375, height: keyboardPanelHeight)
        ) { view in
            try await wait { accessibilityElements(element: view) { _ in true }.contains { $0.accessibilityValue == "敬語でみじかく" } }
        }
    }
}

/// ライセンスの画面に表記の全文が出て、「閉じる」を押すと閉じること
@Test(.timeLimit(.minutes(1))) func licensesViewShowsLicensesTextAndCloses() async throws {
    let licensesText = try #require(thirdPartyLicensesText())
    try await withAccessibilityAutomation {
        try await withDisplayedView(rootView: LicensesSheetHost(), size: CGSize(width: 375, height: 667)) { view in
            let window = try #require(view.window)
            try await wait { !accessibilityElements(element: window, label: licensesText).isEmpty }
            try await press(keyboardView: window, key: "Close")
            try await wait { accessibilityElements(element: window, label: licensesText).isEmpty }
        }
    }
}

/// 日本語の並びのキーが、標準の文字の大きさでは 4 段の決まった高さで、右の列の空白のキーが 2 段分に伸び、文字を最大にする設定では、文字が縮まずにキーが伸び、板からはみ出さないこと。どちらの大きさでも、4 つの列のいちばん上の行といちばん下の行の位置がそろうこと
@Test(.timeLimit(.minutes(1)), arguments: [DynamicTypeSize.large, .accessibility5])
func keyboardReplyGuidanceEditorKeepsKanaKeysInsidePanel(dynamicTypeSize: DynamicTypeSize) async throws {
    // 375: いちばん幅の狭い iPhone (iPhone SE) の画面の幅 (pt)
    let size = CGSize(width: 375, height: keyboardPanelHeight)
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardReplyGuidanceEditorView(
                draft: KeyboardReplyGuidanceDraft(chatID: UUID(), input: KeyboardTextInput(text: "", isShifted: false, layout: .kana)),
                chatTitle: "Mika", needsInputModeSwitchKey: false, onSwitchKeyboard: {}, onSave: { _ in false }, onClose: {}
            )
            .environment(\.dynamicTypeSize, dynamicTypeSize),
            size: size
        ) { view in
            try await wait { element(keyboardView: view, key: "わ") != nil }
            let bottomKeyFrame = try #require(element(keyboardView: view, key: "わ")).accessibilityFrame
            let spaceKeyFrame = try #require(element(keyboardView: view, key: "space")).accessibilityFrame
            #expect(bottomKeyFrame.maxY <= size.height + 0.5)
            for key: String.LocalizationValue in ["Dakuten, handakuten, or small kana", "、", "ABC"] {
                let keyFrame = try #require(element(keyboardView: view, key: key)).accessibilityFrame
                #expect(abs(keyFrame.minY - bottomKeyFrame.minY) < 0.5, "\(key)")
                #expect(abs(keyFrame.maxY - bottomKeyFrame.maxY) < 0.5, "\(key)")
            }
            let topKeyFrame = try #require(element(keyboardView: view, key: "か")).accessibilityFrame
            for key: String.LocalizationValue in ["あ", "さ", "Delete"] {
                let keyFrame = try #require(element(keyboardView: view, key: key)).accessibilityFrame
                #expect(abs(keyFrame.minY - topKeyFrame.minY) < 0.5, "\(key)")
                #expect(abs(keyFrame.maxY - topKeyFrame.maxY) < 0.5, "\(key)")
            }
            #expect(bottomKeyFrame.height >= keyboardTextKeyHeight)
            #expect(spaceKeyFrame.height > bottomKeyFrame.height)
            if dynamicTypeSize == .large {
                #expect(abs(bottomKeyFrame.maxY - topKeyFrame.minY - 186) < 0.5)
                #expect(abs(spaceKeyFrame.height - 90) < 0.5)
            } else {
                #expect(bottomKeyFrame.height > keyboardTextKeyHeight + 0.5)
            }
        }
    }
}

/// 日本語の並びで、システムが切り替えるキーを求めている時は、右の列に次のキーボードへ切り替えるキーが加わって列の高さがそろったまま出て、押すと、切り替える処理が 1 回呼ばれ、書いた文は変わらないこと
@Test(.timeLimit(.minutes(1))) func keyboardReplyGuidanceEditorSwitchesKeyboardFromKanaKeys() async throws {
    var switchCount = 0
    var savedReplyGuidances: [String] = []
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardReplyGuidanceEditorView(
                draft: KeyboardReplyGuidanceDraft(chatID: UUID(), input: KeyboardTextInput(text: "か", isShifted: false, layout: .kana)),
                chatTitle: "Mika", needsInputModeSwitchKey: true, onSwitchKeyboard: { switchCount += 1 },
                onSave: { replyGuidance in
                    savedReplyGuidances.append(replyGuidance)
                    return true
                }, onClose: {}
            ),
            // 375: いちばん幅の狭い iPhone (iPhone SE) の画面の幅 (pt)
            size: CGSize(width: 375, height: keyboardPanelHeight)
        ) { view in
            try await wait { element(keyboardView: view, key: "Next keyboard") != nil }
            let switchKeyFrame = try #require(element(keyboardView: view, key: "Next keyboard")).accessibilityFrame
            let bottomKeyFrame = try #require(element(keyboardView: view, key: "わ")).accessibilityFrame
            #expect(abs(switchKeyFrame.minY - bottomKeyFrame.minY) < 0.5)
            #expect(abs(switchKeyFrame.maxY - bottomKeyFrame.maxY) < 0.5)
            try await press(keyboardView: view, key: "Next keyboard")
            #expect(switchCount == 1)
            try await press(keyboardView: view, key: "Save")
            #expect(savedReplyGuidances == ["か"])
        }
    }
}

/// 読み上げの操作で、日本語の行のキーから、なぞって入る文字を選べること。文字の無い向きの操作は並ばず、選ぶとその文字が入ること
@Test(.timeLimit(.minutes(1)), arguments: [("か", ["き", "く", "け", "こ"]), ("や", ["ゆ", "よ"]), ("、", ["。", "？", "！"])])
func keyboardKanaRowKeyOffersFlickCharactersAsAccessibilityActions(rowCharacter: String, characters: [String]) async throws {
    var inputCharacters: [String] = []
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardKanaRowKeyView(rowCharacter: rowCharacter) { inputCharacters.append($0) },
            size: CGSize(width: 84, height: 44)
        ) { view in
            try await wait { !accessibilityElements(element: view, label: rowCharacter).isEmpty }
            let customActions = try #require(accessibilityElements(element: view, label: rowCharacter).first?.accessibilityCustomActions)
            // 並びの順は見ない: SwiftUI が返す順は、書いた順の逆だった (iOS 27 の simulator で確かめた)
            #expect(customActions.map(\.name).sorted() == characters.sorted())
            for customAction in customActions {
                #expect(customAction.actionHandler?(customAction) == true)
                #expect(inputCharacters.last == customAction.name)
            }
            #expect(inputCharacters.count == characters.count)
        }
    }
}

/// チャットを選んでいてフルアクセスがある時は、返信の指示を書くボタンが出て、押すと、本体アプリがまだ扱っていない頼みの指示 (無ければチャットに書いてある指示) から
/// 書き始める画面が出ること。
/// キーを押して「保存」を押すと、選んだチャットと書いた文が渡り、保存できなかった時は画面が閉じずに文が出て、保存できた時は画面が閉じること。
/// 「キャンセル」では、保存の処理を呼ばずに閉じること。保存した直後に開き直すと、保存した指示から書き始めること
@Test(.timeLimit(.minutes(1))) func keyboardReplyGuidanceEditorSavesTypedTextForSelectedChat() async throws {
    let chat = KeyboardChat(id: UUID(), title: "Mika", icon: nil, replyGuidance: "Hi")
    var savedReplyGuidances: [String] = []
    var savedChatIDs: [UUID] = []
    try await withKeyboardView(
        chat: chat, selectedChatID: chat.id, hasFullAccess: true,
        pendingRequests: [KeyboardReplyGuidanceRequest(chatID: chat.id, replyGuidance: "Yo", requestedAt: Date(timeIntervalSinceReferenceDate: 1000))],
        preferredLanguages: ["en-US", "ja-JP"],
        onDismissKeyboard: {},
        onSaveReplyGuidance: { requestsDirectoryURL, chatID, replyGuidance in
            savedChatIDs.append(chatID)
            savedReplyGuidances.append(replyGuidance)
            // 1 回目は保存できず、2 回目からは、本物のキーボードと同じく頼みを書いて保存できる
            return savedReplyGuidances.count >= 2
                && saveReplyGuidance(
                    chatID: chatID, replyGuidance: replyGuidance, requestedAt: Date(), directoryURL: requestsDirectoryURL,
                    notificationName: "com.bannzai.poppo.tests.keyboard-reply-guidance-editor")
        },
        operation: { view in
            try await press(keyboardView: view, key: "Notes for replies")
            try await press(keyboardView: view, key: "a")
            try await press(keyboardView: view, key: "Save")
            try await wait { element(keyboardView: view, key: "Couldn't save. Try again") != nil }
            #expect(savedReplyGuidances == ["Yoa"])
            try await press(keyboardView: view, key: "Save")
            try await wait { element(keyboardView: view, key: "Save") == nil }
            #expect(savedReplyGuidances == ["Yoa", "Yoa"])
            #expect(savedChatIDs == [chat.id, chat.id])

            try await press(keyboardView: view, key: "Notes for replies")
            try await press(keyboardView: view, key: "Cancel")
            try await wait { element(keyboardView: view, key: "Cancel") == nil }
            #expect(savedReplyGuidances.count == 2)

            // 保存した直後 (1 秒ごとの更新を待たない) に開き直しても、保存した指示から書き始める
            try await press(keyboardView: view, key: "Notes for replies")
            try await press(keyboardView: view, key: "b")
            try await press(keyboardView: view, key: "Save")
            try await wait { element(keyboardView: view, key: "Save") == nil }
            #expect(savedReplyGuidances.last == "Yoab")
        })
}

/// 「アプリで入力」を押すと、書いている途中の文を保存してから、選んだチャットの URL を開くこと。
/// 保存できない時は URL を開かずに文が残り、本体アプリを開けない時は、画面が閉じずにその旨が出て、開けた時は画面が閉じること。
/// 本体アプリを開けなかった旨は、文を書き換えると消えること。開くのを待つ間に書き足した時は、開けても画面が閉じずに文が残ること
@Test(.timeLimit(.minutes(1))) func keyboardReplyGuidanceEditorSavesTextBeforeOpeningApp() async throws {
    let chatID = UUID()
    /// 保存の処理と URL を開く処理が呼ばれた順
    var events: [String] = []
    var canSave = false
    var canOpenApp = false
    var closeCount = 0
    /// 本体アプリを開くのを待つ間に、文字のキーを押す画面。押さない時は nil
    var viewToTypeWhileOpening: UIView?
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardReplyGuidanceEditorView(
                draft: KeyboardReplyGuidanceDraft(chatID: chatID, input: KeyboardTextInput(text: "Hi", isShifted: false, layout: .letters)),
                chatTitle: "Mika", needsInputModeSwitchKey: false, onSwitchKeyboard: {},
                onSave: { replyGuidance in
                    events.append("save \(replyGuidance)")
                    return canSave
                },
                onClose: { closeCount += 1 }
            )
            .environment(
                \.openURL,
                OpenURLAction { url in
                    events.append("open \(url.absoluteString)")
                    if let viewToTypeWhileOpening {
                        #expect(element(keyboardView: viewToTypeWhileOpening, key: "b")?.accessibilityActivate() == true)
                    }
                    return canOpenApp ? .handled : .discarded
                }),
            // 375: いちばん幅の狭い iPhone (iPhone SE) の画面の幅 (pt)
            size: CGSize(width: 375, height: keyboardPanelHeight)
        ) { view in
            try await press(keyboardView: view, key: "a")
            try await press(keyboardView: view, key: "Enter in the app")
            try await wait { element(keyboardView: view, key: "Couldn't save. Try again") != nil }
            #expect(events == ["save Hia"])

            canSave = true
            try await press(keyboardView: view, key: "Enter in the app")
            try await wait { element(keyboardView: view, key: "Saved, but couldn't open the app") != nil }
            #expect(events == ["save Hia", "save Hia", "open \(replyGuidanceURL(chatID: chatID).absoluteString)"])
            #expect(closeCount == 0)

            // 書き換えると、保存した時の文ではなくなるため「保存しました」が消える
            try await press(keyboardView: view, key: "space")
            try await wait { element(keyboardView: view, key: "Saved, but couldn't open the app") == nil }

            // 開くのを待つ間に書き足した文は保存していないため、開けても閉じずに残す
            canOpenApp = true
            viewToTypeWhileOpening = view
            try await press(keyboardView: view, key: "Enter in the app")
            try await wait { accessibilityElements(element: view, isMatching: { $0 == nil }).contains { $0.accessibilityValue == "Hia b" } }
            #expect(closeCount == 0)

            viewToTypeWhileOpening = nil
            try await press(keyboardView: view, key: "Enter in the app")
            try await wait { closeCount == 1 }
            #expect(events.suffix(2).first == "save Hia b")
        }
    }
}

/// view とその中の view から、文の欄 (UITextView) を返す。無い時は nil
private func textView(view: UIView) -> UITextView? {
    (view as? UITextView) ?? view.subviews.lazy.compactMap { textView(view: $0) }.first
}

/// 本体アプリの書く画面を、保存できなかったかの状態を持って出す画面。状態が変わった時に描き直すには View が持つ必要があるため置く
private struct ReplyGuidanceEditorHostView: View {
    /// 指示を書くチャットの名前
    let chatTitle: String
    /// 欄の文
    @Binding var enteredReplyGuidance: String
    /// 欄の文を保存する処理。保存できたかを返す
    let onSave: () -> Bool
    /// 画面を閉じる処理
    let onClose: () -> Void
    /// 直前の「保存」で保存できなかったか
    @State private var failedToSave = false

    var body: some View {
        ReplyGuidanceEditorView(
            chatTitle: chatTitle, enteredReplyGuidance: $enteredReplyGuidance, failedToSave: $failedToSave, onSave: onSave, onClose: onClose)
    }
}

/// 本体アプリの書く画面は、始めの文とカーソルが入った欄を出し、欄で書き換えた文を保存の処理が読めること。
/// 保存できない時は、画面を閉じずに文を残してその旨を出し、保存できた時と「キャンセル」では閉じること
@Test(.timeLimit(.minutes(1))) func replyGuidanceEditorKeepsTextUntilSaved() async throws {
    var enteredReplyGuidance = "Keep it short"
    var savedReplyGuidances: [String] = []
    var canSave = false
    var closeCount = 0
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: ReplyGuidanceEditorHostView(
                chatTitle: "Mika",
                enteredReplyGuidance: Binding(get: { enteredReplyGuidance }, set: { enteredReplyGuidance = $0 }),
                onSave: {
                    savedReplyGuidances.append(enteredReplyGuidance)
                    return canSave
                },
                onClose: { closeCount += 1 }
            ),
            // 375 x 667: いちばん小さい iPhone (iPhone SE) の画面の大きさ (pt)
            size: CGSize(width: 375, height: 667)
        ) { view in
            try await wait { textView(view: view)?.isFirstResponder == true }
            let replyGuidanceTextView = try #require(textView(view: view))
            #expect(replyGuidanceTextView.text == "Keep it short")
            replyGuidanceTextView.insertText(" and polite")
            try await wait { enteredReplyGuidance == "Keep it short and polite" }

            try await press(keyboardView: view, key: "Save")
            try await wait { element(keyboardView: view, key: "Couldn't update your readings") != nil }
            #expect(savedReplyGuidances == ["Keep it short and polite"])
            #expect(replyGuidanceTextView.text == "Keep it short and polite")
            #expect(closeCount == 0)

            canSave = true
            try await press(keyboardView: view, key: "Save")
            try await wait { closeCount == 1 }

            try await press(keyboardView: view, key: "Cancel")
            try await wait { closeCount == 2 }
            #expect(savedReplyGuidances.count == 2)
        }
    }
}

/// チャットを選んでいない時と、フルアクセスが無い時 (取り込み中でない時を含む) は、返信の指示を書くボタンが出ないこと (チャットのアイコンは出ている)
@Test(.timeLimit(.minutes(1)), arguments: [(false, true), (true, false)])
func keyboardReplyGuidanceButtonIsHiddenWithoutSelectedChatOrFullAccess(selectsChat: Bool, hasFullAccess: Bool) async throws {
    let chat = KeyboardChat(id: UUID(), title: "Mika", icon: nil)
    try await withKeyboardView(
        chat: chat, selectedChatID: selectsChat ? chat.id : nil, hasFullAccess: hasFullAccess, pendingRequests: [], preferredLanguages: ["en-US"], onDismissKeyboard: {}, onSaveReplyGuidance: { _, _, _ in false },
        operation: { view in
            try await wait { !accessibilityElements(element: view, label: "Mika").isEmpty }
            // 1.5 秒: キーボードが 1 秒ごとに表示を更新するのを 1 回以上挟んでも、出ないことを見る
            try await Task.sleep(for: .milliseconds(1500))
            #expect(element(keyboardView: view, key: "Notes for replies") == nil)
        })
}

/// 上の段の閉じるボタンを押すと、キーボードを閉じる処理が 1 回呼ばれること。取り込み中でない時 (案内だけの時) にも押せること
@Test(.timeLimit(.minutes(1))) func keyboardDismissButtonCallsDismiss() async throws {
    var dismissCount = 0
    try await withKeyboardView(
        chat: KeyboardChat(id: UUID(), title: "Mika", icon: nil), selectedChatID: nil, hasFullAccess: true, pendingRequests: [], preferredLanguages: ["en-US"],
        onDismissKeyboard: { dismissCount += 1 }, onSaveReplyGuidance: { _, _, _ in false },
        operation: { view in
            try await press(keyboardView: view, key: "Hide the keyboard")
            #expect(dismissCount == 1)
        })
}

/// 残した画面があるまま取り込みが止まった時 (本体アプリが置いた取り込みの状態が無くなった時) は、残した画面を出したまま、止まっている案内を出し、
/// 「返信を書く」を押せなくすること (取り込み中は、案内が無く、押せる)
@MainActor @Test(.timeLimit(.minutes(1))) func keyboardKeepsShowingScreensWithDisabledWriteReplyAfterCaptureStops() async throws {
    try await withTwoScreenKeyboardView(
        onRequestTranslation: { _ in false },
        operation: { keyboardView, _, keyboardCaptureStatusFileURL in
            try await wait { shownWriteReplyButton(keyboardView: keyboardView) != nil }
            #expect(!(try #require(shownWriteReplyButton(keyboardView: keyboardView))).accessibilityTraits.contains(.notEnabled))
            #expect(captureStoppedNotices(keyboardView: keyboardView).isEmpty)

            try FileManager.default.removeItem(at: keyboardCaptureStatusFileURL)

            try await wait { !captureStoppedNotices(keyboardView: keyboardView).isEmpty }
            #expect(try #require(shownWriteReplyButton(keyboardView: keyboardView)).accessibilityTraits.contains(.notEnabled))
        })
}

/// keyboardView の中の、取り込みが止まっている案内 (読み上げの文が、画面と同じ Bundle の訳の案内の 1 行目で始まる要素) を返す
private func captureStoppedNotices(keyboardView: UIView) -> [NSObject] {
    accessibilityElements(
        keyboardView: keyboardView,
        firstLineOfKey: "Screen capture has stopped\nOpen '\(String(localized: "Poppo", bundle: .main))' and start screen capture to write a reply")
}

/// 残した画面が screenNumbers の画面 (大きく出す画像と、訳す範囲つき) で、取り込み中か (isCapturing。取り込み中でない時は、本体アプリが置く取り込みの状態が無い) を選んだ
/// キーボードの画面を出して operation を呼ぶ。onRequestScreenTranslationOverlay は、訳文を重ねた画像を本体アプリに頼む処理 (頼みを知らせられたかを返す)
private func withKeyboardView(
    screenNumbers: [UInt32], isCapturing: Bool, onRequestScreenTranslationOverlay: @escaping (UInt32) -> Bool, operation: (UIView) async throws -> Void
) async throws {
    try await withKeyboardView(
        screenNumbers: screenNumbers,
        hasScreenFiles: true,
        keyboardCaptureStatus: isCapturing
            ? KeyboardCaptureStatus(
                captureStartedAt: Date(), receivedTranslationRequestNumber: nil, handledTranslationRequestNumber: nil, handledTranslationRequestFailure: nil)
            : nil,
        onInsertText: { _ in },
        onRequestTranslation: { _ in false },
        onRequestScreenTranslationOverlay: onRequestScreenTranslationOverlay,
        operation: { keyboardView, _, _ in try await operation(keyboardView) }
    )
}

/// keyboardView の中の、読み上げの文が (画面と同じ Bundle の訳で) key の文の 1 行目で始まる要素を返す
private func accessibilityElements(keyboardView: UIView, firstLineOfKey key: String.LocalizationValue) -> [NSObject] {
    accessibilityElements(element: keyboardView) { label in
        // ?? false: 読み上げの文の無い要素と、訳が空の文は当たらない
        String(localized: key, bundle: .main).split(separator: "\n").first.map { label?.hasPrefix($0) ?? false } ?? false
    }
}

/// 残した画面が無い時は、取り込みが止まっていれば取り込みを始める案内だけ、取り込み中なら画面が出る案内だけを出し、どちらも、止まっている案内は出さないこと
/// (止まっている案内は、残した画面がある時だけ出す)
@MainActor @Test(.timeLimit(.minutes(1)), arguments: [true, false])
func keyboardWithoutScreensShowsGuideForCaptureState(isCapturing: Bool) async throws {
    try await withKeyboardView(
        screenNumbers: [], isCapturing: isCapturing, onRequestScreenTranslationOverlay: { _ in false },
        operation: { keyboardView in
            let startCaptureGuides = {
                accessibilityElements(
                    keyboardView: keyboardView,
                    firstLineOfKey: "Open '\(String(localized: "Poppo", bundle: .main))' and start screen capture to translate the chat on your screen")
            }
            let noScreensGuides = {
                accessibilityElements(
                    keyboardView: keyboardView, firstLineOfKey: "Scroll the chat and its screens appear here. Tap a screen to show its translation")
            }
            try await wait { !(isCapturing ? noScreensGuides() : startCaptureGuides()).isEmpty }
            #expect((isCapturing ? startCaptureGuides() : noScreensGuides()).isEmpty)
            #expect(captureStoppedNotices(keyboardView: keyboardView).isEmpty)
        })
}

/// 取り込みが止まっている時に残した画面の画像を押すと、本体アプリに頼まず、取り込みを始める案内を出すこと。取り込み中に押すと、本体アプリに頼むこと。
/// どちらも、もう一度押すと、頼み直さずに元の画面に戻ること
@MainActor @Test(.timeLimit(.minutes(1)), arguments: [true, false])
func keyboardScreenImageRequestsTranslationOverlayOnlyWhileCapturing(isCapturing: Bool) async throws {
    let requestedScreenNumbers = OSAllocatedUnfairLock(initialState: [UInt32]())
    try await withKeyboardView(
        screenNumbers: [1], isCapturing: isCapturing,
        onRequestScreenTranslationOverlay: { screenNumber in
            requestedScreenNumbers.withLock { $0.append(screenNumber) }
            return true
        },
        operation: { keyboardView in
            let screenImages = { accessibilityElements(element: keyboardView, label: String(localized: "Show translation on the screen", bundle: .main)) }
            try await wait { !screenImages().isEmpty }
            #expect(try #require(screenImages().first).accessibilityActivate())
            let stoppedNotices = {
                accessibilityElements(
                    keyboardView: keyboardView,
                    firstLineOfKey:
                        "This screen can't be translated while screen capture is stopped\nOpen '\(String(localized: "Poppo", bundle: .main))' and start screen capture"
                )
            }
            let waitingNotices = { accessibilityElements(keyboardView: keyboardView, firstLineOfKey: "Translating…") }
            try await wait { !(isCapturing ? waitingNotices() : stoppedNotices()).isEmpty }
            #expect((isCapturing ? stoppedNotices() : waitingNotices()).isEmpty)
            #expect(requestedScreenNumbers.withLock { $0 } == (isCapturing ? [1] : []))

            // もう一度押すと、元の画面に戻る (案内が消える)。本体アプリには頼み直さない
            #expect(try #require(screenImages().first).accessibilityActivate())
            try await wait { stoppedNotices().isEmpty && waitingNotices().isEmpty }
            #expect(requestedScreenNumbers.withLock { $0 } == (isCapturing ? [1] : []))
        }
    )
}

/// 訳す範囲の線は、取り込み中は動かせ、取り込みが止まっている時は動かせないこと (読み上げの要素が、押せない状態になる)
@MainActor @Test(.timeLimit(.minutes(1)), arguments: [true, false])
func keyboardScreenCropRangeEdgesAreAdjustableOnlyWhileCapturing(isCapturing: Bool) async throws {
    try await withKeyboardView(
        screenNumbers: [1], isCapturing: isCapturing, onRequestScreenTranslationOverlay: { _ in false },
        operation: { keyboardView in
            let cropRangeEdges = { (label: String.LocalizationValue) in
                accessibilityElements(element: keyboardView, label: String(localized: label, bundle: .main))
            }
            // 同じ要素が、読み上げの要素の列と view の列の両方からたどれて重なって返るため、数は比べず、上の端と下の端のそれぞれが 1 つ以上あることを待つ
            try await wait { !cropRangeEdges("Top of the range to translate").isEmpty && !cropRangeEdges("Bottom of the range to translate").isEmpty }
            #expect(
                (cropRangeEdges("Top of the range to translate") + cropRangeEdges("Bottom of the range to translate"))
                    .allSatisfy { $0.accessibilityTraits.contains(.notEnabled) == !isCapturing })
        }
    )
}

/// 書く画面が、いちばん低い板 (横向きの画面の板と、開発者メニューで選べる下限) からふだんの高さの板まで、どの並べ方になる高さでも、見出しの段・文の欄・「アプリで入力」・変換の候補・キーが
/// 板からはみ出さず、重ならないこと。1 行の文と書き方の例が欄の中で切れず、欄より長い文は末尾が見えること。保存できなかった時と、保存した後にアプリを開けなかった時も、同じく収まること。
/// いちばん低い板の英字の並びは、端末の文字の大きさがいちばん大きい設定でも収まること (日本語のキーは文字に合わせて伸びるため、対象にしない)
@Test(
    .timeLimit(.minutes(1)),
    arguments: [
        // 375: いちばん幅の狭い iPhone (iPhone SE) の縦向きの幅 (pt)。667: 同じ iPhone の横向きの幅
        CGSize(width: 375, height: keyboardPanelHeight), CGSize(width: 375, height: keyboardPanelHeightRange.lowerBound),
        CGSize(width: 667, height: keyboardPanelHeightRange.lowerBound),
        // 文の欄と「アプリで入力」を横に並べ、候補を別の段にする並べ方になる高さ。320: 英字の並び、370: 日本語の並び
        CGSize(width: 375, height: 320), CGSize(width: 375, height: 370),
    ],
    [
        KeyboardTextInput(text: "か", isShifted: false, layout: .letters),
        KeyboardTextInput(text: "か", isShifted: false, layout: .kana),
        KeyboardTextInput(text: "", reading: "かさ", isShifted: false, layout: .kana),
        KeyboardTextInput(text: "", isShifted: false, layout: .kana),
        // 100: どの板の欄にも収まらない長さ
        KeyboardTextInput(text: String(repeating: "長い文", count: 100), isShifted: false, layout: .kana),
    ])
func keyboardReplyGuidanceEditorFitsPanelHeight(panelSize: CGSize, input: KeyboardTextInput) async throws {
    // 高さは、KeyboardView が付ける上下の余白を除く
    let size = CGSize(
        width: panelSize.width - keyboardContentHorizontalPadding * 2, height: panelSize.height - keyboardContentVerticalPadding * 2)
    try await withAccessibilityAutomation {
        for dynamicTypeSize in input.layout == .letters && panelSize.height == keyboardPanelHeightRange.lowerBound ? [DynamicTypeSize.large, .accessibility5] : [.large] {
            var canSave = false
            try await withDisplayedView(
                rootView: KeyboardReplyGuidanceEditorView(
                    draft: KeyboardReplyGuidanceDraft(chatID: UUID(), input: input),
                    chatTitle: "Mika", needsInputModeSwitchKey: false, onSwitchKeyboard: {}, onSave: { _ in canSave }, onClose: {}
                )
                .environment(\.dynamicTypeSize, dynamicTypeSize)
                .environment(\.openURL, OpenURLAction { _ in .discarded }),
                size: size
            ) { view in
                /// 今の画面の要素が、板の中に重ならずに並び、文が欄の中で切れていないことを確かめ、文の欄・「アプリで入力」・候補の列 (読みがある時だけ)・failureMessage の文 (渡した時だけ) の範囲を返す
                @MainActor @discardableResult func expectFits(failureMessage: String.LocalizationValue? = nil) async throws -> [CGRect] {
                    let saveFrame = try #require(element(keyboardView: view, key: "Save")).accessibilityFrame
                    let topKeyFrame = try #require(element(keyboardView: view, key: input.layout == .kana ? "か" : "q")).accessibilityFrame
                    #expect(saveFrame.minY >= -0.5)
                    #expect(try #require(element(keyboardView: view, key: input.layout == .kana ? "わ" : "space")).accessibilityFrame.maxY <= size.height + 0.5)
                    var middleFrames = [
                        try #require(accessibilityElements(element: view) { _ in true }.first { $0.isAccessibilityElement && ($0.accessibilityLabel ?? "").isEmpty && ($0.accessibilityValue ?? "") == input.text + input.reading }).accessibilityFrame,
                        try #require(element(keyboardView: view, key: "Enter in the app")).accessibilityFrame,
                    ]
                    if !input.reading.isEmpty {
                        // 横に送って見る候補の列。候補の要素が出た後に中身の幅が決まることがあるため、決まるまで待つ
                        try await wait { !scrollViews(view: view, isVertical: false).isEmpty }
                        let candidatesView = try #require(scrollViews(view: view, isVertical: false).first)
                        #expect(candidatesView.bounds.width >= poppoMinimumTapSize)
                        middleFrames.append(UIAccessibility.convertToScreenCoordinates(candidatesView.bounds, in: candidatesView))
                    }
                    if let failureMessage {
                        middleFrames.append(try #require(element(keyboardView: view, key: failureMessage)).accessibilityFrame)
                    }
                    for middleFrame in middleFrames {
                        #expect(middleFrame.width > 0 && middleFrame.height > 0)
                        #expect(middleFrame.minY >= saveFrame.maxY - 0.5)
                        #expect(middleFrame.maxY <= topKeyFrame.minY + 0.5)
                        #expect(middleFrame.minX >= -0.5)
                        #expect(middleFrame.maxX <= size.width + 0.5)
                    }
                    for (index, middleFrame) in middleFrames.enumerated() {
                        for otherFrame in middleFrames[(index + 1)...] {
                            // 0.5: 端数の誤差
                            #expect(!middleFrame.insetBy(dx: 0.5, dy: 0.5).intersects(otherFrame), "\(middleFrames)")
                        }
                    }
                    if input.text.count > 1 {
                        // 末尾まで送られている。1: 端数の誤差
                        try await wait {
                            scrollViews(view: view, isVertical: true).first.map { abs($0.contentSize.height - $0.bounds.maxY) < 1 } == true
                        }
                    } else {
                        // 上下に送れる (中身が枠より高い) 欄が無い = 1 行の文か書き方の例が、欄の中に全部出ている
                        #expect(scrollViews(view: view, isVertical: true).isEmpty)
                    }
                    return middleFrames
                }
                try await wait { element(keyboardView: view, key: input.reading.isEmpty ? "Save" : "傘") != nil }
                let frames = try await expectFits()
                if panelSize.height == keyboardPanelHeightRange.lowerBound, input.reading.isEmpty {
                    // 8: 1 段の並べ方の間隔。候補が無い間は、文の欄が「アプリで入力」のすぐ左まで広がる
                    #expect(frames[1].minX - frames[0].maxX <= 8.5)
                }
                if panelSize.height == 370, !input.reading.isEmpty {
                    // 「アプリで入力」が文の欄の右に、候補がその下の段に並ぶ
                    #expect(frames[1].minX >= frames[0].maxX)
                    #expect(frames[2].minY >= max(frames[0].maxY, frames[1].maxY))
                }
                try await press(keyboardView: view, key: "Save")
                try await wait { element(keyboardView: view, key: "Couldn't save. Try again") != nil }
                try await expectFits(failureMessage: "Couldn't save. Try again")
                canSave = true
                try await press(keyboardView: view, key: "Enter in the app")
                try await wait { element(keyboardView: view, key: "Saved, but couldn't open the app") != nil }
                try await expectFits(failureMessage: "Saved, but couldn't open the app")
            }
        }
    }
}

/// 「アプリで入力」を押すと、確定していない読みも、ひらがなのまま続けた文で保存してから本体アプリを開き、画面が閉じること
@Test(.timeLimit(.minutes(1))) func keyboardReplyGuidanceEditorSavesReadingBeforeOpeningApp() async throws {
    var savedReplyGuidances: [String] = []
    var openedURLs: [URL] = []
    var closeCount = 0
    let chatID = UUID()
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardReplyGuidanceEditorView(
                draft: KeyboardReplyGuidanceDraft(chatID: chatID, input: KeyboardTextInput(text: "敬語で", reading: "みじかく", isShifted: false, layout: .kana)),
                chatTitle: "Mika", needsInputModeSwitchKey: false, onSwitchKeyboard: {},
                onSave: { replyGuidance in
                    savedReplyGuidances.append(replyGuidance)
                    return true
                },
                onClose: { closeCount += 1 }
            )
            .environment(
                \.openURL,
                OpenURLAction { url in
                    openedURLs.append(url)
                    return .handled
                }),
            // 375: いちばん幅の狭い iPhone (iPhone SE) の画面の幅 (pt)
            size: CGSize(width: 375, height: keyboardPanelHeight)
        ) { view in
            try await press(keyboardView: view, key: "Enter in the app")
            try await wait { closeCount == 1 }
        }
    }
    #expect(savedReplyGuidances == ["敬語でみじかく"])
    #expect(openedURLs == [replyGuidanceURL(chatID: chatID)])
}

/// 履歴の場所も共有の場所も使わない、本物の取り込みの状態を作って返す (画面が環境から受け取る値として渡す)
private func makeScreenCaptureControllerWithoutFiles() -> ScreenCaptureController {
    makeOnDeviceScreenCaptureController(
        latestReadingFileURL: nil,
        keyboardCaptureStatusFileURL: nil,
        keyboardChatsFileURL: nil,
        keyboardScreensDirectoryURL: nil,
        captureScreensDirectoryURL: nil,
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: nil
    )
}

/// 空の履歴の場所を作り、名前が「Mika」で返信の指示が replyGuidance のチャットを 1 つ足して、場所とチャットの id を返す
private func makeReadingHistoryWithChat(replyGuidance: String) throws -> (directoryURL: URL, chatID: UUID) {
    let directoryURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    try changeChatReplyGuidance(
        chatID: chatID, replyGuidance: replyGuidance, changedAt: Date(timeIntervalSinceReferenceDate: 500), directoryURL: directoryURL)
    return (directoryURL, chatID)
}

/// alert の題が key の操作を実行して alert を閉じる。UIAlertAction を実行する公開の API が無いため、テストの中だけで、操作が持つ処理を名前で取り出して呼ぶ
private func performAlertAction(alertController: UIAlertController, key: String.LocalizationValue) throws {
    let action = try #require(alertController.actions.first { $0.title == String(localized: key, bundle: .main) })
    unsafeBitCast(try #require(action.value(forKey: "handler")) as AnyObject, to: (@convention(block) (UIAlertAction) -> Void).self)(action)
    alertController.dismiss(animated: false)
}

/// スクリーンショットから読む画面は、画面の上部から読んだ名前に当たるチャットに書いてある返信の指示を、読み取りの処理に渡すこと
@Test(.timeLimit(.minutes(1))) func chatReadingViewPassesChatReplyGuidanceToReading() async throws {
    let directoryURL = try makeReadingHistoryWithChat(replyGuidance: "Keep it short").directoryURL
    var passedReplyGuidances: [String?] = []
    try await withDisplayedView(
        rootView: NavigationStack {
            ChatReadingView(
                screenshot: nil,
                recognizeTextLines: {
                    [
                        RecognizedTextLine(text: "Mika", boundingBox: CGRect(x: 0.3, y: 0.08, width: 0.4, height: 0.02)),
                        RecognizedTextLine(text: "Are you free today?", boundingBox: CGRect(x: 0.05, y: 0.4, width: 0.5, height: 0.02)),
                    ]
                },
                readChatContent: { _, _, _, replyGuidance in
                    passedReplyGuidances.append(replyGuidance)
                    return ([TranslatedMessage(originalText: "Are you free today?", translatedText: "今日空いてる?")], [])
                },
                screenImage: nil,
                loadScreenImageFileImage: nil,
                readingHistoryDirectoryURL: { directoryURL }
            )
        }
        .environment(makeScreenCaptureControllerWithoutFiles()),
        size: CGSize(width: 375, height: 667)
    ) { _ in
        try await wait { !passedReplyGuidances.isEmpty }
    }
    #expect(passedReplyGuidances == ["Keep it short"])
}

/// チャットの画面の右上のメニューの「返信の指示」を押すと、今の指示が入った欄が出て、書き換えて「保存」を押すと、前後の空白を除いた指示がチャットに入り、
/// キーボードが読む一覧にもすぐ入ること
@Test(.timeLimit(.minutes(1))) func readingMomentMenuSavesReplyGuidance() async throws {
    let (directoryURL, chatID) = try makeReadingHistoryWithChat(replyGuidance: "Keep it short")
    let keyboardChatsFileURL = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: NavigationStack {
                ReadingMomentPagesView(
                    chatID: chatID,
                    firstReadingMomentID: nil,
                    onChangeReadingHistory: nil,
                    keyboardChatsFileURL: { keyboardChatsFileURL },
                    directoryURL: directoryURL
                )
            }
            .environment(makeScreenCaptureControllerWithoutFiles()),
            size: CGSize(width: 375, height: 667)
        ) { view in
            let window = try #require(view.window)
            try await wait { navigationBarMenuButton(view: window) != nil }
            try await openMenuAndPerformAction(button: try #require(navigationBarMenuButton(view: window)), key: "Notes for replies")
            try await wait { (window.rootViewController?.presentedViewController as? UIAlertController)?.textFields?.first != nil }
            let alertController = try #require(window.rootViewController?.presentedViewController as? UIAlertController)
            let textField = try #require(alertController.textFields?.first)
            #expect(textField.text == "Keep it short")
            textField.text = " Be polite "
            textField.sendActions(for: .editingChanged)
            try performAlertAction(alertController: alertController, key: "Save")
            try await wait { loadChats(directoryURL: directoryURL).first?.replyGuidance != "Keep it short" }
        }
    }
    #expect(loadChats(directoryURL: directoryURL).map(\.replyGuidance) == ["Be polite"])
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).map(\.replyGuidance) == ["Be polite"])
}

/// 返信の指示を書く画面の見出しの読み上げは、見出しと名前を分けて並べても、「「チャットの名前」の返信の指示」の 1 つの文であること
@MainActor @Test(.timeLimit(.minutes(1))) func keyboardReplyGuidanceEditorHeadingIsReadAsOneSentence() async throws {
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardReplyGuidanceEditorView(
                draft: KeyboardReplyGuidanceDraft(chatID: UUID(), input: KeyboardTextInput(text: "", isShifted: false, layout: .kana)),
                chatTitle: "Mika", needsInputModeSwitchKey: false, onSwitchKeyboard: {}, onSave: { _ in false }, onClose: {}),
            size: CGSize(width: 393, height: keyboardPanelHeight)
        ) { view in
            try await wait {
                !accessibilityElements(element: view, label: String(localized: "Notes for replies in '\("Mika")'", bundle: .main)).isEmpty
            }
            #expect(accessibilityElements(element: view, label: String(localized: "Notes for replies", bundle: .main)).isEmpty)
        }
    }
}
