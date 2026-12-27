#if DEBUG
import CoreGraphics
import SwiftUI
import UIKit

// キーボードを出したままチャットを使う場面を、画面の取り込みなしで再現する (取り込みの通しの再現)。
// チャットアプリに似せた画面の下に、本物のキーボードの板 (KeyboardPanelView) を、その時点で保存されている読み取り結果で描いて 1 枚の画面にし、
// 取り込みの映像の代わりに取り込みの controller へ渡す。読み取り結果が変わると、次の画面のキーボードの中身も変わる。
// 録画を流す再現 (DebugCaptureVideoReplay.swift) は、キーボードの中身が録った時のまま変わらないため、
// 「キーボードに出した文を読み直し、その結果がまたキーボードに出る」繰り返しを再現できない。その繰り返しを確かめるために使う

/// 再現するチャットの 1 つの発言
nonisolated struct ClosedLoopChatMessage: Equatable, Sendable {
    /// 発言した人の名前。利用者自身の発言でも持つ (全員の発言が左に並ぶ形では利用者の名前も出るため)
    let speakerName: String
    /// 発言の横か上に出す時刻の文字
    let timeText: String
    /// 発言の文
    let text: String
    /// 利用者自身の発言か
    let isFromUser: Bool
}

/// 再現するチャットアプリの画面の形
nonisolated enum ClosedLoopChatLayout: Equatable, Sendable {
    /// 全員の発言が左に並び、名前と時刻の見出しの下に本文が出る形 (Slack・Discord に似せた形)
    case thread
    /// 吹き出しが左右に並び、相手の吹き出しの上に名前が出る形 (LINE のグループのトークに似せた形)
    case bubble
}

/// 再現する画面に出すキーボードの種類
nonisolated enum ClosedLoopKeyboardKind: Equatable, Sendable {
    /// Poppo のキーボード
    case poppo
    /// システムの日本語のかな入力のキーボード (12 個のキーと、上に変換の候補の列)。Poppo へ切り替える前に出る
    case systemKana
    /// システムの英語のキーボード (アルファベットのキーと、上に予測の候補の列)。利用者が自分で返信を打つ時に出る
    case systemQwerty
}

/// 再現する端末の画面の 1 つの状態 (チャットアプリが前面にある)
nonisolated struct ClosedLoopScreen: Equatable, Sendable {
    /// 画面の上部に出すチャットの名前
    let chatTitle: String
    /// 画面の形
    let layout: ClosedLoopChatLayout
    /// チャットの発言。古い順。画面に収まらない分は上の端で切れる (本物のチャットと同じく、新しい発言を下に寄せる)
    let messages: [ClosedLoopChatMessage]
    /// 入力欄に入っている書きかけの文。空の時は入力欄の案内の文を出す
    let draftText: String
    /// 出ているキーボード。出ていない時は nil
    let keyboard: ClosedLoopKeyboardKind?
    /// 端末が暗い外観 (ダークモード) か
    let isDarkMode: Bool
    /// キーボードのうち、画面に出ている割合 (0〜1)。1 より小さい時は、出てくる動きの途中で、下の端からその割合だけ見えている
    // 1: 出きったキーボードが、キーボードを出している段のほとんどのため。出てくる途中の段だけ値を渡す
    var keyboardVisibleFraction: Double = 1
}

/// 再現する端末の画面の大きさ (point)。iPhone 17 の画面
let closedLoopScreenSize = CGSize(width: 402, height: 874)
/// 再現する端末の画面の、1 point あたりの画素の数。iPhone 17 の画面
let closedLoopScreenScale: CGFloat = 3
/// キーボードの板の上に、システムが置く余白の高さ (point)。
/// 18 と 75: simtunnel の iPhone 17 (iOS 27.2) の simulator で、キーボードの view の高さ (340) と実際に覆われる範囲 (433) の差 93 を、
/// 画面の画像で上の余白 18 と下の帯 75 に分けて測った値 ( https://github.com/bannzai/poppo/pull/93 )
let closedLoopKeyboardTopInset: CGFloat = 18
/// キーボードの板の下に、システムが置く帯 (次のキーボードへ切り替えるキーと音声入力のキーの行) の高さ (point)
let closedLoopKeyboardDockHeight: CGFloat = 75

