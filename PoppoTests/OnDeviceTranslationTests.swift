import Foundation
import Testing
import Translation

@testable import Poppo

/// テスト用に、Translation が返す訳文 1 つを作る。対応を取るのに使う clientIdentifier と訳文だけを変える
private func translationResponse(clientIdentifier: String?, targetText: String) -> TranslationSession.Response {
    TranslationSession.Response(
        sourceLanguage: Locale.Language(identifier: "en"),
        targetLanguage: Locale.Language(identifier: "ja"),
        sourceText: "source",
        targetText: targetText,
        clientIdentifier: clientIdentifier
    )
}

/// 訳す先の言語は、利用者が端末で選んだ言語の並びの先頭にすること (アプリが対応していない言語でも、その言語にする)
@Test func userLanguageIsFirstPreferredLanguage() {
    #expect(userLanguage(preferredLanguages: ["ko-KR", "en-US"]).languageCode == Locale.LanguageCode("ko"))
    #expect(userLanguage(preferredLanguages: ["ja-JP"]).languageCode == Locale.LanguageCode("ja"))
}

/// 利用者が選んだ言語の並びが空の時は、訳す先の言語を、アプリが動いている言語にすること
@Test func userLanguageFallsBackToLanguageTheAppRunsIn() {
    #expect(userLanguage(preferredLanguages: []) == Locale.current.language)
}

/// 端末の言語の文と外国語の文が混ざった並びでは、外国語の文だけを、元の順のまま、判定した原文の言語と一緒に訳す処理へ渡し、
/// 返ってきた訳文を元の位置に戻して、端末の言語の文はそのまま返すこと。
/// 偽物の訳す処理は、受け取った原文の言語・受け取った順の位置・文をつないだ文字列を返す
@Test func translateForeignTextsTranslatesOnlyForeignTextsAndKeepsPositions() async throws {
    #expect(
        try await translateForeignTexts(
            texts: [
                "Can you review my pull request this afternoon?",
                "今日は午後から会議があるので、少し遅れます",
                "Sure, I will take a look after lunch",
            ],
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { foreignTexts, sourceLanguage in
                foreignTexts.enumerated().map { "\(sourceLanguage.languageCode?.identifier ?? "") \($0): \($1)" }
            }
        ) == [
            "en 0: Can you review my pull request this afternoon?",
            "今日は午後から会議があるので、少し遅れます",
            "en 1: Sure, I will take a look after lunch",
        ]
    )
}

/// 訳す先に端末の言語と違う言語 (英語) を選んだ時は、選んだ言語で書かれた文を訳さずに残し、ほかの言語 (日本語) の文だけを訳すこと
@Test func translateForeignTextsKeepsTextsInSelectedTargetLanguage() async throws {
    #expect(
        try await translateForeignTexts(
            texts: [
                "今日は午後から会議があるので、少し遅れます",
                "Can you review my pull request this afternoon?",
            ],
            targetLanguage: Locale.Language(identifier: "en"),
            translate: { foreignTexts, sourceLanguage in
                foreignTexts.map { "\(sourceLanguage.languageCode?.identifier ?? ""): \($0)" }
            }
        ) == [
            "ja: 今日は午後から会議があるので、少し遅れます",
            "Can you review my pull request this afternoon?",
        ]
    )
}

/// 訳す処理が投げた失敗 (言語が入っていない等) は、そのまま呼び出し元へ伝えること
@Test func translateForeignTextsRethrowsErrorFromTranslate() async {
    await #expect(throws: ChatReadingError.incompleteTranslation) {
        _ = try await translateForeignTexts(
            texts: ["Can you review my pull request this afternoon?"],
            targetLanguage: Locale.Language(identifier: "ja"),
            translate: { _, _ in throw ChatReadingError.incompleteTranslation }
        )
    }
}

/// Translation に渡す依頼は、文を渡した順に並べ、文の位置 (0 始まり) を文字列にした clientIdentifier を持つこと
@Test func translationRequestsCarryPositionAsClientIdentifier() {
    #expect(translationRequests(texts: ["Hello", "Goodbye"]).map(\.sourceText) == ["Hello", "Goodbye"])
    #expect(translationRequests(texts: ["Hello", "Goodbye"]).map(\.clientIdentifier) == ["0", "1"])
}

