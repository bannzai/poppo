import SwiftUI

/// チャットのアイコン。利用者が選んだ、絵文字か、色つきの頭文字。写真は扱わない。
/// 選んでいないチャット (Chat.icon と KeyboardChat.icon が nil) は、色を付けない頭文字を出す (ChatIconView)
nonisolated enum ChatIcon: Codable, Equatable, Sendable {
    /// 絵文字 1 つ
    case emoji(character: String)
    /// チャットの名前の頭文字 (chatInitial(title:)) を、選んだ色の地に出す
    case coloredInitial(color: ChatIconColor)
}

/// チャットのアイコンの頭文字の地に選べる色。どの色も白い文字とのコントラスト比が 4.5 以上 (PoppoTests/KeyboardChatTests.swift が確かめる)
nonisolated enum ChatIconColor: String, Codable, CaseIterable, Sendable {
    /// 青緑
    case teal
    /// 青
    case blue
    /// 紫
    case purple
    /// 桃
    case pink
    /// 橙
    case orange
    /// 緑
    case green
}

/// チャットのアイコンの色 (chatIconColor) の、頭文字の地に塗る色を返す。ライトとダークで同じ色にする (上に置く文字は白に決めているため)
nonisolated func chatIconFillColor(chatIconColor: ChatIconColor) -> UIColor {
    switch chatIconColor {
    case .teal:
        poppoOpaqueColor(hex: 0x0F7A69)
    case .blue:
        poppoOpaqueColor(hex: 0x2B62B8)
    case .purple:
        poppoOpaqueColor(hex: 0x7A4CC2)
    case .pink:
        poppoOpaqueColor(hex: 0xC2377A)
    case .orange:
        poppoOpaqueColor(hex: 0xB3540E)
    case .green:
        poppoOpaqueColor(hex: 0x3F7D20)
    }
}

/// チャットの名前 (title) の頭文字を返す。アイコンに出す 1 文字で、最初の文字か数字を大文字にしたもの
/// (「# design-review」の「#」や「‹」のような記号を頭文字にしないため)。文字も数字も無い名前は、最初の 1 文字を返す。空の名前は空を返す
nonisolated func chatInitial(title: String) -> String {
    (title.first { $0.isLetter || $0.isNumber } ?? title.first).map { String($0).uppercased() }
        // 空: 名前が空の時は出す文字が無いため (チャットの名前は空にできないが、型では空を除けない)
        ?? ""
}

/// 入力された文字 (text) のうち、アイコンにする絵文字 1 つを返す。最後に入力された絵文字を使う (入力欄に続けて打った時に、打ち直した絵文字にするため)。
/// 絵文字が無い時は nil
nonisolated func chatIconEmoji(text: String) -> String? {
    text.last { character in
        // isEmojiPresentation: そのまま絵文字として出る文字。scalars が 2 つ以上で最初が isEmoji: 絵文字にする印 (U+FE0F) や肌の色・結合を伴う絵文字
        // (「1」のような数字は isEmoji だが、1 文字だけでは絵文字として出ないため除く)
        character.unicodeScalars.contains { $0.properties.isEmojiPresentation }
            || (character.unicodeScalars.count > 1 && character.unicodeScalars.first?.properties.isEmoji == true)
    }
    .map { String($0) }
}

/// チャットのアイコン。円の中に、選んだ絵文字か、名前の頭文字を出す。
/// 本体アプリ (一覧・チャットを足す画面) とキーボード (左のチャットの並び) が同じ見た目を使う
struct ChatIconView: View {
    /// チャットの名前。頭文字を出すのに使う
    let title: String
    /// 選んだアイコン。選んでいない時は nil で、色を付けない頭文字を出す
    let icon: ChatIcon?
    /// 円の直径 (point)
    let diameter: CGFloat

    var body: some View {
        Group {
            switch icon {
            case .emoji(let character):
                Text(verbatim: character)
                    // 0.6: 絵文字は字面いっぱいに描かれるため、円からはみ出さず、周りに地が見える大きさにする
                    .font(.system(size: diameter * 0.6))
                    .frame(width: diameter, height: diameter)
                    .background(.poppoAccent.opacity(poppoTintedFillOpacity), in: .circle)
            case .coloredInitial(let color):
                initialText
                    .foregroundStyle(.white)
                    .frame(width: diameter, height: diameter)
                    .background(Color(uiColor: chatIconFillColor(chatIconColor: color)), in: .circle)
            case nil:
                initialText
                    .foregroundStyle(.poppoAccent)
                    .frame(width: diameter, height: diameter)
                    .background(.poppoAccent.opacity(poppoTintedFillOpacity), in: .circle)
            }
        }
        // 読み上げは、アイコンを置く側 (行・ボタン) がチャットの名前で行う
        .accessibilityHidden(true)
    }

