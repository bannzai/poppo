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

/// element とその中の読み上げの要素から、読み上げの文 (accessibilityLabel) が label のものをすべて返す
private func accessibilityElements(element: NSObject, label: String) -> [NSObject] {
    // ?? []: 中に要素の無いものは、自分だけを調べる
    (element.accessibilityLabel == label ? [element] : [])
        + ((element.accessibilityElements ?? []).compactMap { $0 as? NSObject } + ((element as? UIView)?.subviews ?? []))
        .flatMap { accessibilityElements(element: $0, label: label) }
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

/// element とその中の読み上げの要素から、読み上げの文 (accessibilityLabel) が labelSuffix で終わるものをすべて返す
private func accessibilityElements(element: NSObject, labelSuffix: String) -> [NSObject] {
    // ?? false: 読み上げの文の無い要素は当たらない。?? []: 中に要素の無いものは、自分だけを調べる
    ((element.accessibilityLabel?.hasSuffix(labelSuffix) ?? false) ? [element] : [])
        + ((element.accessibilityElements ?? []).compactMap { $0 as? NSObject } + ((element as? UIView)?.subviews ?? []))
        .flatMap { accessibilityElements(element: $0, labelSuffix: labelSuffix) }
}

/// keyboardView で今見えている画面の、読み上げの文が (画面と同じ Bundle の訳で) key で終わるボタンを返す。無い時は nil。
/// 終わりで比べるのは、待っている印のあるボタンの読み上げの文が、印の文 (「進行中」など) を前に付けた文になるため
/// (2026-12-31 に iOS 27.0 の simulator で、作っている間のボタンの文が「進行中、Writing replies」になることを確かめた)
private func shownButton(keyboardView: UIView, key: String.LocalizationValue) -> NSObject? {
    accessibilityElements(element: keyboardView, labelSuffix: String(localized: key, bundle: .main)).first {
        isInShownPage(screenFrame: $0.accessibilityFrame, keyboardView: keyboardView)
    }
}

/// keyboardView で今見えている画面の「返信を書く」が出るのを待って押す
private func pressWriteReply(keyboardView: UIView) async throws {
    try await wait { shownWriteReplyButton(keyboardView: keyboardView) != nil }
    #expect(try #require(shownWriteReplyButton(keyboardView: keyboardView)).accessibilityActivate())
}

/// 取り込み中で、残した画面が 2 枚ある (番号 1 と 2) キーボードの画面を出して operation を呼ぶ。onRequestTranslation は「返信を書く」で呼ぶ処理
/// (本体アプリへ頼みを送れたかを返す)。高さの選択は、テストごとの UserDefaults に置く (ほかのテストと共有しない)
private func withTwoScreenKeyboardView(onRequestTranslation: @escaping () -> Bool, operation: (UIView) async throws -> Void) async throws {
    let directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directoryURL) }
    try JSONEncoder().encode([KeyboardScreen(number: 1, capturedAt: Date()), KeyboardScreen(number: 2, capturedAt: Date())])
        .write(to: keyboardScreensListFileURL(directoryURL: directoryURL))
    let keyboardCaptureStatusFileURL = directoryURL.appendingPathComponent("keyboard-capture-status.json")
    try save(
        keyboardCaptureStatus: KeyboardCaptureStatus(
            captureStartedAt: Date(),
            // 本体アプリが、どの頼みも受け取ったことにする (遠い先の時刻の頼みの番号は、テストが送るどの頼みの番号よりも大きい): 受け取っていない頼みは
            // 5 秒で「届いていない」に替わって、作っている状態が終わる。受け取った頼みは、60 秒まで作っている状態が続き、その間のボタンを確かめられる。
            // 送れなかった頼みは、受け取ったかを見ない
            receivedTranslationRequestNumber: translationRequestNumber(date: .distantFuture),
            handledTranslationRequestNumber: nil,
            handledTranslationRequestFailure: nil
        ),
        fileURL: keyboardCaptureStatusFileURL
    )
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardView(
                systemState: KeyboardSystemState(),
                onSwitchKeyboard: {},
                onDismissKeyboard: {},
                latestReadingFileURL: nil,
                keyboardCaptureStatusFileURL: keyboardCaptureStatusFileURL,
                keyboardChatsFileURL: nil,
                keyboardScreensDirectoryURL: directoryURL,
                keyboardReplyGuidanceRequestsDirectoryURL: nil,
                hasFullAccess: { true },
                onInsertText: { _ in },
                onRequestTranslation: { _, _, _ in onRequestTranslation() },
                onRequestScreenTranslationOverlay: { _ in false },
                onRequestScreenCropRange: { _, _, _ in false },
                onTranslationOutcome: { _ in },
                onSaveReplyGuidance: { _, _ in false }
            )
            .defaultAppStorage(try #require(UserDefaults(suiteName: "poppo-tests-\(UUID().uuidString)"))),
            // 393: iPhone 16 の画面の幅 (pt)。画像がこの幅いっぱいに出て、中身がキーボードの高さに収まらず、下へ送る余地ができる
            size: CGSize(width: 393, height: keyboardPanelHeight),
            operation: operation
        )
    }
}

