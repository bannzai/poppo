import Foundation
import Testing

@testable import Poppo

// キーボードを出したままチャットを使う場面の、取り込みの通しの再現 (Poppo/Debug/DebugClosedLoopSession.swift) を流し、
// キーボードに出した文・入力欄の文が翻訳に回らないことと、同じ発言が二重に読まれないことと、
// キーボードの「返信を書く」を押していない段では読み取り結果が入れ替わらないことを確かめる。
// 画面のキーボードは、その時点の読み取り結果から描くため、1 度読み違えた結果が次の画面に出て、読み違いが続く・広がる場面も再現する

/// 再現する場面の種類
nonisolated enum ClosedLoopSessionKind: String, CaseIterable, Sendable {
    /// チャットが変わらないまま、キーボードを 60 秒出したままにする
    case idleKeyboard
    /// キーボードを出し、返信案を入力欄に入れて送り、相手の返事が届く
    case replyFlow
    /// キーボードを出し、引っ込め、もう一度出す
    case retranslate
    /// キーボードを出したまま、チャットを上へ動かして戻す
    case scrollWithKeyboard
    /// キーボードを出したまま、別のチャットへ移る
    case switchChat
    /// 入力欄を押してシステムの日本語のキーボードが出て、そこから Poppo のキーボードへ切り替える (Poppo を使う時のいつもの順)
    case systemKanaThenPoppo
    /// システムの英語のキーボードで、利用者が自分で返信を打って送る (Poppo のキーボードは出さない)
    case typeWithSystemQwerty
    /// Poppo のキーボードで長い返信案を入力欄に入れ (入力欄が 3 行に伸びる)、しばらく置いてから送る
    case longDraftWithPoppo
}

/// 再現する場面と、画面の形・「返信を書く」を押す段の組。テストの 1 つの場合
nonisolated struct ClosedLoopSessionCase: Sendable, CustomTestStringConvertible {
    /// 場面の種類
    let kind: ClosedLoopSessionKind
    /// 画面の形
    let layout: ClosedLoopChatLayout
    /// 端末が暗い外観か
    let isDarkMode: Bool
    /// キーボードの「返信を書く」を押す段
    let translationRequestMode: ClosedLoopTranslationRequestMode

    /// テストの結果に出す、この組の名前 (場面・画面の形・外観・「返信を書く」を押す段)
    var testDescription: String {
        "\(kind.rawValue)-\(layout)-\(isDarkMode ? "dark" : "light")-\(translationRequestMode)"
    }
}

/// 利用者の名前 (全員の発言が左に並ぶ形で、利用者自身の発言の見出しに出る)
private let closedLoopUserName = "Kenji Arai"

/// 最初のチャット (#design-team) の発言。古い順
let closedLoopDesignTeamMessages = [
    ClosedLoopChatMessage(speakerName: "Mira Solberg", timeText: "10:42 AM", text: "Can you review the new onboarding flow today?", isFromUser: false),
    ClosedLoopChatMessage(speakerName: "Tobias Lindqvist", timeText: "10:45 AM", text: "Sure, I will take a look after lunch.", isFromUser: false),
    ClosedLoopChatMessage(speakerName: "Mira Solberg", timeText: "10:47 AM", text: "Thanks. The second screen feels crowded to me.", isFromUser: false),
    ClosedLoopChatMessage(speakerName: "Priya Nakamoto", timeText: "11:02 AM", text: "We could move the settings link to the last step.", isFromUser: false),
]

/// 最初のチャットに後から届く相手の発言
private let closedLoopLaterMessage = ClosedLoopChatMessage(
    speakerName: "Tobias Lindqvist",
    timeText: "11:09 AM",
    text: "Good idea. I will update the draft tonight.",
    isFromUser: false
)

/// 最初のチャットの、より前の発言 (上へ動かした時に見える)
private let closedLoopEarlierMessages = [
    ClosedLoopChatMessage(speakerName: "Priya Nakamoto", timeText: "9:15 AM", text: "Good morning everyone. The build is ready.", isFromUser: false),
    ClosedLoopChatMessage(speakerName: "Tobias Lindqvist", timeText: "9:20 AM", text: "Great, I will install it on my phone.", isFromUser: false),
]

