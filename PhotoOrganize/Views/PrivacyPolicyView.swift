import SwiftUI

struct PrivacyPolicyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(ReleaseConfiguration.privacyText ?? L("隐私说明暂时无法读取，请稍后重试。"))
                    .accessibilityIdentifier("privacy.body")
                if let name = ReleaseConfiguration.value("operatorName") {
                    Text(L("运营者：%@", name))
                }
                if let email = ReleaseConfiguration.value("privacyEmail") {
                    Text(L("联系邮箱：%@", email))
                }
                if let url = ReleaseConfiguration.webURL("privacyPolicyURL") {
                    Link(L("查看在线隐私政策"), destination: url)
                }
            }
            .font(.body).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(22)
            .kachaCard(cornerRadius: 24).padding(14)
        }
        .background(KachaAmbientBackdrop())
        .navigationTitle(L("隐私政策"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