/// keyboardView の横に送る UIScrollView を、指で送ったように 2 枚目の画面へ送り、見えている画面が firstPageScrollView のものから替わるのを待つ
private func scrollToSecondPage(keyboardView: UIView, firstPageScrollView: UIScrollView) async throws {
    let pagerScrollView = try #require(scrollViews(view: keyboardView, isVertical: false).first)
    // 指で送ったことを delegate に知らせる: 位置を変えるだけでは、SwiftUI の scrollPosition が見ている画面の番号を更新しない (iOS 27 の simulator で確かめた)
    pagerScrollView.delegate?.scrollViewWillBeginDragging?(pagerScrollView)
    pagerScrollView.setContentOffset(CGPoint(x: pagerScrollView.bounds.width, y: 0), animated: false)
    pagerScrollView.delegate?.scrollViewDidEndDragging?(pagerScrollView, willDecelerate: false)
    // ?? false: 真ん中に画面が無い間 (横に送っている途中) は、まだ替わっていないとして待つ
    try await wait { shownPageScrollView(keyboardView: keyboardView).map { $0 !== firstPageScrollView } ?? false }
}

/// 画面 A で「返信を書く」を押して頼みを送れなかった後、画面 B に移ってもう一度押して同じく送れなかった時に、画面 B が下の端まで自動で送られること。
/// 画面 B に移っただけでは送られないこと
@Test(.timeLimit(.minutes(1))) func keyboardScreenIsScrolledToReplyResultWhenRequestIsNotSentAgainOnAnotherScreen() async throws {
    var requestCount = 0
    try await withTwoScreenKeyboardView(
        onRequestTranslation: {
            requestCount += 1
            return false
        },
        operation: { view in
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
/// 画面 B のボタンは押せて、押すと 2 つ目の頼みが送られること。
/// 画面 B のボタンは、横へ送らずに、読み上げの要素から直接押す: このテストの送り方 (位置を書き換えて delegate に知らせる) では、待っている印が動いている間、
/// 横の位置が 1 枚目に戻った (2026-12-31 に iOS 27.0 の simulator で確かめた。指で送った時にも戻るかは、simulator では作っている状態を保てず、確かめていない)
@Test(.timeLimit(.minutes(1))) func keyboardWriteReplyCanBePressedOnAnotherScreenWhileWriting() async throws {
    var requestCount = 0
    try await withTwoScreenKeyboardView(
        onRequestTranslation: {
            requestCount += 1
            return true
        },
        operation: { view in
            try await wait { shownPageScrollView(keyboardView: view) != nil }
            try await pressWriteReply(keyboardView: view)
            // 作っている間は、文が「返信を作っています」に替わり、押せない印 (notEnabled) が付く
            try await wait { shownButton(keyboardView: view, key: "Writing replies")?.accessibilityTraits.contains(.notEnabled) == true }
            #expect(requestCount == 1)

            // 見えていない方の画面 (画面 B) の「返信を書く」
            let otherPageButton = try #require(
                accessibilityElements(element: view, label: String(localized: "Write a reply", bundle: .main)).first {
                    !isInShownPage(screenFrame: $0.accessibilityFrame, keyboardView: view)
                })
            #expect(!otherPageButton.accessibilityTraits.contains(.notEnabled))
            #expect(otherPageButton.accessibilityActivate())
            try await wait { requestCount == 2 }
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
/// hasFullAccess はフルアクセスがあるか、pendingRequests は本体アプリがまだ扱っていない返信の指示の頼み、onDismissKeyboard は閉じるボタンで呼ぶ処理、onSaveReplyGuidance は「保存」で、キーボードが頼みを読むディレクトリの場所を添えて呼ぶ処理。選んだチャットは、キーボードが読む UserDefaults に置き、終わったら元に戻す
private func withKeyboardView(
    chat: KeyboardChat,
    selectedChatID: UUID?,
    hasFullAccess: Bool,
    pendingRequests: [KeyboardReplyGuidanceRequest],
    onDismissKeyboard: @escaping () -> Void,
    onSaveReplyGuidance: @escaping (_ requestsDirectoryURL: URL, _ chatID: UUID, _ replyGuidance: String) -> Bool,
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
    let previousSelectedChatIDText = UserDefaults.standard.string(forKey: keyboardSelectedChatIDUserDefaultsKey)
    // ?? "": 選んでいない時は、キーボードが選んでいない時に置く空の文にする
    UserDefaults.standard.set(selectedChatID?.uuidString ?? "", forKey: keyboardSelectedChatIDUserDefaultsKey)
    defer { UserDefaults.standard.set(previousSelectedChatIDText, forKey: keyboardSelectedChatIDUserDefaultsKey) }
    try await withAccessibilityAutomation {
        try await withDisplayedView(
            rootView: KeyboardView(
                systemState: KeyboardSystemState(),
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
            ),
            // 393: iPhone 16 の画面の幅 (pt)
            size: CGSize(width: 393, height: keyboardPanelHeight),
            operation: operation
        )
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

/// チャットを選んでいない時と、フルアクセスが無い時 (取り込み中でない時を含む) は、返信の指示を書くボタンが出ないこと (チャットのアイコンは出ている)
@Test(.timeLimit(.minutes(1)), arguments: [(false, true), (true, false)])
func keyboardReplyGuidanceButtonIsHiddenWithoutSelectedChatOrFullAccess(selectsChat: Bool, hasFullAccess: Bool) async throws {
    let chat = KeyboardChat(id: UUID(), title: "Mika", icon: nil)
    try await withKeyboardView(
        chat: chat, selectedChatID: selectsChat ? chat.id : nil, hasFullAccess: hasFullAccess, pendingRequests: [], onDismissKeyboard: {}, onSaveReplyGuidance: { _, _, _ in false },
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
        chat: KeyboardChat(id: UUID(), title: "Mika", icon: nil), selectedChatID: nil, hasFullAccess: true, pendingRequests: [],
        onDismissKeyboard: { dismissCount += 1 }, onSaveReplyGuidance: { _, _, _ in false },
        operation: { view in
            try await press(keyboardView: view, key: "Hide the keyboard")
            #expect(dismissCount == 1)
        })
}
