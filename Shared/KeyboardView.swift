import SwiftUI

/// キーボードに表示する画面。本体アプリが取り込み中に残した画面を 1 枚ずつ大きく出し、「返信を書く」で、見ている画面の返信案を本体アプリに頼み、
/// 本体アプリが保存した読み取り結果の返信案を出して、タップで入力させる。上の段に、本体アプリが置いたチャットの一覧のアイコンを並べ、選んだチャットを頼みに添える
struct KeyboardView: View {
    /// キーボード拡張がシステムから読む値。画面の高さは板の高さを決めるのに、切り替えるキーの要否はキーを出すかに使う
    let systemState: KeyboardSystemState
    /// 返信の指示を書く画面を出しているかの状態。キーボードの画面が作り直されても引き継げるよう、外から渡す
    let replyGuidanceEditing: KeyboardReplyGuidanceEditing
    /// 切り替えるキーを押した時に呼ぶ処理。次のキーボードへ切り替える
    let onSwitchKeyboard: () -> Void
    /// キーボードを閉じるボタンを押した時に呼ぶ処理
    let onDismissKeyboard: () -> Void
    /// 読み取り結果を置くファイルの場所。App Group を使えない時は nil
    let latestReadingFileURL: URL?
    /// 本体アプリが置く、取り込みと翻訳の頼みの状態のファイルの場所。App Group を使えない時は nil
    let keyboardCaptureStatusFileURL: URL?
    /// 本体アプリが置く、上の段に並べるチャットの一覧のファイルの場所。App Group を使えない時は nil
    let keyboardChatsFileURL: URL?
    /// 本体アプリが置く、残した画面の画像と一覧のディレクトリの場所。App Group を使えない時は nil
    let keyboardScreensDirectoryURL: URL?
    /// キーボードが書く、返信の指示の頼みのディレクトリの場所。App Group を使えない時は nil
    let keyboardReplyGuidanceRequestsDirectoryURL: URL?
    /// キーボードが今フルアクセスを許可されているかを返す処理。許可されていない間は、「返信を書く」を押せず、設定で許可する案内を出す。
    /// 画面を作った後に設定で変わった値にも追従させるため、値ではなく処理で受け取り、表示を更新するたびに呼ぶ
    let hasFullAccess: () -> Bool
    /// 返信案をタップした時に、入力欄へ入れる文を渡して呼ぶ
    let onInsertText: (String) -> Void
    /// 「返信を書く」を押した時に、押した時刻と、選ばれているチャットの識別子 (選ばれていない時は nil) と、返信を書く画面を表す値
    /// (keyboardScreenSelectionState(screens:selectedNumbers:)) を渡して呼ぶ処理。
    /// 本体アプリにその画面の翻訳と返信案を頼み、頼めた時に true を返す
    let onRequestTranslation: (_ requestedAt: Date, _ selectedChatID: UUID?, _ screenSelectionState: UInt64) -> Bool
    /// 画面の画像をタップして訳文を重ねるよう求めた時に、その画面の番号を渡して呼ぶ処理。
    /// 本体アプリに、訳文を重ねた画像を頼み、頼めた時に true を返す
    let onRequestScreenTranslationOverlay: (_ screenNumber: UInt32) -> Bool
    /// 画面の訳す範囲を利用者が動かし終えた時に、画面の番号と、動かした後の範囲の端 (画面の高さを 1 とした位置) を渡して呼ぶ処理。
    /// 本体アプリに知らせ、知らせられた時に true を返す
    let onRequestScreenCropRange: (_ screenNumber: UInt32, _ topEdge: Double, _ bottomEdge: Double) -> Bool
    /// 最後に頼んだ頼みの結果として見たもの (keyboardTranslationOutcome(translationState:pendingRequestNumber:handledRequestNumber:hasLatestReading:)) が
    /// 決まった時と変わった時に、頼みの番号と見たものを載せた状態の値 (keyboardTranslationOutcomeState(requestNumber:outcome:)) を渡して呼ぶ処理。
    /// 本体アプリに知らせて、診断の記録に残させる
    let onTranslationOutcome: (_ outcomeState: UInt64) -> Void
    /// キーボードの中で返信の指示を書いて「保存」か「アプリで入力」を押した時に、チャットの識別子と、書いた文を渡して呼ぶ処理。
    /// 本体アプリへ渡す頼みを書いて知らせ、頼みを書けた時に true を返す
    let onSaveReplyGuidance: (_ chatID: UUID, _ replyGuidance: String) -> Bool
    /// 最後に頼んだ翻訳の頼みの番号と、頼んだ時刻と、本体アプリへ送れたか。頼んでいない時は nil
    @State private var pendingTranslationRequest: (number: UInt64, requestedAt: Date, isSent: Bool)?
    /// 選んだチャットの識別子 (UUID の文字列)。キーボードを開き直しても選んだままにするため、キーボード拡張の自分の UserDefaults に置く
    /// (本体アプリと共有する場所ではない。フルアクセス無しのキーボードは共有する場所へ書けないため)。
    /// フルアクセス無しでも自分の領域は使える (「No access to the file system apart from the keyboard's own sandbox container, and read-only access to
    /// the containing app's shared containers」 https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard )。
    /// 同じ文書に UserDefaults の記述は無く、フルアクセス無しの実機で、開き直した後も残るかは未確認。残らない時は、選んでいない状態に戻る
    // 既定の空文字は、まだ選んでいないことを表す (どのチャットの識別子とも一致しない)
    @AppStorage(keyboardSelectedChatIDUserDefaultsKey) private var selectedChatIDText = ""
    /// 板を高くしているか。利用者が上の段のボタンで切り替え、キーボードを出し直しても残るよう、キーボード自身の UserDefaults に置く
    // false: 選ぶ前は、入力欄と発言が上に多く残る、低い方の高さにする
    @AppStorage(keyboardPanelIsExpandedUserDefaultsKey) private var isPanelExpanded = false
    /// キーボードの中で返信の指示を保存できた回数。変わると、チャットの一覧とまだ扱われていない頼みをすぐ読み直す
    /// (保存した直後にもう一度書く画面を開いた時に、保存した指示から書き始めるため)
    @State private var replyGuidanceSaveCount = 0

    var body: some View {
        // 1 秒ごと: キーボードを開いている間に本体アプリが読み取り結果と状態を書き換えた時と、フルアクセスの許可が変わった時に、開き直さなくても追従させるため。
        // 「何分前の内容か」の表示もこの間隔で進む
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            // 保存した回数を読んでおく: 保存した直後に、次の 1 秒ごとの更新を待たずに、下の一覧と頼みを読み直すため (回数が変わると、この中身を作り直す)
            let _ = replyGuidanceSaveCount
            let chats = loadKeyboardChatsApplyingReplyGuidanceRequests(
                requestsDirectoryURL: keyboardReplyGuidanceRequestsDirectoryURL, chatsFileURL: keyboardChatsFileURL)
            // 一覧を読めない時は空: 画面を出さず、本体アプリは最後に受け取った映像を読む
            let screens =
                keyboardScreensDirectoryURL.map { keyboardScreensWithinLifetime(screens: loadKeyboardScreens(directoryURL: $0), now: timeline.date) } ?? []
            let captureStatus = keyboardCaptureStatusFileURL.flatMap { loadKeyboardCaptureStatus(fileURL: $0) }
            let latestReading = latestReadingFileURL.flatMap { loadLatestReading(fileURL: $0) }
            let translationState = keyboardTranslationState(
                captureStatus: captureStatus,
                hasFullAccess: hasFullAccess(),
                pendingRequest: pendingTranslationRequest,
                now: timeline.date
            )
            KeyboardPanelView(
                screenHeight: systemState.screenHeight,
                chats: chats,
                selectedChatID: keyboardSelectedChatID(chats: chats, selectedChatIDText: selectedChatIDText),
                // 選ばれていない状態に戻す時は、既定と同じ空文字を置く
                onSelectChat: { selectedChatIDText = $0?.uuidString ?? "" },
                canEditReplyGuidance: hasFullAccess(),
                replyGuidanceEditing: replyGuidanceEditing,
                onSaveReplyGuidance: { chatID, replyGuidance in
                    guard onSaveReplyGuidance(chatID, replyGuidance) else {
                        return false
                    }
                    replyGuidanceSaveCount += 1
                    return true
                },
                screens: screens,
                // 場所が無い時は screens も空で、出す画面が無い
                loadLargeScreenImage: { screenNumber in
                    keyboardScreensDirectoryURL.flatMap {
                        UIImage(contentsOfFile: keyboardScreenLargeImageFileURL(directoryURL: $0, number: screenNumber).path)
                    }
                },
                // 場所が無い時は screens も空で、出す画面が無い
                loadScreenTranslationOverlay: { screenNumber in
                    (
                        keyboardScreensDirectoryURL.flatMap { loadKeyboardScreenTranslatedImage(directoryURL: $0, number: screenNumber) },
                        keyboardScreensDirectoryURL.flatMap { loadKeyboardScreenTranslationFailure(directoryURL: $0, number: screenNumber) }
                    )
                },
                onRequestScreenTranslationOverlay: onRequestScreenTranslationOverlay,
                // 場所が無い時は screens も空で、出す画面が無い
                loadScreenCropRange: { screenNumber in
                    keyboardScreensDirectoryURL.flatMap { loadKeyboardScreenCropRange(directoryURL: $0, number: screenNumber) }
                },
                onRequestScreenCropRange: onRequestScreenCropRange,
                latestReading: latestReading,
                translationState: translationState,
                // ?? false: このキーボードがまだ頼んでいない時は、扱い終えた頼みは自分の頼みではない
                isLastHandledRequestOwn: pendingTranslationRequest.map { captureStatus?.handledTranslationRequestNumber == $0.number } ?? false,
                now: timeline.date,
                needsInputModeSwitchKey: systemState.needsInputModeSwitchKey,
                onSwitchKeyboard: onSwitchKeyboard,
                onDismissKeyboard: onDismissKeyboard,
                isPanelExpanded: isPanelExpanded,
                onTogglePanelExpanded: { isPanelExpanded.toggle() },
                onInsertText: onInsertText,
                onRequestTranslation: { screenNumber in
                    let requestedAt = Date()
                    pendingTranslationRequest = (
                        translationRequestNumber(date: requestedAt),
                        requestedAt,
                        onRequestTranslation(
                            requestedAt,
                            keyboardSelectedChatID(chats: chats, selectedChatIDText: selectedChatIDText),
                            keyboardReplyScreenSelectionState(screens: screens, screenNumber: screenNumber)
                        )
                    )
                },
                showsRepliesWhenOpened: false
            )
            .onChange(
                of: pendingTranslationRequest.flatMap { pendingRequest in
                    keyboardTranslationOutcome(
                        translationState: translationState,
                        pendingRequest: (pendingRequest.number, pendingRequest.requestedAt),
                        captureStatus: captureStatus,
                        hasLatestReading: latestReading != nil
                    ).map { keyboardTranslationOutcomeState(requestNumber: pendingRequest.number, outcome: $0) }
                }
            ) { _, outcomeState in
                if let outcomeState {
                    onTranslationOutcome(outcomeState)
                }
            }
        }
    }
}

