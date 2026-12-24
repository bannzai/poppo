import Foundation
import NaturalLanguage

/// 画面の取り込みの間に訳した発言の原文と訳文の控え。次の画面で同じ原文 (文字が完全に同じもの) を訳し直さずに使い回すために持つ。
/// 取り込みの間だけメモリに持ち、ファイルに保存しない
nonisolated struct RememberedTranslations: Equatable {
    /// 控えた訳文を作った時の、翻訳を作る方法と返信案を作るモデル。これと違う選択で訳す時は控えを使わない
    let readingSelection: ChatReadingSelection
    /// 控えた訳文を作った時の、訳す先の言語。これと違う言語へ訳す時は控えを使わない
    let targetLanguage: Locale.Language
    /// 原文ごとの訳文
    var translatedTexts: [String: String] = [:]
    /// 取り込みの間に、発言として訳文と一緒に出した原文。最後に出したのが新しいものほど後ろに並び、同じ原文は 1 つだけ持つ。
    /// translatedTexts のキーを全部含む。translatedTexts に無い原文は、訳せずに原文のまま出したもの
    var originalTextsByRecency: [String] = []
}

/// 取り込みの間に控えておく原文 (訳せなかった原文を含む) の数の上限。超えた時は、最後に出したのが古い原文から捨てる。
// 200: 1 つの画面に映る発言は、試すケースの録画 (PoppoTests/CaptureVideoSamples/capture-video-samples.json) で多くて 10 前後のため、
// 20 画面ぶんほど遡ってスクロールしても使い回せる。1 つの発言の原文と訳文は数百バイトで、200 組でも数十〜数百 KB にとどまり、
// 背面で動く本体アプリのメモリを圧迫しない (owner の「メモリに乗る量には限界がある」への上限。https://github.com/bannzai/poppo/issues/126 )
nonisolated let rememberedTranslationLimit = 200

/// 原文 (texts) の訳文を texts と同じ順で返す。控え (rememberedTranslations) に訳文がある原文はその訳文を使い回し、訳文が無い原文だけを
/// 重ねずに 1 回 translate に渡す (全部の訳文が控えにある時は translate を呼ばない)。
/// texts の原文を、最後に出したものとして控えに足し、控えが limit を超えた分は最後に出したのが古い原文から捨てる。
/// translate は、渡した原文の訳文を同じ順・同じ数で返す。訳せなかった原文は nil にする。nil の原文は、原文のまま訳文として返し、控えには訳文を付けずに足す
/// (次に映った時も translate に渡り、ほかの発言から言語を判定できた時に訳し直せるようにするため)。
/// translate が返した訳文の数が渡した原文の数と合わない時は、控えを変えずに ChatReadingError.incompleteTranslation を投げる。
/// translate が投げたエラーはそのまま投げ、その時も控えを変えない
func translateReusingRememberedTranslations(
    texts: [String],
    rememberedTranslations: inout RememberedTranslations,
    limit: Int,
    translate: @MainActor ([String]) async throws -> [String?]
) async throws -> [String] {
    let untranslatedTexts = texts.reduce(into: [String]()) { untranslatedTexts, text in
        if rememberedTranslations.translatedTexts[text] == nil, !untranslatedTexts.contains(text) {
            untranslatedTexts.append(text)
        }
    }
    let newTranslatedTexts = untranslatedTexts.isEmpty ? [] : try await translate(untranslatedTexts)
    guard newTranslatedTexts.count == untranslatedTexts.count else {
        throw ChatReadingError.incompleteTranslation
    }
    let translatedTexts = zip(untranslatedTexts, newTranslatedTexts).reduce(into: rememberedTranslations.translatedTexts) { $0[$1.0] = $1.1 }
    let usedOriginalTexts = texts.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
    let originalTextsByRecency = Array((rememberedTranslations.originalTextsByRecency.filter { !usedOriginalTexts.contains($0) } + usedOriginalTexts).suffix(limit))
    rememberedTranslations.originalTextsByRecency = originalTextsByRecency
    rememberedTranslations.translatedTexts = translatedTexts.filter { originalTextsByRecency.contains($0.key) }
    // 控えから捨てた原文も、この画面の訳文は控える前の translatedTexts から返す (1 つの画面の発言が limit より多い時に、訳文が欠けないため)。
    // translatedTexts に無いのは、translate が訳せなかった原文
    return texts.map { translatedTexts[$0] ?? $0 }
}

/// 新しい発言だけから別の言語と判定した時に、画面の発言の全部から判定した言語で書かれている見込みもあるとみなす、その言語の確からしさの下限。
// 0.01: 2026-12-23 に Mac の NLLanguageRecognizer で測った、会話と同じ言語の短い発言を間違えて判定した時の、会話の言語の確からしさ (英語の会話の「See ya」は 0.073、「ok」は 0.066、
// フランス語の会話の「Super」は 0.035) より低く、フランス語の会話の中の英語の発言のフランス語の確からしさ (「Good morning」は 0.006、「Sounds good」は 0.002) より高い値
nonisolated let plausibleLanguageConfidence = 0.01