/// 再現する端末の画面。チャットアプリに似せた画面と、出ている時は screen.keyboard の種類のキーボード (Poppo のキーボードか、システムのキーボード)
struct ClosedLoopDeviceScreenView: View {
    /// 描く画面の状態
    let screen: ClosedLoopScreen
    /// キーボードに出す読み取り結果。保存されていない時は nil
    let keyboardReading: LatestReading?
    /// キーボードに並べる、取り込み中に残した画面 (古い順)
    let keyboardScreens: [KeyboardScreen]
    /// キーボードに並べる画面の小さい画像 (画面の番号ごと)
    let keyboardScreenThumbnails: [UInt32: UIImage]
    /// キーボードが「何分前の内容か」を出すのに使う今の時刻
    let now: Date

    // この型と、発言・キーボードの view の寸法 (状態の帯 54・題名の帯 44・入力欄の下の余白 34・アイコン 34〜36・吹き出しの横の余白 60〜80 point) は、
    // iPhone のチャットアプリの画面の並びに近い値を置いたもので、特定のアプリを測った値ではない。値を変えると、発言の位置と Vision の読み方が変わる
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: "9:41").font(.system(size: 17, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 32)
            .frame(height: 54)
            HStack(spacing: 8) {
                Image(systemName: "chevron.left")
                Text(verbatim: screen.chatTitle).font(.system(size: 17, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            Divider()
            // 発言を下に寄せ、収まらない分を上の端で切る。発言の並びは、残りの高さに収まらなくても元の高さのまま重ねて置く:
            // 残りの高さの中に置くと、SwiftUI が発言の文を縮めて終わりを「…」にする (チャットアプリは、収まらない発言を上へ送るだけで文を省かない。
            // Devin の simulator の実測で、キーボードを出した画面の吹き出しの文が「Can you review the new...」と読まれた)
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(screen.messages.indices, id: \.self) { index in
                            switch screen.layout {
                            case .thread:
                                ClosedLoopThreadMessageView(message: screen.messages[index])
                            case .bubble:
                                ClosedLoopBubbleMessageView(message: screen.messages[index])
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .clipped()
            HStack(spacing: 10) {
                Image(systemName: "plus.circle").font(.system(size: 22))
                Text(verbatim: screen.draftText.isEmpty ? "Message \(screen.chatTitle)" : screen.draftText)
                    .font(.system(size: 16))
                    .foregroundStyle(screen.draftText.isEmpty ? Color.gray : (screen.isDarkMode ? Color.white : Color.black))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(white: screen.isDarkMode ? 0.2 : 0.95), in: .rect(cornerRadius: 18))
                Image(systemName: "paperplane.fill").font(.system(size: 20)).foregroundStyle(.blue)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            if let keyboard = screen.keyboard, screen.keyboardVisibleFraction >= 1 {
                ClosedLoopKeyboardAreaView(
                    keyboard: keyboard,
                    isDarkMode: screen.isDarkMode,
                    keyboardReading: keyboardReading,
                    keyboardScreens: keyboardScreens,
                    keyboardScreenThumbnails: keyboardScreenThumbnails,
                    now: now
                )
            } else {
                // ホームへ戻る印の帯
                Color.clear.frame(height: 34)
            }
        }
        // 出てくる途中のキーボードは、チャットの画面を動かさずに、下の端から上へ重ねて描く (キーボードが出る動きの途中の映像)
        .overlay(alignment: .bottom) {
            if let keyboard = screen.keyboard, screen.keyboardVisibleFraction < 1 {
                ClosedLoopKeyboardAreaView(
                    keyboard: keyboard,
                    isDarkMode: screen.isDarkMode,
                    keyboardReading: keyboardReading,
                    keyboardScreens: keyboardScreens,
                    keyboardScreenThumbnails: keyboardScreenThumbnails,
                    now: now
                )
                // ずらす幅の元は、出きった Poppo のキーボードが覆う高さ。システムのキーボードはこれより低いが、動きの途中の見え方を確かめるのは Poppo のキーボードだけ
                .offset(y: (1 - screen.keyboardVisibleFraction) * (closedLoopKeyboardTopInset + keyboardPanelHeight + closedLoopKeyboardDockHeight))
            }
        }
        .clipped()
        .foregroundStyle(screen.isDarkMode ? Color.white : Color.black)
        .background(screen.isDarkMode ? Color(red: 0.1, green: 0.11, blue: 0.13) : Color.white)
        .frame(width: closedLoopScreenSize.width, height: closedLoopScreenSize.height)
        .environment(\.colorScheme, screen.isDarkMode ? .dark : .light)
        // 端末の言葉は日本語 (キーボードの「何分前」の文が日本語で出る)
        .environment(\.locale, Locale(identifier: "ja_JP"))
    }
}

/// 通しの再現で Poppo のキーボードの板の左に並べる、作り物のチャット (絵文字のアイコン・色つきの頭文字のアイコン・アイコンを選んでいないもの)。
/// 板に出したチャットの名前と頭文字を、読み取りが発言として読まないことを確かめるために並べる。先頭のチャットを選んだ見た目にする
private let closedLoopKeyboardChats = [
    KeyboardChat(id: UUID(), title: "Mika", icon: .emoji(character: "🌸")),
    KeyboardChat(id: UUID(), title: "Jonas Weber", icon: .coloredInitial(color: .teal)),
    KeyboardChat(id: UUID(), title: "Harbor Books", icon: nil),
]

/// キーボードが画面を覆う範囲。Poppo のキーボードの時は、システムが置く上の余白・Poppo のキーボードの板・システムが置く下の帯。
/// システムのキーボードの時は、候補の列・キーの段・システムが置く下の帯
private struct ClosedLoopKeyboardAreaView: View {
    /// 出すキーボードの種類
    let keyboard: ClosedLoopKeyboardKind
    /// 端末が暗い外観か
    let isDarkMode: Bool
    /// キーボードに出す読み取り結果。保存されていない時は nil
    let keyboardReading: LatestReading?
    /// キーボードに並べる、取り込み中に残した画面 (古い順)
    let keyboardScreens: [KeyboardScreen]
    /// キーボードに並べる画面の小さい画像 (画面の番号ごと)
    let keyboardScreenThumbnails: [UInt32: UIImage]
    /// キーボードが「何分前の内容か」を出すのに使う今の時刻
    let now: Date

    var body: some View {
        VStack(spacing: 0) {
            switch keyboard {
            case .poppo:
                Color.clear.frame(height: closedLoopKeyboardTopInset)
                KeyboardPanelView(
                    chats: closedLoopKeyboardChats,
                    selectedChatID: closedLoopKeyboardChats.first?.id,
                    onSelectChat: { _ in },
                    screens: keyboardScreens,
                    screenThumbnails: keyboardScreenThumbnails,
                    // 利用者が選び直していない時の板 (新しい方から keyboardScreenInitiallySelectedCount 枚が選ばれている) を描く
                    selectedScreenNumbers: selectedKeyboardScreenNumbers(screens: keyboardScreens, selectionChanges: [:]),
                    // 描くだけの板で、画面を押して拡大することは無い
                    loadLargeScreenImage: { _ in nil },
                    loadScreenTranslationOverlay: { _ in (nil, nil) },
                    onRequestScreenTranslationOverlay: { _ in false },
                    loadScreenCropRange: { _ in nil },
                    onRequestScreenCropRange: { _, _, _ in false },
                    onToggleScreen: { _ in },
                    latestReading: keyboardReading,
                    // 取り込み中で、翻訳を頼んでいない時の板 (利用者が読み取り結果を見ている時の板) を描く
                    translationState: .ready,
                    now: now,
                    needsInputModeSwitchKey: false,
                    onSwitchKeyboard: {},
                    onInsertText: { _ in },
                    onRequestTranslation: {}
                )
            case .systemKana:
                ClosedLoopSystemKeyboardView(
                    candidates: ["ありがとう", "了解です", "お疲れ様です", "よろしく"],
                    keyRows: [["→", "あ", "か", "さ", "⌫"], ["↺", "た", "な", "は", "空白"], ["ABC", "ま", "や", "ら", "改行"], ["☺", "^^", "わ", "、。?!", ""]],
                    isDarkMode: isDarkMode
                )
            case .systemQwerty:
                ClosedLoopSystemKeyboardView(
                    candidates: ["I", "Thanks", "The"],
                    keyRows: [
                        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"], ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
                        ["⇧", "z", "x", "c", "v", "b", "n", "m", "⌫"], ["123", "space", "return"],
                    ],
                    isDarkMode: isDarkMode
                )
            }
            HStack {
                Image(systemName: "globe")
                Spacer()
                Image(systemName: "mic")
            }
            .font(.system(size: 24))
            .foregroundStyle(Color(white: isDarkMode ? 0.8 : 0.3))
            .padding(.horizontal, 36)
            .frame(height: closedLoopKeyboardDockHeight)
        }
        .frame(maxWidth: .infinity)
        // システムのキーボードの地に近い灰色
        .background(isDarkMode ? Color(white: 0.17) : Color(red: 0.82, green: 0.83, blue: 0.86))
    }
}

/// システムのキーボードに似せた板。上に候補の列、その下にキーの段を並べる
private struct ClosedLoopSystemKeyboardView: View {
    /// 候補の列に出す語。左から
    let candidates: [String]
    /// キーの段ごとの、キーに出す文字。上の段から、左のキーから。空の文字のキーは何も描かない
    let keyRows: [[String]]
    /// 端末が暗い外観か
    let isDarkMode: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(candidates, id: \.self) { candidate in
                    Text(verbatim: candidate).font(.system(size: 17)).frame(maxWidth: .infinity)
                }
            }
            // 45 と 54: iPhone のシステムのキーボードの、候補の列の高さとキーの段の高さ (point) に近い値。4 段で 216 point
            .frame(height: 45)
            ForEach(keyRows.indices, id: \.self) { rowIndex in
                HStack(spacing: 6) {
                    ForEach(keyRows[rowIndex].indices, id: \.self) { keyIndex in
                        Text(verbatim: keyRows[rowIndex][keyIndex])
                            .font(.system(size: 20))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(
                                keyRows[rowIndex][keyIndex].isEmpty ? Color.clear : (isDarkMode ? Color(white: 0.42) : Color.white),
                                in: .rect(cornerRadius: 6)
                            )
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 5)
                .frame(height: 54)
            }
        }
    }
}

/// 全員の発言が左に並ぶ形の 1 つの発言 (アイコン・名前と時刻の見出し・本文)
private struct ClosedLoopThreadMessageView: View {
    /// 描く発言
    let message: ClosedLoopChatMessage

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 6).fill(Color(red: 0.55, green: 0.65, blue: 0.9)).frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: message.speakerName).font(.system(size: 15, weight: .bold))
                    Text(verbatim: message.timeText).font(.system(size: 12)).foregroundStyle(.gray)
                }
                Text(verbatim: message.text).font(.system(size: 15))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 吹き出しが左右に並ぶ形の 1 つの発言 (相手は左で上に名前、利用者は右で横に時刻)
