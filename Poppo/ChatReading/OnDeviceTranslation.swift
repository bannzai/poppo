import Foundation
import NaturalLanguage
import Translation

/// 利用者の言語 (訳す先の言語)。利用者が端末で選んだ言語の並び (Locale.preferredLanguages) を受け取り、その先頭の言語を返す。
/// アプリが対応している言語に関わらず、利用者が選んだ言語へ訳すために使う (Apple の文書: 「A list of the user’s preferred languages.」
/// https://developer.apple.com/documentation/foundation/locale/preferredlanguages )。並びが空の時は、アプリが動いている言語を返す
nonisolated func userLanguage(preferredLanguages: [String]) -> Locale.Language {
    // 並びが空の時の Locale.current.language: 訳す先を決められずに読み取りの全体を失敗にするより、
    // アプリの表示と同じ言語へ訳す方が利用者の期待に近いため
    preferredLanguages.first.map { Locale.Language(identifier: $0) } ?? Locale.current.language
}

/// 文の組を、端末内の Translation で targetLanguage に訳し、texts と同じ順・同じ数で返す。
/// targetLanguage で書かれた文 (利用者自身の発言など) は訳さず、そのまま返す。残りの文はどれも同じ言語で書かれている前提で、
/// 原文の言語を残りの文から判定する。
/// 訳す言語が端末に入っていない時は ChatReadingError.languageNotInstalled、訳す文が無い (どの文も targetLanguage で書かれている)・
/// 原文の言語を判定できない・Translation が対応していない組の時は ChatReadingError.untranslatableLanguage、
/// 訳文が一部しか返らなかった時は ChatReadingError.incompleteTranslation を投げる
@concurrent nonisolated func translateOnDevice(texts: [String], targetLanguage: Locale.Language) async throws -> [String] {
    try await translateForeignTexts(texts: texts, targetLanguage: targetLanguage) { foreignTexts, sourceLanguage in
        try await translateWithInstalledLanguages(texts: foreignTexts, sourceLanguage: sourceLanguage, targetLanguage: targetLanguage)
    }
}

/// 文の組のうち、targetLanguage で書かれていない文だけを translate で訳し、texts と同じ順・同じ数で返す。
/// targetLanguage で書かれた文はそのまま返す。translate には、訳す文 (元の順) と、その文から判定した原文の言語を渡す。
/// 訳す文が無い (どの文も targetLanguage で書かれている)・原文の言語を判定できない時は、translate を呼ばずに
/// ChatReadingError.untranslatableLanguage を投げる。translate が投げたエラーはそのまま投げる
nonisolated func translateForeignTexts(
    texts: [String],
    targetLanguage: Locale.Language,
    translate: (_ foreignTexts: [String], _ sourceLanguage: Locale.Language) async throws -> [String]
) async throws -> [String] {
    let foreignIndices = texts.indices.filter { !isWritten(text: texts[$0], language: targetLanguage) }
    guard let sourceLanguage = detectSourceLanguage(texts: foreignIndices.map { texts[$0] }, targetLanguage: targetLanguage) else {
        throw ChatReadingError.untranslatableLanguage
    }
    return replacingTexts(
        texts: texts,
        indices: foreignIndices,
        replacements: try await translate(foreignIndices.map { texts[$0] }, sourceLanguage)
    )
}

/// 同じ言語 (sourceLanguage) で書かれた文の組を、端末に入っている言語で targetLanguage に訳し、texts と同じ順・同じ数で返す。
/// 訳す言語が端末に入っていない時は ChatReadingError.languageNotInstalled、Translation が対応していない組の時は
/// ChatReadingError.untranslatableLanguage、訳文が一部しか返らなかった時は ChatReadingError.incompleteTranslation を投げる
@concurrent nonisolated func translateWithInstalledLanguages(
    texts: [String],
    sourceLanguage: Locale.Language,
    targetLanguage: Locale.Language
) async throws -> [String] {
    try await requireInstalledLanguages(
        status: LanguageAvailability().status(from: sourceLanguage, to: targetLanguage),
        source: sourceLanguage,
        target: targetLanguage
    )
    return try await orderedTargetTexts(
        responses: TranslationSession(installedSource: sourceLanguage, target: targetLanguage)
            .translations(from: translationRequests(texts: texts)),
        count: texts.count
    )
}

