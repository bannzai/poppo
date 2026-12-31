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
    /// 空白を足すキー。変換の前の読みがある間は、読みをひらがなのまま確定するキーになる
    case space
    /// 数字と記号のキーの並びに替えるキー
    case symbols
    /// 英字のキーの並びに替えるキー
    case letters
    /// 日本語のキーの並びに替えるキー
    case kana
    /// 日本語の並びの、1 つの行 (あ行・か行など) のキー。値はその行の 1 文字目で、句読点と記号のキーは「、」。
    /// タップで 1 文字目、なぞって離す (フリック) と、なぞった向きの文字が入る (keyboardKanaCharacter)
    case kanaRow(String)
    /// 末尾の 1 文字を、濁点・半濁点・小さい文字に順に替えるキー
    case kanaVariant
    /// 次のキーボードへ切り替えるキー (システムが求めている時だけ並べる)
    case switchKeyboard
}

/// キーボードの中で文を書く時の、キーの並びの種類
nonisolated enum KeyboardTextLayout: Sendable {
    /// 英字
    case letters
    /// 数字と記号
    case symbols
    /// 日本語 (ひらがなの行のキー)
    case kana
}

/// 日本語の行のキーを押した指が、押した位置からどちらへなぞったか
nonisolated enum KeyboardFlickDirection: Sendable {
    /// なぞっていない (タップ)
    case center
    /// 左へなぞった
    case left
    /// 上へなぞった
    case up
    /// 右へなぞった
    case right
    /// 下へなぞった
    case down
}

/// キーボードの中で書いている途中の文と、キーの並びの状態
nonisolated struct KeyboardTextInput: Equatable, Sendable {
    /// 書いている途中の文のうち、確定した部分。キーは末尾に足し、末尾から消す (途中の位置には入れない)
    var text: String
    /// 変換の前の読み。日本語のキーで打って、まだ候補でもひらがなのままでも確定していない文字で、text の後ろに続く。
    /// 始めは空: 書く画面は、前に書いた指示を確定した文として開く
    var reading = ""
    /// 次に押す英字を大文字にするか
    var isShifted: Bool
    /// 出しているキーの並び
    var layout: KeyboardTextLayout
}

/// 書く画面を出した時のキーの並びを返す。preferredLanguages (利用者が端末で選んだ言語の並び。Locale.preferredLanguages) の先頭が日本語の時は日本語、
/// ほかの言語の時と、並びが空の時は英字
nonisolated func initialKeyboardTextLayout(preferredLanguages: [String]) -> KeyboardTextLayout {
    preferredLanguages.first.map { Locale.Language(identifier: $0).languageCode == .japanese } == true ? .kana : .letters
}

extension EnvironmentValues {
    /// 利用者が端末で選んだ言語の並び。書く画面を出した時のキーの並びを決める (テストは、流す端末の言語に関わらず並びを決めるために差し替える)
    @Entry var keyboardPreferredLanguages: [String] = Locale.preferredLanguages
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
        + [[isShowingSymbols ? .letters : .symbols, .kana] + (needsInputModeSwitchKey ? [.switchKeyboard] : []) + [.space]]
}

/// 日本語のキーの並びを、左の列から、列ごとに上から返す。左の 3 列は iPhone の日本語のフリックのキーボードと同じ位置の行のキー、
/// 右の列は削除・空白・英字の並びへ戻すキー。needsInputModeSwitchKey が true の時は、右の列のいちばん下に、次のキーボードへ切り替えるキーを入れる
nonisolated func keyboardKanaKeyColumns(needsInputModeSwitchKey: Bool) -> [[KeyboardTextKey]] {
    [
        [.kanaRow("あ"), .kanaRow("た"), .kanaRow("ま"), .kanaVariant],
        [.kanaRow("か"), .kanaRow("な"), .kanaRow("や"), .kanaRow("わ")],
        [.kanaRow("さ"), .kanaRow("は"), .kanaRow("ら"), .kanaRow("、")],
        [.delete, .space, .letters] + (needsInputModeSwitchKey ? [.switchKeyboard] : []),
    ]
}

/// 日本語の行のキー (rowCharacter はその行の 1 文字目) を direction の向きへなぞって離した時に入る文字を返す。
/// その向きに文字が無い時と、行のキーに無い rowCharacter の時は nil。向きの割り当ては iPhone の日本語のフリックのキーボードに合わせた
nonisolated func keyboardKanaCharacter(rowCharacter: String, direction: KeyboardFlickDirection) -> String? {
    let characters: (center: String, left: String?, up: String?, right: String?, down: String?)
    switch rowCharacter {
    case "あ": characters = ("あ", "い", "う", "え", "お")
    case "か": characters = ("か", "き", "く", "け", "こ")
    case "さ": characters = ("さ", "し", "す", "せ", "そ")
    case "た": characters = ("た", "ち", "つ", "て", "と")
    case "な": characters = ("な", "に", "ぬ", "ね", "の")
    case "は": characters = ("は", "ひ", "ふ", "へ", "ほ")
    case "ま": characters = ("ま", "み", "む", "め", "も")
    case "や": characters = ("や", nil, "ゆ", nil, "よ")
    case "ら": characters = ("ら", "り", "る", "れ", "ろ")
    case "わ": characters = ("わ", "を", "ん", "ー", nil)
    case "、": characters = ("、", "。", "？", "！", nil)
    default: return nil
    }
    return switch direction {
    case .center: characters.center
    case .left: characters.left
    case .up: characters.up
    case .right: characters.right
    case .down: characters.down
    }
}

