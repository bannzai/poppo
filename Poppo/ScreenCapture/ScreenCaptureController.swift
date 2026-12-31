import CoreGraphics
import Foundation
import Observation
import SwiftUI

/// 取り込みの状態
enum ScreenCaptureStatus: Equatable {
    /// 始めていない
    case notStarted
    /// 取り込み中
    case capturing
    /// 利用者が止めた
    case stopped
    /// エラーで始められなかった、または止まった
    case failed
}

/// 返信案を作る段まで進み、モデルが返信案を 1 つも返さなかった時に、診断の記録に書く失敗の説明
private let noReplySuggestionsFailureDescription = "返信案が 1 つも作られなかった"

/// 取り込みの状態と診断の記録を持ち、取り込みの実体 (ScreenCaptureSource) の出来事で状態を移す。
/// 画面はこの状態を見て、取り込みの入口・取り込み中の表示・停止の操作を出す
@Observable
final class ScreenCaptureController {
    /// 今の取り込みの状態
    private(set) var status = ScreenCaptureStatus.notStarted
    /// 直近の 1 回の取り込みの診断の記録。一度も始めていない時は nil
    private(set) var diagnostics: ScreenCaptureDiagnostics?
    /// 取り込みが終わった時に読み取り結果を、または、取り込みを始めた時・対象を選び直した時・本体アプリを起動した時・履歴を全部消した時に、キーボードに並べるために残した画面を、削除できなかったか。削除できた時と、まだ終わっていない時は false
    private(set) var failedToDeleteLatestReading = false
    /// 直前の止める操作で取り込みを止められなかった時の、エラーの種類 (ドメインとコード) と説明。
    /// 止められた時・止める操作をやり直した時・取り込みが終わった時は nil。nil でない間は、画面を取り込み続けているかもしれない
    private(set) var stopFailureDescription: String?
    /// 取り込みが読み取った時点を履歴に保存した回数 (足した・置き換えた時に 1 増える)。
    /// 一覧と会話の画面は、開いている間に取り込みが履歴を変えた時に読み直すため、この値の変化を見る
    private(set) var readingHistoryRevision = 0
    /// 取り込みの間の翻訳 (キーボードの「返信を書く」の頼み・撮ったスクリーンショット・訳文を重ねる頼み。訳文を重ねた画像を先に作っておく処理は含めない) が、訳す言語が端末に入っていないために最後に失敗した時の、
    /// 原文の言語 (source) と訳す先の言語 (target)。本体アプリの画面は、この値がある間、言語のダウンロードを促す。
    /// その後に同じ原文の言語を訳せた時・ダウンロードが終わった時 (finishLanguageDownload(source:target:))・次の取り込みが始まった時と、まだ失敗していない時は nil。
    /// 取り込みが終わっても残す (キーボードの案内を見た利用者が、取り込みを止めてから本体アプリを開いてもダウンロードできるようにするため)
    private(set) var missingTranslationLanguages: (source: Locale.Language, target: Locale.Language)?

