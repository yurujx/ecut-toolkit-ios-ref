import SwiftUI

struct ContentView: View {
    @Environment(EcutViewModel.self) private var viewModel
    @State private var selectedTab = 0
    @State private var attachBackgroundWebView = false
    @State private var showLaunchOverlay = true

    var body: some View {
        @Bindable var vm = viewModel

        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                ScheduleView()
                    .tabItem {
                        Label("课表", systemImage: "calendar")
                    }
                    .tag(0)

                GradeView()
                    .tabItem {
                        Label("成绩", systemImage: "chart.bar.fill")
                    }
                    .tag(1)

                EmptyClassroomView()
                    .tabItem {
                        Label("教室", systemImage: "door.left.hand.open")
                    }
                    .tag(2)

                MoreView()
                    .tabItem {
                        Label("更多", systemImage: "square.grid.2x2.fill")
                    }
                    .tag(3)
            }
            .tint(EcutTheme.brandPrimary)
            .background(EcutTheme.canvasBg.ignoresSafeArea())
            // Mount off-layout full-viewport background WKWebView in a 0x0 anchor so it never shifts safe area or hides headers.
            .background(alignment: .topLeading) {
                Color.clear
                    .frame(width: 0, height: 0)
                    .overlay(alignment: .topLeading) {
                        if attachBackgroundWebView && !vm.showAuthSheet {
                            BackgroundWKWebViewHost(webView: viewModel.webEngine.getOrCreateWebView())
                                .frame(width: 390, height: 844)
                                .opacity(0.011)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
            }

            if let toast = viewModel.toastMessage {
                Text(toast)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        Capsule()
                            .fill(Color(hex: 0x0F172A).opacity(0.9))
                            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                    )
                    .padding(.bottom, 64)
                    .padding(.horizontal, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if showLaunchOverlay {
                LaunchTransitionOverlay {
                    withAnimation(.easeInOut(duration: 0.32)) {
                        showLaunchOverlay = false
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 1.03)))
                .zIndex(50)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.toastMessage)
        .task {
            try? await Task.sleep(for: .milliseconds(30))
            attachBackgroundWebView = true
            try? await Task.sleep(for: .milliseconds(1350))
            if showLaunchOverlay {
                withAnimation(.easeInOut(duration: 0.42)) {
                    showLaunchOverlay = false
                }
            }
        }
        .sheet(isPresented: $vm.showAuthSheet) {
            AuthWebViewSheet()
                .environment(viewModel)
        }
        .sheet(item: $vm.incomingICSImport) { package in
            ExternalICSImportSheet(package: package)
                .environment(viewModel)
        }
        .sheet(item: $vm.incomingJSONImport) { package in
            ExternalJSONImportSheet(package: package)
                .environment(viewModel)
        }
    }
}

/// Sleek, zero-overhead connection status indicator pill integrated into tab headers (Scheme A).
struct CompactConnectionStatusPill: View {
    @Environment(EcutViewModel.self) private var viewModel
    var showChannelLabel: Bool = true

    private var statusColor: Color {
        if viewModel.isAutoLoggingIn || viewModel.sessionState == .syncing || viewModel.sessionState == .portalLoggedIn {
            return EcutTheme.proOrange
        }
        switch viewModel.sessionState {
        case .liveJwglxt: return EcutTheme.proGreen
        case .notLoggedIn: return EcutTheme.textTertiary
        case .portalLoggedIn, .syncing: return EcutTheme.proOrange
        }
    }

    private var pillText: String {
        if viewModel.sessionState == .syncing { return "同步" }
        if viewModel.isAutoLoggingIn { return "登录中" }
        if viewModel.sessionState == .portalLoggedIn { return "跳转中" }
        return showChannelLabel ? viewModel.networkRoute.shortLabel : (viewModel.sessionState == .liveJwglxt ? "在线" : "未连")
    }

    var body: some View {
        Menu {
            Text("\(viewModel.sessionState.label) · \(viewModel.networkRoute.label)")

            Divider()

            Button {
                viewModel.switchNetworkRouteForSession(.campusEhall)
            } label: {
                HStack {
                    Label("校内直连 (ehall)", systemImage: "wifi")
                    if viewModel.networkRoute == .campusEhall {
                        Image(systemName: "checkmark")
                    }
                }
            }

            Button {
                viewModel.switchNetworkRouteForSession(.atrustWebVpn)
            } label: {
                HStack {
                    Label("校外 aTrust WebVPN", systemImage: "lock.shield")
                    if viewModel.networkRoute == .atrustWebVpn {
                        Image(systemName: "checkmark")
                    }
                }
            }

            Button {
                Task { await viewModel.refreshNetworkDetection() }
            } label: {
                Label("重新探测当前网络", systemImage: "antenna.radiowaves.left.and.right")
            }

            Divider()

            if viewModel.sessionState == .liveJwglxt || viewModel.sessionState == .syncing {
                Button {
                    viewModel.syncSchedule()
                } label: {
                    Label("立即同步课表与成绩", systemImage: "arrow.triangle.2.circlepath")
                }

                Button {
                    viewModel.openManualWebBrowser()
                } label: {
                    Label("打开正方教务网页", systemImage: "safari")
                }
            } else {
                if viewModel.hasSavedCredentials() {
                    Button {
                        viewModel.startBackgroundAutoLogin()
                    } label: {
                        Label("静默重新自动登录", systemImage: "bolt.fill")
                    }
                }
                Button {
                    viewModel.openLoginPortal()
                } label: {
                    Label("打开登录认证网页", systemImage: "person.badge.key")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6.5, height: 6.5)
                Text(pillText)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 5)
            .background(Capsule().fill(statusColor.opacity(0.12)))
        }
    }
}

private struct LaunchTransitionOverlay: View {
    let onDismissEarly: () -> Void
    @State private var appear = false

    var body: some View {
        ZStack {
            EcutTheme.canvasBg.ignoresSafeArea()

            VStack(spacing: 18) {
                Spacer()

                ZStack {
                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .fill(Color(light: .white, dark: Color(hex: 0xF8FAFF)))
                        .frame(width: 146, height: 146)
                        .overlay(
                            RoundedRectangle(cornerRadius: 32, style: .continuous)
                                .stroke(EcutTheme.brandPrimary.opacity(0.18), lineWidth: 1.5)
                        )
                        .shadow(color: EcutTheme.brandPrimary.opacity(0.14), radius: 20, y: 8)

                    Image("EcutCrest")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 118, height: 122)
                }
                .scaleEffect(appear ? 1.0 : 0.84)

                VStack(spacing: 6) {
                    Text("东华理工教务助手")
                        .font(.title2.weight(.heavy))
                        .foregroundStyle(EcutTheme.textPrimary)
                    Text("敦本务实 · 崇义奉公")
                        .font(.footnote.weight(.semibold))
                        .tracking(2.0)
                        .foregroundStyle(EcutTheme.textSecondary)
                }

                Spacer()

                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(EcutTheme.brandPrimary)
                    Text("正在初始化课表与校园通道…")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(EcutTheme.textTertiary)
                }
                .padding(.bottom, 34)
            }
            .padding(.horizontal, 24)
            .opacity(appear ? 1.0 : 0.2)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onDismissEarly()
        }
        .onAppear {
            withAnimation(.spring(response: 0.48, dampingFraction: 0.82)) {
                appear = true
            }
        }
    }
}