/// 別のチャット (#random) の発言
private let closedLoopRandomMessages = [
    ClosedLoopChatMessage(speakerName: "Hugo Brandt", timeText: "8:30 AM", text: "Does anyone want to get coffee this afternoon?", isFromUser: false),
    ClosedLoopChatMessage(speakerName: "Priya Nakamoto", timeText: "8:41 AM", text: "Yes please. Three o'clock works for me.", isFromUser: false),
]

/// 返信案として返す文と、その意味。発言の訳文と合わせて、偽物の翻訳の正解にする
private let closedLoopReplies = [
    (text: "Sounds good, thanks!", meaning: "いいですね、ありがとう！"),
    (text: "I will check it this afternoon.", meaning: "今日の午後に確認します。"),
    (text: "Can we talk about it tomorrow?", meaning: "明日その話をしてもいいですか？"),
]

/// 利用者がシステムのキーボードで自分で打つ返信の文
private let closedLoopTypedReplyText = "Sounds good to me, let us do that."

/// 入力欄が 3 行に伸びる長さの返信の文 (長い返信案を入れた時)
private let closedLoopLongReplyText =
    "That sounds like a good plan to me. I can review the onboarding flow this afternoon and send you my notes before the end of the day."

/// 偽物の翻訳と返信案の答え
private let closedLoopLanguageServices = ClosedLoopFakeLanguageServices(
    translations: [
        "Can you review the new onboarding flow today?": "今日、新しいオンボーディングの流れを見てもらえますか？",
        "Sure, I will take a look after lunch.": "もちろん、昼食の後に見てみます。",
        "Thanks. The second screen feels crowded to me.": "ありがとう。2 番目の画面は私には窮屈に感じます。",
        "We could move the settings link to the last step.": "設定のリンクを最後の手順に移せるかもしれません。",
        "Good idea. I will update the draft tonight.": "いい考えですね。今夜、下書きを更新します。",
        "Good morning everyone. The build is ready.": "みなさん、おはようございます。ビルドの準備ができました。",
        "Great, I will install it on my phone.": "よかった、自分の電話に入れてみます。",
        "Does anyone want to get coffee this afternoon?": "今日の午後、誰かコーヒーを飲みに行きませんか？",
        "Yes please. Three o'clock works for me.": "ぜひ。3 時なら都合がいいです。",
    ].merging(Dictionary(uniqueKeysWithValues: closedLoopReplies.map { ($0.text, $0.meaning) })) { first, _ in first },
    replyTexts: closedLoopReplies.map(\.text)
)

/// 映像を渡す間隔 (秒)。取り込みが動画に書く間隔 (2 秒に 1 枚。自動で読んでいた時の読む間隔) と同じにする
private let closedLoopFrameInterval = 2.0

/// fromSeconds から untilSeconds まで (untilSeconds を含む)、closedLoopFrameInterval 秒ごとに screen の画面の段を並べて返す
private func closedLoopSteps(fromSeconds: Double, untilSeconds: Double, screen: ClosedLoopScreen) -> [ClosedLoopStep] {
    stride(from: fromSeconds, through: untilSeconds, by: closedLoopFrameInterval).map { ClosedLoopStep(seconds: $0, screen: screen) }
}

/// 最初のチャットの画面を返す
private func closedLoopDesignTeamScreen(
    layout: ClosedLoopChatLayout,
    isDarkMode: Bool,
    messages: [ClosedLoopChatMessage],
    draftText: String,
    keyboard: ClosedLoopKeyboardKind?
) -> ClosedLoopScreen {
    ClosedLoopScreen(
        chatTitle: "#design-team",
        layout: layout,
        messages: messages,
        draftText: draftText,
        keyboard: keyboard,
        isDarkMode: isDarkMode
    )
}

