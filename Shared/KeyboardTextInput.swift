import SwiftUI

/// キーボードの中で文を書く時のキー 1 つ。キーボード拡張の中の入力欄にはシステムのキーボードが出ないため、キーを自分で並べる
/// (実測: 2026-12-30 に iOS 27.0 の simulator で、Poppo のキーボードの中に置いた入力欄をタップしても、システムのキーボードは出なかった)
nonisolated enum KeyboardTextKey: Hashable, Sendable {
    /// 文字を 1 つ足すキー。値は足す文字
    case character(String)
    /// 次に押す英字を大文字にするキー
    case shift
    /// 末尾の 1 文字を消すキー
    case delete
    /// 空白を足すキー
    case space
    /// 数字と記号のキーの並びに替えるキー
    case symbols
    /// 英字のキーの並びに替えるキー
    case letters
    /// 次のキーボードへ切り替えるキー (システムが求めている時だけ並べる)
    case switchKeyboard
}

/// キーボードの中で書いている途中の文と、キーの並びの状態
nonisolated struct KeyboardTextInput: Equatable, Sendable {
    /// 書いている途中の文。キーは末尾に足し、末尾から消す (途中の位置には入れない)
    var text: String
    /// 次に押す英字を大文字にするか
    var isShifted: Bool
    /// 数字と記号のキーの並びを出しているか (出していない時は英字)
    var isShowingSymbols: Bool
}

/// 英語のキーの並びを、上の行から返す。isShowingSymbols が true の時は数字と記号、false の時は英字 (isShifted が true の時は大文字)。
/// needsInputModeSwitchKey (システムが、次のキーボードへ切り替えるキーを求めているか) が true の時は、いちばん下の行に切り替えるキーを入れる。
/// 英字の並びは QWERTY、数字と記号の並びは、指示の文でよく使う記号 (句読点・かっこ・引用符) を選んだ
nonisolated func keyboardEnglishKeyRows(isShowingSymbols: Bool, isShifted: Bool, needsInputModeSwitchKey: Bool) -> [[KeyboardTextKey]] {
    (isShowingSymbols
        ? [
            ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"].map { KeyboardTextKey.character($0) },
            ["-", "/", ":", ";", "(", ")", "&", "@", "\""].map { KeyboardTextKey.character($0) },
            [".", ",", "?", "!", "'"].map { KeyboardTextKey.character($0) } + [.delete],
        ]
        : [
            ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"].map { KeyboardTextKey.character(isShifted ? $0.uppercased() : $0) },
            ["a", "s", "d", "f", "g", "h", "j", "k", "l"].map { KeyboardTextKey.character(isShifted ? $0.uppercased() : $0) },
            [.shift] + ["z", "x", "c", "v", "b", "n", "m"].map { KeyboardTextKey.character(isShifted ? $0.uppercased() : $0) } + [.delete],
        ])
        + [[isShowingSymbols ? .letters : .symbols] + (needsInputModeSwitchKey ? [.switchKeyboard] : []) + [.space]]
}

/// input の状態で key を押した後の状態を返す。文字と空白は末尾に足し、消すキーは末尾の 1 文字を消す (空の時は何もしない)。
/// 英字を 1 つ足すと、大文字にする状態は外れる (次の 1 文字だけを大文字にする)。切り替えるキーは状態を変えない (次のキーボードへ替えるのは呼び出し側)
nonisolated func keyboardTextInputAfterKey(input: KeyboardTextInput, key: KeyboardTextKey) -> KeyboardTextInput {
    switch key {
    case .character(let character):
        KeyboardTextInput(text: input.text + character, isShifted: false, isShowingSymbols: input.isShowingSymbols)
    case .space:
        KeyboardTextInput(text: input.text + " ", isShifted: input.isShifted, isShowingSymbols: input.isShowingSymbols)
    case .delete:
        KeyboardTextInput(text: String(input.text.dropLast()), isShifted: input.isShifted, isShowingSymbols: input.isShowingSymbols)
    case .shift:
        KeyboardTextInput(text: input.text, isShifted: !input.isShifted, isShowingSymbols: input.isShowingSymbols)
    case .symbols:
        KeyboardTextInput(text: input.text, isShifted: input.isShifted, isShowingSymbols: true)
    case .letters:
        KeyboardTextInput(text: input.text, isShifted: input.isShifted, isShowingSymbols: false)
    case .switchKeyboard:
        input
    }
}

