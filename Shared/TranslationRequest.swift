import Foundation
import notify

/// キーボードの「返信を書く」の頼みを本体アプリに知らせる Darwin notification の名前。
/// 頼みの番号 (translationRequestNumber(date:)) を、この名前の Darwin notification の状態の値 (64 ビット) に載せてから知らせる。
/// 知らせは取りこぼしやまとめられることがある (SDK の usr/include/notify.h: 「Notifications may be coalesced in some cases.」) ため、
/// 本体アプリは届いた時に状態の値を読み、最後の頼みだけを扱う
let translationRequestDarwinNotificationName = "com.bannzai.poppo.translation-request"

#if DEBUG
/// キーボードが頼みを本体アプリへ送れなかった後に、状態の値を置く・読む・知らせるの各手順を 1 つずつ試し、それぞれの結果を空白で区切った 1 つの文にして返す。
/// 実機のキーボードでどの手順が失敗するかを、キーボードの画面で読むための文 (キーボードは共有の場所に書いておらず、状態の値も置けない時は本体アプリの診断の記録に残せないため)。
/// 文は `fullAccess=<hasFullAccess> setNumber=<結果> setChat=<結果> setScreens=<結果> getNumber=<結果> post=<結果>` の形。
/// 結果は notify.h の NOTIFY_STATUS_* の数 (0 が成功、7 が NOTIFY_STATUS_NOT_AUTHORIZED)。
/// 状態の値を置く手順は、token が nil の時 (登録できなかった時) は置かずに、その名前の登録 (notify_register_check) を試し直した結果を
/// `noToken(register=<結果>)` の形で出す。番号を読む手順は、token が nil の時は `noToken`。
/// hasFullAccess はキーボードがフルアクセスを持つか。selectedChatID と screenSelectionState は、送れなかった頼みで置こうとした値。
/// 3 つの token は、キーボードが頼みを送るのに使った状態の token (postTranslationRequest に渡したもの)。
/// 状態の値を置く手順は、前の頼みを壊さない条件でだけ試し、条件に合わない手順は試さずに `skipped` にする。
/// 番号は 3 つの token がそろっている時だけ、頼みを表さない値 (translationRequestNumberNotRequested) を置く
/// (そろっていない時は postTranslationRequest も何も置かないため。置くと、本体アプリがまだ読んでいない前の頼みの番号を消す)。
/// チャットと画面は、番号を頼みを表さない値に置けた時だけ置く
/// (置けていないのに置くと、前の頼みの番号と今回のチャット・画面が組になって残り、本体アプリが前の頼みを今回のチャット・画面で作る)。
/// postNotificationName は知らせる手順で送る Darwin notification の名前で、キーボードは頼みの名前 (translationRequestDarwinNotificationName) を渡す
/// (テストは、頼みを受け取るテストに届かないよう、テストだけの名前を渡す)。
/// 知らせる手順は、番号を頼みを表さない値に置けた時は postNotificationName で送り、結果を `post=<結果>` で出す
/// (チャットか画面を置けなかった時も送る。本体アプリは番号を読んで頼みとして扱わない: readTranslationRequestStates)。
/// 置けなかった時は、postNotificationName で送ると本体アプリが前の頼みの番号を読み直すため、末尾に `-probe` を付けた誰も受け取らない名前で送り、
/// 結果を `post=probe:<結果>` で出す (状態の値を置けない時にも、知らせることはできるかを読むため)
func translationRequestFailureDiagnosisText(
    hasFullAccess: Bool,
    selectedChatID: UUID?,
    screenSelectionState: UInt64,
    selectedChatNotifyToken: Int32?,
    selectedScreensNotifyToken: Int32?,
    translationRequestNotifyToken: Int32?,
    postNotificationName: String
) -> String {
    let numberStepText = translationRequestFailureDiagnosisStepText(
        notifyToken: translationRequestNotifyToken,
        notificationName: translationRequestDarwinNotificationName,
        isAttempted: selectedChatNotifyToken != nil && selectedScreensNotifyToken != nil,
        state: translationRequestNumberNotRequested
    )
    let isNumberCleared = numberStepText == String(NOTIFY_STATUS_OK)
    var readState: UInt64 = 0
    return [
        "fullAccess=\(hasFullAccess)",
        "setNumber=\(numberStepText)",
        "setChat=\(translationRequestFailureDiagnosisStepText(notifyToken: selectedChatNotifyToken, notificationName: keyboardSelectedChatDarwinNotificationName, isAttempted: isNumberCleared, state: chatSelectionState(chatID: selectedChatID)))",
        "setScreens=\(translationRequestFailureDiagnosisStepText(notifyToken: selectedScreensNotifyToken, notificationName: keyboardSelectedScreensDarwinNotificationName, isAttempted: isNumberCleared, state: screenSelectionState))",
        "getNumber=\(translationRequestNotifyToken.map { String(notify_get_state($0, &readState)) } ?? "noToken")",
        "post=\(isNumberCleared ? String(notify_post(postNotificationName)) : "probe:\(notify_post("\(postNotificationName)-probe"))")",
    ].joined(separator: " ")
}

