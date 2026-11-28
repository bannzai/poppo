import SwiftUI

/// アイコンと同じ鳥の絵を、アイコンと同じ色の丸い地の上に置いたもの。本体アプリの、中身がまだ無い場面の案内に置く。
/// 飾りのため、読み上げの対象にしない
struct PoppoBirdView: View {
    var body: some View {
        Image("PoppoBird")
            .resizable()
            .scaledToFit()
            // 12: 尾羽とくちばしが丸い地の縁に触れない余白
            .padding(12)
            // 104: 案内の見出し (title3) の上に置いて、絵が見出しより目立ちすぎず、目とくちばしが見分けられる大きさ
            .frame(width: 104, height: 104)
            .background(.poppoBirdBackground, in: .circle)
            .accessibilityHidden(true)
    }
}

/// 画面の中央に出す案内 (PoppoEmptyStateView と、読み取りの結果が無い時の文) の周りの余白。
/// 24: 画面の端から文までの余白を、一覧の行の文の位置 (端から約 20〜36pt) とそろえる
let poppoGuidePadding: CGFloat = 24

extension View {
    /// 画面の中央に出す案内の見出しの見た目 (太い title3・中央寄せ) にする
    func poppoGuideTitle() -> some View {
        font(.title3.bold())
            .multilineTextAlignment(.center)
    }
}

/// 中身がまだ無い場面の案内。鳥の絵・見出し・説明・操作を縦に並べて、画面の中央に出す
struct PoppoEmptyStateView<Actions: View>: View {
    /// 見出し
    let title: Text
    /// 見出しの下に出す説明
    let description: Text
    /// 説明の下に出す操作。無い時は EmptyView を渡す
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        // 16: 絵・文・操作の 3 つのかたまりを、かたまりの中の間隔 (8) の 2 倍で分ける
        VStack(spacing: 16) {
            PoppoBirdView()
            // 8: 見出しと説明が 1 つのかたまりに見える間隔
            VStack(spacing: 8) {
                title
                    .poppoGuideTitle()
                description
                    .font(.subheadline)
                    .foregroundStyle(.poppoSecondaryText)
            }
            .multilineTextAlignment(.center)
            actions()
        }
        .padding(poppoGuidePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