/// 指を置いた位置からの移動 translation (point。右と下が正) を、なぞった向きにして返す。左右と上下のうち長い方の向きを採り、同じ長さの時は上下を採る
nonisolated func keyboardFlickDirection(translation: CGSize) -> KeyboardFlickDirection {
    // 15: キーの高さ (42) の約 3 分の 1。タップした指の小さなずれを向きにせず、隣のキーまで届かない短いなぞりを向きにする距離 (実機の指では確かめていない)
    if max(abs(translation.width), abs(translation.height)) < 15 {
        .center
    } else if abs(translation.width) > abs(translation.height) {
        translation.width < 0 ? .left : .right
    } else {
        translation.height < 0 ? .up : .down
    }
}

/// 日本語の行のキーに置いた指が translation だけ動いた所で離した時に入る文字を返す。その向きに文字が無い時は nil
nonisolated func keyboardKanaCharacter(rowCharacter: String, translation: CGSize) -> String? {
    keyboardKanaCharacter(rowCharacter: rowCharacter, direction: keyboardFlickDirection(translation: translation))
}

/// 日本語の行のキーの面に出す文字を返す。句読点と記号のキーは、なぞって入る文字が 1 文字目から分からないため、入る文字をすべて並べる
nonisolated func keyboardKanaRowKeyLabel(rowCharacter: String) -> String {
    rowCharacter == "、"
        ? [KeyboardFlickDirection.center, .left, .up, .right, .down]
            .compactMap { keyboardKanaCharacter(rowCharacter: rowCharacter, direction: $0) }.joined()
        : rowCharacter
}

/// 「゛゜小」のキーで character を替えた後の文字を返す。押すたびに、濁点・半濁点・小さい文字のうちその仮名にあるものへ順に替わり、最後は元の仮名に戻る。
/// 替えられない文字の時は nil
nonisolated func keyboardKanaVariant(character: Character) -> Character? {
    // 文字列 1 つが、仮名 1 つの替わる順。「つ」「う」は、よく使う小さい文字を濁点より先にする
    for variantCycle in [
        "あぁ", "いぃ", "うぅゔ", "えぇ", "おぉ",
        "かが", "きぎ", "くぐ", "けげ", "こご",
        "さざ", "しじ", "すず", "せぜ", "そぞ",
        "ただ", "ちぢ", "つっづ", "てで", "とど",
        "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ",
        "やゃ", "ゆゅ", "よょ", "わゎ",
    ].map({ Array($0) }) {
        if let index = variantCycle.firstIndex(of: character) {
            return variantCycle[(index + 1) % variantCycle.count]
        }
    }
    return nil
}

/// input の読みを、ひらがなのまま確定した後の状態を返す。読みが空の時は input のまま
nonisolated func keyboardTextInputConfirmingReading(input: KeyboardTextInput) -> KeyboardTextInput {
    KeyboardTextInput(text: input.text + input.reading, isShifted: input.isShifted, layout: input.layout)
}

/// input の読みを、選んだ候補 candidate で確定した後の状態を返す。候補が読みの前の部分だけを変換したものの時は、残りの読みを変換の前のまま残す。
/// 候補が今の読みから作ったものでない時は input のまま (続けて打った直後は、前の読みの候補がまだ並んでいることがある)
nonisolated func keyboardTextInputAfterCandidate(input: KeyboardTextInput, candidate: KeyboardKanaCandidate) -> KeyboardTextInput {
    guard candidate.reading == input.reading else {
        return input
    }
    return KeyboardTextInput(
        text: input.text + candidate.text, reading: candidate.remainingReading, isShifted: input.isShifted, layout: input.layout)
}

