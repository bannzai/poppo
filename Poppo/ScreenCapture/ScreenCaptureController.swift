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

/// キーボードが出た・出ている合図を最後に受け取ってから、引っ込んだ合図が届かなくても、取り込んだ画面の読み取りを再開するまでの秒数。
/// 合図は取りこぼすことがある (SDK の usr/include/notify.h: 「Notifications may be coalesced in some cases.」) ため、
/// 引っ込んだ合図だけに頼ると読み取りが止まったままになる。出ている合図はキーボードが出ている間 keyboardShownSignalInterval 秒ごとに届くため、
/// 3 倍: 出ている合図が 2 回続けて届かなくても止めたままにし、キーボードが消えて合図が途絶えた時は間隔の 3 回分で再開する見積もり (実機では測っていない)
let keyboardShownSignalTimeout = keyboardShownSignalInterval * 3

/// 取り込みの状態と診断の記録を持ち、取り込みの実体 (ScreenCaptureSource) の出来事で状態を移す。
/// 画面はこの状態を見て、取り込みの入口・取り込み中の表示・停止の操作を出す
@Observable
final class ScreenCaptureController {
    /// 今の取り込みの状態
    private(set) var status = ScreenCaptureStatus.notStarted
    /// 直近の 1 回の取り込みの診断の記録。一度も始めていない時は nil
    private(set) var diagnostics: ScreenCaptureDiagnostics?
    /// 取り込みが終わった時に、読み取り結果を削除できなかったか。削除できた時と、まだ終わっていない時は false
    private(set) var failedToDeleteLatestReading = false
    /// 直前の止める操作で取り込みを止められなかった時の、エラーの種類 (ドメインとコード) と説明。
    /// 止められた時・止める操作をやり直した時・取り込みが終わった時は nil。nil でない間は、画面を取り込み続けているかもしれない
    private(set) var stopFailureDescription: String?
    /// 取り込みが読み取った時点を履歴に保存した回数 (足した・置き換えた時に 1 増える)。
    /// 一覧と会話の画面は、開いている間に取り込みが履歴を変えた時に読み直すため、この値の変化を見る
    private(set) var readingHistoryRevision = 0