/// 場面 (kind) の段を、画面の形 (layout) と外観で作って返す。どの場面も、始めの 3 枚 (0〜4 秒) はキーボード無しで読ませてから、6 秒でキーボードを出し始める
private func closedLoopSteps(kind: ClosedLoopSessionKind, layout: ClosedLoopChatLayout, isDarkMode: Bool) -> [ClosedLoopStep] {
    let messages = closedLoopDesignTeamMessages
    // 始めの 3 枚 (0〜4 秒) はキーボード無し。6 秒の 1 枚は、キーボードが出てくる動きの途中 (下の端から 4 割だけ見えている) の映像。
    // 「返信を書く」を押す直前の映像が、キーボードが出てくる動きの途中の映像に当たることがあるため
    var slidingKeyboardScreen = closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: .poppo)
    slidingKeyboardScreen.keyboardVisibleFraction = 0.4
    let start =
        closedLoopSteps(
            fromSeconds: 0,
            untilSeconds: 4,
            screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: nil)
        ) + [ClosedLoopStep(seconds: 6, screen: slidingKeyboardScreen)]
    switch kind {
    case .idleKeyboard:
        return start
            + closedLoopSteps(fromSeconds: 8, untilSeconds: 66, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: .poppo))
    case .replyFlow:
        let sentMessage = ClosedLoopChatMessage(speakerName: closedLoopUserName, timeText: "11:06 AM", text: closedLoopReplies[0].text, isFromUser: true)
        return start
            + closedLoopSteps(fromSeconds: 8, untilSeconds: 10, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: .poppo))
            + closedLoopSteps(
                fromSeconds: 12,
                untilSeconds: 14,
                screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: closedLoopReplies[0].text, keyboard: .poppo)
            )
            + closedLoopSteps(
                fromSeconds: 16,
                untilSeconds: 20,
                screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages + [sentMessage], draftText: "", keyboard: .poppo)
            )
            + closedLoopSteps(
                fromSeconds: 22,
                untilSeconds: 40,
                screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages + [sentMessage, closedLoopLaterMessage], draftText: "", keyboard: .poppo)
            )
    case .retranslate:
        return start
            + closedLoopSteps(fromSeconds: 8, untilSeconds: 12, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: .poppo))
            + closedLoopSteps(fromSeconds: 14, untilSeconds: 18, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: nil))
            + closedLoopSteps(fromSeconds: 20, untilSeconds: 30, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: .poppo))
    case .scrollWithKeyboard:
        return start
            + closedLoopSteps(fromSeconds: 8, untilSeconds: 10, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: .poppo))
            + closedLoopSteps(
                fromSeconds: 12,
                untilSeconds: 18,
                screen: closedLoopDesignTeamScreen(
                    layout: layout,
                    isDarkMode: isDarkMode,
                    messages: closedLoopEarlierMessages + Array(messages.prefix(2)),
                    draftText: "",
                    keyboard: .poppo
                )
            )
            + closedLoopSteps(fromSeconds: 20, untilSeconds: 30, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: .poppo))
    case .systemKanaThenPoppo:
        return closedLoopSteps(fromSeconds: 0, untilSeconds: 4, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: nil))
            + closedLoopSteps(fromSeconds: 6, untilSeconds: 12, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: .systemKana))
            + closedLoopSteps(fromSeconds: 14, untilSeconds: 24, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: .poppo))
            + closedLoopSteps(
                fromSeconds: 26,
                untilSeconds: 36,
                screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages + [closedLoopLaterMessage], draftText: "", keyboard: .poppo)
            )
    case .typeWithSystemQwerty:
        let sentMessage = ClosedLoopChatMessage(speakerName: closedLoopUserName, timeText: "11:06 AM", text: closedLoopTypedReplyText, isFromUser: true)
        return closedLoopSteps(fromSeconds: 0, untilSeconds: 4, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: nil))
            + closedLoopSteps(fromSeconds: 6, untilSeconds: 8, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: .systemQwerty))
            + closedLoopSteps(
                fromSeconds: 10,
                untilSeconds: 12,
                screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: String(closedLoopTypedReplyText.prefix(14)), keyboard: .systemQwerty)
            )
            + closedLoopSteps(
                fromSeconds: 14,
                untilSeconds: 18,
                screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: closedLoopTypedReplyText, keyboard: .systemQwerty)
            )
            + closedLoopSteps(
                fromSeconds: 20,
                untilSeconds: 24,
                screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages + [sentMessage], draftText: "", keyboard: .systemQwerty)
            )
            + closedLoopSteps(
                fromSeconds: 26,
                untilSeconds: 32,
                screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages + [sentMessage, closedLoopLaterMessage], draftText: "", keyboard: nil)
            )
    case .longDraftWithPoppo:
        return start
            + closedLoopSteps(fromSeconds: 8, untilSeconds: 10, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: .poppo))
            + closedLoopSteps(
                fromSeconds: 12,
                untilSeconds: 20,
                screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: closedLoopLongReplyText, keyboard: .poppo)
            )
            + closedLoopSteps(
                fromSeconds: 22,
                untilSeconds: 30,
                screen: closedLoopDesignTeamScreen(
                    layout: layout,
                    isDarkMode: isDarkMode,
                    messages: messages + [ClosedLoopChatMessage(speakerName: closedLoopUserName, timeText: "11:06 AM", text: closedLoopLongReplyText, isFromUser: true)],
                    draftText: "",
                    keyboard: .poppo
                )
            )
    case .switchChat:
        return start
            + closedLoopSteps(fromSeconds: 8, untilSeconds: 12, screen: closedLoopDesignTeamScreen(layout: layout, isDarkMode: isDarkMode, messages: messages, draftText: "", keyboard: .poppo))
            + closedLoopSteps(
                fromSeconds: 14,
                untilSeconds: 30,
                screen: ClosedLoopScreen(
                    chatTitle: "#random",
                    layout: layout,
                    messages: closedLoopRandomMessages,
                    draftText: "",
                    keyboard: .poppo,
                    isDarkMode: isDarkMode
                )
            )
    }
}