/// 訳す文の組から、Translation に渡す依頼の組を、文を渡した順に作る。
/// 返ってきた訳文と文の対応を取るため、文の位置 (0 始まり) を文字列にして clientIdentifier に入れる
nonisolated func translationRequests(texts: [String]) -> [TranslationSession.Request] {
    texts.enumerated().map { TranslationSession.Request(sourceText: $1, clientIdentifier: String($0)) }
}

/// 文が language で書かれているか。言語を判定できない文 (短すぎる文・数字だけの文など) は false を返す。
/// 文字の種類の違い (簡体字と繁体字など) は区別せず、言語が同じなら true を返す
nonisolated func isWritten(text: String, language: Locale.Language) -> Bool {
    language.languageCode != nil
        && NLLanguageRecognizer.dominantLanguage(for: text).flatMap { Locale.Language(identifier: $0.rawValue).languageCode }
            == language.languageCode
}

/// 1 つの文の言語の判定をそのまま使う、文字の数の下限。
/// 20: 短い文は別の言語と判定されることがある (例: 英語の "Hi" がカタルーニャ語と判定された。documents/DIRECTION.md の 2026-12-10 の行の実測)。
/// 1 つの文として言語が決まる長さの見積もり (測っていない)
nonisolated let detectedLanguageMinimumLength = 20

/// 1 つの文の言語の判定をそのまま使う、判定の確からしさ (NLLanguageRecognizer の languageHypotheses の値。0〜1) の下限。
/// 0.8: Mac の上で測った値 (2027-01-01) から。文になっている発言は 0.96〜1.00 (英語・フランス語・中国語)。発言した人の名前と日時の行は 0.15〜0.52 で、
/// 別の言語 (ポーランド語・インドネシア語・ハンガリー語) と判定された。チャンネルの名前の行は 0.45〜0.47
nonisolated let detectedLanguageMinimumConfidence = 0.8

/// 1 語だけで言語の判定が変わるかを確かめる文の、語の数の上限 (この数以上の文は確かめない)。
/// 20: Mac の上で測った値 (2027-01-01、macOS 27.0) から。英語の文の後ろに崩れた語 (例: "^ělE") を 1 つ足した 78 組で、ほかの言語と 0.8 以上で判定された文は、
/// 語が 19 の時まであり、20 と 21 の時は無かった。確かめる時間は語の数とともに延びる (20 語の文で約 25 ミリ秒)
nonisolated let singleWordLanguageDetectionWordLimit = 20

/// 文 (text) が language と判定されたのが、1 つの語だけによるものか (空白で区切った語のうち、ASCII でも、ふつうの文で使う記号 (曲がった引用符・三点リーダー・ダッシュ・中黒と、絵文字や ™ など) でもない文字を含み、ラテン文字のほかの文字体系の字を含まないどれか 1 つを除くと、ほかの言語と判定されるか、判定できなくなる)。
/// 文字の読み取りが崩れた行は、崩れた 1 語の記号やアクセントのある字だけで、別の言語とはっきり判定されることがある
/// (入力欄の「# release-notes へ送信」を読み違えた "# release-notes ^¿lE" は、スペイン語の確からしさが 0.956。https://github.com/bannzai/poppo/issues/307 )。
/// ASCII の文字とふつうの文で使う記号だけの語は除かない: 英語の発言でも、ふつうの 1 語を除くと判定が変わることがある
/// ("Hi all, I just shipped a tiny film editor." と "It’s a tiny film editor…" がそうで、当てにできない文に入れると、名前や URL の行と混ざった組の言語を決められない)。
/// ラテン文字のほかの文字体系の字 (漢字・キリル文字など) を含む語も除かない: 英語の語が混ざった中国語の発言 ("会议改到明天下午三点请大家 release-notes") のように、
/// 1 つの語だけがその言語で書かれていることがあり、読み違えて出来た語は、測った見本ではラテン文字の字と記号だった。
/// 語の数が singleWordLanguageDetectionWordLimit 以上の文は false
nonisolated func isLanguageDetectedFromSingleWord(text: String, language: Locale.Language) -> Bool {
    let words = text.split(whereSeparator: \.isWhitespace)
    return words.count < singleWordLanguageDetectionWordLimit
        && words.indices.contains { wordIndex in
            words[wordIndex].contains(/[^\p{ASCII}\p{S}‘’“”…–—•·・]/) && !words[wordIndex].contains(/[\p{L}--\p{Script=Latin}]/)
                && dominantLanguage(text: (words[..<wordIndex] + words[(wordIndex + 1)...]).joined(separator: " ")) != language
        }
}

