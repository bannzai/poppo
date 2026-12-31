import SwiftUI

/// アプリに入れているオープンソースのソフトウェアと辞書の、ライセンスの表記の全文を返す。ファイルを読めない時は nil
nonisolated func thirdPartyLicensesText() -> String? {
    Bundle.main.url(forResource: "ThirdPartyLicenses", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
}

/// アプリに入れているオープンソースのソフトウェアと辞書の、ライセンスの表記を出す画面
struct LicensesView: View {
    /// 閉じる処理
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                if let licensesText = thirdPartyLicensesText() {
                    Text(verbatim: licensesText)
                        .font(.footnote)
                        .foregroundStyle(.poppoPrimaryText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .accessibilityIdentifier("licenses_text")
                }
            }
            .poppoScreenBackground()
            // ja: ライセンス
            .navigationTitle(Text("Licenses"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        // ja: 閉じる
                        Text("Close")
                    }
                    .accessibilityIdentifier("licenses_close")
                }
            }
        }
    }
}

#Preview {
    LicensesView()
}