/// text から空白と改行を除き、小文字にして返す。文字の読み取りの折り返しと空白・大文字小文字の揺れをそろえて比べるために使う
private func normalizedForComparison(text: String) -> String {
    text.filter { !$0.isWhitespace }.lowercased()
}

/// pattern が、text のどこかの部分と、いくつの文字の違い (足す・消す・入れ替える) で一致するかの最小の数を返す。
/// 文字の読み取りの読み違い (1〜2 文字の違い) があっても、同じ文として扱うために使う
private func minimumEditDistanceToSubstring(pattern: String, text: String) -> Int {
    let patternCharacters = Array(pattern)
    let textCharacters = Array(text)
    guard !patternCharacters.isEmpty else {
        return 0
    }
    // row[j]: pattern の先頭 i 文字が、text の j 文字目で終わるどこかの部分と一致するための最小の違いの数。text のどこから始めてもよいため、i = 0 の行は 0
    var row = [Int](repeating: 0, count: textCharacters.count + 1)
    for patternIndex in 1...patternCharacters.count {
        var previousDiagonal = row[0]
        row[0] = patternIndex
        for textIndex in stride(from: 1, through: textCharacters.count, by: 1) {
            let substitution = previousDiagonal + (patternCharacters[patternIndex - 1] == textCharacters[textIndex - 1] ? 0 : 1)
            previousDiagonal = row[textIndex]
            row[textIndex] = min(substitution, row[textIndex] + 1, row[textIndex - 1] + 1)
        }
    }
    return row.min() ?? patternCharacters.count
}

/// line (比べる形にそろえた行) が、corpus (比べる形にそろえた文) のどれかに、文字の読み違いを許して入っているかを返す
private func isContained(line: String, corpus: [String]) -> Bool {
    // 5 文字に 1 文字 (最低 1 文字) までの違いを、読み違いとして許す。見本の画像の読み取りで、1 行に 1〜2 文字の読み違いが出るための幅
    corpus.contains { minimumEditDistanceToSubstring(pattern: line, text: $0) <= max(1, line.count / 5) }
}

