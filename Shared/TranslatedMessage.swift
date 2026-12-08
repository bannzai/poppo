/// 画面から読んだ 1 つの発言と、その翻訳
nonisolated struct TranslatedMessage: Codable, Equatable, Sendable {
    /// 画面から読んだままの文 (相手の言語)
    let originalText: String
    /// 利用者の言語に訳した文
    let translatedText: String
    /// 発言した人の名前。画面から読んだままの文字。名前を読めなかった発言と、名前を足す前に保存した読み取り結果では nil
    /// (Codable が作る読み込みは、キーの無い Optional を nil にするため、足す前のファイルも読める)
    // nil: 名前を持たない作り方 (画像をモデルに直接渡す読み取り・テストの発言) の既定。memberwise initializer で省けるよう var にする
    var speakerName: String? = nil
}
