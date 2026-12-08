import Foundation

/// 画面の取り込みの間に訳した発言の原文と訳文の控え。次の画面で同じ原文 (文字が完全に同じもの) を訳し直さずに使い回すために持つ。
/// 取り込みの間だけメモリに持ち、ファイルに保存しない
nonisolated struct RememberedTranslations: Equatable {
    /// 控えた訳文を作った時の、翻訳を作る方法と返信案を作るモデル。これと違う選択で訳す時は控えを使わない
    let readingSelection: ChatReadingSelection
    /// 控えた訳文を作った時の、訳す先の言語。これと違う言語へ訳す時は控えを使わない
    let targetLanguage: Locale.Language
    /// 原文ごとの訳文
    var translatedTexts: [String: String] = [:]
    /// 控えている原文。最後に使った (訳した・使い回した) のが新しいものほど後ろに並ぶ。translatedTexts のキーと同じ原文を 1 つずつ持つ
    var originalTextsByRecency: [String] = []
}

/// 取り込みの間に控えておく訳文の数の上限。超えた時は、最後に使ったのが古い原文から捨てる。
// 200: 1 つの画面に映る発言は、試すケースの録画 (PoppoTests/CaptureVideoSamples/capture-video-samples.json) で多くて 10 前後のため、
// 20 画面ぶんほど遡ってスクロールしても使い回せる。1 つの発言の原文と訳文は数百バイトで、200 組でも数十〜数百 KB にとどまり、
// 背面で動く本体アプリのメモリを圧迫しない (owner の「メモリに乗る量には限界がある」への上限。https://github.com/bannzai/poppo/issues/126 )
nonisolated let rememberedTranslationLimit = 200

/// 原文 (texts) の訳文を texts と同じ順で返す。控え (rememberedTranslations) にある原文は控えの訳文を使い回し、無い原文だけを
/// 重ねずに 1 回 translate に渡す (全部控えにある時は translate を呼ばない)。
/// 新しく訳した原文と使い回した原文を、最後に使ったものとして控えに足し、控えが limit を超えた分は最後に使ったのが古い原文から捨てる。
/// translate が返した訳文の数が渡した原文の数と合わない時は、控えを変えずに ChatReadingError.incompleteTranslation を投げる。
/// translate が投げたエラーはそのまま投げ、その時も控えを変えない
func translateReusingRememberedTranslations(
    texts: [String],
    rememberedTranslations: inout RememberedTranslations,
    limit: Int,
    translate: @MainActor ([String]) async throws -> [String]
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
    let translatedTexts = rememberedTranslations.translatedTexts.merging(zip(untranslatedTexts, newTranslatedTexts)) { _, new in new }
    let usedOriginalTexts = texts.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
    let originalTextsByRecency = Array((rememberedTranslations.originalTextsByRecency.filter { !usedOriginalTexts.contains($0) } + usedOriginalTexts).suffix(limit))
    rememberedTranslations.originalTextsByRecency = originalTextsByRecency
    rememberedTranslations.translatedTexts = translatedTexts.filter { originalTextsByRecency.contains($0.key) }
    // 控えから捨てた原文も、この画面の訳文は控える前の translatedTexts から返す (1 つの画面の発言が limit より多い時に、訳文が欠けないため)。
    // texts の原文はどれも、控えにあったか、今訳したかのどちらかで translatedTexts にある
    return texts.compactMap { translatedTexts[$0] }
}
