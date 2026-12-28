import SwiftUI

/// キーボードに表示する画面。「翻訳」で本体アプリに今の画面の翻訳を頼み、本体アプリが保存した読み取り結果 (発言ごとの翻訳と返信案) を出し、
/// 返信案をタップで入力させる。左に、本体アプリが置いたチャットの一覧のアイコンを並べ、選んだチャットを翻訳の頼みに添える。
/// 「翻訳」の下に、本体アプリが取り込み中に残した画面の小さい画像を新しい順に横に並べ、選んだ画面を翻訳の頼みに添える
struct KeyboardView: View {
    /// システムが「次のキーボードへ切り替えるキー」の表示をキーボード側に求めているか
    let needsInputModeSwitchKey: Bool
    /// 切り替えるキーを押した時に呼ぶ処理。次のキーボードへ切り替える
    let onSwitchKeyboard: () -> Void
    /// 読み取り結果を置くファイルの場所。App Group を使えない時は nil
    let latestReadingFileURL: URL?
    /// 本体アプリが置く、取り込みと翻訳の頼みの状態のファイルの場所。App Group を使えない時は nil
    let keyboardCaptureStatusFileURL: URL?
    /// 本体アプリが置く、左に並べるチャットの一覧のファイルの場所。App Group を使えない時は nil
    let keyboardChatsFileURL: URL?
    /// 本体アプリが置く、「翻訳」の下に並べる画面の小さい画像と一覧のディレクトリの場所。App Group を使えない時は nil
    let keyboardScreensDirectoryURL: URL?
    /// キーボードが今フルアクセスを許可されているかを返す処理。許可されていない間は、「翻訳」を押せず、設定で許可する案内を出す。
    /// 画面を作った後に設定で変わった値にも追従させるため、値ではなく処理で受け取り、表示を更新するたびに呼ぶ
    let hasFullAccess: () -> Bool
    /// 返信案をタップした時に、入力欄へ入れる文を渡して呼ぶ
    let onInsertText: (String) -> Void
    /// 「翻訳」を押した時に、押した時刻と、選ばれているチャットの識別子 (選ばれていない時は nil) と、選ばれている画面を表す値
    /// (keyboardScreenSelectionState(screens:selectedNumbers:)) を渡して呼ぶ処理。
    /// 本体アプリに選ばれている画面の翻訳を頼み、頼めた時に true を返す
    let onRequestTranslation: (_ requestedAt: Date, _ selectedChatID: UUID?, _ screenSelectionState: UInt64) -> Bool
    /// 拡大した画面の画像をタップして訳文を重ねるよう求めた時に、その画面の番号を渡して呼ぶ処理。
    /// 本体アプリに、訳文を重ねた画像を頼み、頼めた時に true を返す
    let onRequestScreenTranslationOverlay: (_ screenNumber: UInt32) -> Bool
    /// 拡大した画面の訳す範囲を利用者が動かし終えた時に、画面の番号と、動かした後の範囲の端 (画面の高さを 1 とした位置) を渡して呼ぶ処理。
    /// 本体アプリに知らせ、知らせられた時に true を返す
    let onRequestScreenCropRange: (_ screenNumber: UInt32, _ topEdge: Double, _ bottomEdge: Double) -> Bool
    /// 最後に頼んだ頼みの結果として見たもの (keyboardTranslationOutcome(translationState:pendingRequestNumber:handledRequestNumber:hasLatestReading:)) が
    /// 決まった時と変わった時に、頼みの番号と見たものを載せた状態の値 (keyboardTranslationOutcomeState(requestNumber:outcome:)) を渡して呼ぶ処理。
    /// 本体アプリに知らせて、診断の記録に残させる
    let onTranslationOutcome: (_ outcomeState: UInt64) -> Void
    /// 最後に頼んだ翻訳の頼みの番号と、頼んだ時刻と、本体アプリへ送れたか。頼んでいない時は nil
    @State private var pendingTranslationRequest: (number: UInt64, requestedAt: Date, isSent: Bool)?
    /// 選んだチャットの識別子 (UUID の文字列)。キーボードを開き直しても選んだままにするため、キーボード拡張の自分の UserDefaults に置く
    /// (本体アプリと共有する場所ではない。フルアクセス無しのキーボードは共有する場所へ書けないため)。
    /// フルアクセス無しでも自分の領域は使える (「No access to the file system apart from the keyboard's own sandbox container, and read-only access to
    /// the containing app's shared containers」 https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard )。
    /// 同じ文書に UserDefaults の記述は無く、フルアクセス無しの実機で、開き直した後も残るかは未確認。残らない時は、選んでいない状態に戻る
    // 既定の空文字は、まだ選んでいないことを表す (どのチャットの識別子とも一致しない)
    @AppStorage(keyboardSelectedChatIDUserDefaultsKey) private var selectedChatIDText = ""
    /// タップで選び直した画面 (keyboardScreenSelectionChangesText)。キーボードを開き直しても選んだままにするため、キーボード拡張の自分の UserDefaults に置く
    /// (置ける根拠と未確認の点は selectedChatIDText と同じ)
    // 既定の空文字は、1 枚も選び直していないことを表す (新しい方から keyboardScreenInitiallySelectedCount 枚が選ばれている)
    @AppStorage(keyboardScreenSelectionChangesUserDefaultsKey) private var screenSelectionChangesText = ""
    /// 「翻訳」の下に並べる画面の小さい画像の控え
    @State private var screenThumbnailCache = KeyboardScreenThumbnailCache()

