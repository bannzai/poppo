import AVKit
import Photos
import SwiftUI

/// 会話の画面。1 つのチャットの読み取った時点を、古い順に左から右へ並べて横に送って見返す。
/// 上に時点の時刻のチップを並べ、押すとその時点へ飛ぶ。各時点のページには、その時の画面の画像・翻訳・返信案・メモを出し、
/// 取り込みの動画が残っている時点には「この時点の動画を見る」を出す。
/// 右上のメニューから、チャットの名前とアイコンの変更とセクションへの移動と、このチャットの訳す先の言語と相手との関係の選び直しと、返信の指示の書き込みができる
/// (選び直した言語と関係は、次にこのチャットを読んだ時から使う。見返している時点の翻訳と返信案は作り直さない)。
/// 時点がまだ無いチャット (利用者が自分で足したチャット) は、キーボードでの使い方の案内を出し、メニューからチャットを消せる。
/// チャットの名前を読めなかった時点 (chatID が nil) は、その時点だけを 1 ページで出す。
/// 一覧の行から進んだ画面としても、最初の画面のタブの中身 (ReadingHistoryView) としても出す
struct ReadingMomentPagesView: View {
    /// 画面を閉じる操作。一覧の行から進んだ画面として出している時に、チャットを消したら一覧へ戻る
    /// (タブの中身として出している時は、最初の画面が読み直して一覧のタブに戻す)
    @Environment(\.dismiss) private var dismiss
    /// 取り込みの controller。開いている間に取り込みが履歴を変えた時 (readingHistoryRevision) に読み直すために見る
    @Environment(ScreenCaptureController.self) private var screenCaptureController
    /// 見返すチャット (Chat の id)。名前を読めなかった時点を開いた時は nil
    let chatID: UUID?
    /// 最初に見せる時点の id。チャットの時点に無い時は、最も新しい時点を見せる
    let firstReadingMomentID: UUID?
    /// 最初の画面のタブの中身として出している時に、この画面が履歴を変えたこと (名前とアイコンの変更・セクションへの移動・チャットを消す等) を
    /// 最初の画面へ知らせる処理。最初の画面がタブと一覧を読み直す。
    /// 一覧の行から進んだ画面として出している時は nil (一覧は戻った時に読み直し、ナビゲーションバーにはこのチャットの名前を出す)
    let onChangeReadingHistory: (() -> Void)?
    /// キーボードが読むチャットの一覧を置くファイルの場所を返す処理。返信の指示を保存した時に、一覧を書き直す
    // 本物の共有の場所: テストだけが、ほかの場所を返す処理を渡す
    var keyboardChatsFileURL: @MainActor () -> URL? = { Poppo.keyboardChatsFileURL() }
    /// 履歴を置くディレクトリの場所。作れない時は nil で、何も出さない。テストは、ほかの場所を渡す
    @State var directoryURL = readingHistoryDirectoryURL()
    /// 横に送って見返す時点。古い順
    @State private var readingMoments: [ReadingMoment] = []
    /// このチャット。名前を読めなかった時点を開いた時と、チャットが消えた時は nil
    @State private var chat: Chat?
    /// このチャットに、残す期間の中の時点が 1 つも無いか (chatHasNoReadingMoments。横に送って見返す時点に出さない、発言の無い時点も数える)。
    /// 「チャットを消す」を出すかを決める
    @State private var isChatWithoutReadingMoments = false
    /// 一覧のセクション。移す先に出す
    @State private var chatSections: [ChatSection] = []
    /// 取り込みの動画の記録のうち、残す期間の中のもの
    @State private var captureRecordings: [CaptureRecording] = []
    /// 今見せている時点の id
    @State private var selectedReadingMomentID: UUID?
    /// チャットの名前を入れる表示を出しているか
    @State private var isRenamingChat = false
    /// 入力中のチャットの名前
    @State private var newChatTitle = ""
    /// 返信の指示を入れる表示を出しているか
    @State private var isEditingReplyGuidance = false
    /// 入力中の返信の指示
    @State private var enteredReplyGuidance = ""
    /// アイコンを変える画面を出しているか
    @State private var isChangingChatIcon = false
    /// 見せている取り込みの動画の位置。見せていない時は nil
    @State private var presentedRecordingPosition: RecordingPosition?
    /// 直前の操作 (名前とアイコンの変更・セクションへの移動・言語と関係の選び直し・返信の指示の保存・チャットを消す・メモの保存) が失敗したか
    @State private var failedToChangeReadingHistory = false
    /// Translation が端末で訳せる言語。訳す先の言語の選択肢に出す。読み出すまでは空
    @State private var supportedLanguages: [Locale.Language] = []
    /// 端末に保存してある、アプリ全体で訳す先として選んだ言語の maximalIdentifier。チャットで言語を選んでいない時に、選択肢で今の言語として出す。
    /// この画面では書かない
    // 既定の空文字は未選択 (targetLanguage(savedIdentifier:preferredLanguages:) が空文字を端末の言語として扱う)
    @AppStorage(selectedTargetLanguageUserDefaultsKey) private var savedTargetLanguageIdentifier = ""

