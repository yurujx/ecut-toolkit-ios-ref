import SwiftUI

struct MoreView: View {
    @Environment(EcutViewModel.self) private var viewModel
    @State private var showReminders = false
    @State private var showCloudSync = false
    @State private var showLogoutDialog = false

    private var statusColor: Color {
        switch viewModel.sessionState {
        case .notLoggedIn: return EcutTheme.textTertiary
        case .portalLoggedIn: return EcutTheme.brandPrimary
        case .liveJwglxt: return EcutTheme.proGreen
        case .syncing: return EcutTheme.proOrange
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    // 1. Account & Network Hub Card
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(viewModel.studentName.isEmpty ? "东华理工教务账号" : viewModel.studentName)
                                    .font(.headline.weight(.heavy))
                                    .foregroundStyle(EcutTheme.textPrimary)
                                HStack(spacing: 5) {
                                    Circle().fill(statusColor).frame(width: 7, height: 7)
                                    Text(viewModel.sessionState.label)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(statusColor)
                                }
                            }
                            Spacer()
                            Button {
                                if viewModel.sessionState == .notLoggedIn {
                                    viewModel.openLoginPortal()
                                } else {
                                    viewModel.openManualWebBrowser()
                                }
                            } label: {
                                Text(viewModel.sessionState == .notLoggedIn ? "登录教务" : "教务网页")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(EcutTheme.brandPrimary))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }

                        Divider().overlay(EcutTheme.borderSubtle)