    /// 取り込みの実体を作る処理。利用者が取り込みを始める操作をするまで呼ばない
    private let makeSource: @MainActor () -> any ScreenCaptureSource
    /// 読み取り結果を置くファイルの場所。取り込みが終わった時に削除する。App Group を使えない時は nil
    private let latestReadingFileURL: URL?
    /// キーボードに読ませる、取り込みと翻訳の頼みの状態 (KeyboardCaptureStatus) を置く場所。nil なら置かない
    private let keyboardCaptureStatusFileURL: URL?
    /// キーボードの上の段に並べるチャットの一覧 (KeyboardChat) を置く場所。nil なら置かない
    private let keyboardChatsFileURL: URL?
    /// 診断の記録を置くファイルの場所。nil の時は保存しない
    private let diagnosticsFileURL: URL?
    /// 読み取った時点と取り込みの動画を残すディレクトリの場所 (readingHistoryDirectoryURL())。nil の時は残さない
    private let readingHistoryDirectoryURL: URL?
    /// 今の取り込みの動画の記録。取り込んでいない時と、動画を残さない時は nil
    private var captureRecording: CaptureRecording?
    /// 今の取り込みの動画を書くもの。取り込んでいない時と、動画を残さない時は nil
    private var captureVideoRecorder: CaptureVideoRecorder?
    /// 動画に待ってから書く処理と、動画を閉じる処理を、頼んだ順につないだもの。どちらも頼んでいない間は nil。
    /// テストと録画を流す処理は、この値を待って動画のファイルができたことを知る
    @ObservationIgnored private(set) var captureVideoFinishTask: Task<Void, Never>?
    /// 今の取り込みで最後に残した読み取った時点。会話が大きく変わったか (captureReadingMomentAction) を比べる元。まだ残していない時は nil
    private var lastCaptureReadingMoment: ReadingMoment?
    /// lastCaptureReadingMoment の画面を読んだ時に、キーボードで選ばれていたチャットの識別子 (選ばれていなかった時は nil)。
    /// 次に読んだ画面と、選ばれているチャットが変わったかを比べるのに使う。lastCaptureReadingMoment が nil の間は使わない
    private var lastCaptureReadingSelectedChatID: UUID?
    /// 今の取り込みで読んだが、まだ時点として残していない画面 (captureReadingMomentAction が hold を返した画面)。無い時は nil。
    /// 取り込みが終わった時に、新しい時点として残す (最後に読んだ画面を見返せるようにするため)
    private var heldCaptureReading: CaptureReading?
    /// 利用者が履歴を全部消した回数 (discardCaptureStateAndDeleteAllReadingHistory(directoryURL:))。
    /// 消す前に始めた画面の読み取りが消した後に終わった時に、その画面を時点として残さないために、読み取りを始めた時の回数と比べる
    private var readingHistoryDeletionCount = 0
    /// 今の時刻を返す処理
    private let now: () -> Date
    /// makeSource が作った取り込みの実体。始める操作をするまでは nil
    private var source: (any ScreenCaptureSource)?
    /// 診断の記録を最後に保存した時の、最後に映像を受け取った時刻。映像を受け取るたびに保存しないための目印
    private var savedLastFrameReceivedAt: Date?
    /// 画像の文字を読む処理
    private let recognizeTextLines: @MainActor (CGImage) async throws -> [RecognizedTextLine]
    /// 文を、渡した言語へ訳す処理
    private let translateTexts: @MainActor ([String], Locale.Language) async throws -> [String]
    /// 返信案を作るモデルとして選ばれているものを返す処理。取り込み中に選び直されることがあるため、画面を読むたびに呼ぶ
    private let selectedReplyModel: @MainActor () -> ReplyModel
    /// 渡したモデルで返信案を作れるか (そのモデルが使えるか) を返す処理
    private let canGenerateReplies: @MainActor (ReplyModel) -> Bool
    /// 発言から、渡したモデルで、渡した相手との関係 (nil は未選択) に合う口調で、渡した返信の指示 (Chat.replyGuidance。nil は書いていない) に従う返信の文を作る処理
    private let generateReplyTexts: @MainActor ([ExtractedMessage], ReplyModel, ChatPartnerRelationship?, String?) async throws -> [String]
    /// 翻訳を作る方法として選ばれているものを返す処理。取り込み中に選び直されることがあるため、画面を読むたびに呼ぶ
    private let selectedTranslationMethod: @MainActor () -> TranslationMethod
    /// アプリ全体で訳す先として選ばれている言語を返す処理。読んだ画面のチャット (Chat) で言語を選んでいない時と、チャットが分からない時に使う
    /// (readingTargetLanguage(selectedChatID:chatTitleReadFromScreen:chats:appTargetLanguage:))。取り込み中に選び直されることがあるため、発言を読んだ画面のたびに呼ぶ
    private let selectedTargetLanguage: @MainActor () -> Locale.Language
    /// アプリ全体で選ばれている相手との関係 (nil は未選択) を返す処理。キーボードでチャットが選ばれておらず、読んだ画面からチャットの名前も読めなかった時にだけ使う
    /// (readingChatPartnerRelationship(selectedChatID:chatTitleReadFromScreen:chats:appChatPartnerRelationship:))。発言を読んだ画面のたびに呼ぶ
    private let selectedChatPartnerRelationship: @MainActor () -> ChatPartnerRelationship?
    /// 発言から、渡したモデルで、渡した言語への訳文と、渡した相手との関係 (nil は未選択) に合う口調で、渡した返信の指示 (nil は書いていない) に従う返信案を 1 回の呼び出しで作る処理
    /// (翻訳を作る方法が TranslationMethod.replyModel の時に使う)
    private let generateTranslationsAndReplies:
        @MainActor ([ExtractedMessage], ReplyModel, Locale.Language, ChatPartnerRelationship?, String?) async throws -> (
            translatedTexts: [String], replySuggestions: [ReplySuggestion]
        )
    /// 読み取りの方法として選ばれているものを返す処理。取り込み中に選び直されることがあるため、画面を読むたびに呼ぶ
    private let selectedChatReadingMethod: @MainActor () -> ChatReadingMethod
    /// キーボードに並ぶ画面の、訳文を重ねた画像を、利用者が画像をタップする前に作っておくか (prefetchScreenTranslationOverlays) を返す処理。
    /// 取り込み中に切り替えられることがあるため、作っておくかを決めるたびに呼ぶ
    private let prefetchesScreenTranslationOverlays: @MainActor () -> Bool
    /// 残す画面の画像と、Poppo のキーボードの板の上の端 (映っていない時は nil) から、端で途切れた発言を切り落とす位置を求める処理
    /// (cutOffMessageEdges(lines:bottomEdge:) の値。文字を読めなかった時はどちらも nil)。テストで差し替える
    private let recognizeCutOffMessageEdges: @MainActor (CGImage, CGFloat?) async -> (top: CGFloat?, bottom: CGFloat?)
    /// 残した画面 (番号) ごとの、途切れた発言から訳す範囲を決めている途中の処理 (updateCropRangeFromCutOffMessageEdges)。
    /// 終わった時に外し、利用者がその画面の範囲を動かした時・その画面が一覧から外れた時・残した画面について覚えていることを捨てる時 (取り込みが止まった時を含む。forgetKeyboardScreens(deletesFiles:)) に、止めて外す。
    /// テストが終わるのを待つために、外から読める
    private(set) var cutOffMessageEdgeTasks: [UInt32: Task<Void, Never>] = [:]
    /// 残した画面 (番号) ごとの、訳す範囲 (キーボードと共有する場所に書いたものと同じ)。残した画面について覚えていることを捨てる時 (取り込みが止まった時を含む。ファイルは残る) に捨てる
    private var keyboardScreenCropRanges: [UInt32: KeyboardScreenCropRange] = [:]
    /// 画面の画像を渡したモデルに直接渡して、発言ごとの原文と、渡した言語への訳文と、渡した相手との関係 (nil は未選択) に合う口調で、
    /// 渡した返信の指示 (nil は書いていない) に従う返信案を作る処理 (読み取りの方法が imageInput の時に使う)。
    /// 返す replyTranslationError は、返信案が空になった時の、返信の文を訳せなかった理由 (readChat(image:...) と同じ)
    private let readChatFromImage: @MainActor (CGImage, ReplyModel, Locale.Language, ChatPartnerRelationship?, String?) async throws -> (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion], replyTranslationError: (any Error)?)
    /// 進んでいる途中の、取り込んだ画面の読み取り。読み取っていない間は nil。
    /// 途中の間は次の読み取りを始めない。テストは、この値を待って読み取りが終わったことを知る
    @ObservationIgnored private(set) var readingTask: Task<Void, Never>?
    /// 何回目の取り込みか。映像の受け取りが始まるたびに 1 増える (取り込み中に対象を選び直して、新しい対象の映像が始まった時を含む)。
    /// 読み取りの途中で、読んでいた対象の取り込みが終わった (止めた後に始め直した時と、対象を選び直した時を含む) ことを見分けるのに使う
    private var captureCount = 0
    /// 今の取り込みで、最後に映像を画像にして動画に書いた時の、その映像を受け取った時刻。まだ書いていない時は nil
    private var lastImageMadeAt: Date?
    /// 今の取り込みを始めた時刻 (取り込む対象を選び直した時は変えない)。キーボードと共有する状態に書く。まだ 1 度も始めていない時は nil
    private var captureStartedAt: Date?
    /// 今の取り込みで最後に受け取った映像 (受け取った時刻と、その映像を画像にする処理)。まだ受け取っていない時は nil。
    /// 画面が変わらない間は次の映像が届かない (SDK の SCStream.h: 「SCFrameStatusIdle new frame was not generated
    /// because the display did not change.」) ため、キーボードで翻訳を頼まれた時は、この映像が今の画面
    private var latestFrame: (receivedAt: Date, makeImage: () throws -> CGImage)?
    /// latestFrame を動画に書き直さなくてよいか (appendToCaptureVideo(image:receivedAt:) が true を返したか)。
    /// false の映像は、次に動画に書く時か、翻訳を頼まれた時か、取り込みが終わる時・対象を選び直す時に書く
    private var latestFrameAppendedToCaptureVideo = false
    /// 読み取りが途中の間に届いた頼み (キーボードの「返信を書く」の頼みと、取り込み中に撮ったスクリーンショット: handleTakenScreenshot) のうち最後のもの。途中の読み取りが終わった後に、頼まれた時の画面を読む。待っている頼みが無い時は nil
    private var translationRequestWaitingForReading: TranslationRequestScreen?
    /// 今の取り込みで最後に受け取った頼みの番号 (キーボードの「返信を書く」の頼みの番号か、取り込み中に撮ったスクリーンショットを受け取った時刻から作った番号)。まだ受け取っていない時は nil。
    /// キーボードと共有する状態のファイルに書く (KeyboardCaptureStatus.receivedTranslationRequestNumber)
    private var receivedTranslationRequestNumber: UInt64?
    /// 最後に扱い終えた頼みの番号 (number) と、読み取り結果を作れなかった理由 (failure。作れた時は nil)。まだ扱い終えていない時は nil。
    /// キーボードと共有する状態のファイルに書く (KeyboardCaptureStatus の handledTranslationRequestNumber・handledTranslationRequestFailure)
    private var handledTranslationRequest: (number: UInt64, failure: KeyboardTranslationFailure?)?
    /// 今の取り込みで Translation で訳した発言の原文と訳文の控え。まだ訳していない時と、捨てた後は nil。
    /// 取り込みが始まった時・対象を選び直した時・終わった時に捨てる。訳した時と選択 (翻訳を作る方法・返信案を作るモデル・訳す先の言語) が違う読み取りでは使わずに作り直す
    private var rememberedTranslations: RememberedTranslations?
    /// キーボードに並べる画面 (KeyboardScreen) の小さい画像・大きく出す画像・キーボードに頼まれた時と先に作っておく時に作る訳文を重ねた画像とそれを作れなかった理由・一覧を置く場所 (キーボードと共有する場所)。nil の時は画面を残さない
    private let keyboardScreensDirectoryURL: URL?
    /// キーボードに並べる画面の、文字が読める元の大きさの画面を置く場所 (本体アプリの中)。nil の時は画面を残さない
    private let captureScreensDirectoryURL: URL?
    /// 訳文を重ねた画像を作っている途中の処理 (handleScreenTranslationOverlayRequest(screenNumber:isPrefetch:))。画面の番号ごと。同じ画面の画像を、同時に 2 回作らないために持つ。
    /// テストは、この値を待って作り終えたことを知る
    @ObservationIgnored private(set) var screenTranslationOverlayTasks: [UInt32: Task<Void, Never>] = [:]
    /// キーボードと共有する場所にある、訳文を重ねた画像を作った時の、訳す先の言語。本体アプリを起動してから 1 枚も作っていない時は nil。
    /// 訳す先の言語を選び直した後に頼まれた時に、前の言語で作った画像を消すために持つ
    private var screenTranslationOverlayTargetLanguage: Locale.Language?
    /// 訳文を重ねた画像を作り直しにした回数 (invalidateScreenTranslationOverlays)。画像を作る処理は、始めた時の値を覚え、作り終えた時に違っていれば、結果を使わずに作り直す
    private var screenTranslationOverlayGeneration = 0
    /// 訳文を重ねた画像を作っている途中の画面のうち、利用者に頼まれてではなく、先に作っておくために始めたものの番号
    /// (prefetchScreenTranslationOverlays)。新しい画面を優先するために止めてよい処理を見分けるために持つ。利用者に頼まれた時に外す
    private var prefetchingScreenTranslationOverlayNumbers: Set<UInt32> = []
    /// 訳文を重ねた画像の頼みについて起きたこと (受け取った・始めなかった理由・書いたもの) の控え。起きた順で、新しい方から screenTranslationOverlayEventLimit 件まで。
    /// 実機で頼みが届いたか・どこで止まったかを、開発者メニューで読むために持つ。画面の番号と起きたことの名前だけを持ち、画面から読んだ文字は持たない。
    /// 本体アプリを終了すると消える
    private(set) var screenTranslationOverlayEvents: [(date: Date, screenNumber: UInt32, event: ScreenTranslationOverlayEvent)] = []
    /// 画面が落ち着いたかを確かめる間隔 (screenSampleInterval) を待つ処理。間隔を空けて見た 2 つの画面が大きく変わっていなければ、落ち着いた画面として扱う
    private let waitForScreenSampleInterval: @MainActor () async -> Void
    /// 今の取り込みで残している、キーボードに並べる画面 (古い順)。取り込みが始まった時・対象を選び直した時・履歴を全部消した時に、画像ごと消す。終わった時は、この一覧だけを空にする (画像と一覧のファイルは、キーボードが出すために残す)
    private var keyboardScreens: [KeyboardScreen] = []
    /// 最後に残した画面に付けた番号。本体アプリを起動してからまだ残していない時は nil。取り込みが終わっても持ち続ける (次の取り込みで番号を重ねないため)
    private var lastKeyboardScreenNumber: UInt32?
    /// 最後に残した画面 (keyboardScreens の末尾) の、明るさの格子と、Poppo のキーボードの板の上の端 (映っていなかった時は nil)。
    /// 次に落ち着いた画面が、ここから大きく変わったかを比べる。残している画面が無い時は nil
    private var lastKeptScreen: (grid: [UInt8], keyboardTopEdge: CGFloat?)?
    /// 画面が落ち着いたかを確かめる間隔の後に、最後に受け取った映像を見た時の、明るさの格子と、Poppo のキーボードの板の上の端 (映っていなかった時は nil)。
    /// 次に見た画面がここから大きく変わっていなければ、落ち着いた画面とみなす。まだ見ていない時は nil
    private var lastScreenSample: (grid: [UInt8], keyboardTopEdge: CGFloat?)?
    /// 画面が落ち着いたかを確かめ、落ち着いた画面が大きく変わっていれば残す処理の予約。予約していない時と、画面を残す場所が無い時は nil。
    /// テストは、この値が nil になるまで待って、画面を残し終えたことを知る
    @ObservationIgnored private(set) var screenKeepingTask: Task<Void, Never>?
    /// 本体アプリの画面の状態 (handle(scenePhase:))。診断の記録に移り変わりを残すためだけに覚える (映像を扱うかは、この値で変えない)。
    /// 始めは .background: 画面の状態を知らせない使い方 (開発者メニューで動画や描いた画面を流す時とテスト) の記録を、背面として残す
    @ObservationIgnored private var scenePhase = ScenePhase.background

    /// makeSource は取り込みの実体を作る処理、latestReadingFileURL は読み取り結果を保存し、取り込みが終わった時に削除する場所、
    /// keyboardCaptureStatusFileURL はキーボードに読ませる取り込みと翻訳の頼みの状態 (KeyboardCaptureStatus) を置く場所 (nil なら置かない)、
    /// diagnosticsFileURL は診断の記録を置く場所 (nil なら保存しない)、readingHistoryDirectoryURL は読み取った時点と取り込みの動画を残す場所
    /// (nil なら残さない)、now は今の時刻を返す処理。
    /// recognizeTextLines・translateTexts・selectedReplyModel・canGenerateReplies・generateReplyTexts・selectedTranslationMethod・selectedTargetLanguage・
    /// selectedChatPartnerRelationship・generateTranslationsAndReplies・selectedChatReadingMethod・readChatFromImage は、取り込んだ画面を読む時に使う処理
    /// (simulator では翻訳と生成が動かないため、テストで差し替える)。返信案は、画面を読むたびに selectedReplyModel が返したモデルで、
    /// selectedChatReadingMethod が返した方法で作る。文字を読む方法 (textRecognition) の翻訳は、selectedTranslationMethod が返した方法で作る。
    /// keyboardChatsFileURL はキーボードの上の段に並べるチャットの一覧 (KeyboardChat) を置く場所 (nil なら置かない)。
    /// keyboardScreensDirectoryURL と captureScreensDirectoryURL は、取り込み中に大きく変わった画面 (KeyboardScreen) の小さい画像・大きく出す画像・キーボードに頼まれた時と先に作っておく時に作る訳文を重ねた画像とそれを作れなかった理由・一覧、元の大きさの画面を置く場所
    /// (どちらかが nil なら画面を残さず、翻訳を頼まれた時は最後に受け取った映像だけを読む)。waitForScreenSampleInterval は、
    /// 画面が落ち着いたかを確かめる間隔を待つ処理 (テストで差し替える)。2 つの場所に画面が残っていれば消す (取り込みが止まった後にキーボードが出すために残したものと、取り込み中にアプリが終了した時に消せなかったもの)。
    /// 訳す先の言語と相手との関係と返信の指示は、キーボードで選ばれているチャット (選ばれていない時は、画面から読んだチャットの名前に当たるチャット) で選んであるものを使う
    /// (readingHistoryDirectoryURL のチャット (Chat)。チャットで言語を選んでいない時は selectedTargetLanguage が返した言語、
    /// チャットが選ばれておらず名前も読めなかった時は selectedChatPartnerRelationship が返した関係)。
    /// diagnosticsFileURL に前回の記録があれば、それを diagnostics として読み込む (アプリが終了した後でも前回の記録を見られるようにするため)。
    /// latestReadingFileURL に読み取り結果が残っていれば削除する。作った時点では取り込んでいないため、残っているのは
    /// 取り込み中にアプリが終了した時に消せなかったもので、画面を読んでいない間はキーボードに出し続けない
    init(
        makeSource: @escaping @MainActor () -> any ScreenCaptureSource,
        latestReadingFileURL: URL?,
        keyboardCaptureStatusFileURL: URL?,
        keyboardChatsFileURL: URL?,
        keyboardScreensDirectoryURL: URL?,
        captureScreensDirectoryURL: URL?,
        waitForScreenSampleInterval: @escaping @MainActor () async -> Void,
        diagnosticsFileURL: URL?,
        readingHistoryDirectoryURL: URL?,
        now: @escaping () -> Date,
        recognizeTextLines: @escaping @MainActor (CGImage) async throws -> [RecognizedTextLine],
        translateTexts: @escaping @MainActor ([String], Locale.Language) async throws -> [String],
        selectedReplyModel: @escaping @MainActor () -> ReplyModel,
        canGenerateReplies: @escaping @MainActor (ReplyModel) -> Bool,
        generateReplyTexts: @escaping @MainActor ([ExtractedMessage], ReplyModel, ChatPartnerRelationship?, String?) async throws -> [String],
        selectedTranslationMethod: @escaping @MainActor () -> TranslationMethod,
        selectedTargetLanguage: @escaping @MainActor () -> Locale.Language,
        selectedChatPartnerRelationship: @escaping @MainActor () -> ChatPartnerRelationship?,
        generateTranslationsAndReplies:
            @escaping @MainActor ([ExtractedMessage], ReplyModel, Locale.Language, ChatPartnerRelationship?, String?) async throws -> (
                translatedTexts: [String], replySuggestions: [ReplySuggestion]
            ),
        selectedChatReadingMethod: @escaping @MainActor () -> ChatReadingMethod,
        prefetchesScreenTranslationOverlays: @escaping @MainActor () -> Bool,
        recognizeCutOffMessageEdges: @escaping @MainActor (CGImage, CGFloat?) async -> (top: CGFloat?, bottom: CGFloat?),
        readChatFromImage: @escaping @MainActor (CGImage, ReplyModel, Locale.Language, ChatPartnerRelationship?, String?) async throws -> (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion], replyTranslationError: (any Error)?)
    ) {
        self.selectedReplyModel = selectedReplyModel
        self.makeSource = makeSource
        self.latestReadingFileURL = latestReadingFileURL
        self.keyboardCaptureStatusFileURL = keyboardCaptureStatusFileURL
        self.keyboardChatsFileURL = keyboardChatsFileURL
        self.keyboardScreensDirectoryURL = keyboardScreensDirectoryURL
        self.captureScreensDirectoryURL = captureScreensDirectoryURL
        self.waitForScreenSampleInterval = waitForScreenSampleInterval
        self.diagnosticsFileURL = diagnosticsFileURL
        self.readingHistoryDirectoryURL = readingHistoryDirectoryURL
        self.now = now
        self.recognizeTextLines = recognizeTextLines
        self.translateTexts = translateTexts
        self.canGenerateReplies = canGenerateReplies
        self.generateReplyTexts = generateReplyTexts
        self.selectedTranslationMethod = selectedTranslationMethod
        self.selectedTargetLanguage = selectedTargetLanguage
        self.selectedChatPartnerRelationship = selectedChatPartnerRelationship
        self.generateTranslationsAndReplies = generateTranslationsAndReplies
        self.selectedChatReadingMethod = selectedChatReadingMethod
        self.prefetchesScreenTranslationOverlays = prefetchesScreenTranslationOverlays
        self.recognizeCutOffMessageEdges = recognizeCutOffMessageEdges
        self.readChatFromImage = readChatFromImage
        diagnostics = diagnosticsFileURL.flatMap { loadScreenCaptureDiagnostics(fileURL: $0) }
        deleteLatestReadingWhileNotCapturing()
        forgetKeyboardScreens(deletesFiles: true)
        forgetTranslationRequests()
    }

    /// 利用者が同意した後に呼ぶ。取り込む対象を選ぶシステムの画面を出す。取り込み中の時は何もしない
    func start() {
        guard status != .capturing else {
            return
        }
        if source == nil {
            source = makeSource()
            source?.onEvent = { [weak self] in self?.handle(event: $0) }
            source?.onFrameImage = { [weak self] receivedAt, makeImage in
                guard let self else {
                    return
                }
                self.receiveFrame(receivedAt: receivedAt, makeImage: makeImage)
            }
        }
        source?.start()
    }

    /// 取り込みを止める操作をする。取り込み中でない時は何もしない。
    /// 状態が「止めた」になり読み取り結果を削除するのは、取り込みの実体が止まったと知らせた時。
    /// 止められなかった時は「取り込み中」のまま stopFailureDescription にエラーが入る (止まっていないのに止めたと出さない)
    func stop() {
        guard status == .capturing else {
            return
        }
        stopFailureDescription = nil
        source?.stop()
    }

    /// 利用者の「全部消す」。directoryURL の記録とファイルをすべて消し (全体の関数の deleteAllReadingHistory(directoryURL:))、
    /// 今の取り込みで覚えている時点と持っておいた画面を捨て、書いている動画をやめてファイルを消す
    /// (取り込みを止めた時や次に読んだ時に、消す前に読んだ画面と動画を残し直さないため)。
    /// 消す前に受け取った画面の読み取りは、消した後に終わっても時点を残さず、読み取りを待っている頼みは読まずに扱い終える。取り込み中なら、消した後に受け取る画面のために新しい動画を書き始め、
    /// 診断の記録の取り込みの動画の記録の id をその動画のものにする。
    /// 消せた時は、キーボードの上の段に並べるチャットの一覧も書き直す (消したチャットの名前を、キーボードと共有する場所に残さないため)。
    /// 閉じている途中の前の取り込みの動画は、閉じ終えた後に消す。消せなかった時 (キーボードに並べるために残した画面を消せなかった時を含む。
    /// その時も、記録とファイルを消すことと一覧を書き直すことは行う) と、一覧を書き直せなかった時はエラーを投げる
    /// (消せなかった時も、新しい動画を書き始めることと、閉じ終えた後に消し直すことはする。取り込みを動画なしで続けないため)
    func discardCaptureStateAndDeleteAllReadingHistory(directoryURL: URL) throws {
        readingHistoryDeletionCount += 1
        heldCaptureReading = nil
        lastCaptureReadingMoment = nil
        captureVideoRecorder?.cancel()
        captureRecording = nil
        captureVideoRecorder = nil
        // 消した動画に書いた映像を、作り直す動画に書いたものとして扱わない。前の動画の位置を持つ時点を残さないよう、受け取った映像ごと忘れる
        let keptScreensDeletionError = forgetReadScreens(deletesKeyboardScreenFiles: true)
        defer {
            if status == .capturing {
                startCaptureRecording()
                diagnostics?.captureRecordingID = captureRecording?.id
                saveDiagnostics()
            }
            if let previousFinishTask = captureVideoFinishTask {
                captureVideoFinishTask = Task {
                    await previousFinishTask.value
                    // 消せない時は、次に一覧を開いた時か次の取り込みで、記録に無い動画のファイルとして消し直す
                    try? removeExpiredReadingHistory(now: now(), directoryURL: directoryURL)
                }
            }
        }
        try deleteAllReadingHistory(directoryURL: directoryURL)
        try saveKeyboardChats(readingHistoryDirectoryURL: directoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
        if let keptScreensDeletionError {
            throw keptScreensDeletionError
        }
    }

    /// 取り込みの実体が知らせた出来事で、状態と診断の記録を移す
    private func handle(event: ScreenCaptureEvent) {
        switch event {
        case .started:
            // 取り込み中に届く started は、利用者が取り込む対象を選び直して、新しい対象の映像が始まったことを表す。
            // 前の対象の画面の読み取りが途中でも、その結果を新しい対象の読み取り結果として保存しないよう、取り込みの回を進める
            appendLatestFrameToCaptureVideoIfNotAppended()
            captureCount += 1
            if status != .capturing {
                failedToDeleteLatestReading = false
            }
            forgetReadScreens(deletesKeyboardScreenFiles: true)
            guard status != .capturing else {
                return
            }
            status = .capturing
            captureStartedAt = now()
            missingTranslationLanguages = nil
            forgetTranslationRequests()
            startCaptureRecording()
            diagnostics = ScreenCaptureDiagnostics(
                startedAt: now(),
                stoppedAt: nil,
                stopReason: nil,
                lastFrameReceivedAt: nil,
                receivedFrameCount: 0,
                scenePhaseChanges: [ScenePhaseChange(changedAt: now(), scenePhase: scenePhaseName(scenePhase: scenePhase))],
                captureRecordingID: captureRecording?.id
            )
            saveDiagnostics()
        case .frameReceived(let receivedAt):
            guard status == .capturing else {
                return
            }
            diagnostics?.lastFrameReceivedAt = receivedAt
            diagnostics?.receivedFrameCount += 1
            // 1 秒: 映像は 1 秒に何十枚も届くため、そのたびにファイルへ書かない。
            // アプリが止まる前に終了した時に、最後に映像を受け取った時刻が 1 秒より古くならない間隔として置いた値
            if savedLastFrameReceivedAt.map({ receivedAt.timeIntervalSince($0) >= 1 }) ?? true {
                saveDiagnostics()
            }
        case .selectionCancelled:
            break
        case .stoppedByUser:
            guard status == .capturing else {
                return
            }
            finishCapturing(status: .stopped, stopReason: .stoppedOutsideApp)
        case .stoppedByApp:
            guard status == .capturing else {
                return
            }
            finishCapturing(status: .stopped, stopReason: .stoppedInApp)
        case .stopFailed(let failureDescription):
            guard status == .capturing else {
                return
            }
            stopFailureDescription = failureDescription
        case .failed(let failureDescription):
            if status == .capturing {
                finishCapturing(status: .failed, stopReason: .error(failureDescription))
            } else {
                status = .failed
                diagnostics = ScreenCaptureDiagnostics(
                    startedAt: nil,
                    stoppedAt: now(),
                    stopReason: .error(failureDescription),
                    lastFrameReceivedAt: nil,
                    receivedFrameCount: 0
                )
                saveDiagnostics()
            }
        }
    }

    /// キーボードの「返信を書く」の頼み (番号 requestNumber) を受け取った時に呼ぶ。頼まれた時に最後に受け取っていた映像 (今の画面) を読んで、
    /// 翻訳と返信案を作り、読み取り結果として保存する。chatSelectionState は、頼まれた時にキーボードで選ばれていたチャットを表す値
    /// (chatSelectionState(chatID:)。選ばれていない時は 0)。選ばれているチャットが履歴にある時は、画面から読んだ名前が違っても、
    /// そのチャットで選んである言語と相手との関係で作り、読み取った時点をそのチャットに入れる。同じ画面・同じ発言でも、頼まれるたびに画面を読み直し、返信案を作り直す (前に訳した発言の訳文は使い回す)。
    /// screenSelectionState は、頼まれた時にキーボードで選ばれていた画面を表す値 (keyboardScreenSelectionState(screens:selectedNumbers:))。
    /// 0 (キーボードに画面が並んでいなかった) の時は、最後に受け取った映像を読む。0 でない時は、選ばれていた画面だけを古い順に読み、
    /// 重なった発言を 1 つにまとめて (mergedScreenMessages(screenMessages:))、翻訳と返信案を 1 回作る。選ばれていた画面が 1 枚も残っていない時は、読まずに扱い終える。
    /// 選ばれた画面のうち一番新しく残した画面は、最後に受け取った映像がそこから大きく変わっていなくて、訳す範囲が画面を切り落としていなければ、その映像を読む
    /// (残した後の小さな変化を読むため。大きく変わっている時は、利用者がまだキーボードで見ていない画面なので読まない)。
    /// 受け取った時に、キーボードと共有する状態のファイルに requestNumber を受け取った頼みとして書き (キーボードが、頼みが届いたことを見られるようにする)、
    /// 取り込み中なら診断の記録にも残す。
    /// 扱い終えたら (読み取り結果を作れなかった時を含む)、キーボードと共有する状態のファイルに requestNumber と、作れなかった時はその理由を書く。
    /// 取り込み中でない時と、読める画面が無い時 (screenSelectionState が 0 で、映像をまだ 1 枚も受け取っていない) は、読まずに扱い終えたものとして書く (キーボードを待たせ続けないため)。
    /// screenSelectionState が 0 でない時は、最後に受け取った映像が無くても、選ばれていた残した画面を読む。
    /// 前の頼みの読み取りが途中の時は、その読み取りが終わった後に、頼まれた時の画面を読む (待っている間に画面が変わっても、利用者が「返信を書く」を押した時の画面を訳すため)。
    /// 待っている間に次の頼みが届いた時は、最後の頼みだけを扱う。
    /// 読み取りの途中か待っている間に、取り込みが始め直された・対象が選び直された時は、前の対象の画面について届いた頼みを、
    /// 読み取り結果を作れなかったものとして扱い終える (頼まれていない画面の取り込みに、前の画面の読み取り結果を残さないため)。
    /// 取り込みが止まったままの時は、その頼みを扱い終えたと書かない (止まった時に書いた「取り込み中でない」を上書きしないため)
    func handleTranslationRequest(requestNumber: UInt64, chatSelectionState: UInt64, screenSelectionState: UInt64) {
        let requestedAt = now()
        receivedTranslationRequestNumber = requestNumber
        saveKeyboardCaptureStatus()
        if status == .capturing {
            diagnostics?.translationRequests.recordReceived(requestNumber: requestNumber, date: requestedAt)
            saveDiagnostics()
        }
        let latestFrameImage = makeLatestFrameImageForTranslationRequest()
        let selectedScreens = selectedKeyboardScreens(selectionState: screenSelectionState, screens: keyboardScreens)
        startOrHoldReading(
            translationRequestScreen: TranslationRequestScreen(
                requestNumber: requestNumber,
                failedToMakeLatestFrameImage: selectedScreens == nil && status == .capturing && latestFrame != nil && latestFrameImage == nil,
                requestedAt: requestedAt,
                // 履歴を残せない時は、チャットが選ばれていないものとして扱う
                selectedChatID: selectedChatID(
                    selectionState: chatSelectionState,
                    chatIDs: readingHistoryDirectoryURL.map { loadChats(directoryURL: $0).map(\.id) } ?? []
                ),
                // 残す秒数の上限 (keyboardScreenLifetime) では絞らない: 上限はキーボードに並べるかを決めるだけで、キーボードに並んでいて選ばれた画面は、
                // 押すまでに上限を過ぎても読む。上限を過ぎて並ばなくなるのは古い方の画面で、選ばれた画面は新しい方から数えるため、絞らなくても同じ画面を指す
                screens: selectedScreens.map {
                    makeRequestScreens(selectedScreens: $0, latestFrameImage: latestFrameImage, requestedAt: requestedAt)
                }
                    ?? latestFrameImage.map { image -> [(shownInVideoAt: Date, readVerticalRange: ClosedRange<CGFloat>?, makeImage: @MainActor () -> CGImage?)] in
                        [(requestedAt, nil, { @MainActor () -> CGImage? in image })]
                    } ?? [],
                captureCount: captureCount,
                readingHistoryDeletionCount: readingHistoryDeletionCount
            ))
    }

    /// 今の取り込みの回 (count) と、今の取り込みを始めた時刻 (startedAt)。取り込み中でない時は nil。
    /// 取り込み中に撮ったスクリーンショットを見つける側 (TakenScreenshotReceiver) が、今の取り込みの間に撮ったものだけを、見つけた時の回を添えて渡すために読む
    var capturingCapture: (count: Int, startedAt: Date)? {
        status == .capturing ? captureStartedAt.map { (captureCount, $0) } : nil
    }

    /// キーボードが、見ている画面 (番号 screenNumber) の文字に訳文を重ねた画像を頼んだ時に呼ぶ。
    /// 本体アプリの中の元の大きさの画面を読み、文字の位置に訳文を重ねて (makeScreenTranslationOverlayImage)、大きく出す画像と同じ切り出しと幅で
    /// キーボードと共有する場所に書く (keyboardScreenTranslatedImageFileURL)。作れなかった時は、理由を同じ場所に書く (keyboardScreenTranslationFailureFileURL)。
    /// 訳す先は、アプリ全体で選ばれている言語 (チャットごとの言語は使わない: 画面がどのチャットかを決める前に訳すため)。
    /// 「返信を書く」の頼みと違い、読み取り結果・履歴・診断の記録・キーボードと共有する状態は変えず、返信案も作らない。
    /// 訳す先の言語が、前に画像を作った時から選び直されていた時 (本体アプリを起動してから初めて頼まれた時を含む) は、残している画面の
    /// 訳文を重ねた画像と作れなかった理由をすべて消してから作る (前の言語の画像を、今の言語の結果として出さないため。キーボードは、画像が消えたことを見て待つ表示に戻す)。
    /// 先に作っておく時 (isPrefetch) も、画像を作る処理は頼まれた時と同じ。ただし、足りない言語の記録 missingTranslationLanguages は、
    /// 訳し終えるまでに利用者に頼まれなかった時は変えない (translateForScreenTranslationOverlay)。
    /// 先に作っておく時は、利用者が先に作らない設定にしている時 (prefetchesScreenTranslationOverlays) と、その画面が新しい方からの枚数
    /// (screenNumbersToPrefetchTranslationOverlay) に入らない時は、何も始めない。
    /// 取り込み中でない時・その番号の画面を残していない時・その画面の画像を作っている途中の時・今の言語で作った画像が既にある時は、
    /// 画像も理由も書かない。頼まれた時は、どの時だったかを控え screenTranslationOverlayEvents に足し、先に作っておく時は足さない
    /// (作っている途中の時・画像が既にある時。画面が落ち着くたびに呼ばれ、控えが埋まるため)。
    /// 先に作っておく時は、前に作れなかった理由が残っている画面も始めない (控えにも足さない。頼まれた時は作り直す)。
    /// 作っている間に取り込みが終わった時と、その画面が残す対象から外れた時は、何も書かない。
    /// 作っている間に、訳文を重ねた画像が作り直しになった時 (訳す先の言語を選び直した後の頼み (どの画面のものでも) が届いた・言語のダウンロードが終わった) は、
    /// 作った画像を書かず、作り直す
    /// isPrefetch は、利用者に頼まれてではなく、先に作っておくために始める時に true (prefetchScreenTranslationOverlays)。
    /// 先に作っておくために始めた処理は、もっと新しい画面を優先する時に止められ、止められた時は何も書かない。
    /// 利用者に頼まれた時 (false) は、その画面の作っている途中の処理を、止められない処理に変える
    /// (既に止めた処理は、終わった時に作れていればその画像を使い、作れていなければ結果を使わず、頼まれた処理として作り直す)
    func handleScreenTranslationOverlayRequest(screenNumber: UInt32, isPrefetch: Bool) {
        // 先に作っておく処理は、始める時にも、設定と、新しい方からの枚数に入るかを確かめる (作り直しで呼ばれた時に、作っている間に
        // 利用者が先に作らない設定へ切り替えていることと、もっと新しい画面が残って枚数から外れていることがあるため)
        guard !isPrefetch || (prefetchesScreenTranslationOverlays() && screenNumbersToPrefetchTranslationOverlay.contains(screenNumber)) else {
            return
        }
        if !isPrefetch {
            prefetchingScreenTranslationOverlayNumbers.remove(screenNumber)
        }
        guard status == .capturing, let keyboardScreensDirectoryURL, let captureScreensDirectoryURL else {
            recordScreenTranslationOverlayEvent(screenNumber: screenNumber, event: .ignoredNotCapturing)
            return
        }
        guard keyboardScreens.contains(where: { $0.number == screenNumber }) else {
            recordScreenTranslationOverlayEvent(screenNumber: screenNumber, event: .ignoredUnknownScreen)
            return
        }
        let targetLanguage = selectedTargetLanguage()
        if screenTranslationOverlayTargetLanguage != targetLanguage {
            invalidateScreenTranslationOverlays(keyboardScreensDirectoryURL: keyboardScreensDirectoryURL)
            screenTranslationOverlayTargetLanguage = targetLanguage
        }
        // 先に作っておく時は、画面が落ち着くたびに呼ばれるため、始めなかったことを控えに足さない (控えが、利用者の頼みと関係の無い行で埋まるため)
        guard screenTranslationOverlayTasks[screenNumber] == nil else {
            if !isPrefetch {
                recordScreenTranslationOverlayEvent(screenNumber: screenNumber, event: .ignoredAlreadyMaking)
            }
            return
        }
        guard !FileManager.default.fileExists(atPath: keyboardScreenTranslatedImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: screenNumber).path)
        else {
            if !isPrefetch {
                recordScreenTranslationOverlayEvent(screenNumber: screenNumber, event: .ignoredImageExists)
            }
            return
        }
        // 先に作っておく時は、前に作れなかった画面を作り直さない (画面が落ち着くたびに、文字の無い画面を読み直し続けないため)。利用者に頼まれた時は作り直す
        guard
            !isPrefetch
                || !FileManager.default.fileExists(
                    atPath: keyboardScreenTranslationFailureFileURL(directoryURL: keyboardScreensDirectoryURL, number: screenNumber).path)
        else {
            return
        }
        recordScreenTranslationOverlayEvent(screenNumber: screenNumber, event: isPrefetch ? .startedPrefetch : .started)
        if isPrefetch {
            prefetchingScreenTranslationOverlayNumbers.insert(screenNumber)
        }
        // 前に作れなかった理由が残っていると、キーボードが、作り直している間も失敗として出すため
        try? FileManager.default.removeItem(at: keyboardScreenTranslationFailureFileURL(directoryURL: keyboardScreensDirectoryURL, number: screenNumber))
        screenTranslationOverlayTasks[screenNumber] = Task { [captureCount, generation = screenTranslationOverlayGeneration] in
            let result: Result<CGImage, KeyboardTranslationFailure>
            if let image = loadCaptureScreenImage(captureScreensDirectoryURL: captureScreensDirectoryURL, number: screenNumber) {
                result = await makeScreenTranslationOverlayImage(
                    image: image,
                    targetLanguage: targetLanguage,
                    recognizeTextLines: recognizeTextLines,
                    translateTexts: {
                        try await self.translateForScreenTranslationOverlay(screenNumber: screenNumber, captureCount: captureCount, texts: $0, targetLanguage: $1)
                    }
                ).flatMap {
                    // 元の大きく出す画像と同じ範囲 (Poppo のキーボードが映っていれば、その上だけ) で切り出す。?? 1: キーボードが映っていない画面は、画面の下の端まで
                    makeKeyboardScreenImage(image: $0, verticalRange: 0...(poppoKeyboardTopEdge(image: image) ?? 1), width: keyboardScreenLargeImageWidth)
                        .map { .success($0) } ?? .failure(.failed)
                }
            } else {
                result = .failure(.failed)
            }
            screenTranslationOverlayTasks[screenNumber] = nil
            // 作り終えた時にまだ先に作っておく処理のままか (作っている間に利用者に頼まれると、集合から外れている)
            let isStillPrefetch = prefetchingScreenTranslationOverlayNumbers.remove(screenNumber) != nil
            if Task.isCancelled {
                if isStillPrefetch {
                    recordScreenTranslationOverlayEvent(screenNumber: screenNumber, event: .droppedPrefetchForNewerScreen)
                    return
                }
                // 止めた後、この処理が終わる前に利用者に頼まれた。作れなかった時は、止めたことによる失敗かもしれないため、結果を使わず、
                // 頼まれた処理として作り直す。作れていた時 (文字の読み取りと翻訳が、止められても最後まで動いた) は、作り直さずにその画像を使う
                if case .failure = result {
                    handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: false)
                    return
                }
            }
            guard isCapturing(captureCount: captureCount), keyboardScreens.contains(where: { $0.number == screenNumber }) else {
                recordScreenTranslationOverlayEvent(screenNumber: screenNumber, event: .droppedCaptureEndedOrScreenRemoved)
                return
            }
            guard screenTranslationOverlayGeneration == generation else {
                // 作っている間に、訳文を重ねた画像が作り直しになった (invalidateScreenTranslationOverlays): 訳す先の言語を選び直した後の頼み (この画面か、
                // ほかの画面の) が届いたか、言語のダウンロードが終わった。この結果は、前の言語か、言語が入る前の翻訳で作ったもののため使わず、作り直す
                // (言語を選び直した後の頼みが、この画面の頼みだったなら、作っている途中で始められていない。ほかの画面の頼みだった時も、余分に 1 枚作るだけで済む)
                recordScreenTranslationOverlayEvent(screenNumber: screenNumber, event: .remakingForInvalidatedImage)
                // 作り直しも、利用者に頼まれていなければ、先に作っておく処理 (新しい画面を優先する時に止められる処理) のままにする
                handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: isStillPrefetch)
                return
            }
            do {
                try writeScreenImageFile(
                    image: try result.get(), fileURL: keyboardScreenTranslatedImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: screenNumber))
                recordScreenTranslationOverlayEvent(screenNumber: screenNumber, event: .wroteImage)
            } catch {
                // 画像を書けなかった時も、作れなかった時と同じく理由を書く (キーボードが待ち続けないため)。理由も書けない時は、キーボードが待つ上限で止める
                let failure = (error as? KeyboardTranslationFailure) ?? .failed
                do {
                    try Data(failure.rawValue.utf8).write(
                        to: keyboardScreenTranslationFailureFileURL(directoryURL: keyboardScreensDirectoryURL, number: screenNumber), options: .atomic)
                    recordScreenTranslationOverlayEvent(screenNumber: screenNumber, event: .wroteFailure(failure))
                } catch {
                    recordScreenTranslationOverlayEvent(screenNumber: screenNumber, event: .failedToWriteFailure(failure))
                }
            }
        }
    }

    /// キーボードに並ぶ画面のうち、訳文を重ねた画像を先に作っておく画面 (新しい方から screenTranslationOverlayPrefetchCount 枚) の番号。新しい順
    private var screenNumbersToPrefetchTranslationOverlay: [UInt32] {
        Array(keyboardScreens.map(\.number).sorted(by: >).prefix(screenTranslationOverlayPrefetchCount))
    }

    /// キーボードに並ぶ画面のうち新しい方から screenTranslationOverlayPrefetchCount 枚の、訳文を重ねた画像を、利用者が画像をタップする前に作り始める
    /// (タップした時の待ち時間を無くすため。owner が 2026-12-23 に決めた)。Poppo のキーボードが画面に映っている間に、画面が落ち着くたびに呼ぶ。
    /// 先に作っておくために始めた処理のうち、その枚数から外れた画面のものは止める (新しく残った画面を優先する)。
    /// 利用者が先に作らない設定にしている時 (prefetchesScreenTranslationOverlays が false) は、何も始めず、何も止めない
    private func prefetchScreenTranslationOverlays() {
        guard prefetchesScreenTranslationOverlays() else {
            return
        }
        for screenNumber in prefetchingScreenTranslationOverlayNumbers where !screenNumbersToPrefetchTranslationOverlay.contains(screenNumber) {
            screenTranslationOverlayTasks[screenNumber]?.cancel()
        }
        for screenNumber in screenNumbersToPrefetchTranslationOverlay {
            handleScreenTranslationOverlayRequest(screenNumber: screenNumber, isPrefetch: true)
        }
    }

    /// 訳文を重ねた画像の頼みについて起きたこと (event。画面の番号 screenNumber) を、今の時刻を付けて控えの末尾に足し、古い方から上限を超えた分を捨てる
    private func recordScreenTranslationOverlayEvent(screenNumber: UInt32, event: ScreenTranslationOverlayEvent) {
        screenTranslationOverlayEvents = Array((screenTranslationOverlayEvents + [(now(), screenNumber, event)]).suffix(screenTranslationOverlayEventLimit))
    }

    /// 頼まれた画面 (translationRequestScreen) の読み取りを始める。前の読み取りが途中の時は始めず、その読み取りが終わった後に読む画面として持つ
    /// (前に持っていた画面は捨てる: 最後の頼みだけを扱う)
    private func startOrHoldReading(translationRequestScreen: TranslationRequestScreen) {
        guard readingTask == nil else {
            translationRequestWaitingForReading = translationRequestScreen
            return
        }
        startReading(translationRequestScreen: translationRequestScreen)
    }

    /// 取り込み中に利用者が撮ったスクリーンショット (image) を受け取った時に呼ぶ。image を読んで翻訳と返信案を作り、読み取り結果として保存する
    /// (結果は、次にキーボードが出た時に読まれる。撮った時にキーボードが出たままかは実機で確かめていない)。
    /// キーボードの「返信を書く」の頼みと同じに扱う: 受け取った時刻から作った番号 (translationRequestNumber(date:)) の頼みとして、
    /// 受け取ったこと・扱い終えたこと・作れなかった理由を、キーボードと共有する状態のファイルと診断の記録に書く。
    /// 前の頼みの読み取りが途中の時の扱いも handleTranslationRequest と同じ。
    /// チャットは画面から読んだ名前で決める (キーボードで選ばれていたチャットは、キーボードの頼みと違って届かないため)。
    /// 最後に受け取った映像を、動画に書いていなければ書く (読み取った時点から開く動画の位置に、撮った時の画面が映っているようにするため)。
    /// 待っている頼みがあった時は、その頼みを捨ててスクリーンショットを読む (最後の頼みだけを扱う。番号は時刻から作るため、
    /// スクリーンショットの番号は待っていたキーボードの頼みの番号より大きく、キーボードは扱い終えた番号を見て、待つのをやめてこの結果を出す)。
    /// takenAt は利用者がスクリーンショットを撮った時刻で、読み取った時点から開く動画の位置に使う
    /// (受け取るまでに画面が変わっていても、撮った時の画面が映っている位置を開くため)。
    /// captureCount は、スクリーンショットを見つけた時の取り込みの回 (capturingCapture の count)。
    /// 取り込み中でない時と、見つけた後に取り込みが終わった (止めた後に始め直した時と、対象を選び直した時を含む) 時は何もしない
    /// (キーボードと共有する状態のファイルにも書かない。前の取り込みで撮ったスクリーンショットを、次の取り込みの読み取り結果にしないため)
    func handleTakenScreenshot(image: CGImage, takenAt: Date, captureCount: Int) {
        guard isCapturing(captureCount: captureCount) else {
            return
        }
        let requestedAt = now()
        let requestNumber = translationRequestNumber(date: requestedAt)
        receivedTranslationRequestNumber = requestNumber
        saveKeyboardCaptureStatus()
        diagnostics?.translationRequests.recordReceived(requestNumber: requestNumber, date: requestedAt)
        saveDiagnostics()
        _ = makeLatestFrameImageForTranslationRequest()
        startOrHoldReading(
            translationRequestScreen: TranslationRequestScreen(
                requestNumber: requestNumber,
                failedToMakeLatestFrameImage: false,
                requestedAt: requestedAt,
                selectedChatID: nil,
                screens: [(takenAt, nil, { @MainActor () -> CGImage? in image })],
                captureCount: captureCount,
                readingHistoryDeletionCount: readingHistoryDeletionCount
            ))
    }

    /// キーボードで、番号 screenNumber の画面の訳す範囲を利用者が動かした時に呼ぶ。topEdge・bottomEdge は、動かした後の範囲の端 (画面の高さを 1 とした位置)。
    /// 範囲を、その画面で選べる範囲に収めて (keyboardScreenCropRangeSetByUser(cropRange:topEdge:bottomEdge:)) 覚え、キーボードと共有する場所の範囲を書き換える。
    /// その画面の、途切れた発言から範囲を決める処理がまだ終わっていなければ止める (利用者が動かした範囲を、後から書き換えないため)。
    /// 取り込み中でない時・残した画面に無い番号の時は何もしない。書けない時は範囲を覚えない
    /// (キーボードは、前の範囲の線に戻る。キーボードに出ている範囲と、「返信を書く」で読む範囲が食い違わないようにするため)
    func handleScreenCropRangeRequest(screenNumber: UInt32, topEdge: Double, bottomEdge: Double) {
        guard status == .capturing, keyboardScreens.contains(where: { $0.number == screenNumber }), let cropRange = keyboardScreenCropRanges[screenNumber],
            let keyboardScreensDirectoryURL
        else {
            return
        }
        cutOffMessageEdgeTasks.removeValue(forKey: screenNumber)?.cancel()
        let cropRangeSetByUser = keyboardScreenCropRangeSetByUser(cropRange: cropRange, topEdge: topEdge, bottomEdge: bottomEdge)
        if (try? saveReadingHistoryFile(
            value: cropRangeSetByUser, fileURL: keyboardScreenCropRangeFileURL(directoryURL: keyboardScreensDirectoryURL, number: screenNumber))) != nil
        {
            keyboardScreenCropRanges[screenNumber] = cropRangeSetByUser
        }
    }

    /// キーボードで選ばれた画面 (selectedScreens。古い順) を画像にする処理と、その画面が取り込みの動画に映っている時刻と、
    /// その画面の読む範囲 (readVerticalRange。その画面の訳す範囲。範囲を覚えていない画面は nil) を、古い順に返す。
    /// latestFrameImage は、頼まれた時に最後に受け取っていた映像の画像 (無い時は nil)、requestedAt は頼まれた時刻。
    /// 一番新しく残した画面 (keyboardScreens の末尾) は、latestFrameImage がそこから大きく変わっていなくて、訳す範囲が画面を切り落としていなければ、latestFrameImage を返す処理と requestedAt にする
    /// (頼まれた時の映像は、次の映像を書くまで動画に映っている)。
    /// ほかの画面は、本体アプリの中に置いた元の大きさの画面を読み込む処理 (読む時にファイルが消えていれば nil を返す) と、その画面を受け取った時刻にする
    private func makeRequestScreens(
        selectedScreens: [KeyboardScreen], latestFrameImage: CGImage?, requestedAt: Date
    ) -> [(shownInVideoAt: Date, readVerticalRange: ClosedRange<CGFloat>?, makeImage: @MainActor () -> CGImage?)] {
        let unchangedLatestFrameImage = latestFrameImage.flatMap { image in
            lastKeptScreen.flatMap { lastKeptScreen in
                screenLuminanceGrid(image: image).flatMap { grid in
                    isScreenChangedLargely(
                        previousGrid: lastKeptScreen.grid,
                        previousKeyboardTopEdge: lastKeptScreen.keyboardTopEdge,
                        grid: grid,
                        keyboardTopEdge: poppoKeyboardTopEdge(image: image)
                    ) ? nil : image
                }
            }
        }
        return selectedScreens.map {
            [captureScreensDirectoryURL, newestKeyboardScreen = keyboardScreens.last] selectedScreen -> (
                shownInVideoAt: Date, readVerticalRange: ClosedRange<CGFloat>?, makeImage: @MainActor () -> CGImage?
            ) in
            // 訳す範囲が画面を切り落としている時は、頼まれた時の映像ではなく、残した画面を読む
            // (範囲は残した画面で決めたもので、その後に少し動いた映像に当てると、範囲の外へ出た発言を落とす)
            if selectedScreen == newestKeyboardScreen, let unchangedLatestFrameImage,
                keyboardScreenCropRanges[selectedScreen.number].map({ $0.topEdge <= 0 && $0.bottomEdge >= $0.visibleBottomEdge }) != false
            {
                return (requestedAt, nil, { @MainActor () -> CGImage? in unchangedLatestFrameImage })
            }
            return (
                selectedScreen.capturedAt,
                // キーボードが暗く見せている範囲の外は読まない (本体アプリが決めた範囲も、利用者が動かした範囲も同じ)
                keyboardScreenCropRanges[selectedScreen.number].map { CGFloat($0.topEdge)...CGFloat($0.bottomEdge) },
                { @MainActor () -> CGImage? in
                    captureScreensDirectoryURL.flatMap { loadCaptureScreenImage(captureScreensDirectoryURL: $0, number: selectedScreen.number) }
                }
            )
        }
    }

    /// 翻訳を頼まれた時に読む画面として、最後に受け取った映像 (latestFrame) を画像にして返す。動画に書いていなければ書く。
    /// 取り込み中でない時と、映像が無い時は nil を返す。画像にできなかった時は、文字の読み取りの失敗として診断の記録に残して nil を返す
    private func makeLatestFrameImageForTranslationRequest() -> CGImage? {
        guard status == .capturing, let latestFrame else {
            return nil
        }
        do {
            let image = try latestFrame.makeImage()
            appendLatestFrameImageToCaptureVideoIfNotAppended(image: image, receivedAt: latestFrame.receivedAt)
            return image
        } catch {
            diagnostics?.reading.recognition.recordFailure(date: now(), failureDescription: screenReadingFailureDescription(error: error))
            saveDiagnostics()
            return nil
        }
    }

    /// 最後に受け取った映像 (latestFrame。receivedAt に受け取った) を画像にしたもの (image) を、動画に書いていなければ、今の取り込みの動画に書く
    /// (前に書いてから captureVideoFrameInterval 秒経っていなくても書く: 読む画面・残す画面が、その画面を受け取った時刻の動画に映っているようにするため)。
    /// 前の画面を符号化している途中で書けなかった時は、書いていないままにする (次の映像が届いた時か、取り込みが終わる時に書き直す)
    private func appendLatestFrameImageToCaptureVideoIfNotAppended(image: CGImage, receivedAt: Date) {
        guard !latestFrameAppendedToCaptureVideo else {
            return
        }
        lastImageMadeAt = receivedAt
        latestFrameAppendedToCaptureVideo = appendToCaptureVideo(image: image, receivedAt: receivedAt)
    }

    /// 翻訳を頼まれた画面 (translationRequestScreen) の読み取りを始める。途中の読み取りが無い時にだけ呼ぶ。
    /// 読む画面が無い時と、頼まれた後に取り込みの回が変わった時・利用者が履歴を全部消した時 (消す前の画面の内容を、消した後にキーボードへ出さないため) は、
    /// 読まずに、読み取り結果を作れなかったものとして扱い終える
    private func startReading(translationRequestScreen: TranslationRequestScreen) {
        guard !translationRequestScreen.screens.isEmpty,
            isCapturing(captureCount: translationRequestScreen.captureCount),
            translationRequestScreen.readingHistoryDeletionCount == readingHistoryDeletionCount
        else {
            finishTranslationRequest(
                requestNumber: translationRequestScreen.requestNumber,
                captureCount: translationRequestScreen.captureCount,
                // 読む画面が無い時だけ、利用者に画面が無いことを知らせる。取り込みの回が変わった時・履歴を消された時・
                // 最後に受け取った映像を画像にできなかった時は、そのほかの失敗にする
                failure: translationRequestScreen.screens.isEmpty && !translationRequestScreen.failedToMakeLatestFrameImage
                    && isCapturing(captureCount: translationRequestScreen.captureCount) ? .noScreen : .failed
            )
            return
        }
        // 使えるかの判定・生成・診断の記録が同じモデルと方法を指すよう、この読み取りで使うモデルと翻訳を作る方法をここで 1 回だけ決める
        // (読み取りの途中で開発者メニューから選び直されても、この読み取りには効かせない)
        let readingSelection = ChatReadingSelection(translationMethod: selectedTranslationMethod(), replyModel: selectedReplyModel())
        let chatReadingMethod = selectedChatReadingMethod()
        // 訳文の控えは Translation で訳す読み取りでだけ使う。ほかの方法で読んだ後は、Translation に戻しても前の訳文を使い回さない
        // (方法を変えた後は訳し直す。https://github.com/bannzai/poppo/issues/126 )
        if chatReadingMethod != .textRecognition || readingSelection.translationMethod != .translationFramework {
            rememberedTranslations = nil
        }
        readingTask = Task {
            let failure = await self.readScreens(
                screens: translationRequestScreen.screens,
                readAt: translationRequestScreen.requestedAt,
                selectedChatID: translationRequestScreen.selectedChatID,
                captureCount: translationRequestScreen.captureCount,
                readingHistoryDeletionCount: translationRequestScreen.readingHistoryDeletionCount,
                readingSelection: readingSelection,
                chatReadingMethod: chatReadingMethod
            )
            self.readingTask = nil
            // 読み取りの途中で取り込みが終わった時は、終わった時に書いた「取り込み中でない」を上書きしない。
            // 取り込みの回が変わった時の readScreens は保存せずに理由を返すため、作れなかったものとして扱い終える
            if self.status == .capturing {
                self.finishTranslationRequest(
                    requestNumber: translationRequestScreen.requestNumber,
                    captureCount: translationRequestScreen.captureCount,
                    failure: failure
                )
            }
            if let waitingRequestScreen = self.translationRequestWaitingForReading {
                self.translationRequestWaitingForReading = nil
                // 取り込みが終わっている時は、待っていた頼みを扱わずに捨てる (扱い終えたと書くと、終わった時に書いた「取り込み中でない」を上書きする)
                if self.status == .capturing {
                    self.startReading(translationRequestScreen: waitingRequestScreen)
                }
            }
        }
    }

    /// 今の取り込みで受け取った映像と、読んだ画面について覚えていること (動画に書いた時刻・最後の映像・訳文の控え) を捨て、
    /// キーボードに並べるために残した画面を消す。
    /// 取り込みが始まった時・対象を選び直した時・終わった時・利用者が履歴を全部消した時に呼び、前の取り込みで受け取った画面を読まない。
    /// deletesKeyboardScreenFiles が false の時 (取り込みが終わった時) は、残した画面のファイルを消さない (forgetKeyboardScreens(deletesFiles:))。
    /// 残した画面を消せなかった時は、そのエラーを返す。消せた時と消さない時は nil
    @discardableResult private func forgetReadScreens(deletesKeyboardScreenFiles: Bool) -> (any Error)? {
        lastImageMadeAt = nil
        latestFrame = nil
        latestFrameAppendedToCaptureVideo = false
        rememberedTranslations = nil
        return forgetKeyboardScreens(deletesFiles: deletesKeyboardScreenFiles)
    }

    /// キーボードに並べるために残した画面 (小さい画像・大きく出す画像・キーボードに頼まれた時と先に作っておく時に作る訳文を重ねた画像とそれを作れなかった理由・一覧、元の大きさの画面) を消し、残した画面について覚えていることを捨てる。
    /// 落ち着いたかを確かめる予約も止める。消せなかった時は failedToDeleteLatestReading を true にして、そのエラーを返す。消せた時は nil。
    /// 残す場所が無い時は、覚えていることだけを捨てて nil を返す。
    /// deletesFiles が false の時は、覚えていることだけを捨て、ファイルは残して nil を返す (取り込みが止まった後も、キーボードが、止まる前に残した画面を
    /// 残す秒数の上限まで出せるようにする。owner が 2026-12-31 に実機で見て頼んだ。残したファイルは、次に取り込みを始めた時・本体アプリを起動した時・
    /// 利用者が履歴を全部消した時・上限を過ぎた後に本体アプリの画面を出した時 (handle(scenePhase:)) に消す)
    @discardableResult private func forgetKeyboardScreens(deletesFiles: Bool) -> (any Error)? {
        screenKeepingTask?.cancel()
        screenKeepingTask = nil
        for cutOffMessageEdgeTask in cutOffMessageEdgeTasks.values {
            cutOffMessageEdgeTask.cancel()
        }
        cutOffMessageEdgeTasks = [:]
        keyboardScreens = []
        keyboardScreenCropRanges = [:]
        lastKeptScreen = nil
        lastScreenSample = nil
        guard deletesFiles, let keyboardScreensDirectoryURL, let captureScreensDirectoryURL else {
            return nil
        }
        do {
            try deleteKeyboardScreens(keyboardScreensDirectoryURL: keyboardScreensDirectoryURL, captureScreensDirectoryURL: captureScreensDirectoryURL)
            return nil
        } catch {
            failedToDeleteLatestReading = true
            return error
        }
    }

    /// 映像を受け取るたびに呼び、画面が落ち着いたかを確かめる (sampleLatestFrame(captureCount:)) のを、間隔 (waitForScreenSampleInterval) の後に 1 回だけ予約する。
    /// 既に予約してある時と、画面を残す場所が無い時は何もしない。
    /// 確かめた結果、確かめ直す時 (sampleLatestFrame(captureCount:) が true を返した) は、続けて次の 1 回を予約する
    private func scheduleScreenSample() {
        guard screenKeepingTask == nil, keyboardScreensDirectoryURL != nil, captureScreensDirectoryURL != nil else {
            return
        }
        screenKeepingTask = Task { [captureCount] in
            await self.waitForScreenSampleInterval()
            guard !Task.isCancelled else {
                return
            }
            self.screenKeepingTask = nil
            if self.sampleLatestFrame(captureCount: captureCount) {
                self.scheduleScreenSample()
            }
        }
    }

    /// 最後に受け取った映像 (latestFrame) を、間隔を空けて前に見た画面 (lastScreenSample) と比べ、大きく変わっていなければ落ち着いた画面とみなす。
    /// 落ち着いた画面は、前に残した画面 (lastKeptScreen) から大きく変わっている時 (isScreenChangedLargely) と、まだ 1 枚も残していない時に、
    /// キーボードに並べる画面として残す。確かめ直す時は true を返す: まだ落ち着いていない (前に見た画面が無い・大きく変わっている) 時
    /// (スクロールやキーボードの出入りの途中の画面を残さず、止まった後の画面を残すため、次の映像が届かなくても確かめ直す)。captureCount は、確かめるのを予約した時の取り込みの回。
    /// Poppo のキーボードが映っている画面は、キーボードより上だけを比べ、小さい画像と大きく出す画像もキーボードより上だけにする。
    /// 小さい画像も大きく出す画像も、途切れた発言を切り落とさない (owner の決定 2026-12-28: 残す画面は切り落とさず、訳す範囲を選べるようにする)。
    /// 訳す範囲は、始めは映っている範囲の全体にして残し、残した後に、画面の文字を読んで途切れた発言を外した範囲に書き換える
    /// (updateCropRangeFromCutOffMessageEdges。文字を読み終えるのを待たずに残す: 待つ間は次の画面を確かめられず、残る画面が減るため)。
    /// 取り込みの回が変わった時・映像が無い時・画像にできない時は残さない。
    /// 書けなかった時は残さず、次に落ち着いた画面で残し直す (前に残した画面と比べるため、大きく変わったままなら残る)。
    /// 残すと決めた画面は、動画に書いていなければ書く (残した画面を後から読んだ時点は、その画面を受け取った時刻を動画の中の位置にする。
    /// 前に書いてから captureVideoFrameInterval 秒経たずに届いた画面を書かないままにすると、その位置に前の別の画面が映るため)。
    /// 前の画面を符号化している途中で書けなかった時は、受け取られるまで待って書く (appendToCaptureVideoWaitingForWriter(image:receivedAt:)。
    /// 待つ時間を過ぎた時と、待っている間に後の画面が先に書かれた時は書かれず、その画面を受け取った時刻で読んだ時点には動画の中の位置を持たせない:
    /// captureVideoRecordingPosition(captureRecording:recorder:shownAt:)。待つ時間を過ぎた画面が最後の映像のままなら、
    /// 翻訳を頼まれた時・次の映像が届いた時・取り込みが終わる時に書き直す)。
    /// Poppo のキーボードが映っている画面が落ち着いた時は、残すかどうかが決まった後 (残す時は残した後) に、訳文を重ねた画像を先に作る
    /// (owner の決定: キーボードが出てから始める。落ち着く前には始めない: キーボードが出た直後の画面がこの後に残ると、先に始めた古い画面の処理を止めることになるため)
    private func sampleLatestFrame(captureCount: Int) -> Bool {
        guard isCapturing(captureCount: captureCount), let sampledFrame = latestFrame, let keyboardScreensDirectoryURL, let captureScreensDirectoryURL,
            // 画像にできない映像は、動画に書く時に診断の記録に残す (appendFrameToCaptureVideo)。ここでは残さないだけにする
            let image = try? sampledFrame.makeImage(),
            let grid = screenLuminanceGrid(image: image)
        else {
            return false
        }
        let keyboardTopEdge = poppoKeyboardTopEdge(image: image)
        let previousScreenSample = lastScreenSample
        lastScreenSample = (grid, keyboardTopEdge)
        guard let previousScreenSample,
            !isScreenChangedLargely(
                previousGrid: previousScreenSample.grid,
                previousKeyboardTopEdge: previousScreenSample.keyboardTopEdge,
                grid: grid,
                keyboardTopEdge: keyboardTopEdge
            )
        else {
            return true
        }
        if let lastKeptScreen,
            !isScreenChangedLargely(
                previousGrid: lastKeptScreen.grid,
                previousKeyboardTopEdge: lastKeptScreen.keyboardTopEdge,
                grid: grid,
                keyboardTopEdge: keyboardTopEdge
            )
        {
            if keyboardTopEdge != nil {
                prefetchScreenTranslationOverlays()
            }
            return false
        }
        appendLatestFrameImageToCaptureVideoIfNotAppended(image: image, receivedAt: sampledFrame.receivedAt)
        if !latestFrameAppendedToCaptureVideo {
            appendToCaptureVideoWaitingForWriter(image: image, receivedAt: sampledFrame.receivedAt)
            latestFrameAppendedToCaptureVideo = true
        }
        let cropRange = KeyboardScreenCropRange(
            topEdge: 0,
            // ?? 1: キーボードが映っていない画面は、画面の下の端まで映す
            bottomEdge: Double(keyboardTopEdge ?? 1),
            visibleBottomEdge: Double(keyboardTopEdge ?? 1)
        )
        if let thumbnail = makeKeyboardScreenImage(
            image: image, verticalRange: 0...CGFloat(cropRange.visibleBottomEdge), width: keyboardScreenThumbnailWidth),
            let largeImage = makeKeyboardScreenImage(
                image: image, verticalRange: 0...CGFloat(cropRange.visibleBottomEdge), width: keyboardScreenLargeImageWidth)
        {
            let keyboardScreen = KeyboardScreen(
                number: keyboardScreenNumber(capturedAt: sampledFrame.receivedAt, previousNumber: lastKeyboardScreenNumber),
                capturedAt: sampledFrame.receivedAt
            )
            lastKeyboardScreenNumber = keyboardScreen.number
            do {
                keyboardScreens = try saveKeyboardScreen(
                    keyboardScreen: keyboardScreen,
                    image: image,
                    thumbnail: thumbnail,
                    largeImage: largeImage,
                    cropRange: cropRange,
                    screens: keyboardScreens,
                    keyboardScreensDirectoryURL: keyboardScreensDirectoryURL,
                    captureScreensDirectoryURL: captureScreensDirectoryURL
                )
                keyboardScreenCropRanges[keyboardScreen.number] = cropRange
                keyboardScreenCropRanges = keyboardScreenCropRanges.filter { screenNumber, _ in keyboardScreens.contains { $0.number == screenNumber } }
                for screenNumber in cutOffMessageEdgeTasks.keys where keyboardScreenCropRanges[screenNumber] == nil {
                    cutOffMessageEdgeTasks.removeValue(forKey: screenNumber)?.cancel()
                }
                lastKeptScreen = (grid, keyboardTopEdge)
                cutOffMessageEdgeTasks[keyboardScreen.number] = Task {
                    await self.updateCropRangeFromCutOffMessageEdges(
                        screenNumber: keyboardScreen.number, image: image, keyboardTopEdge: keyboardTopEdge, captureCount: captureCount)
                }
            } catch {
                // 空: 書けなかった画面は残さない (書きかけの画像は saveKeyboardScreen が消している)
            }
        }
        if keyboardTopEdge != nil {
            prefetchScreenTranslationOverlays()
        }
        return false
    }

    /// 残した画面 (番号 screenNumber。image はその元の大きさの画面、keyboardTopEdge は映った Poppo のキーボードの板の上の端) の文字を読み、
    /// 訳す範囲を、上の端・下の端で途切れた発言を外した範囲 (keyboardScreenCropVerticalRange(cutOffMessageEdges:keyboardTopEdge:)) に書き換える。
    /// 読んでいる間に止められた時 (利用者が範囲を動かした・その画面が一覧から外れた・残した画面について覚えていることを捨てた (取り込みが止まった時を含む)) は書き換えない。
    /// 書けなかった時は、始めの範囲 (映っている範囲の全体) のままにする
    private func updateCropRangeFromCutOffMessageEdges(screenNumber: UInt32, image: CGImage, keyboardTopEdge: CGFloat?, captureCount: Int) async {
        let verticalRange = keyboardScreenCropVerticalRange(
            cutOffMessageEdges: await recognizeCutOffMessageEdges(image, keyboardTopEdge), keyboardTopEdge: keyboardTopEdge)
        guard !Task.isCancelled else {
            return
        }
        cutOffMessageEdgeTasks[screenNumber] = nil
        guard isCapturing(captureCount: captureCount), let keyboardScreensDirectoryURL, let cropRange = keyboardScreenCropRanges[screenNumber] else {
            return
        }
        let cropRangeWithoutCutOffMessages = KeyboardScreenCropRange(
            topEdge: Double(verticalRange.lowerBound), bottomEdge: Double(verticalRange.upperBound), visibleBottomEdge: cropRange.visibleBottomEdge)
        if (try? saveReadingHistoryFile(
            value: cropRangeWithoutCutOffMessages,
            fileURL: keyboardScreenCropRangeFileURL(directoryURL: keyboardScreensDirectoryURL, number: screenNumber))) != nil
        {
            keyboardScreenCropRanges[screenNumber] = cropRangeWithoutCutOffMessages
        }
    }

    /// 本体アプリの画面の状態 (scenePhase) が変わった時に呼ぶ。取り込み中に変わった時は、診断の記録 (scenePhaseChanges) に足して保存する。
    /// 取り込み中でない時も、画面の状態は覚える (次に取り込みを始めた時の、記録の最初の状態にする)。
    /// 取り込み中でない時に本体アプリの画面が前面になり、止まる前に残した画面がどれも残す秒数の上限を過ぎていれば、残した画面のファイルを消す
    /// (止まった後は画面を残す処理が動かず、上限を過ぎたファイルを消す機会がほかに無いため)。
    /// 映像を扱うかは、画面の状態で変えない: 本体アプリの画面が見えている間に届いた映像も、最後の映像として持ち、動画に書き、落ち着けばキーボードに並べる画面として残す
    /// (owner が 2026-12-16 に決めた。背面の時だけ映像を扱う判定があると、実機で画面の状態が背面にならない時に映像が 1 枚も残らず、
    /// キーボードの「返信を書く」で読む画面が無くなるため。本体アプリの画面も画面全体の取り込みに映り、キーボードに出る。読むのは、利用者が「返信を書く」を押した画面だけ。
    /// documents/DIRECTION.md「決めたこと」)
    func handle(scenePhase newScenePhase: ScenePhase) {
        if status == .capturing, newScenePhase != scenePhase {
            diagnostics?.scenePhaseChanges.append(ScenePhaseChange(changedAt: now(), scenePhase: scenePhaseName(scenePhase: newScenePhase)))
            saveDiagnostics()
        }
        if status != .capturing, newScenePhase == .active, let keyboardScreensDirectoryURL, let captureScreensDirectoryURL,
            keyboardScreensWithinLifetime(screens: loadKeyboardScreens(directoryURL: keyboardScreensDirectoryURL), now: now()).isEmpty
        {
            // 消せない時は、次に取り込みを始めた時か本体アプリを起動した時に消し直す (残っていても、上限を過ぎた画面はキーボードに出ない)
            try? deleteKeyboardScreens(keyboardScreensDirectoryURL: keyboardScreensDirectoryURL, captureScreensDirectoryURL: captureScreensDirectoryURL)
        }
        scenePhase = newScenePhase
    }

    /// 取り込み中に、画面の絵が入った映像を 1 枚受け取るたびに呼ぶ。receivedAt は映像を受け取った時刻、makeImage はその映像を画像にする処理
    /// (ScreenCaptureSource.onFrameImage と同じ)。映像を最後の映像として持ち、前に動画に書いてから captureVideoFrameInterval 秒経っていれば、画像にして動画に書く。
    /// 画面は読まない (翻訳と返信案は、キーボードで頼まれた時 (handleTranslationRequest(requestNumber:chatSelectionState:screenSelectionState:)) と、利用者がスクリーンショットを撮った時 (handleTakenScreenshot(image:takenAt:captureCount:)) だけ作る)。
    /// 落ち着いた画面は、前に残した画面から大きく変わっていれば、キーボードに並べる画面として残す (scheduleScreenSample())。
    /// 書く時に、前に持っていた映像を書いておらず、その映像から captureVideoFrameInterval 秒以上経っていれば、先にその映像を書く
    /// (画面が変わらない間は映像が届かないため、変わる前の最後の画面を動画に残す)。取り込み中でない時は何もしない
    private func receiveFrame(receivedAt: Date, makeImage: @escaping () throws -> CGImage) {
        guard status == .capturing else {
            return
        }
        let previousFrame = latestFrameAppendedToCaptureVideo ? nil : latestFrame
        latestFrame = (receivedAt, makeImage)
        latestFrameAppendedToCaptureVideo = false
        scheduleScreenSample()
        // ?? true: 取り込みを始めてからまだ 1 枚も画像にしていない時は、最初の映像を動画の 1 枚目として書くため
        guard lastImageMadeAt.map({ receivedAt.timeIntervalSince($0) >= captureVideoFrameInterval }) ?? true else {
            return
        }
        if let previousFrame, receivedAt.timeIntervalSince(previousFrame.receivedAt) >= captureVideoFrameInterval {
            // 書けたかは見ない: この映像の後にすぐ次の映像を書くため、書けなかった時に書き直す機会が無い
            _ = appendFrameToCaptureVideo(receivedAt: previousFrame.receivedAt, makeImage: previousFrame.makeImage)
        }
        latestFrameAppendedToCaptureVideo = appendFrameToCaptureVideo(receivedAt: receivedAt, makeImage: makeImage)
    }

    /// 最後に受け取った映像 (latestFrame) を動画に書いていなければ、画像にして今の取り込みの動画に書く。
    /// 対象を選び直す時に呼ぶ (取り込みが終わる時は finishCaptureRecording() が書く)。前に書いてから captureVideoFrameInterval 秒経たずに届いた映像は書かずに持っておき、
    /// 次の映像が届くまで画面が変わらないと書かれないため、最後の画面を動画に残す。
    /// 前の画面を符号化している途中で書けなかった時は、受け取られるまで待って書く (appendToCaptureVideoWaitingForWriter(image:receivedAt:))。
    /// 呼ぶ側はこの後に latestFrame を捨てるため、次の映像を書く時にも、取り込みが終わる時にも書き直されない
    private func appendLatestFrameToCaptureVideoIfNotAppended() {
        guard let latestFrame, !latestFrameAppendedToCaptureVideo else {
            return
        }
        latestFrameAppendedToCaptureVideo = appendFrameToCaptureVideo(receivedAt: latestFrame.receivedAt, makeImage: latestFrame.makeImage)
        // 画像にできない映像は、動画に書けないため無いものとして扱う
        if !latestFrameAppendedToCaptureVideo, let image = try? latestFrame.makeImage() {
            appendToCaptureVideoWaitingForWriter(image: image, receivedAt: latestFrame.receivedAt)
            latestFrameAppendedToCaptureVideo = true
        }
    }

    /// 映像 (receivedAt に受け取り、makeImage で画像にする) を画像にして、今の取り込みの動画に書き、書いた時刻として覚える。
    /// 映像を画像にできなかった時は、文字の読み取りの失敗として診断の記録に残す (動画にも読み取りにも使えない映像のため)。
    /// 返す値は appendToCaptureVideo(image:receivedAt:) と同じで、画像にできなかった時は true (画像にし直しても書けないため)
    private func appendFrameToCaptureVideo(receivedAt: Date, makeImage: () throws -> CGImage) -> Bool {
        lastImageMadeAt = receivedAt
        do {
            return appendToCaptureVideo(image: try makeImage(), receivedAt: receivedAt)
        } catch {
            diagnostics?.reading.recognition.recordFailure(date: now(), failureDescription: screenReadingFailureDescription(error: error))
            saveDiagnostics()
            return true
        }
    }

    /// 取り込んだ画面 (screens。古い順に、画像にする処理と、その画面が取り込みの動画に映っている時刻) から読み取り結果を作り、latestReadingFileURL に保存する。前の読み取り結果は上書きされる。
    /// readAt は画面を読んだ時刻 (翻訳を頼まれた時刻。画面が変わらない間は次の映像が届かず、映像を受け取った時刻だと、今の画面を読んだのに古い内容として
    /// キーボードに出るため)、captureCount は読み取りを始めた時の取り込みの回、
    /// readingHistoryDeletionCount は読み取りを始めた時に利用者が履歴を全部消していた回数 (読み取りの途中で消された時は、時点を残さない)、
    /// readingSelection は読み取りを始めた時に選ばれていた、翻訳を作る方法と返信案を作るモデル、
    /// chatReadingMethod は読み取りを始めた時に選ばれていた読み取りの方法。
    /// 各段 (文字の読み取り・翻訳・返信案の生成・保存) の成功と失敗を診断の記録に残す。
    /// 画面は 1 枚ずつ古い順に文字を読み、発言を抜き出す。画像に Poppo のキーボードの印が映っている時 (poppoKeyboardTopEdge(image:)) は、
    /// キーボードとそのすぐ上の入力欄の行を除いて読む。次の画面は読み飛ばす: 画像にできない (残した画面のファイルが消えている)、
    /// 印が映っていない画面に Poppo のキーボードが出している読み取り結果が映っている、発言が 1 つも無い。
    /// 文字を読めなかった画面が 1 枚でもあれば、そこで止めて読み取り結果を作らない (読めなかった画面の発言を、黙って抜かさないため)。
    /// 読み飛ばさなかった画面の発言は、重なった発言を 1 つにまとめて (mergedScreenMessages(screenMessages:))、翻訳と返信案を 1 回作る。
    /// チャットの名前・時点に残す画面と、時点の動画の中の位置は、読み飛ばさなかった一番新しい画面のものを使う (利用者が今見ている画面のため)。
    /// 方法が imageInput の時は、その一番新しい画面だけを、キーボードより上を切り出してモデルに渡す (複数の画像を 1 回で渡す入口がモデルの側に無いため)。
    /// 読み飛ばさなかった画面が 1 枚も無い時は翻訳へ進まず、保存してある読み取り結果をそのまま残す。画像をモデルに直接渡す方法でも、この判定は
    /// Vision で読んだ文字で行う (発言の無い画面と、印が映っていないのにキーボードの読み取り結果が映っている画面を、モデルへ渡さないため)。保存する読み取り結果は、方法が imageInput の時はモデルが返したもの。
    /// 読み取りの途中で取り込みが終わっていた時は、保存も記録もしない (止めた後に読み取り結果を残さない)。
    /// screens の readVerticalRange (画面の高さを 1 とした縦の範囲) がある画面は、発言の行の上下の中央がその範囲の中にある発言だけを読む (キーボードが範囲の外を暗く見せている、残した画面)。
    /// 発言は、範囲で絞る前の行から抜き出す (入力欄の書きかけの文を、行の一部だけ見て発言と取り違えないため)。
    /// 方法が imageInput の時は、範囲を使わない (モデルに渡す画像を範囲で切り出さないため)。
    /// 読み取り結果を保存した時に nil を、保存しなかった時にその理由を返す
    private func readScreens(
        screens: [(shownInVideoAt: Date, readVerticalRange: ClosedRange<CGFloat>?, makeImage: @MainActor () -> CGImage?)],
        readAt: Date,
        selectedChatID: UUID?,
        captureCount: Int,
        readingHistoryDeletionCount: Int,
        readingSelection: ChatReadingSelection,
        chatReadingMethod: ChatReadingMethod
    ) async -> KeyboardTranslationFailure? {
        let replyModel = readingSelection.replyModel
        // 画像にできた画面が 1 枚でもあったか。1 枚も無い時 (残した画面のファイルが消えている) は、発言が無いのではなく、読む画面が無い
        var didMakeScreenImage = false
        // 読み飛ばさなかった画面を、古い順に持つ。shownInVideoAt はその画面が取り込みの動画に映っている時刻、recognizedLines は画面の全部の行、
        // lines はキーボードとそのすぐ上の入力欄を除いた行、messages は lines から抜き出した発言のうち訳す範囲の中のもの
        var screensWithMessages:
            [(
                image: CGImage, shownInVideoAt: Date, recognizedLines: [RecognizedTextLine], lines: [RecognizedTextLine], keyboardTopEdge: CGFloat?,
                messages: [ExtractedMessage]
            )] = []
        for screen in screens {
            guard let image = screen.makeImage() else {
                continue
            }
            didMakeScreenImage = true
            let recognizedLines: [RecognizedTextLine]
            do {
                recognizedLines = try await recognizeTextLines(image)
            } catch {
                recordReading(captureCount: captureCount) {
                    $0.recognition.recordFailure(date: now(), failureDescription: screenReadingFailureDescription(error: error))
                }
                return .failed
            }
            guard isCapturing(captureCount: captureCount) else {
                return .failed
            }
            // 画面に Poppo のキーボードが映っている時は、キーボードとそのすぐ上の入力欄を除いた行だけを読む
            // (キーボードに出した訳文と返信案を、発言として読み直さないため)
            let keyboardTopEdge = poppoKeyboardTopEdge(image: image)
            let lines = keyboardTopEdge.map { linesAboveKeyboardTopEdge(lines: recognizedLines, keyboardTopEdge: $0) } ?? recognizedLines
            // 印の無いキーボード (印を足す前の版のキーボード拡張) が映っている時のために、文字の一致での見送りも残す
            let showsSavedLatestReading =
                keyboardTopEdge == nil
                && latestReadingFileURL.flatMap { loadLatestReading(fileURL: $0) }.map { showsLatestReading(lines: lines, latestReading: $0) } == true
            let messages = extractMessageLines(lines: lines)
                .filter { message in
                    guard chatReadingMethod != .imageInput, let readVerticalRange = screen.readVerticalRange,
                        let messageTopEdge = message.lines.map(\.boundingBox.minY).min(), let messageBottomEdge = message.lines.map(\.boundingBox.maxY).max()
                    else {
                        return true
                    }
                    return readVerticalRange.contains((messageTopEdge + messageBottomEdge) / 2)
                }
                .map(\.message)
            recordReading(captureCount: captureCount) {
                $0.recognition.recordSuccess(date: now())
                if keyboardTopEdge != nil {
                    $0.keyboardAreaExcludedCount += 1
                }
                if showsSavedLatestReading {
                    $0.shownLatestReadingCount += 1
                } else if messages.isEmpty {
                    $0.noMessagesCount += 1
                }
            }
            if !showsSavedLatestReading, !messages.isEmpty {
                screensWithMessages.append((image, screen.shownInVideoAt, recognizedLines, lines, keyboardTopEdge, messages))
            }
        }
        guard let newestReadScreen = screensWithMessages.last else {
            return didMakeScreenImage ? .noMessages : .noScreen
        }
        let extractedMessages = mergedScreenMessages(screenMessages: screensWithMessages.map(\.messages))
        // 訳す先の言語と相手との関係と返信の指示は、キーボードで選ばれているチャット (選ばれていない時は読んだ画面のチャット) で選んであるものを、
        // この読み取りで 1 回だけ決める (取り込みの間に別のチャットを開くと、そのチャットの選択で読む)
        let chatTitle = chatTitleReadFromScreen(lines: newestReadScreen.lines)
        // 履歴を残せない時は、チャットの選択が無いものとして決める
        let chats = readingHistoryDirectoryURL.map { loadChats(directoryURL: $0) } ?? []
        let targetLanguage = readingTargetLanguage(
            selectedChatID: selectedChatID,
            chatTitleReadFromScreen: chatTitle,
            chats: chats,
            appTargetLanguage: selectedTargetLanguage()
        )
        let chatPartnerRelationship = readingChatPartnerRelationship(
            selectedChatID: selectedChatID,
            chatTitleReadFromScreen: chatTitle,
            chats: chats,
            appChatPartnerRelationship: selectedChatPartnerRelationship()
        )
        let replyGuidance = readingReplyGuidance(selectedChatID: selectedChatID, chatTitleReadFromScreen: chatTitle, chats: chats)
        recordReading(captureCount: captureCount) {
            $0.chatReadingMethod = chatReadingMethod
            // 画像をモデルに渡す方法では翻訳を作る方法を使わないため、前に文字を読む方法で試した方法を、成功と失敗のどちらでも残さない
            if chatReadingMethod == .imageInput {
                $0.translationMethod = nil
            }
        }

        let reading: (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion])
        switch chatReadingMethod {
        case .textRecognition:
            switch await readScreenByTextRecognition(
                extractedMessages: extractedMessages,
                captureCount: captureCount,
                replyModel: replyModel,
                translationMethod: readingSelection.translationMethod,
                targetLanguage: targetLanguage,
                chatPartnerRelationship: chatPartnerRelationship,
                replyGuidance: replyGuidance
            ) {
            case .success(let textRecognitionReading):
                reading = textRecognitionReading
            case .failure(let failure):
                return failure
            }
        case .imageInput:
            switch await readScreenByImageInput(
                // キーボードが映っている時は、キーボードとそのすぐ上の入力欄より上だけを切り出してモデルに渡す (切り出せなかった時は元の画像を渡す)
                image: newestReadScreen.keyboardTopEdge.flatMap {
                    newestReadScreen.image.cropping(
                        to: CGRect(
                            x: 0,
                            y: 0,
                            width: newestReadScreen.image.width,
                            height: Int(
                                imageBottomEdgeAboveKeyboard(lines: newestReadScreen.recognizedLines, keyboardTopEdge: $0)
                                    * CGFloat(newestReadScreen.image.height)
                            )
                        )
                    )
                } ?? newestReadScreen.image,
                captureCount: captureCount,
                replyModel: replyModel,
                targetLanguage: targetLanguage,
                chatPartnerRelationship: chatPartnerRelationship,
                replyGuidance: replyGuidance
            ) {
            case .success(let imageInputReading):
                reading = imageInputReading
            case .failure(let failure):
                return failure
            }
        }
        guard isCapturing(captureCount: captureCount) else {
            return .failed
        }
        // 読み取りの途中で利用者が履歴を全部消した時は、消す前の画面を時点として残し直さない
        if readingHistoryDeletionCount == self.readingHistoryDeletionCount {
            recordCaptureReadingMoment(
                captureReading: CaptureReading(
                    readingMoment: ReadingMoment(
                        id: UUID(),
                        readAt: readAt,
                        chatTitleReadFromScreen: chatTitle,
                        speakerNames: screensWithMessages.flatMap { speakerNames(lines: $0.lines) }
                            .reduce(into: [String]()) { names, name in
                                if !names.contains(name) {
                                    names.append(name)
                                }
                            },
                        targetLanguageIdentifier: targetLanguage.maximalIdentifier,
                        messages: reading.messages,
                        replySuggestions: reading.replySuggestions,
                        screenImage: .appContainerFile,
                        recordingPosition: nil,
                        // 選ばれているチャットが履歴にある時は、そのチャットに入れる。無い時 (選ばれていない・選んだ後に消えた) は nil で、
                        // 保存する時に、画面から読んだ名前のチャットに入れる (upsertReadingMoment)。
                        // 履歴を読み直す: 翻訳と返信案を作っている間に、利用者が本体アプリでそのチャットを消すことがあり、
                        // 消えたチャットの識別子を持つ時点は、一覧のどこにも出ないため
                        chatID: readingHistoryDirectoryURL.flatMap { loadChats(directoryURL: $0).first { $0.id == selectedChatID }?.id },
                        memo: nil
                    ),
                    image: newestReadScreen.image,
                    imageShownInVideoAt: newestReadScreen.shownInVideoAt
                )
            )
        }
        guard let latestReadingFileURL else {
            recordReading(captureCount: captureCount) {
                $0.saving.recordFailure(date: now(), failureDescription: "App Group の共有コンテナを使えない")
            }
            return .failed
        }
        do {
            try save(
                latestReading: LatestReading(capturedAt: readAt, messages: reading.messages, replySuggestions: reading.replySuggestions),
                fileURL: latestReadingFileURL
            )
            recordReading(captureCount: captureCount) { $0.saving.recordSuccess(date: now()) }
            return nil
        } catch {
            recordReading(captureCount: captureCount) {
                $0.saving.recordFailure(date: now(), failureDescription: screenReadingFailureDescription(error: error))
            }
        }
        return .failed
    }

    /// 画面から抜き出した発言 (extractedMessages。会話の順) から、translationMethod の方法 (Translation か、返信案を作るモデルで 1 回) と
    /// 返信案を作るモデル (replyModel) で、発言ごとの targetLanguage への翻訳と、chatPartnerRelationship (nil は未選択) に合う口調で、replyGuidance (利用者がチャットに書いた返信の指示。nil は書いていない) に従う返信案を
    /// 作って返す (読み取りの方法が textRecognition の時)。captureCount は読み取りを始めた時の取り込みの回。
    /// 翻訳と返信案の生成の段の成功と失敗と、翻訳を試した方法を診断の記録に残す。翻訳できなかった時は、その理由を返す
    private func readScreenByTextRecognition(
        extractedMessages: [ExtractedMessage],
        captureCount: Int,
        replyModel: ReplyModel,
        translationMethod: TranslationMethod,
        targetLanguage: Locale.Language,
        chatPartnerRelationship: ChatPartnerRelationship?,
        replyGuidance: String?
    ) async -> Result<(messages: [TranslatedMessage], replySuggestions: [ReplySuggestion]), KeyboardTranslationFailure> {
        recordReading(captureCount: captureCount) { $0.translationMethod = translationMethod }
        let readingSelection = ChatReadingSelection(translationMethod: translationMethod, replyModel: replyModel)
        // readChat は返信案を作れなかった理由を返さない (翻訳だけを返す) ため、渡す処理の中で理由を覚える
        var didTranslateMessages = false
        var replyGenerationFailureDescription: String?
        let isReplyGenerationAvailable = self.canGenerateReplies(replyModel)
        let reading: (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion])
        do {
            switch translationMethod {
            case .translationFramework:
                reading = try await readChat(
                    extractedMessages: extractedMessages,
                    translateTexts: { texts in
                        guard didTranslateMessages else {
                            didTranslateMessages = true
                            // 発言の翻訳だけに控えを使う (2 回目の、返信の文の意味を作る翻訳は控えない)。
                            // 訳した時と選択が違う控えは、訳文が変わりうるため、翻訳を試す前に捨てる
                            // (この画面の翻訳が失敗しても、選択を戻した後に古い控えを使い回さないため)
                            if self.rememberedTranslations.map({ $0.readingSelection != readingSelection || $0.targetLanguage != targetLanguage }) == true {
                                self.rememberedTranslations = nil
                            }
                            var rememberedTranslations =
                                self.rememberedTranslations ?? RememberedTranslations(readingSelection: readingSelection, targetLanguage: targetLanguage)
                            // rememberedTranslations を inout で渡している間は、translate の中から読めないため、先に求める
                            let hasPreviouslyShownText = texts.contains { rememberedTranslations.originalTextsByRecency.contains($0) }
                            let translatedTexts = try await translateReusingRememberedTranslations(
                                texts: texts,
                                rememberedTranslations: &rememberedTranslations,
                                limit: rememberedTranslationLimit,
                                translate: { untranslatedTexts in
                                    do {
                                        return try await translateNewTexts(
                                            untranslatedTexts: untranslatedTexts,
                                            screenTexts: texts,
                                            hasPreviouslyShownText: hasPreviouslyShownText,
                                            targetLanguage: targetLanguage,
                                            translate: {
                                                try await self.translateResolvingMissingLanguages(captureCount: captureCount, texts: $0, targetLanguage: targetLanguage)
                                            },
                                            translateScreenTexts: {
                                                try await self.translateResolvingMissingLanguages(captureCount: captureCount, texts: $0, targetLanguage: targetLanguage)
                                            }
                                        )
                                    } catch {
                                        // 新しい発言だけの翻訳が失敗しても、画面の全部で訳し直せれば読み取りは続くため、
                                        // 言語のダウンロードを促すのは、訳し直しを含めて失敗した時だけにする
                                        self.updateMissingTranslationLanguages(
                                            captureCount: captureCount,
                                            texts: untranslatedTexts,
                                            targetLanguage: targetLanguage,
                                            translationError: error
                                        )
                                        throw error
                                    }
                                }
                            )
                            // 訳している間に取り込みが終わった (始め直した・対象を選び直した) 時は、次の取り込みに前の取り込みの訳文を残さない
                            if self.isCapturing(captureCount: captureCount) {
                                self.rememberedTranslations = rememberedTranslations
                            }
                            // 翻訳の成功は、返信案の生成を待たずにここで記録する。返信案の生成が返ってこない時に、
                            // 診断の記録が「翻訳は成功、返信案の生成は結果なし」になり、止まった段を見分けられるようにするため。
                            // 全部の訳文を控えから使い回した (翻訳を呼ばなかった) 時も、発言の訳文はそろっているため成功にする
                            self.recordReading(captureCount: captureCount) { $0.translation.recordSuccess(date: self.now()) }
                            return translatedTexts
                        }
                        // readChat の 2 回目の翻訳は、返信の文の意味を作る翻訳で、返信案の生成の段に入る
                        do {
                            return try await self.translateUpdatingMissingLanguages(captureCount: captureCount, texts: texts, targetLanguage: targetLanguage)
                        } catch {
                            replyGenerationFailureDescription = screenReadingFailureDescription(error: error)
                            throw error
                        }
                    },
                    replyModel: replyModel,
                    canGenerateReplies: { _ in isReplyGenerationAvailable },
                    generateReplyTexts: { messages, replyModel in
                        do {
                            return try await self.generateReplyTexts(messages, replyModel, chatPartnerRelationship, replyGuidance)
                        } catch {
                            replyGenerationFailureDescription = screenReadingFailureDescription(error: error)
                            throw error
                        }
                    }
                )
            case .replyModel:
                // 訳文と返信案を 1 回の呼び出しで作るため、呼び出しの失敗と訳文の数が合わない時は翻訳の段の失敗に数え、
                // 成功した時に翻訳の段の成功を記録する (返信案の段は、下で返信案があるかで記録する)
                reading = try await readChatWithReplyModel(
                    extractedMessages: extractedMessages,
                    replyModel: replyModel,
                    canGenerateReplies: { _ in isReplyGenerationAvailable },
                    generateTranslationsAndReplies: { try await self.generateTranslationsAndReplies($0, $1, targetLanguage, chatPartnerRelationship, replyGuidance) }
                )
                recordReading(captureCount: captureCount) { $0.translation.recordSuccess(date: now()) }
            }
        } catch ChatReadingError.untranslatableLanguage {
            recordReading(captureCount: captureCount) { $0.untranslatableCount += 1 }
            return .failure(.untranslatableLanguage)
        } catch ChatReadingError.translationModelUnavailable {
            recordReading(captureCount: captureCount) {
                $0.translation.recordFailure(
                    date: now(),
                    failureDescription: screenReadingFailureDescription(error: ChatReadingError.translationModelUnavailable)
                )
            }
            return .failure(.failed)
        } catch {
            recordReading(captureCount: captureCount) {
                $0.translation.recordFailure(date: now(), failureDescription: screenReadingFailureDescription(error: error))
            }
            if case .languageNotInstalled = error as? ChatReadingError {
                return .failure(.languageNotInstalled)
            }
            return .failure(.failed)
        }
        recordReading(captureCount: captureCount) {
            $0.replyGenerationModel = replyModel
            if reading.replySuggestions.isEmpty {
                $0.replyGeneration.recordFailure(
                    date: now(),
                    failureDescription: replyGenerationFailureDescription
                        ?? (isReplyGenerationAvailable ? noReplySuggestionsFailureDescription : "返信案を作るモデル (\(replyModel.rawValue)) が使えない")
                )
            } else {
                $0.replyGeneration.recordSuccess(date: now())
            }
        }
        return .success(reading)
    }

    /// 画面の画像 (image) を返信案を作るモデル (replyModel) に直接渡して、発言ごとの原文と targetLanguage への訳文と、
    /// chatPartnerRelationship (nil は未選択) に合う口調で、replyGuidance (利用者がチャットに書いた返信の指示。nil は書いていない) に従う返信案を作って返す (読み取りの方法が imageInput の時)。captureCount は読み取りを始めた時の取り込みの回。
    /// モデルが発言と訳文を返した時は翻訳の段の成功を、返信案があれば返信案の生成の段の成功を (無ければ失敗を) 記録する。
    /// 返信案の生成の失敗の説明は、返信の文を訳せなかった時はその理由、モデルが返信の文を返さなかった時は「返信案が 1 つも作られなかった」。
    /// モデルが発言を 1 つも返さなかった時は、Vision で読む時と同じく発言の無い画面として数え、失敗にしない。
    /// モデルが画像を受け付けない・使えない時と、モデルの値から発言を取り出せなかった時は、翻訳の段の失敗を記録する。
    /// 読み取り結果を作れなかった時は、その理由を返す。
    /// 失敗した画面も、次に頼まれた時は、その時の画像をモデルに渡し直す
    private func readScreenByImageInput(
        image: CGImage,
        captureCount: Int,
        replyModel: ReplyModel,
        targetLanguage: Locale.Language,
        chatPartnerRelationship: ChatPartnerRelationship?,
        replyGuidance: String?
    ) async -> Result<(messages: [TranslatedMessage], replySuggestions: [ReplySuggestion]), KeyboardTranslationFailure> {
        let reading: (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion], replyTranslationError: (any Error)?)
        do {
            reading = try await readChatFromImage(image, replyModel, targetLanguage, chatPartnerRelationship, replyGuidance)
        } catch ChatReadingError.noMessages {
            recordReading(captureCount: captureCount) { $0.noMessagesCount += 1 }
            return .failure(.noMessages)
        } catch ChatReadingError.modelCannotReadImage {
            recordReading(captureCount: captureCount) {
                $0.translation.recordFailure(
                    date: now(),
                    failureDescription: screenReadingFailureDescription(error: ChatReadingError.modelCannotReadImage)
                )
            }
            return .failure(.failed)
        } catch {
            recordReading(captureCount: captureCount) {
                $0.translation.recordFailure(date: now(), failureDescription: screenReadingFailureDescription(error: error))
            }
            return .failure(.failed)
        }
        recordReading(captureCount: captureCount) {
            $0.translation.recordSuccess(date: now())
            $0.replyGenerationModel = replyModel
            if reading.replySuggestions.isEmpty {
                $0.replyGeneration.recordFailure(
                    date: now(),
                    failureDescription: reading.replyTranslationError.map { screenReadingFailureDescription(error: $0) }
                        ?? noReplySuggestionsFailureDescription
                )
            } else {
                $0.replyGeneration.recordSuccess(date: now())
            }
        }
        updateMissingTranslationLanguages(
            captureCount: captureCount,
            texts: reading.replySuggestions.map(\.text),
            targetLanguage: targetLanguage,
            translationError: reading.replyTranslationError
        )
        return .success((reading.messages, reading.replySuggestions))
    }

    /// 番号 screenNumber の画面の訳文を重ねた画像のために、texts を targetLanguage へ translateTexts で訳して返す。translateTexts が投げたエラーはそのまま投げる。
    /// 訳し終えた (か失敗した) 時に、その画面の処理が利用者に頼まれたものなら、訳せたか・どのエラーで失敗したかで missingTranslationLanguages を変える
    /// (updateMissingTranslationLanguages)。先に作っておく処理のまま (prefetchingScreenTranslationOverlayNumbers にある) なら変えない:
    /// 利用者が頼んでいない翻訳で、本体アプリのダウンロードの案内を出したり、チャットごとの言語の頼みが失敗して出ている案内を消したりしないため。
    /// 訳し終えた時に見るのは、訳している間に利用者に頼まれると、先に作っておく処理が頼まれた処理に変わるため。captureCount は、作り始めた時の取り込みの回
    private func translateForScreenTranslationOverlay(
        screenNumber: UInt32, captureCount: Int, texts: [String], targetLanguage: Locale.Language
    ) async throws -> [String] {
        do {
            let translatedTexts = try await translateTexts(texts, targetLanguage)
            if !prefetchingScreenTranslationOverlayNumbers.contains(screenNumber) {
                updateMissingTranslationLanguages(captureCount: captureCount, texts: texts, targetLanguage: targetLanguage, translationError: nil)
            }
            return translatedTexts
        } catch {
            if !prefetchingScreenTranslationOverlayNumbers.contains(screenNumber) {
                updateMissingTranslationLanguages(captureCount: captureCount, texts: texts, targetLanguage: targetLanguage, translationError: error)
            }
            throw error
        }
    }

    /// texts を targetLanguage へ translateTexts で訳して返す。translateTexts が投げたエラーはそのまま投げる。
    /// 訳せたか・どのエラーで失敗したかで missingTranslationLanguages を変える (updateMissingTranslationLanguages)。captureCount は、訳す頼みを受けた時の取り込みの回
    private func translateUpdatingMissingLanguages(captureCount: Int, texts: [String], targetLanguage: Locale.Language) async throws -> [String] {
        do {
            return try await translateResolvingMissingLanguages(captureCount: captureCount, texts: texts, targetLanguage: targetLanguage)
        } catch {
            updateMissingTranslationLanguages(captureCount: captureCount, texts: texts, targetLanguage: targetLanguage, translationError: error)
            throw error
        }
    }

    /// texts を targetLanguage へ translateTexts で訳して返す。translateTexts が投げたエラーはそのまま投げ、missingTranslationLanguages を変えない。
    /// 訳せた時は、同じ原文の言語の missingTranslationLanguages を nil に戻す (updateMissingTranslationLanguages)。captureCount は、訳す頼みを受けた時の取り込みの回
    private func translateResolvingMissingLanguages(captureCount: Int, texts: [String], targetLanguage: Locale.Language) async throws -> [String] {
        let translatedTexts = try await translateTexts(texts, targetLanguage)
        updateMissingTranslationLanguages(captureCount: captureCount, texts: texts, targetLanguage: targetLanguage, translationError: nil)
        return translatedTexts
    }

    /// texts を targetLanguage へ訳した結果で missingTranslationLanguages を変える。translationError は訳せなかった理由 (nil は訳せた)。
    /// 訳す言語が端末に入っていない失敗の時は、その言語の組を入れる。ほかの失敗の時は変えない。
    /// 訳せた時は、missingTranslationLanguages の原文の言語が texts の原文の言語と同じなら nil に戻す
    /// (訳す先を選び直して訳せた時も、前の訳す先のダウンロードを促し続けないため。違う言語の発言を訳せた時は、まだ入っていないため残す)。
    /// captureCount は、訳す頼みを受けた時の取り込みの回。訳している間に次の取り込みが始まった時 (取り込む対象を選び直した時を含む) は、前の取り込みの結果で変えない
    private func updateMissingTranslationLanguages(
        captureCount: Int,
        texts: [String],
        targetLanguage: Locale.Language,
        translationError: (any Error)?
    ) {
        guard self.captureCount == captureCount else {
            return
        }
        if let translationError {
            if case ChatReadingError.languageNotInstalled(let source, let target) = translationError {
                missingTranslationLanguages = (source, target)
            }
            return
        }
        if let missingTranslationLanguages,
            detectSourceLanguage(texts: texts.filter { !isWritten(text: $0, language: targetLanguage) }, targetLanguage: targetLanguage)
                == missingTranslationLanguages.source
        {
            self.missingTranslationLanguages = nil
        }
    }

    /// 残している画面の、訳文を重ねた画像と作れなかった理由を消し、作っている途中の画像も、作り終えた時に使わずに作り直させる (回の番号を進める)。
    /// 訳す先の言語を選び直した時と、言語のダウンロードが終わった時に呼ぶ: それまでに作った (作っている) 画像は、前の言語か、言語が入る前の翻訳のもの。
    /// 作れなかった理由も消すのは、訳せなかった画面 (訳す言語が端末に無い・訳す文が無い) を、先に作っておく処理が作り直せるようにするため。
    /// 消せないファイルは、前の画像のまま残る (次に呼ばれた時にもう一度消す)
    private func invalidateScreenTranslationOverlays(keyboardScreensDirectoryURL: URL) {
        for keyboardScreen in keyboardScreens {
            try? FileManager.default.removeItem(
                at: keyboardScreenTranslatedImageFileURL(directoryURL: keyboardScreensDirectoryURL, number: keyboardScreen.number))
            try? FileManager.default.removeItem(
                at: keyboardScreenTranslationFailureFileURL(directoryURL: keyboardScreensDirectoryURL, number: keyboardScreen.number))
        }
        screenTranslationOverlayGeneration += 1
    }

    /// source から target への翻訳に使う言語のダウンロードが終わった時に呼ぶ。missingTranslationLanguages が同じ言語の組なら nil に戻し、
    /// 違う組の時 (ダウンロードの間に、別の言語の翻訳が失敗した) は変えない。
    /// どちらの時も、残している画面の、訳文を重ねた画像と作れなかった理由を消す (次に頼まれた時に、入った言語も含めて作り直すため)
    func finishLanguageDownload(source: Locale.Language, target: Locale.Language) {
        if let missingTranslationLanguages, missingTranslationLanguages == (source, target) {
            self.missingTranslationLanguages = nil
        }
        // 言語が入る前に作れなかった理由 (訳す言語が端末に無い) と、作っている途中の画像は、言語が入った後の結果ではない。入った言語で訳せなかった文を、
        // 訳文が原文と同じ文として重ねなかった画像も残っていることがある
        if let keyboardScreensDirectoryURL {
            invalidateScreenTranslationOverlays(keyboardScreensDirectoryURL: keyboardScreensDirectoryURL)
        }
    }

    /// captureCount 回目の取り込みが、今も続いているか
    private func isCapturing(captureCount: Int) -> Bool {
        status == .capturing && self.captureCount == captureCount
    }

    /// captureCount 回目の取り込みが今も続いている時だけ、診断の記録の読み取りの記録を update で書き換えて保存する。
    /// 取り込みが終わっていた時は何もしない (終わった取り込みや、次の取り込みの記録に、前の読み取りの結果を混ぜない)
    private func recordReading(captureCount: Int, update: (inout ScreenReadingDiagnostics) -> Void) {
        guard isCapturing(captureCount: captureCount), var updatedDiagnostics = diagnostics else {
            return
        }
        update(&updatedDiagnostics.reading)
        diagnostics = updatedDiagnostics
        saveDiagnostics()
    }

    /// 取り込み中の状態を終わらせる。状態を status に移し、診断の記録に止まった時刻と理由を残し、読み取り結果を削除し、
    /// 読んだ画面について覚えていること (最後に受け取った映像・訳文の控えなど) を捨てる。
    /// 止まった後は画面を読んでいないため、取り込み中に読んだ内容 (翻訳と返信案) をキーボードに出し続けない。
    /// キーボードに並べるために残した画面のファイルは消さない (キーボードが、残す秒数の上限まで出す)
    private func finishCapturing(status: ScreenCaptureStatus, stopReason: ScreenCaptureStopReason) {
        self.status = status
        stopFailureDescription = nil
        diagnostics?.stoppedAt = now()
        diagnostics?.stopReason = stopReason
        saveDiagnostics()
        deleteLatestReadingWhileNotCapturing()
        forgetTranslationRequests()
        finishCaptureRecording()
        forgetReadScreens(deletesKeyboardScreenFiles: false)
    }

    /// 取り込みを始めた時に、この取り込みの動画の記録を残し、動画を書き始める準備をする。残す期間を過ぎた記録とファイルも消す。
    /// readingHistoryDirectoryURL が nil の時は何もしない。記録を残せない時は動画を書かない (読み取った時点は残す。動画の中の位置は持たない)
    private func startCaptureRecording() {
        lastCaptureReadingMoment = nil
        heldCaptureReading = nil
        guard let readingHistoryDirectoryURL else {
            return
        }
        // 消せない時も取り込みは続ける。残す期間を過ぎた記録は、次に一覧を開いた時か次の取り込みで消し直す
        try? removeExpiredReadingHistory(now: now(), directoryURL: readingHistoryDirectoryURL)
        let newCaptureRecording = CaptureRecording(id: UUID(), startedAt: now())
        guard (try? addCaptureRecording(captureRecording: newCaptureRecording, now: now(), directoryURL: readingHistoryDirectoryURL)) != nil else {
            return
        }
        captureRecording = newCaptureRecording
        captureVideoRecorder = CaptureVideoRecorder(
            fileURL: captureRecordingFileURL(captureRecordingID: newCaptureRecording.id, directoryURL: readingHistoryDirectoryURL),
            maxFileSize: captureVideoMaxFileSize
        )
    }

    /// 取り込み中に画像にした画面 (image。receivedAt に受け取った映像) を、今の取り込みの動画に書く。
    /// 書き直さなくてよい時 (書けた・動画を残さない・動画を書けなくなった) は true、後で書き直せば書ける時 (前の画面を符号化している途中) は false を返す
    private func appendToCaptureVideo(image: CGImage, receivedAt: Date) -> Bool {
        guard let captureRecording, let captureVideoRecorder else {
            return true
        }
        return captureVideoRecorder.append(image: image, secondsFromStart: receivedAt.timeIntervalSince(captureRecording.startedAt))
            || captureVideoRecorder.stopReason != nil
    }

    /// 画像にした画面 (image。receivedAt に受け取った映像) を、今の取り込みの動画に、受け取られるまで (前の画面の符号化が終わるまで) 待って書く。
    /// 書く処理は captureVideoFinishTask につなぎ、先に頼んだ書き込みの後に書く (この後に頼む動画を閉じる処理は、この書き込みの後になる)。
    /// 待っている間に後の画面が先に書かれた時と、待つ時間を過ぎた時は書かない。書けなかった時に、同じ取り込みの最後の映像がまだその画面なら、
    /// 最後の映像を動画に書いていないものに戻す (latestFrameAppendedToCaptureVideo。翻訳を頼まれた時・次の映像が届いた時・取り込みが終わる時に書き直すため)。
    /// 動画を残さない時は何もしない
    private func appendToCaptureVideoWaitingForWriter(image: CGImage, receivedAt: Date) {
        guard let captureRecording, let captureVideoRecorder else {
            return
        }
        let previousTask = captureVideoFinishTask
        captureVideoFinishTask = Task {
            await previousTask?.value
            if await !captureVideoRecorder.appendWaitingForWriter(
                image: image,
                secondsFromStart: receivedAt.timeIntervalSince(captureRecording.startedAt),
                // 1 秒: 前の画面 1 枚の符号化が終わるのを待つ時間として置いた見積もり (実機では測っていない)。
                // 取り込みを止めた後の本体アプリは背面にいることがあり、長く待つと動画を閉じる前に止められるため、長くしない
                timeout: .seconds(1)
            ), self.captureVideoRecorder === captureVideoRecorder, latestFrame?.receivedAt == receivedAt {
                latestFrameAppendedToCaptureVideo = false
            }
        }
    }

    /// 取り込み中に読んだ画面 (captureReading) を、今の取り込みで前に残した時点と比べ (captureReadingMomentAction)、
    /// 新しい時点として足すか、前の時点を置き換えるか、持っておくかを決めて、読み取った時点を残す。
    /// 別のチャットに移った時と、持っておいた画面にしか映らなかった発言がある時 (heldMessagesWouldBeLost) は、
    /// 持っておいた画面を先に時点として残してから、その時点と比べ直す (別のチャットに同じ発言があっても、持っておいた画面を前のチャットの時点として残すため)。
    /// 別のチャットに移ったかは、キーボードで選ばれているチャット (captureReading.readingMoment.chatID。選ばれていない時は nil) が
    /// 前に残した時と違う時は移ったものとし、同じチャットが選ばれている間は、画面から読んだ名前が変わっても移っていないものとする
    /// (選ばれているチャットを、画面から読んだ名前より優先するため)。どちらの時も選ばれていない時だけ、画面から読んだ名前で比べる (readsOtherChat)。
    /// readingHistoryDirectoryURL が nil の時と、発言が無い時は何もしない
    private func recordCaptureReadingMoment(captureReading: CaptureReading) {
        guard readingHistoryDirectoryURL != nil, !captureReading.readingMoment.messages.isEmpty else {
            return
        }
        let selectedChatChanged = lastCaptureReadingMoment != nil && captureReading.readingMoment.chatID != lastCaptureReadingSelectedChatID
        let comparedChatTitle = captureReading.readingMoment.chatID == nil ? captureReading.readingMoment.chatTitleReadFromScreen : nil
        if let heldCaptureReading, let lastCaptureReadingMoment,
            selectedChatChanged
                || readsOtherChat(previousReadingMoment: lastCaptureReadingMoment, chatTitleReadFromScreen: comparedChatTitle)
                || heldMessagesWouldBeLost(
                    heldMessages: heldCaptureReading.readingMoment.messages,
                    previousMessages: lastCaptureReadingMoment.messages,
                    newMessages: captureReading.readingMoment.messages
                )
        {
            self.heldCaptureReading = nil
            saveCaptureReadingMoment(captureReading: heldCaptureReading, replacing: nil)
            recordCaptureReadingMoment(captureReading: captureReading)
            return
        }
        switch selectedChatChanged
            ? .add
            : captureReadingMomentAction(
                previousReadingMoment: lastCaptureReadingMoment,
                chatTitleReadFromScreen: comparedChatTitle,
                messages: captureReading.readingMoment.messages
            )
        {
        case .add:
            heldCaptureReading = nil
            saveCaptureReadingMoment(captureReading: captureReading, replacing: nil)
        case .replace:
            heldCaptureReading = nil
            saveCaptureReadingMoment(captureReading: captureReading, replacing: lastCaptureReadingMoment)
        case .hold:
            heldCaptureReading = captureReading
        }
    }

    /// captureReading を読み取った時点として保存し、lastCaptureReadingMoment にする。replacing があればその時点を同じ id のまま置き換え
    /// (保存してある時点を読み直して、利用者が付けたメモとチャットを残す。新しい画面でチャットの名前を読めなかった時は、置き換える時点の名前を残す)、
    /// nil なら新しい時点を足す (入れるチャットが消えていた時は、チャットを決めずに足す: readingMomentInExistingChat)。画面の画像は本体アプリの中のファイルに置き、今の取り込みの id と、動画にその画面がある時はその中の位置を持たせる (captureVideoRecordingPosition(captureRecording:recorder:shownAt:))。
    /// 保存できた時は readingHistoryRevision を 1 増やし、その画面を読んだ時にキーボードで選ばれていたチャットを覚え (lastCaptureReadingSelectedChatID)、
    /// キーボードの上の段に並べるチャットの一覧を書き直す (画面から読んだ名前のチャットが足された時に、キーボードに並ぶようにするため)。
    /// 保存できない時は、時点を残さず、lastCaptureReadingMoment も変えずに取り込みを続ける
    /// (キーボードへの受け渡しには関わらないため。次の画面は、保存してある前の時点と比べる)
    private func saveCaptureReadingMoment(captureReading: CaptureReading, replacing replacedReadingMoment: ReadingMoment?) {
        guard let readingHistoryDirectoryURL else {
            return
        }
        do {
            lastCaptureReadingMoment = try upsertReadingMoment(
                readingMoment: readingMomentReplacingReading(
                    readingMoment: replacedReadingMoment.flatMap { replacedReadingMoment in
                        loadReadingMoments(directoryURL: readingHistoryDirectoryURL, now: now()).first { $0.id == replacedReadingMoment.id }
                        // 新しく足す時点は、入れるチャットがまだあるかを確かめる: 持っておいた画面は、読んでから残すまでの間に、
                        // 利用者が本体アプリでそのチャットを消すことがあるため
                    }
                        ?? readingMomentInExistingChat(
                            readingMoment: captureReading.readingMoment,
                            chats: loadChats(directoryURL: readingHistoryDirectoryURL)
                        ),
                    readAt: captureReading.readingMoment.readAt,
                    // 置き換える時点の名前を残す: 同じチャットでも映像によって名前の行を読めないことがあり、読めなかった画面で置き換えた後も、
                    // 次に別のチャットの名前を読んだ時に別のチャットへ移ったと分かるようにするため (captureReadingMomentAction は両方の名前がある時だけ比べる)
                    chatTitleReadFromScreen: captureReading.readingMoment.chatTitleReadFromScreen ?? replacedReadingMoment?.chatTitleReadFromScreen,
                    speakerNames: captureReading.readingMoment.speakerNames,
                    targetLanguageIdentifier: captureReading.readingMoment.targetLanguageIdentifier,
                    messages: captureReading.readingMoment.messages,
                    replySuggestions: captureReading.readingMoment.replySuggestions,
                    screenImage: captureReading.readingMoment.screenImage,
                    recordingPosition: captureRecording.map {
                        captureVideoRecordingPosition(captureRecording: $0, recorder: captureVideoRecorder, shownAt: captureReading.imageShownInVideoAt)
                    }
                ),
                screenImageFileImage: captureReading.image,
                now: now(),
                directoryURL: readingHistoryDirectoryURL
            )
            // 置き換える時も、選ばれているチャットは前に残した時と同じ (違う時は足す。recordCaptureReadingMoment)
            lastCaptureReadingSelectedChatID = captureReading.readingMoment.chatID
            readingHistoryRevision += 1
            // 書けない時は前の一覧のままにする: 時点は保存できていて、一覧は次に時点を保存した時か本体アプリを開いた時に書き直すため
            try? saveKeyboardChats(readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
        } catch {
            // 保存できない時は lastCaptureReadingMoment を変えない: 保存してある前の時点と次の画面を比べ、前の時点を置き換えられるようにするため
        }
    }

    /// 取り込みが終わった時に、持っておいた画面 (heldCaptureReading) を新しい時点として残し、動画を閉じる (captureVideoFinishTask)。
    /// 最後に受け取った映像 (latestFrame) を動画に書いていなければ、閉じる前に書く (前に書いてから captureVideoFrameInterval 秒経たずに届いた映像と、
    /// 前の画面を符号化している途中で書けなかった映像。どちらも次の映像が届かないと書かれず、最後の画面が動画に残らないため)。
    /// 終わった取り込みについて覚えていることを捨てる
    private func finishCaptureRecording() {
        if let heldCaptureReading {
            saveCaptureReadingMoment(captureReading: heldCaptureReading, replacing: nil)
        }
        heldCaptureReading = nil
        lastCaptureReadingMoment = nil
        if let captureRecording, let captureVideoRecorder {
            // 画像にできない映像は、動画に書けないため無いものとして閉じる
            if !latestFrameAppendedToCaptureVideo, let latestFrame, let image = try? latestFrame.makeImage() {
                appendToCaptureVideoWaitingForWriter(image: image, receivedAt: latestFrame.receivedAt)
            }
            let secondsFromStart = now().timeIntervalSince(captureRecording.startedAt)
            let previousFinishTask = captureVideoFinishTask
            captureVideoFinishTask = Task {
                await previousFinishTask?.value
                await captureVideoRecorder.finish(secondsFromStart: secondsFromStart)
            }
        }
        captureRecording = nil
        captureVideoRecorder = nil
    }

    /// 取り込んでいない時に呼び、latestReadingFileURL の読み取り結果を削除する。削除できなかった時は failedToDeleteLatestReading を true にする。
    /// latestReadingFileURL が nil の時と、読み取り結果が無い時は何もしない
    private func deleteLatestReadingWhileNotCapturing() {
        guard let latestReadingFileURL else {
            return
        }
        do {
            try deleteLatestReading(fileURL: latestReadingFileURL)
        } catch {
            failedToDeleteLatestReading = true
        }
    }

    /// 受け取った頼みと扱い終えた頼みを忘れて、今の取り込みの状態をキーボードと共有する状態のファイルに置く。
    /// 作った時・取り込みを始めた時・終わった時に呼ぶ (前の取り込みの頼みを、次の取り込みの頼みとして出さないため)
    private func forgetTranslationRequests() {
        receivedTranslationRequestNumber = nil
        handledTranslationRequest = nil
        saveKeyboardCaptureStatus()
    }

    /// 頼み (requestNumber。captureCount 回目の取り込みの間に受け取ったもの) を扱い終えたことを、
    /// 作れなかった理由 (failure。読み取り結果を作れた時は nil) とともに、キーボードと共有する状態のファイルに置く。
    /// その取り込みが今も続いている時は、診断の記録にも残す (前の取り込みで受け取った頼みを、今の取り込みの記録に数えない)
    private func finishTranslationRequest(requestNumber: UInt64, captureCount: Int, failure: KeyboardTranslationFailure?) {
        handledTranslationRequest = (requestNumber, failure)
        // max: 読み取りの間に次の頼みを受け取っていた時に、受け取った番号を扱い終えた古い番号へ戻すと、キーボードが次の頼みを届いていないとみなすため。
        // ?? requestNumber: 読み取りの間に取り込みが始め直されると受け取った番号は忘れられているが、扱い終えた頼みは受け取った頼みでもあるため
        receivedTranslationRequestNumber = max(receivedTranslationRequestNumber ?? requestNumber, requestNumber)
        saveKeyboardCaptureStatus()
        if isCapturing(captureCount: captureCount) {
            diagnostics?.translationRequests.recordHandled(failure: failure, date: now())
            saveDiagnostics()
        }
    }

    /// キーボードが知らせた、頼み (requestNumber) の結果として見たもの (outcome) を、取り込み中なら診断の記録に残して保存する。
    /// 取り込み中でない時は何もしない (止まった取り込みの記録を、止まった後の知らせで書き換えない)。
    /// 前の取り込みの頼みについての知らせが今の取り込みの間に届いた時も残す (どの頼みの知らせかは、記録に残す頼んだ時刻で見分ける)
    func recordKeyboardTranslationOutcome(requestNumber: UInt64, outcome: KeyboardTranslationOutcome) {
        guard status == .capturing else {
            return
        }
        diagnostics?.translationRequests.recordKeyboardOutcome(requestNumber: requestNumber, outcome: outcome, date: now())
        saveDiagnostics()
    }

    /// 今の取り込みの状態 (取り込み中か) と、受け取った翻訳の頼みの番号 (receivedTranslationRequestNumber) と、
    /// 扱い終えた頼みの番号と作れなかった理由 (handledTranslationRequest) を、keyboardCaptureStatusFileURL に置く。
    /// keyboardCaptureStatusFileURL が nil の時は何もしない
    private func saveKeyboardCaptureStatus() {
        guard let keyboardCaptureStatusFileURL else {
            return
        }
        // 置けない時も取り込みは続ける。キーボードは頼みが届いていないことを出す (keyboardTranslationRequestReceiptTimeout)
        try? save(
            keyboardCaptureStatus: KeyboardCaptureStatus(
                captureStartedAt: status == .capturing ? captureStartedAt : nil,
                receivedTranslationRequestNumber: receivedTranslationRequestNumber,
                handledTranslationRequestNumber: handledTranslationRequest?.number,
                handledTranslationRequestFailure: handledTranslationRequest?.failure
            ),
            fileURL: keyboardCaptureStatusFileURL
        )
    }

    /// 今の診断の記録を diagnosticsFileURL に保存する。diagnosticsFileURL が nil の時と、記録が無い時は何もしない
    private func saveDiagnostics() {
        guard let diagnostics, let diagnosticsFileURL else {
            return
        }
        // 診断の記録は確認のための補助なので、保存に失敗しても取り込みは続ける。画面には保存前の値 (diagnostics) が出る
        try? save(screenCaptureDiagnostics: diagnostics, fileURL: diagnosticsFileURL)
        savedLastFrameReceivedAt = diagnostics.lastFrameReceivedAt
    }
}