/// input の状態で key を押した後の状態を返す。文字は、日本語の並びでは読みの末尾に、ほかの並びでは確定した文の末尾に足す
/// (日本語の並びの句読点と記号は、読みが空の時は変換するものが無いため、確定した文に足す)。空白のキーは、読みがある時は読みをひらがなのまま確定し、無い時は空白を足す。
/// 消すキーは、読みがある時は読みの、無い時は確定した文の末尾の 1 文字を消す (どちらも空の時は何もしない)。
/// 文字を 1 つ足すと、大文字にする状態は外れる (次の 1 文字だけを大文字にする)。日本語の行のキーは、タップした時の文字 (行の 1 文字目) を足す
/// (なぞった時は、呼び出し側が入る文字を .character で渡す)。濁点・半濁点・小さい文字に替えるキーは、消すキーと同じ末尾の 1 文字を替え、替えられない時は何もしない。
/// 英語の並びへ替えるキーは、読みをひらがなのまま確定する。次のキーボードへ切り替えるキーは状態を変えない (替えるのは呼び出し側)
nonisolated func keyboardTextInputAfterKey(input: KeyboardTextInput, key: KeyboardTextKey) -> KeyboardTextInput {
    var changedInput = input
    let editedText: WritableKeyPath<KeyboardTextInput, String> = input.reading.isEmpty ? \.text : \.reading
    switch key {
    case .character(let character), .kanaRow(let character):
        if input.layout == .kana, !(input.reading.isEmpty && character.allSatisfy(\.isPunctuation)) {
            changedInput.reading += character
        } else {
            changedInput.text += character
        }
        changedInput.isShifted = false
    case .space:
        if input.reading.isEmpty {
            changedInput.text += " "
        } else {
            changedInput = keyboardTextInputConfirmingReading(input: input)
        }
    case .delete:
        changedInput[keyPath: editedText] = String(input[keyPath: editedText].dropLast())
    case .kanaVariant:
        if let variant = input[keyPath: editedText].last.flatMap({ keyboardKanaVariant(character: $0) }) {
            changedInput[keyPath: editedText] = input[keyPath: editedText].dropLast() + String(variant)
        }
    case .shift:
        changedInput.isShifted.toggle()
    case .symbols:
        changedInput = keyboardTextInputConfirmingReading(input: input)
        changedInput.layout = .symbols
    case .letters:
        changedInput = keyboardTextInputConfirmingReading(input: input)
        changedInput.layout = .letters
    case .kana:
        changedInput.layout = .kana
    case .switchKeyboard:
        break
    }
    return changedInput
}

/// 書いている文の欄に出す文を返す。確定した文の後ろに、下線つきの読みと、次の文字が入る位置の印の縦の線を続ける
nonisolated func keyboardTextInputAttributedText(input: KeyboardTextInput) -> AttributedString {
    var reading = AttributedString(input.reading)
    reading.underlineStyle = .single
    return AttributedString(input.text) + reading + AttributedString("|")
}

/// キーを見分ける accessibilityIdentifier の末尾を返す (文字のキーは文字そのもの、日本語の行のキーは行の 1 文字目)
nonisolated func keyboardTextKeyIdentifierSuffix(key: KeyboardTextKey) -> String {
    switch key {
    case .character(let character), .kanaRow(let character): character
    case .shift: "shift"
    case .delete: "delete"
    case .space: "space"
    case .symbols: "symbols"
    case .letters: "letters"
    case .kana: "kana"
    case .kanaVariant: "kana_variant"
    case .switchKeyboard: "switch_keyboard"
    }
}

/// 英語の並びでの、key のキーの決まった幅 (point) を返す。行の幅を等分するキー (文字・大文字にするキー・消すキー) と、残りの幅を取る空白のキーは nil。
/// 56: 並びを替えるキーの「123」「ABC」「あ」が収まり、押せる面の最小の大きさ (poppoMinimumTapSize) より広い幅
nonisolated func keyboardTextKeyFixedWidth(key: KeyboardTextKey) -> CGFloat? {
    switch key {
    case .symbols, .letters, .kana, .switchKeyboard: 56
    case .character, .shift, .delete, .space, .kanaRow, .kanaVariant: nil
    }
}

/// キーの高さ (point)。
/// 42: システムの英語のキーボードのキーの高さに近く、4 行と行の間隔 (6) を足して 186pt で、高さ 500pt の板に、書いている文の欄を 200pt 以上残せる
let keyboardTextKeyHeight: CGFloat = 42

/// 上下のキーの間隔 (point)。
/// 6: 上下のキーを押し間違えない間隔
nonisolated let keyboardTextKeyVerticalSpacing: CGFloat = 6

/// 左右のキーの間隔 (point)。
/// 4: 隣のキーを押し間違えない間隔
let keyboardTextKeyHorizontalSpacing: CGFloat = 4

/// キーの面の文字か絵。1 行に収まるように縮め、高さは、縮めた時も絵の時も title3 の 1 文字の高さを下限にする
/// (文字を大きくする設定で、日本語の並びの列どうしの行の位置をそろえるため)
private struct KeyboardTextKeyFaceView<Label: View>: View {
    /// キーの面に出す文字か絵
    @ViewBuilder let label: Label

    var body: some View {
        ZStack {
            Text(verbatim: "あ")
                .font(.title3)
                .fixedSize()
                // 0: 高さだけを決め、英語の並びの細いキーの幅を広げないため
                .frame(width: 0)
                .hidden()
            label
                .lineLimit(1)
                // 0.3: 文字を最大にする設定でも、4 文字の「、。？！」が幅 375pt の画面のキー (約 84pt) に 1 行で収まる縮め方
                .minimumScaleFactor(0.3)
        }
    }
}

