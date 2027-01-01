// 訳す文の組 (JSON。原文の言語 source と文の並び texts の組の並び) を、Mac の上の Apple の翻訳 (Translation) で訳し、原文をキー、訳文を値にした JSON を書く。
// iOS の simulator では Translation が訳さないため、訳文を重ねた画像を本物の訳文で確かめる時に、翻訳だけを Mac で行う
// (scripts/render-translation-overlay-with-mac-translation.sh が呼ぶ)。原文の言語は、本体アプリの処理が simulator で判定したものを使う。
// 使い方: swiftc scripts/translate-texts-on-mac.swift -o <実行ファイル> でコンパイルし、<実行ファイル> <訳す文の組の JSON> <訳す先の言語 (例: ja)> <書き出す JSON>
// (`swift <このファイル>` でそのまま流すと、Translation が、コンパイルした実行ファイルと違う返り方をする。scripts/render-translation-overlay-with-mac-translation.sh の説明)
// 訳す言語のデータが Mac に入っていない組 (システム設定 > 一般 > 言語と地域 > 翻訳言語 で入れる) と、Translation が対応していない組は、
// 標準エラーに理由を書いて飛ばす (本体アプリでは、前者は言語を入れる案内、後者は訳せない言語の扱いになる)。
// 言語のデータが入っている組の翻訳が失敗した時は、訳文の JSON を書かずに終わる (本体アプリは、組の翻訳が思わぬ失敗をした時に画像を作らないため、一部だけ訳した画像を作らない)。
// 終わり方: 1 つ以上訳せた時は exit 0、1 つも訳せなかった時 (組が空の時を含む) と、入っている組の翻訳が失敗した時は exit 1、引数の数が違う・訳す文の組の JSON を読めない・訳文の JSON を書けない時は exit 2
import Foundation
import Translation

/// コマンドの引数 (訳す文の組の JSON・訳す先の言語・書き出す JSON)
let arguments = CommandLine.arguments
guard arguments.count == 4 else {
    FileHandle.standardError.write(Data("usage: <compiled translate-texts-on-mac> <texts.json> <target language> <translations.json>\n".utf8))
    exit(2)
}
/// 訳す文の組 1 つ (PoppoTests の OverlayTextsToTranslate と同じ形)
struct TextsToTranslate: Decodable {
    /// 原文の言語 (例: "en")
    let source: String
    /// その言語から訳す文
    let texts: [String]
}

/// 訳せた文の、原文から訳文への対応
var translations: [String: String] = [:]
do {
    for group in try JSONDecoder().decode([TextsToTranslate].self, from: Data(contentsOf: URL(fileURLWithPath: arguments[1]))) {
        let source = Locale.Language(identifier: group.source)
        let target = Locale.Language(identifier: arguments[2])
        // 本体アプリと同じく、訳す前に、言語の組の状態を確かめる (本体アプリは、入っていない組では言語を入れる案内を出し、対応していない組は訳せない言語として扱う)。
        switch await LanguageAvailability().status(from: source, to: target) {
        case .installed:
            do {
                let responses = try await TranslationSession(installedSource: source, target: target)
                    .translations(from: group.texts.map { TranslationSession.Request(sourceText: $0) })
                for response in responses {
                    translations[response.sourceText] = response.targetText
                }
                print("TRANSLATED \(group.source) -> \(arguments[2]): \(responses.count) 文")
            } catch {
                FileHandle.standardError.write(Data("FAILED \(group.source) -> \(arguments[2]) (\(group.texts.count) 文): \(error)\n".utf8))
                exit(1)
            }
        case .supported:
            FileHandle.standardError.write(Data("SKIP \(group.source) -> \(arguments[2]) (\(group.texts.count) 文): 訳す言語のデータが Mac に入っていない\n".utf8))
        case .unsupported:
            FileHandle.standardError.write(Data("SKIP \(group.source) -> \(arguments[2]) (\(group.texts.count) 文): Translation が対応していない言語の組\n".utf8))
        @unknown default:
            FileHandle.standardError.write(Data("SKIP \(group.source) -> \(arguments[2]) (\(group.texts.count) 文): 言語の組の状態が分からない\n".utf8))
        }
    }
    try JSONEncoder().encode(translations).write(to: URL(fileURLWithPath: arguments[3]))
} catch {
    FileHandle.standardError.write(Data("訳す文の組の JSON を読めないか、訳文の JSON を書けない: \(error)\n".utf8))
    exit(2)
}
exit(translations.isEmpty ? 1 : 0)