/// 頼み 1 つ (キーボードの「返信を書く」の頼みか、取り込み中に撮ったスクリーンショット) と、頼まれた時の画面
private struct TranslationRequestScreen {
    /// 頼みの番号
    let requestNumber: UInt64
    /// 最後に受け取っていた映像を読む頼み (キーボードに画面が並んでいなかった時の頼み) で、頼まれた時にその映像を画像にできなかったか
    /// (映像が無い時・取り込み中でない時・キーボードで画面が選ばれていた時は false)。
    /// 読む画面が無い頼みを、画面がまだ無い・選ばれた画面がもう残っていないのか、画像にできなかったのかで分けるために持つ
    let failedToMakeLatestFrameImage: Bool
    /// 頼まれた時刻。読み取り結果と読み取った時点の、画面を読んだ時刻にする
    let requestedAt: Date
    /// 頼まれた時にキーボードで選ばれていたチャットの識別子。選ばれていない時と、選ばれていたチャットが履歴に無い時は nil
    let selectedChatID: UUID?
    /// 頼まれた時に読むと決まった画面を、古い順に、その画面が取り込みの動画に映っている時刻 (残した画面を読み込む時はその画面を受け取った時刻、
    /// 頼まれた時の映像を読む時は頼まれた時刻) と、読む範囲 (残した画面を読み込む時の、その画面の訳す範囲。頼まれた時の映像・撮られたスクリーンショットを読む時と、範囲を覚えていない画面は nil) と、画像にする処理 (画像にできない時・残した画面のファイルが消えている時は nil を返す)。
    /// キーボードに画面が並んでいなかった頼みでは、頼まれた時に最後に受け取っていた映像の 1 枚。
    /// 取り込み中でない時・映像が無い時・選ばれていた画面が 1 枚も残っていない時は空
    let screens: [(shownInVideoAt: Date, readVerticalRange: ClosedRange<CGFloat>?, makeImage: @MainActor () -> CGImage?)]
    /// 頼まれた時の取り込みの回 (ScreenCaptureController.captureCount)
    let captureCount: Int
    /// 頼まれた時に利用者が履歴を全部消していた回数 (ScreenCaptureController.readingHistoryDeletionCount)
    let readingHistoryDeletionCount: Int
}