private struct ClosedLoopBubbleMessageView: View {
    /// 描く発言
    let message: ClosedLoopChatMessage

    var body: some View {
        if message.isFromUser {
            HStack(alignment: .bottom, spacing: 6) {
                Spacer(minLength: 80)
                Text(verbatim: message.timeText).font(.system(size: 11)).foregroundStyle(.gray)
                Text(verbatim: message.text)
                    .font(.system(size: 15))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .foregroundStyle(.black)
                    .background(Color(red: 0.55, green: 0.9, blue: 0.5), in: .rect(cornerRadius: 16))
            }
        } else {
            HStack(alignment: .top, spacing: 8) {
                Circle().fill(Color(red: 0.9, green: 0.7, blue: 0.5)).frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: message.speakerName).font(.system(size: 12)).foregroundStyle(.gray)
                    HStack(alignment: .bottom, spacing: 6) {
                        Text(verbatim: message.text)
                            .font(.system(size: 15))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .foregroundStyle(.black)
                            .background(Color(white: 0.93), in: .rect(cornerRadius: 16))
                        Text(verbatim: message.timeText).font(.system(size: 11)).foregroundStyle(.gray)
                    }
                }
                Spacer(minLength: 60)
            }
        }
    }
}

/// 再現する端末の画面を、取り込みの映像と同じ大きさの画像に描く入れ物。window と画面を持ち続け、画面の状態を差し替えて描き直す
/// (キーボードの中の一覧の位置を、本物のキーボードと同じく、中身が変わっても持ち越すため)
final class ClosedLoopFrameRenderer {
    /// 画面を載せる window。画面に出さずに描くと、一覧 (ScrollView) の中身が描かれないため、window に載せる
    private let window: UIWindow
    /// 画面を描く controller
    private let hostingController: UIHostingController<ClosedLoopDeviceScreenView>