/// 利用者の言語 (日本語) で書かれた文は「その言語で書かれている」と判定し、ほかの言語 (英語) の文と空の文は判定しないこと。
/// 言語の判定は NaturalLanguage の実物を通す
@Test func isWrittenTellsWhetherTextIsInTheLanguage() {
    #expect(isWritten(text: "今日は午後から会議があるので、少し遅れます", language: Locale.Language(identifier: "ja")))
    #expect(!isWritten(text: "Can you review my pull request this afternoon?", language: Locale.Language(identifier: "ja")))
    #expect(isWritten(text: "Can you review my pull request this afternoon?", language: Locale.Language(identifier: "en")))
    #expect(!isWritten(text: "", language: Locale.Language(identifier: "ja")))
}

/// 訳す文の組から原文の言語を判定して返すこと。判定した言語が訳す先と同じ時と、文が無い時は、訳せないことを表す nil を返すこと。
/// 決める順: 1 つの語だけで判定が決まっている文のほかをつないだ判定がはっきりしている時 (確からしさ 0.8 以上) は、その言語。
/// 次に、文をつないだ全体の判定がはっきりしている時は、その言語 (短い発言が並ぶ組に、長い別の言語の文が 1 つ混ざっても変わらない)。
/// はっきりしない時は、判定を当てにできる文の文字の数の合計がいちばん多い言語 (文の数ではない。名前・日時・URL の行は数えない)。
/// 当てにできる文も無い時は、つないだ全体の判定
@Test func detectSourceLanguageReturnsLanguageOfTextsUnlessItIsTargetLanguage() {
    #expect(
        detectSourceLanguage(
            texts: ["Can you review my pull request this afternoon?", "Sure, I will take a look after lunch"],
            targetLanguage: Locale.Language(identifier: "ja")
        )?.languageCode == Locale.LanguageCode("en")
    )
    #expect(
        detectSourceLanguage(
            texts: ["今日は午後から会議があるので、少し遅れます"],
            targetLanguage: Locale.Language(identifier: "ja")
        ) == nil
    )
    #expect(detectSourceLanguage(texts: [], targetLanguage: Locale.Language(identifier: "ja")) == nil)
    // 文になっている発言が 1 つと、名前と日時・URL・アプリの名前の行が混ざった組は、発言の言語になる。
    // この組は、つないだ全体から判定するとオランダ語になる (Mac の上で測った確からしさ: 全体は nl=0.62。発言だけは en=0.93、ほかの行はどれも 0.8 未満)
    #expect(
        detectSourceLanguage(
            texts: [
                "sven 2026/10/21, 8:34", "Hi all, I just shipped a tiny film editor.", "https://www.threadr.com/share/K1gt3HmRk/", "Threadr",
                "NeoKino - Vintage Film Kamera (@neokino.kam) on Threadr", "# post-engasjement-boost", "2:07", "1 / 5",
            ], targetLanguage: Locale.Language(identifier: "ja"))?.languageCode == "en")
    // 1 つずつは短い (20 文字未満の) 中国語の発言が並び、長い英語の文が 1 つ混ざった組は、つないだ全体の判定がはっきりしている (zh-Hans=1.00) ため、中国語になる
    // (長い文だけで決めると、英語になる)
    #expect(
        detectSourceLanguage(
            texts: [
                "我们明天下午三点开会可以吗", "可以，我会准时参加这个会议", "那我先把资料发给你们看看", "谢谢，我今天晚上会认真看完", "如果有问题请随时联系我们",
                "好的，这个时间对我来说没问题", "会议室还没有预订，谁来负责", "我来预订，你们不用担心这个", "The meeting room on the second floor is booked.",
            ], targetLanguage: Locale.Language(identifier: "ja"))?.languageCode == "zh")
    // つないだ全体の判定がはっきりしない組 (Mac の上で測った確からしさ: fr=0.79) は、当てにできる文の文字の数の合計が多い言語になる
    // (フランス語の 1 文 40 文字より、英語の 2 文 98 文字)
    #expect(
        detectSourceLanguage(
            texts: [
                "Bonjour à tous, la réunion est reportée.", "The meeting room on the second floor is booked.",
                "Please bring the printed tickets with you tomorrow.",
            ], targetLanguage: Locale.Language(identifier: "ja"))?.languageCode == "en")
    // 文の数と文字の数の合計で、多い言語が分かれる組 (英語は 1 文 88 文字、フランス語は 2 文で 46 文字) は、文字の数の合計が多い英語になる。
    // この組は、つないだ全体の判定がはっきりしない (Mac の上で測った確からしさ: en=0.50 fr=0.45)
    #expect(
        detectSourceLanguage(
            texts: [
                "The meeting room on the second floor is booked for tomorrow morning from nine to eleven.", "Bonjour à tous, merci.", "La réunion est reportée.",
            ], targetLanguage: Locale.Language(identifier: "ja"))?.languageCode == "en")
    // 短い文だけの組は、つないだ全体の判定がはっきりしていれば (en=0.93)、その言語になる
    #expect(
        detectSourceLanguage(texts: ["See you soon", "Thank you all"], targetLanguage: Locale.Language(identifier: "ja"))?.languageCode == "en")
    // 当てにできる文が無く (名前と日時・チャンネルの名前・時刻の行だけ)、つないだ全体の判定もはっきりしない組 (en=0.51) は、全体の判定を使う (nil にしない)
    #expect(
        detectSourceLanguage(
            texts: ["Alex Morgan 2026/11/03, 8:04", "# weekly-planning-room", "2:07"], targetLanguage: Locale.Language(identifier: "ja"))?.languageCode == "en")
}