/// 取り込み中に読んだ画面 1 枚と、それを読み取った時点。時点を足すか、前の時点を置き換えるか、持っておくかは保存する時に決める
struct CaptureReading {
    /// 読んだ画面から作った時点。読み取った時刻・チャットの名前・発言・翻訳・返信案を持つ。
    /// 前の時点を置き換えて保存する時は、id・チャット・メモは置き換える時点のものを使い、動画の中の位置は保存する時に決める
    let readingMoment: ReadingMoment
    /// 読んだ画面の画像
    let image: CGImage
    /// image が取り込みの動画に映っている時刻。時点の動画の中の位置にする
    /// (前に残した画面を後から読んだ時は、読み取った時刻の動画には別の画面が映っているため、読み取った時刻と分けて持つ)
    let imageShownInVideoAt: Date
}

/// 取り込み中に、映像を画像にして取り込みの動画に書く間隔 (秒)。前に書いてからこの秒数が経つまでは、次の映像を画像にしない。
/// 2 秒: 映像は 1 秒に何十枚も届くため、そのたびに画像にしない。自動で画面を読んでいた時の読む間隔 (2 秒) と同じにし、
/// 動画の残し方 (読み取った時点から動画のその位置を開ける粗さ) を変えないため。実機の電池と発熱では測っていない
private let captureVideoFrameInterval: TimeInterval = 2