/// 選んだチャットの識別子を、キーボード拡張の UserDefaults に置く時の key
let keyboardSelectedChatIDUserDefaultsKey = "keyboardSelectedChatID"

/// 板を高くしているかを置く、キーボード拡張自身の UserDefaults のキー
let keyboardPanelIsExpandedUserDefaultsKey = "keyboardPanelIsExpanded"

/// キーボードで選ばれているチャットの識別子を返す。selectedChatIDText は、キーボードが覚えておいた識別子 (UUID の文字列。選んでいない時は空文字)。
/// 選んでいない時と、選んだ後に一覧 (chats) から消えたチャットを覚えている時は、選ばれていないものとして nil を返す
nonisolated func keyboardSelectedChatID(chats: [KeyboardChat], selectedChatIDText: String) -> UUID? {
    chats.first { $0.id.uuidString == selectedChatIDText }?.id
}

/// チャットの並びのチャット (tappedChatID) を押した後に選ばれているチャットの識別子を返す。selectedChatID は押す前に選ばれていたチャット (選ばれていない時は nil)。
/// 選ばれているチャットをもう一度押した時は、選ばれていない状態 (nil) に戻す
nonisolated func keyboardChatIDSelectedByTap(tappedChatID: UUID, selectedChatID: UUID?) -> UUID? {
    tappedChatID == selectedChatID ? nil : tappedChatID
}

/// キーボードの板。中身 (KeyboardContentView) を、キーボードの高さと地の形にして出す。
/// キーボード拡張 (KeyboardView) と、本体アプリの開発用の通しの再現 (Poppo/Debug/DebugClosedLoopSession.swift。キーボードが映った画面を作る) が同じ見た目を使うため、
/// チャットの一覧・残した画面・読み取り結果・今の時刻を外から渡す形で分けてある
struct KeyboardPanelView: View {
    /// キーボードを出している画面の高さ (pt)。板の高さを決めるのに使う。画面がまだ分からない時は nil
    let screenHeight: CGFloat?
    /// 上の段に並べるチャット。空の時は並びを出さない
    let chats: [KeyboardChat]
    /// 選ばれているチャットの識別子。選ばれていない時は nil
    let selectedChatID: UUID?
    /// チャットを押した時に、選ぶチャットの識別子 (選ばれているチャットを押して外す時は nil) を渡して呼ぶ
    let onSelectChat: (UUID?) -> Void
    /// 返信の指示を書けるか (フルアクセスがあるか)。無い時は、本体アプリへ渡す頼みを共有する場所に書けないため、書くボタンを出さない
    /// (出典は KeyboardReplyGuidanceRequest。取り込み中かどうかには関わらない)
    let canEditReplyGuidance: Bool
    /// 返信の指示を書く画面を出しているかの状態。書くボタンを押すと、選んだチャットの指示から書き始める
    let replyGuidanceEditing: KeyboardReplyGuidanceEditing
    /// キーボードの中で返信の指示を書いて「保存」か「アプリで入力」を押した時に、チャットの識別子と、書いた文を渡して呼ぶ処理。頼みを書けた時に true を返す
    let onSaveReplyGuidance: (_ chatID: UUID, _ replyGuidance: String) -> Bool
    /// 出す画面 (古い順)。空の時は案内の文を出す
    let screens: [KeyboardScreen]
    /// 画面の番号を渡して呼び、大きく出す画像を受け取る処理。画像を読めない時は nil
    let loadLargeScreenImage: (UInt32) -> UIImage?
    /// 画面の番号を渡して呼び、本体アプリが作った、文字に訳文を重ねた画像とそれが書かれた時刻 (まだ無い・読めない時は nil) と、
    /// 作れなかった理由とそれが書かれた時刻 (本体アプリが書いていない時は nil) を受け取る処理
    let loadScreenTranslationOverlay: (UInt32) -> (image: (image: UIImage, writtenAt: Date)?, failure: (reason: KeyboardTranslationFailure, writtenAt: Date)?)
    /// 画面の画像をタップして訳文を重ねるよう求めた時に、その画面の番号を渡して呼ぶ処理。本体アプリに画像を頼み、頼めた時に true を返す
    let onRequestScreenTranslationOverlay: (UInt32) -> Bool
    /// 画面の訳す範囲 (本体アプリが書いたもの) を、画面の番号から読み込む処理。無い時は nil
    let loadScreenCropRange: (UInt32) -> KeyboardScreenCropRange?
    /// 画面の訳す範囲を利用者が動かし終えた時に、画面の番号と、動かした後の範囲の端 (画面の高さを 1 とした位置) を渡して呼ぶ処理。
    /// 本体アプリに知らせ、知らせられた時に true を返す
    let onRequestScreenCropRange: (_ screenNumber: UInt32, _ topEdge: Double, _ bottomEdge: Double) -> Bool
    /// 返信案を出す読み取り結果。保存されていない時は nil
    let latestReading: LatestReading?
    /// 翻訳の頼みの状態。「返信を書く」を押せるかと、案内・作っている間の表示を決める
    let translationState: KeyboardTranslationState
    /// 本体アプリが最後に扱い終えた頼みが、このキーボードが最後に頼んだ頼みか (頼みの番号が同じか)。
    /// いちばん新しい読み取り結果が、押した頼みで出来たものかを決める (keyboardReplyRequestAfterUpdate)
    let isLastHandledRequestOwn: Bool
    /// 今の時刻。「何分前の内容か」と、読み取り結果が古いかの判定に使う
    let now: Date
    /// システムが「次のキーボードへ切り替えるキー」の表示をキーボード側に求めているか
    let needsInputModeSwitchKey: Bool
    /// 切り替えるキーを押した時に呼ぶ処理
    let onSwitchKeyboard: () -> Void
    /// キーボードを閉じるボタンを押した時に呼ぶ処理
    let onDismissKeyboard: () -> Void
    /// 板を高くしているか (利用者が、上の段の高さを切り替えるボタンで選ぶ)
    let isPanelExpanded: Bool
    /// 高さを切り替えるボタンを押した時に呼ぶ処理
    let onTogglePanelExpanded: () -> Void
    /// 返信案をタップした時に、入力欄へ入れる文を渡して呼ぶ
    let onInsertText: (String) -> Void
    /// 「返信を書く」を押した時に、返信を書く画面の番号 (画面が 1 枚も無い時は nil) を渡して呼ぶ処理
    let onRequestTranslation: (UInt32?) -> Void
    /// 板を出した時から、返信案を重ねて出しておくか (本体アプリの通しの再現が、返信案の出た板を描くために true にする。キーボードは false)
    let showsRepliesWhenOpened: Bool