/// translationRequestFailureDiagnosisText の、状態の値を置く 1 つの手順の結果の文を返す。
/// notifyToken が nil の時は、状態の値を置かずに、notificationName (その token の Darwin notification の名前) の登録を試し直し、
/// notify_register_check の結果を `noToken(register=<結果>)` の形で返す (試し直しで登録できた token は取り消す)。
/// isAttempted が false の時 (この手順を試す条件に合わない時) は、状態の値を置かずに `skipped` を返す。
/// それ以外の時は notifyToken の状態の値に state を置き、notify_set_state の結果 (NOTIFY_STATUS_* の数) を返す
private func translationRequestFailureDiagnosisStepText(notifyToken: Int32?, notificationName: String, isAttempted: Bool, state: UInt64) -> String {
    guard let notifyToken else {
        var registeredNotifyToken: Int32 = 0
        let registerStatus = notify_register_check(notificationName, &registeredNotifyToken)
        // UInt32(...): notify_register_check は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
        if registerStatus == UInt32(NOTIFY_STATUS_OK) {
            notify_cancel(registeredNotifyToken)
        }
        return "noToken(register=\(registerStatus))"
    }
    guard isAttempted else {
        return "skipped"
    }
    return String(setDarwinNotificationState(notifyToken: notifyToken, state: state))
}
#endif

/// キーボードの「返信を書く」の頼みに付ける番号を、頼んだ時刻 (date) から作って返す。
/// キーボードの拡張は開くたびに作り直されることがあり、番号を覚えておけないため、時刻 (1970 年からのミリ秒) を番号にする。
/// 同じ端末の中で後に頼んだものほど大きくなり、ミリ秒の単位で重ならない
func translationRequestNumber(date: Date) -> UInt64 {
    UInt64(max(0, date.timeIntervalSince1970 * 1000).rounded())
}

/// 頼みの番号 (requestNumber。translationRequestNumber(date:) が作った値) から、キーボードが頼んだ時刻を戻して返す (ミリ秒の単位)
func translationRequestDate(requestNumber: UInt64) -> Date {
    Date(timeIntervalSince1970: TimeInterval(requestNumber) / 1000)
}

/// 頼みの番号の状態の値のうち、頼みを表さない値。キーボードが番号を載せる前と、キーボードが頼みの値の組 (選ばれているチャット・選ばれている画面・番号) を
/// 書いている途中にこの値になり、本体アプリはこの値の時に頼みを扱わない。
/// 0: キーボードが番号を載せる前に本体アプリが読む値と同じにして、頼みを表さない値を 1 つにするため (頼みの番号は 1970 年からのミリ秒で、0 にならない)
nonisolated let translationRequestNumberNotRequested: UInt64 = 0