    var body: some View {
        // 1 秒ごと: キーボードを開いている間に本体アプリが読み取り結果と状態を書き換えた時と、フルアクセスの許可が変わった時に、開き直さなくても追従させるため。
        // 「何分前の内容か」の表示もこの間隔で進む
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            // 一覧を読めない時は空: 左の並びを出さず、チャットを選ばせない
            let chats = keyboardChatsFileURL.map { loadKeyboardChats(fileURL: $0) } ?? []
            // 一覧を読めない時は空: 画面の並びを出さず、本体アプリは最後に受け取った映像を読む
            let screens =
                keyboardScreensDirectoryURL.map { keyboardScreensWithinLifetime(screens: loadKeyboardScreens(directoryURL: $0), now: timeline.date) } ?? []
            let selectedScreenNumbers = selectedKeyboardScreenNumbers(
                screens: screens,
                selectionChanges: keyboardScreenSelectionChanges(text: screenSelectionChangesText)
            )
            let captureStatus = keyboardCaptureStatusFileURL.flatMap { loadKeyboardCaptureStatus(fileURL: $0) }
            let latestReading = latestReadingFileURL.flatMap { loadLatestReading(fileURL: $0) }
            let translationState = keyboardTranslationState(
                captureStatus: captureStatus,
                hasFullAccess: hasFullAccess(),
                pendingRequest: pendingTranslationRequest,
                now: timeline.date
            )
            KeyboardPanelView(
                chats: chats,
                selectedChatID: keyboardSelectedChatID(chats: chats, selectedChatIDText: selectedChatIDText),
                // 選ばれていない状態に戻す時は、既定と同じ空文字を置く
                onSelectChat: { selectedChatIDText = $0?.uuidString ?? "" },
                screens: screens,
                // 場所が無い時は screens も空で、画像は使われない
                screenThumbnails: keyboardScreensDirectoryURL.map { screenThumbnailCache.thumbnails(screens: screens, directoryURL: $0) } ?? [:],
                selectedScreenNumbers: selectedScreenNumbers,
                // 場所が無い時は screens も空で、拡大する画面が無い
                loadLargeScreenImage: { screenNumber in
                    keyboardScreensDirectoryURL.flatMap {
                        UIImage(contentsOfFile: keyboardScreenLargeImageFileURL(directoryURL: $0, number: screenNumber).path)
                    }
                },
                // 場所が無い時は screens も空で、拡大する画面が無い
                loadScreenTranslationOverlay: { screenNumber in
                    (
                        keyboardScreensDirectoryURL.flatMap { loadKeyboardScreenTranslatedImage(directoryURL: $0, number: screenNumber) },
                        keyboardScreensDirectoryURL.flatMap { loadKeyboardScreenTranslationFailure(directoryURL: $0, number: screenNumber) }
                    )
                },
                onRequestScreenTranslationOverlay: onRequestScreenTranslationOverlay,
                // 場所が無い時は screens も空で、拡大する画面が無い
                loadScreenCropRange: { screenNumber in
                    keyboardScreensDirectoryURL.flatMap { loadKeyboardScreenCropRange(directoryURL: $0, number: screenNumber) }
                },
                onRequestScreenCropRange: onRequestScreenCropRange,
                onToggleScreen: { screenNumber in
                    screenSelectionChangesText = keyboardScreenSelectionChangesTextByTap(
                        tappedScreenNumber: screenNumber,
                        selectionChangesText: screenSelectionChangesText,
                        screens: screens
                    )
                },
                latestReading: latestReading,
                translationState: translationState,
                now: timeline.date,
                needsInputModeSwitchKey: needsInputModeSwitchKey,
                onSwitchKeyboard: onSwitchKeyboard,
                onInsertText: onInsertText,
                onRequestTranslation: {
                    let requestedAt = Date()
                    pendingTranslationRequest = (
                        translationRequestNumber(date: requestedAt),
                        requestedAt,
                        onRequestTranslation(
                            requestedAt,
                            keyboardSelectedChatID(chats: chats, selectedChatIDText: selectedChatIDText),
                            keyboardScreenSelectionState(screens: screens, selectedNumbers: selectedScreenNumbers)
                        )
                    )
                }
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

/// キーボードで選ばれているチャットの識別子を返す。selectedChatIDText は、キーボードが覚えておいた識別子 (UUID の文字列。選んでいない時は空文字)。
/// 選んでいない時と、選んだ後に一覧 (chats) から消えたチャットを覚えている時は、選ばれていないものとして nil を返す
nonisolated func keyboardSelectedChatID(chats: [KeyboardChat], selectedChatIDText: String) -> UUID? {
    chats.first { $0.id.uuidString == selectedChatIDText }?.id
}

/// 左の並びのチャット (tappedChatID) を押した後に選ばれているチャットの識別子を返す。selectedChatID は押す前に選ばれていたチャット (選ばれていない時は nil)。
/// 選ばれているチャットをもう一度押した時は、選ばれていない状態 (nil) に戻す
nonisolated func keyboardChatIDSelectedByTap(tappedChatID: UUID, selectedChatID: UUID?) -> UUID? {
    tappedChatID == selectedChatID ? nil : tappedChatID
}

/// キーボードの板。中身 (KeyboardContentView) を、キーボードの高さと地の形にして出す。
/// キーボード拡張 (KeyboardView) と、本体アプリの開発用の通しの再現 (Poppo/Debug/DebugClosedLoopSession.swift。キーボードが映った画面を作る) が同じ見た目を使うため、
/// チャットの一覧・残した画面・読み取り結果・今の時刻を外から渡す形で分けてある
struct KeyboardPanelView: View {
    /// 左に並べるチャット。空の時は左の並びを出さない
    let chats: [KeyboardChat]
    /// 選ばれているチャットの識別子。選ばれていない時は nil
    let selectedChatID: UUID?
    /// 左のチャットを押した時に、選ぶチャットの識別子 (選ばれているチャットを押して外す時は nil) を渡して呼ぶ
    let onSelectChat: (UUID?) -> Void
    /// 「翻訳」の下に並べる画面 (古い順)。空の時は並びを出さない
    let screens: [KeyboardScreen]
    /// 並べる画面の小さい画像 (画面の番号ごと)。画像を読めなかった画面は入っていない
    let screenThumbnails: [UInt32: UIImage]
    /// 翻訳する画面として選ばれている画面の番号
    let selectedScreenNumbers: Set<UInt32>
    /// 並んだ画面を押して拡大する時に、その画面の番号を渡して呼び、拡大して見る画像を受け取る処理。画像を読めない時は nil
    let loadLargeScreenImage: (UInt32) -> UIImage?
    /// 拡大した画面の番号を渡して呼び、本体アプリが作った、文字に訳文を重ねた画像とそれが書かれた時刻 (まだ無い・読めない時は nil) と、
    /// 作れなかった理由とそれが書かれた時刻 (本体アプリが書いていない時は nil) を受け取る処理
    let loadScreenTranslationOverlay: (UInt32) -> (image: (image: UIImage, writtenAt: Date)?, failure: (reason: KeyboardTranslationFailure, writtenAt: Date)?)
    /// 拡大した画面の画像をタップして訳文を重ねるよう求めた時に、その画面の番号を渡して呼ぶ処理。本体アプリに画像を頼み、頼めた時に true を返す
    let onRequestScreenTranslationOverlay: (UInt32) -> Bool
    /// 拡大した画面の訳す範囲 (本体アプリが書いたもの) を、画面の番号から読み込む処理。無い時は nil
    let loadScreenCropRange: (UInt32) -> KeyboardScreenCropRange?
    /// 拡大した画面の訳す範囲を利用者が動かし終えた時に、画面の番号と、動かした後の範囲の端 (画面の高さを 1 とした位置) を渡して呼ぶ処理。
    /// 本体アプリに知らせ、知らせられた時に true を返す
    let onRequestScreenCropRange: (_ screenNumber: UInt32, _ topEdge: Double, _ bottomEdge: Double) -> Bool
    /// 拡大した表示で「この画面を訳す」「この画面を外す」を押した時に、その画面の番号を渡して呼ぶ (選ばれていれば外し、外れていれば選ぶ)
    let onToggleScreen: (UInt32) -> Void
    /// 表示する読み取り結果。保存されていない時は nil
    let latestReading: LatestReading?
    /// 翻訳の頼みの状態。「翻訳」のボタンと、取り込みを始める案内・作っている間の表示を決める
    let translationState: KeyboardTranslationState
    /// 今の時刻。「何分前の内容か」と、読み取り結果が古いかの判定に使う
    let now: Date
    /// システムが「次のキーボードへ切り替えるキー」の表示をキーボード側に求めているか
    let needsInputModeSwitchKey: Bool
    /// 切り替えるキーを押した時に呼ぶ処理
    let onSwitchKeyboard: () -> Void
    /// 返信案をタップした時に、入力欄へ入れる文を渡して呼ぶ
    let onInsertText: (String) -> Void
    /// 「翻訳」のボタンを押した時に呼ぶ処理
    let onRequestTranslation: () -> Void

    var body: some View {
        KeyboardContentView(
            chats: chats,
            selectedChatID: selectedChatID,
            onSelectChat: onSelectChat,
            screens: screens,
            screenThumbnails: screenThumbnails,
            selectedScreenNumbers: selectedScreenNumbers,
            loadLargeScreenImage: loadLargeScreenImage,
            loadScreenTranslationOverlay: loadScreenTranslationOverlay,
            onRequestScreenTranslationOverlay: onRequestScreenTranslationOverlay,
            loadScreenCropRange: loadScreenCropRange,
            onRequestScreenCropRange: onRequestScreenCropRange,
            onToggleScreen: onToggleScreen,
            latestReading: latestReading,
            translationState: translationState,
            now: now,
            needsInputModeSwitchKey: needsInputModeSwitchKey,
            onSwitchKeyboard: onSwitchKeyboard,
            onInsertText: onInsertText,
            onRequestTranslation: onRequestTranslation
        )
        // ?? keyboardPanelHeight: 開発者メニューで高さを選んでいない時 (利用者に配るビルドを含む) と、App Group を使えない時は、決めてある高さにする。
        // 選び直した高さは、キーボードを出し直した時から効く
        .frame(height: keyboardPanelHeightFileURL().flatMap { loadKeyboardPanelHeight(fileURL: $0) } ?? keyboardPanelHeight)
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

/// キーボードの板の高さ (開発者メニューで高さを選んでいない時の値)。
/// 440: 拡大した画面で訳す範囲を選ぶには 340 では狭い、という owner の実機での指摘 (2026-12-28) を受けて 100pt 上げた値。
/// 値は見積もりで、開発者メニューで高さを変えて実機で見比べて決め直す (documents/DIRECTION.md「決めたこと」)。
/// 340 は、返信案 3 つと直前の発言の翻訳が同時に見える高さとして simulator (iPhone 17) で測って置いた前の値
let keyboardPanelHeight: CGFloat = 440

/// キーボードの地の上下の端から中身までの余白。
/// 8: 中身どうしの間隔 (8) と同じにして、限られた高さを余白で使いすぎない
let keyboardContentVerticalPadding: CGFloat = 8

/// 左のチャットの並びの幅 (point)。
/// 48: アイコンを押せる面の最小の大きさ (Apple の Human Interface Guidelines の 44pt) に、選んだ印の枠のぶんを足した幅
let keyboardChatListWidth: CGFloat = 48

/// 画面の並びの、小さい画像の高さ (point)。
/// 56: どの画面か (発言の吹き出しの並び方・キーボードが出ているか) を見分けられ、板の高さ (keyboardPanelHeight) から
/// 「翻訳」の段とこの並びを引いた残りに、返信案 3 つ (約 200pt) が収まる高さ。実機での見え方は確かめていない
let keyboardScreenThumbnailDisplayHeight: CGFloat = 56

/// 画面の並びの、1 枚の画面を押せる面の最小の幅 (point)。
/// 44: 押せる面の最小の大きさ (Apple の Human Interface Guidelines の 44pt)。画面の全体が映った縦長の画像は、高さ 56pt で幅が 26pt 前後になるため
let keyboardScreenMinimumTapWidth: CGFloat = 44

/// キーボードの中身。左にチャットのアイコンの並び (チャットがある時) を、その右に、読み取り結果がある時はその翻訳と返信案を、
/// 無い時は本体アプリで読み取りを始めるよう促す文を出す。取り込み中で、残した画面がある時は、「翻訳」の下に画面の小さい画像の並びを出す
struct KeyboardContentView: View {
    /// 左に並べるチャット。空の時は左の並びを出さない
    let chats: [KeyboardChat]
    /// 選ばれているチャットの識別子。選ばれていない時は nil
    let selectedChatID: UUID?
    /// 左のチャットを押した時に、選ぶチャットの識別子 (選ばれているチャットを押して外す時は nil) を渡して呼ぶ
    let onSelectChat: (UUID?) -> Void
    /// 「翻訳」の下に並べる画面 (古い順)。空の時は並びを出さない
    let screens: [KeyboardScreen]
    /// 並べる画面の小さい画像 (画面の番号ごと)。画像を読めなかった画面は入っていない
    let screenThumbnails: [UInt32: UIImage]
    /// 翻訳する画面として選ばれている画面の番号
    let selectedScreenNumbers: Set<UInt32>
    /// 並んだ画面を押して拡大する時に、その画面の番号を渡して呼び、拡大して見る画像を受け取る処理。画像を読めない時は nil
    let loadLargeScreenImage: (UInt32) -> UIImage?
    /// 拡大した画面の番号を渡して呼び、本体アプリが作った、文字に訳文を重ねた画像とそれが書かれた時刻 (まだ無い・読めない時は nil) と、
    /// 作れなかった理由とそれが書かれた時刻 (本体アプリが書いていない時は nil) を受け取る処理
    let loadScreenTranslationOverlay: (UInt32) -> (image: (image: UIImage, writtenAt: Date)?, failure: (reason: KeyboardTranslationFailure, writtenAt: Date)?)
    /// 拡大した画面の画像をタップして訳文を重ねるよう求めた時に、その画面の番号を渡して呼ぶ処理。本体アプリに画像を頼み、頼めた時に true を返す
    let onRequestScreenTranslationOverlay: (UInt32) -> Bool
    /// 拡大した画面の訳す範囲 (本体アプリが書いたもの) を、画面の番号から読み込む処理。無い時は nil
    let loadScreenCropRange: (UInt32) -> KeyboardScreenCropRange?
    /// 拡大した画面の訳す範囲を利用者が動かし終えた時に、画面の番号と、動かした後の範囲の端 (画面の高さを 1 とした位置) を渡して呼ぶ処理。
    /// 本体アプリに知らせ、知らせられた時に true を返す
    let onRequestScreenCropRange: (_ screenNumber: UInt32, _ topEdge: Double, _ bottomEdge: Double) -> Bool
    /// 拡大した表示で「この画面を訳す」「この画面を外す」を押した時に、その画面の番号を渡して呼ぶ (選ばれていれば外し、外れていれば選ぶ)
    let onToggleScreen: (UInt32) -> Void
    /// 表示する読み取り結果。保存されていない時は nil
    let latestReading: LatestReading?
    /// 翻訳の頼みの状態。「翻訳」のボタンと、取り込みを始める案内・作っている間の表示を決める
    let translationState: KeyboardTranslationState
    /// 今の時刻。「何分前の内容か」と、読み取り結果が古いかの判定に使う
    let now: Date
    /// システムが「次のキーボードへ切り替えるキー」の表示をキーボード側に求めているか
    let needsInputModeSwitchKey: Bool
    /// 切り替えるキーを押した時に呼ぶ処理
    let onSwitchKeyboard: () -> Void
    /// 返信案をタップした時に、入力欄へ入れる文を渡して呼ぶ
    let onInsertText: (String) -> Void
    /// 「翻訳」のボタンを押した時に呼ぶ処理
    let onRequestTranslation: () -> Void
    /// 「何分前の内容か」の文を作る言語と地域
    @Environment(\.locale) private var locale
    /// 拡大して見ている画面の番号と、その画像 (拡大して見る画像を読めなかった時は nil)。拡大していない時は nil。
    /// 頼みの状態 (translationState) が変わった時に nil に戻す
    /// (拡大した表示はキーボードの板の全体に出るため。出したままだと、頼みの失敗の理由や新しい結果が隠れる)
    @State private var enlargedScreen: (number: UInt32, image: UIImage?)?
    /// 拡大して見ている画面に、訳文を重ねるよう求めた時刻と、本体アプリに頼みを知らせられたかと、
    /// 読み込めた訳文を重ねた画像とそれが書かれた時刻 (まだ読み込めていない時は nil)。求めていない時と、元の画面に戻した時は nil。拡大する画面を替えた時と閉じた時に nil に戻す
    @State private var translationOverlayRequest: (requestedAt: Date, isSent: Bool, image: (image: UIImage, writtenAt: Date)?)?
    /// 拡大して見ている画面の訳す範囲 (拡大した時に本体アプリが書いたものを読み、利用者が線を動かすと書き換える)。
    /// 拡大していない時と、範囲を読めなかった時は nil
    @State private var enlargedScreenCropRange: KeyboardScreenCropRange?
    /// 訳す範囲の線から指を離して、本体アプリに範囲を知らせた時刻。知らせていない時と、知らせてから待つ時間を過ぎた後は nil
    @State private var cropRangeRequestedAt: Date?
    /// 訳す範囲の線を指で動かしている途中か
    @State private var isDraggingCropRange = false

    var body: some View {
        Group {
            if let enlargedScreen,
                showsEnlargedKeyboardScreen(enlargedScreenNumber: enlargedScreen.number, translationState: translationState, screens: screens)
            {
                // 拡大した画面は、チャットの並び・「翻訳」のボタン・画面の並びの代わりに、キーボードの板の全体に出す (見える範囲を広げるため)
                enlargedScreenContent(number: enlargedScreen.number, image: enlargedScreen.image)
            } else {
                // 8: チャットの並びと右の中身が別のかたまりに見える間隔 (右の中身の中の段の間隔と同じ)
                HStack(spacing: 8) {
                    if !chats.isEmpty {
                        chatList
                    }
                    readingContent
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, keyboardContentVerticalPadding)
        .onChange(of: translationState) {
            enlargedScreen = nil
            translationOverlayRequest = nil
            enlargedScreenCropRange = nil
            isDraggingCropRange = false
            cropRangeRequestedAt = nil
        }
        // now は 1 秒ごとに進む。訳文を重ねるよう求めている間、本体アプリが書いた画像を読み直す
        // (待っている間に画像が届いた時と、本体アプリが訳す先の言語の選び直しで前の画像を消した・作り直した時に、表示を合わせるため)
        .onChange(of: now) {
            // 拡大している間は、本体アプリが書いた範囲に合わせ続ける (知らせが届かなかった・本体アプリが書けなかった時に手元だけが新しい範囲のままにならず、
            // 本体アプリが遅れて書いた範囲にも追従する)。線を動かしている途中と、知らせてから本体アプリが書き終えるのを待つ間は、手元の範囲のままにする
            // 2 秒: 本体アプリが知らせを受けて範囲と小さい画像を書き終えるのを待つ時間の見積もり (測っていない。過ぎた後に書かれた範囲も、次の読み直しで出る)
            if let requestedAt = cropRangeRequestedAt, now.timeIntervalSince(requestedAt) >= 2 {
                cropRangeRequestedAt = nil
            }
            if let enlargedScreen, !isDraggingCropRange, cropRangeRequestedAt == nil {
                enlargedScreenCropRange = loadScreenCropRange(enlargedScreen.number)
            }
            if let enlargedScreen, let request = translationOverlayRequest {
                let image = loadScreenTranslationOverlay(enlargedScreen.number).image
                if image?.writtenAt != request.image?.writtenAt {
                    translationOverlayRequest = (request.requestedAt, request.isSent, image)
                }
            }
        }
    }

    /// 左のチャットの並び。アイコンと名前を縦に並べ、押すとそのチャットを選ぶ。選ばれているチャットには枠を付け、もう一度押すと外す
    /// (外すと、画面から読んだ名前でチャットを決める)
    private var chatList: some View {
        ScrollView {
            // 8: 隣のチャットの名前とアイコンが、別のチャットのものに見える間隔 (アイコンと名前の間の 2 より広げる)
            VStack(spacing: 8) {
                ForEach(chats) { chat in
                    Button {
                        onSelectChat(keyboardChatIDSelectedByTap(tappedChatID: chat.id, selectedChatID: selectedChatID))
                    } label: {
                        // 2: アイコンとその下の名前が 1 つのチャットに見えるよう詰める
                        VStack(spacing: 2) {
                            // 36: 並びの幅 (48) の中に、選んだ印の枠 (2) と枠までの空き (2) を左右に取って収まる大きさ
                            ChatIconView(title: chat.title, icon: chat.icon, diameter: 36)
                                .padding(4)
                                .overlay {
                                    if chat.id == selectedChatID {
                                        Circle().strokeBorder(.poppoAccent, lineWidth: 2)
                                    }
                                }
                            Text(verbatim: chat.title)
                                .font(.caption2)
                                .lineLimit(1)
                                .foregroundStyle(chat.id == selectedChatID ? Color.poppoAccent : Color.poppoSecondaryText)
                        }
                        .frame(width: keyboardChatListWidth)
                        // 名前が短い時も、並びの幅いっぱいを押せる面にする (文字とアイコンの形だけだと、幅が 44pt に届かない)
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
        // スクロールの端のぼかしを出さない。上の端のチャットのアイコンと名前がぼけて見分けられなくなるため
        // (simulator で、いちばん上のチャットがぼけるのを確かめた)
        .scrollEdgeEffectHidden()
        .frame(width: keyboardChatListWidth)
        .accessibilityIdentifier("keyboard_chat_list")
    }

    /// 画面の並び。本体アプリが取り込み中に残した画面の小さい画像を、新しい順に左から並べる。押すと、その画面をキーボードの板の全体に拡大して出す
    /// (enlargedScreenContent。翻訳する画面に選ぶ・外すは、拡大した表示の中で行う)。選ばれている画面には枠と印を付け、外した画面は薄くする
    private var screenList: some View {
        ScrollView(.horizontal) {
            // 6: 隣の画面と枠がくっつかず、1 度に見える枚数を減らしすぎない間隔
            HStack(spacing: 6) {
                ForEach(Array(screens.reversed().enumerated()), id: \.element.number) { index, screen in
                    Button {
                        enlargedScreen = (screen.number, loadLargeScreenImage(screen.number))
                        translationOverlayRequest = nil
                        enlargedScreenCropRange = loadScreenCropRange(screen.number)
                        isDraggingCropRange = false
                        cropRangeRequestedAt = nil
                    } label: {
                        Group {
                            if let screenThumbnail = screenThumbnails[screen.number] {
                                Image(uiImage: screenThumbnail)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                            } else {
                                // 画像を読めなかった画面も、選ぶ・外すはできるようにする。
                                // 0.6: 画面の全体 (縦横比 0.46 前後) とキーボードより上だけの画像 (0.8 前後) の間の形
                                Rectangle().fill(.poppoSurface)
                                    .aspectRatio(0.6, contentMode: .fit)
                            }
                        }
                        .frame(height: keyboardScreenThumbnailDisplayHeight)
                        .clipShape(.rect(cornerRadius: poppoSmallCornerRadius))
                        // 0.4: 外した画面を、選ばれている画面より薄く見せ、どの画面かはまだ見分けられる濃さ
                        .opacity(selectedScreenNumbers.contains(screen.number) ? 1 : 0.4)
                        .overlay {
                            if selectedScreenNumbers.contains(screen.number) {
                                RoundedRectangle(cornerRadius: poppoSmallCornerRadius).strokeBorder(.poppoAccent, lineWidth: 2)
                            }
                        }
                        // 色の濃さと枠だけに頼らず、選ばれていることを形でも示す
                        .overlay(alignment: .topTrailing) {
                            if selectedScreenNumbers.contains(screen.number) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.poppoOnAccent, .poppoAccent)
                                    .padding(2)
                            }
                        }
                        .frame(minWidth: keyboardScreenMinimumTapWidth)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    // ja: 画面 %lld
                    .accessibilityLabel("Screen \(index + 1)")
                    .accessibilityAddTraits(selectedScreenNumbers.contains(screen.number) ? .isSelected : [])
                    .accessibilityIdentifier("keyboard_screen_\(index)")
                }
            }
        }
        .scrollIndicators(.hidden)
        // スクロールの端のぼかしを出さない (左のチャットの並びと同じく、端の画像がぼけて見分けられなくなるため)
        .scrollEdgeEffectHidden()
        .frame(height: keyboardScreenThumbnailDisplayHeight)
        .accessibilityIdentifier("keyboard_screen_list")
    }

    /// チャットの並びの右の中身。上に「翻訳」のボタンと読み取り結果の古さを、その下に、残した画面の並び (取り込み中で、残した画面がある時) と、
    /// 翻訳と返信案か案内の文を出す
    private var readingContent: some View {
        VStack(spacing: 8) {
            HStack {
                if needsInputModeSwitchKey {
                    Button(action: onSwitchKeyboard) {
                        Image(systemName: "globe")
                            .frame(width: 44, height: 32)
                            .background(.poppoSurface, in: .rect(cornerRadius: poppoSmallCornerRadius))
                    }
                    .buttonStyle(.plain)
                    // ja: 次のキーボード
                    .accessibilityLabel("Next keyboard")
                    .accessibilityIdentifier("keyboard_switch")
                }
                // 取り込み中の時だけ出す。取り込み中でない時は、本体アプリが画面を持っておらず訳せないため、代わりに案内を出す
                if translationState != .notCapturing {
                    Button(action: onRequestTranslation) {
                        Group {
                            if translationState == .translating {
                                HStack(spacing: 6) {
                                    ProgressView()
                                        .controlSize(.small)
                                    // ja: 翻訳中
                                    Text("Translating")
                                }
                            } else {
                                // ja: 翻訳
                                Label("Translate", systemImage: "character.bubble")
                            }
                        }
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .foregroundStyle(.poppoOnAccent)
                        .background(.poppoAccent, in: .rect(cornerRadius: poppoSmallCornerRadius))
                    }
                    .buttonStyle(.plain)
                    .disabled(
                        !canRequestKeyboardTranslation(translationState: translationState, screens: screens, selectedScreenNumbers: selectedScreenNumbers)
                    )
                    .accessibilityIdentifier("keyboard_translate")
                }
                Spacer()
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
            }
            if showsKeyboardScreenList(translationState: translationState, screens: screens) {
                screenList
            }
            translationContent
        }
    }

    /// 並んだ画面の下の中身。頼みの状態を知らせる文 (ある時) と、翻訳と返信案か案内の文を出す
    private var translationContent: some View {
        // 8: 上の段 (「翻訳」のボタンと画面の並び) と同じ間隔
        VStack(spacing: 8) {
            if let translationStatusText = keyboardTranslationStatusText(translationState: translationState) {
                Text(translationStatusText)
                    .font(.caption)
                    .foregroundStyle(.poppoStale)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("keyboard_translation_status")
            }
            if translationState == .notCapturing {
                Spacer()
                // ja: 「Poppo」を開いて画面の取り込みを始めると画面のチャットを翻訳できます
                Text("Open '\(Text("Poppo"))' and start screen capture to translate the chat on your screen")
                    .font(.footnote)
                    .foregroundStyle(.poppoSecondaryText)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("keyboard_not_capturing")
                Spacer()
            } else if let latestReading {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(latestReading.messages.indices, id: \.self) { index in
                                VStack(alignment: .leading, spacing: 2) {
                                    if let speakerName = latestReading.messages[index].speakerName {
                                        Text(verbatim: speakerName)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.poppoSecondaryText)
                                    }
                                    Text(verbatim: latestReading.messages[index].translatedText)
                                        .font(.subheadline)
                                    Text(verbatim: latestReading.messages[index].originalText)
                                        .font(.caption)
                                        .foregroundStyle(.poppoSecondaryText)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .poppoCard()
                        if latestReading.replySuggestions.isEmpty {
                            // ja: 今この端末では返信案を作れません
                            Text("Reply suggestions aren't available on this device right now")
                                .font(.caption)
                                .foregroundStyle(.poppoSecondaryText)
                        } else {
                            ForEach(latestReading.replySuggestions.indices, id: \.self) { index in
                                Button {
                                    onInsertText(latestReading.replySuggestions[index].text)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: latestReading.replySuggestions[index].text)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.poppoAccent)
                                        Text(verbatim: latestReading.replySuggestions[index].meaning)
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
                        }
                    }
                }
                // 返信案と、返信案が答える直前の発言が下にあるため、開いた時に下の端を見せる
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                // 中身が高さより短い時 (返信案が無い時など) は上に寄せる。役割を分けずに下の端を指定すると、短い中身も下に寄り、
                // 上に大きな空きができる (simulator で、返信案なしの見本が下に寄るのを確かめた)
                .defaultScrollAnchor(.top, for: .alignment)
                // スクロールの端のぼかしを出さない。上の端にかかった発言の翻訳がぼけて読めなくなるため
                // (simulator で、上の端の 1 行がぼけるのを確かめた)
                .scrollEdgeEffectHidden()
            } else {
                Spacer()
                // ja: 「翻訳」を押すと画面のチャットの翻訳と返信案がここに出ます
                Text("Tap '\(Text("Translate"))' to see translations and reply suggestions for the chat on your screen")
                    .font(.footnote)
                    .foregroundStyle(.poppoSecondaryText)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("keyboard_no_reading")
                Spacer()
            }
        }
    }

    /// 拡大した画面の表示。キーボードの板の全体を使い、上の左に元の表示へ戻るボタン (左向きの山形)、右に「この画面を訳す」「この画面を外す」(翻訳する画面に選ぶ・外す) を、その下に、
    /// 画面の画像 (image。無い時は地の色の面) を幅いっぱいに出し、上下に送って見られるようにする。number は拡大している画面の番号。
    /// 画像をタップすると、文字に訳文を重ねた画像に替える (本体アプリに頼み、画像が届くまで元の画像の上に待っている印を出す。出せない時は理由を出す)。
    /// もう一度タップすると元の画像に戻す
    private func enlargedScreenContent(number: UInt32, image: UIImage?) -> some View {
        let translationOverlayState = keyboardScreenTranslationOverlayState(
            requestedAt: translationOverlayRequest?.requestedAt,
            canRequest: translationState != .fullAccessRequired,
            // ?? false: 求めていない時は requestedAt が nil で、この値は使われない
            isRequestSent: translationOverlayRequest?.isSent ?? false,
            hasTranslatedImage: translationOverlayRequest?.image != nil,
            // 待っている間だけ、本体アプリが書いた作れなかった理由を読む
            failure: translationOverlayRequest.flatMap { $0.image == nil ? loadScreenTranslationOverlay(number).failure : nil },
            now: now
        )
        // 8: ふだんの中身の段の間隔 (「翻訳」のボタンと画面の並びの間) と同じ
        return VStack(spacing: 8) {
            HStack {
                Button {
                    enlargedScreen = nil
                    translationOverlayRequest = nil
                    enlargedScreenCropRange = nil
                    isDraggingCropRange = false
                    cropRangeRequestedAt = nil
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.poppoAccent)
                        // 44: 指で押せる幅 (Apple の Human Interface Guidelines の、押せる要素の最小の大きさ 44pt)。32: 「翻訳」のボタンの高さと同じ
                        .frame(minWidth: 44, minHeight: 32, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                // ja: 閉じる
                .accessibilityLabel(Text("Close"))
                .accessibilityIdentifier("keyboard_enlarged_screen_close")
                Spacer()
                Button {
                    onToggleScreen(number)
                } label: {
                    Label {
                        if selectedScreenNumbers.contains(number) {
                            // ja: この画面を外す
                            Text("Don't translate this screen")
                        } else {
                            // ja: この画面を訳す
                            Text("Translate this screen")
                        }
                    } icon: {
                        Image(systemName: selectedScreenNumbers.contains(number) ? "checkmark.circle.fill" : "circle")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.poppoAccent)
                    // 32: 「翻訳」のボタンの高さと同じ
                    .frame(minHeight: 32)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selectedScreenNumbers.contains(number) ? .isSelected : [])
                .accessibilityIdentifier("keyboard_enlarged_screen_toggle")
            }
            ScrollView {
                Group {
                    if let image {
                        // ?? image: 訳文を重ねた画像をまだ読み込めていない間は、元の画像を出す
                        Image(uiImage: translationOverlayRequest?.image?.image ?? image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .contentShape(.rect)
                            .onTapGesture {
                                if translationOverlayRequest != nil {
                                    translationOverlayRequest = nil
                                } else {
                                    // 画像が既にある時も頼む (本体アプリが、訳す先の言語が選び直されていれば作り直し、同じなら何もしない)。
                                    // フルアクセスを許可されていない時は頼まない (頼みを知らせられず、許可の案内を出すため)
                                    translationOverlayRequest = (
                                        now, translationState != .fullAccessRequired && onRequestScreenTranslationOverlay(number),
                                        loadScreenTranslationOverlay(number).image
                                    )
                                }
                            }
                            .accessibilityAddTraits(.isButton)
                            // ja: 訳文を重ねる
                            .accessibilityLabel(Text("Show translation on the screen"))
                            .accessibilityAddTraits(translationOverlayState == .shown ? .isSelected : [])
                            .accessibilityIdentifier("keyboard_enlarged_screen_image")
                            .overlay {
                                if let enlargedScreenCropRange {
                                    KeyboardScreenCropRangeOverlay(
                                        cropRange: enlargedScreenCropRange,
                                        // フルアクセスを許可されていない時は動かせない (本体アプリに知らせられないため)
                                        canAdjust: translationState != .fullAccessRequired,
                                        onChange: {
                                            self.enlargedScreenCropRange = $0
                                            isDraggingCropRange = true
                                        },
                                        // 知らせられなかった時は待たず、次の読み直しで、本体アプリが書いてある範囲に戻る
                                        onEnded: {
                                            isDraggingCropRange = false
                                            // Date(): now は 1 秒ごとの予定の時刻で、実際の時刻より最大 1 秒古いため、待つ時間の起点にしない
                                            cropRangeRequestedAt = onRequestScreenCropRange(number, $0.topEdge, $0.bottomEdge) ? Date() : nil
                                        }
                                    )
                                }
                            }
                    } else {
                        // 画像を読めなかった画面も、選ぶ・外すはできるようにする (並びの画像を読めなかった時と同じく、地の色の面を出す)。
                        // 0.46: iPhone の画面の縦横比 (iPhone 17 で 402:874) に近い形
                        Rectangle().fill(.poppoSurface)
                            .aspectRatio(0.46, contentMode: .fit)
                    }
                }
                .frame(maxWidth: .infinity)
                .clipShape(.rect(cornerRadius: poppoSmallCornerRadius))
            }
            // スクロールの端のぼかしを出さない (端にかかった文字がぼけて読めなくなるため。翻訳の一覧と同じ)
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
                    // 8: 送る枠の上の端から離す (枠の角の丸みと、上の段のボタンにかからない間隔。ふだんの中身の段の間隔と同じ)
                    .padding(.top, 8)
                    .accessibilityIdentifier("keyboard_enlarged_screen_translation_status")
                }
            }
            .accessibilityIdentifier("keyboard_enlarged_screen")
        }
    }
}

/// 拡大した画面の画像に重ねる、訳す範囲の表示。範囲の外 (切り落とす部分) を暗くし、範囲の上の端と下の端に線を引く。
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
    }
}

/// 訳す範囲の線の、指で押せる高さ
// 32: 線の上下に 14pt ずつ。44pt (Apple の Human Interface Guidelines の押せる要素の大きさ) にすると、近づけた 2 本の線のつかむ範囲が重なる
let keyboardScreenCropRangeHandleHeight: CGFloat = 32

/// 訳す範囲の外に重ねる黒の濃さ
// 0.55: 範囲の外の文字がまだ読めて、範囲の中との違いが一目で分かる濃さ (テストの結果を見せたページで owner が見分けられた濃さ)
let keyboardScreenCropRangeDimOpacity = 0.55

/// 訳す範囲の表示の中で、指の位置を測る座標の名前
let keyboardScreenCropRangeCoordinateSpaceName = "keyboardScreenCropRange"

/// 拡大した画面に訳文を重ねる表示の状態 (overlayState) のうち、フルアクセスが要ること (「翻訳」の頼みの案内と同じ文)・待っていること・出せない理由を知らせる文を返す。知らせることが無い状態 (重ねていない・出している) では nil
func keyboardScreenTranslationOverlayStatusText(overlayState: KeyboardScreenTranslationOverlayState) -> LocalizedStringResource? {
    switch overlayState {
    case .hidden, .shown:
        nil
    case .fullAccessRequired:
        keyboardTranslationStatusText(translationState: .fullAccessRequired)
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
        // もう一度「翻訳」を押してください
        "Couldn't send the request to '\(LocalizedStringResource("Poppo"))'\nTap '\(LocalizedStringResource("Translate"))' again"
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
        // チャットを少し動かしてからもう一度「翻訳」を押してください
        "No screen to read yet\nScroll the chat a little and tap '\(LocalizedStringResource("Translate"))' again"
    case .noReadingSaved(.noMessages):
        // ja: 画面にチャットの文字が見つかりませんでした
        //
        // 発言が見える画面にしてからもう一度「翻訳」を押してください
        "No chat text found on your screen\nShow the messages and tap '\(LocalizedStringResource("Translate"))' again"
    case .noReadingSaved(.languageNotInstalled):
        // ja: 訳す言語のデータが端末に入っていません
        //
        // 「Poppo」を開いて言語をダウンロードしてからもう一度「翻訳」を押してください
        "The translation language isn't downloaded\nOpen '\(LocalizedStringResource("Poppo"))' to download it and tap '\(LocalizedStringResource("Translate"))' again"
    case .noReadingSaved(.untranslatableLanguage):
        // ja: このチャットの言語はあなたの言語に翻訳できません
        //
        // 「Poppo」でこのチャットの訳す言語を選び直してください
        "This chat's language can't be translated into your language\nChoose another language for this chat in '\(LocalizedStringResource("Poppo"))'"
    case .noReadingSaved(.failed):
        // ja: 画面のチャットを翻訳できませんでした
        //
        // もう一度「翻訳」を押してください
        "Couldn't translate the chat on your screen\nTap '\(LocalizedStringResource("Translate"))' again"
    case .notCapturing, .ready, .translating:
        nil
    }
}