    var body: some View {
        if onChangeReadingHistory == nil {
            pages
                .navigationTitle(
                    chat.map { Text(verbatim: $0.title) }
                        // ja: 名前を読めなかったチャット
                        ?? Text("Unnamed chat")
                )
                .navigationBarTitleDisplayMode(.inline)
        } else {
            pages
        }
    }

    /// 画面の中身。時点の時刻のチップとページ (時点がまだ無いチャットは案内) と、右上のメニュー・名前とアイコンを変える表示・動画の表示
    private var pages: some View {
        VStack(spacing: 0) {
            if chat != nil, readingMoments.isEmpty {
                PoppoEmptyStateView(
                    // ja: まだ読み取りがありません
                    title: Text("No readings yet"),
                    // ja: キーボードの上でこのチャットを選んで「返信を書く」を押すと翻訳と返信案がここに残ります
                    description: Text("Pick this chat at the top of the keyboard and tap '\(Text("Write a reply"))' and the translations and replies stay here")
                ) {
                    EmptyView()
                }
                .accessibilityIdentifier("reading_moment_empty")
            } else {
                readingMomentChips
                TabView(selection: $selectedReadingMomentID) {
                    ForEach(readingMoments) { readingMoment in
                        ReadingMomentPage(
                            readingMoment: readingMoment,
                            hasCaptureRecording: readingMoment.recordingPosition.map { recordingPosition in
                                recordingPosition.secondsFromStart != nil
                                    && captureRecordings.contains { $0.id == recordingPosition.captureRecordingID }
                                    && directoryURL.map {
                                        FileManager.default.fileExists(
                                            atPath: captureRecordingFileURL(captureRecordingID: recordingPosition.captureRecordingID, directoryURL: $0).path
                                        )
                                    } == true
                            }
                                // 動画の位置が無い時点 (スクリーンショットから読んだ時点と、動画に画面が入っていない時点) には、動画を見る操作を出さないため
                                ?? false,
                            directoryURL: directoryURL,
                            showCaptureRecording: { presentedRecordingPosition = readingMoment.recordingPosition },
                            saveMemo: { memo in saveMemo(readingMomentID: readingMoment.id, memo: memo) }
                        )
                        .tag(Optional(readingMoment.id))
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
        }
        .poppoScreenBackground()
        .toolbar {
            if let chat {
                ToolbarItem(placement: .topBarTrailing) {
                    chatMenu(chat: chat)
                }
            }
        }
        // ja: チャットの名前
        .alert(Text("Chat name"), isPresented: $isRenamingChat) {
            renameChatAlertActions
        }
        // ja: 返信の指示
        .alert(Text("Notes for replies"), isPresented: $isEditingReplyGuidance) {
            replyGuidanceAlertActions
        } message: {
            // ja: このチャットの返信案を作る時に従う指示を書けます (例: 敬語で短く)。次に読んだ時から使います
            Text("Write notes to follow when suggesting replies in this chat, such as “keep it short and polite”. Used from your next reading")
        }
        .sheet(isPresented: $isChangingChatIcon) {
            if let chat {
                ChatIconPickerView(
                    title: chat.title,
                    saveIcon: { icon in changeReadingHistoryAndReload { try changeChatIcon(chatID: chat.id, icon: icon, directoryURL: $0) } },
                    icon: chat.icon
                )
            }
        }
        .sheet(item: $presentedRecordingPosition) { recordingPosition in
            if let directoryURL, let secondsFromStart = recordingPosition.secondsFromStart {
                CaptureRecordingPlayerView(
                    fileURL: captureRecordingFileURL(captureRecordingID: recordingPosition.captureRecordingID, directoryURL: directoryURL),
                    secondsFromStart: secondsFromStart
                )
            }
        }
        .safeAreaInset(edge: .bottom) {
            if failedToChangeReadingHistory {
                // ja: 履歴を変更できませんでした
                Text("Couldn't update your readings")
                    .font(.footnote)
                    .foregroundStyle(.poppoError)
                    .padding()
                    .accessibilityIdentifier("reading_moment_change_failed")
            }
        }
        .task {
            supportedLanguages = await translationSupportedLanguages()
        }
        .onAppear {
            selectedReadingMomentID = firstReadingMomentID
            reloadReadingMoments()
        }
        .onChange(of: screenCaptureController.readingHistoryRevision) {
            reloadReadingMoments()
        }
    }

    /// 時点の時刻のチップを横に並べた行。今見せている時点のチップを塗り、押すとその時点へ飛ぶ
    private var readingMomentChips: some View {
        ScrollViewReader { scrollViewProxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(readingMoments) { readingMoment in
                        readingMomentChip(readingMoment: readingMoment, isSelected: selectedReadingMomentID == readingMoment.id)
                            .id(readingMoment.id)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selectedReadingMomentID) {
                withAnimation {
                    scrollViewProxy.scrollTo(selectedReadingMomentID, anchor: .center)
                }
            }
        }
    }

    /// 時点 (readingMoment) の時刻のチップ。押すとその時点へ飛ぶ。isSelected (今見せている時点) の時は塗る
    private func readingMomentChip(readingMoment: ReadingMoment, isSelected: Bool) -> some View {
        Button {
            selectedReadingMomentID = readingMoment.id
        } label: {
            Text(readingMoment.readAt, format: .dateTime.month().day().hour().minute())
                .font(.footnote)
                // 12・8: チップの文字の周りに、押せる面として見える余白を取る (高さは footnote の行と合わせて 34pt ほど)。
                // 画面のほかの余白と同じ 4 の刻みにそろえる
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .foregroundStyle(isSelected ? Color.poppoOnAccent : Color.poppoAccent)
                .background(Capsule().fill(isSelected ? Color.poppoAccent : Color.poppoSurface))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("reading_moment_chip_\(readingMoment.id.uuidString)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// 右上のメニュー。チャットの名前とアイコンを変えること、セクションへ移すこと、このチャットの訳す先の言語と相手との関係を選び直すこと、返信の指示を書くことができる。
    /// 時点がまだ無いチャットでは、チャットを消すこともできる
    private func chatMenu(chat: Chat) -> some View {
        Menu {
            Menu {
                // ja: 次に読んだ時から使います
                Text("Used from your next reading")
                Picker(
                    selection: Binding(
                        get: { chatTargetLanguage(chat: chat).maximalIdentifier },
                        set: { targetLanguageIdentifier in
                            changeReadingHistoryAndReload {
                                try changeChatTargetLanguage(chatID: chat.id, targetLanguageIdentifier: targetLanguageIdentifier, directoryURL: $0)
                            }
                        }
                    )
                ) {
                    ForEach(
                        targetLanguageOptions(supportedLanguages: supportedLanguages, selectedLanguage: chatTargetLanguage(chat: chat)),
                        id: \.maximalIdentifier
                    ) { language in
                        Text(verbatim: languageName(language: language))
                            .tag(language.maximalIdentifier)
                    }
                } label: {
                    targetLanguageFieldTitle()
                }
            } label: {
                Label {
                    targetLanguageFieldTitle()
                } icon: {
                    Image(systemName: "globe")
                }
            }
            .accessibilityIdentifier("reading_moment_target_language")
            Menu {
                // ja: 次に読んだ時から使います
                Text("Used from your next reading")
                Picker(
                    selection: Binding(
                        get: { chat.chatPartnerRelationship },
                        set: { chatPartnerRelationship in
                            changeReadingHistoryAndReload {
                                try changeChatPartnerRelationship(chatID: chat.id, chatPartnerRelationship: chatPartnerRelationship, directoryURL: $0)
                            }
                        }
                    )
                ) {
                    chatPartnerRelationshipText(chatPartnerRelationship: nil)
                        .tag(ChatPartnerRelationship?.none)
                    ForEach(ChatPartnerRelationship.allCases, id: \.self) { relationship in
                        chatPartnerRelationshipText(chatPartnerRelationship: relationship)
                            .tag(Optional(relationship))
                    }
                } label: {
                    chatPartnerRelationshipFieldTitle()
                }
            } label: {
                Label {
                    chatPartnerRelationshipFieldTitle()
                } icon: {
                    Image(systemName: "person.2")
                }
            }
            .accessibilityIdentifier("reading_moment_chat_partner_relationship")
            Button {
                // 書いていない時は空の欄から書き始める
                // 履歴から読み直す: この画面を開いている間に、キーボードで書いた指示が保存されていることがある (画面が持つチャットは開いた時のもの)
                enteredReplyGuidance = currentReplyGuidance(chatID: chat.id, directoryURL: directoryURL) ?? ""
                isEditingReplyGuidance = true
            } label: {
                // ja: 返信の指示
                Label("Notes for replies", systemImage: "text.bubble")
            }
            .accessibilityIdentifier("reading_moment_reply_guidance")
            Button {
                newChatTitle = chat.title
                isRenamingChat = true
            } label: {
                // ja: 名前を変える
                Label("Rename", systemImage: "pencil")
            }
            .accessibilityIdentifier("reading_moment_rename_chat")
            Button {
                isChangingChatIcon = true
            } label: {
                // ja: アイコンを変える
                Label("Change icon", systemImage: "face.smiling")
            }
            .accessibilityIdentifier("reading_moment_change_chat_icon")
            Menu {
                Picker(
                    selection: Binding(
                        get: { chat.sectionID },
                        set: { sectionID in changeReadingHistoryAndReload { try moveChat(chatID: chat.id, sectionID: sectionID, directoryURL: $0) } }
                    )
                ) {
                    // ja: セクションに入れない
                    Text("No section").tag(UUID?.none)
                    ForEach(chatSections) { chatSection in
                        Text(verbatim: chatSection.name).tag(Optional(chatSection.id))
                    }
                } label: {
                    // ja: セクション
                    Text("Section")
                }
            } label: {
                // ja: セクションへ移す
                Label("Move to section", systemImage: "folder")
            }
            .accessibilityIdentifier("reading_moment_move_chat")
            if isChatWithoutReadingMoments {
                Button(role: .destructive) {
                    changeReadingHistoryAndReload { try deleteChatWithoutReadingMoments(chatID: chat.id, now: Date(), directoryURL: $0) }
                    if !failedToChangeReadingHistory, onChangeReadingHistory == nil {
                        dismiss()
                    }
                } label: {
                    // ja: チャットを消す
                    Label("Delete chat", systemImage: "trash")
                }
                .accessibilityIdentifier("reading_moment_delete_chat")
            }
        } label: {
            // ja: その他
            Label("More", systemImage: "ellipsis.circle")
        }
        .accessibilityIdentifier("reading_moment_menu")
    }

    /// 返信の指示を入れる表示の操作 (指示の欄・保存・キャンセル)。空にして保存すると、指示を外す
    @ViewBuilder private var replyGuidanceAlertActions: some View {
        // ja: 例: 敬語で短く
        TextField(text: $enteredReplyGuidance, prompt: Text("Example: keep it short and polite")) {
            // ja: 返信の指示
            Text("Notes for replies")
        }
        .accessibilityIdentifier("reading_moment_reply_guidance_field")
        Button {
            if let chat {
                changeReadingHistoryAndReload {
                    try saveReplyGuidanceEnteredInApp(
                        chatID: chat.id, enteredReplyGuidance: enteredReplyGuidance, changedAt: Date(), directoryURL: $0,
                        keyboardChatsFileURL: keyboardChatsFileURL())
                }
            }
        } label: {
            // ja: 保存
            Text("Save")
        }
        .accessibilityIdentifier("reading_moment_reply_guidance_save")
        Button(role: .cancel) {
        } label: {
            // ja: キャンセル
            Text("Cancel")
        }
    }

    /// チャットの名前を入れる表示の操作 (名前の欄・保存・キャンセル)
    @ViewBuilder private var renameChatAlertActions: some View {
        // ja: 名前
        TextField(text: $newChatTitle, prompt: Text("Name")) {
            // ja: チャットの名前
            Text("Chat name")
        }
        .accessibilityIdentifier("reading_moment_chat_title")
        Button {
            if let chat {
                changeReadingHistoryAndReload { try renameChat(chatID: chat.id, title: newChatTitle, directoryURL: $0) }
            }
        } label: {
            // ja: 保存
            Text("Save")
        }
        .accessibilityIdentifier("reading_moment_chat_title_save")
        Button(role: .cancel) {
        } label: {
            // ja: キャンセル
            Text("Cancel")
        }
    }

    /// チャット (chat) の発言を次に訳す先の言語。チャットで選んだ言語、選んでいない時はアプリ全体で選んでいる言語
    private func chatTargetLanguage(chat: Chat) -> Locale.Language {
        readingTargetLanguage(
            selectedChatID: chat.id,
            chatTitleReadFromScreen: nil,
            chats: [chat],
            appTargetLanguage: targetLanguage(savedIdentifier: savedTargetLanguageIdentifier, preferredLanguages: Locale.preferredLanguages)
        )
    }

    /// 時点・チャット・セクション・取り込みの動画の記録を読み直す。チャットの時点が無くなった時 (期間を過ぎた・全部消した) は空にする。
    /// 見せている時点が無くなった時は、残っている時点を見せる (retainedReadingMomentID)
    private func reloadReadingMoments() {
        guard let directoryURL else {
            return
        }
        let now = Date()
        let allReadingMoments = loadReadingMoments(directoryURL: directoryURL, now: now)
        readingMoments =
            chatID.map { readingMomentsOfChat(chatID: $0, readingMoments: allReadingMoments) }
            ?? allReadingMoments.filter { $0.id == firstReadingMomentID && isShownInReadingHistory(readingMoment: $0) }
        chat = loadChats(directoryURL: directoryURL).first { $0.id == chatID }
        // false: チャットを開いていない (名前を読めなかった時点だけを開いた) 時は、消すチャットが無い
        isChatWithoutReadingMoments = chatID.map { chatHasNoReadingMoments(chatID: $0, readingMoments: allReadingMoments) } ?? false
        chatSections = loadChatSections(directoryURL: directoryURL)
        captureRecordings = loadCaptureRecordings(directoryURL: directoryURL, now: now)
        selectedReadingMomentID = retainedReadingMomentID(selectedReadingMomentID: selectedReadingMomentID, readingMoments: readingMoments)
    }

    /// 時点 (readingMomentID) のメモを memo にして保存する。前後の空白を除いて空になる時は、メモを外す
    private func saveMemo(readingMomentID: UUID, memo: String) {
        changeReadingHistoryAndReload { directoryURL in
            try updateReadingMoment(id: readingMomentID, now: Date(), directoryURL: directoryURL) { readingMoment in
                var updatedReadingMoment = readingMoment
                updatedReadingMoment.memo = savedText(enteredText: memo)
                return updatedReadingMoment
            }
        }
    }

    /// 履歴に operation を行ってから読み直す。失敗した時は、その旨を画面の下に出す。最初の画面のタブの中身として出している時は、最初の画面にも読み直させる
    private func changeReadingHistoryAndReload(operation: (URL) throws -> Void) {
        failedToChangeReadingHistory = !changeReadingHistory(directoryURL: directoryURL, operation: operation)
        reloadReadingMoments()
        onChangeReadingHistory?()
    }
}

/// 会話の画面の 1 ページ。読み取った時点の画面の画像・翻訳・返信案・メモと、動画が残っている時は「この時点の動画を見る」を出す
private struct ReadingMomentPage: View {
    /// 見せる時点
    let readingMoment: ReadingMoment
    /// この時点の取り込みの動画が残っているか
    let hasCaptureRecording: Bool
    /// 履歴を置くディレクトリの場所。画面の画像のファイルを読むのに使う
    let directoryURL: URL?
    /// 「この時点の動画を見る」を押した時の処理
    let showCaptureRecording: () -> Void
    /// メモを保存する処理。入力欄から離れた時と、このページが画面から消えた時 (ほかの時点へ送った・一覧へ戻った) に呼ぶ
    let saveMemo: (String) -> Void
    /// 入力中のメモ
    @State private var memo = ""
    /// メモの入力欄に入力しているか
    @FocusState private var isEditingMemo: Bool

    var body: some View {
        List {
            Section {
                ReadingMomentScreenImage(screenImage: readingMoment.screenImage, readingMomentID: readingMoment.id, directoryURL: directoryURL)
                if hasCaptureRecording {
                    Button(action: showCaptureRecording) {
                        // ja: この時点の動画を見る
                        Label("Watch the video at this moment", systemImage: "play.rectangle")
                    }
                    .foregroundStyle(.poppoAccent)
                    .accessibilityIdentifier("reading_moment_watch_video")
                }
            }
            .listRowBackground(Color.poppoSurface)
            ChatReadingResultSections(messages: readingMoment.messages, replySuggestions: readingMoment.replySuggestions)
            Section {
                // ja: この時点にメモを残す
                TextField(text: $memo, prompt: Text("Add a memo to this moment"), axis: .vertical) {
                    // ja: メモ
                    Text("Memo")
                }
                .focused($isEditingMemo)
                .accessibilityIdentifier("reading_moment_memo")
            } header: {
                // ja: メモ
                Text("Memo")
            }
            .listRowBackground(Color.poppoSurface)
        }
        // 複数行の入力欄では改行のキーでキーボードが閉じないため、送って閉じられるようにする
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            memo = readingMoment.memo ?? ""
        }
        .onChange(of: isEditingMemo) {
            if !isEditingMemo {
                saveMemoIfChanged()
            }
        }
        // 入力中のまま一覧へ戻った時は入力欄から離れたことが伝わらず、メモが残らなかったため (simtunnel で確かめた)
        .onDisappear {
            saveMemoIfChanged()
        }
    }

    /// 入力中のメモが保存されているメモと違う時だけ、保存する
    private func saveMemoIfChanged() {
        if memo != (readingMoment.memo ?? "") {
            saveMemo(memo)
        }
    }
}

/// 読み取った時点の画面の画像。本体アプリの中のファイルか、写真ライブラリの元のスクリーンショットを読み出して出す。
/// 読み出せない時 (画像を残していない・元のスクリーンショットが消された) は、その旨を出す
private struct ReadingMomentScreenImage: View {
    /// 画像の置き場所。残していない時は nil
    let screenImage: ScreenImage?
    /// 時点の id。本体アプリの中のファイルの名前を決める
    let readingMomentID: UUID
    /// 履歴を置くディレクトリの場所
    let directoryURL: URL?
    /// 読み出した画像。読み出す前と、読み出せなかった時は nil
    @State private var image: UIImage?
    /// 読み出し終えたか
    @State private var hasLoaded = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    // 360: 画像の下の翻訳が 1 画面目に見えるよう、画像の高さを画面の半分ほどに抑えるため (iPhone 17 の画面の高さは 874pt)
                    .frame(maxWidth: .infinity, maxHeight: 360)
                    .accessibilityIdentifier("reading_moment_screen_image")
            } else if hasLoaded {
                // ja: 画面の画像は見られません
                Text("The screen image isn't available")
                    .font(.footnote)
                    .foregroundStyle(.poppoSecondaryText)
                    .accessibilityIdentifier("reading_moment_screen_image_unavailable")
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
        .task(id: readingMomentID) {
            image = await loadReadingMomentScreenImage(screenImage: screenImage, readingMomentID: readingMomentID, directoryURL: directoryURL)
            hasLoaded = true
        }
    }
}

/// 読み取った時点 (readingMomentID) の画面の画像を、置き場所 (screenImage) から読み出して返す。読み出せない時は nil。
/// 写真ライブラリの元のスクリーンショットは、端末に無い時は iCloud から取る (利用者が見返すと選んだ画像のため)
private func loadReadingMomentScreenImage(screenImage: ScreenImage?, readingMomentID: UUID, directoryURL: URL?) async -> UIImage? {
    switch screenImage {
    case .appContainerFile:
        return directoryURL.flatMap { UIImage(contentsOfFile: screenImageFileURL(readingMomentID: readingMomentID, directoryURL: $0).path) }
    case .photoLibraryAsset(let localIdentifier):
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject else {
            return nil
        }
        // 幅 1200・高さ 2600: 画像は画面の幅いっぱいに出し、幅 440pt・3 倍の解像度の機種で約 1320px のため、それに近い大きさで読み出す
        guard
            case .success(let image) = await loadScreenshotImage(
                asset: asset,
                targetSize: CGSize(width: 1200, height: 2600),
                contentMode: .aspectFit,
                isNetworkAccessAllowed: true,
                progressHandler: nil
            )
        else {
            return nil
        }
        return image
    case nil:
        return nil
    }
}

nonisolated extension RecordingPosition: Identifiable {
    /// 動画の再生の表示 (sheet) を出し分けるための識別子。動画と位置の組で決まる
    var id: String {
        "\(captureRecordingID.uuidString)-\(String(describing: secondsFromStart))"
    }
}

/// 取り込みの動画 (fileURL) を、先頭から secondsFromStart 秒の所から再生する画面
private struct CaptureRecordingPlayerView: View {
    /// 動画のファイルの場所
    let fileURL: URL
    /// 再生を始める位置 (動画の先頭からの秒数)
    let secondsFromStart: Double
    /// 動画を再生するもの
    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .ignoresSafeArea()
            .accessibilityIdentifier("reading_moment_video_player")
            .task {
                let newPlayer = AVPlayer(url: fileURL)
                // 前後の許容 0: 読み取った時点の画面と同じ場面から見せるため (既定の許容では前の鍵の画面まで戻ることがある)
                await newPlayer.seek(to: CMTime(seconds: secondsFromStart, preferredTimescale: captureVideoTimescale), toleranceBefore: .zero, toleranceAfter: .zero)
                player = newPlayer
            }
    }
}