/// キーを見分ける accessibilityIdentifier の末尾を返す (文字のキーは文字そのもの)
nonisolated func keyboardTextKeyIdentifierSuffix(key: KeyboardTextKey) -> String {
    switch key {
    case .character(let character): character
    case .shift: "shift"
    case .delete: "delete"
    case .space: "space"
    case .symbols: "symbols"
    case .letters: "letters"
    case .switchKeyboard: "switch_keyboard"
    }
}

/// key のキーの決まった幅 (point) を返す。行の幅を等分するキー (文字・大文字にするキー・消すキー) と、残りの幅を取る空白のキーは nil。
/// 56: 並びを替えるキーの「123」「ABC」が収まり、押せる面の最小の幅 (Apple の Human Interface Guidelines の 44pt) より広い幅
nonisolated func keyboardTextKeyFixedWidth(key: KeyboardTextKey) -> CGFloat? {
    switch key {
    case .symbols, .letters, .switchKeyboard: 56
    case .character, .shift, .delete, .space: nil
    }
}

/// キーの高さ (point)。
/// 42: システムの英語のキーボードのキーの高さに近く、4 行と行の間隔 (6) を足して 186pt で、高さ 500pt の板に、書いている文の欄を 200pt 以上残せる
let keyboardTextKeyHeight: CGFloat = 42

/// キーボードの中で、選んでいるチャットの返信の指示 (Chat.replyGuidance) を書く画面。上に見出しと「キャンセル」「保存」、その下に書いている文、
/// 下に英語のキーを並べる。キーを押すたびに自分で文を書き換える (システムのキーボードが出ない事情は KeyboardTextKey)。
/// 「保存」で onSave を呼び、保存できた時は呼び出し側がこの画面を閉じる
struct KeyboardReplyGuidanceEditorView: View {
    /// 指示を書くチャットの名前。見出しに出す
    let chatTitle: String
    /// システムが「次のキーボードへ切り替えるキー」の表示をキーボード側に求めているか
    let needsInputModeSwitchKey: Bool
    /// 切り替えるキーを押した時に呼ぶ処理
    let onSwitchKeyboard: () -> Void
    /// 「保存」を押した時に、書いた文を渡して呼ぶ処理。本体アプリへ渡す頼みを書けた時に true を返す
    let onSave: (String) -> Bool
    /// 「キャンセル」を押した時に呼ぶ処理
    let onCancel: () -> Void
    /// 書いている途中の文と、キーの並びの状態。始めの文は、チャットに書いてある指示 (呼び出し側が渡す)
    @State var input: KeyboardTextInput
    /// 「保存」を押して、頼みを書けなかったか
    @State private var failedToSave = false

