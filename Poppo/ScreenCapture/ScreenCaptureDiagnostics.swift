import Foundation
import SwiftUI

/// 取り込みが止まった理由
enum ScreenCaptureStopReason: Codable, Equatable {
    /// 利用者が本体アプリの停止の操作で止めた
    case stoppedInApp
    /// 利用者が、このアプリの外 (システムの操作) で止めた
    case stoppedOutsideApp
    /// エラーで始められなかった、または止まった。値はエラーの種類 (ドメインとコード) と説明
    case error(String)
}

/// 取り込んだ画面の読み取りの、1 つの段 (文字の読み取り・翻訳・返信案の生成・保存) の記録。
/// その段が何回成功し、何回失敗し、最後にいつ・どんなエラーで失敗したかを残す
struct ScreenReadingStageDiagnostics: Codable, Equatable {
    /// 成功した回数
    var successCount = 0
    /// 最後に成功した時刻。一度も成功していない時は nil
    var lastSucceededAt: Date?
    /// 失敗した回数
    var failureCount = 0
    /// 最後に失敗した時刻。一度も失敗していない時は nil
    var lastFailedAt: Date?
    /// 最後の失敗のエラーの内容 (エラーの種類と説明)。一度も失敗していない時は nil。
    /// システムのエラーの説明をそのまま持つため、そこに画面から読んだ文字が含まれないかは確かめていない (DEBUG ビルドだけが端末内に保存する)
    var lastFailureDescription: String?

    /// この段が date に成功したことを記録する
    mutating func recordSuccess(date: Date) {
        successCount += 1
        lastSucceededAt = date
    }

    /// この段が date に失敗したことを、エラーの内容 (failureDescription) つきで記録する
    mutating func recordFailure(date: Date, failureDescription: String) {
        failureCount += 1
        lastFailedAt = date
        lastFailureDescription = failureDescription
    }
}

/// 取り込んだ画面の読み取りの記録。直近の 1 回の取り込みの間に、各段が成功・失敗した回数と、読まずに済ませた回数を残す。
/// 実機で「本体アプリが背面にいる間に、読み取り・翻訳・返信案の生成・保存が動くか」を確かめるために使う。
/// 読み取った発言・翻訳・返信案を持つ項目は無い (エラーの内容については ScreenReadingStageDiagnostics.lastFailureDescription)
struct ScreenReadingDiagnostics: Codable, Equatable {
    /// 文字の読み取りの段 (映像を画像にして、画像の文字を読む)
    var recognition = ScreenReadingStageDiagnostics()
    /// 翻訳の段 (読んだ発言を利用者の言語に訳す)。翻訳をモデルで作る方法では、翻訳と返信の文の生成を 1 回の呼び出しで行い、その呼び出しの結果をこの段に数える
    var translation = ScreenReadingStageDiagnostics()
    /// 最後に翻訳を試した時に、翻訳を作る方法として選ばれていた方法。
    /// まだ 1 回も試していない時、最後の翻訳が画像をモデルに渡す方法 (翻訳を作る方法を使わない) だった時と、
    /// この項目を足す前の版が保存した記録では nil
    var translationMethod: TranslationMethod?
    /// 返信案の生成の段 (返信の文を作り、その意味を訳す)。選ばれているモデルが使えない時は失敗として数える
    var replyGeneration = ScreenReadingStageDiagnostics()
    /// 最後に返信案の生成の段の結果 (成功か失敗) を記録した時に、返信案を作るモデルとして選ばれていたモデル。
    /// まだ 1 回も記録していない時と、この項目を足す前の版が保存した記録では nil。
    /// 取り込みの途中でモデルを選び直すと、replyGeneration の回数には選び直す前のモデルの分も入る
    var replyGenerationModel: ReplyModel?
    /// 最後に翻訳へ進んだ (発言を読み取りの方法に渡した) 時に、読み取りの方法として選ばれていた方法。
    /// まだ 1 回も翻訳へ進んでいない時と、この項目を足す前の版が保存した記録では nil
    var chatReadingMethod: ChatReadingMethod?
    /// 保存の段 (読み取り結果をキーボードが読む場所に書く)
    var saving = ScreenReadingStageDiagnostics()
    /// 画面の文字は読めたが、発言が 1 つも無かった回数 (ホーム画面など)。失敗には数えない
    var noMessagesCount = 0
    /// 発言が利用者の言語で書かれている等で、訳す必要が無いか訳せなかった回数。失敗には数えない
    var untranslatableCount = 0
    /// 画面に Poppo のキーボードが出している読み取り結果が映っていたため、読み直さなかった回数。失敗には数えない
    var shownLatestReadingCount = 0
    /// 画面に Poppo のキーボードの印が映っていたため、キーボードとそのすぐ上の入力欄を除いて読んだ回数。失敗には数えない
    var keyboardAreaExcludedCount = 0
}