/// キーボードの「返信を書く」の頼みを本体アプリに知らせ、知らせられた時に true を返す。requestedAt は頼んだ時刻で、頼みの番号 (translationRequestNumber(date:)) にする。
/// selectedChatID は選ばれているチャットの識別子 (選ばれていない時は nil)、screenSelectionState は選ばれている画面を表す値
/// (keyboardScreenSelectionState(screens:selectedNumbers:))。
/// selectedChatNotifyToken・selectedScreensNotifyToken・translationRequestNotifyToken は、keyboardSelectedChatDarwinNotificationName・
/// keyboardSelectedScreensDarwinNotificationName・translationRequestDarwinNotificationName の状態の値を置くための token
/// (registerDarwinNotificationStateToken(notificationName:)。登録できなかった時は nil)。
/// 番号の状態の値を先に translationRequestNumberNotRequested にしてから、選ばれているチャット (chatSelectionState(chatID:))・選ばれている画面を
/// それぞれの状態の値に載せ、最後に番号を載せてから知らせる (本体アプリが、まだ扱っていない前の頼みの番号と、この頼みで選んだチャット・画面を
/// 組にして読まないため。本体アプリの読み方は readTranslationRequestStates)。
/// token が無い時と、どれかの状態の値を置けなかった時は、知らせず false を返す
/// (知らせると、本体アプリが番号を読めないか、前の頼みで選ばれていたチャットか画面で作ってしまうため)
func postTranslationRequest(
    requestedAt: Date,
    selectedChatID: UUID?,
    screenSelectionState: UInt64,
    selectedChatNotifyToken: Int32?,
    selectedScreensNotifyToken: Int32?,
    translationRequestNotifyToken: Int32?
) -> Bool {
    // UInt32(...): notify_set_state は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
    guard let selectedChatNotifyToken, let selectedScreensNotifyToken, let translationRequestNotifyToken,
        setDarwinNotificationState(notifyToken: translationRequestNotifyToken, state: translationRequestNumberNotRequested) == UInt32(NOTIFY_STATUS_OK),
        setDarwinNotificationState(notifyToken: selectedChatNotifyToken, state: chatSelectionState(chatID: selectedChatID)) == UInt32(NOTIFY_STATUS_OK),
        setDarwinNotificationState(notifyToken: selectedScreensNotifyToken, state: screenSelectionState) == UInt32(NOTIFY_STATUS_OK),
        setDarwinNotificationState(notifyToken: translationRequestNotifyToken, state: translationRequestNumber(date: requestedAt)) == UInt32(NOTIFY_STATUS_OK)
    else {
        return false
    }
    return postDarwinNotification(notificationName: translationRequestDarwinNotificationName)
}

/// 本体アプリが、キーボードの「返信を書く」の頼みを扱い終えたのに、読み取り結果 (LatestReading) を作れなかった理由。
/// キーボードは、理由ごとに、利用者が次に何をすればよいかを出す (keyboardTranslationStatusText(translationState:))
enum KeyboardTranslationFailure: String, Codable, Equatable, CaseIterable, Error {
    /// 読む画面が無い (今の取り込みで映像をまだ 1 枚も受け取っていない・選ばれた画面がもう残っていない)
    case noScreen
    /// 読んだ画面に発言が見つからなかった
    case noMessages
    /// 訳す言語のデータが端末に入っていない
    case languageNotInstalled
    /// 発言の言語を、訳す先の言語へ翻訳できない (Translation が対応していない組)
    case untranslatableLanguage
    /// そのほかの失敗 (文字の読み取り・翻訳・返信案の生成・保存の失敗)
    case failed
}

/// 本体アプリが、キーボードに読ませるために App Group に置く、取り込みとキーボードの「返信を書く」の頼みの状態。
/// フルアクセスを許可されていないキーボードは共有の場所に書けないため、本体アプリだけが書く
struct KeyboardCaptureStatus: Codable, Equatable {
    /// 本体アプリが今の取り込みを始めた時刻。取り込み中でない時は nil で、キーボードは翻訳を頼めず、取り込みを始める案内を出す。
    /// キーボードは、この時刻より前に頼んだ頼み (前の取り込みの頼みで、本体アプリはもう扱わない) を待たない
    let captureStartedAt: Date?
    /// 本体アプリが最後に受け取った頼みの番号 (translationRequestNumber(date:))。今の取り込みでまだ受け取っていない時は nil。
    /// キーボードは、頼んだ番号がここに出ない時に、頼みが本体アプリに届いていないことを出す
    let receivedTranslationRequestNumber: UInt64?
    /// 本体アプリが最後に扱い終えた頼みの番号 (translationRequestNumber(date:))。まだ扱っていない時は nil
    let handledTranslationRequestNumber: UInt64?
    /// 最後に扱い終えた頼みで、読み取り結果 (LatestReading) を作れなかった理由。作れた時と、まだ扱っていない時は nil
    let handledTranslationRequestFailure: KeyboardTranslationFailure?
}

/// キーボードと共有する場所に置く、取り込みと翻訳の頼みの状態のファイル。App Group を使えない時は nil
func keyboardCaptureStatusFileURL() -> URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?
        .appendingPathComponent("keyboard-capture-status.json")
}

