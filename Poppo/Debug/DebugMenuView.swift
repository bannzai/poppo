#if DEBUG
import Photos
import SwiftUI

/// 開発者メニュー。simulator では動かない処理 (翻訳・返信案の生成・言語のダウンロード・画面の取り込み) を通さずに、その先の画面を確かめるための入口。
/// DEBUG ビルドにだけ入る。書き換えるデータは、キーボードに渡す読み取り結果 (見本の保存と削除)、返信案を作るモデルの選択、翻訳を作る方法の選択、
/// 返信案を作るモデルの API キー (端末の Keychain)、写真ライブラリ (見本のスクリーンショットを足す。消さない)、
/// 見本の読み取りの画面で選び直した訳す先の言語と相手との関係 (本物の読み取りと取り込みでも使う選択)、
/// スクリーンショットからの読み取りの記録 (見本のチャットを読むと足し、消す操作ですべて消す。本物の読み取りの記録と同じ場所)、
/// 取り込みに同意したことの保存 (UserDefaults。取り消す操作で消す。本物の同意と同じ場所)、
/// 取り込みの記録の書き出し (一時フォルダに作る zip。書き出すたびに前のものを消す)、
/// キーボードの板の高さ (App Group の共有コンテナ。選ぶと書き、戻す操作で消す) だけ
struct DebugMenuView: View {
    /// 取り込みの状態。診断の記録を出すのに使う
    @Environment(ScreenCaptureController.self) private var screenCaptureController
    /// キーボードの出入りの合図の記録。回数と最後の時刻を出すのに使う
    @Environment(KeyboardVisibilityRecorder.self) private var keyboardVisibilityRecorder
    /// キーボードを出すための入力欄に入力している文。どこにも保存しない
    @State private var keyboardVisibilityText = ""
    /// キーボードの板の高さとして選んである値 (pt)。まだ選んでいない時は、この端末の画面の高さから決めた高さ (keyboardPanelHeightLimitedByScreen(screenHeight:isExpanded:) の、高くしていない時)
    @State private var selectedKeyboardPanelHeight = keyboardPanelHeightInUse(
        fileURL: keyboardPanelHeightFileURL(), screenHeight: debugScreenHeight(), isExpanded: false)
    /// キーボードを出すための入力欄に入力の焦点があるか。この画面のボタンで false にして、キーボードを引っ込める (Poppo のキーボードの閉じるボタンを使わずに、開発者メニューの操作だけで出し入れするため)
    @FocusState private var isKeyboardVisibilityTextFieldFocused: Bool
    /// 今保存してある読み取り結果。保存していない時は nil。この画面の操作の後と、画面を開いた時に読み直す
    @State private var savedLatestReading: LatestReading?
    /// 直前の読み取り結果の保存・削除が失敗した時のエラーの説明。成功した時と、まだ操作していない時は nil
    @State private var latestReadingOperationError: String?

    /// 返信案を作るモデルとして選ばれているもの。この画面で選んだ後と、画面を開いた時に読み直す
    @State private var replyModel = selectedReplyModel(userDefaults: .standard)
    /// 翻訳を作る方法として選ばれているもの。この画面で選んだ後と、画面を開いた時に読み直す
    @State private var translationMethod = selectedTranslationMethod(userDefaults: .standard)
    /// 選ぶ操作をして、発言を端末の外へ送ることの確認の返事を待っている、翻訳を作る方法と返信案を作るモデルの組。確認を出していない時は nil
    @State private var selectionWaitingForSendingConfirmation: ChatReadingSelection?
    /// 読み取りの方法として選ばれているもの。この画面で選んだ後と、画面を開いた時に読み直す
    @State private var chatReadingMethod = selectedChatReadingMethod(userDefaults: .standard)
    /// 画面の画像をモデルに直接渡す方法を選ぶ操作をして、画像を端末の外へ送ることの確認の返事を待っている間は true
    @State private var isWaitingForImageSendingConfirmation = false

    /// API キーの入力欄に入力している文。モデルごとに持ち、保存か削除をしたモデルの分は空に戻す。保存するまで端末には残らない
    @State private var enteredAPIKeys: [ReplyModel: String] = [:]
    /// API キーを Keychain に保存してあるモデル。この画面の操作の後と、画面を開いた時に読み直す
    @State private var replyModelsWithSavedAPIKey: Set<ReplyModel> = []
    /// 直前の API キーの保存か削除が失敗した時のエラーの説明 (API キーの値は入らない)。次の保存か削除が成功するまで残す。
    /// 直前の保存か削除が成功した時と、まだ操作していない時は nil
    @State private var apiKeyOperationError: String?
    /// 直前の、保存してある API キーの読み直しが失敗した時のエラーの説明 (API キーの値は入らない)。すべてのモデルを読めた時は nil
    @State private var apiKeyReloadError: String?

    /// 写真ライブラリに残っている見本のスクリーンショットの数。この画面の操作の後と、画面を開いた時に読み直す
    @State private var sampleScreenshotCount = 0
    /// 見本のスクリーンショットのうち、写真アプリがスクリーンショットの種別を付けたものの数。sampleScreenshotCount と同じ時に読み直す
    @State private var sampleScreenshotMarkedCount = 0
    /// 直前の見本のスクリーンショットの追加が失敗した時のエラーの説明。成功した時と、まだ操作していない時は nil
    @State private var sampleScreenshotError: String?
    /// 見本のスクリーンショットを足している間は true。足し終わるまで次の追加を始めず、見本が 2 組入らないようにする
    @State private var isAddingSampleScreenshots = false
    /// 写真ライブラリに見本のチャットの動画が残っているか。この画面の操作の後と、画面を開いた時に読み直す
    @State private var hasSampleChatVideo = false
    /// 見本のチャットの動画に、写真アプリが画面収録の種別を付けたか。hasSampleChatVideo と同じ時に読み直す
    @State private var sampleChatVideoIsScreenRecording = false
    /// 直前の見本のチャットの動画の追加が失敗した時のエラーの説明。成功した時と、まだ操作していない時は nil
    @State private var sampleChatVideoError: String?
    /// 見本のチャットの動画を足している間は true。足し終わるまで次の追加を始めず、動画が 2 本入らないようにする
    @State private var isAddingSampleChatVideo = false

    /// 残っている読み取った時点の数 (一覧に出さない、発言の無い時点も数える)。この画面の操作の後と、画面を開いた時に読み直す
    @State private var readingMomentCount = 0
    /// 直前の読み取った時点の履歴の操作 (見本を入れる・すべて消す) が失敗した時のエラーの説明。成功した時と、まだ操作していない時は nil
    @State private var readingHistoryError: String?

    /// 初回の案内を開いているか。案内を閉じても、案内を終えたかの保存は変えない
    @State private var isOnboardingPresented = false

    /// 読み取った時点の履歴に operation を行い、失敗した時はエラーの説明を readingHistoryError に入れて、時点の数を読み直す。
    /// operation は終わるまで待つ (見本を入れる操作は動画を書き終えるまで非同期に待つため)
    private func changeReadingHistoryAndReloadCount(operation: @escaping @MainActor (URL) async throws -> Void) {
        guard let directoryURL = readingHistoryDirectoryURL() else {
            readingHistoryError = "Application Support に履歴の場所を作れない"
            return
        }
        Task {
            do {
                try await operation(directoryURL)
                readingHistoryError = nil
            } catch {
                readingHistoryError = error.localizedDescription
            }
            reloadReadingMomentCount()
        }
    }

    /// 残っている読み取った時点の数を読み直す
    private func reloadReadingMomentCount() {
        // 0: 履歴の場所を作れない時は、読み取りの画面と取り込みも時点を残せず、時点が 1 件も無いのと同じため
        readingMomentCount = readingHistoryDirectoryURL().map { loadReadingMoments(directoryURL: $0, now: Date()).count } ?? 0
    }

    /// 写真ライブラリへのアクセスの許可を (まだ選んでいなければ) 求めてから、見本のスクリーンショットを足す。
    /// 足せなかった時は、エラーの説明を sampleScreenshotError に入れる。足している途中に呼ばれた時は何もしない
    private func addSampleScreenshots() async {
        guard !isAddingSampleScreenshots else {
            return
        }
        isAddingSampleScreenshots = true
        defer {
            isAddingSampleScreenshots = false
        }
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
            _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        do {
            try await addDebugSampleScreenshots()
            sampleScreenshotError = nil
        } catch {
            sampleScreenshotError = error.localizedDescription
        }
        reloadSampleStates()
    }

    /// 写真ライブラリに残っている見本のスクリーンショットの数と、見本のチャットの動画が残っているかを読み直す
    private func reloadSampleStates() {
        sampleScreenshotCount = debugSampleScreenshots().count
        sampleScreenshotMarkedCount = debugSampleScreenshotsMarkedAsScreenshotCount()
        hasSampleChatVideo = debugSampleChatVideo() != nil
        sampleChatVideoIsScreenRecording = debugSampleChatVideo()?.mediaSubtypes.contains(.videoScreenRecording) == true
    }

    /// 写真ライブラリへのアクセスの許可を (まだ選んでいなければ) 求めてから、見本のチャットの動画を足す。
    /// 足せなかった時は、エラーの説明を sampleChatVideoError に入れる。足している途中に呼ばれた時は何もしない
    private func addSampleChatVideo() async {
        guard !isAddingSampleChatVideo else {
            return
        }
        isAddingSampleChatVideo = true
        defer {
            isAddingSampleChatVideo = false
        }
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
            _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        do {
            try await addDebugSampleChatVideo()
            sampleChatVideoError = nil
        } catch {
            sampleChatVideoError = error.localizedDescription
        }
        reloadSampleStates()
    }

    /// 翻訳を作る方法と返信案を作るモデルとして selection を選んだことを保存し、この画面の表示を保存した後の値にする
    private func select(selection: ChatReadingSelection) {
        save(selectedTranslationMethod: selection.translationMethod, userDefaults: .standard)
        save(selectedReplyModel: selection.replyModel, userDefaults: .standard)
        translationMethod = selectedTranslationMethod(userDefaults: .standard)
        replyModel = selectedReplyModel(userDefaults: .standard)
    }

    /// selection を選ぶ操作をした時に、発言を端末の外へ送ることの確認が要れば確認を出し、要らなければそのまま選ぶ
    private func requestSelecting(selection: ChatReadingSelection) {
        if needsSendingConfirmation(
            selectingTranslationMethod: selection.translationMethod,
            selectingReplyModel: selection.replyModel,
            // 画像をモデルに渡す方法を選んでいる間も確認を出す: その後に文字を読む方法へ戻す操作では確認が出ないため、
            // 翻訳のためにも発言を送ることを、翻訳を作る方法を選ぶこの時に確かめる
            currentTranslationMethod: translationMethod,
            currentReplyModel: replyModel
        ) {
            selectionWaitingForSendingConfirmation = selection
        } else {
            select(selection: selection)
        }
    }

