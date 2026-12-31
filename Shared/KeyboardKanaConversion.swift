import Foundation
import KanaKanjiConverterModule

/// 読みの変換の候補 1 つ
nonisolated struct KeyboardKanaCandidate: Hashable, Sendable {
    /// 候補の文 (漢字かな交じりの文か、読みの続きを補った予測)
    let text: String
    /// 候補を作った読みの全体
    let reading: String
    /// 候補が読みの前の部分だけを変換したものの時に、変換されずに残る後ろの読み。読みの全体を変換した候補では空
    let remainingReading: String
}

/// 変換の辞書のディレクトリの場所を返す。bundleURL は、動いているプロセスの Bundle.main の場所。
/// 辞書 (約 35 MB) は、本体アプリとキーボード拡張に 2 つ入らないよう、キーボード拡張の中にだけ入れてある (辞書つきの product はキーボード拡張だけにつなぐ)。
/// 本体アプリでは、中に入っているキーボード拡張の辞書の場所を返す
nonisolated func keyboardKanaDictionaryURL(bundleURL: URL) -> URL {
    (bundleURL.pathExtension == "appex" ? bundleURL : bundleURL.appending(path: "PlugIns/PoppoKeyboard.appex"))
        // SwiftPM が付ける resource bundle の名前 (<package>_<target>.bundle)
        .appending(path: "AzooKeyKanaKanjiConverter_KanaKanjiConverterModuleWithDefaultDictionary.bundle/Dictionary", directoryHint: .isDirectory)
}

/// ひらがなの読みを、漢字かな交じりの候補に変換する。変換はメインスレッドの外で、頼まれた順に 1 つずつ行う。利用者が選んだ候補は覚えない
actor KeyboardKanaConverter {
    /// 辞書を読む変換器。日本語のキーを使わない間はメモリを使わないよう、最初に変換する時に作る
    private var converter: KanaKanjiConverter?

    /// reading の変換の候補を、出す順に返す。reading が空の時と、待つ間に呼び出し側の Task が取り消された時は空
    func candidates(reading: String) -> [KeyboardKanaCandidate] {
        if Task.isCancelled {
            return []
        }
        if reading.isEmpty {
            converter?.stopComposition()
            return []
        }
        let converter = converter ?? KanaKanjiConverter(dictionaryURL: keyboardKanaDictionaryURL(bundleURL: Bundle.main.bundleURL))
        self.converter = converter
        var composingText = ComposingText()
        composingText.insertAtCursorPosition(reading, inputStyle: .direct)
        return converter.requestCandidates(
            composingText,
            options: ConvertRequestOptions(
                requireJapanesePrediction: true,
                requireEnglishPrediction: false,
                keyboardLanguage: .ja_JP,
                learningType: .nothing,
                // 学習と利用者の辞書を使わないため、どちらのファイルも無い場所を渡す
                memoryDirectoryURL: FileManager.default.temporaryDirectory,
                sharedContainerURL: FileManager.default.temporaryDirectory,
                textReplacer: .empty,
                // 日付・メールアドレス・変換器の版の表示などの特別な候補は、返信の指示に要らないため出さない
                specialCandidateProviders: [],
                metadata: nil
            )
        ).mainResults.map { candidate in
            var remainingText = composingText
            remainingText.prefixComplete(composingCount: candidate.composingCount)
            return KeyboardKanaCandidate(text: candidate.text, reading: reading, remainingReading: remainingText.convertTarget)
        }
    }
}