/// keyboardCaptureStatus を fileURL に保存する。前の状態は上書きされる
func save(keyboardCaptureStatus: KeyboardCaptureStatus, fileURL: URL) throws {
    try JSONEncoder().encode(keyboardCaptureStatus).write(to: fileURL, options: .atomic)
}

/// fileURL から取り込みと翻訳の頼みの状態を読み込む。ファイルが無い・壊れている時は nil
func loadKeyboardCaptureStatus(fileURL: URL) -> KeyboardCaptureStatus? {
    (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(KeyboardCaptureStatus.self, from: $0) }
}

/// キーボードに出す、翻訳の頼みの状態
enum KeyboardTranslationState: Equatable {
    /// 本体アプリが取り込み中でない (状態のファイルが無い時を含む)。取り込みを始める案内を出す
    case notCapturing
    /// 取り込み中だが、キーボードがフルアクセスを許可されていない。フルアクセスの無いキーボードは、本体アプリへ翻訳の頼みを知らせられない
    /// (実機で、Darwin notification の登録と送信が NOTIFY_STATUS_SERVER_NOT_FOUND で失敗する。2026-12-20 の測定:
    /// https://github.com/bannzai/poppo/issues/159#issuecomment-7882195174 )。「返信を書く」は押せず、設定でフルアクセスを許可する案内を出す
    case fullAccessRequired
    /// 取り込み中で、頼んでいない。「返信を書く」を押せる
    case ready
    /// 頼んだ後、本体アプリがまだ扱い終えていない
    case translating
    /// キーボードが頼みを本体アプリへ送れなかった (postTranslationRequest が false を返した)
    case notSent
    /// 頼んでから keyboardTranslationRequestReceiptTimeout 秒経っても、本体アプリが頼みを受け取っていない
    case notReceived
    /// 本体アプリが頼みを扱い終えたが、読み取り結果を作れなかった。値は作れなかった理由
    case noReadingSaved(KeyboardTranslationFailure)
    /// 本体アプリは頼みを受け取ったが、頼んでから keyboardTranslationRequestTimeout 秒経っても扱い終えない
    case noResponse
}

/// ある画面の「返信を書く」を押せるかを返す。isRequestedScreen は、その画面が、今の頼みの結果を出す画面 (最後に押した画面) か。
/// 作っている間は、頼んだ画面のボタンだけ押せず (同じ頼みを重ねない)、ほかの画面のボタンは押せる (押すと、その画面の頼みに替わり、前の画面の結果は出ない)。
/// 本体アプリに頼めない間 (canRequestKeyboardScreenWork) は、どの画面も押せない
func canRequestKeyboardReply(translationState: KeyboardTranslationState, isRequestedScreen: Bool) -> Bool {
    !(translationState == .translating && isRequestedScreen) && canRequestKeyboardScreenWork(translationState: translationState)
}

/// キーボードが、残した画面についての頼み (返信を書く・訳文を重ねた画像を作る・訳す範囲を直す) を本体アプリに出せるかを返す。
/// 取り込みが止まっている間 (本体アプリは、止まった後の頼みを扱わない。止まる前に残した画面を見ることだけできる) と、
/// フルアクセスを許可されていない間 (本体アプリへ頼みを知らせられない) は出せない
func canRequestKeyboardScreenWork(translationState: KeyboardTranslationState) -> Bool {
    translationState != .notCapturing && translationState != .fullAccessRequired
}