/// 読み違えた 1 語だけで別の言語とはっきり判定される行 (Mac の上で測った確からしさは、どれも 0.84 以上) は、判定を当てにできない文として nil を返すこと。
/// どの 1 語を除いても同じ言語と判定される発言と、ASCII の文字だけの 1 語を除くと判定が変わる英語の発言と、語を空白で区切らない言語の発言 (相手の名前が後ろに付いた中国語) は、その言語を返すこと。空の文は nil を返すこと
@Test func confidentlyDetectedLanguageIgnoresLanguageDetectedFromSingleWord() {
    #expect(confidentlyDetectedLanguage(text: "# release-notes ^¿lE") == nil)
    #expect(confidentlyDetectedLanguage(text: "# release-notes ^ělE") == nil)
    #expect(confidentlyDetectedLanguage(text: "Message #release-notes ^¿lE") == nil)
    #expect(confidentlyDetectedLanguage(text: "") == nil)

    #expect(confidentlyDetectedLanguage(text: "¿Cuándo empieza la reunión de mañana?")?.languageCode == "es")
    #expect(confidentlyDetectedLanguage(text: "Hi all, I just shipped a tiny film editor.")?.languageCode == "en")
    #expect(confidentlyDetectedLanguage(text: "Könntest du das prüfen?")?.languageCode == "de")
    #expect(confidentlyDetectedLanguage(text: "会议改到明天下午三点请大家准时参加谢谢 @alex")?.languageCode == "zh")
}

/// 1 語だけで判定が決まっているかを確かめるのは、語が 19 の文までで、20 の文は確かめずに判定をそのまま使うこと (どちらも、最後の 1 語だけでチェコ語と判定される行)
@Test func confidentlyDetectedLanguageChecksSingleWordUnderWordLimit() {
    #expect(confidentlyDetectedLanguage(text: "1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 release-notes ^ělE") == nil)
    #expect(confidentlyDetectedLanguage(text: "1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 release-notes ^ělE")?.languageCode == "cs")
}

/// ラテン文字のほかの文字体系の字を含む語は、除くと判定が変わっても除かずに、判定をそのまま使うこと
/// (英語の語が混ざった中国語の発言と、読み取りの崩れではない、キリル文字の短い発言)
@Test func confidentlyDetectedLanguageKeepsTextsWrittenInNonLatinScript() {
    #expect(confidentlyDetectedLanguage(text: "会议改到明天下午三点请大家 release-notes")?.languageCode == "zh")
    #expect(confidentlyDetectedLanguage(text: "Зустріч завтра о 10:00.")?.languageCode == "uk")
}