/// 日本語の行のキー 1 つ。押している間は、離した時に入る文字をキーのすぐ上に出し (文字の無い向きへなぞっている間は出さない)、
/// 指を離した時に onInput を呼ぶ。システムの操作で指の動きが取り消された時は、何も入れない
struct KeyboardKanaRowKeyView: View {
    /// 行の 1 文字目 (KeyboardTextKey.kanaRow の値)
    let rowCharacter: String
    /// 離した向きの文字を渡して呼ぶ処理。文字の無い向きで離した時は呼ばない
    let onInput: (String) -> Void
    /// 押している指の、置いた位置からの移動。押していない時は nil (指の動きが取り消された時も nil に戻る)
    @GestureState private var translation: CGSize?

    var body: some View {
        KeyboardTextKeyFaceView {
            Text(verbatim: keyboardKanaRowKeyLabel(rowCharacter: rowCharacter))
                .font(.title3)
        }
        .frame(maxWidth: .infinity, minHeight: keyboardTextKeyHeight)
        .background(.poppoSurface, in: .rect(cornerRadius: poppoSmallCornerRadius))
        .overlay {
            if let translation, let character = keyboardKanaCharacter(rowCharacter: rowCharacter, translation: translation) {
                Text(verbatim: character)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.poppoOnAccent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.poppoAccent, in: .rect(cornerRadius: poppoSmallCornerRadius))
                    // 指に隠れないよう、1 つ上のキーの位置に出す (キーの高さは、文字を大きくする設定で伸びる)
                    .visualEffect { content, proxy in
                        content.offset(y: -(proxy.size.height + keyboardTextKeyVerticalSpacing))
                    }
                    .allowsHitTesting(false)
            }
        }
        .contentShape(.rect)
        .gesture(
            // 0: 指を置いた時から、入る文字を出すため
            DragGesture(minimumDistance: 0)
                .updating($translation) { value, translation, _ in
                    translation = value.translation
                }
                .onEnded { value in
                    if let character = keyboardKanaCharacter(rowCharacter: rowCharacter, translation: value.translation) {
                        onInput(character)
                    }
                }
        )
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: rowCharacter))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onInput(rowCharacter) }
        // 読み上げの操作ではなぞれないため、なぞって入る文字を、文字の名前の操作として並べる
        .accessibilityActions {
            ForEach([KeyboardFlickDirection.left, .up, .right, .down], id: \.self) { direction in
                if let character = keyboardKanaCharacter(rowCharacter: rowCharacter, direction: direction) {
                    Button {
                        onInput(character)
                    } label: {
                        Text(verbatim: character)
                    }
                }
            }
        }
    }
}

/// 返信の指示を書く画面 (KeyboardReplyGuidanceEditorView) で、直前に押したボタンの失敗。次にどちらかのボタンを押すとその結果に替わる
private enum KeyboardReplyGuidanceEditorFailure {
    /// 本体アプリへ渡す頼みを書けなかった
    case save
    #if DEBUG
    /// 「アプリで入力」で文は保存できたが、本体アプリを開けなかった。文を書き換えると消える
    case openApp
    #endif
}

/// 読みの変換の候補を横に並べ、横に送って見られる列。高さは、候補の有無に関わらず、置く側が決めた高さいっぱいになる
struct KeyboardKanaCandidatesView: View {
    /// 並べる候補。左からの順
    let candidates: [KeyboardKanaCandidate]
    /// タップした候補を渡して呼ぶ処理
    let onSelect: (KeyboardKanaCandidate) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: keyboardTextKeyHorizontalSpacing) {
                ForEach(Array(candidates.enumerated()), id: \.offset) { offset, candidate in
                    Button {
                        onSelect(candidate)
                    } label: {
                        Text(verbatim: candidate.text)
                            .font(.body)
                            .foregroundStyle(.poppoPrimaryText)
                            .lineLimit(1)
                            // 12: 隣の候補と別の語に見える余白 (書いている文の欄の内側の余白と同じ)
                            .padding(.horizontal, 12)
                            .frame(minWidth: poppoMinimumTapSize, maxHeight: .infinity)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("keyboard_kana_candidate_\(offset)")
                }
            }
        }
        .scrollIndicators(.hidden)
        // 読みが変わったら、横に送った位置を先頭の候補へ戻す
        .id(candidates.first?.reading)
        // xxxLarge: 本文の文字が、決まった高さの列の中に切れずに収まるいちばん大きい設定
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// キーボードの中で書いている途中の、1 つのチャットの返信の指示。
/// class にするのは、書く画面 (KeyboardReplyGuidanceEditorView) が文を書き換え、Observation で監視するため
@MainActor
@Observable
final class KeyboardReplyGuidanceDraft {
    /// 指示を書くチャットの識別子
    let chatID: UUID
    /// 書いている途中の文と、キーの並びの状態
    var input: KeyboardTextInput