    var body: some View {
        // 8: 見出し・文の欄・キーが別のかたまりに見える間隔
        VStack(spacing: 8) {
            // 8: 見出しとボタンが別の語に見える間隔
            HStack(spacing: 8) {
                // ja: 「\(chatTitle)」の返信の指示
                Text("Notes for replies in '\(Text(verbatim: chatTitle))'")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Button(action: onCancel) {
                    // ja: キャンセル
                    Text("Cancel")
                        .font(.footnote)
                        .foregroundStyle(.poppoSecondaryText)
                        // 44: 押せる面の最小の幅 (Apple の Human Interface Guidelines の 44pt)
                        .frame(minWidth: 44, minHeight: keyboardTopBarHeight)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("keyboard_reply_guidance_cancel")
                Button {
                    failedToSave = !onSave(input.text)
                } label: {
                    // ja: 保存
                    Text("Save")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.poppoAccent)
                        // 44: 押せる面の最小の幅 (Apple の Human Interface Guidelines の 44pt)
                        .frame(minWidth: 44, minHeight: keyboardTopBarHeight)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("keyboard_reply_guidance_save")
            }
            if failedToSave {
                // ja: 保存できませんでした。もう一度お試しください
                Text("Couldn't save. Try again")
                    .font(.caption)
                    .foregroundStyle(.poppoError)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("keyboard_reply_guidance_save_failed")
            }
            ScrollView {
                Group {
                    if input.text.isEmpty {
                        // ja: 例: 敬語で短く
                        Text("Example: keep it short and polite")
                            .foregroundStyle(.poppoSecondaryText)
                    } else {
                        // 末尾の縦の線は、次の文字が入る位置の印
                        Text(verbatim: input.text + "|")
                            .foregroundStyle(.poppoPrimaryText)
                    }
                }
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                // 12: 文が欄の角の丸み (poppoSmallCornerRadius) に掛からない内側の余白
                .padding(12)
            }
            // 短い文は欄の上の端から出し、長くなって欄に収まらない時は、末尾 (次の文字が入る位置) が見えるようにする
            .defaultScrollAnchor(.top, for: .alignment)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .background(.poppoSurface, in: .rect(cornerRadius: poppoSmallCornerRadius))
            .accessibilityElement()
            .accessibilityValue(Text(verbatim: input.text))
            .accessibilityIdentifier("keyboard_reply_guidance_text")
            // 6: 上下のキーを押し間違えない行の間隔
            VStack(spacing: 6) {
                ForEach(
                    keyboardEnglishKeyRows(isShowingSymbols: input.isShowingSymbols, isShifted: input.isShifted, needsInputModeSwitchKey: needsInputModeSwitchKey),
                    id: \.self
                ) { keyRow in
                    // 4: 隣のキーを押し間違えないキーの間隔
                    HStack(spacing: 4) {
                        ForEach(keyRow, id: \.self) { key in
                            Button {
                                if key == .switchKeyboard {
                                    onSwitchKeyboard()
                                }
                                input = keyboardTextInputAfterKey(input: input, key: key)
                            } label: {
                                keyLabel(key: key)
                                    // いちばん下の行は、並びを替えるキーと切り替えるキーを決まった幅にし、残りを空白のキーにする。ほかの行は幅を等分する
                                    .frame(maxWidth: keyboardTextKeyFixedWidth(key: key) ?? .infinity, minHeight: keyboardTextKeyHeight)
                                    .background(.poppoSurface, in: .rect(cornerRadius: poppoSmallCornerRadius))
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("keyboard_text_key_\(keyboardTextKeyIdentifierSuffix(key: key))")
                        }
                    }
                }
            }
        }
    }

    /// key のキーの面に出す文字か絵
    @ViewBuilder private func keyLabel(key: KeyboardTextKey) -> some View {
        switch key {
        case .character(let character):
            Text(verbatim: character)
                .font(.title3)
        case .shift:
            Image(systemName: input.isShifted ? "shift.fill" : "shift")
                // ja: シフト
                .accessibilityLabel(Text("Shift"))
        case .delete:
            Image(systemName: "delete.left")
                // ja: 削除
                .accessibilityLabel(Text("Delete"))
        case .space:
            // ja: 空白
            Text("space")
                .font(.footnote)
        case .symbols:
            Text(verbatim: "123")
                .font(.footnote)
        case .letters:
            Text(verbatim: "ABC")
                .font(.footnote)
        case .switchKeyboard:
            Image(systemName: "globe")
                // ja: 次のキーボード
                .accessibilityLabel(Text("Next keyboard"))
        }
    }
}