    var body: some View {
        KeyboardContentView(
            chats: chats,
            selectedChatID: selectedChatID,
            onSelectChat: onSelectChat,
            canEditReplyGuidance: canEditReplyGuidance,
            replyGuidanceEditing: replyGuidanceEditing,
            onSaveReplyGuidance: onSaveReplyGuidance,
            screens: screens,
            loadLargeScreenImage: loadLargeScreenImage,
            loadScreenTranslationOverlay: loadScreenTranslationOverlay,
            onRequestScreenTranslationOverlay: onRequestScreenTranslationOverlay,
            loadScreenCropRange: loadScreenCropRange,
            onRequestScreenCropRange: onRequestScreenCropRange,
            latestReading: latestReading,
            translationState: translationState,
            isLastHandledRequestOwn: isLastHandledRequestOwn,
            now: now,
            needsInputModeSwitchKey: needsInputModeSwitchKey,
            onSwitchKeyboard: onSwitchKeyboard,
            onDismissKeyboard: onDismissKeyboard,
            isPanelExpanded: isPanelExpanded,
            canTogglePanelHeight: canToggleKeyboardPanelHeight(fileURL: keyboardPanelHeightFileURL(), screenHeight: screenHeight),
            onTogglePanelExpanded: onTogglePanelExpanded,
            onInsertText: onInsertText,
            onRequestTranslation: onRequestTranslation,
            showsRepliesWhenOpened: showsRepliesWhenOpened
        )
        .frame(height: keyboardPanelHeightInUse(fileURL: keyboardPanelHeightFileURL(), screenHeight: screenHeight, isExpanded: isPanelExpanded))
        .poppoThemed()
        // 地は角を丸めた板にして、左右を少し空ける。システムが敷くキーボードの地は上の角が丸く、
        // 四角い地を端まで敷くと角からはみ出して帯に見えた (simulator の画面で確かめた)。
        // 中のカードの角に、カードまでの余白のぶんを足して、内と外の丸みをそろえる
        .background(.poppoBackground, in: .rect(cornerRadius: poppoCardCornerRadius + keyboardContentVerticalPadding))
        // 板の上の端に、本体アプリが取り込んだ画面の中からこのキーボードを見つけるための印を描く
        .overlay(alignment: .top) {
            GeometryReader { proxy in
                KeyboardMarkerView()
                    .frame(width: proxy.size.width * keyboardMarkerWidthRatio, height: keyboardMarkerHeight)
                    .position(x: proxy.size.width / 2, y: keyboardMarkerTopPadding + keyboardMarkerHeight / 2)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// キーボードの板の上の端に描く印の、明るい色と暗い色の並び (左から)。true が明るい色。
/// 本体アプリは、取り込んだ画面の画像の中からこの並びの行を探して、Poppo のキーボードが画面のどこから下を覆っているかを知り、
/// そこから下 (キーボードに出した訳文と返信案) を読まない (Poppo/ScreenCapture/ScreenReading.swift の poppoKeyboardTopEdge(image:))。
/// 並びは、ほかのアプリの模様とたまたま一致しにくいよう、同じ色が続く長さをそろえずに決めた 12 個
nonisolated let keyboardMarkerBits = [true, true, false, true, false, false, true, true, true, false, true, false]
/// 印の幅の、キーボードの板の幅に対する割合。板の中央に置く。
/// 0.8: 板の角の丸み (左右の端の 1 割弱) にかからず、1 つの色の幅 (板の幅の 6.7%) が、画像を縮めて探す時にも数画素ぶん残る幅
nonisolated let keyboardMarkerWidthRatio: CGFloat = 0.8
/// 印の高さ (point)。
/// 4: 板の上の余白 (keyboardContentVerticalPadding) の中に収まり、画像を縮めて探す時 (1 point がおよそ 1 画素) にも 2 行以上残る高さ
nonisolated let keyboardMarkerHeight: CGFloat = 4
/// 板の上の端から印までの余白 (point)。
/// 2: 印の高さと合わせて、板の上の余白 (8) の中に収めるため
nonisolated let keyboardMarkerTopPadding: CGFloat = 2
/// 印の明るい色 (sRGB の赤・緑・青。0〜255)。アプリの色合い (緑がかった青) に合わせた色で、明るい外観と暗い外観のどちらの板の地とも見分けられる
nonisolated let keyboardMarkerOnColor = (red: 43.0, green: 181.0, blue: 160.0)
/// 印の暗い色 (sRGB の赤・緑・青。0〜255)。明るい色と同じ色合いで、明るさ (緑の値) が半分より下の色
nonisolated let keyboardMarkerOffColor = (red: 10.0, green: 75.0, blue: 66.0)

/// キーボードの板の上の端に描く印。keyboardMarkerBits の並びで、明るい色と暗い色を同じ幅で横に並べる
struct KeyboardMarkerView: View {
    var body: some View {
        HStack(spacing: 0) {
            ForEach(keyboardMarkerBits.indices, id: \.self) { index in
                Rectangle().fill(
                    Color(
                        .sRGB,
                        red: (keyboardMarkerBits[index] ? keyboardMarkerOnColor.red : keyboardMarkerOffColor.red) / 255,
                        green: (keyboardMarkerBits[index] ? keyboardMarkerOnColor.green : keyboardMarkerOffColor.green) / 255,
                        blue: (keyboardMarkerBits[index] ? keyboardMarkerOnColor.blue : keyboardMarkerOffColor.blue) / 255
                    )
                )
            }
        }
        // 読み上げの対象にしない (見分けるための模様で、利用者に伝える中身が無い)
        .accessibilityHidden(true)
    }
}

/// キーボードの板の高さ (開発者メニューで高さを選んでいない時の値)。画面の低い端末では、これより低くする (keyboardPanelHeightLimitedByScreen(screenHeight:))。
/// 500: owner が実機 (ビルド 32) で決めた (2026-12-30。documents/DIRECTION.md「決めたこと」)。600 では、チャットアプリの画面がほとんど隠れ、
/// キーボードを閉じる操作ができなかった。前の値は 600 (owner が実機のビルド 30 で選んだ)、その前は 440・340 (見積もり)
nonisolated let keyboardPanelHeight: CGFloat = 500

/// キーボードの地の上下の端から中身までの余白。
/// 8: 中身どうしの間隔 (8) と同じにして、限られた高さを余白で使いすぎない
let keyboardContentVerticalPadding: CGFloat = 8

/// キーボードの地の左右の端から中身までの余白。
/// 10: 残した画面の画像を板の幅いっぱいに近く出しつつ、板の角の丸みに中身がかからない余白 (前の板の中身と同じ値)
let keyboardContentHorizontalPadding: CGFloat = 10

/// 上の段 (切り替えるキー・チャットの並び・画面の位置) の高さ (point)。
/// 32: 切り替えるキーの高さ。残した画面に使う高さを減らしすぎず、チャットのアイコンを見分けられる高さ
let keyboardTopBarHeight: CGFloat = 32

/// キーボードの中身。上の段に、切り替えるキー (求められている時)・チャットのアイコンの並び (チャットがある時)・見ている画面の位置を出し、
/// その下に、本体アプリが取り込み中に残した画面を、1 枚ずつ板の幅いっぱいに出す (新しい順に左から並び、横に送って替える。KeyboardScreenPageView)。
/// 画面の「返信を書く」を押すと、その画面の返信案を本体アプリに頼み、作っている間はボタンの中に待っている印を出し、出来た返信案を、画像とそのボタンの間に出す。
/// 取り込み中でない時と、残した画面がまだ無い時は、案内の文を出す
struct KeyboardContentView: View {
    /// 上の段に並べるチャット。空の時は並びを出さない
    let chats: [KeyboardChat]
    /// 選ばれているチャットの識別子。選ばれていない時は nil
    let selectedChatID: UUID?
    /// チャットを押した時に、選ぶチャットの識別子 (選ばれているチャットを押して外す時は nil) を渡して呼ぶ
    let onSelectChat: (UUID?) -> Void
    /// 返信の指示を書けるか (フルアクセスがあるか)。無い時は、本体アプリへ渡す頼みを共有する場所に書けないため、書くボタンを出さない
    /// (出典は KeyboardReplyGuidanceRequest。取り込み中かどうかには関わらない)
    let canEditReplyGuidance: Bool
    /// 返信の指示を書く画面を出しているかの状態。書くボタンを押すと、選んだチャットの指示から書き始める
    let replyGuidanceEditing: KeyboardReplyGuidanceEditing
    /// キーボードの中で返信の指示を書いて「保存」か「アプリで入力」を押した時に、チャットの識別子と、書いた文を渡して呼ぶ処理。頼みを書けた時に true を返す
    let onSaveReplyGuidance: (_ chatID: UUID, _ replyGuidance: String) -> Bool
    /// 出す画面 (古い順)。空の時は案内の文を出す
    let screens: [KeyboardScreen]
    /// 画面の番号を渡して呼び、大きく出す画像を受け取る処理。画像を読めない時は nil
    let loadLargeScreenImage: (UInt32) -> UIImage?
    /// 画面の番号を渡して呼び、本体アプリが作った、文字に訳文を重ねた画像とそれが書かれた時刻 (まだ無い・読めない時は nil) と、
    /// 作れなかった理由とそれが書かれた時刻 (本体アプリが書いていない時は nil) を受け取る処理
    let loadScreenTranslationOverlay: (UInt32) -> (image: (image: UIImage, writtenAt: Date)?, failure: (reason: KeyboardTranslationFailure, writtenAt: Date)?)
    /// 画面の画像をタップして訳文を重ねるよう求めた時に、その画面の番号を渡して呼ぶ処理。本体アプリに画像を頼み、頼めた時に true を返す
    let onRequestScreenTranslationOverlay: (UInt32) -> Bool
    /// 画面の訳す範囲 (本体アプリが書いたもの) を、画面の番号から読み込む処理。無い時は nil
    let loadScreenCropRange: (UInt32) -> KeyboardScreenCropRange?
    /// 画面の訳す範囲を利用者が動かし終えた時に、画面の番号と、動かした後の範囲の端 (画面の高さを 1 とした位置) を渡して呼ぶ処理。
    /// 本体アプリに知らせ、知らせられた時に true を返す
    let onRequestScreenCropRange: (_ screenNumber: UInt32, _ topEdge: Double, _ bottomEdge: Double) -> Bool
    /// 返信案を出す読み取り結果。保存されていない時は nil
    let latestReading: LatestReading?
    /// 翻訳の頼みの状態。「返信を書く」を押せるかと、案内・作っている間の表示を決める
    let translationState: KeyboardTranslationState
    /// 本体アプリが最後に扱い終えた頼みが、このキーボードが最後に頼んだ頼みか (頼みの番号が同じか)。
    /// いちばん新しい読み取り結果が、押した頼みで出来たものかを決める (keyboardReplyRequestAfterUpdate)
    let isLastHandledRequestOwn: Bool
    /// 今の時刻。「何分前の内容か」と、読み取り結果が古いかの判定に使う
    let now: Date
    /// システムが「次のキーボードへ切り替えるキー」の表示をキーボード側に求めているか
    let needsInputModeSwitchKey: Bool
    /// 切り替えるキーを押した時に呼ぶ処理
    let onSwitchKeyboard: () -> Void
    /// キーボードを閉じるボタンを押した時に呼ぶ処理
    let onDismissKeyboard: () -> Void
    /// 板を高くしているか (利用者が、上の段の高さを切り替えるボタンで選ぶ)
    let isPanelExpanded: Bool
    /// この画面で板の高さを切り替えられるか (canToggleKeyboardPanelHeight)。切り替えられない時は、高さを切り替えるボタンを出さない
    let canTogglePanelHeight: Bool
    /// 高さを切り替えるボタンを押した時に呼ぶ処理
    let onTogglePanelExpanded: () -> Void
    /// 返信案をタップした時に、入力欄へ入れる文を渡して呼ぶ
    let onInsertText: (String) -> Void
    /// 「返信を書く」を押した時に、返信を書く画面の番号 (画面が 1 枚も無い時は nil) を渡して呼ぶ処理
    let onRequestTranslation: (UInt32?) -> Void
    /// 板を出した時から、返信案を重ねて出しておくか (本体アプリの通しの再現が、返信案の出た板を描くために true にする。キーボードは false)
    let showsRepliesWhenOpened: Bool
    /// 「何分前の内容か」の文を作る言語と地域
    @Environment(\.locale) private var locale
    /// 利用者が端末で選んだ言語の並び。返信の指示を書く画面を出した時のキーの並びを決める
    @Environment(\.keyboardPreferredLanguages) private var preferredLanguages
    /// 今見ている画面の番号。画面の並びをまだ出していない時は nil。並びを出した時と、残した画面が入れ替わった時に、
    /// 残っていない番号を選び直す (keyboardScreenNumberToShow)
    @State private var shownScreenNumber: UInt32?
    /// 返信案を重ねて出しているか。利用者がまだ出しても閉じてもいない時は nil (showsRepliesWhenOpened に従う)
    @State private var isShowingReplies: Bool?
    /// このキーボードで最後に「返信を書く」を押した画面の番号 (画面が 1 枚も無い時に押した時は nil) と、押した時刻 (まだ押していない時と、
    /// 取り込みが止まった後は nil) と、その頼みで出来た読み取り結果の読んだ時刻 (まだ出来ていない・作れなかった時は nil。keyboardReplyRequestAfterUpdate)。
    /// その画面に、頼みの状態 (ボタンの中) と、その頼みで出来た返信案 (画像とボタンの間) を出す (showsKeyboardReplyResult・keyboardReplyResultReading)
    @State private var replyRequest: (screenNumber: UInt32?, requestedAt: Date?, resultCapturedAt: Date?) = (nil, nil, nil)
    /// 頼みの結果が新しく出た時に、結果とボタンが見える所まで最後に送った画面の番号 (その時に見ていた画面) と、どの画面かを問わず送った回数の合計。
    /// まだ 1 度も送っていない時は (nil, 0)。合計が増えた時にだけ、その画面が上下の位置を送る (見える画面が替わっただけでは送らない)
    @State private var replyResultReveal: (screenNumber: UInt32?, count: Int) = (nil, 0)

    var body: some View {
        // 8: 上の段と画面が別のかたまりに見える間隔
        VStack(spacing: 8) {
            topBar
            if translationState == .notCapturing, screens.isEmpty {
                Spacer()
                // ja: 「Poppo」を開いて画面の取り込みを始めると画面のチャットを翻訳できます
                Text("Open '\(Text("Poppo"))' and start screen capture to translate the chat on your screen")
                    .font(.footnote)
                    .foregroundStyle(.poppoSecondaryText)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("keyboard_not_capturing")
                Spacer()
            } else {
                if translationState == .notCapturing {
                    // ja: 画面の取り込みが止まっています
                    //
                    // 「Poppo」を開いて画面の取り込みを始めると、返信を書けます
                    Text("Screen capture has stopped\nOpen '\(Text("Poppo"))' and start screen capture to write a reply")
                        .font(.caption)
                        .foregroundStyle(.poppoStale)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("keyboard_capture_stopped")
                }
                if translationState == .fullAccessRequired, let statusText = keyboardTranslationStatusText(translationState: translationState) {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.poppoStale)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("keyboard_translation_status")
                }
                if screens.isEmpty {
                    // 案内とボタンの間に出る返信案が板に収まらない時に、上下に送って読めるようにする
                    ScrollView {
                        // 8: 案内とボタンが別のかたまりに見える間隔
                        VStack(spacing: 8) {
                            // ja: チャットを動かすと、ここに画面が出ます。画面をタップすると訳文が重なります
                            Text("Scroll the chat and its screens appear here. Tap a screen to show its translation")
                                .font(.footnote)
                                .foregroundStyle(.poppoSecondaryText)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .accessibilityIdentifier("keyboard_no_screens")
                            writeReplyArea(screenNumber: nil)
                        }
                    }
                    // スクロールの端のぼかしを出さない (端にかかった返信案がぼけて読めなくなるため)
                    .scrollEdgeEffectHidden()
                } else {
                    screenPager
                }
            }
        }
        .padding(.horizontal, keyboardContentHorizontalPadding)
        .padding(.vertical, keyboardContentVerticalPadding)
        .overlay {
            // ?? showsRepliesWhenOpened: 利用者がまだ出しても閉じてもいない間は、板を出した時の指定に従う
            if showsKeyboardReplies(isOpened: isShowingReplies ?? showsRepliesWhenOpened, translationState: translationState) {
                replySheet
            }
        }
        .overlay {
            // 書いている途中にチャットが一覧から消えた時は、画面を出さない (書いた指示を渡す先が無い)
            if let draft = replyGuidanceEditing.draft, let editingChat = chats.first(where: { $0.id == draft.chatID }) {
                KeyboardReplyGuidanceEditorView(
                    draft: draft,
                    chatTitle: editingChat.title,
                    needsInputModeSwitchKey: needsInputModeSwitchKey,
                    onSwitchKeyboard: onSwitchKeyboard,
                    onSave: { onSaveReplyGuidance(editingChat.id, $0) },
                    onClose: { replyGuidanceEditing.draft = nil }
                )
                .padding(.horizontal, keyboardContentHorizontalPadding)
                .padding(.vertical, keyboardContentVerticalPadding)
                .background(.poppoBackground)
            }
        }
        // 取り込みが止まった時は、返信案の表示を閉じる (取り込みを始め直した時に、前の回に開いた表示が出てこないようにする)
        .onChange(of: translationState) { oldTranslationState, _ in
            if translationState == .notCapturing {
                isShowingReplies = false
            }
            updateReplyRequest(oldTranslationState: oldTranslationState, isNewlyRequested: false)
        }
        // 状態が変わらないまま読み取り結果だけが変わった時 (1 回の読み直しの間に、頼んでから扱い終えるまでが済んだ時) にも覚える
        .onChange(of: latestReading?.capturedAt) {
            updateReplyRequest(oldTranslationState: translationState, isNewlyRequested: false)
        }
        // 続けて頼みを送れなかった時は、頼みの状態も読み取り結果も変わらないため、押したことでも確かめる (nil になるのは、押した記録を消した時)
        .onChange(of: replyRequest.requestedAt) { _, requestedAt in
            updateReplyRequest(oldTranslationState: translationState, isNewlyRequested: requestedAt != nil)
        }
    }

    /// 上の段。右の端に、板の高さを切り替えるボタン (この画面で切り替えられる時) と、キーボードを閉じるボタンを置く。左から、次のキーボードへ切り替えるキー (求められている時)、チャットのアイコンの並び (横に送れる)、
    /// 選んだチャットの返信の指示を書くボタン (チャットを選んでいて、フルアクセスがある時)、返信案を開くボタン (読み取り結果がある時)、見ている画面の位置 (画面がある時)
    private var topBar: some View {
        // 8: 切り替えるキー・チャットの並び・右の表示が別のかたまりに見える間隔
        HStack(spacing: 8) {
            if needsInputModeSwitchKey {
                Button(action: onSwitchKeyboard) {
                    Image(systemName: "globe")
                        .frame(width: poppoMinimumTapSize, height: keyboardTopBarHeight)
                        .background(.poppoSurface, in: .rect(cornerRadius: poppoSmallCornerRadius))
                }
                .buttonStyle(.plain)
                // ja: 次のキーボード
                .accessibilityLabel("Next keyboard")
                .accessibilityIdentifier("keyboard_switch")
            }
            ScrollView(.horizontal) {
                // 4: 隣のチャットの選んだ印の枠がくっつかない間隔
                HStack(spacing: 4) {
                    ForEach(chats) { chat in
                        Button {
                            onSelectChat(keyboardChatIDSelectedByTap(tappedChatID: chat.id, selectedChatID: selectedChatID))
                        } label: {
                            // 24: 上の段の高さ (keyboardTopBarHeight) の中に、選んだ印の枠 (2) と枠までの空き (2) を上下に取って収まる大きさ
                            ChatIconView(title: chat.title, icon: chat.icon, diameter: 24)
                                .padding(4)
                                .overlay {
                                    if chat.id == selectedChatID {
                                        Circle().strokeBorder(.poppoAccent, lineWidth: 2)
                                    }
                                }
                                .frame(minWidth: poppoMinimumTapSize, minHeight: keyboardTopBarHeight)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: chat.title))
                        .accessibilityAddTraits(chat.id == selectedChatID ? .isSelected : [])
                        .accessibilityIdentifier("keyboard_chat_\(chat.title)")
                    }
                }
            }
            .scrollIndicators(.hidden)
            // スクロールの端のぼかしを出さない (端のチャットのアイコンがぼけて見分けられなくなるため)
            .scrollEdgeEffectHidden()
            .accessibilityIdentifier("keyboard_chat_list")
            // 選んだチャットの返信の指示を書く (本体アプリへ渡すのに共有する場所へ書くため、フルアクセスが無い時は出さない)
            if canEditReplyGuidance, let selectedChat = chats.first(where: { $0.id == selectedChatID }) {
                Button {
                    replyGuidanceEditing.draft = KeyboardReplyGuidanceDraft(
                        chatID: selectedChat.id,
                        // ?? "": 指示を書いていないチャットは、空の欄から書き始める。英字は、大文字にしない状態から始める
                        input: KeyboardTextInput(
                            text: selectedChat.replyGuidance ?? "", isShifted: false,
                            layout: initialKeyboardTextLayout(preferredLanguages: preferredLanguages)))
                } label: {
                    // 「返信を書く」のボタンの絵 (square.and.pencil) と別の絵にする
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(.poppoAccent)
                        .frame(minWidth: poppoMinimumTapSize, minHeight: keyboardTopBarHeight)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                // ja: 返信の指示
                .accessibilityLabel(Text("Notes for replies"))
                .accessibilityIdentifier("keyboard_edit_reply_guidance")
            }
            if translationState != .notCapturing {
                // 出来ている返信案を、新しく頼まずに開く (取り込み中にスクリーンショットを撮って作った返信案と、閉じた返信案を見るため)
                if latestReading != nil {
                    Button {
                        isShowingReplies = true
                    } label: {
                        Image(systemName: "text.bubble")
                            .foregroundStyle(.poppoAccent)
                            .frame(minWidth: poppoMinimumTapSize, minHeight: keyboardTopBarHeight)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    // ja: 返信案
                    .accessibilityLabel(Text("Reply suggestions"))
                    .accessibilityIdentifier("keyboard_show_replies")
                }
                if let screenPositionText = keyboardScreenPositionText(screens: screens, shownScreenNumber: shownScreenNumber) {
                    Text(verbatim: screenPositionText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.poppoSecondaryText)
                        .accessibilityIdentifier("keyboard_screen_position")
                }
            }
            if canTogglePanelHeight {
                topBarIconButton(
                    systemImageName: isPanelExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    // ja: キーボードを低くする / キーボードを高くする
                    accessibilityLabel: isPanelExpanded ? Text("Make the keyboard shorter") : Text("Make the keyboard taller"),
                    accessibilityIdentifier: "keyboard_toggle_height",
                    action: onTogglePanelExpanded
                )
            }
            topBarIconButton(
                systemImageName: "keyboard.chevron.compact.down",
                // ja: キーボードを閉じる
                accessibilityLabel: Text("Hide the keyboard"),
                accessibilityIdentifier: "keyboard_dismiss",
                action: onDismissKeyboard
            )
        }
        // 文字を大きくする設定で、画面の位置の文字が段からはみ出さないよう、高さは下限だけを決める
        .frame(minHeight: keyboardTopBarHeight)
    }

    /// 上の段の右の端に置く、絵だけのボタン (高さを切り替える・キーボードを閉じる)。systemImageName は絵、accessibilityLabel は読み上げの文、
    /// accessibilityIdentifier は画面の操作のツールが見つけるための名前、action は押した時に呼ぶ処理
    private func topBarIconButton(systemImageName: String, accessibilityLabel: Text, accessibilityIdentifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImageName)
                .foregroundStyle(.poppoSecondaryText)
                // 44: 押せる面の最小の幅 (Apple の Human Interface Guidelines の 44pt)
                .frame(minWidth: 44, minHeight: keyboardTopBarHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier(accessibilityIdentifier)
    }

    /// 残した画面の並び。1 枚を板の幅いっぱいに出し、新しい順に左から並べて、横に 1 枚ずつ送る。
    /// 始めに見せるのは、Poppo のキーボードが映っていない、いちばん新しい画面 (keyboardScreenNumberShownFirst)
    private var screenPager: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(screens.reversed(), id: \.number) { screen in
                    KeyboardScreenPageView(
                        screenNumber: screen.number,
                        translationState: translationState,
                        now: now,
                        loadLargeScreenImage: loadLargeScreenImage,
                        loadScreenTranslationOverlay: loadScreenTranslationOverlay,
                        onRequestScreenTranslationOverlay: onRequestScreenTranslationOverlay,
                        loadScreenCropRange: loadScreenCropRange,
                        onRequestScreenCropRange: onRequestScreenCropRange,
                        replyResultRevealCount: keyboardReplyResultRevealCount(replyResultReveal: replyResultReveal, screenNumber: screen.number),
                        writeReplyArea: writeReplyArea(screenNumber: screen.number)
                    )
                    .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $shownScreenNumber)
        .onAppear {
            shownScreenNumber = keyboardScreenNumberToShow(shownScreenNumber: shownScreenNumber, screens: screens, loadScreenCropRange: loadScreenCropRange)
        }
        // 見ている画面が一覧から外れた時 (残す数・秒数の上限) に、見せる画面を選び直す
        .onChange(of: screens.map(\.number)) {
            shownScreenNumber = keyboardScreenNumberToShow(shownScreenNumber: shownScreenNumber, screens: screens, loadScreenCropRange: loadScreenCropRange)
        }
        .scrollIndicators(.hidden)
        // スクロールの端のぼかしを出さない (端にかかった文字がぼけて読めなくなるため)
        .scrollEdgeEffectHidden()
        .accessibilityIdentifier("keyboard_screen_pager")
    }

    /// 頼みの結果と、その下の「返信を書く」のボタン。押すと、番号 screenNumber の画面 (nil の時は、本体アプリが最後に受け取った映像) の返信案を
    /// 本体アプリに頼む。作っている間は、頼んだ画面のボタンの中に待っている印と文を出し (板の全体は覆わない)、出来たら、頼んだ画面の画像と
    /// ボタンの間に、返信案 (作れなかった時は理由) を出す (ボタンは結果の下へ動く)。押せない間は canRequestKeyboardReply のとおり (作っている間も、ほかの画面のボタンは押せる)
    private func writeReplyArea(screenNumber: UInt32?) -> some View {
        // 8: 結果とボタンが別のかたまりに見える間隔
        VStack(spacing: 8) {
            if showsFinishedReplyResult(screenNumber: screenNumber) {
                replyResult(
                    reading: keyboardReplyResultReading(latestReading: latestReading, resultCapturedAt: replyRequest.resultCapturedAt),
                    closesReplySheet: false
                )
            }
            Button {
                // Date(): now は 1 秒ごとの予定の時刻で、実際の時刻より最大 1 秒古いため、押した時刻にしない (読み取り結果の読んだ時刻と比べる)。
                // 頼む前に記録する: 本体アプリは頼みを受け取った時刻を読み取り結果の読んだ時刻にするため、頼んだ後の時刻を押した時刻にすると、
                // 読んだ時刻の方が早くなることがある
                replyRequest = (screenNumber, Date(), nil)
                onRequestTranslation(screenNumber)
            } label: {
                // 6: 待っている印と文が 1 つの表示に見える間隔 (訳文を待つ表示の印と文の間隔と同じ)
                HStack(spacing: 6) {
                    if showsReplyResult(screenNumber: screenNumber), translationState == .translating {
                        ProgressView()
                            .tint(.poppoOnAccent)
                        // ja: 返信を作っています
                        Text("Writing replies")
                    } else {
                        // ja: 返信を書く
                        Label("Write a reply", systemImage: "square.and.pencil")
                    }
                }
                .font(.footnote.weight(.semibold))
                .frame(maxWidth: .infinity)
                // 文字を大きくする設定で文字が面からはみ出さないよう、下限だけを決める
                .frame(minHeight: poppoMinimumTapSize)
                .foregroundStyle(.poppoOnAccent)
                .background(.poppoAccent, in: .rect(cornerRadius: poppoSmallCornerRadius))
            }
            .buttonStyle(.plain)
            .disabled(!canRequestKeyboardReply(translationState: translationState, isRequestedScreen: showsReplyResult(screenNumber: screenNumber)))
            .accessibilityIdentifier("keyboard_write_reply")
        }
    }

    /// 番号 screenNumber の画面 (nil は、画面が 1 枚も無い時の「返信を書く」) に、作り終えた頼みの結果を出すかを返す (作っている間は出さない)
    private func showsFinishedReplyResult(screenNumber: UInt32?) -> Bool {
        showsReplyResult(screenNumber: screenNumber) && translationState != .translating
    }

    /// 頼みの状態 (変わる前は oldTranslationState) か読み取り結果が変わった時と、「返信を書く」を新しく押した時 (isNewlyRequested) に、押した記録を進め (keyboardReplyRequestAfterUpdate)、
    /// 結果が新しく出た時は、見ている画面を結果とボタンが見える所まで送る (keyboardScreenNumberRevealingReplyResult)。
    /// 記録は、何度呼んでも、同じ状態なら同じ記録になる
    private func updateReplyRequest(oldTranslationState: KeyboardTranslationState, isNewlyRequested: Bool) {
        let updatedReplyRequest = keyboardReplyRequestAfterUpdate(
            replyRequest: replyRequest,
            translationState: translationState,
            isLastHandledRequestOwn: isLastHandledRequestOwn,
            latestReading: latestReading
        )
        let oldResultCapturedAt = replyRequest.resultCapturedAt
        replyRequest = updatedReplyRequest
        if let screenNumber = keyboardScreenNumberRevealingReplyResult(
            oldTranslationState: oldTranslationState,
            translationState: translationState,
            oldResultCapturedAt: oldResultCapturedAt,
            resultCapturedAt: updatedReplyRequest.resultCapturedAt,
            isNewlyRequested: isNewlyRequested,
            shownScreenNumber: shownScreenNumber,
            showsReplyResultOnShownScreen: showsFinishedReplyResult(screenNumber: shownScreenNumber)
        ) {
            replyResultReveal = (screenNumber, replyResultReveal.count + 1)
        }
    }

    /// 番号 screenNumber の画面 (nil は、画面が 1 枚も無い時の「返信を書く」) に、頼みの状態と結果を出すかを返す (showsKeyboardReplyResult)
    private func showsReplyResult(screenNumber: UInt32?) -> Bool {
        showsKeyboardReplyResult(
            screenNumber: screenNumber,
            isRequested: replyRequest.requestedAt != nil,
            requestedScreenNumber: replyRequest.screenNumber,
            screens: screens,
            shownScreenNumber: shownScreenNumber
        )
    }

    /// 頼みの結果。作れなかった理由や案内があればそれを、読み取り結果 (reading) に返信案があればその下に返信案を出す
    /// (読み取り結果があるのに返信案が無く、案内も無い時は、端末で返信案を作れないことを出す。読み取り結果が nil の時は、返信案を出さない)。
    /// 返信案をタップすると、その文を入力欄に入れる。closesReplySheet が true の時は、入れた後に、重ねて出した返信案の表示を閉じる
    private func replyResult(reading: LatestReading?, closesReplySheet: Bool) -> some View {
        // 8: 案内と返信案、返信案どうしが別のかたまりに見える間隔
        VStack(spacing: 8) {
            if let translationStatusText = keyboardTranslationStatusText(translationState: translationState) {
                Text(translationStatusText)
                    .font(.caption)
                    .foregroundStyle(.poppoStale)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("keyboard_translation_status")
            }
            if let reading, !reading.replySuggestions.isEmpty {
                ForEach(reading.replySuggestions.indices, id: \.self) { index in
                    Button {
                        onInsertText(reading.replySuggestions[index].text)
                        if closesReplySheet {
                            isShowingReplies = false
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: reading.replySuggestions[index].text)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.poppoAccent)
                            Text(verbatim: reading.replySuggestions[index].meaning)
                                .font(.caption)
                                .foregroundStyle(.poppoSecondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .poppoCard()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("keyboard_reply_\(index)")
                }
            } else if reading != nil, keyboardTranslationStatusText(translationState: translationState) == nil {
                // ja: 今この端末では返信案を作れません
                Text("Reply suggestions aren't available on this device right now")
                    .font(.caption)
                    .foregroundStyle(.poppoSecondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("keyboard_no_replies")
            }
        }
    }

    /// 板の全体に重ねて出す、返信案の表示 (上の段の吹き出しのボタンで、出来ている返信案を新しく頼まずに開いた時に出す)。
    /// 上に閉じるボタンと読み取り結果の古さを、その下に頼みの結果 (replyResult) を出す。返信案をタップすると、その文を入力欄に入れて閉じる
    private var replySheet: some View {
        // 8: 上の段と中身が別のかたまりに見える間隔
        VStack(spacing: 8) {
            // 8: 見出しと読み取り結果の古さが別の語に見える間隔
            HStack(spacing: 8) {
                // ja: 返信案
                Text("Reply suggestions")
                    .font(.footnote.weight(.semibold))
                if let latestReading {
                    // 古い読み取り結果は、今の画面と違う内容かもしれないと分かるように色と印を変える
                    Label {
                        Text(verbatim: keyboardReadingAgeText(capturedAt: latestReading.capturedAt, now: now, locale: locale))
                    } icon: {
                        if isStale(capturedAt: latestReading.capturedAt, now: now) {
                            Image(systemName: "exclamationmark.triangle")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(isStale(capturedAt: latestReading.capturedAt, now: now) ? Color.poppoStale : Color.poppoSecondaryText)
                    .accessibilityIdentifier("keyboard_reading_age")
                }
                Spacer()
                Button {
                    isShowingReplies = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.poppoAccent)
                        .frame(minWidth: poppoMinimumTapSize, minHeight: keyboardTopBarHeight, alignment: .trailing)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                // ja: 閉じる
                .accessibilityLabel(Text("Close"))
                .accessibilityIdentifier("keyboard_replies_close")
            }
            ScrollView {
                // 重ねた表示は、どの画面にも結び付けず、いちばん新しい読み取り結果を出す (案内がある時も、前に出来た返信案を隠さない)
                replyResult(reading: latestReading, closesReplySheet: true)
            }
            // スクロールの端のぼかしを出さない (端にかかった返信案がぼけて読めなくなるため)
            .scrollEdgeEffectHidden()
        }
        .padding(.horizontal, keyboardContentHorizontalPadding)
        .padding(.vertical, keyboardContentVerticalPadding)
        .background(.poppoBackground, in: .rect(cornerRadius: poppoCardCornerRadius + keyboardContentVerticalPadding))
        .accessibilityIdentifier("keyboard_replies")
    }
}

/// キーボードに出す、残した画面の 1 枚。画面の画像を板の幅いっぱいに出し、上下に送って見られるようにする。画像の下に「返信を書く」のボタンを置く。
/// 画像をタップすると、文字に訳文を重ねた画像に替える (本体アプリに頼み、画像が届くまで元の画像の上に待っている印を出す。出せない時は理由を出す)。
/// もう一度タップすると元の画像に戻す。画像には訳す範囲を重ね、線を動かして直せる (KeyboardScreenCropRangeOverlay)。
/// 画像を読めない時は、地の色の面を出す
struct KeyboardScreenPageView<WriteReplyArea: View>: View {
    /// 出す画面の番号
    let screenNumber: UInt32
    /// 翻訳の頼みの状態。フルアクセスを許可されていない時は、訳文を重ねる頼みと訳す範囲の操作をさせない
    let translationState: KeyboardTranslationState
    /// 今の時刻 (1 秒ごとに進む)。本体アプリが書いた画像と範囲の読み直しと、訳文を待つ時間の判定に使う
    let now: Date
    /// 画面の番号を渡して呼び、大きく出す画像を受け取る処理。画像を読めない時は nil
    let loadLargeScreenImage: (UInt32) -> UIImage?
    /// 画面の番号を渡して呼び、本体アプリが作った、文字に訳文を重ねた画像とそれが書かれた時刻 (まだ無い・読めない時は nil) と、
    /// 作れなかった理由とそれが書かれた時刻 (本体アプリが書いていない時は nil) を受け取る処理
    let loadScreenTranslationOverlay: (UInt32) -> (image: (image: UIImage, writtenAt: Date)?, failure: (reason: KeyboardTranslationFailure, writtenAt: Date)?)
    /// 画像をタップして訳文を重ねるよう求めた時に、画面の番号を渡して呼ぶ処理。本体アプリに画像を頼み、頼めた時に true を返す
    let onRequestScreenTranslationOverlay: (UInt32) -> Bool
    /// 訳す範囲 (本体アプリが書いたもの) を、画面の番号から読み込む処理。無い時は nil
    let loadScreenCropRange: (UInt32) -> KeyboardScreenCropRange?
    /// 訳す範囲を利用者が動かし終えた時に、画面の番号と、動かした後の範囲の端 (画面の高さを 1 とした位置) を渡して呼ぶ処理。
    /// 本体アプリに知らせ、知らせられた時に true を返す
    let onRequestScreenCropRange: (_ screenNumber: UInt32, _ topEdge: Double, _ bottomEdge: Double) -> Bool
    /// 結果とボタンが見える所 (下の端) まで送った回数 (keyboardReplyResultRevealCount。最後に送った画面には、どの画面かを問わない合計、
    /// ほかの画面には 0)。増えた時に送る
    let replyResultRevealCount: Int
    /// 画像の下に置く、頼みの結果と「返信を書く」のボタン
    let writeReplyArea: WriteReplyArea
    /// 画像と結果を上下に送る位置
    @State private var verticalScrollPosition = ScrollPosition(edge: .top)
    /// 大きく出す画像。まだ読んでいない時と、読めなかった時は nil (読めるまで 1 秒ごとに読み直す)
    @State private var image: UIImage?
    /// 訳文を重ねるよう求めた時刻と、本体アプリに頼みを知らせられたかと、
    /// 読み込めた訳文を重ねた画像とそれが書かれた時刻 (まだ読み込めていない時は nil)。求めていない時と、元の画面に戻した時は nil
    @State private var translationOverlayRequest: (requestedAt: Date, isSent: Bool, image: (image: UIImage, writtenAt: Date)?)?
    /// 訳す範囲 (本体アプリが書いたものを読み、利用者が線を動かすと書き換える)。範囲を読めなかった時は nil
    @State private var cropRange: KeyboardScreenCropRange?
    /// 訳す範囲の線から指を離して、本体アプリに範囲を知らせた時刻。知らせていない時と、知らせてから待つ時間を過ぎた後は nil
    @State private var cropRangeRequestedAt: Date?
    /// 訳す範囲の線を指で動かしている途中か
    @State private var isDraggingCropRange = false

    /// 画像を押した時に呼ぶ。訳文を重ねるよう求めている時は、元の画面に戻す。求めていない時は、求めた記録を残し、本体アプリに訳文を重ねた画像を頼む。
    /// 画像が既にある時も頼む (本体アプリが、訳す先の言語が選び直されていれば作り直し、同じなら何もしない)。
    /// 取り込みが止まっている時とフルアクセスを許可されていない時は頼まない (頼みを扱われない・知らせられないため、案内を出す。canRequestKeyboardScreenWork)
    private func toggleTranslationOverlay() {
        if translationOverlayRequest != nil {
            translationOverlayRequest = nil
        } else {
            translationOverlayRequest = (
                now, canRequestKeyboardScreenWork(translationState: translationState) && onRequestScreenTranslationOverlay(screenNumber),
                loadScreenTranslationOverlay(screenNumber).image
            )
        }
    }

    var body: some View {
        let translationOverlayState = keyboardScreenTranslationOverlayState(
            requestedAt: translationOverlayRequest?.requestedAt,
            isCapturing: translationState != .notCapturing,
            canRequest: translationState != .fullAccessRequired,
            // ?? false: 求めていない時は requestedAt が nil で、この値は使われない
            isRequestSent: translationOverlayRequest?.isSent ?? false,
            hasTranslatedImage: translationOverlayRequest?.image != nil,
            // 待っている間だけ、本体アプリが書いた作れなかった理由を読む
            failure: translationOverlayRequest.flatMap { $0.image == nil ? loadScreenTranslationOverlay(screenNumber).failure : nil },
            now: now
        )
        return ScrollView {
            // 8: 画像と、その下の結果・「返信を書く」のボタンが別のかたまりに見える間隔
            VStack(spacing: 8) {
                Group {
                    if let image {
                        // ?? image: 訳文を重ねた画像をまだ読み込めていない間は、元の画像を出す
                        Image(uiImage: translationOverlayRequest?.image?.image ?? image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .contentShape(.rect)
                            .onTapGesture { toggleTranslationOverlay() }
                            .accessibilityAddTraits(.isButton)
                            // 読み上げの操作 (ダブルタップ) でも、画像をタップした時と同じ処理を呼ぶ (タップの認識に頼らない)
                            .accessibilityAction(.default) { toggleTranslationOverlay() }
                            // ja: 訳文を重ねる
                            .accessibilityLabel(Text("Show translation on the screen"))
                            .accessibilityAddTraits(translationOverlayState == .shown ? .isSelected : [])
                            .accessibilityIdentifier("keyboard_screen_image")
                            .overlay {
                                if let cropRange {
                                    KeyboardScreenCropRangeOverlay(
                                        cropRange: cropRange,
                                        // 取り込みが止まっている時とフルアクセスを許可されていない時は動かせない (本体アプリが扱わない・知らせられないため)
                                        canAdjust: canRequestKeyboardScreenWork(translationState: translationState),
                                        onChange: {
                                            self.cropRange = $0
                                            isDraggingCropRange = true
                                        },
                                        // 知らせられなかった時は待たず、次の読み直しで、本体アプリが書いてある範囲に戻る
                                        onEnded: {
                                            isDraggingCropRange = false
                                            // Date(): now は 1 秒ごとの予定の時刻で、実際の時刻より最大 1 秒古いため、待つ時間の起点にしない
                                            cropRangeRequestedAt = onRequestScreenCropRange(screenNumber, $0.topEdge, $0.bottomEdge) ? Date() : nil
                                        }
                                    )
                                }
                            }
                    } else {
                        // 画像を読めなかった画面も、「返信を書く」は押せるようにする。
                        // 0.46: iPhone の画面の縦横比 (iPhone 17 で 402:874) に近い形
                        Rectangle().fill(.poppoSurface)
                            .aspectRatio(0.46, contentMode: .fit)
                    }
                }
                .frame(maxWidth: .infinity)
                .clipShape(.rect(cornerRadius: poppoSmallCornerRadius))
                writeReplyArea
            }
        }
        .scrollPosition($verticalScrollPosition)
        // この画面を見ている時に頼みを作り終えたら、結果とボタンが見える所まで送る (ほかの画面を見ている時に作り終えた頼みでは、回数が増えず、送らない)
        .onChange(of: replyResultRevealCount) { oldRevealCount, _ in
            if replyResultRevealCount > oldRevealCount {
                withAnimation {
                    verticalScrollPosition.scrollTo(edge: .bottom)
                }
            }
        }
        // スクロールの端のぼかしを出さない (端にかかった文字がぼけて読めなくなるため)
        .scrollEdgeEffectHidden()
        // 待っていること・出せない理由は、画像を上下に送っていても見えるよう、画像ではなく送る枠の上の端に重ねる
        // (実機で、画像を下へ送った状態でタップすると、画像の上の端に重ねた表示が見えなかった)
        .overlay(alignment: .top) {
            if let statusText = keyboardScreenTranslationOverlayStatusText(overlayState: translationOverlayState) {
                HStack(spacing: 6) {
                    if translationOverlayState == .waiting {
                        ProgressView()
                    }
                    Text(statusText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.poppoAccent)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                // フルアクセスの案内は 2 行になるため、角の丸い四角にする (capsule だと行の端が欠ける)
                .background(.poppoSurface, in: .rect(cornerRadius: poppoSmallCornerRadius))
                .padding(.horizontal, 8)
                // 8: 送る枠の上の端から離す (枠の角の丸みにかからない間隔)
                .padding(.top, 8)
                .accessibilityIdentifier("keyboard_screen_translation_status")
            }
        }
        .accessibilityIdentifier("keyboard_screen")
        .onAppear {
            image = loadLargeScreenImage(screenNumber)
            cropRange = loadScreenCropRange(screenNumber)
        }
        // now は 1 秒ごとに進む。本体アプリが後から書いたもの (大きく出す画像・訳す範囲・訳文を重ねた画像) に追従する
        .onChange(of: now) {
            if image == nil {
                image = loadLargeScreenImage(screenNumber)
            }
            // 本体アプリが書いた範囲に合わせ続ける (知らせが届かなかった・本体アプリが書けなかった時に手元だけが新しい範囲のままにならず、
            // 本体アプリが遅れて書いた範囲にも追従する)。線を動かしている途中と、知らせてから本体アプリが書き終えるのを待つ間は、手元の範囲のままにする
            // 2 秒: 本体アプリが知らせを受けて範囲を書き終えるのを待つ時間の見積もり (測っていない。過ぎた後に書かれた範囲も、次の読み直しで出る)
            if let requestedAt = cropRangeRequestedAt, now.timeIntervalSince(requestedAt) >= 2 {
                cropRangeRequestedAt = nil
            }
            if !isDraggingCropRange, cropRangeRequestedAt == nil {
                cropRange = loadScreenCropRange(screenNumber)
            }
            // 訳文を重ねるよう求めている間、本体アプリが書いた画像を読み直す
            // (待っている間に画像が届いた時と、本体アプリが訳す先の言語の選び直しで前の画像を消した・作り直した時に、表示を合わせるため)
            if let request = translationOverlayRequest {
                let translatedImage = loadScreenTranslationOverlay(screenNumber).image
                if translatedImage?.writtenAt != request.image?.writtenAt {
                    translationOverlayRequest = (request.requestedAt, request.isSent, translatedImage)
                }
            }
        }
    }
}

/// 画面の画像に重ねる、訳す範囲の表示。範囲の外 (切り落とす部分) を暗くし、範囲の上の端と下の端に線を引く。
/// 線は上下に動かせて、動かしている間は onChange に、指を離した時は onEnded に、動かした後の範囲を渡す。
/// 重ねる画像は、画面の上の端から cropRange.visibleBottomEdge までを映している前提で、位置を画像の高さに直す
struct KeyboardScreenCropRangeOverlay: View {
    /// 出す範囲
    let cropRange: KeyboardScreenCropRange
    /// 線を動かせるか (動かせない時は、線をつかむ印を出さず、指にも反応しない)
    let canAdjust: Bool
    /// 線を動かしている間、動かした後の範囲を渡して呼ぶ処理
    let onChange: (KeyboardScreenCropRange) -> Void
    /// 線から指を離した時、動かした後の範囲を渡して呼ぶ処理
    let onEnded: (KeyboardScreenCropRange) -> Void

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                Rectangle().fill(.black.opacity(keyboardScreenCropRangeDimOpacity))
                    .frame(height: edgeY(edge: cropRange.topEdge, height: geometry.size.height))
                    .allowsHitTesting(false)
                Rectangle().fill(.black.opacity(keyboardScreenCropRangeDimOpacity))
                    .frame(height: geometry.size.height - edgeY(edge: cropRange.bottomEdge, height: geometry.size.height))
                    .offset(y: edgeY(edge: cropRange.bottomEdge, height: geometry.size.height))
                    .allowsHitTesting(false)
                edgeHandle(isTopEdge: true, height: geometry.size.height)
                edgeHandle(isTopEdge: false, height: geometry.size.height)
            }
            .coordinateSpace(.named(keyboardScreenCropRangeCoordinateSpaceName))
        }
    }

    /// 範囲の端 (edge。画面の高さを 1 とした位置) の、高さ height の画像の中での上からの位置を返す
    private func edgeY(edge: Double, height: CGFloat) -> CGFloat {
        CGFloat(edge / cropRange.visibleBottomEdge) * height
    }

    /// 範囲の端の線と、つかむ印。isTopEdge は上の端か (false なら下の端)、height は画像の高さ。
    /// 上下に引くと、指の位置をその端の位置にした範囲 (keyboardScreenCropRangeSetByUser(cropRange:topEdge:bottomEdge:) で収めたもの) を渡す
    private func edgeHandle(isTopEdge: Bool, height: CGFloat) -> some View {
        /// 指の位置 (画像の中の上からの位置) を、この端の位置にした範囲
        func draggedCropRange(locationY: CGFloat) -> KeyboardScreenCropRange {
            keyboardScreenCropRangeSetByUser(
                cropRange: cropRange,
                topEdge: isTopEdge ? Double(locationY / height) * cropRange.visibleBottomEdge : cropRange.topEdge,
                bottomEdge: isTopEdge ? cropRange.bottomEdge : Double(locationY / height) * cropRange.visibleBottomEdge
            )
        }
        /// この端の、画像の中での上からの位置
        let edgePositionY = edgeY(edge: isTopEdge ? cropRange.topEdge : cropRange.bottomEdge, height: height)
        /// 押せる範囲の上の端。画像の上下の端では、押せる範囲とつかむ印が画像の外へ出ないよう、画像の中に収める (線は端の位置のまま)
        let handleTop = min(max(edgePositionY - keyboardScreenCropRangeHandleHeight / 2, 0), max(height - keyboardScreenCropRangeHandleHeight, 0))
        return ZStack {
            // 3: 画像の上で見失わない太さ
            Rectangle().fill(.red).frame(height: 3).offset(y: edgePositionY - (handleTop + keyboardScreenCropRangeHandleHeight / 2))
            if canAdjust {
                // 44×16: 指でつかめる幅と、線の上に乗る高さ
                Capsule().fill(.red)
                    .frame(width: 44, height: 16)
                    .overlay {
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                    }
            }
        }
        .frame(height: keyboardScreenCropRangeHandleHeight)
        .contentShape(.rect)
        .offset(y: handleTop)
        .allowsHitTesting(canAdjust)
        .highPriorityGesture(
            // minimumDistance 0: 線に触れた時から、画像を上下に送る操作より先に線を動かす
            DragGesture(minimumDistance: 0, coordinateSpace: .named(keyboardScreenCropRangeCoordinateSpaceName))
                .onChanged { onChange(draggedCropRange(locationY: $0.location.y)) }
                .onEnded { onEnded(draggedCropRange(locationY: $0.location.y)) }
        )
        .accessibilityElement()
        // ja: 訳す範囲の上の端 / 訳す範囲の下の端
        .accessibilityLabel(isTopEdge ? Text("Top of the range to translate") : Text("Bottom of the range to translate"))
        .accessibilityIdentifier(isTopEdge ? "keyboard_enlarged_screen_crop_top" : "keyboard_enlarged_screen_crop_bottom")
        // 読み上げにも、動かせない線であることを伝える (読み上げの要素にした後に付ける。前に付けると、要素が押せない状態にならなかった)
        .disabled(!canAdjust)
    }
}

/// 訳す範囲の線の、指で押せる高さ
// 32: 線の上下に 14pt ずつ。押せる面の最小の大きさ (poppoMinimumTapSize) にすると、近づけた 2 本の線のつかむ範囲が重なる
let keyboardScreenCropRangeHandleHeight: CGFloat = 32

/// 訳す範囲の外に重ねる黒の濃さ
// 0.55: 範囲の外の文字がまだ読めて、範囲の中との違いが一目で分かる濃さ (テストの結果を見せたページで owner が見分けられた濃さ)
let keyboardScreenCropRangeDimOpacity = 0.55

/// 訳す範囲の表示の中で、指の位置を測る座標の名前
let keyboardScreenCropRangeCoordinateSpaceName = "keyboardScreenCropRange"

/// 画面に訳文を重ねる表示の状態 (overlayState) のうち、フルアクセスが要ること (「返信を書く」の頼みの案内と同じ文)・待っていること・出せない理由を知らせる文を返す。知らせることが無い状態 (重ねていない・出している) では nil
func keyboardScreenTranslationOverlayStatusText(overlayState: KeyboardScreenTranslationOverlayState) -> LocalizedStringResource? {
    switch overlayState {
    case .hidden, .shown:
        nil
    case .fullAccessRequired:
        keyboardTranslationStatusText(translationState: .fullAccessRequired)
    case .notCapturing:
        // ja: 画面の取り込みが止まっているため、この画面を訳せません
        //
        // 「Poppo」を開いて画面の取り込みを始めてください
        "This screen can't be translated while screen capture is stopped\nOpen '\(LocalizedStringResource("Poppo"))' and start screen capture"
    case .waiting:
        // ja: 訳しています…
        "Translating…"
    case .failed(.noMessages):
        // ja: この画面に文字が見つかりませんでした
        "No text found on this screen"
    case .failed(.languageNotInstalled):
        // ja: 訳す言語のデータが端末に入っていません
        //
        // 「Poppo」を開いて言語をダウンロードしてください
        "The translation language isn't downloaded\nOpen '\(LocalizedStringResource("Poppo"))' to download it"
    case .failed(.untranslatableLanguage):
        // ja: この画面に訳す文がありません
        "Nothing to translate on this screen"
    case .failed(.failed), .failed(.noScreen):
        // ja: この画面を訳せませんでした
        "Couldn't translate this screen"
    case .failed(nil):
        // ja: 「Poppo」から応えがありません
        "No response from '\(LocalizedStringResource("Poppo"))'"
    }
}

/// 翻訳の頼みの状態 (translationState) のうち、フルアクセスが要る・頼めなかった・届いていない・応えがない・作れなかったことを知らせる文を返す。
/// 文は 2 行で、1 行目に起きたこと、2 行目に利用者が次にすることを書く。知らせることが無い状態では nil
func keyboardTranslationStatusText(translationState: KeyboardTranslationState) -> LocalizedStringResource? {
    switch translationState {
    case .fullAccessRequired:
        // ja: 翻訳を頼むにはフルアクセスが必要です
        //
        // 「設定」>「一般」>「キーボード」>「キーボード」>「Poppo」で「フルアクセスを許可」をオンにしてください
        "Full Access is needed to request a translation\nTurn on 'Allow Full Access' in Settings > General > Keyboard > Keyboards > '\(LocalizedStringResource("Poppo"))'"
    case .notSent:
        // ja: 「Poppo」に翻訳を頼めませんでした
        //
        // もう一度「返信を書く」を押してください
        "Couldn't send the request to '\(LocalizedStringResource("Poppo"))'\nTap '\(LocalizedStringResource("Write a reply"))' again"
    case .notReceived:
        // ja: 翻訳の頼みが「Poppo」に届いていません
        //
        // 「Poppo」を開いて画面の取り込みを始め直してください
        "The request didn't reach '\(LocalizedStringResource("Poppo"))'\nOpen '\(LocalizedStringResource("Poppo"))' and start screen capture again"
    case .noResponse:
        // ja: 「Poppo」から応答がありません
        //
        // 画面の取り込みが続いているか確かめてください
        "'\(LocalizedStringResource("Poppo"))' didn't respond\nCheck that screen capture is still running"
    case .noReadingSaved(.noScreen):
        // ja: 読む画面がまだありません
        //
        // チャットを少し動かしてからもう一度「返信を書く」を押してください
        "No screen to read yet\nScroll the chat a little and tap '\(LocalizedStringResource("Write a reply"))' again"
    case .noReadingSaved(.noMessages):
        // ja: 画面にチャットの文字が見つかりませんでした
        //
        // 発言が見える画面にしてからもう一度「返信を書く」を押してください
        "No chat text found on your screen\nShow the messages and tap '\(LocalizedStringResource("Write a reply"))' again"
    case .noReadingSaved(.languageNotInstalled):
        // ja: 訳す言語のデータが端末に入っていません
        //
        // 「Poppo」を開いて言語をダウンロードしてからもう一度「返信を書く」を押してください
        "The translation language isn't downloaded\nOpen '\(LocalizedStringResource("Poppo"))' to download it and tap '\(LocalizedStringResource("Write a reply"))' again"
    case .noReadingSaved(.untranslatableLanguage):
        // ja: このチャットの言語はあなたの言語に翻訳できません
        //
        // 「Poppo」でこのチャットの訳す言語を選び直してください
        "This chat's language can't be translated into your language\nChoose another language for this chat in '\(LocalizedStringResource("Poppo"))'"
    case .noReadingSaved(.failed):
        // ja: 画面のチャットを翻訳できませんでした
        //
        // もう一度「返信を書く」を押してください
        "Couldn't translate the chat on your screen\nTap '\(LocalizedStringResource("Write a reply"))' again"
    case .notCapturing, .ready, .translating:
        nil
    }
}