    /// 読み取りの方法として selectingChatReadingMethod を選んだことを保存し、この画面の表示を保存した後の値にする
    private func select(chatReadingMethod selectingChatReadingMethod: ChatReadingMethod) {
        save(selectedChatReadingMethod: selectingChatReadingMethod, userDefaults: .standard)
        chatReadingMethod = selectedChatReadingMethod(userDefaults: .standard)
    }

    /// 入力欄の文を、apiKeyReplyModel のモデルの API キーとして Keychain に保存する。前に保存したキーは上書きされる。
    /// 貼り付けた文の前後の空白と改行は取り除く。保存できた時は入力欄を空に戻す。
    /// 保存できなかった時は、エラーの説明を apiKeyOperationError に入れる (画面を開き直しても、次の保存か削除が成功するまで残る)
    private func saveEnteredAPIKey(apiKeyReplyModel: ReplyModel) {
        do {
            try save(
                apiKey: apiKey(enteredText: enteredAPIKeys[apiKeyReplyModel, default: ""]),
                replyModel: apiKeyReplyModel,
                keychainService: replyModelAPIKeyKeychainService
            )
            enteredAPIKeys[apiKeyReplyModel] = nil
            apiKeyOperationError = nil
        } catch {
            apiKeyOperationError = error.localizedDescription
        }
        reloadReplyModelsWithSavedAPIKey()
    }

    /// apiKeyReplyModel のモデルの API キーを Keychain から削除し、入力欄を空に戻す。保存していない時に実行しても何も起きない。
    /// 削除できなかった時は、エラーの説明を apiKeyOperationError に入れる (画面を開き直しても、次の保存か削除が成功するまで残る)
    private func deleteSavedAPIKey(apiKeyReplyModel: ReplyModel) {
        do {
            try deleteAPIKey(replyModel: apiKeyReplyModel, keychainService: replyModelAPIKeyKeychainService)
            enteredAPIKeys[apiKeyReplyModel] = nil
            apiKeyOperationError = nil
        } catch {
            apiKeyOperationError = error.localizedDescription
        }
        reloadReplyModelsWithSavedAPIKey()
    }

    /// API キーを保存してあるモデルを Keychain から読み直して replyModelsWithSavedAPIKey に入れる。
    /// 読めなかったモデルは保存していない扱いにし、エラーの説明を apiKeyReloadError に入れる。
    /// すべてのモデルを読めた時は apiKeyReloadError を nil にする。保存と削除の失敗の説明 (apiKeyOperationError) は変えない
    private func reloadReplyModelsWithSavedAPIKey() {
        apiKeyReloadError = nil
        replyModelsWithSavedAPIKey = Set(
            ReplyModel.allCases.filter { usesAPIKey(replyModel: $0) }.filter { apiKeyReplyModel in
                do {
                    return try loadAPIKey(replyModel: apiKeyReplyModel, keychainService: replyModelAPIKeyKeychainService) != nil
                } catch {
                    apiKeyReloadError = error.localizedDescription
                    return false
                }
            }
        )
    }