/// 頼みの状態か読み取り結果が変わった時の、「返信を書く」を押した記録を返す。replyRequest は今の記録 (最後に押した画面の番号・押した時刻
/// (押していない時は nil)・その頼みで出来た読み取り結果の読んだ時刻 (まだ覚えていない時は nil))、isLastHandledRequestOwn は、
/// 本体アプリが最後に扱い終えた頼みが、このキーボードが最後に頼んだ頼みか。
/// - 取り込み中でない時は、押していない記録にする (取り込みを始め直した時に、前の回の頼みの状態と結果を出さない)
/// - 押していない時・結果を覚えた後・扱い終えていない時 (.ready でない: 作っている・作れなかった・届いていない) は、今の記録のまま
///   (覚えた後は、後から読み取り結果が入れ替わっても変えない)
/// - 扱い終えた時 (.ready。作っている状態からでも、応答が無いと出した後に遅れて扱い終えた時でも) は、最後に扱い終えた頼みが自分の頼みで、
///   いちばん新しい読み取り結果 (latestReading) が押した後に読まれたものなら、その読んだ時刻を覚える。
///   最後に扱い終えた頼みが自分の頼みなのに、その読み取り結果をまだ読めていない時 (ファイルを読めなかった等) は、今の記録のまま (次の読み直しで覚える)。
///   最後に扱い終えた頼みが自分の頼みでない時 (撮ったスクリーンショットなど、別の頼みが後から扱われた・取り込みを始め直して前の回の頼みが
///   無かったことになった) は、押していない記録にする (別の読み取り結果を、押した頼みの結果として出さない)
func keyboardReplyRequestAfterUpdate(
    replyRequest: (screenNumber: UInt32?, requestedAt: Date?, resultCapturedAt: Date?),
    translationState: KeyboardTranslationState,
    isLastHandledRequestOwn: Bool,
    latestReading: LatestReading?
) -> (screenNumber: UInt32?, requestedAt: Date?, resultCapturedAt: Date?) {
    guard translationState != .notCapturing else {
        return (nil, nil, nil)
    }
    guard let requestedAt = replyRequest.requestedAt, replyRequest.resultCapturedAt == nil, translationState == .ready else {
        return replyRequest
    }
    guard isLastHandledRequestOwn else {
        return (nil, nil, nil)
    }
    guard let latestReading, latestReading.capturedAt >= requestedAt else {
        return replyRequest
    }
    return (replyRequest.screenNumber, requestedAt, latestReading.capturedAt)
}

/// 頼みの結果が新しく出た時に、結果とボタンが見える所まで送る画面の番号を返す (送らない時は nil)。結果が新しく出るのは次の 3 つの時。
/// - 頼みの状態が、作っている状態 (.translating) のほかの状態に変わった時 (oldTranslationState と translationState が違う)。返信案が出来た時・
///   作れなかった時・頼みを本体アプリへ送れなかった時 (作っている状態を通らない)・応答が無いと出した後に遅れて扱い終えた時を含む
/// - 状態が変わらないまま、頼みで出来た読み取り結果を覚えた時 (読んだ時刻が、変わる前 (oldResultCapturedAt) は nil で、
///   変わった後 (resultCapturedAt) は nil でない)
/// - 「返信を書く」を新しく押し (isNewlyRequested)、その頼みを本体アプリへ送れなかった時 (.notSent)。前の頼みも送れていなかった時は、
///   状態が .notSent のまま変わらず、読み取り結果も届かない
///
/// そのどれかで、今見ている画面 (shownScreenNumber) にその結果を出している時 (showsReplyResultOnShownScreen) だけ、今見ている画面の番号を返す。
/// 結果が新しく出ていない時と、ほかの画面を見ている時は nil (見える画面が替わっただけでは送らない)
func keyboardScreenNumberRevealingReplyResult(
    oldTranslationState: KeyboardTranslationState,
    translationState: KeyboardTranslationState,
    oldResultCapturedAt: Date?,
    resultCapturedAt: Date?,
    isNewlyRequested: Bool,
    shownScreenNumber: UInt32?,
    showsReplyResultOnShownScreen: Bool
) -> UInt32? {
    guard showsReplyResultOnShownScreen else {
        return nil
    }
    if (oldTranslationState != translationState && translationState != .translating) || (isNewlyRequested && translationState == .notSent) {
        return shownScreenNumber
    }
    return oldResultCapturedAt == nil && resultCapturedAt != nil ? shownScreenNumber : nil
}

/// 番号 screenNumber の画面に渡す、結果とボタンが見える所まで送った回数を返す。replyResultReveal は、最後に送った画面の番号と、
/// どの画面かを問わず送った回数の合計。最後に送った画面にはその合計を、ほかの画面には 0 を返す (渡した数が増えた画面だけが送る)
func keyboardReplyResultRevealCount(replyResultReveal: (screenNumber: UInt32?, count: Int), screenNumber: UInt32) -> Int {
    replyResultReveal.screenNumber == screenNumber ? replyResultReveal.count : 0
}