/// 曲がった引用符・三点リーダー・中黒・絵文字・™ が付いただけの英語の語は、除くと判定が変わる語でも除かず、英語と返すこと
/// (Mac の上で測ると、どの文も 0.83 以上の確からしさで英語と判定され、最後の語を除くとほかの言語と判定される)
@Test(arguments: [
    "It’s a tiny film editor…", "It’s a tiny film “editor”", "It’s a tiny film ‘editor", "It’s a tiny film –editor", "It’s a tiny film —editor",
    "It’s a tiny film editor’s", "Hi all, I just shipped a tiny film •editor.", "Hi all, I just shipped a tiny film ·editor.",
    "Hi all, I just shipped a tiny film ・editor.",
    "Hi all, I just shipped a tiny film editor.❤️", "Hi all, I just shipped a tiny film editor.™",
])
func confidentlyDetectedLanguageKeepsEnglishTextsWithTypographicSymbols(text: String) {
    #expect(confidentlyDetectedLanguage(text: text)?.languageCode == "en")
}

/// 読み違えた語に「«」だけが付いた行は、判定を当てにできない文として nil を返すこと (「«」は、ふつうの文で使う記号に入れない)
@Test func confidentlyDetectedLanguageIgnoresMisreadWordWithGuillemet() {
    #expect(confidentlyDetectedLanguage(text: "# release-notes ^«lE") == nil)
}

/// 20 文字より短い英語の発言だけの組に、読み違えた入力欄の行が混ざっても、英語と返すこと (全部をつなぐと、スペイン語・チェコ語と判定される)
@Test(arguments: [["See you soon", "# release-notes ^¿lE"], ["Good morning", "Is it live?", "Yes it is", "# release-notes ^ělE"]])
func detectSourceLanguageIgnoresMisreadLineAmongShortTexts(texts: [String]) {
    #expect(detectSourceLanguage(texts: texts, targetLanguage: Locale.Language(identifier: "ja"))?.languageCode == "en")
}

/// 1 つの語だけで判定が決まっている文のほかに、言語の決まる文が無い時は、その文も入れて決めること (名前と時刻だけだと、ハンガリー語と判定される)
@Test func detectSourceLanguageUsesTextDetectedFromSingleWordWhenNoOtherTextDecides() {
    #expect(detectSourceLanguage(texts: ["Alex Morgan 10:04", "Deploy terminé, merci !"], targetLanguage: Locale.Language(identifier: "ja"))?.languageCode == "fr")
}

/// 1 語を除いた残りが数字だけで、言語を判定できなくなる文も、判定を当てにできない文として nil を返すこと (除く前は、最後の 1 語だけでチェコ語と判定される)
@Test func confidentlyDetectedLanguageIgnoresSingleWordWithNumbers() {
    #expect(confidentlyDetectedLanguage(text: "1234567890 1234567890 ^ělE") == nil)
}

/// 読み違えた語が行の最初・途中にある時も、行が 1 つの語だけの時 (除くと何も残らない) も、判定を当てにできない文として nil を返すこと
/// (Mac の上で測ると、どの行も 0.87 以上の確からしさで、上からチェコ語・スペイン語・ドイツ語と判定される。最初の 2 行は、最後の語を除いても判定が変わらない)
@Test func confidentlyDetectedLanguageIgnoresSingleWordAtAnyPosition() {
    #expect(confidentlyDetectedLanguage(text: "^ělE # release-notes") == nil)
    #expect(confidentlyDetectedLanguage(text: "# ^¿lE release-notes") == nil)
    #expect(confidentlyDetectedLanguage(text: "Geschwindigkeitsbeschränkungen") == nil)
}

/// 当てにできる文の文字の数の合計が同じ 2 つの言語がある時は、文の並びに関わらず、同じ言語 (識別子の辞書の順で先の英語) を返すこと。当てにできる文が無い時は nil を返すこと
@Test func mostWrittenConfidentlyDetectedLanguageDoesNotDependOnOrderOfTexts() {
    let english = "The meeting room on the second floor is booked!!"
    let french = "Bonjour, la réunion commence à dix heures demain"
    #expect(english.count == french.count)
    #expect(mostWrittenConfidentlyDetectedLanguage(texts: [english, french])?.languageCode == "en")
    #expect(mostWrittenConfidentlyDetectedLanguage(texts: [french, english])?.languageCode == "en")
    #expect(mostWrittenConfidentlyDetectedLanguage(texts: ["Alex Morgan 2026/11/03, 8:04", "2:07"]) == nil)
}