    init(chatID: UUID, input: KeyboardTextInput) {
        self.chatID = chatID
        self.input = input
    }
}

/// 1 つのキーボードの画面が、返信の指示を書く画面を出しているかの状態。
/// SwiftUI の画面の状態 (@State) で持たないのは、iPhone の向きを変えると、システムがキーボードの controller を画面ごと作り直すため
/// (2027-01-01 に iOS 27.0 の simulator の Safari で、同じ process の中で新しい controller の viewDidLoad が呼ばれるのをログで見た)
@MainActor
@Observable
final class KeyboardReplyGuidanceEditing {
    /// 書いている途中の指示。書く画面を出していない時は nil
    var draft: KeyboardReplyGuidanceDraft?
    /// この状態を使うキーボードの画面が、最後に引っ込み始めた時刻。まだ引っ込んでいない時は nil
    private var disappearedAt: ContinuousClock.Instant?
    /// takingOverPrevious(now:) が最後に作った状態。まだ作っていない時は nil
    private static var latest: KeyboardReplyGuidanceEditing?

    /// 前のキーボードの画面が引っ込み始めてから 2 秒以内か、まだ引っ込んでいない時は、その書いている途中の指示を引き継いだ状態を、
    /// それより後は、書く画面を出していない状態を作って返す。now は今の時刻。
    /// 2 秒: 向きを変えた時は、前の画面が引っ込み始めてから次の画面が作られるまでが 0.54 秒と 0.55 秒だった
    /// (2027-01-01 に iOS 27.0 の simulator のログで測った。実機では測っていない)。遅い端末でも文を失わないよう、その 3 倍より長くとる。
    /// controller が解放されたかで見分けないのは、キーボードを閉じた後も解放されない controller があったため (同じ simulator のログで見た)。
    /// 冪等ではない: 呼ぶたびに新しい状態を作り、次に引き継ぐ元をそれに替える
    static func takingOverPrevious(now: ContinuousClock.Instant) -> KeyboardReplyGuidanceEditing {
        let editing = KeyboardReplyGuidanceEditing()
        // ?? now: まだ引っ込んでいない前の画面は、今引っ込んだ画面と同じに扱って引き継ぐ
        if let latest, (latest.disappearedAt ?? now).duration(to: now) <= .seconds(2) {
            editing.draft = latest.draft
        }
        latest = editing
        return editing
    }

    /// この状態を使うキーボードの画面が引っ込み始めた時に呼ぶ。now は今の時刻で、takingOverPrevious(now:) が引き継ぐかを決めるのに使う
    func keyboardWillDisappear(now: ContinuousClock.Instant) {
        disappearedAt = now
    }
}

/// キーボードの中で、選んでいるチャットの返信の指示 (Chat.replyGuidance) を書く画面。上に見出しと「キャンセル」「保存」、その下に書いている文、
/// 下に英語か日本語のキーを並べる。日本語のキーで打った文字は読みになり、キーの上に並ぶ変換の候補をタップするか、空白のキーの「確定」で確定する。キーを押すたびに自分で文を書き換える (システムのキーボードが出ない事情は KeyboardTextKey)。
/// 「保存」で onSave を呼び、保存できた時は onClose を呼ぶ
struct KeyboardReplyGuidanceEditorView: View {
    /// 書いている途中の指示。書き換えるとこの画面に出る
    let draft: KeyboardReplyGuidanceDraft
    /// 指示を書くチャットの名前。見出しに出す
    let chatTitle: String
    /// システムが「次のキーボードへ切り替えるキー」の表示をキーボード側に求めているか
    let needsInputModeSwitchKey: Bool
    /// 切り替えるキーを押した時に呼ぶ処理
    let onSwitchKeyboard: () -> Void
    /// 「保存」か「アプリで入力」を押した時に、書いた文 (確定していない読みは、ひらがなのまま続ける) を渡して呼ぶ処理。本体アプリへ渡す頼みを書けた時に true を返す
    let onSave: (String) -> Bool
    /// この画面を閉じる処理。「キャンセル」を押した時、「保存」で保存できた時、「アプリで入力」で本体アプリを開けた時に呼ぶ
    let onClose: () -> Void
    /// 直前に押した「保存」か「アプリで入力」の失敗。失敗していない時は nil
    @State private var failure: KeyboardReplyGuidanceEditorFailure?
    #if DEBUG
    /// URL を開く処理。「アプリで入力」で本体アプリを開く
    @Environment(\.openURL) private var openURL
    #endif
    /// 読みの変換の候補。続けて打った直後は、前の読みの候補が残っている
    @State private var candidates: [KeyboardKanaCandidate] = []
    /// 読みの変換器。この画面を閉じると、読み込んだ辞書のメモリごと手放す
    @State private var kanaConverter = KeyboardKanaConverter()