                        // Network Auto-Detect Mode
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label(viewModel.networkRoute.label, systemImage: viewModel.networkRoute == .campusEhall ? "wifi" : "lock.shield")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(viewModel.networkRoute == .campusEhall ? EcutTheme.proGreen : EcutTheme.brandPrimary)
                                Spacer()
                                Button {
                                    Task { await viewModel.refreshNetworkDetection() }
                                } label: {
                                    Text(viewModel.isProbingNetwork ? "探测中…" : "重新探测")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(EcutTheme.brandPrimary)
                                }
                            }
                            Text(viewModel.networkProbeDetail)
                                .font(.caption2)
                                .foregroundStyle(EcutTheme.textSecondary)

                            Picker("网络模式", selection: Binding(
                                get: { viewModel.networkDetectMode },
                                set: { viewModel.setNetworkDetectMode($0) }
                            )) {
                                Text("自动探测").tag(NetworkDetectMode.auto)
                                Text("校内直连").tag(NetworkDetectMode.manualCampus)
                                Text("校外 VPN").tag(NetworkDetectMode.manualVpn)
                            }
                            .pickerStyle(.segmented)
                        }

                        if viewModel.savedCredentials.rememberEnabled {
                            Toggle("启动时自动选网并静默登录（Keychain）", isOn: Binding(
                                get: { viewModel.autoLoginEnabled },
                                set: { viewModel.toggleAutoLogin($0) }
                            ))
                            .font(.caption.weight(.semibold))
                            .tint(EcutTheme.brandPrimary)
                        }

                        if viewModel.sessionState != .notLoggedIn || viewModel.savedCredentials.rememberEnabled {
                            Button(role: .destructive) {
                                showLogoutDialog = true
                            } label: {
                                Text("退出登录 / 清理凭证与 Cookie")
                                    .font(.caption.weight(.bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(EcutTheme.proRed.opacity(0.11)))
                                    .foregroundStyle(EcutTheme.proRed)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .ecutCard(cornerRadius: 16)

                    // 2. 2x2 Academic Toolbox
                    VStack(alignment: .leading, spacing: 8) {
                        Text("教务工具箱")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(EcutTheme.textSecondary)
                            .padding(.horizontal, 4)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            NavigationLink {
                                GrabberView().environment(viewModel)
                            } label: {
                                toolboxCard(
                                    icon: "bolt.circle.fill",
                                    color: EcutTheme.brandPrimary,
                                    title: "选课抢课助手",
                                    subtitle: viewModel.isMonitoringGrabber ? "监控巡检运行中" : "自主选课与捡漏"
                                )
                            }
                            .buttonStyle(.plain)

                            NavigationLink {
                                PingjiaoView().environment(viewModel)
                            } label: {
                                toolboxCard(
                                    icon: "star.bubble.fill",
                                    color: EcutTheme.proPurple,
                                    title: "一键教学评价",
                                    subtitle: "全优/混合自动填表"
                                )
                            }
                            .buttonStyle(.plain)

                            Button {
                                showReminders = true
                            } label: {
                                toolboxCard(
                                    icon: "bell.badge.fill",
                                    color: EcutTheme.proOrange,
                                    title: "提醒与待办中心",
                                    subtitle: viewModel.preClassNotifyEnabled ? "课前\(viewModel.preClassLeadMinutes)分自动提醒" : "作业/考试/课前提醒"
                                )
                            }
                            .buttonStyle(.plain)

                            Button {
                                viewModel.openManualWebBrowser()
                            } label: {
                                toolboxCard(
                                    icon: "safari.fill",
                                    color: EcutTheme.proCyan,
                                    title: "教务官方网页",
                                    subtitle: "进入正方/办事大厅"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // 3. Pre-Class Notification Quick Settings
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("课前自动上课提醒", isOn: Binding(
                            get: { viewModel.preClassNotifyEnabled },
                            set: { viewModel.togglePreClassNotify($0) }
                        ))
                        .font(.subheadline.weight(.semibold))
                        .tint(EcutTheme.brandPrimary)

                        if viewModel.preClassNotifyEnabled {
                            HStack {
                                Text("提前提醒时间")
                                    .font(.subheadline)
                                    .foregroundStyle(EcutTheme.textSecondary)
                                Spacer()
                                Menu {
                                    ForEach([5, 10, 15, 20, 30], id: \.self) { m in
                                        Button {
                                            viewModel.setPreClassLeadMinutes(m)
                                        } label: {
                                            HStack {
                                                Text("提前 \(m) 分钟")
                                                if viewModel.preClassLeadMinutes == m {
                                                    Image(systemName: "checkmark")
                                                }
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text("提前 \(viewModel.preClassLeadMinutes) 分钟")
                                            .font(.subheadline.weight(.semibold))
                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.caption2.weight(.semibold))
                                    }
                                    .foregroundStyle(EcutTheme.brandPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(EcutTheme.brandPrimary.opacity(0.11)))
                                }
                            }
                        } else {
                            Text("开启后将基于当前学期课表自动调度未来 7 天的上课通知。")
                                .font(.caption2)
                                .foregroundStyle(EcutTheme.textSecondary)
                        }
                    }
                    .padding(14)
                    .ecutCard(cornerRadius: 15)

                    // 4. E2EE Cloud Sync Card
                    Button {
                        showCloudSync = true
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill((viewModel.cloudSyncEnabled ? EcutTheme.proGreen : EcutTheme.brandPrimary).opacity(0.14))
                                    .frame(width: 40, height: 40)
                                Image(systemName: viewModel.cloudSyncEnabled ? "lock.icloud.fill" : "icloud")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(viewModel.cloudSyncEnabled ? EcutTheme.proGreen : EcutTheme.brandPrimary)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("跨端加密云同步")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(EcutTheme.textPrimary)
                                    Text(viewModel.cloudSyncEnabled ? "已开启" : "未开启")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill((viewModel.cloudSyncEnabled ? EcutTheme.proGreen : EcutTheme.textTertiary).opacity(0.14)))
                                        .foregroundStyle(viewModel.cloudSyncEnabled ? EcutTheme.proGreen : EcutTheme.textSecondary)
                                }
                                Text(viewModel.cloudSyncLastSuccessText.isEmpty ? "iOS / Android 端到端加密互通" : "上次同步：\(viewModel.cloudSyncLastSuccessText)")
                                    .font(.caption2)
                                    .foregroundStyle(viewModel.cloudSyncErrorText != nil ? EcutTheme.proRed : EcutTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if viewModel.isCloudSyncing {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(EcutTheme.textTertiary)
                            }
                        }
                        .padding(14)
                        .ecutCard(cornerRadius: 15)
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
            }
            .background(EcutTheme.canvasBg)
            .navigationTitle("更多功能")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showReminders) {
                RemindersSheet().environment(viewModel)
            }
            .sheet(isPresented: $showCloudSync) {
                CloudSyncSheet().environment(viewModel)
            }
            .confirmationDialog("确认退出教务会话？", isPresented: $showLogoutDialog, titleVisibility: .visible) {
                Button("仅退出网页会话（保留记住的密码）", role: .destructive) {
                    viewModel.logout(clearCreds: false)
                }
                if viewModel.savedCredentials.rememberEnabled {
                    Button("退出并清除本地保存的账号密码", role: .destructive) {
                        viewModel.logout(clearCreds: true)
                    }
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private func toolboxCard(icon: String, color: Color, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(color.opacity(0.14))
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(color)
            }
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(EcutTheme.textPrimary)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(EcutTheme.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .ecutCard(cornerRadius: 15)
    }
}