/// 新しい発言だけから判定した言語で書かれているとみなし、まずその言語で訳す、判定の確からしさの下限。
// 0.9: 2026-12-23 に Mac の NLLanguageRecognizer で測った、会話と同じ言語の短い発言を間違えた判定 (英語の会話の「See ya」は 0.859、「ok」は 0.291) より高く、
// 別の言語で書かれた文の判定 (英語の「Where are you now?」は 0.952、スペイン語の「¿Dónde estás?」は 0.931) より低い値。
// 画面の発言の全部の判定は、発言が 4 つあると、別の言語の文が混ざっても会話の言語で 0.997 以上になり、2 つの判定の比較だけでは文と短い発言を分けられない。
// 0.9 以上で間違える短い発言もある (フランス語の「Non」は 0.929 でイタリア語) ため、その言語が端末で使えない時は、plausibleLanguageConfidence で画面の全部の言語の見込みを見る
nonisolated let certainLanguageConfidence = 0.9

/// 2 語以上ある発言を、判定した言語で書かれた語句とみなす、判定の確からしさの下限。画面の全部から判定した言語の見込みがほとんど無い時にだけ使う。
// 0.75: 2026-12-24 に Mac の NLLanguageRecognizer で、6 つの言語の会話の 2 語以上の砕けた短い返事 236 個を測り、会話の言語の見込みが 0.01 未満で確からしさが 0.9 未満になった
// 間違いのうち最も高いもの (英語の「u ok?」の 0.714) より高く、別の言語で書かれた語句の判定 (フランス語の「Pas mal」は 0.767、英語の「See you tomorrow」は 0.789) より低い値
nonisolated let phraseLanguageConfidence = 0.75

/// 文の組 (texts) が language で書かれた語句らしいか。language の確からしさが phraseLanguageConfidence 以上で、文字を含む語が 2 つ以上ある文が 1 つでもある時に true を返す。
/// 1 語だけの返事は、別の言語と間違えた判定でも確からしさが高い (英語の「np」は 0.794 でポーランド語) ため、文が何個あっても false にする
nonisolated func isLikelyPhrase(texts: [String], language: Locale.Language) -> Bool {
    languageConfidence(texts: texts, language: language) >= phraseLanguageConfidence
        && texts.contains { text in
            let tokenizer = NLTokenizer(unit: .word)
            tokenizer.string = text
            return tokenizer.tokens(for: text.startIndex..<text.endIndex).filter { text[$0].contains(where: \.isLetter) }.count >= 2
        }
}

/// 画面の発言の全部 (screenTexts) から判定した言語 (screenLanguage) が、新しい発言 (newTexts) だけから判定した言語 (newLanguage) と違い、
/// その判定が newLanguage の判定より確かか。screenLanguage が nil (判定できない) の時は false を返す
nonisolated func isScreenLanguageMoreCertain(
    newTexts: [String], newLanguage: Locale.Language, screenTexts: [String], screenLanguage: Locale.Language?
) -> Bool {
    guard let screenLanguage, screenLanguage != newLanguage else {
        return false
    }
    return languageConfidence(texts: screenTexts, language: screenLanguage) > languageConfidence(texts: newTexts, language: newLanguage)
}