    // 最初に描く画面の状態を渡して作るため。class は memberwise initializer が作られない
    init(screen: ClosedLoopScreen, keyboardReading: LatestReading?, now: Date) {
        hostingController = UIHostingController(
            rootView: ClosedLoopDeviceScreenView(
                screen: screen,
                keyboardReading: keyboardReading,
                keyboardScreens: [],
                keyboardScreenThumbnails: [:],
                now: now
            )
        )
        // 画面の端の安全な範囲のぶんの余白を足させない (画面の全体を自分で描くため)
        hostingController.safeAreaRegions = []
        let frame = CGRect(origin: .zero, size: closedLoopScreenSize)
        if let windowScene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            window = UIWindow(windowScene: windowScene)
        } else {
            window = UIWindow(frame: frame)
        }
        window.frame = frame
        window.rootViewController = hostingController
        // 本体アプリの画面より後ろに置く (描くためだけの window で、利用者に見せない)
        window.windowLevel = .normal - 1
        window.isHidden = false
    }

    /// screen と keyboardReading の画面を描いて、画像にして返す。keyboardScreens と keyboardScreenThumbnails は、キーボードに並べる
    /// 残した画面 (古い順) と、その小さい画像 (画面の番号ごと)。描けなかった時は nil を返す
    func renderFrame(
        screen: ClosedLoopScreen,
        keyboardReading: LatestReading?,
        keyboardScreens: [KeyboardScreen],
        keyboardScreenThumbnails: [UInt32: UIImage],
        now: Date
    ) async -> CGImage? {
        hostingController.rootView = ClosedLoopDeviceScreenView(
            screen: screen,
            keyboardReading: keyboardReading,
            keyboardScreens: keyboardScreens,
            keyboardScreenThumbnails: keyboardScreenThumbnails,
            now: now
        )
        // キーボードの色 (端末の外観で変わる色) を、画面の状態の外観で描かせる
        hostingController.overrideUserInterfaceStyle = screen.isDarkMode ? .dark : .light
        hostingController.view.frame = CGRect(origin: .zero, size: closedLoopScreenSize)
        hostingController.view.setNeedsLayout()
        hostingController.view.layoutIfNeeded()
        // SwiftUI が差し替えた中身を並べ終えるのを待つ (差し替えた直後は、前の中身のまま描かれることがある)
        // 50 ミリ秒: 画面の更新の 1 回ぶん (60 分の 1 秒 = 約 17 ミリ秒) の 3 回ぶん。これより短い値で足りるかは測っていない
        try? await Task.sleep(for: .milliseconds(50))
        hostingController.view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = closedLoopScreenScale
        format.opaque = true
        return UIGraphicsImageRenderer(size: closedLoopScreenSize, format: format).image { _ in
            hostingController.view.drawHierarchy(in: CGRect(origin: .zero, size: closedLoopScreenSize), afterScreenUpdates: true)
        }.cgImage
    }

    /// 描くための window を片付ける
    func invalidate() {
        window.isHidden = true
        window.rootViewController = nil
    }
}

