import Foundation
import Testing
import UIKit

@testable import Poppo

/// 選ばれているチャットを表す値: 識別子の先頭の 8 バイトを値にし、選ばれていない時は 0 にすること。
/// 値から、同じ識別子のチャットを引けること。値が 0 の時と、当たるチャットが無い時 (選んだ後に消えた) は nil にすること
@Test func chatSelectionStateRoundTripsThroughChatIDs() throws {
    let chatID = try #require(UUID(uuidString: "01020304-0506-4708-890A-0B0C0D0E0F10"))
    let otherChatID = try #require(UUID(uuidString: "11121314-1516-4718-891A-1B1C1D1E1F20"))

    #expect(chatSelectionState(chatID: chatID) == 0x0102_0304_0506_4708)
    #expect(chatSelectionState(chatID: nil) == 0)
    #expect(selectedChatID(selectionState: chatSelectionState(chatID: chatID), chatIDs: [otherChatID, chatID]) == chatID)
    #expect(selectedChatID(selectionState: chatSelectionState(chatID: chatID), chatIDs: [otherChatID]) == nil)
    #expect(selectedChatID(selectionState: 0, chatIDs: [otherChatID, chatID]) == nil)
    #expect(selectedChatID(selectionState: chatSelectionState(chatID: chatID), chatIDs: []) == nil)
}

/// UUID() が作る識別子の値は 0 にならず (選ばれていない時の 0 と区別できる)、作るたびに引けること
@Test func chatSelectionStateOfGeneratedChatIDIsNotZero() {
    for _ in 0..<100 {
        let chatID = UUID()
        #expect(chatSelectionState(chatID: chatID) != 0)
        #expect(selectedChatID(selectionState: chatSelectionState(chatID: chatID), chatIDs: [UUID(), chatID, UUID()]) == chatID)
    }
}

/// 先頭の 8 バイトが 0 の識別子 (開発者メニューの見本の、決まった値の識別子) は、末尾の 8 バイトを値にして、選ばれていない時の 0 と区別し、
/// 見本どうしも区別できること
@Test func chatSelectionStateOfChatIDStartingWithZeroBytesUsesLastBytes() {
    let firstSampleChatID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 1))
    let secondSampleChatID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 2))

    #expect(chatSelectionState(chatID: firstSampleChatID) == 0x0201)
    #expect(selectedChatID(selectionState: chatSelectionState(chatID: secondSampleChatID), chatIDs: [firstSampleChatID, secondSampleChatID]) == secondSampleChatID)
}

/// チャットの名前の頭文字: 最初の文字か数字を大文字で返し、先頭の記号は飛ばすこと。文字も数字も無い名前は最初の 1 文字、空の名前は空を返すこと
@Test(arguments: [
    ("Mika", "M"),
    ("mika", "M"),
    ("# design-review", "D"),
    ("‹ Harbor Books", "H"),
    ("取引先 佐藤さん", "取"),
    ("2nd floor", "2"),
    ("🌸", "🌸"),
    ("#", "#"),
    ("", ""),
])
func chatInitialIsFirstLetterOrNumberInUppercase(title: String, expectedInitial: String) {
    #expect(chatInitial(title: title) == expectedInitial)
}

/// アイコンにする絵文字: 入力された文字のうち最後の絵文字を返すこと (肌の色や、絵文字にする印を伴うものを含む)。
/// 絵文字でない文字 (英字・かな・1 文字だけの数字や記号) だけの時は nil を返すこと
@Test(
    arguments: [
        ("🌸", "🌸"),
        ("a🌸b🎉", "🎉"),
        ("🌸x", "🌸"),
        ("👍🏽", "👍🏽"),
        ("❤️", "❤️"),
        ("1️⃣", "1️⃣"),
        ("1", nil),
        ("#", nil),
        ("©", nil),
        ("abc", nil),
        ("あ", nil),
        ("", nil),
    ] as [(String, String?)])
func chatIconEmojiIsLastEmojiOfText(text: String, expectedEmoji: String?) {
    #expect(chatIconEmoji(text: text) == expectedEmoji)
}

/// キーボードが覚えておいた識別子から、選ばれているチャットを決めること。一覧にあるチャットの識別子ならそのチャット、
/// 選んでいない時 (空文字)・一覧から消えたチャットの識別子・識別子でない文字列は、選ばれていないもの (nil) として扱うこと
@Test func keyboardSelectedChatIDIsNilUnlessRememberedChatIsListed() {
    let chats = [KeyboardChat(id: UUID(), title: "Mika", icon: nil), KeyboardChat(id: UUID(), title: "Harbor Books", icon: nil)]

    #expect(keyboardSelectedChatID(chats: chats, selectedChatIDText: chats[1].id.uuidString) == chats[1].id)
    #expect(keyboardSelectedChatID(chats: chats, selectedChatIDText: "") == nil)
    #expect(keyboardSelectedChatID(chats: chats, selectedChatIDText: UUID().uuidString) == nil)
    #expect(keyboardSelectedChatID(chats: [], selectedChatIDText: chats[1].id.uuidString) == nil)
    #expect(keyboardSelectedChatID(chats: chats, selectedChatIDText: "Mika") == nil)
}

/// 左の並びのチャットを押した時: 選ばれていない時と、別のチャットが選ばれている時は押したチャットを選び、
/// 選ばれているチャットをもう一度押した時は選ばれていない状態に戻すこと
@Test func keyboardChatIDSelectedByTapTogglesSelectedChat() {
    let tappedChatID = UUID()

    #expect(keyboardChatIDSelectedByTap(tappedChatID: tappedChatID, selectedChatID: nil) == tappedChatID)
    #expect(keyboardChatIDSelectedByTap(tappedChatID: tappedChatID, selectedChatID: UUID()) == tappedChatID)
    #expect(keyboardChatIDSelectedByTap(tappedChatID: tappedChatID, selectedChatID: tappedChatID) == nil)
}