extension ScreenReadingDiagnostics {
    /// 保存してある記録から読む。keyboardAreaExcludedCount が無い記録 (この項目を足す前のビルドが保存した記録) は 0 回として読む:
    /// 自動で作られる読み込みは、項目が 1 つ無いだけで記録の全体を読めなくし、アプリを更新した後に前の取り込みの診断の記録が見られなくなるため
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            recognition: try container.decode(ScreenReadingStageDiagnostics.self, forKey: .recognition),
            translation: try container.decode(ScreenReadingStageDiagnostics.self, forKey: .translation),
            translationMethod: try container.decodeIfPresent(TranslationMethod.self, forKey: .translationMethod),
            replyGeneration: try container.decode(ScreenReadingStageDiagnostics.self, forKey: .replyGeneration),
            replyGenerationModel: try container.decodeIfPresent(ReplyModel.self, forKey: .replyGenerationModel),
            chatReadingMethod: try container.decodeIfPresent(ChatReadingMethod.self, forKey: .chatReadingMethod),
            saving: try container.decode(ScreenReadingStageDiagnostics.self, forKey: .saving),
            noMessagesCount: try container.decode(Int.self, forKey: .noMessagesCount),
            untranslatableCount: try container.decode(Int.self, forKey: .untranslatableCount),
            shownLatestReadingCount: try container.decode(Int.self, forKey: .shownLatestReadingCount),
            // 0: この項目が無い記録は、印を探さないビルドの記録で、キーボードを除いて読んだ回は無い
            keyboardAreaExcludedCount: try container.decodeIfPresent(Int.self, forKey: .keyboardAreaExcludedCount) ?? 0
        )
    }
}

/// キーボードの「翻訳」の頼みが、今の取り込みでどこまで進んだかの記録。
/// 頼みは キーボードが送る → 本体アプリが受け取る → 画面を読む・翻訳する・返信案を作る・保存する (ScreenReadingDiagnostics の各段) →
/// 扱い終える → キーボードが読む の順に進む。受け取った数が 0 のままなら、キーボードが送れていないか、送った頼みが本体アプリに届いていない。
/// キーボードの側で起きたこと (送れたか・本体アプリの応えを読めたか) は、キーボードが共有の場所に書けないため、
/// キーボードが Darwin notification で知らせたもの (KeyboardTranslationOutcome) を残す。知らせも本体アプリに届かなければ残らない
struct TranslationRequestDiagnostics: Codable, Equatable {
    /// 本体アプリが受け取った頼みの数
    var receivedCount = 0
    /// 最後に受け取った頼みを、キーボードが頼んだ時刻 (頼みの番号から戻した時刻)。受け取っていない時は nil
    var lastRequestedAt: Date?
    /// 最後に頼みを受け取った時刻。受け取っていない時は nil。lastRequestedAt との差が、頼みが届くまでにかかった時間
    var lastReceivedAt: Date?
    /// 扱い終えた頼みの数 (読み取り結果を作れなかったものを含む)。前の読み取りが終わるのを待っている間に次の頼みが届いた頼みは、
    /// 読まれないまま次の頼みに置き換わるため数えない (受け取った数より少なくなる)
    var handledCount = 0
    /// 最後に頼みを扱い終えた時刻。扱い終えていない時は nil
    var lastHandledAt: Date?
    /// 扱い終えた頼みのうち、読み取り結果を作れなかった数
    var failedCount = 0
    /// 最後に扱い終えた頼みで、読み取り結果を作れなかった理由。作れた時と、扱い終えていない時は nil
    var lastHandledFailure: KeyboardTranslationFailure?
    /// キーボードが最後に知らせた、頼みの結果として見たもの (頼みを送れたか・本体アプリの応えを読めたか)。知らせを受け取っていない時は nil。
    /// 知らせはまとめられることがあるため、頼みごとには持たず、最後の 1 つだけを持つ
    var lastKeyboardOutcome: KeyboardTranslationOutcome?
    /// lastKeyboardOutcome の頼みを、キーボードが頼んだ時刻 (頼みの番号から戻した時刻)。知らせを受け取っていない時は nil
    var lastKeyboardOutcomeRequestedAt: Date?
    /// lastKeyboardOutcome の知らせを、本体アプリが受け取った時刻。知らせを受け取っていない時は nil
    var lastKeyboardOutcomeReceivedAt: Date?