/// 再現する取り込みの 1 つの段。seconds の時刻に、screen の画面の映像が届く
nonisolated struct ClosedLoopStep: Equatable, Sendable {
    /// 取り込みを始めてからの秒
    let seconds: Double
    /// その時の端末の画面
    let screen: ClosedLoopScreen
}

/// 再現する時に、キーボードの「翻訳」を押す段
nonisolated enum ClosedLoopTranslationRequestMode: Equatable, Sendable {
    /// どの段でも、映像を渡した後に押す。キーボードが出ていない段・システムのキーボードの段・出てくる途中の段の画面も読ませ、
    /// 画面の読み取り (キーボードの部分を除く処理・発言の抜き出し) を最も多くの画面で確かめる
    case everyStep
    /// Poppo のキーボードが出きった段 (keyboard が poppo で、keyboardVisibleFraction が 1) でだけ押す。利用者が実際に押せる時だけ頼む使い方
    case whilePoppoKeyboardShown
}

/// mode のとき、step の段で、映像を渡した後にキーボードの「翻訳」を押すかを返す
nonisolated func closedLoopRequestsTranslation(step: ClosedLoopStep, mode: ClosedLoopTranslationRequestMode) -> Bool {
    switch mode {
    case .everyStep:
        true
    case .whilePoppoKeyboardShown:
        step.screen.keyboard == .poppo && step.screen.keyboardVisibleFraction >= 1
    }
}

/// 再現の中で、モデルと翻訳の代わりに決まった答えを返す役
nonisolated struct ClosedLoopFakeLanguageServices: Sendable {
    /// 原文 (空白と改行を除いた形で、キーを含む原文) に当たる訳文。チャットの発言と、返信の文の意味
    let translations: [String: String]
    /// 返信案として返す文 (チャットの言語)
    let replyTexts: [String]
}