    /// 名前の頭文字。名前がまだ無い時 (チャットを足す画面で名前を入れる前) は、人の形の印を出す
    @ViewBuilder private var initialText: some View {
        if chatInitial(title: title).isEmpty {
            Image(systemName: "person.fill")
                // 0.45: 頭文字と同じ大きさにする
                .font(.system(size: diameter * 0.45))
        } else {
            Text(verbatim: chatInitial(title: title))
                // 0.45: 漢字や全角の頭文字でも円の中に収まる大きさ (全角の 1 文字は字の大きさとほぼ同じ幅になり、円の内側の正方形は直径の 0.7 倍)
                .font(.system(size: diameter * 0.45, weight: .semibold, design: .rounded))
        }
    }
}

/// キーボードの上の段に並べるチャット 1 つ。本体アプリのチャットの記録 (Chat) のうち、キーボードが並べて選ばせるのに要る項目だけを持つ
/// (画面から読んだままの名前・セクション・訳す言語・相手との関係は、キーボードが使わないため共有する場所に置かない)。
/// 本体アプリが App Group に書き、キーボードが読む
nonisolated struct KeyboardChat: Codable, Equatable, Identifiable, Sendable {
    /// チャットの識別子 (Chat の id)
    let id: UUID
    /// チャットの名前 (Chat の title)
    let title: String
    /// 選んだアイコン (Chat の icon)。選んでいない時は nil
    let icon: ChatIcon?
    /// チャットに書いてある返信の指示 (Chat の replyGuidance)。キーボードの中で書き直す時に、始めの文として出す。書いていない時は nil
    // nil: 足す前に本体アプリが書いた一覧 (キーが無い) を読めるようにし、指示の無いチャットを作る時に省けるよう var にする
    var replyGuidance: String? = nil
}

/// キーボードの上の段に並べるチャットの一覧を置くファイルの場所を返す。本体アプリが書き、キーボードが読む App Group の共有コンテナの中にある。
/// App Group を使えない時は nil
func keyboardChatsFileURL() -> URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?
        .appendingPathComponent("keyboard-chats.json")
}

/// fileURL に保存してあるチャットの一覧を返す。保存していない時と、読めない中身の時は空 (キーボードはチャットの並びを出さない)
nonisolated func loadKeyboardChats(fileURL: URL) -> [KeyboardChat] {
    // 空: 一覧を読めない時は、チャットを選ばせず、画面から読んだ名前でチャットを決める今までの動きにするため
    (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode([KeyboardChat].self, from: $0) } ?? []
}

/// キーボードで選ばれているチャットを本体アプリに渡す、Darwin notification の状態の値の名前。
/// キーボードは「返信を書く」を頼む直前に、選ばれているチャットの値 (chatSelectionState(chatID:)) をこの名前の状態に置き、
/// 本体アプリは頼みが届いた時にこの状態を読む。この名前では知らせを送らない (状態の値を置くためだけに使う)。
/// 頼みの番号 (translationRequestDarwinNotificationName の状態) と分けてあるのは、64 ビットの 1 つの値に、頼みの番号とチャットの識別子の両方が収まらないため
let keyboardSelectedChatDarwinNotificationName = "com.bannzai.poppo.keyboard-selected-chat"

/// 選ばれているチャット (chatID。選ばれていない時は nil) を、Darwin notification の状態の値 (64 ビット) にして返す。
/// 識別子 (UUID。128 ビット) の先頭の 8 バイトを値にする。選ばれていない時は 0。
/// 先頭の 8 バイトが 0 の識別子 (決まった値で作った見本の識別子。UUID() が作る識別子は、7 バイト目の上位 4 ビットが版の番号 4 のため当たらない) は、
/// 選ばれていない時の 0 と区別するため、末尾の 8 バイトを値にする
nonisolated func chatSelectionState(chatID: UUID?) -> UInt64 {
    guard let chatID else {
        return 0
    }
    return withUnsafeBytes(of: chatID.uuid) { bytes in
        [bytes.prefix(8), bytes.suffix(8)]
            .map { $0.reduce(UInt64(0)) { $0 << 8 | UInt64($1) } }
            .first { $0 != 0 }
            // 0: 16 バイトがすべて 0 の識別子は、選ばれていないものとして扱う (チャットの識別子は UUID() で作るため、当たらない)
            ?? 0
    }
}

/// Darwin notification の状態の値 (selectionState。chatSelectionState(chatID:) が返した値) に当たるチャットの識別子を、chatIDs から返す。
/// 値が 0 (選ばれていない) の時と、当たるチャットが無い時 (選んだ後にチャットが消えた) は nil。
/// 状態の値が同じ識別子が 2 つある時は、chatIDs の先に並ぶ方を返す (UUID() が作る識別子では、先頭の 8 バイトのうち 60 ビットが乱数のため、まず起きない)
nonisolated func selectedChatID(selectionState: UInt64, chatIDs: [UUID]) -> UUID? {
    guard selectionState != 0 else {
        return nil
    }
    return chatIDs.first { chatSelectionState(chatID: $0) == selectionState }
}