/// 文 (text) が書かれている言語を返す。判定を当てにできない文 (detectedLanguageMinimumLength より短い・判定の確からしさが
/// detectedLanguageMinimumConfidence より低い: 名前・日時・URL・記号の多い行など・1 つの語だけで判定が決まっている: isLanguageDetectedFromSingleWord) と、判定できない文は nil
nonisolated func confidentlyDetectedLanguage(text: String) -> Locale.Language? {
    dominantLanguage(text: text).flatMap {
        text.count >= detectedLanguageMinimumLength && languageConfidence(texts: [text], language: $0) >= detectedLanguageMinimumConfidence
            && !isLanguageDetectedFromSingleWord(text: text, language: $0) ? $0 : nil
    }
}

/// 訳す文の組が書かれている言語 (原文の言語) を、文から判定して返す。決める順は次のとおり:
/// 1. 1 つの語だけで判定が決まっている文 (isLanguageDetectedFromSingleWord) のほかをつないだ判定の確からしさが detectedLanguageMinimumConfidence 以上なら、その言語
///    (短い英語の発言が並ぶ組は、読み違えた "# release-notes ^¿lE" の 1 行が混ざるだけで、全体がスペイン語と判定されるため)
/// 2. 文をつないだ全体の判定の確からしさが detectedLanguageMinimumConfidence 以上なら、その言語 (短い発言が並ぶ組は、1 つずつは当てにできなくても、全体なら決まる)
/// 3. 判定を当てにできる文 (confidentlyDetectedLanguage) があれば、その文の文字の数の合計がいちばん多い言語
/// 4. どれも無ければ、つないだ全体の判定 (確からしさが低くても使う)
/// 1 で決まらない時に外した文も入れて決めるのは、名前と時刻のほかには、アクセントのある字を含む短い発言 (例: "Deploy terminé, merci !") しか無い組があるため。
/// 全体の確からしさが低い時に 3 を先に見るのは、名前・日時・URL・アプリの名前の行が混ざった組で、全体の判定が発言の言語と別の言語になることがあったため
/// (実機の Discord の画面で、英語の発言 1 つと、名前・URL・リンクの題の行の組が、ノルウェー語と判定され、Translation が対応していないため訳せなかった。
/// 2027-01-01 に、その画面の画像を本体アプリと同じ処理に通して確かめた)。
/// 文が無い・言語を判定できない・判定した言語が targetLanguage と同じ (訳す必要が無い) 時は nil を返す
nonisolated func detectSourceLanguage(texts: [String], targetLanguage: Locale.Language) -> Locale.Language? {
    (confidentlyDetectedLanguageOfJoinedTexts(
        texts: texts.filter { text in
            // false: 言語を判定できない文 (数字・記号だけの行) は、1 つの語だけで判定が決まった文ではないため、外さない
            !(dominantLanguage(text: text).map { isLanguageDetectedFromSingleWord(text: text, language: $0) } ?? false)
        })
        ?? confidentlyDetectedLanguageOfJoinedTexts(texts: texts)
        ?? mostWrittenConfidentlyDetectedLanguage(texts: texts)
        ?? dominantLanguage(text: texts.joined(separator: "\n")))
        .flatMap { $0.languageCode == targetLanguage.languageCode ? nil : $0 }
}