/// 取り込みの通しを再現した結果
struct ClosedLoopSessionResult {
    /// 発言の翻訳として翻訳に渡された原文と、その時の秒。渡された順
    let translatedMessageTexts: [(seconds: Double, texts: [String])]
    /// 返信案を作る役に渡された発言と、その時の秒。渡された順
    let replyInputMessages: [(seconds: Double, messages: [ExtractedMessage])]
    /// 段ごとの、その段の映像を読み終えた時に保存されていた読み取り結果 (無い時は nil)。段の順
    let latestReadings: [LatestReading?]
    /// 段ごとの、その段の映像を渡し終えた時にキーボードに並べるために残っていた画面 (古い順)。段の順
    let keyboardScreens: [[KeyboardScreen]]
    /// 流し終えた時の診断の記録
    let diagnostics: ScreenCaptureDiagnostics?
}

/// 外から映像を 1 枚ずつ渡せる取り込みの実体。取り込みの通しの再現で、描いた画面を映像として渡すのに使う
final class ManualScreenCaptureSource: ScreenCaptureSource {
    /// 出来事を渡して呼ぶ処理
    var onEvent: ((ScreenCaptureEvent) -> Void)?
    /// 映像を 1 枚渡すたびに呼ぶ処理
    var onFrameImage: ((_ receivedAt: Date, _ makeImage: @escaping () throws -> CGImage) -> Void)?

    /// 映像の受け取りが始まったことを知らせる
    func start() {
        onEvent?(.started)
    }

    /// 映像の受け取りが止まったことを知らせる
    func stop() {
        onEvent?(.stoppedByApp)
    }

    /// image を、receivedAt に受け取った映像として渡す
    func emit(image: CGImage, receivedAt: Date) {
        onEvent?(.frameReceived(receivedAt))
        onFrameImage?(receivedAt) { image }
    }
}

/// 通しの再現で、取り込みの controller が画面が落ち着いたかを確かめる間隔を待つ代わりに使う門。開けるまで待たせ、
/// 再現が決めた段 (その画面が次の段まで続く段) でだけ確かめさせる
final class ClosedLoopScreenSampleGate {
    /// 門が開くのを待っている処理を再開する手がかり
    private var waitingContinuations: [CheckedContinuation<Void, Never>] = []
    /// 門を閉じた (close()) 後か
    private var isClosed = false

    /// 門が開くまで待つ。門を閉じた後は、待たずに返る
    func wait() async {
        guard !isClosed else {
            return
        }
        await withCheckedContinuation { waitingContinuations.append($0) }
    }

    /// 門を開け、待っている処理をすべて再開する。待っている処理が無い時は何もしない
    func open() {
        let continuations = waitingContinuations
        waitingContinuations = []
        for continuation in continuations {
            continuation.resume()
        }
    }

    /// 門を閉じる。待っている処理をすべて再開し、この後の wait() は待たずに返る
    /// (流し終えた後に、取り消された予約の処理が門に入って、待ったまま残らないようにする)
    func close() {
        isClosed = true
        open()
    }
}