    /// 取り込みの実体を作る処理。利用者が取り込みを始める操作をするまで呼ばない
    private let makeSource: @MainActor () -> any ScreenCaptureSource
    /// 読み取り結果を置くファイルの場所。取り込みが終わった時に削除する。App Group を使えない時は nil
    private let latestReadingFileURL: URL?
    /// 診断の記録を置くファイルの場所。nil の時は保存しない
    private let diagnosticsFileURL: URL?
    /// 読み取った時点と取り込みの動画を残すディレクトリの場所 (readingHistoryDirectoryURL())。nil の時は残さない
    private let readingHistoryDirectoryURL: URL?
    /// 今の取り込みの動画の記録。取り込んでいない時と、動画を残さない時は nil
    private var captureRecording: CaptureRecording?
    /// 今の取り込みの動画を書くもの。取り込んでいない時と、動画を残さない時は nil
    private var captureVideoRecorder: CaptureVideoRecorder?
    /// 動画を閉じている途中の処理。閉じていない間は nil。テストと録画を流す処理は、この値を待って動画のファイルができたことを知る
    @ObservationIgnored private(set) var captureVideoFinishTask: Task<Void, Never>?
    /// 今の取り込みで最後に残した読み取った時点。会話が大きく変わったか (captureReadingMomentAction) を比べる元。まだ残していない時は nil
    private var lastCaptureReadingMoment: ReadingMoment?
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
    /// 発言から、渡したモデルで、渡した相手との関係 (nil は未選択) に合う口調の返信の文を作る処理
    private let generateReplyTexts: @MainActor ([ExtractedMessage], ReplyModel, ChatPartnerRelationship?) async throws -> [String]
    /// 翻訳を作る方法として選ばれているものを返す処理。取り込み中に選び直されることがあるため、画面を読むたびに呼ぶ
    private let selectedTranslationMethod: @MainActor () -> TranslationMethod
    /// アプリ全体で訳す先として選ばれている言語を返す処理。読んだ画面のチャット (Chat) で言語を選んでいない時と、チャットが分からない時に使う
    /// (readingTargetLanguage(chatTitleReadFromScreen:chats:appTargetLanguage:))。取り込み中に選び直されることがあるため、発言を読んだ画面のたびに呼ぶ
    private let selectedTargetLanguage: @MainActor () -> Locale.Language
    /// アプリ全体で選ばれている相手との関係 (nil は未選択) を返す処理。読んだ画面からチャットの名前を読めなかった時にだけ使う
    /// (readingChatPartnerRelationship(chatTitleReadFromScreen:chats:appChatPartnerRelationship:))。発言を読んだ画面のたびに呼ぶ
    private let selectedChatPartnerRelationship: @MainActor () -> ChatPartnerRelationship?
    /// 発言から、渡したモデルで、渡した言語への訳文と、渡した相手との関係 (nil は未選択) に合う口調の返信案を 1 回の呼び出しで作る処理
    /// (翻訳を作る方法が TranslationMethod.replyModel の時に使う)
    private let generateTranslationsAndReplies:
        @MainActor ([ExtractedMessage], ReplyModel, Locale.Language, ChatPartnerRelationship?) async throws -> (
            translatedTexts: [String], replySuggestions: [ReplySuggestion]
        )
    /// 読み取りの方法として選ばれているものを返す処理。取り込み中に選び直されることがあるため、画面を読むたびに呼ぶ
    private let selectedChatReadingMethod: @MainActor () -> ChatReadingMethod
    /// 画面の画像を渡したモデルに直接渡して、発言ごとの原文と、渡した言語への訳文と、渡した相手との関係 (nil は未選択) に合う口調の返信案を作る処理
    /// (読み取りの方法が imageInput の時に使う)。
    /// 返す replyTranslationError は、返信案が空になった時の、返信の文を訳せなかった理由 (readChat(image:...) と同じ)
    private let readChatFromImage: @MainActor (CGImage, ReplyModel, Locale.Language, ChatPartnerRelationship?) async throws -> (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion], replyTranslationError: (any Error)?)
    /// 進んでいる途中の、取り込んだ画面の読み取り。読み取っていない間は nil。
    /// 途中の間は次の読み取りを始めない。テストは、この値を待って読み取りが終わったことを知る
    @ObservationIgnored private(set) var readingTask: Task<Void, Never>?
    /// 何回目の取り込みか。映像の受け取りが始まるたびに 1 増える (取り込み中に対象を選び直して、新しい対象の映像が始まった時を含む)。
    /// 読み取りの途中で、読んでいた対象の取り込みが終わった (止めた後に始め直した時と、対象を選び直した時を含む) ことを見分けるのに使う
    private var captureCount = 0
    /// 今の取り込みで、最後に映像を画像にした時の、その映像を受け取った時刻。まだ画像にしていない時は nil
    private var lastImageMadeAt: Date?
    /// 今の取り込みで、最後に画像にした画面の、比べるための画素の並び (screenFingerprint)。まだ画像にしていない時は nil
    private var lastScreenFingerprint: [UInt8]?
    /// 今の取り込みで、最後に画面を画像にした時に選ばれていた、翻訳を作る方法と返信案を作るモデル。まだ画像にしていない時は nil。
    /// lastScreenFingerprint と同時に書き換える
    private var lastChatReadingSelection: ChatReadingSelection?
    /// 今の取り込みで、最後に画面を画像にした時に、読み取りの方法として選ばれていた方法。まだ画像にしていない時は nil。
    /// lastScreenFingerprint と同時に書き換える
    private var lastScreenChatReadingMethod: ChatReadingMethod?
    /// 今の取り込みで、最後に画面を画像にした時の、履歴のチャット (savedChats)。
    /// まだ画像にしていない時と、履歴を残せない時は nil。lastScreenFingerprint と同時に書き換える
    private var lastScreenChats: [Chat]?
    /// 今の取り込みで、最後に翻訳を試した発言 (原文・発言した人の名前・利用者自身の発言か)。成功したか失敗したかを問わない。まだ試していない時は nil
    private var lastTriedMessages: [ExtractedMessage]?
    /// 今の取り込みで、最後に翻訳を試した画面から読んだチャットの名前。名前を読めなかった時と、まだ試していない時は nil。
    /// lastTriedMessages と同時に書き換える
    private var lastTriedChatTitle: String?
    /// 今の取り込みで、最後に翻訳を試した時に選ばれていた、翻訳を作る方法と返信案を作るモデル。まだ試していない時は nil。
    /// lastTriedMessages と同時に書き換える
    private var lastTriedReadingSelection: ChatReadingSelection?
    /// 今の取り込みで、最後に翻訳を試した時に、読み取りの方法として選ばれていた方法。まだ試していない時は nil。
    /// lastTriedMessages と同時に書き換える
    private var lastTriedChatReadingMethod: ChatReadingMethod?
    /// 今の取り込みで、最後に翻訳を試した時の訳す先の言語 (読んだ画面のチャットの選択から決めたもの)。まだ試していない時は nil。
    /// lastTriedMessages と同時に書き換える
    private var lastTriedTargetLanguage: Locale.Language?
    /// 今の取り込みで、最後に翻訳を試した時の相手との関係 (読んだ画面のチャットの選択から決めたもの。nil は未選択か、まだ試していない)。
    /// lastTriedMessages と同時に書き換える
    private var lastTriedChatPartnerRelationship: ChatPartnerRelationship?
    /// 今の取り込みで Translation で訳した発言の原文と訳文の控え。まだ訳していない時と、捨てた後は nil。
    /// 取り込みが始まった時・対象を選び直した時・終わった時に捨てる。訳した時と選択 (翻訳を作る方法・返信案を作るモデル・訳す先の言語) が違う読み取りでは使わずに作り直す
    private var rememberedTranslations: RememberedTranslations?
    /// 指定した秒数だけ待つ処理
    private let wait: @MainActor (TimeInterval) async -> Void
    /// 今の取り込みで、読まずに見送った映像のうち最後の 1 枚 (受け取った時刻と、その映像を画像にする処理)。見送った映像が無い時は nil。
    /// 見送った後に画面が変わらなくなると次の映像が届かない (SDK の SCStream.h: 「SCFrameStatusIdle new frame was not generated
    /// because the display did not change.」) ため、最後の 1 枚を後で読めるように持っておく。持つのは 1 枚だけで、新しく見送るたびに置き換える
    private var skippedFrame: (receivedAt: Date, makeImage: () throws -> CGImage)?
    /// 見送った映像 (skippedFrame) を、読める時まで待ってから読む処理。待っていない間は nil。テストは、この値を待って見送った映像の扱いが終わったことを知る
    @ObservationIgnored private(set) var skippedFrameTask: Task<Void, Never>?
    /// Poppo のキーボードが出た・出ている合図を最後に受け取った時刻。引っ込んだ合図を受け取った後と、一度も受け取っていない時は nil。
    /// この時刻から keyboardShownSignalTimeout 秒経つまでは、キーボードの印が映っていない画面を読まない (showsKeyboardMarker)。取り込みの回をまたいで持つ (キーボードの出入りは取り込みと関係なく起きるため)
    private var lastKeyboardShownSignalAt: Date?
    /// キーボードが出ている合図で読み取りを止めている間に、映像にキーボードの印が映っているかを最後に確かめた時刻 (showsKeyboardMarker)。まだ確かめていない時は nil
    @ObservationIgnored private var lastKeyboardMarkerCheckedAt: Date?
    /// 本体アプリの画面の状態 (handle(scenePhase:))。.background 以外の間は本体アプリの画面が利用者に見えていて、届いた映像は読まず、動画にも書かない。
    /// 始めは .background: 画面の状態を知らせない使い方 (開発者メニューで動画や描いた画面を流す時とテスト) では、届いた映像をすべて扱う
    @ObservationIgnored private var scenePhase = ScenePhase.background

    /// makeSource は取り込みの実体を作る処理、latestReadingFileURL は読み取り結果を保存し、取り込みが終わった時に削除する場所、
    /// diagnosticsFileURL は診断の記録を置く場所 (nil なら保存しない)、readingHistoryDirectoryURL は読み取った時点と取り込みの動画を残す場所
    /// (nil なら残さない)、now は今の時刻を返す処理。
    /// recognizeTextLines・translateTexts・selectedReplyModel・canGenerateReplies・generateReplyTexts・selectedTranslationMethod・selectedTargetLanguage・
    /// selectedChatPartnerRelationship・generateTranslationsAndReplies・selectedChatReadingMethod・readChatFromImage は、取り込んだ画面を読む時に使う処理
    /// (simulator では翻訳と生成が動かないため、テストで差し替える)。返信案は、画面を読むたびに selectedReplyModel が返したモデルで、
    /// selectedChatReadingMethod が返した方法で作る。文字を読む方法 (textRecognition) の翻訳は、selectedTranslationMethod が返した方法で作る。
    /// 訳す先の言語と相手との関係は、画面から読んだチャットの名前に当たる、readingHistoryDirectoryURL のチャット (Chat) で選んであるものを使う
    /// (チャットで言語を選んでいない時は selectedTargetLanguage が返した言語、名前を読めなかった時は selectedChatPartnerRelationship が返した関係)。
    /// wait は指定した秒数だけ待つ処理 (テストで待たずに済ませるため)。
    /// diagnosticsFileURL に前回の記録があれば、それを diagnostics として読み込む (アプリが終了した後でも前回の記録を見られるようにするため)。
    /// latestReadingFileURL に読み取り結果が残っていれば削除する。作った時点では取り込んでいないため、残っているのは
    /// 取り込み中にアプリが終了した時に消せなかったもので、画面を読んでいない間はキーボードに出し続けない
    init(
        makeSource: @escaping @MainActor () -> any ScreenCaptureSource,
        latestReadingFileURL: URL?,
        diagnosticsFileURL: URL?,
        readingHistoryDirectoryURL: URL?,
        now: @escaping () -> Date,
        recognizeTextLines: @escaping @MainActor (CGImage) async throws -> [RecognizedTextLine],
        translateTexts: @escaping @MainActor ([String], Locale.Language) async throws -> [String],
        selectedReplyModel: @escaping @MainActor () -> ReplyModel,
        canGenerateReplies: @escaping @MainActor (ReplyModel) -> Bool,
        generateReplyTexts: @escaping @MainActor ([ExtractedMessage], ReplyModel, ChatPartnerRelationship?) async throws -> [String],
        selectedTranslationMethod: @escaping @MainActor () -> TranslationMethod,
        selectedTargetLanguage: @escaping @MainActor () -> Locale.Language,
        selectedChatPartnerRelationship: @escaping @MainActor () -> ChatPartnerRelationship?,
        generateTranslationsAndReplies:
            @escaping @MainActor ([ExtractedMessage], ReplyModel, Locale.Language, ChatPartnerRelationship?) async throws -> (
                translatedTexts: [String], replySuggestions: [ReplySuggestion]
            ),
        selectedChatReadingMethod: @escaping @MainActor () -> ChatReadingMethod,
        readChatFromImage: @escaping @MainActor (CGImage, ReplyModel, Locale.Language, ChatPartnerRelationship?) async throws -> (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion], replyTranslationError: (any Error)?),
        wait: @escaping @MainActor (TimeInterval) async -> Void
    ) {
        self.selectedReplyModel = selectedReplyModel
        self.wait = wait
        self.makeSource = makeSource
        self.latestReadingFileURL = latestReadingFileURL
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
        self.readChatFromImage = readChatFromImage
        diagnostics = diagnosticsFileURL.flatMap { loadScreenCaptureDiagnostics(fileURL: $0) }
        deleteLatestReadingWhileNotCapturing()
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
                self.readScreenIfNeeded(receivedAt: receivedAt, makeImage: makeImage)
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
    /// 今の取り込みで覚えている時点と持っておいた画面と、読まずに見送っている映像を捨て、書いている動画をやめてファイルを消す
    /// (取り込みを止めた時や次に読んだ時に、消す前に読んだ画面と動画を残し直さないため)。
    /// 消す前に受け取った画面の読み取りは、消した後に終わっても時点を残さない。取り込み中なら、消した後に受け取る画面のために新しい動画を書き始め、
    /// 診断の記録の取り込みの動画の記録の id をその動画のものにする。
    /// 閉じている途中の前の取り込みの動画は、閉じ終えた後に消す。消せなかった時はエラーを投げる
    /// (消せなかった時も、新しい動画を書き始めることと、閉じ終えた後に消し直すことはする。取り込みを動画なしで続けないため)
    func discardCaptureStateAndDeleteAllReadingHistory(directoryURL: URL) throws {
        readingHistoryDeletionCount += 1
        skippedFrame = nil
        heldCaptureReading = nil
        lastCaptureReadingMoment = nil
        captureVideoRecorder?.cancel()
        captureRecording = nil
        captureVideoRecorder = nil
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
    }

    /// 取り込みの実体が知らせた出来事で、状態と診断の記録を移す
    private func handle(event: ScreenCaptureEvent) {
        switch event {
        case .started:
            // 取り込み中に届く started は、利用者が取り込む対象を選び直して、新しい対象の映像が始まったことを表す。
            // 前の対象の画面の読み取りが途中でも、その結果を新しい対象の読み取り結果として保存しないよう、取り込みの回を進める
            captureCount += 1
            forgetReadScreens()
            guard status != .capturing else {
                return
            }
            status = .capturing
            failedToDeleteLatestReading = false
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

    /// Poppo のキーボードの出入りの合図 (keyboardVisibilityEvent) を受け取った時に呼ぶ。
    /// 出た・出ている合図を受け取ってから、引っ込んだ合図を受け取るか、最後に出た・出ている合図を受け取ってから keyboardShownSignalTimeout 秒経つまでは、
    /// キーボードの印が映っていない画面を読まない (キーボードに出した訳文と返信案を、画面の発言として読み直さないため。印が映っている画面は、
    /// キーボードを除いて読めるため、止めずに読む: showsKeyboardMarker)。止めている間に届いた映像は、最後の 1 枚だけを持つ。
    /// 引っ込んだ合図を受け取った時は、見送っている映像を捨て (止めている間に届いた映像にはキーボードが映っている見込みがあるため。
    /// キーボードが出る前に画面を読む間隔のために見送った映像も、引っ込んだ合図の後に届いた映像だけを読む決定に合わせて捨てる)、前に読んだ画面と発言の記憶も捨てる
    /// (キーボードを引っ込めたら、同じ画面でも訳し直すため)。その後に届いた映像から読む。
    /// 引っ込んだ合図が届かず keyboardShownSignalTimeout 秒経った時は、持っている最後の映像を読む (readSkippedFrame)。取り込み中でない時も、出ているかどうかは覚える
    func handle(keyboardVisibilityEvent: KeyboardVisibilityEvent) {
        switch keyboardVisibilityEvent {
        case .appeared, .shown:
            lastKeyboardShownSignalAt = now()
        case .disappeared:
            lastKeyboardShownSignalAt = nil
            forgetReadScreenContents()
            skippedFrame = nil
        }
    }

    /// 本体アプリの画面の状態 (scenePhase) が変わった時に呼ぶ。背面 (.background) の時だけ読み、ほかの状態は本体アプリの画面が見えている間とする。
    /// 前面だが操作できない状態 (.inactive) も見えている側に入れる: 本体アプリから離れる途中と戻る途中、取り込む対象を選ぶシステムの画面が出ている間で、
    /// どれも本体アプリの画面が映るため。
    /// 見えている間に届いた映像は、読まず、動画にも書かない (画面全体の取り込みには本体アプリの画面も映る。本体アプリの一覧や設定の文字を
    /// チャットの発言として読んで時点を残さないため、owner が 2026-12-13 に決めた。documents/DIRECTION.md「決めたこと」)。
    /// 見えるようになった時は、読まずに見送っている映像を捨てる (本体アプリへ移る途中の画面が映っている見込みがあるため)。
    /// キーボードに渡した読み取り結果は消さない (本体アプリを開いて戻った後も、前の翻訳と返信案をキーボードに出すため)。取り込み中でない時も、画面の状態は覚える。
    /// 取り込み中に画面の状態が変わった時は、診断の記録 (scenePhaseChanges) に足して保存する
    func handle(scenePhase newScenePhase: ScenePhase) {
        if status == .capturing, newScenePhase != scenePhase {
            diagnostics?.scenePhaseChanges.append(ScenePhaseChange(changedAt: now(), scenePhase: scenePhaseName(scenePhase: newScenePhase)))
            saveDiagnostics()
        }
        scenePhase = newScenePhase
        if isAppVisible {
            skippedFrame = nil
        }
    }

    /// 本体アプリの画面が利用者に見えている間か。背面 (.background) の時だけ false
    private var isAppVisible: Bool {
        scenePhase != .background
    }

    /// キーボードが出ている合図で読み取りを止めている間に届いた映像に、Poppo のキーボードの印が映っているかを返す。
    /// 印が映っている映像は、キーボードとそのすぐ上の入力欄を除いて読める (readScreen) ため、止めずに読む
    /// (止めたままだと、キーボードを出している間に届いた発言と、移った先のチャットが、キーボードを引っ込めるまで出ない)。
    /// 印の無い映像 (キーボードが出きる前や、合図だけが届いている時) は、今までどおり止める。
    /// checkedAt は確かめる時刻、makeImage はその映像を画像にする処理。映像は 1 秒に何十枚も届くため、
    /// 前に確かめてから screenReadingInterval 秒経つまでは画像にせず、映っていないものとして返す
    private func showsKeyboardMarker(checkedAt: Date, makeImage: () throws -> CGImage) -> Bool {
        // 前に確かめた時刻より前の時刻 (時計が戻った時) は、確かめ直す
        if let lastKeyboardMarkerCheckedAt, checkedAt >= lastKeyboardMarkerCheckedAt,
            checkedAt.timeIntervalSince(lastKeyboardMarkerCheckedAt) < screenReadingInterval
        {
            return false
        }
        lastKeyboardMarkerCheckedAt = checkedAt
        return (try? makeImage()).flatMap { poppoKeyboardTopEdge(image: $0) } != nil
    }

    /// キーボードが出ているとみなして、キーボードの印が映っていない画面を読まずにいる残りの秒数を返す。どの画面も読んでよい時は 0 以下
    /// (この値が正の間も、印が映っている画面は読む: showsKeyboardMarker)。
    /// 録画を取り込みの代わりに流す処理が、録画の終わりでキーボードが出ているかを同じ判定で知るために、このファイルの外からも呼べる
    func secondsUntilKeyboardPauseEnds() -> TimeInterval {
        lastKeyboardShownSignalAt.map { $0.addingTimeInterval(keyboardShownSignalTimeout).timeIntervalSince(now()) } ?? 0
    }

    /// 今の取り込みで読んだ画面について覚えていること (画像にした時刻・画面の画素の並び・翻訳を試した発言の原文・訳文の控え・見送った映像) を捨てる。
    /// 取り込みが始まった時・対象を選び直した時・終わった時に呼び、前の取り込みで読んだ内容を残さない
    private func forgetReadScreens() {
        lastImageMadeAt = nil
        lastKeyboardMarkerCheckedAt = nil
        forgetReadScreenContents()
        rememberedTranslations = nil
        skippedFrame = nil
    }

    /// 今の取り込みで読んだ画面の中身について覚えていること (画面の画素の並び・翻訳を試した発言の原文と、その時に選ばれていたもの) を捨てる。
    /// 捨てた後は、前と同じ画面・同じ発言でも読み直して訳し直す
    private func forgetReadScreenContents() {
        lastScreenFingerprint = nil
        lastChatReadingSelection = nil
        lastScreenChatReadingMethod = nil
        lastScreenChats = nil
        lastTriedMessages = nil
        lastTriedChatTitle = nil
        lastTriedReadingSelection = nil
        lastTriedChatReadingMethod = nil
        lastTriedTargetLanguage = nil
        lastTriedChatPartnerRelationship = nil
    }

    /// 取り込み中に、画面の絵が入った映像を 1 枚受け取るたびに呼ぶ。その映像の画面を今読むか、見送るかを決める。
    /// receivedAt は映像を受け取った時刻、makeImage はその映像を画像にする処理 (ScreenCaptureSource.onFrameImage と同じ)。
    /// 電池と発熱を抑えるため、前の読み取りが途中の間と、前に画像にしてから 2 秒経つまでは、画像にせず見送る。
    /// Poppo のキーボードが出ている間 (handle(keyboardVisibilityEvent:)) は、キーボードの印が映っているかを見るために screenReadingInterval 秒に 1 回だけ画像にし、
    /// 印が映っていれば読み、映っていなければ見送る (引っ込んだ合図を受け取ると、出ている間に見送った映像は捨てる)。
    /// 見送った映像は最後の 1 枚だけを持ち、読める時になってから読む (見送った後に画面が変わらなくなっても、最後の画面を読むため)。
    /// 取り込み中でない時は何もしない。本体アプリの画面が見えている間 (handle(scenePhase:)) は、診断の記録の数 (appVisibleSkippedFrameCount) だけを増やす
    private func readScreenIfNeeded(receivedAt: Date, makeImage: @escaping () throws -> CGImage) {
        guard status == .capturing else {
            return
        }
        guard !isAppVisible else {
            diagnostics?.appVisibleSkippedFrameCount += 1
            return
        }
        let secondsUntilNextImage = lastImageMadeAt.map { $0.addingTimeInterval(screenReadingInterval).timeIntervalSince(receivedAt) } ?? 0
        guard readingTask == nil, secondsUntilNextImage <= 0,
            secondsUntilKeyboardPauseEnds() <= 0 || showsKeyboardMarker(checkedAt: receivedAt, makeImage: makeImage)
        else {
            skippedFrame = (receivedAt, makeImage)
            if skippedFrameTask == nil {
                skippedFrameTask = Task {
                    await self.readSkippedFrame(secondsUntilNextImage: secondsUntilNextImage)
                }
            }
            return
        }
        skippedFrame = nil
        readScreenIfChanged(receivedAt: receivedAt, imageMadeAt: receivedAt, makeImage: makeImage)
    }

    /// 見送った映像 (skippedFrame) を、読める時まで待ってから読む。secondsUntilNextImage は、次に映像を画像にしてよい時までの秒数 (0 以下なら待たない)。
    /// 待った後、Poppo のキーボードが出ていて見送った映像にキーボードの印が映っていない間と、途中の読み取りがある間と、前に画像にしてから 2 秒経つまでは、どれも無くなるまで待つ。
    /// 待っている間に取り込みが終わった時と、見送った映像より新しい映像を先に読んだ時と、引っ込んだ合図で見送った映像を捨てた時は、何も読まない
    private func readSkippedFrame(secondsUntilNextImage: TimeInterval) async {
        // 途中の読み取りを待つ間にキーボードの合図が届くことがあり、キーボードを待つ間に引っ込んだ後の映像で読み取りが始まることがあるため、
        // どれかを待ち終えるたびに全部を確かめ直す。
        // 出ている合図が届くと止める時間が延びるため、待つ秒数は待つたびに今の時刻から数え直す。
        // keyboardShownSignalInterval ごとに区切るのは、引っ込んだ合図で止める時間が終わった後に、この待ちを長く続けないため
        // 待っても時刻が進まなかった後は、時刻で待つのをやめる。待たずに戻る wait で回り続けないため。
        // 画像にする間隔の待ちは、録画を流し終えた後の開発者メニューの再生の wait (待たずに戻り時刻も進まない) のため。
        // キーボードの待ちは、時刻を進めない wait を渡すテストのため (再生では、録画の終わりでキーボードが出ている時は、流し終える前に取り込みを止める)。
        // 本番の wait (Task.sleep) と時刻 (Date()) では、待つ間に端末の時計が戻った時だけ通る
        var isClockStalled = secondsUntilNextImage > 0 ? !(await waitAndCheckClockAdvanced(seconds: secondsUntilNextImage)) : false
        while status == .capturing {
            if !isClockStalled, case let keyboardPauseSeconds = secondsUntilKeyboardPauseEnds(), keyboardPauseSeconds > 0,
                // false: 見送った映像が無い時は、印を確かめる映像が無いため、印が映っていないものとして止めたままにする
                !(skippedFrame.map { showsKeyboardMarker(checkedAt: max(now(), $0.receivedAt), makeImage: $0.makeImage) } ?? false)
            {
                isClockStalled = !(await waitAndCheckClockAdvanced(seconds: min(keyboardPauseSeconds, keyboardShownSignalInterval)))
            } else if let readingTask {
                await readingTask.value
            } else if !isClockStalled, let lastImageMadeAt,
                // 今の時刻が見送った映像を受け取った時刻より前の時 (時計が戻った時) は、受け取った時刻から数える (届いた時に見送るかを決めたのと同じ数え方)
                case let imageIntervalSeconds = lastImageMadeAt.addingTimeInterval(screenReadingInterval)
                    .timeIntervalSince(max(now(), skippedFrame?.receivedAt ?? now())),
                imageIntervalSeconds > 0
            {
                isClockStalled = !(await waitAndCheckClockAdvanced(seconds: imageIntervalSeconds))
            } else {
                break
            }
        }
        skippedFrameTask = nil
        guard status == .capturing, let skippedFrame else {
            return
        }
        self.skippedFrame = nil
        readScreenIfChanged(
            receivedAt: skippedFrame.receivedAt,
            // 見送った映像は受け取った時刻より後に画像にするため、今の時刻を、画像にした時刻とする (前の読み取りが長くかかった後も、
            // 次の映像を画像にするまで 2 秒空ける)。今の時刻が、受け取った時刻や、画像にしてよくなった時刻 (前に画像にした時刻の 2 秒後) より
            // 前になる時 (時計が戻った時) は、後の方の時刻にする
            imageMadeAt: max(now(), skippedFrame.receivedAt, lastImageMadeAt?.addingTimeInterval(screenReadingInterval) ?? skippedFrame.receivedAt),
            makeImage: skippedFrame.makeImage
        )
    }

    /// seconds 秒待ち、待つ前より今の時刻が進んだかを返す
    private func waitAndCheckClockAdvanced(seconds: TimeInterval) async -> Bool {
        let waitStartedAt = now()
        await wait(seconds)
        return now() > waitStartedAt
    }

    /// 映像を画像にして、画面が前に画像にした時と変わっていれば、読み取り (readingTask) を始める。
    /// receivedAt は映像を受け取った時刻、imageMadeAt は画像にした時刻として覚える時刻、makeImage はその映像を画像にする処理。
    /// 映像を画像にできなかった時は、文字の読み取りの失敗として診断の記録に残す。読み取りが途中の間は呼ばない
    private func readScreenIfChanged(receivedAt: Date, imageMadeAt: Date, makeImage: () throws -> CGImage) {
        lastImageMadeAt = imageMadeAt
        let image: CGImage
        do {
            image = try makeImage()
        } catch {
            diagnostics?.reading.recognition.recordFailure(date: now(), failureDescription: screenReadingFailureDescription(error: error))
            saveDiagnostics()
            return
        }
        appendToCaptureVideo(image: image, receivedAt: receivedAt)
        let fingerprint = screenFingerprint(image: image)
        // 使えるかの判定・生成・診断の記録が同じモデルと方法を指すよう、この読み取りで使うモデルと翻訳を作る方法をここで 1 回だけ決める
        // (読み取りの途中で開発者メニューから選び直されても、この読み取りには効かせない)
        let readingSelection = ChatReadingSelection(translationMethod: selectedTranslationMethod(), replyModel: selectedReplyModel())
        let chatReadingMethod = selectedChatReadingMethod()
        let chats = savedChats()
        // 画素の並びを作れなかった画面 (nil) は、変わったかを比べられないため読む。
        // 画面が同じでも、返信案を作るモデル・翻訳を作る方法・読み取りの方法のどれかを選び直した後と、チャットが変わった後
        // (チャットの言語か関係を選び直した時を含む) は読む (選び直したもので読み直すため)
        if let fingerprint, fingerprint == lastScreenFingerprint, chats == lastScreenChats,
            isSameReadingChoice(
                readingSelection: readingSelection,
                chatReadingMethod: chatReadingMethod,
                previousReadingSelection: lastChatReadingSelection,
                previousChatReadingMethod: lastScreenChatReadingMethod
            )
        {
            return
        }
        lastScreenFingerprint = fingerprint
        lastChatReadingSelection = readingSelection
        lastScreenChatReadingMethod = chatReadingMethod
        lastScreenChats = chats
        // 訳文の控えは Translation で訳す読み取りでだけ使う。ほかの方法で読んだ後は、Translation に戻しても前の訳文を使い回さない
        // (方法を変えた後は訳し直す。https://github.com/bannzai/poppo/issues/126 )
        if chatReadingMethod != .textRecognition || readingSelection.translationMethod != .translationFramework {
            rememberedTranslations = nil
        }
        readingTask = Task { [captureCount, readingHistoryDeletionCount] in
            await self.readScreen(
                image: image,
                capturedAt: receivedAt,
                captureCount: captureCount,
                readingHistoryDeletionCount: readingHistoryDeletionCount,
                readingSelection: readingSelection,
                chatReadingMethod: chatReadingMethod
            )
            self.readingTask = nil
        }
    }

    /// 取り込んだ画面の画像 (image) から読み取り結果を作り、latestReadingFileURL に保存する。前の読み取り結果は上書きされる。
    /// capturedAt は画面を受け取った時刻、captureCount は読み取りを始めた時の取り込みの回、
    /// readingHistoryDeletionCount は読み取りを始めた時に利用者が履歴を全部消していた回数 (読み取りの途中で消された時は、時点を残さない)、
    /// readingSelection は読み取りを始めた時に選ばれていた、翻訳を作る方法と返信案を作るモデル、
    /// chatReadingMethod は読み取りを始めた時に選ばれていた読み取りの方法。
    /// 各段 (文字の読み取り・翻訳・返信案の生成・保存) の成功と失敗を診断の記録に残す。
    /// 画像に Poppo のキーボードの印が映っている時 (poppoKeyboardTopEdge(image:)) は、キーボードとそのすぐ上の入力欄の行を除いて読み、
    /// 方法が imageInput の時は、キーボードより上だけを切り出した画像をモデルに渡す。
    /// 次の時は翻訳へ進まず、保存してある読み取り結果をそのまま残す: 印が映っていない画面に Poppo のキーボードが出している読み取り結果が映っている、
    /// 発言が 1 つも無い、発言・返信案を作るモデル・翻訳を作る方法・読み取りの方法・訳す先の言語・相手との関係のすべてが前に翻訳を試した時と同じ。
    /// 画像をモデルに直接渡す方法でも、この判定は Vision で読んだ文字で行う (キーボードを映した画面と、発言の変わらない画面を、
    /// 映像のたびにモデルへ渡さないため)。保存する読み取り結果は、方法が imageInput の時はモデルが返したもの。
    /// 読み取りの途中で取り込みが終わっていた時は、保存も記録もしない (止めた後に読み取り結果を残さない)
    private func readScreen(
        image: CGImage,
        capturedAt: Date,
        captureCount: Int,
        readingHistoryDeletionCount: Int,
        readingSelection: ChatReadingSelection,
        chatReadingMethod: ChatReadingMethod
    ) async {
        let replyModel = readingSelection.replyModel
        let recognizedLines: [RecognizedTextLine]
        do {
            recognizedLines = try await recognizeTextLines(image)
        } catch {
            if isCapturing(captureCount: captureCount) {
                // 文字を読めなかった画面は「読んだ画面」として覚えない。同じ画面の映像が次に届いた時に読み直せるようにする
                // (画面が変わらず映像が届かない間は読み直さない)
                lastScreenFingerprint = nil
                lastChatReadingSelection = nil
                lastScreenChatReadingMethod = nil
                lastScreenChats = nil
            }
            recordReading(captureCount: captureCount) {
                $0.recognition.recordFailure(date: now(), failureDescription: screenReadingFailureDescription(error: error))
            }
            return
        }
        guard isCapturing(captureCount: captureCount) else {
            return
        }
        // 画面に Poppo のキーボードが映っている時は、キーボードとそのすぐ上の入力欄を除いた行だけを読む
        // (キーボードに出した訳文と返信案を、発言として読み直さないため。キーボードの出入りの合図が届かない時も、映像だけで除く)
        let keyboardTopEdge = poppoKeyboardTopEdge(image: image)
        let lines = keyboardTopEdge.map { linesAboveKeyboardTopEdge(lines: recognizedLines, keyboardTopEdge: $0) } ?? recognizedLines
        if keyboardTopEdge != nil {
            recordReading(captureCount: captureCount) {
                $0.keyboardAreaExcludedCount += 1
            }
        }
        // 印の無いキーボード (印を足す前の版のキーボード拡張) が映っている時のために、文字の一致での見送りも残す
        if keyboardTopEdge == nil, let savedLatestReading = latestReadingFileURL.flatMap({ loadLatestReading(fileURL: $0) }),
            showsLatestReading(lines: lines, latestReading: savedLatestReading)
        {
            recordReading(captureCount: captureCount) {
                $0.recognition.recordSuccess(date: now())
                $0.shownLatestReadingCount += 1
            }
            return
        }
        let extractedMessages = extractMessages(lines: lines)
        guard !extractedMessages.isEmpty else {
            recordReading(captureCount: captureCount) {
                $0.recognition.recordSuccess(date: now())
                $0.noMessagesCount += 1
            }
            return
        }
        // 訳す先の言語と相手との関係は、読んだ画面のチャットで選んであるものを、この読み取りで 1 回だけ決める
        // (取り込みの間に別のチャットを開くと、そのチャットの選択で読む)
        let chatTitle = chatTitleReadFromScreen(lines: lines)
        // 履歴を残せない時は、チャットの選択が無いものとして決める
        let chats = readingHistoryDirectoryURL.map { loadChats(directoryURL: $0) } ?? []
        let targetLanguage = readingTargetLanguage(chatTitleReadFromScreen: chatTitle, chats: chats, appTargetLanguage: selectedTargetLanguage())
        let chatPartnerRelationship = readingChatPartnerRelationship(
            chatTitleReadFromScreen: chatTitle,
            chats: chats,
            appChatPartnerRelationship: selectedChatPartnerRelationship()
        )
        // 発言が同じでも、返信案を作るモデル・翻訳を作る方法・読み取りの方法・訳す先の言語・相手との関係のどれかを選び直した後は読み直す
        // (選び直したもので読み直すため)。チャットの名前が変わった時も読み直す (同じ発言が映った別のチャットの時点を残すため)
        guard
            extractedMessages != lastTriedMessages
                || chatTitle != lastTriedChatTitle
                || targetLanguage != lastTriedTargetLanguage
                || chatPartnerRelationship != lastTriedChatPartnerRelationship
                || !isSameReadingChoice(
                    readingSelection: readingSelection,
                    chatReadingMethod: chatReadingMethod,
                    previousReadingSelection: lastTriedReadingSelection,
                    previousChatReadingMethod: lastTriedChatReadingMethod
                )
        else {
            recordReading(captureCount: captureCount) {
                $0.recognition.recordSuccess(date: now())
                $0.unchangedMessagesCount += 1
            }
            return
        }
        // 翻訳に失敗した発言も「試した」として覚える。同じ画面が映っている間、失敗する翻訳を 2 秒ごとに繰り返さないため
        lastTriedMessages = extractedMessages
        lastTriedChatTitle = chatTitle
        lastTriedReadingSelection = readingSelection
        lastTriedChatReadingMethod = chatReadingMethod
        lastTriedTargetLanguage = targetLanguage
        lastTriedChatPartnerRelationship = chatPartnerRelationship
        recordReading(captureCount: captureCount) {
            $0.recognition.recordSuccess(date: now())
            $0.chatReadingMethod = chatReadingMethod
            // 画像をモデルに渡す方法では翻訳を作る方法を使わないため、前に文字を読む方法で試した方法を、成功と失敗のどちらでも残さない
            if chatReadingMethod == .imageInput {
                $0.translationMethod = nil
            }
        }

        let reading: (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion])
        switch chatReadingMethod {
        case .textRecognition:
            guard
                let textRecognitionReading = await readScreenByTextRecognition(
                    lines: lines,
                    captureCount: captureCount,
                    replyModel: replyModel,
                    translationMethod: readingSelection.translationMethod,
                    targetLanguage: targetLanguage,
                    chatPartnerRelationship: chatPartnerRelationship
                )
            else {
                return
            }
            reading = textRecognitionReading
        case .imageInput:
            guard
                let imageInputReading = await readScreenByImageInput(
                    // キーボードが映っている時は、キーボードとそのすぐ上の入力欄より上だけを切り出してモデルに渡す (切り出せなかった時は元の画像を渡す)
                    image: keyboardTopEdge.flatMap {
                        image.cropping(
                            to: CGRect(
                                x: 0,
                                y: 0,
                                width: image.width,
                                height: Int(imageBottomEdgeAboveKeyboard(lines: recognizedLines, keyboardTopEdge: $0) * CGFloat(image.height))
                            )
                        )
                    } ?? image,
                    captureCount: captureCount,
                    replyModel: replyModel,
                    targetLanguage: targetLanguage,
                    chatPartnerRelationship: chatPartnerRelationship
                )
            else {
                return
            }
            reading = imageInputReading
        }
        guard isCapturing(captureCount: captureCount) else {
            return
        }
        // 読み取りの途中で利用者が履歴を全部消した時は、消す前の画面を時点として残し直さない
        if readingHistoryDeletionCount == self.readingHistoryDeletionCount {
            recordCaptureReadingMoment(
                captureReading: CaptureReading(
                    readingMoment: ReadingMoment(
                        id: UUID(),
                        readAt: capturedAt,
                        chatTitleReadFromScreen: chatTitle,
                        speakerNames: speakerNames(lines: lines),
                        targetLanguageIdentifier: targetLanguage.maximalIdentifier,
                        messages: reading.messages,
                        replySuggestions: reading.replySuggestions,
                        screenImage: .appContainerFile,
                        recordingPosition: nil,
                        chatID: nil,
                        memo: nil
                    ),
                    image: image
                )
            )
        }
        guard let latestReadingFileURL else {
            recordReading(captureCount: captureCount) {
                $0.saving.recordFailure(date: now(), failureDescription: "App Group の共有コンテナを使えない")
            }
            return
        }
        do {
            try save(
                latestReading: LatestReading(capturedAt: capturedAt, messages: reading.messages, replySuggestions: reading.replySuggestions),
                fileURL: latestReadingFileURL
            )
            recordReading(captureCount: captureCount) { $0.saving.recordSuccess(date: now()) }
        } catch {
            recordReading(captureCount: captureCount) {
                $0.saving.recordFailure(date: now(), failureDescription: screenReadingFailureDescription(error: error))
            }
        }
    }

    /// 画面から読んだ行 (lines) から、translationMethod の方法 (Translation か、返信案を作るモデルで 1 回) と
    /// 返信案を作るモデル (replyModel) で、発言ごとの targetLanguage への翻訳と、chatPartnerRelationship (nil は未選択) に合う口調の返信案を
    /// 作って返す (読み取りの方法が textRecognition の時)。captureCount は読み取りを始めた時の取り込みの回。
    /// 翻訳と返信案の生成の段の成功と失敗と、翻訳を試した方法を診断の記録に残す。翻訳できなかった時は nil を返す
    private func readScreenByTextRecognition(
        lines: [RecognizedTextLine],
        captureCount: Int,
        replyModel: ReplyModel,
        translationMethod: TranslationMethod,
        targetLanguage: Locale.Language,
        chatPartnerRelationship: ChatPartnerRelationship?
    ) async -> (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion])? {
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
                    lines: lines,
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
                            let translatedTexts = try await translateReusingRememberedTranslations(
                                texts: texts,
                                rememberedTranslations: &rememberedTranslations,
                                limit: rememberedTranslationLimit,
                                translate: { untranslatedTexts in
                                    // 控えから使い回した発言がある画面で、新しい発言から原文の言語を判定できない時 (どれも訳す先の言語で書かれている、
                                    // 絵文字だけ等) は、訳さずそのまま使う。新しい発言だけを translateTexts に渡すと、原文の言語を判定できず
                                    // ChatReadingError.untranslatableLanguage になり、読み取りが失敗するため。画面の発言を全部渡していた時は、
                                    // 訳す先の言語の発言はそのまま返り、言語を判定できない発言はほかの発言から判定した言語で訳された
                                    untranslatedTexts.count < Set(texts).count
                                        && detectSourceLanguage(
                                            texts: untranslatedTexts.filter { !isWritten(text: $0, language: targetLanguage) },
                                            targetLanguage: targetLanguage
                                        ) == nil
                                        ? untranslatedTexts
                                        : try await self.translateTexts(untranslatedTexts, targetLanguage)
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
                            return try await self.translateTexts(texts, targetLanguage)
                        } catch {
                            replyGenerationFailureDescription = screenReadingFailureDescription(error: error)
                            throw error
                        }
                    },
                    replyModel: replyModel,
                    canGenerateReplies: { _ in isReplyGenerationAvailable },
                    generateReplyTexts: { messages, replyModel in
                        do {
                            return try await self.generateReplyTexts(messages, replyModel, chatPartnerRelationship)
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
                    lines: lines,
                    replyModel: replyModel,
                    canGenerateReplies: { _ in isReplyGenerationAvailable },
                    generateTranslationsAndReplies: { try await self.generateTranslationsAndReplies($0, $1, targetLanguage, chatPartnerRelationship) }
                )
                recordReading(captureCount: captureCount) { $0.translation.recordSuccess(date: now()) }
            }
        } catch ChatReadingError.untranslatableLanguage {
            recordReading(captureCount: captureCount) { $0.untranslatableCount += 1 }
            return nil
        } catch ChatReadingError.translationModelUnavailable {
            // モデルを呼んでいないため、読んだ画面と試した発言の記録を消す。API キーの保存などで使えるようにした後に、
            // 画面が同じでも次の映像で読み直せるようにするため (文字の読み取りに失敗した時と同じ扱い)
            // 取り込みが終わった後や次の取り込みの記録は消さない (次の取り込みで読んだ画面を忘れないため)
            if isCapturing(captureCount: captureCount) {
                lastTriedMessages = nil
                lastScreenFingerprint = nil
                lastChatReadingSelection = nil
                lastScreenChatReadingMethod = nil
                lastScreenChats = nil
            }
            recordReading(captureCount: captureCount) {
                $0.translation.recordFailure(
                    date: now(),
                    failureDescription: screenReadingFailureDescription(error: ChatReadingError.translationModelUnavailable)
                )
            }
            return nil
        } catch {
            recordReading(captureCount: captureCount) {
                $0.translation.recordFailure(date: now(), failureDescription: screenReadingFailureDescription(error: error))
            }
            return nil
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
        return reading
    }

    /// 画面の画像 (image) を返信案を作るモデル (replyModel) に直接渡して、発言ごとの原文と targetLanguage への訳文と、
    /// chatPartnerRelationship (nil は未選択) に合う口調の返信案を作って返す (読み取りの方法が imageInput の時)。captureCount は読み取りを始めた時の取り込みの回。
    /// モデルが発言と訳文を返した時は翻訳の段の成功を、返信案があれば返信案の生成の段の成功を (無ければ失敗を) 記録する。
    /// 返信案の生成の失敗の説明は、返信の文を訳せなかった時はその理由、モデルが返信の文を返さなかった時は「返信案が 1 つも作られなかった」。
    /// モデルが発言を 1 つも返さなかった時は、Vision で読む時と同じく発言の無い画面として数え、失敗にしない。
    /// モデルが画像を受け付けない・使えない時と、モデルの値から発言を取り出せなかった時は、翻訳の段の失敗を記録して nil を返す。
    /// 画像を受け付けない・使えない時は、試した発言の記録を消す (モデルを呼んでいないため、API キーの保存などで使えるようにした後に、
    /// 同じ画面のまま読み直せるようにする。モデルを呼んで失敗した時は消さない: 同じ画面の画像を映像のたびに送らないため)
    private func readScreenByImageInput(
        image: CGImage,
        captureCount: Int,
        replyModel: ReplyModel,
        targetLanguage: Locale.Language,
        chatPartnerRelationship: ChatPartnerRelationship?
    ) async -> (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion])? {
        let reading: (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion], replyTranslationError: (any Error)?)
        do {
            reading = try await readChatFromImage(image, replyModel, targetLanguage, chatPartnerRelationship)
        } catch ChatReadingError.noMessages {
            recordReading(captureCount: captureCount) { $0.noMessagesCount += 1 }
            return nil
        } catch ChatReadingError.modelCannotReadImage {
            lastTriedMessages = nil
            recordReading(captureCount: captureCount) {
                $0.translation.recordFailure(
                    date: now(),
                    failureDescription: screenReadingFailureDescription(error: ChatReadingError.modelCannotReadImage)
                )
            }
            return nil
        } catch {
            recordReading(captureCount: captureCount) {
                $0.translation.recordFailure(date: now(), failureDescription: screenReadingFailureDescription(error: error))
            }
            return nil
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
        return (reading.messages, reading.replySuggestions)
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
    /// 読んだ画面について覚えていること (見送った映像・発言の原文など) を捨てる。
    /// 止まった後は画面を読んでいないため、取り込み中に読んだ内容をキーボードに出し続けない
    private func finishCapturing(status: ScreenCaptureStatus, stopReason: ScreenCaptureStopReason) {
        self.status = status
        stopFailureDescription = nil
        diagnostics?.stoppedAt = now()
        diagnostics?.stopReason = stopReason
        saveDiagnostics()
        deleteLatestReadingWhileNotCapturing()
        forgetReadScreens()
        finishCaptureRecording()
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

    /// 履歴のチャット。履歴を残せない時は nil。同じ画面を読み直すかを決めるのに使う
    /// (チャットの言語と関係は、読んだ画面のチャット名が分かるまで決められないため、チャットが変わったかで見る。
    /// 書き換えた時刻で見ないのは、残す期間を過ぎた記録を消す処理が、チャットを変えなくてもファイルを書き直すため)
    private func savedChats() -> [Chat]? {
        readingHistoryDirectoryURL.map { loadChats(directoryURL: $0) }
    }

    /// 取り込み中に画像にした画面 (image。receivedAt に受け取った映像) を、今の取り込みの動画に書く。動画を残さない時は何もしない
    private func appendToCaptureVideo(image: CGImage, receivedAt: Date) {
        guard let captureRecording, let captureVideoRecorder else {
            return
        }
        captureVideoRecorder.append(image: image, secondsFromStart: receivedAt.timeIntervalSince(captureRecording.startedAt))
    }

    /// 取り込み中に読んだ画面 (captureReading) を、今の取り込みで前に残した時点と比べ (captureReadingMomentAction)、
    /// 新しい時点として足すか、前の時点を置き換えるか、持っておくかを決めて、読み取った時点を残す。
    /// 別のチャットに移った時 (readsOtherChat) と、持っておいた画面にしか映らなかった発言がある時 (heldMessagesWouldBeLost) は、
    /// 持っておいた画面を先に時点として残してから、その時点と比べ直す (別のチャットに同じ発言があっても、持っておいた画面を前のチャットの時点として残すため)。
    /// readingHistoryDirectoryURL が nil の時と、発言が無い時は何もしない
    private func recordCaptureReadingMoment(captureReading: CaptureReading) {
        guard readingHistoryDirectoryURL != nil, !captureReading.readingMoment.messages.isEmpty else {
            return
        }
        if let heldCaptureReading, let lastCaptureReadingMoment,
            readsOtherChat(previousReadingMoment: lastCaptureReadingMoment, chatTitleReadFromScreen: captureReading.readingMoment.chatTitleReadFromScreen)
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
        switch captureReadingMomentAction(
            previousReadingMoment: lastCaptureReadingMoment,
            chatTitleReadFromScreen: captureReading.readingMoment.chatTitleReadFromScreen,
            messages: captureReading.readingMoment.messages
        ) {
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
    /// nil なら新しい時点を足す。画面の画像は本体アプリの中のファイルに置き、今の取り込みの動画にその画面がある時は、その中の位置を持たせる (captureVideoRecordingPosition(captureRecording:recorder:readAt:))。
    /// 保存できた時は readingHistoryRevision を 1 増やす。保存できない時は、時点を残さず、lastCaptureReadingMoment も変えずに取り込みを続ける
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
                    } ?? captureReading.readingMoment,
                    readAt: captureReading.readingMoment.readAt,
                    // 置き換える時点の名前を残す: 同じチャットでも映像によって名前の行を読めないことがあり、読めなかった画面で置き換えた後も、
                    // 次に別のチャットの名前を読んだ時に別のチャットへ移ったと分かるようにするため (captureReadingMomentAction は両方の名前がある時だけ比べる)
                    chatTitleReadFromScreen: captureReading.readingMoment.chatTitleReadFromScreen ?? replacedReadingMoment?.chatTitleReadFromScreen,
                    speakerNames: captureReading.readingMoment.speakerNames,
                    targetLanguageIdentifier: captureReading.readingMoment.targetLanguageIdentifier,
                    messages: captureReading.readingMoment.messages,
                    replySuggestions: captureReading.readingMoment.replySuggestions,
                    screenImage: captureReading.readingMoment.screenImage,
                    recordingPosition: captureRecording.flatMap { captureRecording in
                        captureVideoRecorder.flatMap {
                            captureVideoRecordingPosition(captureRecording: captureRecording, recorder: $0, readAt: captureReading.readingMoment.readAt)
                        }
                    }
                ),
                screenImageFileImage: captureReading.image,
                now: now(),
                directoryURL: readingHistoryDirectoryURL
            )
            readingHistoryRevision += 1
        } catch {
            // 保存できない時は lastCaptureReadingMoment を変えない: 保存してある前の時点と次の画面を比べ、前の時点を置き換えられるようにするため
        }
    }

    /// 取り込みが終わった時に、持っておいた画面 (heldCaptureReading) を新しい時点として残し、動画を閉じる (captureVideoFinishTask)。
    /// 終わった取り込みについて覚えていることを捨てる
    private func finishCaptureRecording() {
        if let heldCaptureReading {
            saveCaptureReadingMoment(captureReading: heldCaptureReading, replacing: nil)
        }
        heldCaptureReading = nil
        lastCaptureReadingMoment = nil
        if let captureRecording, let captureVideoRecorder {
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

/// 取り込み中に読んだ画面 1 枚と、それを読み取った時点。時点を足すか、前の時点を置き換えるか、持っておくかは保存する時に決める
struct CaptureReading {
    /// 読んだ画面から作った時点。読み取った時刻・チャットの名前・発言・翻訳・返信案を持つ。
    /// 前の時点を置き換えて保存する時は、id・チャット・メモは置き換える時点のものを使い、動画の中の位置は保存する時に決める
    let readingMoment: ReadingMoment
    /// 読んだ画面の画像
    let image: CGImage
}

/// 取り込み中に、映像を画像にして画面を読む間隔 (秒)。前に画像にしてからこの秒数が経つまでは、次の映像を画像にしない。
/// 2 秒: 映像は 1 秒に何十枚も届くため、そのたびに画像にして比べない。
/// 新しい発言が届いてからキーボードを開くまでの間 (アプリの切り替えや入力欄を押す操作に数秒かかる) に読み終える間隔として置いた見積もりで、
/// 実機の電池と発熱では測っていない (documents/DIRECTION.md「決めたこと」)
private let screenReadingInterval: TimeInterval = 2

/// 取り込んだ画面を読む時に選ばれていたもの (readingSelection と chatReadingMethod) が、前に読んだ時に選ばれていたもの
/// (previousReadingSelection と previousChatReadingMethod。まだ読んでいない時は nil) と同じ読み方になるかを返す。
/// 画像をモデルに渡す方法 (imageInput) では翻訳を作る方法を使わないため、翻訳を作る方法の違いは比べない
/// (使わない選択を変えただけで、同じ画面の画像をもう一度モデルへ送らないため)
func isSameReadingChoice(
    readingSelection: ChatReadingSelection,
    chatReadingMethod: ChatReadingMethod,
    previousReadingSelection: ChatReadingSelection?,
    previousChatReadingMethod: ChatReadingMethod?
) -> Bool {
    guard let previousReadingSelection, chatReadingMethod == previousChatReadingMethod,
        readingSelection.replyModel == previousReadingSelection.replyModel
    else {
        return false
    }
    switch chatReadingMethod {
    case .textRecognition:
        return readingSelection.translationMethod == previousReadingSelection.translationMethod
    case .imageInput:
        return true
    }
}