/// 通しの再現の結果のうち、あってはならないものを、文にして返す。空なら問題なし。
/// 見るのは、翻訳に渡された原文・返信案を作る役に渡された発言・保存された読み取り結果の原文で、次のどれかに当たる行:
/// 日本語の文字が入っている (チャットは英語なので、キーボードの訳文を読み直したもの)、
/// チャットの発言・名前・時刻のどれにも無い (返信案の文・入力欄の文・キーボードの見出しなどを読んだもの)。
/// 保存された読み取り結果の中で、同じチャットの発言が 2 回出ている時 (キーボードに出た原文を、発言としてもう一度読んだもの) も返す
private func closedLoopViolations(result: ClosedLoopSessionResult, steps: [ClosedLoopStep]) -> [String] {
    /// seconds の時刻までに画面に出たチャットの発言・名前・時刻・チャットの名前を、比べる形にそろえて返す
    /// (まだ送っていない入力欄の文を、後で送られて発言になるからといって、発言として数えないため)
    func chatCorpus(untilSeconds seconds: Double) -> [String] {
        let screens = steps.filter { $0.seconds <= seconds }.map(\.screen)
        return (screens.flatMap(\.messages).flatMap { [$0.speakerName, $0.timeText, $0.text, "\($0.speakerName)\($0.timeText)"] } + screens.map(\.chatTitle))
            .map { normalizedForComparison(text: $0) }
    }
    /// seconds の時刻に読まれた originalText の行のうち、あってはならない行を文にして返す
    func lineViolations(originalText: String, seconds: Double, place: String) -> [String] {
        let chatCorpus = chatCorpus(untilSeconds: seconds)
        return originalText.split(separator: "\n").map(String.init).compactMap { line in
            let normalizedLine = normalizedForComparison(text: line)
            // 4 文字: 短い行 (記号や 1〜2 語) は、たまたまの一致と読み違いを区別できないため見ない
            guard normalizedLine.count >= 4 else {
                return nil
            }
            if containsJapaneseCharacter(text: line) {
                return "\(place): 日本語の文字が入った行「\(line)」"
            }
            return isContained(line: normalizedLine, corpus: chatCorpus) ? nil : "\(place): チャットの発言に無い行「\(line)」"
        }
    }
    return result.translatedMessageTexts.flatMap { batch in
        batch.texts.flatMap { lineViolations(originalText: $0, seconds: batch.seconds, place: "\(batch.seconds) 秒の翻訳") }
    }
        + result.replyInputMessages.flatMap { input in
            input.messages.flatMap { lineViolations(originalText: $0.text, seconds: input.seconds, place: "\(input.seconds) 秒の返信案の入力") }
        }
        + zip(steps, result.latestReadings).flatMap { step, latestReading -> [String] in
            guard let latestReading else {
                return []
            }
            let originalTexts = latestReading.messages.map { normalizedForComparison(text: $0.originalText) }
            // 同じ文の発言が画面に 2 つある場面は作っていないため、どの発言も読み取り結果に 1 回までしか出ない
            return latestReading.messages.flatMap { lineViolations(originalText: $0.originalText, seconds: step.seconds, place: "\(step.seconds) 秒の読み取り結果") }
                + Set(step.screen.messages.map(\.text)).filter { messageText in
                    // 10 文字に 1 文字 (最低 1 文字) までの違いを、同じ発言として数える。行を探す時の幅 (isContained の 5 文字に 1 文字) より狭くする:
                    // 発言の全体で比べるため文字数が多く、広い幅だと、書き出しが同じ別の発言を同じ発言と数えるため
                    originalTexts.filter {
                        minimumEditDistanceToSubstring(pattern: normalizedForComparison(text: messageText), text: $0) <= max(1, messageText.count / 10)
                    }.count > 1
                }.sorted().map { "\(step.seconds) 秒の読み取り結果: \(closedLoopDuplicatedMessageViolationMark)「\($0)」" }
        }
}

/// 通しの再現を流して結果を返す。環境変数 POPPO_CLOSED_LOOP_FRAMES_DIR がある時は、その下の場面ごとのフォルダに各段の画面の画像を書き出す
/// (xcodebuild には TEST_RUNNER_POPPO_CLOSED_LOOP_FRAMES_DIR で渡す)
private func closedLoopSessionResult(sessionCase: ClosedLoopSessionCase) async throws -> (steps: [ClosedLoopStep], result: ClosedLoopSessionResult) {
    let steps = closedLoopSteps(kind: sessionCase.kind, layout: sessionCase.layout, isDarkMode: sessionCase.isDarkMode)
    return (
        steps,
        try await runClosedLoopSession(
            steps: steps,
            translationRequestMode: sessionCase.translationRequestMode,
            languageServices: closedLoopLanguageServices,
            latestReadingFileURL: FileManager.default.temporaryDirectory.appending(path: "closed-loop-\(UUID().uuidString).json"),
            startedAt: Date(),
            frameDirectoryURL: ProcessInfo.processInfo.environment["POPPO_CLOSED_LOOP_FRAMES_DIR"].map {
                URL(filePath: $0).appending(path: sessionCase.testDescription)
            }
        )
    )
}