/// steps の段を順に、取り込みの controller (ScreenCaptureController) へ流し、翻訳と返信案の役に渡された値と、段ごとの読み取り結果を返す。
/// 各段の画面は、その時点で latestReadingFileURL に保存されている読み取り結果をキーボードに出して描く (キーボードが出ている段だけ)。
/// 文字の読み取りは本物の Vision を使う。翻訳と返信案は languageServices の決まった答えを返す。
/// 正解に無い原文の翻訳は、日本語の文字を含む原文 (キーボードの訳文を読み直したもの) はそのまま、それ以外は「（訳）」を前に付けて返す
/// (本物の翻訳も、読み直した文に何かの訳文を返すため。読み直しが起きた時に、次の画面のキーボードへその文が出るようにする)。
/// 取り込みの controller は、大きく変わった画面をキーボードに並べるために残す (一時の場所に置き、流し終えた時に消す)。各段の画面のキーボードには、
/// その時点で残っている画面の小さい画像を並べる。キーボードが出てくる途中の段の画面は、落ち着いた画面として残させない
/// (本物の出てくる動きは 0.25 秒で、画面が落ち着いたかを確かめる間隔 screenSampleInterval の間は続かないため)。
/// キーボードの「翻訳」は、translationRequestMode が押すと決めた段で、その段の映像を渡した後に押し、読み取りが終わるまで待つ (押さない段の映像は、翻訳のためには読まれない。キーボードに並べる画面として残す時に、途切れた発言を切り落とす位置を決めるためには読まれる)。
/// 押す時に選ばれている画面は、Poppo のキーボードが出きった段では、その時点で残っている画面を利用者が選び直していない時のもの
/// (新しい方から keyboardScreenInitiallySelectedCount 枚)。ほかの段では、キーボードに画面が並んでいない時の頼み (最後に受け取った映像を読む) にする。
/// frameDirectoryURL を渡すと、各段の画面の画像を PNG でそこへ書き出す (目で確かめるため)。
/// startedAt は最初の段の 0 秒に当たる時刻
func runClosedLoopSession(
    steps: [ClosedLoopStep],
    translationRequestMode: ClosedLoopTranslationRequestMode,
    languageServices: ClosedLoopFakeLanguageServices,
    latestReadingFileURL: URL,
    startedAt: Date,
    frameDirectoryURL: URL?
) async throws -> ClosedLoopSessionResult {
    let clock = CaptureVideoReplayClock(now: startedAt)
    let source = ManualScreenCaptureSource()
    var translatedMessageTexts: [(seconds: Double, texts: [String])] = []
    var replyInputMessages: [(seconds: Double, messages: [ExtractedMessage])] = []
    var replyTextsWaitingForMeanings: [String]?
    let screenSampleGate = ClosedLoopScreenSampleGate()
    let keyboardScreensDirectoryURL = FileManager.default.temporaryDirectory
        .appending(path: "closed-loop-keyboard-screens-\(UUID().uuidString)", directoryHint: .isDirectory)
    let controller = ScreenCaptureController(
        makeSource: { source },
        latestReadingFileURL: latestReadingFileURL,
        keyboardCaptureStatusFileURL: nil,
        keyboardChatsFileURL: nil,
        keyboardScreensDirectoryURL: keyboardScreensDirectoryURL,
        captureScreensDirectoryURL: FileManager.default.temporaryDirectory
            .appending(path: "closed-loop-capture-screens-\(UUID().uuidString)", directoryHint: .isDirectory),
        waitForScreenSampleInterval: { await screenSampleGate.wait() },
        diagnosticsFileURL: nil,
        readingHistoryDirectoryURL: nil,
        now: { clock.now },
        recognizeTextLines: { try await recognizeTextLines(image: $0) },
        translateTexts: { texts, _ in
            if texts == replyTextsWaitingForMeanings {
                replyTextsWaitingForMeanings = nil
            } else {
                translatedMessageTexts.append((seconds: clock.now.timeIntervalSince(startedAt), texts: texts))
            }
            return texts.map { closedLoopFakeTranslation(originalText: $0, translations: languageServices.translations) }
        },
        selectedReplyModel: { .onDevice },
        canGenerateReplies: { _ in true },
        generateReplyTexts: { messages, _, _ in
            replyInputMessages.append((seconds: clock.now.timeIntervalSince(startedAt), messages: messages))
            replyTextsWaitingForMeanings = languageServices.replyTexts
            return languageServices.replyTexts
        },
        selectedTranslationMethod: { .translationFramework },
        selectedTargetLanguage: { Locale.Language(identifier: "ja") },
        selectedChatPartnerRelationship: { nil },
        generateTranslationsAndReplies: { _, _, _, _ in throw CocoaError(.featureUnsupported) },
        selectedChatReadingMethod: { .textRecognition },
        // false: この再現は、キーボードの「翻訳」の頼みで読んだ結果を確かめる。先に作る処理が足す文字の読み取りと翻訳で、読んだ回数の記録を変えないため
        prefetchesScreenTranslationOverlays: { false },
        recognizeCutOffMessageEdges: { await recognizeCutOffMessageEdges(image: $0, keyboardTopEdge: $1) },
        readChatFromImage: { _, _, _, _ in throw CocoaError(.featureUnsupported) }
    )
    guard let firstStep = steps.first else {
        return ClosedLoopSessionResult(translatedMessageTexts: [], replyInputMessages: [], latestReadings: [], keyboardScreens: [], diagnostics: nil)
    }
    let renderer = ClosedLoopFrameRenderer(screen: firstStep.screen, keyboardReading: nil, now: startedAt)
    defer {
        renderer.invalidate()
        // 途中でエラーを投げて抜ける時も、取り込みを止める (2 度呼んでも、止まった後は何もしない)
        controller.stop()
        // 門で待ったままの処理と、この後に門へ入る処理 (どちらも取り込みを止めた時に取り消されている) を待たせずに終わらせる
        screenSampleGate.close()
    }
    controller.start()
    var latestReadings: [LatestReading?] = []
    var keyboardScreens: [[KeyboardScreen]] = []
    let screenThumbnailCache = KeyboardScreenThumbnailCache()
    for (index, step) in steps.enumerated() {
        let frameDate = startedAt.addingTimeInterval(step.seconds)
        clock.advance(date: frameDate)
        let shownKeyboardScreens = loadKeyboardScreens(directoryURL: keyboardScreensDirectoryURL)
        guard
            let image = await renderer.renderFrame(
                screen: step.screen,
                keyboardReading: loadLatestReading(fileURL: latestReadingFileURL),
                keyboardScreens: shownKeyboardScreens,
                keyboardScreenThumbnails: screenThumbnailCache.thumbnails(screens: shownKeyboardScreens, directoryURL: keyboardScreensDirectoryURL),
                now: frameDate
            )
        else {
            throw CocoaError(.fileWriteUnknown)
        }
        if let frameDirectoryURL {
            try FileManager.default.createDirectory(at: frameDirectoryURL, withIntermediateDirectories: true)
            try UIImage(cgImage: image).pngData()?.write(to: frameDirectoryURL.appending(path: String(format: "frame-%03d.png", index)))
        }
        source.emit(image: image, receivedAt: frameDate)
        if step.screen.keyboardVisibleFraction >= 1 {
            while controller.screenKeepingTask != nil {
                screenSampleGate.open()
                await Task.yield()
            }
        }
        let keptKeyboardScreens = loadKeyboardScreens(directoryURL: keyboardScreensDirectoryURL)
        keyboardScreens.append(keptKeyboardScreens)
        if closedLoopRequestsTranslation(step: step, mode: translationRequestMode) {
            controller.handleTranslationRequest(
                requestNumber: UInt64(index + 1),
                chatSelectionState: chatSelectionState(chatID: nil),
                screenSelectionState: step.screen.keyboard == .poppo && step.screen.keyboardVisibleFraction >= 1
                    ? keyboardScreenSelectionState(
                        screens: keptKeyboardScreens,
                        selectedNumbers: selectedKeyboardScreenNumbers(screens: keptKeyboardScreens, selectionChanges: [:])
                    )
                    // 空: キーボードに画面が並んでいない時の頼み (Poppo のキーボードが出きっていない段では、利用者は画面を選べない)
                    : keyboardScreenSelectionState(screens: [], selectedNumbers: [])
            )
            while let readingTask = controller.readingTask {
                await readingTask.value
            }
        }
        latestReadings.append(loadLatestReading(fileURL: latestReadingFileURL))
    }
    let result = ClosedLoopSessionResult(
        translatedMessageTexts: translatedMessageTexts,
        replyInputMessages: replyInputMessages,
        latestReadings: latestReadings,
        keyboardScreens: keyboardScreens,
        diagnostics: controller.diagnostics
    )
    controller.stop()
    await controller.captureVideoFinishTask?.value
    return result
}

/// 再現の中の偽物の翻訳。originalText (空白と改行を除いた形) がキーを含む時はその訳文を返す (キーが長いものを先に見る)。
/// どのキーも含まない時は、日本語の文字を含む原文はそのまま、それ以外は「（訳）」を前に付けて返す
nonisolated func closedLoopFakeTranslation(originalText: String, translations: [String: String]) -> String {
    let normalizedOriginalText = originalText.filter { !$0.isWhitespace }
    if let key = translations.keys.sorted(by: { $0.count > $1.count }).first(where: { normalizedOriginalText.contains($0.filter { !$0.isWhitespace }) }),
        let translation = translations[key]
    {
        return translation
    }
    return containsJapaneseCharacter(text: originalText) ? originalText : "（訳）\(originalText)"
}

/// text に、ひらがな・カタカナ・漢字のどれかが入っているかを返す
nonisolated func containsJapaneseCharacter(text: String) -> Bool {
    text.unicodeScalars.contains { scalar in
        // ひらがな・カタカナ (U+3040〜U+30FF) と、漢字 (U+4E00〜U+9FFF)
        (0x3040...0x30FF).contains(scalar.value) || (0x4E00...0x9FFF).contains(scalar.value)
    }
}

#endif
