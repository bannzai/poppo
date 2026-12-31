import SwiftUI

/// 読み取った時点の一覧。本体アプリの最初の画面の中身で、チャットを利用者が作ったセクションごとに分けて並べ、
/// 名前を読めなかった時点はその後に時点ごとに並べる。行を開くと会話の画面 (ReadingMomentPagesView) に進む。
/// 一覧の上に、「すべて」と、一覧に並ぶチャットのアイコンと名前のタブを横に並べる。チャットのタブを選ぶと、
/// 一覧の代わりにそのチャットの会話の画面を同じ場所に出し、「すべて」を選ぶと一覧に戻る (始めは「すべて」。選んだタブは保存しない)。
/// 検索欄に文字を入れると、タブを出さずに、当たる時点を新しい順に並べる。
/// 右上のメニューから、チャットを自分で足すこと、セクションを作る・消すこと、キーボードに並ぶ画面の訳文を先に作っておくかの切り替え、ライセンスの表記を見ること、履歴を全部消すことができる
/// (チャットのタブを見せている間は、代わりにそのチャットのメニューが出る)。
/// 開いた時と前面に戻った時に、残す期間を過ぎた記録を消してから読み直す。開いている間に取り込みが時点を保存した時は、消さずに読み直す
struct ReadingHistoryView: View {
    /// 本体アプリが前面にいるか。前面に戻った時に、期間を過ぎた記録を消して読み直すために見る
    @Environment(\.scenePhase) private var scenePhase
    /// 取り込みの controller。全部消す時に、取り込み中に覚えている時点と動画も捨てさせる。
    /// 開いている間に取り込みが履歴を変えた時 (readingHistoryRevision) に読み直すためにも見る
    @Environment(ScreenCaptureController.self) private var screenCaptureController
    /// 履歴を置くディレクトリの場所。作れない時は nil で、空の一覧を出す
    @State private var directoryURL = readingHistoryDirectoryURL()
    /// 残す期間の中の読み取った時点。新しい順
    @State private var readingMoments: [ReadingMoment] = []
    /// チャット。足した順
    @State private var chats: [Chat] = []
    /// セクション。作った順
    @State private var chatSections: [ChatSection] = []
    /// タブで選んだチャットの id。「すべて」を選んでいる時は nil。検索の間も持ち続け、検索をやめた時にそのタブへ戻す。
    /// 選んだチャットがタブに並ばなくなった時は、履歴を読み直す時に nil に戻す (後でそのチャットがタブに戻っても、勝手にそのタブへ移さない)
    @State private var selectedTabChatID: UUID?
    /// 検索欄の文字
    @State private var searchQuery = ""
    /// セクションの名前を入れる欄を出しているか
    @State private var isAddingChatSection = false
    /// 作るセクションの名前の入力中の文字
    @State private var newChatSectionName = ""
    /// 全部消すかを確かめる表示を出しているか
    @State private var isConfirmingDeleteAll = false
    /// チャットを足す画面を出しているか
    @State private var isAddingChat = false
    /// キーボードに並ぶ画面の、訳文を重ねた画像を、利用者が画像をタップする前に作っておくか (prefetchesScreenTranslationOverlays(userDefaults:) が読む値)
    @AppStorage(prefetchesScreenTranslationOverlaysUserDefaultsKey) private var prefetchesScreenTranslationOverlays =
        prefetchesScreenTranslationOverlaysByDefault
    /// ライセンスの表記の画面を出しているか
    @State private var isShowingLicenses = false
    /// 直前の操作 (チャットを足す・セクションを作る・消す・全部消す) が失敗したか
    @State private var failedToChangeReadingHistory = false