/// 画面の発言の原文 (screenTexts) のうち、控えに訳文が無い原文 (untranslatedTexts。screenTexts の一部で、重ならない) の targetLanguage への訳文を、
/// untranslatedTexts と同じ順で返す。訳せなかった原文は nil にする。
/// hasPreviouslyShownText は、同じ取り込みの前の画面で出した原文 (原文のまま出したものを含む) が screenTexts にあるか:
/// - hasPreviouslyShownText が false の時と、untranslatedTexts だけで原文の言語を判定でき、下の「間違えている見込み」に当たらない時は、untranslatedTexts だけを translate に渡す。translate が投げたエラーは、下の訳し直しに当たる時を除いてそのまま投げる
/// - 「間違えている見込み」は、画面の発言の全部からはより確かに別の言語と判定でき (isScreenLanguageMoreCertain)、untranslatedTexts だけで見てもその言語の確からしさが plausibleLanguageConfidence 以上あり、untranslatedTexts だけからの判定の確からしさが certainLanguageConfidence 未満のこと (英語の会話に「ok」が増えた時等)
/// - 間違えている見込みに当たらずに translate に渡し、判定した言語が端末に無いか Translation が対応していないために失敗した時も、hasPreviouslyShownText が true で、画面の発言の全部からはより確かに別の言語と判定でき、
///   untranslatedTexts だけで見てもその別の言語の確からしさが plausibleLanguageConfidence 以上か、untranslatedTexts だけからの判定の確からしさが certainLanguageConfidence 未満で、判定した言語の語句らしくもない (isLikelyPhrase が false) 時は、
///   screenTexts を全部 translateScreenTexts に渡して訳し直す (フランス語の会話に増えた「ok」をポーランド語と判定した時等)。訳し直しも失敗した時は、translate が投げたエラーを投げる
/// - hasPreviouslyShownText が true で、untranslatedTexts がどれも targetLanguage で書かれている時は、どちらの翻訳も呼ばずにそのまま返す
/// - targetLanguage で書かれていない原文があり、untranslatedTexts だけでは判定できない (絵文字だけ等) か間違えている見込みで、画面の発言の全部からは判定できる時は、screenTexts を全部 translateScreenTexts に渡し、untranslatedTexts の訳文だけを返す
/// - 画面の発言の全部からも判定できない時と、translateScreenTexts が失敗した時 (短い発言だけの画面で言語を間違えて判定し、その言語が端末に入っていない等) は、
///   targetLanguage で書かれた原文はそのまま、ほかの原文は nil で返す。失敗にすると、前の画面では出せていた発言があるのに読み取りの全体が失敗するため。CancellationError だけはそのまま投げる
/// translate と translateScreenTexts は、渡した原文の訳文を同じ順・同じ数で返す処理
func translateNewTexts(
    untranslatedTexts: [String],
    screenTexts: [String],
    hasPreviouslyShownText: Bool,
    targetLanguage: Locale.Language,
    translate: @MainActor ([String]) async throws -> [String],
    translateScreenTexts: @MainActor ([String]) async throws -> [String]
) async throws -> [String?] {
    let foreignUntranslatedTexts = untranslatedTexts.filter { !isWritten(text: $0, language: targetLanguage) }
    let foreignScreenTexts = screenTexts.filter { !isWritten(text: $0, language: targetLanguage) }
    let untranslatedLanguage = detectSourceLanguage(texts: foreignUntranslatedTexts, targetLanguage: targetLanguage)
    let screenLanguage = detectSourceLanguage(texts: foreignScreenTexts, targetLanguage: targetLanguage)
    let isScreenLanguagePreferred =
        hasPreviouslyShownText
        && untranslatedLanguage.map {
            isScreenLanguageMoreCertain(newTexts: foreignUntranslatedTexts, newLanguage: $0, screenTexts: foreignScreenTexts, screenLanguage: screenLanguage)
        } == true
    let isScreenLanguagePlausible =
        screenLanguage.map { languageConfidence(texts: foreignUntranslatedTexts, language: $0) >= plausibleLanguageConfidence } == true
    let isNewLanguageCertain =
        untranslatedLanguage.map { languageConfidence(texts: foreignUntranslatedTexts, language: $0) >= certainLanguageConfidence } == true
    /// screenTexts を全部 translateScreenTexts に渡し、untranslatedTexts の訳文だけを同じ順で返す。translateScreenTexts が投げたエラーはそのまま投げる
    func translateWithScreenTexts() async throws -> [String?] {
        let translatedScreenTexts = Dictionary(zip(screenTexts, try await translateScreenTexts(screenTexts)), uniquingKeysWith: { first, _ in first })
        return untranslatedTexts.map { translatedScreenTexts[$0] }
    }
    guard hasPreviouslyShownText, untranslatedLanguage == nil || (isScreenLanguagePreferred && isScreenLanguagePlausible && !isNewLanguageCertain) else {
        do {
            return try await translate(untranslatedTexts)
        } catch let error as ChatReadingError
            where isScreenLanguagePreferred
            && (isScreenLanguagePlausible
                || !(isNewLanguageCertain || untranslatedLanguage.map { isLikelyPhrase(texts: foreignUntranslatedTexts, language: $0) } == true))
            && isLanguageUnavailable(error: error)
        {
            do {
                return try await translateWithScreenTexts()
            } catch let cancellationError as CancellationError {
                throw cancellationError
            } catch _ {
                throw error
            }
        }
    }
    let textsWithoutTranslation = untranslatedTexts.map { isWritten(text: $0, language: targetLanguage) ? $0 : nil }
    guard textsWithoutTranslation.contains(nil), screenLanguage != nil else {
        return textsWithoutTranslation
    }
    do {
        return try await translateWithScreenTexts()
    } catch let error as CancellationError {
        throw error
    } catch {
        return textsWithoutTranslation
    }
}

/// 翻訳の失敗が、原文の言語のデータが端末に無いか、Translation がその言語の組に対応していないためのものか
nonisolated func isLanguageUnavailable(error: ChatReadingError) -> Bool {
    switch error {
    case .languageNotInstalled, .untranslatableLanguage: true
    default: false
    }
}