/// キーボードの上の段に並べるチャットの一覧を、書いたとおりの順と中身 (アイコンの 3 つの形) で読めること。
/// ファイルが無い時と、壊れている時は空を返すこと (キーボードはチャットの並びを出さない)
@Test func keyboardChatsSaveAndLoad() throws {
    let fileURL = temporaryFileURL()
    #expect(loadKeyboardChats(fileURL: fileURL) == [])

    let keyboardChats = [
        KeyboardChat(id: UUID(), title: "Mika", icon: .emoji(character: "🌸")),
        KeyboardChat(id: UUID(), title: "取引先 佐藤さん", icon: .coloredInitial(color: .blue)),
        KeyboardChat(id: UUID(), title: "Harbor Books", icon: nil),
    ]
    try JSONEncoder().encode(keyboardChats).write(to: fileURL)
    #expect(loadKeyboardChats(fileURL: fileURL) == keyboardChats)

    try Data("not chats".utf8).write(to: fileURL)
    #expect(loadKeyboardChats(fileURL: fileURL) == [])
}

/// 履歴のチャットを、キーボードの上の段に並べる一覧として、履歴の並びのまま、識別子・名前・アイコンだけで書くこと。
/// 履歴の場所か書く場所が nil の時は何も書かないこと。書いたファイルは、書き直した後も、端末のバックアップから外してあり、
/// 置き換えに使う一時ファイルを同じ場所に残さないこと
@Test func saveKeyboardChatsWritesIDTitleAndIconOfHistoryChats() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    // このテストだけのディレクトリに置く: ほかのテストが同じ場所で書いている途中の一時ファイルを、残った一時ファイルとして数えないため
    let fileURL = try makeReadingHistoryDirectoryURL().appendingPathComponent("keyboard-chats.json")
    let chats = [
        Chat(id: UUID(), title: "Design team", titleReadFromScreen: "# design-review", sectionID: UUID(), targetLanguageIdentifier: "de-Latn-DE"),
        Chat(id: UUID(), title: "Mika", titleReadFromScreen: nil, sectionID: nil, chatPartnerRelationship: .friendOrFamily, icon: .emoji(character: "🌸")),
    ]
    try saveReadingHistoryFile(value: chats, fileURL: chatsFileURL(directoryURL: directoryURL))

    try saveKeyboardChats(readingHistoryDirectoryURL: nil, keyboardChatsFileURL: fileURL)
    try saveKeyboardChats(readingHistoryDirectoryURL: directoryURL, keyboardChatsFileURL: nil)
    #expect(!FileManager.default.fileExists(atPath: fileURL.path))

    try saveKeyboardChats(readingHistoryDirectoryURL: directoryURL, keyboardChatsFileURL: fileURL)
    #expect(
        loadKeyboardChats(fileURL: fileURL) == [
            KeyboardChat(id: chats[0].id, title: "Design team", icon: nil),
            KeyboardChat(id: chats[1].id, title: "Mika", icon: .emoji(character: "🌸")),
        ]
    )
    // 共有する場所に置くのは 3 つの項目だけ (画面から読んだままの名前・セクション・言語・関係を置かない)
    #expect(
        try (JSONSerialization.jsonObject(with: Data(contentsOf: fileURL)) as? [[String: Any]])?.map { Set($0.keys) } == [["id", "title"], ["id", "title", "icon"]]
    )

    try saveReadingHistoryFile(value: [chats[1]], fileURL: chatsFileURL(directoryURL: directoryURL))
    try saveKeyboardChats(readingHistoryDirectoryURL: directoryURL, keyboardChatsFileURL: fileURL)
    #expect(loadKeyboardChats(fileURL: fileURL).map(\.id) == [chats[1].id])
    #expect(try fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    #expect(
        try FileManager.default.contentsOfDirectory(atPath: fileURL.deletingLastPathComponent().path).filter { $0.hasSuffix(".staging") } == []
    )
}

/// キーボードの上の段に並べる一覧を書けない時 (書く場所のディレクトリが無い) は、エラーを投げること
/// (「全部消す」が、消したチャットの名前を共有する場所に残したまま、消せたものとして終わらないようにするため)
@Test func saveKeyboardChatsThrowsWhenListCannotBeWritten() throws {
    let directoryURL = try makeReadingHistoryDirectoryURL()
    #expect(throws: (any Error).self) {
        try saveKeyboardChats(
            readingHistoryDirectoryURL: directoryURL,
            keyboardChatsFileURL: directoryURL.appendingPathComponent("missing-directory/keyboard-chats.json")
        )
    }
}

/// アイコンの頭文字の地の色は、どれも上に置く白い文字とのコントラスト比が 4.5 以上であること
@Test func chatIconFillColorHasEnoughContrastWithWhiteInitial() {
    for chatIconColor in ChatIconColor.allCases {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        chatIconFillColor(chatIconColor: chatIconColor).getRed(&red, green: &green, blue: &blue, alpha: nil)
        // WCAG 2 の relative luminance の定義 (赤・緑・青の重みは 0.2126・0.7152・0.0722)
        let linearComponents: [CGFloat] = [red, green, blue].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        // 1.05: 白の relative luminance (1) に 0.05 を足した値。4.5: WCAG 2 の達成基準 1.4.3 (AA) が、通常の大きさの文字に求めるコントラスト比
        #expect(
            1.05 / (0.2126 * linearComponents[0] + 0.7152 * linearComponents[1] + 0.0722 * linearComponents[2] + 0.05) >= 4.5,
            "\(chatIconColor.rawValue)"
        )
    }
}
