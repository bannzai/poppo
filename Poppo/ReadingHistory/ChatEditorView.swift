import SwiftUI

/// チャットのアイコンを選ぶ欄 (Form の Section)。上に今の見た目を出し、色つきの頭文字の色 (色なしを含む) か、絵文字を選ばせる。
/// チャットを足す画面 (NewChatView) と、アイコンを変える画面 (ChatIconPickerView) が使う
struct ChatIconSection: View {
    /// アイコンを付けるチャットの名前。頭文字の見た目に使う
    let title: String
    /// 選んでいるアイコン。選んでいない時は nil (色なしの頭文字)
    @Binding var icon: ChatIcon?

    var body: some View {
        Section {
            HStack {
                Spacer()
                // 72: 選んだ見た目を確かめられる大きさ (一覧の行のアイコンの 2 倍ほど)
                ChatIconView(title: title, icon: icon, diameter: 72)
                    .accessibilityIdentifier("chat_icon_preview")
                Spacer()
            }
            .listRowSeparator(.hidden)
            ScrollView(.horizontal) {
                // 2: 色なしと 6 色の 7 つのボタン (幅 44。合わせて 320pt) が、幅 402pt の端末の欄 (simulator の iPhone 17 で 329pt) に横に送らずに収まる間隔。
                // 欄がこれより狭い端末では横に送って選ぶ
                HStack(spacing: 2) {
                    colorButton(color: nil)
                    ForEach(ChatIconColor.allCases, id: \.self) { color in
                        colorButton(color: color)
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            // ja: 絵文字
            TextField(text: emojiText, prompt: Text("Emoji")) {
                // ja: アイコンにする絵文字
                Text("Emoji for the icon")
            }
            .accessibilityIdentifier("chat_icon_emoji")
        } header: {
            // ja: アイコン
            Text("Icon")
        } footer: {
            // ja: 色を選ぶと名前の頭文字が出ます
            //
            // 絵文字を入れるとその絵文字がアイコンになります
            Text("Pick a color to show the first letter of the name\n\nEnter an emoji to use it as the icon")
        }
    }

    /// 絵文字の欄の文字。選んでいるアイコンが絵文字の時はその絵文字、ほかは空。
    /// 入力された文字に絵文字がある時は、最後の絵文字をアイコンにする (chatIconEmoji(text:))。
    /// 絵文字が無い文字が入力された時は、絵文字を選んでいた時だけ、選んでいない状態に戻す (欄を空にした時に絵文字を外すため。色を選んでいる時は変えない)
    private var emojiText: Binding<String> {
        Binding(
            get: {
                guard case .emoji(let character) = icon else {
                    // 空: 絵文字を選んでいない時は、欄に何も出さない
                    return ""
                }
                return character
            },
            set: { text in
                if let character = chatIconEmoji(text: text) {
                    icon = .emoji(character: character)
                } else if case .emoji = icon {
                    icon = nil
                }
            }
        )
    }

    /// 頭文字の地の色 (color。nil は色なし) を選ぶボタン。選んでいる色には枠を付ける
    private func colorButton(color: ChatIconColor?) -> some View {
        Button {
            icon = color.map { .coloredInitial(color: $0) }
        } label: {
            // 36: 選んでいる印の枠 (幅 2) との間に地が見える大きさ。44: 押せる面の最小の大きさ (Apple の Human Interface Guidelines の 44pt)
            ChatIconView(title: title, icon: color.map { .coloredInitial(color: $0) }, diameter: 36)
                .frame(width: 44, height: 44)
                .overlay {
                    if icon == color.map({ .coloredInitial(color: $0) }) {
                        Circle().strokeBorder(.poppoAccent, lineWidth: 2)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(chatIconColorText(chatIconColor: color))
        .accessibilityAddTraits(icon == color.map { .coloredInitial(color: $0) } ? .isSelected : [])
        .accessibilityIdentifier("chat_icon_color_\(color?.rawValue ?? "none")")
    }
}

/// 頭文字の地の色 (chatIconColor。nil は色なし) の、読み上げに使う名前
func chatIconColorText(chatIconColor: ChatIconColor?) -> Text {
    switch chatIconColor {
    case nil:
        // ja: 色なし
        Text("No color")
    case .teal:
        // ja: 青緑
        Text("Teal")
    case .blue:
        // ja: 青
        Text("Blue")
    case .purple:
        // ja: 紫
        Text("Purple")
    case .pink:
        // ja: ピンク
        Text("Pink")
    case .orange:
        // ja: オレンジ
        Text("Orange")
    case .green:
        // ja: 緑
        Text("Green")
    }
}

/// チャットを自分で足す画面。名前・アイコン・相手との関係・訳す言語を選んで作る。
/// 足したチャットは、キーボードの上の段の並びから選んで「返信を書く」を押すと、選んだ関係と言語で翻訳と返信案が作られ、読み取った時点がそのチャットに入る
struct NewChatView: View {
    /// 画面を閉じる操作
    @Environment(\.dismiss) private var dismiss
    /// 入力した内容でチャットを足す処理。名前・アイコン・訳す先の言語 (選んでいない時は nil)・相手との関係を渡し、足せたかを返す
    let addChat: (_ title: String, _ icon: ChatIcon?, _ targetLanguageIdentifier: String?, _ chatPartnerRelationship: ChatPartnerRelationship?) -> Bool
    /// 直前の「足す」で、チャットを足せなかったか。足せなかった時は、入力した内容を残したまま画面を閉じず、その旨を出す
    @State private var failedToAddChat = false
    /// 入力中の名前
    @State private var title = ""
    /// 選んでいるアイコン。選んでいない時は nil
    @State private var icon: ChatIcon?
    /// 選んでいる相手との関係。未選択の時は nil
    @State private var chatPartnerRelationship: ChatPartnerRelationship?
    /// このチャットで選んだ訳す先の言語の maximalIdentifier。選んでいない時は nil で、アプリ全体で選んでいる言語で訳す
    @State private var targetLanguageIdentifier: String?
    /// Translation が端末で訳せる言語。訳す先の言語の選択肢に出す。読み出すまでは空
    @State private var supportedLanguages: [Locale.Language] = []
    /// 端末に保存してある、アプリ全体で訳す先として選んだ言語の maximalIdentifier。このチャットで言語を選んでいない時に、選択肢で今の言語として出す。
    /// この画面では書かない
    // 既定の空文字は未選択 (targetLanguage(savedIdentifier:preferredLanguages:) が空文字を端末の言語として扱う)
    @AppStorage(selectedTargetLanguageUserDefaultsKey) private var savedTargetLanguageIdentifier = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // ja: 名前
                    TextField(text: $title, prompt: Text("Name")) {
                        // ja: チャットの名前
                        Text("Chat name")
                    }
                    .accessibilityIdentifier("new_chat_title")
                } footer: {
                    // ja: 相手の名前や会話の場所の名前を付けます
                    Text("Name it after a person or a place you chat in")
                }
                ChatIconSection(title: title, icon: $icon)
                Section {
                    Picker(selection: $chatPartnerRelationship) {
                        chatPartnerRelationshipText(chatPartnerRelationship: nil)
                            .tag(ChatPartnerRelationship?.none)
                        ForEach(ChatPartnerRelationship.allCases, id: \.self) { relationship in
                            chatPartnerRelationshipText(chatPartnerRelationship: relationship)
                                .tag(Optional(relationship))
                        }
                    } label: {
                        chatPartnerRelationshipFieldTitle()
                    }
                    .accessibilityIdentifier("new_chat_chat_partner_relationship")
                    Picker(
                        selection: Binding(
                            get: { selectedTargetLanguage.maximalIdentifier },
                            set: { targetLanguageIdentifier = $0 }
                        )
                    ) {
                        ForEach(
                            targetLanguageOptions(supportedLanguages: supportedLanguages, selectedLanguage: selectedTargetLanguage),
                            id: \.maximalIdentifier
                        ) { language in
                            Text(verbatim: languageName(language: language))
                                .tag(language.maximalIdentifier)
                        }
                    } label: {
                        targetLanguageFieldTitle()
                    }
                    .accessibilityIdentifier("new_chat_target_language")
                } footer: {
                    // ja: 返信案の口調と翻訳の言語に使います
                    Text("Used for the tone of replies and the language of translations")
                }
                if failedToAddChat {
                    Section {
                        // ja: 履歴を変更できませんでした
                        Text("Couldn't update your readings")
                            .font(.footnote)
                            .foregroundStyle(.poppoError)
                            .accessibilityIdentifier("new_chat_add_failed")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .poppoScreenBackground()
            // ja: チャットを足す
            .navigationTitle(Text("New chat"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        // ja: キャンセル
                        Text("Cancel")
                    }
                    .accessibilityIdentifier("new_chat_cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        failedToAddChat = !addChat(title, icon, targetLanguageIdentifier, chatPartnerRelationship)
                        if !failedToAddChat {
                            dismiss()
                        }
                    } label: {
                        // ja: 足す
                        Text("Add")
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("new_chat_add")
                }
            }
            .task {
                supportedLanguages = await translationSupportedLanguages()
            }
        }
    }

    /// 選択肢で今の言語として出す言語。このチャットで選んだ言語、選んでいない時はアプリ全体で選んでいる言語
    private var selectedTargetLanguage: Locale.Language {
        targetLanguageIdentifier.map { Locale.Language(identifier: $0) }
            ?? targetLanguage(savedIdentifier: savedTargetLanguageIdentifier, preferredLanguages: Locale.preferredLanguages)
    }
}

/// チャットのアイコンを変える画面。今のアイコンから選び直して保存する
struct ChatIconPickerView: View {
    /// 画面を閉じる操作
    @Environment(\.dismiss) private var dismiss
    /// アイコンを変えるチャットの名前。頭文字の見た目に使う
    let title: String
    /// 選んだアイコン (選んでいない時は nil) を保存する処理
    let saveIcon: (ChatIcon?) -> Void
    /// 選んでいるアイコン。始めはチャットの今のアイコン
    @State var icon: ChatIcon?

    var body: some View {
        NavigationStack {
            Form {
                ChatIconSection(title: title, icon: $icon)
            }
            .scrollContentBackground(.hidden)
            .poppoScreenBackground()
            // ja: アイコンを変える
            .navigationTitle(Text("Change icon"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        // ja: キャンセル
                        Text("Cancel")
                    }
                    .accessibilityIdentifier("chat_icon_cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        saveIcon(icon)
                        dismiss()
                    } label: {
                        // ja: 保存
                        Text("Save")
                    }
                    .accessibilityIdentifier("chat_icon_save")
                }
            }
        }
    }
}
