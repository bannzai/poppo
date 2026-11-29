import SwiftUI

/// 初回の案内の画面。OnboardingPage の画面を順にページ送りで出し、最後の画面のほかはどの画面からも飛ばせる (最後の画面は「はじめる」で閉じる)。
/// 各画面には鳥が居て、その画面で説明している物 (チャットの発言・スクリーンショット・キーボード・取り込み) を動きで示す
struct OnboardingView: View {
    /// 最後の画面の「はじめる」か、途中の「スキップ」を押した時に呼ぶ処理。案内を閉じる
    let finish: () -> Void
    /// 今出している画面
    @State private var page: OnboardingPage = .introduction

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                // 最後の画面には「はじめる」があるため、飛ばす操作を出さない
                if nextOnboardingPage(currentPage: page) != nil {
                    Button(action: finish) {
                        // ja: スキップ
                        Text("Skip")
                            .font(.body.weight(.semibold))
                    }
                    // 主な文の色を当てているため、押せる文の色を明示する (当てないと主な文の色で出て、押せると分からない)
                    .foregroundStyle(.poppoAccent)
                    .accessibilityIdentifier("onboarding_skip_button")
                }
            }
            // 44: 押せる最小の高さ (44pt) にして、最後の画面で「スキップ」が消えても下の中身が上下に動かないようにする
            .frame(height: 44)
            .padding(.horizontal, poppoGuidePadding)

            TabView(selection: $page) {
                ForEach(OnboardingPage.allCases, id: \.self) { onboardingPage in
                    OnboardingPageView(page: onboardingPage)
                        .tag(onboardingPage)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            OnboardingPageIndicator(page: page)
                // 16: 点の並びとボタンの間を、ボタンと画面の下端の間 (16) と同じにして、下の 2 つが 1 つのかたまりに見えるようにする
                .padding(.bottom, 16)

            Button {
                if let nextPage = nextOnboardingPage(currentPage: page) {
                    withAnimation {
                        page = nextPage
                    }
                } else {
                    finish()
                }
            } label: {
                Group {
                    if nextOnboardingPage(currentPage: page) != nil {
                        // ja: 次へ
                        Text("Next")
                    } else {
                        // ja: はじめる
                        Text("Get started")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.poppoAccentFilled)
            .accessibilityIdentifier(nextOnboardingPage(currentPage: page) != nil ? "onboarding_next_button" : "onboarding_start_button")
            .padding(.horizontal, poppoGuidePadding)
            // 16: 画面の下端の安全領域の上に、ボタンが端に貼り付いて見えない余白
            .padding(.bottom, 16)
        }
        .poppoScreenBackground()
        // 初回の起動と開発者メニューの 2 つの出し口で、全画面で重ねて出す時に根の見た目が届くかに頼らず同じ見た目にするため、ここでも当てる
        .poppoThemed()
    }
}

/// 今どの画面にいるかを示す点の並び。飾りのため、読み上げの対象にしない (読み上げでは各画面の見出しで分かる)
private struct OnboardingPageIndicator: View {
    /// 今出している画面
    let page: OnboardingPage

    var body: some View {
        // 8: 点の大きさと同じ間隔にして、点の並びが 1 つのかたまりに見えるようにする
        HStack(spacing: 8) {
            ForEach(OnboardingPage.allCases, id: \.self) { onboardingPage in
                Capsule()
                    // 0.35: 補助の文の色を薄めて、今の画面の点 (押せるものの色) より目立たず、地の上で点が見える濃さ
                    .fill(onboardingPage == page ? Color.poppoAccent : Color.poppoSecondaryText.opacity(0.35))
                    // 22: 今の画面の点だけ横に伸ばし、色に頼らず形でも見分けられるようにする。8: 小さすぎず、中身より目立たない点の大きさ
                    .frame(width: onboardingPage == page ? 22 : 8, height: 8)
            }
        }
        .animation(.easeInOut, value: page)
        .accessibilityHidden(true)
    }
}

/// 案内の 1 枚の画面。上に鳥の動く絵、下に見出しと説明を出す
private struct OnboardingPageView: View {
    /// 出す画面
    let page: OnboardingPage

    var body: some View {
        // 文字を大きくする設定 (Dynamic Type) で絵と文が画面の高さに収まらない時も全文を読めるよう、縦に送れるようにする。
        // 収まる時は送れず、絵と文を画面の上下の中央に置く
        GeometryReader { proxy in
            ScrollView {
                // 32: 絵と文の 2 つのかたまりを、PoppoEmptyStateView のかたまりの間隔 (16) の 2 倍で分ける (絵が大きいため)
                VStack(spacing: 32) {
                    Group {
                        switch page {
                        case .introduction:
                            OnboardingIntroductionIllustration()
                        case .screenshot:
                            OnboardingScreenshotIllustration()
                        case .keyboard:
                            OnboardingKeyboardIllustration()
                        case .screenCapture:
                            OnboardingScreenCaptureIllustration()
                        }
                    }
                    // 絵の中の文字は飾りで読み上げの対象でもないため、文字を大きくする設定でも既定の大きさ (.large) までにして、
                    // 絵が大きくなって見出しと説明を画面の下へ押し出さないようにする。見出しと説明は設定どおり大きくする
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    // 280: 4 つの絵のうち最も高いキーボードの絵 (撮った画面で約 274) が収まる高さにして、4 枚の見出しの位置をそろえる。
                    // iPhone SE の高さでも見出しと説明が画面に入る。最小の高さにして、絵がそれより高い時も伸ばして上端が切れないようにする
                    .frame(minHeight: 280)
                    .accessibilityHidden(true)

                    // 12: 見出しと説明が 1 つのかたまりに見え、見出しが大きい分だけ PoppoEmptyStateView (8) より広げる
                    VStack(spacing: 12) {
                        title
                            .font(.title2.bold())
                        description
                            .font(.body)
                            .foregroundStyle(.poppoSecondaryText)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, poppoGuidePadding)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// 画面の見出し
    private var title: Text {
        switch page {
        case .introduction:
            // ja: 外国語のチャットを手伝います
            Text("I help with chats in other languages")
        case .screenshot:
            // ja: スクリーンショットから読む
            Text("Read from a screenshot")
        case .keyboard:
            // ja: キーボードを追加する
            Text("Add the keyboard")
        case .screenCapture:
            // ja: 取り込みでも読めます
            Text("Or read with screen capture")
        }
    }

    /// 見出しの下に出す説明
    private var description: Text {
        switch page {
        case .introduction:
            // ja: 画面のチャットを翻訳して
            //
            // 返信案を出します
            Text("I translate the chat on your screen\nand suggest replies")
        case .screenshot:
            // ja: チャットのスクリーンショットを撮って
            //
            // このアプリで選ぶと
            //
            // 翻訳と返信案が出ます
            Text("Take a screenshot of a chat\nand pick it in this app\nto see translations and replies")
        case .keyboard:
            // ja: 設定アプリを開いて
            //
            // 一般 › キーボード › キーボード
            //
            // › 新しいキーボードを追加 › 「Poppo」
            Text("Open the Settings app and go to\nGeneral › Keyboard › Keyboards\n› Add New Keyboard › '\(Text(verbatim: "Poppo"))'")
        case .screenCapture:
            // ja: このアプリで取り込みを始めて
            //
            // チャットの入力欄でキーボードを「Poppo」にすると
            //
            // 翻訳と返信案が出ます
            Text("Start screen capture in this app\nthen switch to the '\(Text(verbatim: "Poppo"))' keyboard in a chat\nto see translations and replies")
        }
    }
}

/// 繰り返し動く案内の絵。phases の段階を順に繰り返し、端末の「視差効果を減らす」がオンの時は動かさず restingPhase の段階で止める
private struct OnboardingLoopingAnimation<Phase: Equatable, Content: View>: View {
    /// 順に繰り返す動きの段階
    let phases: [Phase]
    /// 動きを止める時に出す段階。説明している物がすべて見える段階を渡す
    let restingPhase: Phase
    /// 段階ごとの絵
    @ViewBuilder let content: (Phase) -> Content
    /// 端末の「視差効果を減らす」の設定がオンか
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            content(restingPhase)
        } else {
            PhaseAnimator(phases, content: content) { phase in
                // 0.9: 鳥の動きと物の移り変わりを目で追える速さ。0.25: 鳥が跳ねて止まる時に少しだけ弾み、跳ね続けて見えない弾み
                let animation = Animation.spring(duration: 0.9, bounce: 0.25)
                // 1.6: 最初の段階へ戻る前に、最後の段階 (訳した文・返信案が出た所) を読める時間だけ止める。
                // 1 周 (2〜3 段階) が 4 秒前後に収まる
                return phase == phases.first ? animation.delay(1.6) : animation
            }
        }
    }
}

/// 鳥の絵。tilt は首をかしげる角度、lift は上に跳ねる高さ
private struct OnboardingBird: View {
    /// 首をかしげる角度 (度)。正の値は時計回り
    let tilt: Double
    /// 上に跳ねる高さ (pt)
    let lift: CGFloat

    var body: some View {
        PoppoBirdView()
            .rotationEffect(.degrees(tilt))
            .offset(y: -lift)
    }
}

/// チャットの発言の吹き出しの見た目。text は吹き出しに出す文、isTranslation は訳した文 (押せるものの色で出す) か
private struct OnboardingChatBubble: View {
    /// 吹き出しに出す文
    let text: Text
    /// 訳した文か。訳した文は、原文と見分けられるよう押せるものの色の薄い地に出す
    let isTranslation: Bool

    var body: some View {
        text
            .font(.callout.weight(isTranslation ? .semibold : .regular))
            .foregroundStyle(isTranslation ? Color.poppoAccent : Color.poppoPrimaryText)
            // 14・10: callout の文の周りに、カードの角 (16) の丸みが文にかからない余白
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isTranslation ? Color.poppoAccent.opacity(poppoTintedFillOpacity) : Color.poppoSurface, in: .rect(cornerRadius: poppoCardCornerRadius))
    }
}

/// 何ができるかの画面の絵の段階
private enum OnboardingIntroductionPhase: CaseIterable {
    /// 鳥だけが居る
    case waiting
    /// 外国語の発言が届く
    case message
    /// 鳥がうなずいて、訳した文を出す
    case translated
}

/// 何ができるかの画面の絵。外国語の発言が届き、鳥が首をかしげてから訳した文を出す
private struct OnboardingIntroductionIllustration: View {
    var body: some View {
        OnboardingLoopingAnimation(phases: OnboardingIntroductionPhase.allCases, restingPhase: .translated) { phase in
            // 12: 外国語の発言・訳した文・鳥が、上から順に 1 つの流れに見える間隔
            VStack(spacing: 12) {
                // 見本の発言は、訳す前の文として外国語 (スペイン語) のまま出す
                OnboardingChatBubble(text: Text(verbatim: "¿Nos vemos a las 3?"), isTranslation: false)
                    .opacity(phase == .waiting ? 0 : 1)
                    // -40: 発言が左から届いたように見える距離 (吹き出しの幅の 3 分の 1 ほど)
                    .offset(x: phase == .waiting ? -40 : 0)
                // ja: 3時に会える？
                OnboardingChatBubble(text: Text("See you at 3?"), isTranslation: true)
                    .opacity(phase == .translated ? 1 : 0)
                    // 0.6: 訳した文が鳥の上に小さく現れてから元の大きさに広がり、鳥が出したように見える大きさ
                    .scaleEffect(phase == .translated ? 1 : 0.6)
                // -10・8: 届いた発言を見て首をかしげ、訳せたら小さく跳ねる
                OnboardingBird(tilt: phase == .message ? -10 : 0, lift: phase == .translated ? 8 : 0)
            }
        }
    }
}

/// スクリーンショットから読む画面の絵の段階
private enum OnboardingScreenshotPhase: CaseIterable {
    /// 鳥がスクリーンショットを持っている
    case holding
    /// スクリーンショットをアプリへ運ぶ
    case carried
    /// 読み取って、訳した文と返信案を出す
    case read
}

/// スクリーンショットから読む画面の絵。鳥がチャットのスクリーンショットを運び、読み取った翻訳と返信案が出る
private struct OnboardingScreenshotIllustration: View {
    var body: some View {
        OnboardingLoopingAnimation(phases: OnboardingScreenshotPhase.allCases, restingPhase: .read) { phase in
            // 12: 運んだスクリーンショットと、読み取った結果が 1 つの流れに見える間隔
            VStack(spacing: 12) {
                // 16: 鳥とスクリーンショットの見本を、別の物として並べて見せる間隔
                HStack(alignment: .bottom, spacing: 16) {
                    // 14・12: スクリーンショットを運ぶ時に、運ぶ先へ体を傾けて飛び上がる
                    OnboardingBird(tilt: phase == .carried ? 14 : 0, lift: phase == .carried ? 12 : 0)
                    OnboardingScreenshotCard()
                        // 運ぶ前はスクリーンショットを鳥の手元 (左下) に小さく置き、運ぶと読み取りの位置 (右) に移す。
                        // 0.6・-70・-10: 鳥の体 (104) に重なる手元の位置に、鳥より小さく置く
                        .scaleEffect(phase == .holding ? 0.6 : 1, anchor: .bottomLeading)
                        .offset(x: phase == .holding ? -70 : 0, y: phase == .holding ? -10 : 0)
                }
                // 6: 訳した文と返信案が 1 組に見える間隔
                VStack(spacing: 6) {
                    // ja: 3時に会える？
                    OnboardingChatBubble(text: Text("See you at 3?"), isTranslation: true)
                    // ja: いいですね
                    OnboardingReplyChip(text: Text("Sounds good"), isHighlighted: true)
                }
                .opacity(phase == .read ? 1 : 0)
                // 0.8: 読み取った結果が、見本の下から少し広がって現れたように見える大きさ
                .scaleEffect(phase == .read ? 1 : 0.8)
            }
        }
    }
}

/// チャットのスクリーンショットの見本の絵。文字の代わりに、発言の形の帯を並べる
private struct OnboardingScreenshotCard: View {
    var body: some View {
        // 8: 発言の帯どうしが別の発言に見える間隔
        VStack(alignment: .leading, spacing: 8) {
            // 60・40・50: 発言ごとに長さを変えて、チャットの画面に見せる (カードの中の幅は約 80)。右寄せの帯は自分の発言
            // 12: callout の文字の高さに近い帯の高さにして、1 行の発言に見せる
            Capsule().frame(width: 60, height: 12)
            Capsule().frame(width: 40, height: 12)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Capsule().frame(width: 50, height: 12)
        }
        // 0.35: 文字の代わりの帯を、カードの地の上で発言の形が分かり、文字に見えない薄さにする
        .foregroundStyle(Color.poppoSecondaryText.opacity(0.35))
        // 14: カードの角の丸み (16) に帯がかからない余白
        .padding(14)
        // 110・140: 縦長の画面の比率 (iPhone の画面の縦横の比に近い) で、下に読み取った結果を並べても絵の高さ (260) に収まる大きさ
        .frame(width: 110, height: 140, alignment: .top)
        .poppoCard()
        .overlay {
            RoundedRectangle(cornerRadius: poppoCardCornerRadius)
                // 0.3: カードの縁を、地とカードの色が近いライトの時もカードの形が分かる濃さにする。1: 中の帯より目立たない、最も細い縁
                .stroke(Color.poppoSecondaryText.opacity(0.3), lineWidth: 1)
        }
    }
}

/// 返信案の見本の形。キーボードの返信案と同じく、押せるものの色の文を丸い端の帯に出す
private struct OnboardingReplyChip: View {
    /// 返信案の文
    let text: Text
    /// 鳥が指している返信案か。指している方は濃く塗る
    let isHighlighted: Bool

    var body: some View {
        text
            .font(.callout.weight(.semibold))
            .foregroundStyle(isHighlighted ? Color.poppoOnAccent : Color.poppoAccent)
            // 14・8: 文の周りに、丸い端が文にかからない余白
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isHighlighted ? Color.poppoAccent : Color.poppoAccent.opacity(poppoTintedFillOpacity), in: .capsule)
    }
}

/// キーボードの画面の絵の段階
private enum OnboardingKeyboardPhase: CaseIterable {
    /// 鳥が 1 つ目の返信案を指す
    case firstReply
    /// 鳥が 2 つ目の返信案を指す
    case secondReply
}

/// キーボードの画面の絵。キーボードの見本の上で、鳥がうなずきながら返信案を順に指す
private struct OnboardingKeyboardIllustration: View {
    var body: some View {
        OnboardingLoopingAnimation(phases: OnboardingKeyboardPhase.allCases, restingPhase: .firstReply) { phase in
            // 12: 鳥とキーボードの見本が、上下で 1 つの絵に見える間隔
            VStack(spacing: 12) {
                // 10: 指す返信案の方へ首を傾ける
                OnboardingBird(tilt: phase == .firstReply ? -10 : 10, lift: 0)
                    // -50・50: 返信案の帯 1 つ分ほど左右に動いて、指している返信案の上に来る
                    .offset(x: phase == .firstReply ? -50 : 50)
                // 10: 返信案の段とキーの段を別の段に見せる間隔
                VStack(spacing: 10) {
                    // 8: 返信案の帯どうしが別の返信案に見え、2 つがカードの幅に収まる間隔
                    HStack(spacing: 8) {
                        // ja: いいですね
                        OnboardingReplyChip(text: Text("Sounds good"), isHighlighted: phase == .firstReply)
                        // ja: ではその時に
                        OnboardingReplyChip(text: Text("See you then"), isHighlighted: phase == .secondReply)
                    }
                    // キーボードのキーの並びの見本。文字は出さない。
                    // 6: キーの段どうしの間隔を、標準のキーボードのキーの段の間隔に近づける
                    VStack(spacing: 6) {
                        // 10・9・7: 標準のキーボードの 1 段目から 3 段目のキーの数
                        OnboardingKeyRow(keyCount: 10)
                        OnboardingKeyRow(keyCount: 9)
                        OnboardingKeyRow(keyCount: 7)
                    }
                }
                // 12: カードの角の丸み (16) にキーと返信案がかからない余白
                .padding(12)
                .poppoCard()
            }
        }
    }
}

/// キーボードの見本の 1 段。keyCount 個のキーを横に並べる
private struct OnboardingKeyRow: View {
    /// 並べるキーの数
    let keyCount: Int

    var body: some View {
        // 4: 標準のキーボードのキーの間隔に近い間隔
        HStack(spacing: 4) {
            ForEach(0..<keyCount, id: \.self) { _ in
                // 4: 標準のキーボードのキーの角の丸みに近い値
                RoundedRectangle(cornerRadius: 4)
                    // 0.25: キーを地の上で形が分かり、返信案より目立たない薄さにする
                    .fill(Color.poppoSecondaryText.opacity(0.25))
                    // 22・26: 10 個並べた段がカードの中で画面の幅に収まる、キーの縦長の比率
                    .frame(width: 22, height: 26)
            }
        }
    }
}

/// 取り込みの画面の絵の段階
private enum OnboardingScreenCapturePhase: CaseIterable {
    /// 取り込みの印が小さい
    case small
    /// 取り込みの印が大きくなり、鳥が跳ねる
    case large
}

/// 取り込みの画面の絵。取り込みの印が脈打ち、その横で鳥が跳ねる
private struct OnboardingScreenCaptureIllustration: View {
    var body: some View {
        OnboardingLoopingAnimation(phases: OnboardingScreenCapturePhase.allCases, restingPhase: .large) { phase in
            // 24: 鳥と取り込みの印を、別の物として並べて見せる間隔
            HStack(spacing: 24) {
                // 14: 取り込みの印が大きくなるのに合わせて跳ねる高さ
                OnboardingBird(tilt: 0, lift: phase == .large ? 14 : 0)
                Image(systemName: "record.circle")
                    // 72: 鳥の絵 (104) と並べて、鳥より目立ちすぎない大きさ
                    .font(.system(size: 72))
                    .foregroundStyle(Color.poppoAccent)
                    // 1.1・0.9: 取り込みの印が脈打って見える、元の大きさから 1 割の伸び縮み
                    .scaleEffect(phase == .large ? 1.1 : 0.9)
            }
        }
    }
}

#Preview {
    OnboardingView(finish: {})
}
