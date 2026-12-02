import SwiftUI
import WebKit

struct AuthWebViewSheet: View {
    @Environment(EcutViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    @State private var showCredentialEditor = false
    @State private var inputUsername = ""
    @State private var inputPassword = ""
    @State private var rememberEnabled = true
    @State private var autoLogin = true

    var body: some View {
        let isLoggedIn = viewModel.sessionState == .liveJwglxt || viewModel.sessionState == .syncing
        let isAutomating = viewModel.isAutoLoggingIn || viewModel.sessionState == .portalLoggedIn || viewModel.sessionState == .syncing
        let bannerAccent = isLoggedIn ? EcutTheme.proGreen : EcutTheme.brandPrimary
        let bannerIcon = isLoggedIn ? "checkmark.circle.fill" : (isAutomating ? "bolt.badge.checkmark" : "info.circle.fill")
        let dismissLabel: String = {
            switch viewModel.sessionState {
            case .liveJwglxt:
                return "已登录 · 返回"
            case .syncing:
                return "自动同步中"
            default:
                return "关闭"
            }
        }()

        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    if isAutomating && viewModel.sessionState != .liveJwglxt {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(bannerAccent)
                    } else {
                        Image(systemName: bannerIcon)
                            .foregroundStyle(bannerAccent)
                    }
                    Text(viewModel.authBannerText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(isLoggedIn ? EcutTheme.proGreen : EcutTheme.textPrimary)
                        .lineLimit(2)
                    Spacer()
                    if isLoggedIn && viewModel.shouldAutoDismissAuthOnSync {
                        Text("1秒后自动收起")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(EcutTheme.proGreen)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(EcutTheme.proGreen.opacity(0.14)))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(bannerAccent.opacity(isLoggedIn ? 0.14 : 0.09))
                .animation(.easeInOut(duration: 0.2), value: viewModel.sessionState)

                EcutWKWebView(webView: viewModel.webEngine.getOrCreateWebView())
            }
            .navigationTitle(viewModel.currentWebTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if isLoggedIn {
                        Button {
                            dismiss()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption.weight(.bold))
                                Text(dismissLabel)
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(EcutTheme.proGreen))
                        }
                    } else {
                        Button("关闭") { dismiss() }
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        inputUsername = viewModel.savedCredentials.username
                        inputPassword = viewModel.savedCredentials.password
                        rememberEnabled = viewModel.savedCredentials.rememberEnabled
                        autoLogin = viewModel.autoLoginEnabled
                        showCredentialEditor = true
                    } label: {
                        Image(systemName: "key.fill")
                    }

                    Button {
                        viewModel.webEngine.enterJwglxtViaSso(route: viewModel.networkRoute)
                    } label: {
                        Image(systemName: "arrow.right.circle")
                    }
                }
            }
            .sheet(isPresented: $showCredentialEditor) {
                NavigationStack {
                    Form {
                        Section {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("学号").font(.caption.weight(.semibold)).foregroundStyle(EcutTheme.textSecondary)
                                TextField("请输入统一认证学号", text: $inputUsername)
                                    .textContentType(.username)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("密码").font(.caption.weight(.semibold)).foregroundStyle(EcutTheme.textSecondary)
                                SecureField("请输入统一认证密码", text: $inputPassword)
                                    .textContentType(.password)
                            }
                        } header: {
                            Text("统一身份认证账号 (CAS / aTrust)")
                        }

                        Section {
                            Toggle("记住密码（加密存储于 iOS Keychain）", isOn: $rememberEnabled)
                                .tint(EcutTheme.brandPrimary)
                            if rememberEnabled {
                                Toggle("进入登录页时自动填充并提交", isOn: $autoLogin)
                                    .tint(EcutTheme.brandPrimary)
                            }
                        }
                    }
                    .navigationTitle("自动登录凭证")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showCredentialEditor = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("保存") {
                                viewModel.saveCredentials(
                                    username: inputUsername,
                                    password: inputPassword,
                                    rememberEnabled: rememberEnabled,
                                    autoLogin: autoLogin
                                )
                                showCredentialEditor = false
                            }
                            .fontWeight(.bold)
                        }
                    }
                }
                .presentationDetents([.medium])
            }
        }
    }
}

struct EcutWKWebView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView {
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        return webView
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {
        uiView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }
}

struct BackgroundWKWebViewHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> UIView {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        host.isUserInteractionEnabled = false
        attachIfNeeded(to: host)
        return host
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        attachIfNeeded(to: uiView)
    }
    private func attachIfNeeded(to host: UIView) {
        // Keep full mobile viewport dimensions in background so responsive aTrust/CAS SPAs render & measure normally.
        webView.autoresizingMask = []
        let targetFrame = CGRect(x: 0, y: 0, width: 390, height: 844)
        if webView.frame != targetFrame {
            webView.frame = targetFrame
        }
        if webView.superview !== host || webView.window == nil {
            host.addSubview(webView)
        }
    }
}