/// 「返信を書く」を押した画面に出す読み取り結果を返す。latestReading はいちばん新しい読み取り結果、
/// resultCapturedAt は、押した頼みで出来た読み取り結果の読んだ時刻 (まだ出来ていない・作れなかった時は nil)。
/// いちばん新しい読み取り結果が、押した頼みで出来たもの (読んだ時刻が同じ) の時だけ返す。ほかの画面の頼みや、後から撮ったスクリーンショットで
/// 読み取り結果が入れ替わった時は nil (別の画面の返信案を、押した画面の返信案として出さない)
nonisolated func keyboardReplyResultReading(latestReading: LatestReading?, resultCapturedAt: Date?) -> LatestReading? {
    latestReading.flatMap { $0.capturedAt == resultCapturedAt ? $0 : nil }
}

/// キーボードに、返信案の表示を重ねて出すかを返す。isOpened は、利用者が返信案の表示を開いているか。
/// 取り込み中でない時は、開いていても出さない (本体アプリが読み取り結果を消していて出す返信案が無く、下の、取り込みを始める案内を隠さないため)
func showsKeyboardReplies(isOpened: Bool, translationState: KeyboardTranslationState) -> Bool {
    isOpened && translationState != .notCapturing
}

/// キーボードが翻訳を頼んでから、本体アプリが扱い終えるのを待つ秒数。過ぎたら、本体アプリが応えないことを出す。
/// 60 秒: 端末内の翻訳と返信案の生成が背面の実機でどれだけかかるかは測っていない。測ってあるのは端末の外のモデルの API だけで、
/// 返るまでの最も遅かった値は 14.96 秒 (documents/evaluation/2026-11-22-reply-model-benchmark.md の gemini-3.8-flash)。
/// 読み取りと翻訳も同じ頼みの中で行うため、その数倍を、生成が遅い時に途中で応えないと出さず、本体アプリが止まっている時に待たせ続けない上限として置いた見積もり
let keyboardTranslationRequestTimeout: TimeInterval = 60

/// キーボードが翻訳を頼んでから、本体アプリが頼みを受け取るのを待つ秒数。過ぎたら、頼みが本体アプリに届いていないことを出す。
/// 5 秒: 頼みは Darwin notification で、本体アプリは届いた時に、前の頼みの読み取りの途中でも先に受け取ったことを書く (ScreenCaptureController.handleTranslationRequest)。
/// キーボードは共有の場所のファイルを 1 秒ごとに読み直すため、届いていれば 1〜2 秒で受け取ったことが見える。
/// その 2 倍強を、本体アプリが書くのが遅れた時に届いていないと出さない余裕として置いた見積もり。
/// 頼んでから受け取るまでの時間の実測 (2026-12-16、GitHub Actions の runner の iPhone 17 の simulator、run 49673958153。開発者メニューの診断の記録の行で読んだ値):
/// 本体アプリが前面にいる時は 13 ミリ秒。本体アプリを背面にして別のアプリから頼んだ時は、本体アプリを前面に戻すまで届かなかった (32 秒後に戻して 32017 ミリ秒)。
/// simulator では取り込みが始まらず、本体アプリが背面で動き続けないため。取り込み中の実機で背面にいる時の時間は測っていない
let keyboardTranslationRequestReceiptTimeout: TimeInterval = 5

/// キーボードに出す翻訳の頼みの状態を返す。captureStatus は本体アプリが置いた状態 (無い時は nil)、
/// hasFullAccess はキーボードがフルアクセスを許可されているか (取り込み中で、許可されていない時は fullAccessRequired を返す)、
/// pendingRequest はキーボードが最後に頼んだ頼みの番号・頼んだ時刻・本体アプリへ送れたか (頼んでいない時は nil)、now は今の時刻。
/// 頼みを本体アプリが扱い終えた後も、次に頼むまでは、扱い終えた結果 (作れたか・作れなかった理由) を出す。
/// 今の取り込みを始める前に頼んだ頼みは、頼んでいないものとして扱う (取り込みが止まると本体アプリはその頼みをもう扱わないため、
/// キーボードが止まったことを見ないまま次の取り込みが始まっても、応えの無い頼みを待ち続けない)
func keyboardTranslationState(
    captureStatus: KeyboardCaptureStatus?,
    hasFullAccess: Bool,
    pendingRequest: (number: UInt64, requestedAt: Date, isSent: Bool)?,
    now: Date
) -> KeyboardTranslationState {
    guard let captureStartedAt = captureStatus?.captureStartedAt, let captureStatus else {
        return .notCapturing
    }
    guard hasFullAccess else {
        return .fullAccessRequired
    }
    guard let pendingRequest, pendingRequest.requestedAt >= captureStartedAt else {
        return .ready
    }
    guard pendingRequest.isSent else {
        return .notSent
    }
    // ?? false: 本体アプリがこの取り込みでまだ 1 つも頼みを扱っていない時は、今の頼みも扱い終えていないため
    guard captureStatus.handledTranslationRequestNumber.map({ $0 >= pendingRequest.number }) ?? false else {
        let elapsedTime = now.timeIntervalSince(pendingRequest.requestedAt)
        // ?? false: 本体アプリがこの取り込みでまだ 1 つも頼みを受け取っていない時は、今の頼みも受け取っていないため
        guard captureStatus.receivedTranslationRequestNumber.map({ $0 >= pendingRequest.number }) ?? false else {
            return elapsedTime >= keyboardTranslationRequestReceiptTimeout ? .notReceived : .translating
        }
        return elapsedTime >= keyboardTranslationRequestTimeout ? .noResponse : .translating
    }
    guard captureStatus.handledTranslationRequestNumber == pendingRequest.number, let failure = captureStatus.handledTranslationRequestFailure else {
        return .ready
    }
    return .noReadingSaved(failure)
}