/// 訳した文を、元の並びの中の訳した位置にだけ戻し、訳さなかった位置 (利用者の言語で書かれた文) は元の文のまま返すこと
@Test func replacingTextsPutsTranslationsBackAtTheirPositions() {
    #expect(
        replacingTexts(texts: ["Hello", "こんにちは", "Goodbye"], indices: [0, 2], replacements: ["やあ", "さようなら"])
            == ["やあ", "こんにちは", "さようなら"]
    )
}

/// 訳す位置が無い時は、元の並びをそのまま返すこと
@Test func replacingTextsWithoutPositionsKeepsTexts() {
    #expect(replacingTexts(texts: ["こんにちは", "ありがとう"], indices: [], replacements: []) == ["こんにちは", "ありがとう"])
}

/// どの文も利用者の言語で書かれている時 (訳す文が無い時) は、Translation を呼ばずに「翻訳できない言語」の失敗にすること
@Test func translateOnDeviceThrowsUntranslatableLanguageWhenEveryTextIsInTargetLanguage() async {
    await #expect(throws: ChatReadingError.untranslatableLanguage) {
        _ = try await translateOnDevice(
            texts: ["今日は午後から会議があるので、少し遅れます", "わかりました。資料を先に送っておきます"],
            targetLanguage: Locale.Language(identifier: "ja")
        )
    }
}

/// 訳す言語が端末に入っている時は、失敗にせず翻訳へ進めること
@Test func installedLanguagesAreAccepted() throws {
    try requireInstalledLanguages(
        status: .installed,
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
}

/// Translation が対応しているが言語が入っていない時は、その言語の組を持った「言語が入っていない」の失敗にすること
/// (画面が、その言語の組でダウンロードを促すために使う)
@Test func supportedButNotInstalledLanguagesThrowLanguageNotInstalled() {
    #expect(
        throws: ChatReadingError.languageNotInstalled(
            source: Locale.Language(identifier: "en"),
            target: Locale.Language(identifier: "ja")
        )
    ) {
        try requireInstalledLanguages(
            status: .supported,
            source: Locale.Language(identifier: "en"),
            target: Locale.Language(identifier: "ja")
        )
    }
}

/// Translation が対応していない言語の組の時は、言語のダウンロードを促さず、「翻訳できない言語」の失敗にすること
@Test func unsupportedLanguagesThrowUntranslatableLanguage() {
    #expect(throws: ChatReadingError.untranslatableLanguage) {
        try requireInstalledLanguages(
            status: .unsupported,
            source: Locale.Language(identifier: "ja"),
            target: Locale.Language(identifier: "ja")
        )
    }
}

/// 訳文が渡した文と違う順で返ってきても、渡した文の順に並べ直すこと
@Test func targetTextsAreOrderedByClientIdentifier() throws {
    #expect(
        try orderedTargetTexts(
            responses: [
                translationResponse(clientIdentifier: "2", targetText: "三"),
                translationResponse(clientIdentifier: "0", targetText: "一"),
                translationResponse(clientIdentifier: "1", targetText: "二"),
            ],
            count: 3
        ) == ["一", "二", "三"]
    )
}

/// どれかの位置の訳文が返ってこなかった時は、残りだけを返さず、「訳文が足りない」の失敗にすること
@Test func missingTargetTextThrowsIncompleteTranslation() {
    #expect(throws: ChatReadingError.incompleteTranslation) {
        try orderedTargetTexts(
            responses: [
                translationResponse(clientIdentifier: "0", targetText: "一"),
                translationResponse(clientIdentifier: "2", targetText: "三"),
            ],
            count: 3
        )
    }
}

/// clientIdentifier の無い訳文は、どの文の訳か分からないため使わず、「訳文が足りない」の失敗にすること
@Test func targetTextWithoutClientIdentifierThrowsIncompleteTranslation() {
    #expect(throws: ChatReadingError.incompleteTranslation) {
        try orderedTargetTexts(responses: [translationResponse(clientIdentifier: nil, targetText: "一")], count: 1)
    }
}

/// 訳す文が無い時は、空の並びを返すこと
@Test func noTextsGiveNoTargetTexts() throws {
    #expect(try orderedTargetTexts(responses: [], count: 0).isEmpty)
}