/// 画面の形と外観の組。全員の発言が左に並ぶ形は明るい外観と暗い外観、吹き出しの形は暗い外観 (owner の端末の外観) で流す
private nonisolated let closedLoopAppearances: [(layout: ClosedLoopChatLayout, isDarkMode: Bool)] = [(.thread, false), (.thread, true), (.bubble, true)]

/// 「返信を書く」を押す段: すべての段 (読み取りを最も多くの画面で確かめる) / Poppo のキーボードが出きった段だけ (利用者が実際に押せる時)
private nonisolated let closedLoopTranslationRequestModes: [ClosedLoopTranslationRequestMode] = [.everyStep, .whilePoppoKeyboardShown]

/// kinds の場面ごとの、確かめる画面の形・外観・「返信を書く」を押す段の組を返す。
/// 環境変数 POPPO_CLOSED_LOOP_ALL_CASES がある時 (xcodebuild には TEST_RUNNER_POPPO_CLOSED_LOOP_ALL_CASES=1 で渡す) は、すべての組 (場面ごとに 6 つ) を返す。
/// 無い時は、3 つの場面 (キーボードを出して置く・返信案を入れて送る・システムの英語のキーボードで自分で打つ) の 1 つの組
/// (全員の発言が左に並ぶ明るい画面で、すべての段で押す。返信案を入れて送る場面だけ、Poppo のキーボードが出きった段で押す) だけを返す:
/// 画面を描いて文字を読むため、GitHub Actions の runner (仮想マシン) では 1 つの組に 40〜80 秒かかる (2026-12-10 の実測で、場面ごとに 2 つの組・18 の組に
/// 834 秒かかり、`make test` が job の制限時間の 45 分を超えた。https://github.com/bannzai/poppo/actions/runs/48586393027 )。
/// マージの前に毎回流す `make test` では、直した不具合が戻っていないことだけを 3 つの組で見る。
/// 読み取り・キーボードの表示・翻訳の頼みの扱いを変えた時は、仮想マシンでない Mac の simulator ですべての組を流す
/// (合図の届き方で組を分けていた時の 81 の組に 1550 秒。今の 48 の組では測っていない)
private nonisolated func closedLoopSessionCases(kinds: [ClosedLoopSessionKind]) -> [ClosedLoopSessionCase] {
    ProcessInfo.processInfo.environment["POPPO_CLOSED_LOOP_ALL_CASES"] != nil
        ? kinds.flatMap { kind in
            closedLoopAppearances.flatMap { appearance in
                closedLoopTranslationRequestModes.map {
                    ClosedLoopSessionCase(kind: kind, layout: appearance.layout, isDarkMode: appearance.isDarkMode, translationRequestMode: $0)
                }
            }
        }
        : kinds.filter { [.idleKeyboard, .replyFlow, .typeWithSystemQwerty].contains($0) }
            .map {
                ClosedLoopSessionCase(kind: $0, layout: .thread, isDarkMode: false, translationRequestMode: $0 == .replyFlow ? .whilePoppoKeyboardShown : .everyStep)
            }
}

/// 読み取り結果に同じ発言が 2 回出た時の、守られなかったことの文に入れる印。同じ発言が 2 回出ることが分かっている組で、ほかの守られなかったことと分けるために使う
private nonisolated let closedLoopDuplicatedMessageViolationMark = "同じ発言が 2 回出ている"

/// 選ばれた 2 枚の画面を 1 つにまとめた読み取り結果に、同じ発言が 2 回出ることが分かっている組か。
/// 暗い吹き出しの画面で、返信を送った後と、システムのキーボードから Poppo のキーボードへ切り替えた後の 2 枚は、重なった 2 つの発言のうち 1 つしか同じ発言と読めず、
/// 重ねずに並べる (重なっていない 2 枚の画面を、同じ短い発言 1 つで重ねて別の発言を消さないことを選んだため。owner の決定: 2026-12-15。
/// 実測: Devin の macOS セッションで、54 組のうちこの 4 組だけに同じ発言が 2 回出た)
private nonisolated func closedLoopHasKnownDuplicatedMessages(sessionCase: ClosedLoopSessionCase) -> Bool {
    sessionCase.layout == .bubble && sessionCase.isDarkMode && [.replyFlow, .systemKanaThenPoppo].contains(sessionCase.kind)
}