    /// 頼み (requestNumber) を date に受け取ったことを記録する
    mutating func recordReceived(requestNumber: UInt64, date: Date) {
        receivedCount += 1
        lastRequestedAt = translationRequestDate(requestNumber: requestNumber)
        lastReceivedAt = date
    }

    /// 頼みを date に扱い終えたことを、作れなかった理由 (failure。読み取り結果を作れた時は nil) とともに記録する
    mutating func recordHandled(failure: KeyboardTranslationFailure?, date: Date) {
        handledCount += 1
        lastHandledAt = date
        lastHandledFailure = failure
        if failure != nil {
            failedCount += 1
        }
    }

    /// キーボードが頼み (requestNumber) の結果として見たもの (outcome) の知らせを date に受け取ったことを記録する。前の知らせの記録は置き換わる
    mutating func recordKeyboardOutcome(requestNumber: UInt64, outcome: KeyboardTranslationOutcome, date: Date) {
        lastKeyboardOutcome = outcome
        lastKeyboardOutcomeRequestedAt = translationRequestDate(requestNumber: requestNumber)
        lastKeyboardOutcomeReceivedAt = date
    }
}

/// 取り込みの診断の記録。直近の 1 回の取り込みについて、いつ始まり、いつ・なぜ止まり、映像をいくつ受け取り、
/// 取り込んだ画面の読み取りがどう進んだかを残す。
/// 実機で「他のアプリへ切り替えた後も取り込みと読み取りが続くか」を確かめるために使う。映像そのものは含まない
struct ScreenCaptureDiagnostics: Codable, Equatable {
    /// 映像の受け取りが始まった時刻。始まる前にエラーになった時は nil
    var startedAt: Date?
    /// 取り込みが止まった時刻。止まっていない間は nil。
    /// 始めた時刻があるのにこれが nil のまま残っている記録は、止まる前にアプリが終了したことを表す
    var stoppedAt: Date?
    /// 止まった理由。止まっていない間は nil
    var stopReason: ScreenCaptureStopReason?
    /// 最後に映像を受け取った時刻。1 枚も受け取っていない時は nil
    var lastFrameReceivedAt: Date?
    /// 受け取った映像の数
    var receivedFrameCount: Int
    /// 取り込んだ画面の読み取りの記録
    var reading = ScreenReadingDiagnostics()
    /// 取り込み中に、本体アプリの画面の状態 (ScreenCaptureController.handle(scenePhase:)) が変わった記録。変わった順。
    /// 最初の要素は、取り込みを始めた時の状態。実機で、取り込み中に本体アプリが背面へ移った時に .background (届いた映像を持ち、動画に書く) になるかを確かめるために使う
    var scenePhaseChanges: [ScenePhaseChange] = []
    /// 本体アプリの画面が見えている間に届いたため、最後の映像として持たず動画にも書かなかった映像の数
    var appVisibleSkippedFrameCount = 0
    /// この記録の取り込みの動画の記録 (CaptureRecording) の id。動画の記録を残せなかった取り込み・始まる前にエラーになった記録・
    /// この項目を足す前の版の記録は nil。取り込みの記録の書き出しで、選んだ取り込みの診断の記録かを見分けるために使う
    var captureRecordingID: UUID?
    /// キーボードの「翻訳」の頼みが、今の取り込みでどこまで進んだか
    var translationRequests = TranslationRequestDiagnostics()
}

