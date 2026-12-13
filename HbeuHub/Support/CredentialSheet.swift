import SwiftUI

/// 存登录凭据。只存这一台设备的钥匙串，不同步、不上传。
struct CredentialSheet: View {
    let site: SiteConfig

    @Environment(\.dismiss) private var dismiss

    @State private var username = ""
    @State private var password = ""
    @State private var hasSaved = false
    @State private var savedHint = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("学号 / 工号", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.username)
                    SecureField("密码", text: $password)
                        .textContentType(.password)
                } header: {
                    Text("登录凭据")
                } footer: {
                    Text("存在本机钥匙串，只对这个 App 可见。登录页加载完成后自动填好，点一下登录按钮就行——不会替你提交。")
                }

                Section {
                    Button(savedHint ? "已保存" : "保存") {
                        let credential = Credential(username: username.trimmingCharacters(in: .whitespaces),
                                                    password: password)
                        if CredentialStore.save(credential, for: site.id) {
                            hasSaved = true
                            savedHint = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(username.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)

                    if hasSaved {
                        Button("删除已保存的凭据", role: .destructive) {
                            CredentialStore.delete(for: site.id)
                            username = ""
                            password = ""
                            hasSaved = false
                            savedHint = false
                        }
                    }
                }
            }
            .navigationTitle(site.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                if let existing = CredentialStore.load(for: site.id) {
                    username = existing.username
                    password = existing.password
                    hasSaved = true
                }
            }
        }
    }
}