/// どの場面・画面の形・「返信を書く」を押す段でも、キーボードに出した文と入力欄の文が翻訳・返信案の入力・読み取り結果に入らず、同じ発言が二重に読まれないこと
/// (同じ発言が 2 回出ることが分かっている組は、2 回出ることを分かっている不具合として扱う)。
/// 「返信を書く」を押していない段では、読み取り結果が前の段のまま入れ替わらないこと。
/// 10 分で打ち切る: 1 つの場面は 30 枚前後の画面を描いて文字を読む (1 枚あたり数秒まで) ため
@Test(.timeLimit(.minutes(10)), arguments: closedLoopSessionCases(kinds: ClosedLoopSessionKind.allCases))
func closedLoopSessionKeepsKeyboardAndInputTextsOutOfReading(sessionCase: ClosedLoopSessionCase) async throws {
    let (steps, result) = try await closedLoopSessionResult(sessionCase: sessionCase)
    let violations = closedLoopViolations(result: result, steps: steps)
    // 場面ごとの結果を、テストの出力から読めるようにする (どの場面で何が起きたかを、失敗の一覧と別に見るため)
    print(
        "CLOSED_LOOP_RESULT case=\(sessionCase.testDescription) violations=\(violations.count) translationBatches=\(result.translatedMessageTexts.count)"
            + " lastReadingMessages=\(result.latestReadings.last??.messages.count ?? -1)"
    )
    for violation in violations.prefix(12) {
        print("CLOSED_LOOP_VIOLATION case=\(sessionCase.testDescription) \(violation)")
    }
    let duplicatedMessageViolations = violations.filter { $0.contains(closedLoopDuplicatedMessageViolationMark) }
    #expect(
        violations.count == duplicatedMessageViolations.count,
        "\(violations.count) 件: \(violations.filter { !$0.contains(closedLoopDuplicatedMessageViolationMark) }.prefix(5).joined(separator: " / "))"
    )
    withKnownIssue("選ばれた 2 枚の画面の重なりを同じ発言 1 つでは決めないため、同じ発言が 2 回並ぶ") {
        #expect(duplicatedMessageViolations.isEmpty, "\(duplicatedMessageViolations.count) 件: \(duplicatedMessageViolations.prefix(5).joined(separator: " / "))")
    } when: {
        closedLoopHasKnownDuplicatedMessages(sessionCase: sessionCase)
    }
    for (index, step) in steps.enumerated() where !closedLoopRequestsTranslation(step: step, mode: sessionCase.translationRequestMode) {
        #expect(
            // 読み取り結果は読んだ時刻を持ち、段ごとに時刻が違うため、時刻が同じなら同じ読み取り結果
            result.latestReadings[index]?.capturedAt == (index == 0 ? nil : result.latestReadings[index - 1]?.capturedAt),
            "\(step.seconds) 秒: 「返信を書く」を押していないのに読み取り結果が入れ替わった"
        )
    }
    // 押す段を決める関数 (closedLoopRequestsTranslation) を使わずに、押した時にだけ読むことを確かめる: 返信する場面は 8 秒でキーボードが出きるため、
    // 出きった段でだけ押す時は、6 秒 (キーボードが出てくる途中) までは読み取り結果が無く、8 秒で初めてできる
    if sessionCase.kind == .replyFlow, sessionCase.translationRequestMode == .whilePoppoKeyboardShown {
        #expect(zip(steps, result.latestReadings).first { $0.1 != nil }?.0.seconds == 8)
    }
    guard let lastRequestedIndex = steps.lastIndex(where: { closedLoopRequestsTranslation(step: $0, mode: sessionCase.translationRequestMode) }) else {
        return
    }
    // 最初に押した段で、チャットの発言が読めていること (読めていない再現は、何も確かめていないため)
    #expect((result.latestReadings[try #require(steps.firstIndex { closedLoopRequestsTranslation(step: $0, mode: sessionCase.translationRequestMode) })]?.messages.count ?? 0) > 0)
    // Poppo のキーボードが出きった段で押した時は、キーボードが始めに見せる画面 (キーボードを出す前の画面。keyboardScreenNumberShownFirst) を読むため、
    // キーボードを出したまま届いた発言・送った発言は読み取り結果に入らない (キーボードの板に隠れて映らない)。その段では、最後の発言と、印でキーボードを除いた回数を確かめない
    guard steps[lastRequestedIndex].screen.keyboard != .poppo || steps[lastRequestedIndex].screen.keyboardVisibleFraction < 1 else {
        return
    }
    // 最後に押した段の画面の最後の発言が、その段の読み取り結果に入っていること。
    // 始めの 12 文字で比べる: この比べ方を決めた時の吹き出しの画面は、収まらない長い発言の終わりを「…」に縮めて出していたため (今は縮めずに、並びの上の端で切る)。1 文字までの違いを許す: isContained と同じ、5 文字に 1 文字 (最低 1 文字) の幅を 12 文字に当てた 2 文字より狭い側
    let lastMessageTextHead = String(normalizedForComparison(text: try #require(steps[lastRequestedIndex].screen.messages.last?.text)).prefix(12))
    #expect(
        minimumEditDistanceToSubstring(
            pattern: lastMessageTextHead,
            text: normalizedForComparison(text: (result.latestReadings[lastRequestedIndex]?.messages.map(\.originalText) ?? []).joined(separator: "\n"))
        ) <= 1,
        "最後の発言「\(lastMessageTextHead)」が最後の読み取り結果に無い"
    )
    // Poppo のキーボードが出きった段で 1 度も押していない場面では、印でキーボードを除いて読んだ回数が 0 であること
    if !steps.contains(where: {
        $0.screen.keyboard == .poppo && $0.screen.keyboardVisibleFraction >= 1 && closedLoopRequestsTranslation(step: $0, mode: sessionCase.translationRequestMode)
    }) {
        #expect(result.diagnostics?.reading.keyboardAreaExcludedCount == 0)
    }
}