    var body: some View {
        // 8: 見出し・文の欄・キーが別のかたまりに見える間隔
        VStack(spacing: 8) {
            // キーの上に残る高さに収まる、いちばん上の並べ方を使う
            // spacing の 8: 見出し・欄・候補・ボタンが別のかたまりに見える間隔 (どの並べ方でも同じ)
            ViewThatFits(in: .vertical) {
                VStack(alignment: .trailing, spacing: 8) {
                    header
                    failureMessage
                    multilineTextField(exampleLineLimit: nil)
                    #if DEBUG
                    enterInAppButton
                        .frame(height: poppoMinimumTapSize)
                    #endif
                    if draft.input.layout == .kana {
                        kanaCandidates
                            .frame(height: poppoMinimumTapSize)
                    }
                }
                #if DEBUG
                VStack(spacing: 8) {
                    header
                    failureMessage
                    HStack(spacing: 8) {
                        // 1: 「アプリで入力」の横の狭い欄で英語の例が 2 行になると、欄がいちばん低い時に 2 行目が切れる
                        multilineTextField(exampleLineLimit: 1)
                        enterInAppButton
                    }
                    if draft.input.layout == .kana {
                        kanaCandidates
                            .frame(height: poppoMinimumTapSize)
                    }
                }
                #endif
                // 横向きの画面などの低い板。板の高さの下限 (keyboardPanelHeightRange) では 30pt しか残らないため、1 段に並べる
                VStack(spacing: 8) {
                    header
                    HStack(spacing: 8) {
                        // 1: 本文の文字 1 行 (xxxLarge で 27.7pt) が、30pt の段に切れずに収まるいちばん大きい余白
                        textField(verticalPadding: 1, alignment: .center, exampleLineLimit: 1)
                        failureMessage
                            // 0.7: 2 行の文が 30pt の段に収まる縮め方
                            .minimumScaleFactor(0.7)
                        // 読みが無い間は、文の欄を広く使う
                        if draft.input.layout == .kana, !draft.input.reading.isEmpty {
                            kanaCandidates
                        }
                        #if DEBUG
                        enterInAppButton
                        #endif
                    }
                }
                // xxxLarge: 見出しが keyboardTopBarHeight より高くならず、本文の文字 1 行が 30pt の段の中に切れずに収まる、いちばん大きい設定
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            switch draft.input.layout {
            case .letters, .symbols:
                VStack(spacing: keyboardTextKeyVerticalSpacing) {
                    ForEach(
                        keyboardEnglishKeyRows(
                            isShowingSymbols: draft.input.layout == .symbols, isShifted: draft.input.isShifted, needsInputModeSwitchKey: needsInputModeSwitchKey),
                        id: \.self
                    ) { keyRow in
                        HStack(spacing: keyboardTextKeyHorizontalSpacing) {
                            ForEach(keyRow, id: \.self) { key in
                                // いちばん下の行は、並びを替えるキーと切り替えるキーを決まった幅にし、残りを空白のキーにする。ほかの行は幅を等分する
                                keyButton(key: key, maxWidth: keyboardTextKeyFixedWidth(key: key) ?? .infinity, maxHeight: nil)
                            }
                        }
                    }
                }
            case .kana:
                HStack(spacing: keyboardTextKeyHorizontalSpacing) {
                    ForEach(keyboardKanaKeyColumns(needsInputModeSwitchKey: needsInputModeSwitchKey), id: \.self) { keyColumn in
                        VStack(spacing: keyboardTextKeyVerticalSpacing) {
                            ForEach(keyColumn, id: \.self) { key in
                                if case .kanaRow(let rowCharacter) = key {
                                    KeyboardKanaRowKeyView(rowCharacter: rowCharacter) { character in
                                        draft.input = keyboardTextInputAfterKey(input: draft.input, key: .character(character))
                                    }
                                    .accessibilityIdentifier("keyboard_text_key_\(keyboardTextKeyIdentifierSuffix(key: key))")
                                } else {
                                    // 切り替えるキーが無くて右の列が 1 つ少ない時は、空白のキーを縦に伸ばして列の高さをそろえる
                                    keyButton(key: key, maxWidth: .infinity, maxHeight: key == .space ? .infinity : nil)
                                }
                            }
                        }
                    }
                }
                // 英語の並びと同じ 4 段の高さを下限にして、並びを替えた時にキーの上の端の位置が変わらないようにする。文字を大きくする設定では、キーに合わせて伸びる
                .frame(minHeight: keyboardTextKeyHeight * 4 + keyboardTextKeyVerticalSpacing * 3)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: draft.input.reading) {
            let updatedCandidates = await kanaConverter.candidates(reading: draft.input.reading)
            // 待つ間に続けて打たれた時は、後の読みの候補に任せる
            if !Task.isCancelled {
                candidates = updatedCandidates
            }
        }
        #if DEBUG
        .onChange(of: keyboardTextInputConfirmingReading(input: draft.input).text) {
            // 「保存しました」が、まだ保存していない文の上に残らないようにする
            if failure == .openApp {
                failure = nil
            }
        }
        #endif
    }

    /// 見出しと、「キャンセル」・「保存」のボタンの段
    private var header: some View {
        // 8: 見出しとボタンが別の語に見える間隔
        HStack(spacing: 8) {
            // 見出しと、どのチャットの指示かを別の文に分けて並べる: 1 つの文に「「チャットの名前」の返信の指示」と並べると、名前が長い時に
            // 「返信の指示」の方が切れて、何の画面かが分からなかった (owner が 2026-12-31 に実機で見た)。
            // 見出しと 2 つのボタンの文は、名前より先に幅を取り (layoutPriority)、1 行のまま折り返さない (名前が幅を取ると、「キャンセル」が
            // 2 行に折り返した)。名前は、残った幅で末尾を切る。文字を大きくして、名前を除いても 3 つの文が幅に収まらない時は、3 つの文を縮める
            // (minimumScaleFactor。0.5: 文字の大きさを最大にした時の 3 つの文の幅 (見積もりで約 530pt) が、幅 320pt の画面に収まる比)。
            // 2 行に分けないのは、いちばん低い板 (横向き) で文字を大きくした時に、見出しの段が高くなってキーが板からはみ出すため
            // 6: 見出しと名前が別の語に見える間隔
            HStack(spacing: 6) {
                // ja: 返信の指示
                Text("Notes for replies")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .layoutPriority(1)
                Text(verbatim: chatTitle)
                    .font(.footnote)
                    .foregroundStyle(.poppoSecondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            // 読み上げは、今までと同じ 1 つの文にする
            .accessibilityElement(children: .ignore)
            // ja: 「\(chatTitle)」の返信の指示
            .accessibilityLabel(Text("Notes for replies in '\(Text(verbatim: chatTitle))'"))
            // 1: 2 つのボタンと同じ優先度。Spacer より先に幅を分け合い、余った幅だけを Spacer に渡す
            .layoutPriority(1)
            // 0: 名前が長い時は、名前とボタンの間を HStack の間隔だけにして、名前に使える幅を減らさない
            Spacer(minLength: 0)
            Button(action: onClose) {
                // ja: キャンセル
                Text("Cancel")
                    .font(.footnote)
                    .foregroundStyle(.poppoSecondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(minWidth: poppoMinimumTapSize, minHeight: keyboardTopBarHeight)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .accessibilityIdentifier("keyboard_reply_guidance_cancel")
            Button {
                failure = onSave(keyboardTextInputConfirmingReading(input: draft.input).text) ? nil : .save
                if failure == nil {
                    onClose()
                }
            } label: {
                // ja: 保存
                Text("Save")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.poppoAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(minWidth: poppoMinimumTapSize, minHeight: keyboardTopBarHeight)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .accessibilityIdentifier("keyboard_reply_guidance_save")
        }
    }

    /// 直前に押したボタンの失敗の文。失敗していない時は何も出さない
    @ViewBuilder private var failureMessage: some View {
        if failure == .save {
            // ja: 保存できませんでした。もう一度お試しください
            Text("Couldn't save. Try again")
                .font(.caption)
                .foregroundStyle(.poppoError)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("keyboard_reply_guidance_save_failed")
        }
        #if DEBUG
        if failure == .openApp {
            // ja: 保存しましたがアプリを開けませんでした
            Text("Saved, but couldn't open the app")
                .font(.caption)
                .foregroundStyle(.poppoError)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("keyboard_reply_guidance_open_app_failed")
        }
        #endif
    }

    /// 今の読みの変換の候補の列。読みが無い時は候補を並べない
    private var kanaCandidates: some View {
        KeyboardKanaCandidatesView(candidates: draft.input.reading.isEmpty ? [] : candidates) { candidate in
            draft.input = keyboardTextInputAfterCandidate(input: draft.input, candidate: candidate)
        }
    }

    /// 残る高さいっぱいに伸びて、複数の行を見られる文の欄。高さの下限は、1 行の文が内側の余白ごと見える高さ。exampleLineLimit は書き方の例の行数の上限 (nil は上限なし)
    private func multilineTextField(exampleLineLimit: Int?) -> some View {
        // 12: 文が欄の角の丸み (poppoSmallCornerRadius) に掛からない余白
        textField(verticalPadding: 12, alignment: .top, exampleLineLimit: exampleLineLimit)
            .frame(minHeight: poppoMinimumTapSize, idealHeight: poppoMinimumTapSize, maxHeight: .infinity)
    }

    /// 書いている文を出す欄。空の時は書き方の例を出す。verticalPadding は文の上下の余白、alignment は欄より短い文を置く位置、exampleLineLimit は書き方の例の行数の上限 (nil は上限なし)
    private func textField(verticalPadding: CGFloat, alignment: UnitPoint, exampleLineLimit: Int?) -> some View {
        ScrollView {
            Group {
                if draft.input.text.isEmpty, draft.input.reading.isEmpty {
                    // ja: 例: 敬語で短く
                    Text("Example: keep it short and polite")
                        .foregroundStyle(.poppoSecondaryText)
                        .lineLimit(exampleLineLimit)
                        // 0.7: 英語の例の文が、いちばん幅の狭い iPhone の 1 段の欄に収まる縮め方
                        .minimumScaleFactor(0.7)
                } else {
                    Text(keyboardTextInputAttributedText(input: draft.input))
                        .foregroundStyle(.poppoPrimaryText)
                }
            }
            .font(.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            // 12: 文が欄の角の丸み (poppoSmallCornerRadius) に掛からない余白
            .padding(.horizontal, 12)
            .padding(.vertical, verticalPadding)
        }
        // 長くなって欄に収まらない時は、末尾 (次の文字が入る位置) が見えるようにする
        .defaultScrollAnchor(alignment, for: .alignment)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .background(.poppoSurface, in: .rect(cornerRadius: poppoSmallCornerRadius))
        .accessibilityElement()
        .accessibilityValue(Text(verbatim: draft.input.text + draft.input.reading))
        .accessibilityIdentifier("keyboard_reply_guidance_text")
    }

    #if DEBUG
    /// 書いている途中の文を保存してから、本体アプリの、このチャットの返信の指示を書く画面を開くボタン。本体アプリを開けた時は、この画面を閉じる。
    /// 開発者メニューのあるビルドにだけ入れる: キーボード拡張が設定のほかのアプリを開くことを App Review Guidelines 4.4.1 が禁じるため
    private var enterInAppButton: some View {
        Button {
            let savedText = keyboardTextInputConfirmingReading(input: draft.input).text
            failure = onSave(savedText) ? nil : .save
            if failure == nil {
                openURL(replyGuidanceURL(chatID: draft.chatID)) { accepted in
                    // 開くのを待つ間に書き足した文は保存していないため、閉じずに残す
                    if keyboardTextInputConfirmingReading(input: draft.input).text != savedText {
                        return
                    }
                    failure = accepted ? nil : .openApp
                    if accepted {
                        onClose()
                    }
                }
            }
        } label: {
            // ja: アプリで入力
            Label("Enter in the app", systemImage: "arrow.up.forward.app")
                .font(.footnote)
                .foregroundStyle(.poppoAccent)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("keyboard_reply_guidance_enter_in_app")
    }
    #endif

    /// 押すと input を key の後の状態にし、次のキーボードへ切り替えるキーの時は onSwitchKeyboard も呼ぶボタン。maxWidth はキーの幅の上限、maxHeight は高さの上限 (nil は keyboardTextKeyHeight のまま伸ばさない)
    private func keyButton(key: KeyboardTextKey, maxWidth: CGFloat, maxHeight: CGFloat?) -> some View {
        Button {
            if key == .switchKeyboard {
                onSwitchKeyboard()
            }
            draft.input = keyboardTextInputAfterKey(input: draft.input, key: key)
        } label: {
            KeyboardTextKeyFaceView {
                keyLabel(key: key)
            }
            .frame(maxWidth: maxWidth, minHeight: keyboardTextKeyHeight, maxHeight: maxHeight)
            .background(.poppoSurface, in: .rect(cornerRadius: poppoSmallCornerRadius))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("keyboard_text_key_\(keyboardTextKeyIdentifierSuffix(key: key))")
    }

    /// key のキーの面に出す文字か絵
    @ViewBuilder private func keyLabel(key: KeyboardTextKey) -> some View {
        switch key {
        case .character(let character), .kanaRow(let character):
            Text(verbatim: character)
                .font(.title3)
        case .shift:
            Image(systemName: draft.input.isShifted ? "shift.fill" : "shift")
                // ja: シフト
                .accessibilityLabel(Text("Shift"))
        case .delete:
            Image(systemName: "delete.left")
                // ja: 削除
                .accessibilityLabel(Text("Delete"))
        case .space:
            Group {
                if draft.input.reading.isEmpty {
                    // ja: 空白
                    Text("space")
                } else {
                    // ja: 確定
                    Text("Confirm")
                }
            }
            .font(.footnote)
        case .symbols:
            Text(verbatim: "123")
                .font(.footnote)
        case .letters:
            Text(verbatim: "ABC")
                .font(.footnote)
        case .kana:
            Text(verbatim: "あ")
                .font(.footnote)
                // ja: 日本語のキー
                .accessibilityLabel(Text("Japanese keys"))
        case .kanaVariant:
            Text(verbatim: "゛゜小")
                .font(.footnote)
                // ja: 濁点・半濁点・小さい文字
                .accessibilityLabel(Text("Dakuten, handakuten, or small kana"))
        case .switchKeyboard:
            Image(systemName: "globe")
                // ja: 次のキーボード
                .accessibilityLabel(Text("Next keyboard"))
        }
    }
}