/// キーボードが、頼みの結果として見たもの。キーボードが本体アプリへ知らせ (postKeyboardTranslationOutcome(outcomeState:notifyToken:))、
/// 本体アプリが診断の記録に残す (TranslationRequestDiagnostics)。
/// フルアクセスを許可されていないキーボードは共有の場所に書けないため、キーボードの側で起きたこと (頼みを送れたか・本体アプリの応えを読めたか) を、
/// Darwin notification の状態の値で渡す
nonisolated enum KeyboardTranslationOutcome: String, Codable, Equatable, CaseIterable {
    /// 頼みを本体アプリへ送れなかった
    case notSent
    /// 頼みを送ったが、本体アプリが受け取ったことを読めないまま keyboardTranslationRequestReceiptTimeout 秒が過ぎた
    case notReceived
    /// 本体アプリが頼みを受け取ったことは読めたが、扱い終えたことを読めないまま keyboardTranslationRequestTimeout 秒が過ぎた
    case noResponse
    /// 本体アプリが頼みを扱い終えたことと、読み取り結果を作れなかった理由を読んだ
    case failureRead
    /// 本体アプリが頼みを扱い終えたことと、読み取り結果を読んだ
    case readingRead
    /// 本体アプリが読み取り結果を作って頼みを扱い終えたことは読んだが、読み取り結果のファイルを読めなかった
    case readingNotRead

    /// Darwin notification の状態の値に載せる時の番号 (keyboardTranslationOutcomeState(requestNumber:outcome:))。
    /// 0 は使わない (キーボードが状態の値を置く前に本体アプリが読む値と分けるため)
    var stateCode: UInt64 {
        switch self {
        case .notSent: 1
        case .notReceived: 2
        case .noResponse: 3
        case .failureRead: 4
        case .readingRead: 5
        case .readingNotRead: 6
        }
    }
}

/// キーボードが、頼みの結果として見たもの (KeyboardTranslationOutcome) を本体アプリに知らせる Darwin notification の名前。
/// 頼みの番号と見たものを、この名前の Darwin notification の状態の値 (keyboardTranslationOutcomeState(requestNumber:outcome:)) に載せてから知らせる。
/// 知らせは取りこぼしやまとめられることがある (translationRequestDarwinNotificationName と同じ) ため、本体アプリは届いた時に状態の値を読み、最後の 1 つだけを残す
let keyboardTranslationOutcomeDarwinNotificationName = "com.bannzai.poppo.keyboard-translation-outcome"

/// keyboardTranslationOutcomeDarwinNotificationName の状態の値 (64 ビット) のうち、頼みの番号を置く下位のビットの数。残りの上位のビットに、見たものの番号 (stateCode) を置く。
/// 48: 頼みの番号は 1970 年からのミリ秒 (translationRequestNumber(date:)) で、2 の 48 乗ミリ秒は約 8900 年のため、48 ビットに収まる
nonisolated let keyboardTranslationOutcomeRequestNumberBitCount: UInt64 = 48

