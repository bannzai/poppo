// 訳す文の組 (JSON。原文の言語 source と文の並び texts の組の並び) を、Mac の上の Apple の翻訳 (Translation) で訳し、原文をキー、訳文を値にした JSON を書く。
// iOS の simulator では Translation が訳さないため、訳文を重ねた画像を本物の訳文で確かめる時に、翻訳だけを Mac で行う
// (scripts/render-translation-overlay-with-mac-translation.sh が呼ぶ)。原文の言語は、本体アプリの処理が simulator で判定したものを使う。
// 使い方: swift scripts/translate-texts-on-mac.swift <訳す文の組の JSON> <訳す先の言語 (例: ja)> <書き出す JSON>
// 訳す言語のデータが Mac に入っていない組 (システム設定 > 一般 > 言語と地域 > 翻訳言語 で入れる) と、Translation が対応していない組は、
// 標準エラーに理由を書いて飛ばす (本体アプリでは、前者は言語を入れる案内、後者は訳せない言語の扱いになる)。1 つも訳せなかった時は exit 1
import Foundation
import Translation

/// コマンドの引数 (訳す文の組の JSON・訳す先の言語・書き出す JSON)
let arguments = CommandLine.arguments
guard arguments.count == 4 else {
    FileHandle.standardError.write(Data("usage: swift translate-texts-on-mac.swift <texts.json> <target language> <translations.json>\n".utf8))
    exit(2)
}
/// 訳す文の組 1 つ (PoppoTests の OverlayTextsToTranslate と同じ形)
struct TextsToTranslate: Decodable {
    /// 原文の言語 (例: "en")
    let source: String
    /// その言語から訳す文
    let texts: [String]
}

/// 訳す文の組 (引数の JSON から読む)
let groups = try JSONDecoder().decode([TextsToTranslate].self, from: Data(contentsOf: URL(fileURLWithPath: arguments[1])))
/// 訳せた文の、原文から訳文への対応
var translations: [String: String] = [:]
for group in groups {
    do {
        let responses = try await TranslationSession(installedSource: Locale.Language(identifier: group.source), target: Locale.Language(identifier: arguments[2]))
            .translations(from: group.texts.map { TranslationSession.Request(sourceText: $0) })
        for response in responses {
            translations[response.sourceText] = response.targetText
        }
        print("TRANSLATED \(group.source) -> \(arguments[2]): \(responses.count) 文")
    } catch {
        FileHandle.standardError.write(Data("SKIP \(group.source) -> \(arguments[2]) (\(group.texts.count) 文): \(error)\n".utf8))
    }
}
try JSONEncoder().encode(translations).write(to: URL(fileURLWithPath: arguments[3]))
exit(translations.isEmpty ? 1 : 0)