    var body: some View {
        ScrollViewReader { scrollViewProxy in
            menuList
                // iOS は、起動し直した後の 1 回目などに、キーボード拡張の仮の高さ (216pt) を先に知らせ、本当の高さを続けて知らせる。
                // List は 2 回目の知らせでは入力欄まで送らないため (iPhone SE の simulator、iOS 27 で 2026-12-30 に実測)、知らせのたびに送る。
                // 知らせを受けたその場で送ると入力欄が隠れたままになるため (同じ simulator で実測)、メインキューの次の順番で送る
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification).receive(on: DispatchQueue.main)) { _ in
                    if isKeyboardVisibilityTextFieldFocused {
                        scrollViewProxy.scrollTo(debugKeyboardVisibilityTextFieldID, anchor: .center)
                    }
                }
        }
    }

    /// 開発者メニューの項目の一覧
    private var menuList: some View {
        List {
            Section {
                ForEach(ReplyModel.allCases, id: \.self) { selectableReplyModel in
                    Button {
                        requestSelecting(selection: ChatReadingSelection(translationMethod: translationMethod, replyModel: selectableReplyModel))
                    } label: {
                        HStack {
                            Text(verbatim: debugMenuText(replyModel: selectableReplyModel))
                            Spacer()
                            if selectableReplyModel == replyModel {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                    .accessibilityIdentifier("debug_select_reply_model_\(selectableReplyModel.rawValue)")
                }
                LabeledContent {
                    Text(verbatim: debugMenuText(replyModel: replyModel))
                } label: {
                    Text(verbatim: "選ばれているモデル")
                }
                .accessibilityIdentifier("debug_selected_reply_model")
                LabeledContent {
                    Text(verbatim: canGenerateReplies(replyModel: replyModel) ? "使える" : "使えない")
                } label: {
                    Text(verbatim: "選ばれているモデルが今使えるか")
                }
                .accessibilityIdentifier("debug_selected_reply_model_availability")
            } header: {
                Text(verbatim: "返信案を作るモデル")
            } footer: {
                Text(
                    verbatim:
                        "選んだ後に読む画面 (スクリーンショットからの読み取りと、取り込み) の返信案を、選んだモデルが作る (下の「翻訳を作る方法」でモデルを選んでいる時は、翻訳も作る)。アプリを起動し直しても選んだままになる。選んだモデルが使えない時 (OpenAI と Gemini は API キーを保存していない時。Claude は simulator など App Attest を使えない端末の時) は、ほかのモデルに切り替えず、返信案なしで翻訳だけを出す (「翻訳を作る方法」でモデルを選んでいる時は、翻訳も出さずに読み取りを失敗にする)。「端末内」のほかを選ぶと、画面から読んだ発言がそのモデルの提供元のサーバーへ送られるため、選ぶ時に確認が出る (取り消すと選択は変わらない)"
                )
            }
            Section {
                ForEach(TranslationMethod.allCases, id: \.self) { selectableTranslationMethod in
                    Button {
                        requestSelecting(selection: ChatReadingSelection(translationMethod: selectableTranslationMethod, replyModel: replyModel))
                    } label: {
                        HStack {
                            Text(verbatim: debugMenuText(translationMethod: selectableTranslationMethod))
                            Spacer()
                            if selectableTranslationMethod == translationMethod {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                    .accessibilityIdentifier("debug_select_translation_method_\(selectableTranslationMethod.rawValue)")
                }
                LabeledContent {
                    Text(verbatim: debugMenuText(translationMethod: translationMethod))
                } label: {
                    Text(verbatim: "選ばれている方法")
                }
                .accessibilityIdentifier("debug_selected_translation_method")
            } header: {
                Text(verbatim: "翻訳を作る方法")
            } footer: {
                Text(verbatim: "選んだ後に読む画面 (スクリーンショットからの読み取りと、取り込み) の翻訳を、選んだ方法で作る (下の「読み取りの方法」で画像を選んでいる時は使わない)。アプリを起動し直しても選んだままになる。「返信案を作るモデル」を選ぶと、上で選んだモデルが翻訳と返信案 (文とその意味) を 1 回の呼び出しで作る。そのモデルが使えない時は Translation に切り替えず、読み取りを失敗にする。呼び出しが失敗した時は、翻訳も返信案も出ない。端末の外へ送るモデルを選んでいる時にこの方法を選ぶと、翻訳のためにも発言を送るため、確認が出る")
            }
            Section {
                ForEach(ChatReadingMethod.allCases, id: \.self) { selectableChatReadingMethod in
                    Button {
                        if needsSendingConfirmation(
                            selectingChatReadingMethod: selectableChatReadingMethod,
                            currentChatReadingMethod: chatReadingMethod,
                            replyModel: replyModel
                        ) {
                            isWaitingForImageSendingConfirmation = true
                        } else {
                            select(chatReadingMethod: selectableChatReadingMethod)
                        }
                    } label: {
                        HStack {
                            Text(verbatim: debugMenuText(chatReadingMethod: selectableChatReadingMethod))
                            Spacer()
                            if selectableChatReadingMethod == chatReadingMethod {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                    .accessibilityIdentifier("debug_select_chat_reading_method_\(selectableChatReadingMethod.rawValue)")
                }
                LabeledContent {
                    Text(verbatim: acceptsImages(replyModel: replyModel) ? "受け付ける" : "受け付けない")
                } label: {
                    Text(verbatim: "選ばれているモデルが画像を受け付けるか")
                }
                .accessibilityIdentifier("debug_selected_reply_model_accepts_images")
                if chatReadingMethod == .imageInput, !canReadImage(replyModel: replyModel) {
                    Text(verbatim: debugMenuImageInputUnavailableText(replyModel: replyModel))
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("debug_image_input_unavailable_reason")
                }
            } header: {
                Text(verbatim: "読み取りの方法")
            } footer: {
                Text(verbatim: "選んだ後に読む画面 (スクリーンショットからの読み取りと、取り込み) を、選んだ方法で読む。「画像をモデルに渡す」は、画面の画像を上で選んだモデルに渡し、発言と訳文と返信案をまとめて作らせる。選んだモデルが画像を受け付けない時と使えない時は、文字の読み取りに切り替えず、読み取りの失敗にする。取り込みの間は、Poppo のキーボードが映った画面を、キーボードとそのすぐ上の入力欄を切り落としてモデルに渡す。アプリを起動し直しても選んだままになる。端末の外へ送るモデルを選んでいる時に「画像をモデルに渡す」を選ぶと確認が出る")
            }
            .alert(
                Text(verbatim: "画面の画像を端末の外へ送る"),
                isPresented: $isWaitingForImageSendingConfirmation
            ) {
                Button {
                    select(chatReadingMethod: .imageInput)
                } label: {
                    Text(verbatim: "送ることを確かめて選ぶ")
                }
                .accessibilityIdentifier("debug_confirm_sending_images_outside_device")
                Button(role: .cancel) {
                } label: {
                    Text(verbatim: "取り消す")
                }
                .accessibilityIdentifier("debug_cancel_sending_images_outside_device")
            } message: {
                Text(verbatim: "「画像をモデルに渡す」を選ぶと、この後に読む画面 (スクリーンショットからの読み取りと、取り込み) の画像 (チャットの発言と、画面に写っているほかのものすべて) を、\(debugMenuSendingDestinationText(replyModel: replyModel)) へ送る。「文字を読み取る」を選び直すまで送り続ける")
            }
            Section {
                ForEach(ReplyModel.allCases.filter { usesAPIKey(replyModel: $0) }, id: \.self) { apiKeyReplyModel in
                    SecureField(
                        text: Binding(
                            get: { enteredAPIKeys[apiKeyReplyModel, default: ""] },
                            set: { enteredAPIKeys[apiKeyReplyModel] = $0 }
                        )
                    ) {
                        Text(verbatim: "\(debugMenuText(replyModel: apiKeyReplyModel)) の API キー")
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("debug_reply_model_api_key_field_\(apiKeyReplyModel.rawValue)")
                    Button {
                        saveEnteredAPIKey(apiKeyReplyModel: apiKeyReplyModel)
                    } label: {
                        Text(verbatim: "\(debugMenuText(replyModel: apiKeyReplyModel)) の API キーを保存する")
                    }
                    .disabled(apiKey(enteredText: enteredAPIKeys[apiKeyReplyModel, default: ""]).isEmpty)
                    .accessibilityIdentifier("debug_save_reply_model_api_key_\(apiKeyReplyModel.rawValue)")
                    Button(role: .destructive) {
                        deleteSavedAPIKey(apiKeyReplyModel: apiKeyReplyModel)
                    } label: {
                        Text(verbatim: "\(debugMenuText(replyModel: apiKeyReplyModel)) の API キーを消す")
                    }
                    .accessibilityIdentifier("debug_delete_reply_model_api_key_\(apiKeyReplyModel.rawValue)")
                    LabeledContent {
                        Text(verbatim: replyModelsWithSavedAPIKey.contains(apiKeyReplyModel) ? "保存済み" : "なし")
                    } label: {
                        Text(verbatim: "保存してある \(debugMenuText(replyModel: apiKeyReplyModel)) の API キー")
                    }
                    .accessibilityIdentifier("debug_reply_model_api_key_state_\(apiKeyReplyModel.rawValue)")
                }
                if let apiKeyOperationError {
                    Text(verbatim: apiKeyOperationError)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("debug_reply_model_api_key_error")
                }
                if let apiKeyReloadError {
                    Text(verbatim: apiKeyReloadError)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("debug_reply_model_api_key_reload_error")
                }
            } header: {
                Text(verbatim: "返信案を作るモデルの API キー")
            } footer: {
                Text(verbatim: "保存した API キーは、この端末の Keychain にだけ置く (ほかの端末へは移さない)。保存したキーの値はこの画面に出さない。費用の上限は、各社の画面でキーに付ける")
            }
            Section {
                NavigationLink {
                    DebugKeyboardTranslationSessionView()
                } label: {
                    Text(verbatim: "キーボードの翻訳の通しを確かめる (作り物のチャットの画面を流す)")
                }
                .accessibilityIdentifier("debug_open_keyboard_translation_session")
            } footer: {
                Text(verbatim: "本物のキーボードの「返信を書く」を押してから、返信案がキーボードに出るまでを simulator で確かめる")
            }
            Section {
                NavigationLink {
                    ChatReadingResultView(messages: debugSampleMessages, replySuggestions: debugSampleReplySuggestions)
                } label: {
                    Text(verbatim: "見本の読み取り結果を開く")
                }
                .accessibilityIdentifier("debug_open_sample_result")
                NavigationLink {
                    ChatReadingResultView(messages: debugSampleMessages, replySuggestions: [])
                } label: {
                    Text(verbatim: "見本の読み取り結果を開く (返信案なし)")
                }
                .accessibilityIdentifier("debug_open_sample_result_without_replies")
                NavigationLink {
                    // 訳す先の言語と相手との関係を選ぶ欄を、simulator (翻訳が動かない) で確かめるため、読み取りの処理の代わりに見本の読み取り結果を返す。
                    // 文字を読まない (行が無い) ため、チャットの名前を読めない読み取りとして、アプリ全体の言語と関係で読む
                    ChatReadingView(
                        screenshot: nil,
                        recognizeTextLines: { [] },
                        readChatContent: { debugSampleChatReadingContent(targetLanguage: $1, chatPartnerRelationship: $2, replyGuidance: $3) },
                        screenImage: nil,
                        loadScreenImageFileImage: nil
                    )
                } label: {
                    Text(verbatim: "見本の読み取り結果で読み取りの画面を開く (言語と相手との関係を選ぶ欄つき)")
                }
                .accessibilityIdentifier("debug_open_sample_chat_reading")
                ForEach(Array(DebugSampleChat.allCases.enumerated()), id: \.offset) { index, sampleChat in
                    NavigationLink {
                        // チャットごとに選んだ言語と関係で読むかを simulator で確かめるため、見本のチャットの画面を描いた画像を文字の読み取り (Vision) で読む。
                        // 翻訳は simulator で動かないため、翻訳と返信案は見本の読み取り結果を返す
                        ChatReadingView(
                            screenshot: nil,
                            recognizeTextLines: { try await recognizeTextLines(image: try debugSampleChatScreenImage(sampleChat: sampleChat)) },
                            readChatContent: { debugSampleChatReadingContent(targetLanguage: $1, chatPartnerRelationship: $2, replyGuidance: $3) },
                            screenImage: .appContainerFile,
                            loadScreenImageFileImage: { try debugSampleChatScreenImage(sampleChat: sampleChat) }
                        )
                    } label: {
                        Text(verbatim: "見本のチャット「\(sampleChat.title)」の画面を読んで読み取りの画面を開く")
                    }
                    .accessibilityIdentifier("debug_open_sample_chat_screen_\(index + 1)")
                }
                Button {
                    changeReadingHistoryAndReloadCount { try await addDebugReadingHistorySamples(now: Date(), directoryURL: $0) }
                } label: {
                    Text(verbatim: "読み取った時点の見本を入れる (複数のチャット・何日も前の時点・セクション)")
                }
                .accessibilityIdentifier("debug_add_reading_history_samples")
                Button {
                    changeReadingHistoryAndReloadCount { try addDebugUserMadeChatSamples(directoryURL: $0, keyboardChatsFileURL: keyboardChatsFileURL()) }
                } label: {
                    Text(verbatim: "自分で足したチャットの見本を入れる (アイコン 2 種類。キーボードの上の段の並びにも出る)")
                }
                .accessibilityIdentifier("debug_add_user_made_chat_samples")
                Button(role: .destructive) {
                    changeReadingHistoryAndReloadCount { try screenCaptureController.discardCaptureStateAndDeleteAllReadingHistory(directoryURL: $0) }
                } label: {
                    Text(verbatim: "読み取った時点の履歴をすべて消す")
                }
                .accessibilityIdentifier("debug_delete_reading_history")
                LabeledContent {
                    Text(verbatim: "\(readingMomentCount) 件")
                } label: {
                    Text(verbatim: "読み取った時点 (発言の無い時点も数える)")
                }
                .accessibilityIdentifier("debug_reading_moments_state")
                if let readingHistoryError {
                    Text(verbatim: readingHistoryError)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("debug_reading_history_error")
                }
                NavigationLink {
                    ChatReadingPhaseView(
                        phase: .needsLanguageDownload(
                            source: Locale.Language(identifier: "en"),
                            target: Locale.Language(identifier: "ja")
                        ),
                        downloadLanguage: { _, _ in },
                        retry: {}
                    )
                } label: {
                    Text(verbatim: "言語のダウンロードを促す画面を開く")
                }
                .accessibilityIdentifier("debug_open_language_download")
            } header: {
                Text(verbatim: "スクリーンショットからの読み取り")
            } footer: {
                Text(verbatim: "見本のチャットを読むと、読み取った時点 (画面の上部のチャットの名前・発言した人の名前・訳した言語) が 1 件増え、その名前のチャットが無ければ足す。読み取りはそのチャットで選んである言語と関係を使い、読み取りの画面で選び直すとそのチャットに残る。時点の件数はこの画面を開き直した時に読み直す")
            }
            Section {
                Button {
                    Task {
                        await addSampleScreenshots()
                    }
                } label: {
                    Text(verbatim: "見本のスクリーンショット (\(recentScreenshotsLimit) 枚) を写真に足す")
                }
                .disabled(isAddingSampleScreenshots)
                .accessibilityIdentifier("debug_add_sample_screenshots")
                LabeledContent {
                    Text(verbatim: "\(sampleScreenshotCount) 枚 (スクリーンショットの種別: \(sampleScreenshotMarkedCount) 枚)")
                } label: {
                    Text(verbatim: "写真にある見本")
                }
                .accessibilityIdentifier("debug_sample_screenshots_state")
                NavigationLink {
                    ScrollView {
                        ScreenshotGrid(
                            screenshots: debugSampleScreenshots(),
                            loadThumbnailImage: { asset, isNetworkAccessAllowed, progressHandler in
                                await loadScreenshotThumbnailImage(
                                    asset: asset,
                                    isNetworkAccessAllowed: isNetworkAccessAllowed,
                                    progressHandler: progressHandler
                                )
                            }
                        )
                        .padding()
                    }
                } label: {
                    Text(verbatim: "見本だけの一覧を開く")
                }
                .accessibilityIdentifier("debug_open_sample_screenshot_grid")
                NavigationLink {
                    ScrollView {
                        ScreenshotGrid(
                            screenshots: debugSampleScreenshots(),
                            loadThumbnailImage: { asset, isNetworkAccessAllowed, progressHandler in
                                await debugSampleScreenshotThumbnailImage(
                                    asset: asset,
                                    isNetworkAccessAllowed: isNetworkAccessAllowed,
                                    progressHandler: progressHandler
                                )
                            }
                        )
                        .padding()
                    }
                } label: {
                    Text(verbatim: "見本の一覧を、iCloud にだけある見本と読み出せない見本を混ぜて開く")
                }
                .accessibilityIdentifier("debug_open_sample_screenshot_grid_with_icloud")
                NavigationLink {
                    ScrollView {
                        LazyVGrid(columns: screenshotGridColumns, spacing: screenshotGridSpacing) {
                            ScreenshotThumbnailFrame(thumbnailState: .needsDownload, download: {})
                            // 0.4: 進み具合の棒が途中まで伸びた見た目を確かめるため
                            ScreenshotThumbnailFrame(thumbnailState: .downloading(fractionCompleted: 0.4), download: {})
                            ForEach(
                                [
                                    ScreenshotImageUnavailableReason.inCloudOnly,
                                    .cancelled,
                                    .failed(errorDescription: "PHPhotosErrorDomain 3164: 見本のエラーの内容"),
                                    .unknown,
                                ],
                                id: \.self
                            ) { reason in
                                ScreenshotThumbnailFrame(thumbnailState: .downloadFailed(reason: reason), download: {})
                            }
                        }
                        .padding()
                    }
                } label: {
                    Text(verbatim: "iCloud から取る縮小画像の見本を開く")
                }
                .accessibilityIdentifier("debug_open_download_thumbnails")
                if let sampleScreenshot = debugSampleScreenshots().first {
                    NavigationLink {
                        // 写真ライブラリのスクリーンショットから読んだ時点 (元の画像を指すだけで写しを置かない) を、会話の画面で開けるかを simulator で確かめるため、
                        // 見本の 1 枚を「スクリーンショットから読む」と同じ画像の置き場所で読む。翻訳は simulator で動かないため、翻訳と返信案は見本の読み取り結果を返す
                        ChatReadingView(
                            screenshot: sampleScreenshot,
                            recognizeTextLines: { try await recognizeTextLines(screenshot: sampleScreenshot) },
                            readChatContent: { debugSampleChatReadingContent(targetLanguage: $1, chatPartnerRelationship: $2, replyGuidance: $3) },
                            screenImage: .photoLibraryAsset(localIdentifier: sampleScreenshot.localIdentifier),
                            loadScreenImageFileImage: nil
                        )
                    } label: {
                        Text(verbatim: "見本のスクリーンショット (最も新しい 1 枚) を見本の読み取り結果で読む")
                    }
                    .accessibilityIdentifier("debug_read_sample_screenshot")
                }
                if let sampleScreenshotError {
                    Text(verbatim: sampleScreenshotError)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("debug_sample_screenshots_error")
                }
                Button {
                    Task {
                        await addSampleChatVideo()
                    }
                } label: {
                    Text(verbatim: "見本のチャットの動画を写真に足す")
                }
                .disabled(isAddingSampleChatVideo)
                .accessibilityIdentifier("debug_add_sample_chat_video")
                LabeledContent {
                    Text(verbatim: hasSampleChatVideo ? "あり (種別: \(sampleChatVideoIsScreenRecording ? "画面収録" : "ほかの動画"))" : "なし")
                } label: {
                    Text(verbatim: "写真にある見本の動画")
                }
                .accessibilityIdentifier("debug_sample_chat_video_state")
                if let sampleChatVideoError {
                    Text(verbatim: sampleChatVideoError)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("debug_sample_chat_video_error")
                }
            } header: {
                Text(verbatim: "スクリーンショットの一覧")
            } footer: {
                Text(
                    verbatim:
                        "simulator の写真にはスクリーンショットが無いため、番号を書いた見本を足して一覧とタップを確かめる。1 番が最も新しく、2 番は横長、5 番は正方形、ほかは縦長。足した見本は写真アプリで消す (すべて残っていれば足し直さない。一部を消した時は 1 組を足し直すので、残りも写真アプリで消す)。スクリーンショットの種別が付かなかった時は「見本だけの一覧を開く」で、同じ一覧の画面に見本を並べる。iCloud にだけある見本と読み出せない見本を混ぜた一覧では、3 番と 4 番を iCloud にだけある画像として扱い (3 番はダウンロードのボタンを押すと 2 秒かけて取れ、4 番は取れない)、7 番は読み出せない画像として一覧から外す。見本のチャットの動画は、\(DebugSampleChat.allCases.map { "「\($0.title)」" }.joined(separator: "・")) の画面を \(debugSampleChatVideoSecondsPerChat) 秒ずつ順に映し、一覧の絞り込みで動画を選ぶと並ぶ (画面収録の種別が付くかは状態の行の「種別」で見る)。すでに残っていれば足し直さない"
                )
            }
            Section {
                NavigationLink {
                    DebugChatScreenView(messages: debugChatScreenMessages, layout: .bubble)
                } label: {
                    Text(verbatim: "開発用のチャットの画面を開く")
                }
                .accessibilityIdentifier("debug_open_dev_chat_screen")
                NavigationLink {
                    DebugChatScreenView(messages: debugChatScrollThreadMessages, layout: .thread)
                } label: {
                    Text(verbatim: "スクロールを録る画面を開く (全員の発言が左に並ぶ形)")
                }
                .accessibilityIdentifier("debug_open_dev_chat_scroll_thread_screen")
                NavigationLink {
                    DebugChatScreenView(messages: debugChatScrollBubbleMessages, layout: .bubble)
                } label: {
                    Text(verbatim: "スクロールを録る画面を開く (吹き出しの形)")
                }
                .accessibilityIdentifier("debug_open_dev_chat_scroll_bubble_screen")
                NavigationLink {
                    DebugCaptureVideoReplayView()
                } label: {
                    Text(verbatim: "録画を取り込みの代わりに流す")
                }
                .accessibilityIdentifier("debug_open_capture_video_replay")
            } header: {
                Text(verbatim: "取り込みの録画で翻訳に回る文言を確かめる")
            } footer: {
                Text(
                    verbatim:
                        "開発用のチャットの画面で「保存」を押してから入力欄でキーボードを Poppo に切り替え、画面を録画する (手順は PoppoTests/CaptureVideoSamples/README.md)。録画を流すと、取り込みの代わりにその映像を読み取りの流れに通し、翻訳に渡された原文と、画面の正解の発言を比べた結果を出す。翻訳と返信案は画面の正解の訳と返信案を返す偽物で、本物の翻訳は呼ばない"
                )
            }
            Section {
                Button {
                    saveSampleLatestReading(capturedAt: Date(), replySuggestions: debugSampleReplySuggestions)
                } label: {
                    Text(verbatim: "見本の読み取り結果を保存 (今読んだ)")
                }
                .accessibilityIdentifier("debug_save_sample_reading")
                Button {
                    // 10 分前: 古い読み取り結果の表示 (5 分以上前) を確かめるため
                    saveSampleLatestReading(capturedAt: Date().addingTimeInterval(-600), replySuggestions: debugSampleReplySuggestions)
                } label: {
                    Text(verbatim: "見本の読み取り結果を保存 (10 分前に読んだ)")
                }
                .accessibilityIdentifier("debug_save_stale_sample_reading")
                Button {
                    saveSampleLatestReading(capturedAt: Date(), replySuggestions: [])
                } label: {
                    Text(verbatim: "見本の読み取り結果を保存 (返信案なし)")
                }
                .accessibilityIdentifier("debug_save_sample_reading_without_replies")
                Button(role: .destructive) {
                    deleteSavedLatestReading()
                } label: {
                    Text(verbatim: "読み取り結果を削除")
                }
                .accessibilityIdentifier("debug_delete_reading")
                // 実機では、実際の取り込みの状態 (扱い終えた翻訳の頼みの番号を含む) を書き換えてしまうため出さない
                #if targetEnvironment(simulator)
                Button {
                    saveDebugKeyboardCaptureStatus(isCapturing: true)
                } label: {
                    Text(verbatim: "キーボードに取り込み中と知らせる")
                }
                .accessibilityIdentifier("debug_save_keyboard_capturing_status")
                Button {
                    saveDebugKeyboardCaptureStatus(isCapturing: false)
                } label: {
                    Text(verbatim: "キーボードに取り込み中でないと知らせる")
                }
                .accessibilityIdentifier("debug_save_keyboard_not_capturing_status")
                Button {
                    saveSampleKeyboardScreens()
                } label: {
                    Text(verbatim: "見本の画面をキーボードに並べる")
                }
                .accessibilityIdentifier("debug_save_sample_keyboard_screens")
                Button(role: .destructive) {
                    deleteSavedKeyboardScreens()
                } label: {
                    Text(verbatim: "キーボードに並べた画面を消す")
                }
                .accessibilityIdentifier("debug_delete_keyboard_screens")
                #endif
                LabeledContent {
                    Text(verbatim: savedLatestReading.map { "あり (\($0.capturedAt.formatted(date: .omitted, time: .standard)) に読んだ)" } ?? "なし")
                } label: {
                    Text(verbatim: "保存してある読み取り結果")
                }
                .accessibilityIdentifier("debug_reading_state")
                if let latestReadingOperationError {
                    Text(verbatim: latestReadingOperationError)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("debug_reading_error")
                }
            } header: {
                Text(verbatim: "キーボードに渡す読み取り結果")
            } footer: {
                Text(
                    verbatim:
                        "保存した後に、入力欄でキーボードを Poppo に切り替えると表示を確かめられる。取り込みが止まった時と、アプリを終了して開き直した時に、保存した見本も削除される。キーボードは取り込み中でない時に取り込みを始める案内を出すため、simulator で残した画面と「返信を書く」のボタンを出すには「キーボードに取り込み中と知らせる」も押す (アプリを開き直すと取り込み中でない状態に戻る)。「見本の画面をキーボードに並べる」は、取り込み中に大きく変わった画面の代わりに、見本のチャットの画面をキーボードに出す (アプリを開き直すと消える)"
                )
            }
            Section {
                Button {
                    isOnboardingPresented = true
                } label: {
                    Text(verbatim: "初回の案内を開く")
                }
                .accessibilityIdentifier("debug_open_onboarding")
            } header: {
                Text(verbatim: "初回の案内")
            } footer: {
                Text(verbatim: "初回の起動と同じ案内を開く。「スキップ」か「はじめる」で閉じる")
            }
            Section {
                // 20: 指 1 回で見え方の違いが分かる刻み
                Stepper(
                    value: Binding(
                        get: { selectedKeyboardPanelHeight },
                        set: {
                            saveDebugKeyboardPanelHeight(
                                height: $0,
                                fileURL: keyboardPanelHeightFileURL(),
                                selectedKeyboardPanelHeight: &selectedKeyboardPanelHeight,
                                operationError: &latestReadingOperationError
                            )
                        }
                    ), in: keyboardPanelHeightRange, step: 20
                ) {
                    Text(verbatim: "キーボードの高さ \(Int(selectedKeyboardPanelHeight)) pt")
                }
                .accessibilityIdentifier("debug_keyboard_panel_height")
                Button {
                    resetDebugKeyboardPanelHeight(
                        fileURL: keyboardPanelHeightFileURL(),
                        screenHeight: debugScreenHeight(),
                        selectedKeyboardPanelHeight: &selectedKeyboardPanelHeight,
                        operationError: &latestReadingOperationError
                    )
                } label: {
                    Text(verbatim: "決めてある高さに戻す")
                }
                .accessibilityIdentifier("debug_reset_keyboard_panel_height")
            } header: {
                Text(verbatim: "キーボードの高さ")
            } footer: {
                Text(
                    verbatim: "Poppo のキーボードの板の高さを変える (\(Int(keyboardPanelHeightRange.lowerBound))〜\(Int(keyboardPanelHeightRange.upperBound)) pt。選ぶ前は、この端末の画面では \(Int(keyboardPanelHeightLimitedByScreen(screenHeight: debugScreenHeight(), isExpanded: false))) pt)。"
                        + "変えた後は、キーボードを出し直す (出し直した時に高さが変わるかは、実機で確かめていない)。「決めてある高さに戻す」は、選んだ高さを消す"
                )
            }
            Section {
                Button {
                    forgetScreenCaptureConsent(userDefaults: .standard)
                } label: {
                    Text(verbatim: "取り込みの同意を取り消す")
                }
                .accessibilityIdentifier("debug_forget_capture_consent")
                NavigationLink {
                    Color.clear
                        .safeAreaInset(edge: .bottom) {
                            ScreenCaptureCapturingBar(failedToStop: false, stop: {})
                        }
                } label: {
                    Text(verbatim: "取り込み中の表示を開く")
                }
                .accessibilityIdentifier("debug_open_capture_capturing")
                NavigationLink {
                    Color.clear
                        .safeAreaInset(edge: .bottom) {
                            ScreenCaptureCapturingBar(failedToStop: true, stop: {})
                        }
                } label: {
                    Text(verbatim: "取り込み中の表示を開く (止められなかった後)")
                }
                .accessibilityIdentifier("debug_open_capture_capturing_stop_failed")
                NavigationLink {
                    Color.clear
                        .safeAreaInset(edge: .bottom) {
                            TranslationLanguageDownloadBar(
                                source: Locale.Language(identifier: "en"),
                                target: Locale.Language(identifier: "ja"),
                                finishDownload: {}
                            )
                        }
                } label: {
                    Text(verbatim: "取り込みの翻訳用の言語が無い時の表示を開く")
                }
                .accessibilityIdentifier("debug_open_capture_language_download")
            } header: {
                Text(verbatim: "画面の取り込みの画面")
            } footer: {
                Text(verbatim: "同意を取り消すと、次に最初の画面の「画面の取り込み」を押した時に、初回と同じ同意のアラートが出る")
            }
            Section {
                NavigationLink {
                    DebugCaptureRecordingExportView()
                } label: {
                    Text(verbatim: "取り込みの記録を書き出す")
                }
                .accessibilityIdentifier("debug_open_capture_export")
            } header: {
                Text(verbatim: "取り込みの記録の書き出し")
            } footer: {
                Text(verbatim: "1 回の取り込みの動画・読み取った時点・診断の記録を 1 つの zip にして、AirDrop などで Mac へ渡す")
            }
            Section {
                if let diagnostics = screenCaptureController.diagnostics {
                    DebugScreenCaptureDiagnosticsRows(diagnostics: diagnostics)
                } else {
                    Text(verbatim: "記録なし (まだ取り込みを始めていない)")
                        .accessibilityIdentifier("debug_capture_no_diagnostics")
                }
                if let stopFailureDescription = screenCaptureController.stopFailureDescription {
                    LabeledContent {
                        Text(verbatim: stopFailureDescription)
                    } label: {
                        Text(verbatim: "停止の操作の失敗 (取り込みは続いているかもしれない)")
                    }
                    .accessibilityIdentifier("debug_capture_stop_failure")
                }
            } header: {
                Text(verbatim: "画面の取り込みの診断の記録")
            } footer: {
                Text(verbatim: "直近の 1 回の取り込みの記録。始めた時刻があり、止めた時刻が「なし」のまま取り込み中の表示が出ていない時は、止まる前にアプリが終了している。翻訳・返信案の生成・保存は、キーボードで「返信を書く」を頼まれるたびに 1 回進む。文字の読み取りと、発言が無かった・キーボードが映っていた・直近の読み取り結果が映っていた回数は、頼みで読んだ画面ごとに進む。取り込みの途中で返信案を作るモデルを選び直すと、返信案の生成の回数には選び直す前のモデルの分も入る")
            }
            Section {
                DebugKeyboardVisibilityEventRow(
                    title: "キーボードが出た合図",
                    eventDiagnostics: keyboardVisibilityRecorder.diagnostics.appeared
                )
                .accessibilityIdentifier("debug_keyboard_appeared")
                DebugKeyboardVisibilityEventRow(
                    title: "キーボードが出ている合図",
                    // 一度も受け取っていない時 (記録が nil) は 0 回と出す
                    eventDiagnostics: keyboardVisibilityRecorder.diagnostics.shown ?? KeyboardVisibilityEventDiagnostics()
                )
                .accessibilityIdentifier("debug_keyboard_shown")
                DebugKeyboardVisibilityEventRow(
                    title: "キーボードが引っ込んだ合図",
                    eventDiagnostics: keyboardVisibilityRecorder.diagnostics.disappeared
                )
                .accessibilityIdentifier("debug_keyboard_disappeared")
                DebugKeyboardCoverageRows(coverageDiagnostics: keyboardVisibilityRecorder.diagnostics.coverage)
                if let saveFailureDescription = keyboardVisibilityRecorder.saveFailureDescription {
                    Text(verbatim: "記録の保存の失敗: \(saveFailureDescription)")
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("debug_keyboard_visibility_save_failure")
                }
                Button {
                    isKeyboardVisibilityTextFieldFocused = false
                } label: {
                    Text(verbatim: "キーボードを引っ込める")
                }
                .accessibilityIdentifier("debug_keyboard_visibility_dismiss")
                TextField(text: $keyboardVisibilityText) {
                    Text(verbatim: "ここを押してキーボードを出す")
                }
                .focused($isKeyboardVisibilityTextFieldFocused)
                .accessibilityIdentifier(debugKeyboardVisibilityTextFieldID)
                .id(debugKeyboardVisibilityTextFieldID)
                NavigationLink {
                    DebugKeyboardSignalLogView()
                } label: {
                    Text(verbatim: "キーボードの出来事の控えを開く")
                }
                .accessibilityIdentifier("debug_open_keyboard_signal_log")
            } header: {
                Text(verbatim: "キーボードの出入りの診断の記録")
            } footer: {
                Text(verbatim: "Poppo のキーボードが出た・引っ込んだ時と、出ている間 \(Int(keyboardShownSignalInterval)) 秒ごとにキーボードから届いた合図の回数と最後の時刻。覆う範囲は、キーボードが出た後と出ている間に大きさが変わった時に届いた、キーボードが測った値 (point。画面の上端から測る) の最後の 1 回。記録は端末に残し、本体アプリを起動し直しても続きから数える。下の入力欄で Poppo のキーボードに切り替えると確かめられる")
            }
            Section {
                LabeledContent {
                    Text(verbatim: "\(screenCaptureController.screenTranslationOverlayEvents.count)")
                        .accessibilityIdentifier("debug_screen_translation_overlay_event_count")
                } label: {
                    Text(verbatim: "控えた出来事の数")
                }
                if !screenCaptureController.screenTranslationOverlayEvents.isEmpty {
                    Text(
                        verbatim: screenCaptureController.screenTranslationOverlayEvents
                            .map { "\($0.date.formatted(date: .omitted, time: .standard)) 画面 \($0.screenNumber) \($0.event)" }
                            .joined(separator: "\n")
                    )
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .accessibilityIdentifier("debug_screen_translation_overlay_events")
                }
            } header: {
                Text(verbatim: "訳文を重ねた画像の頼みの控え")
            } footer: {
                Text(
                    verbatim: "キーボードで画面の画像をタップした時の頼みについて、本体アプリで起きたことを、起きた順に「時刻 画面の番号 起きたこと」で並べる (新しい方から \(screenTranslationOverlayEventLimit) 件)。"
                        + "started は作り始めた、wroteImage は画像を書いた、wroteFailure は作れなかった (か画像を書けなかった) 理由を書いた、ignored… は始めなかった理由。"
                        + "startedPrefetch は、タップされる前に先に作り始めた (キーボードが映っている間の、新しい \(screenTranslationOverlayPrefetchCount) 枚)、droppedPrefetchForNewerScreen は、もっと新しい画面を優先して止めた。"
                        + "wroteFailure は理由を書けた時だけで、書けなかった時は failedToWriteFailure。"
                        + "訳文を重ねるタップをしたのに、そのタップの時刻の started・ignored… の行が無い時は、頼みが本体アプリに届いていない "
                        + "(訳文を消すタップと、フルアクセスが無い時のタップは、頼みを送らないため増えない)。本体アプリを終了すると消える"
                )
            }
            Section {
                NavigationLink {
                    DebugScreenshotDetectionLogView()
                } label: {
                    Text(verbatim: "スクリーンショットの検知の控えを開く")
                }
                .accessibilityIdentifier("debug_open_screenshot_detection_log")
            } header: {
                Text(verbatim: "スクリーンショットの検知")
            } footer: {
                Text(verbatim: "キーボードを出している状態で撮ったスクリーンショットを、本体アプリとキーボードが検知できるかを実機で確かめる。画面の取り込みを始め、ほかのアプリで Poppo のキーボードを出してスクリーンショットを撮った後に、ここで控えを見る")
            }
            Section {
                NavigationLink {
                    List {
                        DebugScreenCaptureDiagnosticsRows(diagnostics: debugSampleDiagnostics)
                    }
                } label: {
                    Text(verbatim: "診断の記録の見本を開く")
                }
                .accessibilityIdentifier("debug_open_sample_diagnostics")
            } header: {
                Text(verbatim: "診断の記録の表示")
            } footer: {
                Text(verbatim: "simulator では取り込みが始まらず記録が出ないため、見本の値で表示を確かめる")
            }
        }
        .navigationTitle(Text(verbatim: "開発者メニュー"))
        .fullScreenCover(isPresented: $isOnboardingPresented) {
            OnboardingView(finish: { isOnboardingPresented = false })
        }
        .onAppear {
            debugKeyboardSignalLogger.start()
            reloadSavedLatestReading()
            replyModel = selectedReplyModel(userDefaults: .standard)
            translationMethod = selectedTranslationMethod(userDefaults: .standard)
            chatReadingMethod = selectedChatReadingMethod(userDefaults: .standard)
            reloadReplyModelsWithSavedAPIKey()
            reloadSampleStates()
            reloadReadingMomentCount()
        }
        .alert(
            Text(verbatim: "発言を端末の外へ送る"),
            isPresented: Binding(
                get: { selectionWaitingForSendingConfirmation != nil },
                set: { isPresented in
                    if !isPresented {
                        selectionWaitingForSendingConfirmation = nil
                    }
                }
            ),
            presenting: selectionWaitingForSendingConfirmation
        ) { confirmingSelection in
            Button {
                select(selection: confirmingSelection)
            } label: {
                Text(verbatim: "送ることを確かめて選ぶ")
            }
            .accessibilityIdentifier("debug_confirm_sending_messages_outside_device")
            Button(role: .cancel) {
            } label: {
                Text(verbatim: "取り消す")
            }
            .accessibilityIdentifier("debug_cancel_sending_messages_outside_device")
        } message: { confirmingSelection in
            Text(
                verbatim:
                    "\(debugMenuText(replyModel: confirmingSelection.replyModel)) で\(debugMenuSendingPurposeText(translationMethod: confirmingSelection.translationMethod))を作るよう選ぶと、この後に読む画面 (スクリーンショットからの読み取りと、取り込み) から読んだチャットの発言 (相手の発言を含む) を、\(debugMenuSendingPurposeText(translationMethod: confirmingSelection.translationMethod))を作るために \(debugMenuSendingDestinationText(replyModel: confirmingSelection.replyModel)) へ送る。\(chatReadingMethod == .imageInput ? "読み取りの方法が「画像をモデルに渡す」のため、発言ではなく画面の画像 (画面に写っているものすべて) を送る。" : "")選び直すまで送り続ける"
            )
        }
    }

    /// 見本の読み取り結果を、キーボードが読む場所に保存する。capturedAt は読んだ時刻、replySuggestions は返信案。
    /// 何度実行しても、最後に保存した 1 つだけが残る
    private func saveSampleLatestReading(capturedAt: Date, replySuggestions: [ReplySuggestion]) {
        guard let fileURL = latestReadingFileURL() else {
            latestReadingOperationError = debugAppGroupUnavailableMessage
            return
        }
        do {
            try save(
                latestReading: LatestReading(capturedAt: capturedAt, messages: debugSampleMessages, replySuggestions: replySuggestions),
                fileURL: fileURL
            )
            latestReadingOperationError = nil
        } catch {
            latestReadingOperationError = error.localizedDescription
        }
        reloadSavedLatestReading()
    }

    /// キーボードが読む取り込みの状態を、取り込み中か (isCapturing) だけを決めて、頼みを扱っていない状態で置く。何度実行しても同じ状態になる。
    /// simulator では取り込みが始まらないため、取り込み中のキーボードの表示を確かめるのに使う
    private func saveDebugKeyboardCaptureStatus(isCapturing: Bool) {
        guard let fileURL = keyboardCaptureStatusFileURL() else {
            latestReadingOperationError = debugAppGroupUnavailableMessage
            return
        }
        do {
            try save(
                keyboardCaptureStatus: KeyboardCaptureStatus(
                    captureStartedAt: isCapturing ? Date() : nil,
                    receivedTranslationRequestNumber: nil,
                    handledTranslationRequestNumber: nil,
                    handledTranslationRequestFailure: nil
                ),
                fileURL: fileURL
            )
            latestReadingOperationError = nil
        } catch {
            latestReadingOperationError = error.localizedDescription
        }
    }

    #if targetEnvironment(simulator)
    /// キーボードに並べる画面として、見本のチャットの画面 (DebugSampleChat の全部) を、今の 1 秒ずつ前の時刻に残した画面として置く。
    /// 前に並べた画面は消してから置くため、何度実行しても見本の画面だけが並ぶ。
    /// simulator では取り込みが始まらないため、キーボードに残した画面を 1 枚ずつ出す表示と、横に送る操作を確かめるのに使う
    private func saveSampleKeyboardScreens() {
        guard let keyboardScreensDirectoryURL = keyboardScreensDirectoryURL() else {
            latestReadingOperationError = debugAppGroupUnavailableMessage
            return
        }
        do {
            try deleteKeyboardScreens(keyboardScreensDirectoryURL: keyboardScreensDirectoryURL, captureScreensDirectoryURL: captureScreensDirectoryURL())
            _ = try DebugSampleChat.allCases.enumerated().reduce(into: [KeyboardScreen]()) { screens, sampleChat in
                let image = try debugSampleChatScreenImage(sampleChat: sampleChat.element)
                guard let thumbnail = makeKeyboardScreenImage(image: image, verticalRange: 0...1, width: keyboardScreenThumbnailWidth),
                    let largeImage = makeKeyboardScreenImage(image: image, verticalRange: 0...1, width: keyboardScreenLargeImageWidth)
                else {
                    throw CocoaError(.fileWriteUnknown)
                }
                // 並べる順 (古い順) に 1 秒ずつ空ける: 最後の見本が 1 秒前
                let capturedAt = Date().addingTimeInterval(TimeInterval(sampleChat.offset - DebugSampleChat.allCases.count))
                screens = try saveKeyboardScreen(
                    keyboardScreen: KeyboardScreen(number: keyboardScreenNumber(capturedAt: capturedAt, previousNumber: screens.last?.number), capturedAt: capturedAt),
                    image: image,
                    thumbnail: thumbnail,
                    largeImage: largeImage,
                    cropRange: KeyboardScreenCropRange(topEdge: 0, bottomEdge: 1, visibleBottomEdge: 1),
                    screens: screens,
                    keyboardScreensDirectoryURL: keyboardScreensDirectoryURL,
                    captureScreensDirectoryURL: captureScreensDirectoryURL()
                )
            }
            latestReadingOperationError = nil
        } catch {
            latestReadingOperationError = error.localizedDescription
        }
    }

    /// キーボードに並べた画面を消す。並べていない時に実行しても何も起きない
    private func deleteSavedKeyboardScreens() {
        guard let keyboardScreensDirectoryURL = keyboardScreensDirectoryURL() else {
            latestReadingOperationError = debugAppGroupUnavailableMessage
            return
        }
        do {
            try deleteKeyboardScreens(keyboardScreensDirectoryURL: keyboardScreensDirectoryURL, captureScreensDirectoryURL: captureScreensDirectoryURL())
            latestReadingOperationError = nil
        } catch {
            latestReadingOperationError = error.localizedDescription
        }
    }
    #endif

    /// 保存してある読み取り結果を削除する。保存していない時に実行しても何も起きない
    private func deleteSavedLatestReading() {
        guard let fileURL = latestReadingFileURL() else {
            latestReadingOperationError = debugAppGroupUnavailableMessage
            return
        }
        do {
            try deleteLatestReading(fileURL: fileURL)
            latestReadingOperationError = nil
        } catch {
            latestReadingOperationError = error.localizedDescription
        }
        reloadSavedLatestReading()
    }

    /// 保存してある読み取り結果を読み直して savedLatestReading に入れる
    private func reloadSavedLatestReading() {
        savedLatestReading = latestReadingFileURL().flatMap { loadLatestReading(fileURL: $0) }
    }
}

/// 開発者メニューの、キーボードを出すための入力欄を指す識別子。一覧を入力欄まで送る時と、画面の操作のツールから探す時に使う
private let debugKeyboardVisibilityTextFieldID = "debug_keyboard_visibility_text_field"

/// キーボードの出入りの合図 1 種類の記録を、開発者メニューの 1 行として出す。受け取った回数と最後の時刻を縦に並べる
struct DebugKeyboardVisibilityEventRow: View {
    /// 合図の名前
    let title: String
    /// 表示する合図の記録
    let eventDiagnostics: KeyboardVisibilityEventDiagnostics

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title)
            Text(verbatim: "\(eventDiagnostics.receivedCount) 回 (最後: \(debugDiagnosticsText(date: eventDiagnostics.lastReceivedAt)))")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// キーボードが画面を覆う範囲の合図の記録を、開発者メニューの行として並べる。Section の中に置く。
/// 受け取った回数と最後の時刻、状態の値の読み取りの結果、キーボードが値を置けなかった合図の回数、取り出した値を、測り方の候補ごとに出す
struct DebugKeyboardCoverageRows: View {
    /// 表示する記録。一度も受け取っていない時は nil
    let coverageDiagnostics: KeyboardCoverageDiagnostics?

    var body: some View {
        LabeledContent {
            // ?? 0: 一度も受け取っていない時 (記録が nil) は 0 回と出す
            Text(verbatim: "\(coverageDiagnostics?.receivedCount ?? 0) 回 (最後: \(debugDiagnosticsText(date: coverageDiagnostics?.lastReceivedAt)))")
        } label: {
            Text(verbatim: "覆う範囲の合図")
        }
        .accessibilityIdentifier("debug_keyboard_coverage_received")
        LabeledContent {
            Text(verbatim: debugKeyboardCoverageStateText(coverageDiagnostics: coverageDiagnostics))
        } label: {
            Text(verbatim: "状態の値の読み取り")
        }
        .accessibilityIdentifier("debug_keyboard_coverage_state")
        LabeledContent {
            // ?? 0: 一度も受け取っていない時 (記録が nil) は 0 回と出す
            Text(verbatim: "\(coverageDiagnostics?.stateNotSetCount ?? 0) 回")
        } label: {
            Text(verbatim: "キーボードが値を置けなかった合図")
        }
        .accessibilityIdentifier("debug_keyboard_coverage_state_not_set")
        LabeledContent {
            Text(verbatim: debugKeyboardCoverageText(point: coverageDiagnostics?.lastCoverage?.keyboardTopY))
        } label: {
            Text(verbatim: "キーボードの上端 (画面の上端から)")
        }
        .accessibilityIdentifier("debug_keyboard_coverage_top")
        LabeledContent {
            Text(
                verbatim: debugKeyboardCoverageText(
                    point: coverageDiagnostics?.lastCoverage.flatMap(debugKeyboardCoveredHeight(keyboardCoverage:))
                )
            )
        } label: {
            Text(verbatim: "覆う高さ (画面の高さ − 上端)")
        }
        .accessibilityIdentifier("debug_keyboard_coverage_covered_height")
        LabeledContent {
            Text(verbatim: debugKeyboardCoverageText(point: coverageDiagnostics?.lastCoverage?.viewHeight))
        } label: {
            Text(verbatim: "キーボードの view の高さ")
        }
        .accessibilityIdentifier("debug_keyboard_coverage_view_height")
        LabeledContent {
            Text(verbatim: debugKeyboardCoverageText(point: coverageDiagnostics?.lastCoverage?.windowHeight))
        } label: {
            Text(verbatim: "キーボードの window の高さ")
        }
        .accessibilityIdentifier("debug_keyboard_coverage_window_height")
        LabeledContent {
            Text(verbatim: debugKeyboardCoverageText(point: coverageDiagnostics?.lastCoverage?.screenHeight))
        } label: {
            Text(verbatim: "画面の高さ")
        }
        .accessibilityIdentifier("debug_keyboard_coverage_screen_height")
    }
}

/// キーボードが画面を覆う高さ (画面の高さ − キーボードの上端) を point で返す。どちらかを測れなかった時は nil
func debugKeyboardCoveredHeight(keyboardCoverage: KeyboardCoverage) -> Double? {
    keyboardCoverage.screenHeight.flatMap { screenHeight in keyboardCoverage.keyboardTopY.map { screenHeight - $0 } }
}

/// 覆う範囲の 1 つの値 (point) を開発者メニューに出す文にして返す。値が無い時は「なし」
private func debugKeyboardCoverageText(point: Double?) -> String {
    point.map { "\($0.formatted(.number.precision(.fractionLength(1)))) pt" } ?? "なし"
}

/// 覆う範囲の合図を最後に受け取った時の、状態の値の読み取りの結果を開発者メニューに出す文にして返す。
/// 読めた時は状態の値を 16 進で、読めなかった時は読み取りの status を出す (値を取り出せなかった時に、キーボードが値を置けていない (0) のか、値が壊れているのかを見分けるため)。
/// 最後の合図が、キーボードが値を置けなかった合図だった時は、そのことを出す (置けなかった回数は、後で置けた時にも残るよう別の行に出す)
func debugKeyboardCoverageStateText(coverageDiagnostics: KeyboardCoverageDiagnostics?) -> String {
    guard let coverageDiagnostics else {
        return "なし"
    }
    if coverageDiagnostics.lastStateWasNotSet {
        return "キーボードが値を置けなかった"
    }
    guard let lastState = coverageDiagnostics.lastState else {
        return "読めない (status \(coverageDiagnostics.lastReadStatus.map { String($0) } ?? "なし"))"
    }
    return "0x\(String(lastState, radix: 16, uppercase: true))"
}

/// 診断の記録 1 つの中身を、開発者メニューの行として並べる。List か Section の中に置く
struct DebugScreenCaptureDiagnosticsRows: View {
    /// 表示する診断の記録
    let diagnostics: ScreenCaptureDiagnostics

    var body: some View {
        LabeledContent {
            Text(verbatim: debugDiagnosticsText(date: diagnostics.startedAt))
        } label: {
            Text(verbatim: "始めた時刻")
        }
        .accessibilityIdentifier("debug_capture_started_at")
        LabeledContent {
            Text(verbatim: debugDiagnosticsText(date: diagnostics.stoppedAt))
        } label: {
            Text(verbatim: "止めた時刻")
        }
        .accessibilityIdentifier("debug_capture_stopped_at")
        LabeledContent {
            Text(verbatim: debugDiagnosticsText(stopReason: diagnostics.stopReason))
        } label: {
            Text(verbatim: "止まった理由")
        }
        .accessibilityIdentifier("debug_capture_stop_reason")
        LabeledContent {
            Text(verbatim: debugDiagnosticsText(date: diagnostics.lastFrameReceivedAt))
        } label: {
            Text(verbatim: "最後に映像を受け取った時刻")
        }
        .accessibilityIdentifier("debug_capture_last_frame_at")
        LabeledContent {
            Text(verbatim: String(diagnostics.receivedFrameCount))
        } label: {
            Text(verbatim: "受け取った映像の数")
        }
        .accessibilityIdentifier("debug_capture_frame_count")
        DebugScreenReadingStageRow(title: "文字の読み取り", stage: diagnostics.reading.recognition)
            .accessibilityIdentifier("debug_reading_recognition")
        DebugScreenReadingStageRow(title: "翻訳", stage: diagnostics.reading.translation)
            .accessibilityIdentifier("debug_reading_translation")
        LabeledContent {
            // 「なし」: まだ翻訳を試していない記録と、この項目を足す前の版の記録を、どちらかの方法で試した記録と見分けるため
            Text(verbatim: diagnostics.reading.translationMethod.map { debugMenuText(translationMethod: $0) } ?? "なし")
        } label: {
            Text(verbatim: "最後に翻訳を試した方法")
        }
        .accessibilityIdentifier("debug_reading_translation_method")
        DebugScreenReadingStageRow(title: "返信案の生成", stage: diagnostics.reading.replyGeneration)
            .accessibilityIdentifier("debug_reading_reply_generation")
        LabeledContent {
            Text(verbatim: diagnostics.reading.replyGenerationModel.map { debugMenuText(replyModel: $0) } ?? "なし")
        } label: {
            Text(verbatim: "最後に返信案の生成を試したモデル")
        }
        .accessibilityIdentifier("debug_reading_reply_generation_model")
        LabeledContent {
            // nil はまだ翻訳へ進んでいない時と、この項目を足す前の版が保存した記録。上の「最後に返信案の生成を試したモデル」の行と同じ「なし」と出す
            Text(verbatim: diagnostics.reading.chatReadingMethod.map { debugMenuText(chatReadingMethod: $0) } ?? "なし")
        } label: {
            Text(verbatim: "最後に翻訳へ進んだ時の読み取りの方法")
        }
        .accessibilityIdentifier("debug_reading_chat_reading_method")
        DebugScreenReadingStageRow(title: "保存", stage: diagnostics.reading.saving)
            .accessibilityIdentifier("debug_reading_saving")
        LabeledContent {
            Text(verbatim: String(diagnostics.reading.noMessagesCount))
        } label: {
            Text(verbatim: "発言が無かった回数")
        }
        .accessibilityIdentifier("debug_reading_no_messages_count")
        LabeledContent {
            Text(verbatim: String(diagnostics.reading.untranslatableCount))
        } label: {
            Text(verbatim: "訳す必要が無いか訳せない言語だった回数")
        }
        .accessibilityIdentifier("debug_reading_untranslatable_count")
        LabeledContent {
            Text(verbatim: String(diagnostics.reading.shownLatestReadingCount))
        } label: {
            Text(verbatim: "キーボードの表示が映っていて読み直さなかった回数")
        }
        .accessibilityIdentifier("debug_reading_shown_latest_reading_count")
        LabeledContent {
            Text(verbatim: String(diagnostics.reading.keyboardAreaExcludedCount))
        } label: {
            Text(verbatim: "キーボードの印が映っていて、キーボードを除いて読んだ回数")
        }
        .accessibilityIdentifier("debug_reading_keyboard_area_excluded_count")
        LabeledContent {
            Text(verbatim: String(diagnostics.translationRequests.receivedCount))
        } label: {
            Text(verbatim: "キーボードの「返信を書く」の頼みを受け取った数")
        }
        .accessibilityIdentifier("debug_translation_request_received_count")
        LabeledContent {
            Text(
                verbatim:
                    "\(debugDiagnosticsText(date: diagnostics.translationRequests.lastRequestedAt)) → \(debugDiagnosticsText(date: diagnostics.translationRequests.lastReceivedAt))"
                    // 頼んでから受け取るまでの時間をミリ秒で添える (頼みが届くのを待つ時間 keyboardTranslationRequestReceiptTimeout と比べるため)
                    + (diagnostics.translationRequests.lastRequestedAt.flatMap { lastRequestedAt in
                        diagnostics.translationRequests.lastReceivedAt.map {
                            " (\(Int(($0.timeIntervalSince(lastRequestedAt) * 1000).rounded())) ミリ秒)"
                        }
                        // "": どちらかの時刻が無い時は、時間を添えない
                    } ?? "")
            )
        } label: {
            Text(verbatim: "最後の頼みをキーボードが頼んだ時刻 → 本体アプリが受け取った時刻")
        }
        .accessibilityIdentifier("debug_translation_request_last_received")
        LabeledContent {
            Text(verbatim: "\(diagnostics.translationRequests.handledCount) (うち作れなかった数 \(diagnostics.translationRequests.failedCount))")
        } label: {
            Text(verbatim: "頼みを扱い終えた数")
        }
        .accessibilityIdentifier("debug_translation_request_handled_count")
        LabeledContent {
            // 「なし」: 最後の頼みで読み取り結果を作れた時と、まだ扱い終えていない時
            Text(verbatim: diagnostics.translationRequests.lastHandledFailure?.rawValue ?? "なし")
        } label: {
            Text(verbatim: "最後に扱い終えた頼みで作れなかった理由 (\(debugDiagnosticsText(date: diagnostics.translationRequests.lastHandledAt)))")
        }
        .accessibilityIdentifier("debug_translation_request_last_failure")
        LabeledContent {
            // 「なし」: キーボードからの知らせをまだ受け取っていない時
            Text(verbatim: diagnostics.translationRequests.lastKeyboardOutcome?.rawValue ?? "なし")
        } label: {
            Text(
                verbatim:
                    "キーボードが最後に知らせた、頼みの結果として見たもの (頼んだ時刻 \(debugDiagnosticsText(date: diagnostics.translationRequests.lastKeyboardOutcomeRequestedAt)) → "
                    + "知らせを受け取った時刻 \(debugDiagnosticsText(date: diagnostics.translationRequests.lastKeyboardOutcomeReceivedAt)))"
            )
        }
        .accessibilityIdentifier("debug_translation_request_last_keyboard_outcome")
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "本体アプリの画面の状態 (scenePhase) の移り変わり。映像は、どの状態の間に届いても持ち、動画に書く")
            if diagnostics.scenePhaseChanges.isEmpty {
                // 「なし」: 画面の状態の記録を足す前の版の記録と、取り込みを始める前にエラーになった記録
                Text(verbatim: "なし")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(diagnostics.scenePhaseChanges.enumerated()), id: \.offset) { _, scenePhaseChange in
                Text(verbatim: "\(debugDiagnosticsText(date: scenePhaseChange.changedAt)): \(scenePhaseChange.scenePhase)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("debug_capture_scene_phase_changes")
    }
}

/// 読み取りの 1 つの段の記録を、開発者メニューの 1 行として出す。成功と失敗の回数、最後の時刻、最後のエラーの内容を縦に並べる
struct DebugScreenReadingStageRow: View {
    /// 段の名前
    let title: String
    /// 表示する段の記録
    let stage: ScreenReadingStageDiagnostics

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title)
            Text(verbatim: "成功 \(stage.successCount) 回 (最後: \(debugDiagnosticsText(date: stage.lastSucceededAt)))")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(verbatim: "失敗 \(stage.failureCount) 回 (最後: \(debugDiagnosticsText(date: stage.lastFailedAt)))")
                .font(.footnote)
                .foregroundStyle(stage.failureCount > 0 ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            if let lastFailureDescription = stage.lastFailureDescription {
                Text(verbatim: "最後のエラー: \(lastFailureDescription)")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 開発者メニューで診断の記録の表示を確かめる時に使う、見本の診断の記録。
/// 取り込み中に文字を 12 回読み、そのうち 3 回で翻訳と保存まで進み、返信案の生成は 1 回失敗した、という値。
/// 「返信を書く」の頼みは、受け取ったものをすべて扱い終え、そのうち 1 つは読み取り結果を作れず、最後の頼みの結果はキーボードが読めた、という値
private let debugSampleDiagnostics = ScreenCaptureDiagnostics(
    startedAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
    stoppedAt: nil,
    stopReason: nil,
    lastFrameReceivedAt: Date(timeIntervalSinceReferenceDate: 800_000_090),
    receivedFrameCount: 5400,
    reading: ScreenReadingDiagnostics(
        recognition: ScreenReadingStageDiagnostics(successCount: 12, lastSucceededAt: Date(timeIntervalSinceReferenceDate: 800_000_088)),
        translation: ScreenReadingStageDiagnostics(successCount: 3, lastSucceededAt: Date(timeIntervalSinceReferenceDate: 800_000_089)),
        replyGeneration: ScreenReadingStageDiagnostics(
            successCount: 2,
            lastSucceededAt: Date(timeIntervalSinceReferenceDate: 800_000_050),
            failureCount: 1,
            lastFailedAt: Date(timeIntervalSinceReferenceDate: 800_000_089),
            lastFailureDescription: "com.example.model 4: 見本のエラーの内容"
        ),
        replyGenerationModel: .onDevice,
        chatReadingMethod: .textRecognition,
        saving: ScreenReadingStageDiagnostics(successCount: 3, lastSucceededAt: Date(timeIntervalSinceReferenceDate: 800_000_089)),
        noMessagesCount: 4,
        untranslatableCount: 1,
        shownLatestReadingCount: 1
    ),
    scenePhaseChanges: [
        ScenePhaseChange(changedAt: Date(timeIntervalSinceReferenceDate: 800_000_000), scenePhase: "inactive"),
        ScenePhaseChange(changedAt: Date(timeIntervalSinceReferenceDate: 800_000_001), scenePhase: "active"),
        ScenePhaseChange(changedAt: Date(timeIntervalSinceReferenceDate: 800_000_003), scenePhase: "background"),
    ],
    translationRequests: TranslationRequestDiagnostics(
        receivedCount: 4,
        lastRequestedAt: Date(timeIntervalSinceReferenceDate: 800_000_086),
        lastReceivedAt: Date(timeIntervalSinceReferenceDate: 800_000_086.2),
        handledCount: 4,
        lastHandledAt: Date(timeIntervalSinceReferenceDate: 800_000_089),
        failedCount: 1,
        lastKeyboardOutcome: .readingRead,
        lastKeyboardOutcomeRequestedAt: Date(timeIntervalSinceReferenceDate: 800_000_086),
        lastKeyboardOutcomeReceivedAt: Date(timeIntervalSinceReferenceDate: 800_000_090)
    )
)

/// 読み取りの方法を、開発者メニューに出す名前にして返す
private func debugMenuText(chatReadingMethod: ChatReadingMethod) -> String {
    switch chatReadingMethod {
    case .textRecognition:
        "文字を読み取る (Vision)"
    case .imageInput:
        "画像をモデルに渡す"
    }
}

/// 読み取りの方法が「画像をモデルに渡す」の時に、replyModel のモデルでは画像から読み取れない理由を、開発者メニューに出す文にして返す
/// (canReadImage(replyModel:) が false の時に出す)
private func debugMenuImageInputUnavailableText(replyModel: ReplyModel) -> String {
    guard acceptsImages(replyModel: replyModel) else {
        return "\(debugMenuText(replyModel: replyModel)) は画像を受け付けないため、この方法では読み取れない。画像を受け付けるモデルを選ぶか、「文字を読み取る」を選ぶ"
    }
    return "\(debugMenuText(replyModel: replyModel)) は今使えないため、この方法では読み取れない"
}

/// 返信案を作るモデルを、開発者メニューに出す名前にして返す
private func debugMenuText(replyModel: ReplyModel) -> String {
    switch replyModel {
    case .onDevice:
        "端末内"
    case .privateCloudCompute:
        "Private Cloud Compute"
    case .openAI:
        "OpenAI"
    case .gemini:
        "Gemini"
    case .claude:
        "Claude"
    }
}

/// 翻訳を作る方法を、開発者メニューに出す名前にして返す
private func debugMenuText(translationMethod: TranslationMethod) -> String {
    switch translationMethod {
    case .translationFramework:
        "Apple の Translation (返信案は上のモデル)"
    case .replyModel:
        "返信案を作るモデル (翻訳と返信案を 1 回で作る)"
    }
}

/// translationMethod の方法を選んでいる時に、画面から読んだ発言を端末の外へ送って作るものを、選ぶ時の確認に出す文にして返す
private func debugMenuSendingPurposeText(translationMethod: TranslationMethod) -> String {
    switch translationMethod {
    case .translationFramework:
        "返信案"
    case .replyModel:
        "翻訳と返信案"
    }
}

/// replyModel のモデルで返信案を作る時に、画面から読んだ発言を送る先を、開発者メニューに出す名前にして返す。
/// 選ぶ時の確認に出す (sendsMessagesOutsideDevice(replyModel:) が true のモデル)
private func debugMenuSendingDestinationText(replyModel: ReplyModel) -> String {
    switch replyModel {
    case .onDevice:
        "端末内 (端末の外へは送らない)"
    case .privateCloudCompute:
        "Apple のサーバー (Private Cloud Compute)"
    case .openAI:
        "OpenAI のサーバー"
    case .gemini:
        "Google のサーバー"
    case .claude:
        "Anthropic のサーバー"
    }
}

/// 診断の記録の時刻を、開発者メニューに出す文にして返す。date が nil の時は「なし」を返す
private func debugDiagnosticsText(date: Date?) -> String {
    date.map { $0.formatted(date: .abbreviated, time: .standard) } ?? "なし"
}

/// 診断の記録の止まった理由を、開発者メニューに出す文にして返す。stopReason が nil の時は「なし」を返す
private func debugDiagnosticsText(stopReason: ScreenCaptureStopReason?) -> String {
    switch stopReason {
    case .stoppedInApp:
        "本体アプリの停止の操作"
    case .stoppedOutsideApp:
        "アプリの外 (システムの操作) での停止"
    case .error(let failureDescription):
        "エラー: \(failureDescription)"
    case nil:
        "なし"
    }
}

/// App Group の共有コンテナを使えない時に、開発者メニューに出す文
let debugAppGroupUnavailableMessage = "App Group の共有コンテナを使えない (署名していないビルド等)"

/// 開発者メニューを出している画面の高さ (pt) を返す。画面が取れない時は nil
func debugScreenHeight() -> CGFloat? {
    UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.screen.bounds.height }.first
}

/// 選んだキーボードの板の高さ (height) を fileURL (nil は App Group を使えない) に書き、書けた時だけ、画面で選んである値 (selectedKeyboardPanelHeight) にする
/// (書けなかった時に、画面の値とキーボードが使う高さが食い違わないため)。operationError は、書けなかった時に画面に出す文になり、書けた時は nil になる。
/// 何度実行しても、最後に渡した値が残る
func saveDebugKeyboardPanelHeight(height: CGFloat, fileURL: URL?, selectedKeyboardPanelHeight: inout CGFloat, operationError: inout String?) {
    guard let fileURL else {
        operationError = debugAppGroupUnavailableMessage
        return
    }
    do {
        try saveKeyboardPanelHeight(height: height, fileURL: fileURL)
        selectedKeyboardPanelHeight = height
        operationError = nil
    } catch {
        operationError = error.localizedDescription
    }
}

/// fileURL (nil は App Group を使えない) の、選んだキーボードの板の高さを消し、消せた時だけ、画面で選んである値 (selectedKeyboardPanelHeight) を、
/// 高さ screenHeight (pt。分からない時は nil) の画面で選んでいない時の高さ (keyboardPanelHeightLimitedByScreen(screenHeight:isExpanded:) の、高くしていない時) に戻す。
/// operationError は、消せなかった時に画面に出す文になり、消せた時は nil になる。何度実行しても、選んでいない状態になる
func resetDebugKeyboardPanelHeight(fileURL: URL?, screenHeight: CGFloat?, selectedKeyboardPanelHeight: inout CGFloat, operationError: inout String?) {
    guard let fileURL else {
        operationError = debugAppGroupUnavailableMessage
        return
    }
    do {
        try removeKeyboardPanelHeight(fileURL: fileURL)
        selectedKeyboardPanelHeight = keyboardPanelHeightLimitedByScreen(screenHeight: screenHeight, isExpanded: false)
        operationError = nil
    } catch {
        operationError = error.localizedDescription
    }
}

/// 開発者メニューで結果の画面を開く時と、見本の読み取り結果を保存する時に使う、見本の発言と翻訳。
/// 発言した人の名前を読めた発言と読めなかった発言の両方の出方を確かめるため、1 つ目だけに名前を持たせる
private let debugSampleMessages = [
    TranslatedMessage(
        originalText: "Hey, are you free for a quick call this afternoon?",
        translatedText: "今日の午後、少し通話する時間はありますか？",
        speakerName: "Mira Solberg"
    ),
    TranslatedMessage(
        originalText: "I want to go over the release plan before Friday.",
        translatedText: "金曜日までにリリースの計画を確認しておきたいです。"
    ),
]

/// 開発者メニューの読み取りの画面で、読み取りの処理の代わりに返す見本の読み取り結果。
/// 選び直した時と、チャットで選んである言語と関係と返信の指示で読んだ時に、その選択で読んだことを画面で確かめるため、
/// 読み取りに渡された訳す先の言語 (targetLanguage) と相手との関係 (chatPartnerRelationship。nil は未選択) と
/// チャットに書いた返信の指示 (replyGuidance。nil は書いていない) を返信案の先頭の行に出す
@MainActor private func debugSampleChatReadingContent(
    targetLanguage: Locale.Language,
    chatPartnerRelationship: ChatPartnerRelationship?,
    replyGuidance: String?
) -> (messages: [TranslatedMessage], replySuggestions: [ReplySuggestion]) {
    (
        messages: debugSampleMessages,
        replySuggestions: [
            ReplySuggestion(
                text: "読み取った時の選択: " + targetLanguage.maximalIdentifier + " / " + (chatPartnerRelationship?.rawValue ?? "未選択") + " / "
                    + (replyGuidance ?? "指示なし"),
                meaning: ""
            )
        ] + debugSampleReplySuggestions
    )
}

/// 開発者メニューで結果の画面を開く時と、見本の読み取り結果を保存する時に使う、見本の返信案
private let debugSampleReplySuggestions = [
    ReplySuggestion(text: "Sure, I'm free after 3 pm.", meaning: "はい、15 時以降なら空いています。"),
    ReplySuggestion(text: "Can we do it tomorrow morning instead?", meaning: "代わりに明日の午前でもいいですか？"),
    ReplySuggestion(text: "Sorry, I'm busy today. Could you send me the plan first?", meaning: "すみません、今日は忙しいです。先に計画を送ってもらえますか？"),
]
#endif