/// 本体アプリの画面の状態 (scenePhase) が変わった 1 回の記録
struct ScenePhaseChange: Codable, Equatable {
    /// 変わった時刻
    let changedAt: Date
    /// 変わった後の状態の名前 (scenePhaseName(scenePhase:))
    let scenePhase: String
}

/// 本体アプリの画面の状態 (scenePhase) を、診断の記録に残す名前にして返す。SwiftUI の ScenePhase は Codable でないため名前で残す
func scenePhaseName(scenePhase: ScenePhase) -> String {
    switch scenePhase {
    case .active:
        "active"
    case .inactive:
        "inactive"
    case .background:
        "background"
    @unknown default:
        // iOS 27 の SDK の ScenePhase は上の 3 つ。後の OS で足された状態を、記録から消さずに見分けるため
        "unknown"
    }
}

extension ScreenCaptureDiagnostics {
    /// 保存してある記録 (decoder) から作る。読み取りの記録 (reading) が無い記録は、読み取りの記録を空として読み、
    /// 本体アプリの画面の状態の記録 (scenePhaseChanges・appVisibleSkippedFrameCount) が無い記録は、空と 0 として読み、
    /// 取り込みの動画の記録の id (captureRecordingID) が無い記録は nil として読む。
    /// 自動で作られる読み出しは初期値のある項目もキーを必須にし、読み取りの記録を足す前の版が保存した記録を読めなくなるため、手で書いている
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            startedAt: try container.decodeIfPresent(Date.self, forKey: .startedAt),
            stoppedAt: try container.decodeIfPresent(Date.self, forKey: .stoppedAt),
            stopReason: try container.decodeIfPresent(ScreenCaptureStopReason.self, forKey: .stopReason),
            lastFrameReceivedAt: try container.decodeIfPresent(Date.self, forKey: .lastFrameReceivedAt),
            receivedFrameCount: try container.decode(Int.self, forKey: .receivedFrameCount),
            // 読み取りの記録を足す前の版の記録は、読み取りを 1 回もしていない取り込みの記録のため、空 (すべて 0 回) として読む
            reading: try container.decodeIfPresent(ScreenReadingDiagnostics.self, forKey: .reading) ?? ScreenReadingDiagnostics(),
            // 空と 0: 見えているかの記録を足す前の版の記録は、見えている間も映像を扱っていた版の記録で、捨てた映像は無い
            scenePhaseChanges: try container.decodeIfPresent([ScenePhaseChange].self, forKey: .scenePhaseChanges) ?? [],
            appVisibleSkippedFrameCount: try container.decodeIfPresent(Int.self, forKey: .appVisibleSkippedFrameCount) ?? 0,
            captureRecordingID: try container.decodeIfPresent(UUID.self, forKey: .captureRecordingID),
            // 頼みの記録を足す前の版の記録は、頼みを数えていない版の記録のため、空 (すべて 0 回) として読む
            translationRequests: try container.decodeIfPresent(TranslationRequestDiagnostics.self, forKey: .translationRequests)
                ?? TranslationRequestDiagnostics()
        )
    }
}

/// 診断の記録を fileURL に保存する。前に保存した記録は上書きされる。
/// 置く場所のディレクトリが無ければ作る。書き込めない時はエラーを投げる
func save(screenCaptureDiagnostics: ScreenCaptureDiagnostics, fileURL: URL) throws {
    try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(screenCaptureDiagnostics).write(to: fileURL, options: .atomic)
}

/// fileURL に保存してある診断の記録を返す。保存していない時と、診断の記録として読めない中身の時は nil を返す
func loadScreenCaptureDiagnostics(fileURL: URL) -> ScreenCaptureDiagnostics? {
    (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(ScreenCaptureDiagnostics.self, from: $0) }
}