    var body: some View {
        content
            // ja: 発言・メモ・チャットの名前を検索
            .searchable(text: $searchQuery, prompt: Text("Search messages, memos, and chats"))
            .toolbar {
                if shownTabChatID == nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        historyMenu
                    }
                }
            }
            // チャットのタブの中身 (会話の画面と、時点の無いチャットの案内) は縦に送る一覧を持たず、iOS 27.0 の simulator では大きい題が描かれずに
            // 題の高さの空白だけが残った (タブの並びを横に送らない並びにすると題が出たため、横に送るタブの並びの ScrollView が関わっている。仕組みは確かめていない)。
            // 空白を残さず題を出すため、チャットのタブを見せている間は題を小さく右上のボタンの並びに出す (一覧から開く会話の画面と同じ大きさ)
            .navigationBarTitleDisplayMode(shownTabChatID == nil ? .automatic : .inline)
            // ja: セクションを作る
            .alert(Text("New section"), isPresented: $isAddingChatSection) {
                newChatSectionAlertActions
            } message: {
                // ja: チャットの画面のメニューからこのセクションへ移せます
                Text("You can move chats into this section from the menu on each chat")
            }
            .sheet(isPresented: $isShowingLicenses) {
                LicensesView()
            }
            .sheet(isPresented: $isAddingChat) {
                NewChatView { title, icon, targetLanguageIdentifier, chatPartnerRelationship in
                    changeReadingHistoryAndReload {
                        _ = try addChat(
                            id: UUID(),
                            title: title,
                            icon: icon,
                            targetLanguageIdentifier: targetLanguageIdentifier,
                            chatPartnerRelationship: chatPartnerRelationship,
                            directoryURL: $0
                        )
                    }
                }
            }
            .confirmationDialog(
                // ja: 読み取った履歴を全部消しますか
                Text("Delete all readings?"),
                isPresented: $isConfirmingDeleteAll,
                titleVisibility: .visible
            ) {
                deleteAllConfirmationActions
            } message: {
                // ja: 画面の画像・翻訳・返信案・メモ・取り込みの動画・チャット・セクションを全部消します
                //
                // 元に戻せません
                Text("Screen images, translations, replies, memos, capture videos, chats, and sections are all deleted\n\nThis can't be undone")
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if !isSearching, !tabChats.isEmpty {
                        chatTabs
                    }
                    if failedToChangeReadingHistory {
                        // ja: 履歴を変更できませんでした
                        Text("Couldn't update your readings")
                            .font(.footnote)
                            .foregroundStyle(.poppoError)
                            .padding(.horizontal)
                            .accessibilityIdentifier("reading_history_change_failed")
                    }
                }
            }
            .onAppear {
                reloadReadingHistory()
            }
            .onChange(of: scenePhase) {
                if scenePhase == .active {
                    reloadReadingHistory()
                }
            }
            .onChange(of: screenCaptureController.readingHistoryRevision) {
                loadReadingHistory()
            }
    }

    /// 検索欄に、空白のほかの文字があるか。ある間は、タブと一覧の代わりに検索の結果を出す
    private var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// タブに並べるチャット。左からの順
    private var tabChats: [Chat] {
        chatsInReadingHistoryTabs(chats: chats, chatSections: chatSections, readingMoments: readingMoments)
    }

    /// 一覧の代わりに会話の画面を見せているチャットの id。「すべて」のタブ (一覧) を見せている時と、検索の結果を見せている時は nil
    private var shownTabChatID: UUID? {
        isSearching ? nil : selectedTabChatID
    }

    /// 一覧の中身。検索欄に文字がある時は検索の結果、チャットのタブを選んでいる時はそのチャットの会話の画面、
    /// 見返す時点か利用者が自分で足したチャットがある時は一覧、どれも無い時は空の時の案内
    private var content: some View {
        Group {
            if isSearching {
                searchResults
            } else if let shownTabChatID {
                ReadingMomentPagesView(chatID: shownTabChatID, firstReadingMomentID: nil, onChangeReadingHistory: { loadReadingHistory() })
                    // タブを切り替えた時に、前のチャットの時点と選んでいたページを持ち越さず、選んだチャットを読み直させる
                    .id(shownTabChatID)
            } else if hasChatsShownInReadingHistory(chats: chats, readingMoments: readingMoments) {
                historyList
            } else {
                PoppoEmptyStateView(
                    // ja: まだ読み取りがありません
                    title: Text("No readings yet"),
                    // ja: スクリーンショットを読むか画面の取り込みを始めると読み取った翻訳と返信案がここに14日間残ります
                    description: Text("Read a screenshot or start screen capture and the translations and replies stay here for 14 days")
                ) {
                    EmptyView()
                }
                .accessibilityIdentifier("reading_history_empty")
            }
        }
    }

    /// 一覧の上のタブの並び。左から「すべて」(一覧) と、タブに並べるチャットのアイコンと名前を横に並べ、押すとそのタブを見せる。
    /// 見せているタブには枠を付ける (キーボードの上の段のチャットの並びの、選んだ印と同じ)
    private var chatTabs: some View {
        ScrollView(.horizontal) {
            // 8: 隣のタブと別の物に見える間隔 (会話の画面の時刻のチップの並びと同じ)
            HStack(spacing: 8) {
                chatTab(isSelected: shownTabChatID == nil, select: { selectedTabChatID = nil }) {
                    // ja: すべて
                    Text("All")
                }
                .accessibilityIdentifier("reading_history_tab_all")
                ForEach(tabChats) { chat in
                    chatTab(isSelected: shownTabChatID == chat.id, select: { selectedTabChatID = chat.id }) {
                        // 28: 上下の余白 (8) と合わせて、タブの高さを押せる面の最小の大きさ (poppoMinimumTapSize) にする
                        ChatIconView(title: chat.title, icon: chat.icon, diameter: 28)
                        Text(verbatim: chat.title)
                            // 140: 長い名前のタブが画面の幅 (最も狭い端末で 375pt) を占めず、隣のタブが見える幅。全角で 9 文字ほど入る
                            .frame(maxWidth: 140)
                    }
                    .accessibilityIdentifier("reading_history_tab_\(chat.title)")
                }
            }
            .padding(.horizontal)
            // 8: 上の検索欄と下の一覧から、タブの並びを離す (会話の画面の時刻のチップの並びと同じ)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
        // 下を通る一覧の行が、タブの間から透けて見えないようにする。
        // ShapeStyle の background は既定で safe area の外まで広がり、上の大きい題「Poppo」を塗りつぶすため、タブの並びの枠の中だけに塗る
        .background(.poppoBackground, ignoresSafeAreaEdges: [])
    }

    /// タブ 1 つ。label を横に並べて出し、押すと select を呼ぶ。isSelected (見せているタブ) の時は枠を付ける
    private func chatTab(isSelected: Bool, select: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: select) {
            // 6: アイコンと名前が 1 つのタブに見える間隔
            HStack(spacing: 6) {
                label()
            }
            .font(.subheadline)
            .lineLimit(1)
            .foregroundStyle(isSelected ? Color.poppoAccent : Color.poppoPrimaryText)
            // 12・8: タブの中身の周りに、押せる面として見える余白を取る (会話の画面の時刻のチップと同じ)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            // アイコンの無い「すべて」のタブも、チャットのタブと同じ押しやすい高さにする
            .frame(minHeight: poppoMinimumTapSize)
            .background(.poppoSurface, in: .capsule)
            .overlay {
                if isSelected {
                    // 2: キーボードの上の段のチャットの並びの、選んだ印の枠と同じ太さ
                    Capsule().strokeBorder(.poppoAccent, lineWidth: 2)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// 右上のメニュー。チャットを自分で足すこと、セクションを作る・消すこと、キーボードに並ぶ画面の訳文を先に作っておくかの切り替え、ライセンスの表記を見ること、履歴を全部消すことができる
    private var historyMenu: some View {
        Menu {
            Button {
                isAddingChat = true
            } label: {
                // ja: チャットを足す
                Label("New chat", systemImage: "plus.bubble")
            }
            .accessibilityIdentifier("reading_history_new_chat")
            Button {
                newChatSectionName = ""
                isAddingChatSection = true
            } label: {
                // ja: セクションを作る
                Label("New section", systemImage: "folder.badge.plus")
            }
            .accessibilityIdentifier("reading_history_new_section")
            if !chatSections.isEmpty {
                Menu {
                    ForEach(chatSections) { chatSection in
                        Button(role: .destructive) {
                            changeReadingHistoryAndReload { try deleteChatSection(sectionID: chatSection.id, directoryURL: $0) }
                        } label: {
                            Text(verbatim: chatSection.name)
                        }
                    }
                } label: {
                    // ja: セクションを消す
                    Label("Delete section", systemImage: "folder.badge.minus")
                }
            }
            Toggle(isOn: $prefetchesScreenTranslationOverlays) {
                // ja: キーボードの画像を先に訳しておく
                Label("Translate keyboard screens ahead", systemImage: "bolt")
            }
            .accessibilityIdentifier("reading_history_prefetch_screen_translation_overlays")
            Button {
                isShowingLicenses = true
            } label: {
                // ja: ライセンス
                Label("Licenses", systemImage: "doc.text")
            }
            .accessibilityIdentifier("reading_history_licenses")
            Button(role: .destructive) {
                isConfirmingDeleteAll = true
            } label: {
                // ja: 全部消す
                Label("Delete all", systemImage: "trash")
            }
            .accessibilityIdentifier("reading_history_delete_all")
        } label: {
            // ja: その他
            Label("More", systemImage: "ellipsis.circle")
        }
        .accessibilityIdentifier("reading_history_menu")
    }

    /// セクションの名前を入れる表示の操作 (名前の欄・作る・キャンセル)
    @ViewBuilder private var newChatSectionAlertActions: some View {
        // ja: 名前
        TextField(text: $newChatSectionName, prompt: Text("Name")) {
            // ja: セクションの名前
            Text("Section name")
        }
        .accessibilityIdentifier("reading_history_new_section_name")
        Button {
            changeReadingHistoryAndReload { _ = try addChatSection(id: UUID(), name: newChatSectionName, directoryURL: $0) }
        } label: {
            // ja: 作る
            Text("Create")
        }
        .accessibilityIdentifier("reading_history_new_section_create")
        Button(role: .cancel) {
        } label: {
            // ja: キャンセル
            Text("Cancel")
        }
    }

    /// 全部消すかを確かめる表示の操作
    private var deleteAllConfirmationActions: some View {
        Button(role: .destructive) {
            changeReadingHistoryAndReload { try screenCaptureController.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: $0) }
        } label: {
            // ja: 全部消す
            Text("Delete all")
        }
        .accessibilityIdentifier("reading_history_delete_all_confirm")
    }

    /// チャットをセクションごとに並べた一覧。セクションに置いていないチャット、作ったセクションの順に並べ、最後に名前を読めなかった時点を並べる
    private var historyList: some View {
        List {
            Section {
                ForEach(chatsInReadingHistorySection(sectionID: nil, chats: chats, readingMoments: readingMoments)) { chat in
                    chatRow(chat: chat)
                }
            }
            .listRowBackground(Color.poppoSurface)
            ForEach(chatSections) { chatSection in
                Section {
                    let sectionChats = chatsInReadingHistorySection(sectionID: chatSection.id, chats: chats, readingMoments: readingMoments)
                    if sectionChats.isEmpty {
                        // ja: チャットの画面のメニューから移せます
                        Text("Move chats here from the menu on each chat")
                            .font(.footnote)
                            .foregroundStyle(.poppoSecondaryText)
                    }
                    ForEach(sectionChats) { chat in
                        chatRow(chat: chat)
                    }
                } header: {
                    Text(verbatim: chatSection.name)
                }
                .listRowBackground(Color.poppoSurface)
            }
            let momentsWithoutChat = readingMomentsWithoutChat(readingMoments: readingMoments)
            if !momentsWithoutChat.isEmpty {
                Section {
                    ForEach(momentsWithoutChat) { readingMoment in
                        readingMomentRow(readingMoment: readingMoment)
                    }
                } header: {
                    // ja: チャットの名前を読めなかった時点
                    Text("Chat name not read")
                }
                .listRowBackground(Color.poppoSurface)
            }
        }
        .poppoScreenBackground()
        .accessibilityIdentifier("reading_history_list")
    }

    /// 検索の結果。当たった時点を新しい順に並べる。無い時はその案内を出す
    private var searchResults: some View {
        let results = searchReadingMoments(query: searchQuery, readingMoments: readingMoments, chats: chats)
        return Group {
            if results.isEmpty {
                ContentUnavailableView.search(text: searchQuery)
            } else {
                List {
                    ForEach(results) { readingMoment in
                        readingMomentRow(readingMoment: readingMoment)
                    }
                    .listRowBackground(Color.poppoSurface)
                }
                .poppoScreenBackground()
                .accessibilityIdentifier("reading_history_search_results")
            }
        }
    }

    /// チャットの行。アイコン・名前と、最後に読んだ時点の最後の発言の訳文と時刻を出し、開くとそのチャットの最後の時点から見せる
    private func chatRow(chat: Chat) -> some View {
        NavigationLink {
            ReadingMomentPagesView(
                chatID: chat.id,
                firstReadingMomentID: latestShownReadingMoment(chatID: chat.id, readingMoments: readingMoments)?.id,
                onChangeReadingHistory: nil
            )
        } label: {
            // 12: アイコンと、名前と訳文のかたまりが別の物に見えるよう、かたまりの中の行の間隔より広く空ける
            HStack(spacing: 12) {
                // 36: 名前と訳文 2 行までの行の高さに収まる大きさ
                ChatIconView(title: chat.title, icon: chat.icon, diameter: 36)
                readingHistoryRowLabel(
                    title: Text(verbatim: chat.title),
                    readingMoment: latestShownReadingMoment(chatID: chat.id, readingMoments: readingMoments)
                )
            }
        }
        .accessibilityIdentifier("reading_history_chat_\(chat.title)")
    }

    /// 時点の行 (名前を読めなかった時点と、検索の結果)。チャットの名前 (無い時は「名前を読めなかったチャット」) と、最後の発言の訳文と時刻を出す。
    /// 開くと、チャットがある時はそのチャットのこの時点から、無い時はこの時点だけを見せる
    private func readingMomentRow(readingMoment: ReadingMoment) -> some View {
        NavigationLink {
            ReadingMomentPagesView(chatID: readingMoment.chatID, firstReadingMomentID: readingMoment.id, onChangeReadingHistory: nil)
        } label: {
            readingHistoryRowLabel(
                title: chats.first { $0.id == readingMoment.chatID }.map { Text(verbatim: $0.title) }
                    // ja: 名前を読めなかったチャット
                    ?? Text("Unnamed chat"),
                readingMoment: readingMoment
            )
        }
        .accessibilityIdentifier("reading_history_moment_\(readingMoment.id.uuidString)")
    }

    /// 一覧の行の中身。title の下に、時点 (readingMoment) の最後の発言の訳文を 2 行まで出し、右上に読んだ時刻を出す
    private func readingHistoryRowLabel(title: Text, readingMoment: ReadingMoment?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                title
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let readingMoment {
                    Text(readingMoment.readAt, format: .dateTime.month().day().hour().minute())
                        .font(.caption)
                        .foregroundStyle(.poppoSecondaryText)
                }
            }
            if let lastMessage = readingMoment?.messages.last {
                Text(verbatim: lastMessage.translatedText)
                    .font(.subheadline)
                    .foregroundStyle(.poppoSecondaryText)
                    .lineLimit(2)
            }
        }
    }

    /// 残す期間を過ぎた記録を消してから、時点・チャット・セクションを読み直す。履歴の場所が無い時は空にする
    private func reloadReadingHistory() {
        guard let directoryURL else {
            return
        }
        // 消せない時も、残す期間の中の時点だけを読み出すため (loadReadingMoments)、一覧には期間を過ぎた時点を出さない。次に開いた時に消し直す
        try? removeExpiredReadingHistory(now: Date(), directoryURL: directoryURL)
        loadReadingHistory()
    }

    /// 時点・チャット・セクションを読み直す (残す期間を過ぎた記録は消さない。消すのは reloadReadingHistory)。
    /// 取り込みが時点を保存するたびに呼ばれるため、そのたびに記録のファイルを書き直さない
    private func loadReadingHistory() {
        guard let directoryURL else {
            return
        }
        readingMoments = loadReadingMoments(directoryURL: directoryURL, now: Date())
        chats = loadChats(directoryURL: directoryURL)
        chatSections = loadChatSections(directoryURL: directoryURL)
        selectedTabChatID = retainedReadingHistoryTabChatID(selectedChatID: selectedTabChatID, tabChats: tabChats)
    }

    /// 履歴に operation を行ってから読み直し、できたかを返す。失敗した時は、その旨を一覧の上に出す
    @discardableResult
    private func changeReadingHistoryAndReload(operation: (URL) throws -> Void) -> Bool {
        failedToChangeReadingHistory = !changeReadingHistory(directoryURL: directoryURL, operation: operation)
        reloadReadingHistory()
        return !failedToChangeReadingHistory
    }
}