/// 頼みの番号 (requestNumber) と、キーボードがその頼みの結果として見たもの (outcome) を載せた、keyboardTranslationOutcomeDarwinNotificationName の状態の値を返す
nonisolated func keyboardTranslationOutcomeState(requestNumber: UInt64, outcome: KeyboardTranslationOutcome) -> UInt64 {
    (outcome.stateCode << keyboardTranslationOutcomeRequestNumberBitCount) | (requestNumber & ((1 << keyboardTranslationOutcomeRequestNumberBitCount) - 1))
}

/// keyboardTranslationOutcomeDarwinNotificationName の状態の値 (state) から、頼みの番号と、キーボードがその頼みの結果として見たものを戻して返す。
/// 見たものが載っていない値 (キーボードが状態の値を置く前の 0 を含む) の時は nil
nonisolated func keyboardTranslationOutcome(state: UInt64) -> (requestNumber: UInt64, outcome: KeyboardTranslationOutcome)? {
    KeyboardTranslationOutcome.allCases.first { $0.stateCode == state >> keyboardTranslationOutcomeRequestNumberBitCount }.map {
        (state & ((1 << keyboardTranslationOutcomeRequestNumberBitCount) - 1), $0)
    }
}

/// キーボードが、最後に頼んだ頼みの結果として見たものを返す。本体アプリへ知らせるものが無い時は nil。
/// translationState はキーボードに出している頼みの状態 (keyboardTranslationState(captureStatus:hasFullAccess:pendingRequest:now:))、
/// pendingRequest はキーボードが最後に頼んだ頼みの番号と頼んだ時刻 (頼んでいない時は nil)、
/// captureStatus は本体アプリが置いた状態 (読めない時は nil)、
/// hasLatestReading はキーボードが読み取り結果のファイルを読めたか。
/// 取り込み中でない時・フルアクセスを許可されていない時・作っている間・頼んでいない時は nil (結果をまだ見ていないため)。
/// 今の取り込みを始める前に頼んだ頼みも nil (本体アプリは、始め直す前の頼みを、読み取り結果を保存せずに扱い終えたと書くことがあり、
/// その頼みの番号が扱い終えた番号と同じでも、読み取り結果を作れたことを表さないため)。
/// 本体アプリは、読み取り結果を保存した後に、扱い終えたことを書く。そのため、作れて扱い終えた頼みで読み取り結果のファイルを読めない時は、
/// 本体アプリが保存まで進んだのに、キーボードがそのファイルを読めていない
func keyboardTranslationOutcome(
    translationState: KeyboardTranslationState,
    pendingRequest: (number: UInt64, requestedAt: Date)?,
    captureStatus: KeyboardCaptureStatus?,
    hasLatestReading: Bool
) -> KeyboardTranslationOutcome? {
    switch translationState {
    case .notCapturing, .fullAccessRequired, .translating:
        return nil
    case .notSent:
        return .notSent
    case .notReceived:
        return .notReceived
    case .noResponse:
        return .noResponse
    case .noReadingSaved:
        return .failureRead
    case .ready:
        guard let pendingRequest, let captureStartedAt = captureStatus?.captureStartedAt, pendingRequest.requestedAt >= captureStartedAt,
            captureStatus?.handledTranslationRequestNumber == pendingRequest.number
        else {
            return nil
        }
        return hasLatestReading ? .readingRead : .readingNotRead
    }
}

/// キーボードが頼みの結果として見たものを載せた状態の値 (outcomeState。keyboardTranslationOutcomeState(requestNumber:outcome:)) を本体アプリに知らせ、
/// 知らせられた時に true を返す。notifyToken は keyboardTranslationOutcomeDarwinNotificationName の状態の値を置くための token
/// (registerDarwinNotificationStateToken(notificationName:)。登録できなかった時は nil)。
/// token が無い時と、状態の値を置けなかった時は、知らせず false を返す (知らせると、本体アプリが前に置けた古い値を今回の値として読むため)
@discardableResult
func postKeyboardTranslationOutcome(outcomeState: UInt64, notifyToken: Int32?) -> Bool {
    // UInt32(...): notify_set_state は uint32_t を返し、マクロの NOTIFY_STATUS_OK は Swift で Int32 として読まれうるため型をそろえる
    guard let notifyToken, setDarwinNotificationState(notifyToken: notifyToken, state: outcomeState) == UInt32(NOTIFY_STATUS_OK) else {
        return false
    }
    return postDarwinNotification(notificationName: keyboardTranslationOutcomeDarwinNotificationName)
}