/// チャットが変わらないままキーボードを出している間は、「返信を書く」を押し直しても、読み取り結果が変わらないこと
/// (キーボードに出した訳文を読み直して、押すたびに中身が入れ替わる繰り返しが無い)。
/// キーボードが出きった後 (8 秒) からは、キーボードが始めに見せる画面 (キーボードを出す前の画面) を読むため、出す前の読み取りと同じとは限らない (出す前は、その時の映像を読む)。
/// その次の映像 (10 秒) からは、翻訳に渡る原文と読み取り結果が 10 秒の時のまま変わらないことを確かめる
@Test(.timeLimit(.minutes(10)), arguments: closedLoopSessionCases(kinds: [.idleKeyboard]))
func closedLoopIdleKeyboardKeepsReadingUnchanged(sessionCase: ClosedLoopSessionCase) async throws {
    let (steps, result) = try await closedLoopSessionResult(sessionCase: sessionCase)
    // どの場面も 10 秒の段を持つ (closedLoopSteps(kind:layout:isDarkMode:))。無い時は範囲の外を読んで落ちる
    let settledReading = try #require(result.latestReadings[steps.firstIndex { $0.seconds >= 10 } ?? steps.count])
    let changedBatchesAfterSettled = result.translatedMessageTexts.filter { $0.seconds > 10 && $0.texts != settledReading.messages.map(\.originalText) }
    print(
        "CLOSED_LOOP_IDLE case=\(sessionCase.testDescription) changedBatchesAfterSettled=\(changedBatchesAfterSettled.count)"
            + " messagesSettled=\(settledReading.messages.count) messagesLast=\(result.latestReadings.last??.messages.count ?? -1)"
    )
    #expect(
        changedBatchesAfterSettled.isEmpty,
        "キーボードが出きった後に、違う原文を \(changedBatchesAfterSettled.count) 回翻訳した: \(changedBatchesAfterSettled.prefix(3).map(\.texts))"
    )
    #expect(!settledReading.messages.isEmpty)
    for (step, latestReading) in zip(steps, result.latestReadings) where step.seconds > 10 {
        #expect(latestReading?.messages == settledReading.messages, "\(step.seconds) 秒の読み取り結果が、キーボードが出きった後の読み取り結果と違う")
    }
}