/// 文 (text) の言語の判定でいちばん確からしい言語を、確からしさに関わらず返す。判定できない文は nil
nonisolated func dominantLanguage(text: String) -> Locale.Language? {
    NLLanguageRecognizer.dominantLanguage(for: text).map { Locale.Language(identifier: $0.rawValue) }
}

/// 文の組 (texts) をつないだ全体の言語を返す。判定できない時と、確からしさが detectedLanguageMinimumConfidence より低い時は nil
nonisolated func confidentlyDetectedLanguageOfJoinedTexts(texts: [String]) -> Locale.Language? {
    dominantLanguage(text: texts.joined(separator: "\n"))
        .flatMap { languageConfidence(texts: texts, language: $0) >= detectedLanguageMinimumConfidence ? $0 : nil }
}

/// 文の組のうち、判定を当てにできる文 (confidentlyDetectedLanguage) の言語を、その言語の文の文字の数の合計がいちばん多いものに決めて返す。
/// 文字の数の合計が同じ言語がある時は、言語の識別子 (maximalIdentifier) の辞書の順で先のものにする (文の並びや実行ごとに結果が変わらないようにする)。
/// 当てにできる文が 1 つも無い時は nil
nonisolated func mostWrittenConfidentlyDetectedLanguage(texts: [String]) -> Locale.Language? {
    texts.reduce(into: [String: (language: Locale.Language, characterCount: Int)]()) { characterCounts, text in
        guard let language = confidentlyDetectedLanguage(text: text) else {
            return
        }
        // default の 0: その言語の最初の文は、文字の数を 0 から数え始める
        characterCounts[language.maximalIdentifier, default: (language, 0)].characterCount += text.count
    }
    .values
    .max { ($0.characterCount, $1.language.maximalIdentifier) < ($1.characterCount, $0.language.maximalIdentifier) }?
    .language
}

/// 文の組が language で書かれていることの確からしさ (0〜1) を返す。language が判定の候補に無い時は 0 を返す
nonisolated func languageConfidence(texts: [String], language: Locale.Language) -> Double {
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(texts.joined(separator: "\n"))
    // Int(Int32.max): 候補の数を絞ると、確からしさが低い language が候補から落ちるため、全部の候補を受け取る
    return recognizer.languageHypotheses(withMaximum: Int(Int32.max))
        .first { Locale.Language(identifier: $0.key.rawValue) == language }?.value ?? 0
}

/// texts のうち indices の位置の文を、同じ順に並んだ replacements の文に置き換えて返す。ほかの位置の文はそのまま返す
nonisolated func replacingTexts(texts: [String], indices: [Int], replacements: [String]) -> [String] {
    zip(indices, replacements).reduce(into: texts) { replacedTexts, replacement in
        replacedTexts[replacement.0] = replacement.1
    }
}

/// 訳す言語の組が、端末で訳せる状態 (言語が入っている) かを確かめる。訳せる状態なら何も返さずに戻る。
/// 対応しているが言語が入っていない時は、その言語の組を持った ChatReadingError.languageNotInstalled を、
/// Translation が対応していない組の時は ChatReadingError.untranslatableLanguage を投げる
nonisolated func requireInstalledLanguages(
    status: LanguageAvailability.Status,
    source: Locale.Language,
    target: Locale.Language
) throws {
    switch status {
    case .installed:
        return
    case .supported:
        throw ChatReadingError.languageNotInstalled(source: source, target: target)
    case .unsupported:
        throw ChatReadingError.untranslatableLanguage
    @unknown default:
        throw ChatReadingError.untranslatableLanguage
    }
}

/// Translation が返した訳文を、訳す時に渡した文の順に count 個並べて返す。
/// 訳文と渡した文の対応は、返ってきた順に頼らず clientIdentifier (渡した文の位置を文字列にしたもの) で取る。
/// どれかの位置の訳文が無い時は ChatReadingError.incompleteTranslation を投げる
nonisolated func orderedTargetTexts(responses: [TranslationSession.Response], count: Int) throws -> [String] {
    try (0..<count).map { index in
        guard let response = responses.first(where: { $0.clientIdentifier == String(index) }) else {
            throw ChatReadingError.incompleteTranslation
        }
        return response.targetText
    }
}
