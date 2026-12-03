import SwiftUI
import UIKit

struct CloudSyncSheet: View {
    @Environment(EcutViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    @State private var secretInput: String = ""
    @State private var endpointInput: String = SyncCredentialStore.defaultEndpointUrl
    @State private var revealSecret: Bool = false
    @State private var showDeleteVaultConfirm: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Label("同步状态", systemImage: viewModel.cloudSyncEnabled ? "icloud.and.arrow.up.fill" : "icloud.slash")
                            .foregroundStyle(viewModel.cloudSyncEnabled ? EcutTheme.proGreen : EcutTheme.textSecondary)
                        Spacer()
                        if viewModel.isCloudSyncing {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(viewModel.cloudSyncStatusText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(viewModel.cloudSyncErrorText != nil ? EcutTheme.proRed : EcutTheme.textPrimary)
                    }

                    if !viewModel.cloudSyncLastSuccessText.isEmpty {
                        HStack {
                            Text("上次同步")
                            Spacer()
                            Text(viewModel.cloudSyncLastSuccessText)
                                .foregroundStyle(EcutTheme.textSecondary)
                        }
                        .font(.caption)
                    }

                    if !viewModel.cloudSyncVaultId.isEmpty {
                        HStack {
                            Text("Vault ID")
                            Spacer()
                            Text(String(viewModel.cloudSyncVaultId.prefix(12)) + "…")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(EcutTheme.textSecondary)
                        }
                    }

                    if let err = viewModel.cloudSyncErrorText, !err.isEmpty {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(EcutTheme.proRed)
                    }
                } header: {
                    Text("端到端加密同步（iOS ⇄ Android）")
                } footer: {
                    Text("课表、手动课程、提醒事项与配色偏好均在本机使用 AES-256-GCM 加密后上传，服务器无法读取明文。")
                }

                Section {
                    HStack(spacing: 8) {
                        if revealSecret {
                            TextField("输入或生成同步密钥", text: $secretInput)
                                .font(.system(.subheadline, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("输入或生成同步密钥", text: $secretInput)
                                .font(.system(.subheadline, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }

                        Button {
                            revealSecret.toggle()
                        } label: {
                            Image(systemName: revealSecret ? "eye.slash" : "eye")
                                .foregroundStyle(EcutTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 12) {
                        Button {
                            secretInput = viewModel.generateNewSyncSecret()
                            revealSecret = true
                        } label: {
                            Label("生成新密钥", systemImage: "key.fill")
                                .font(.caption.weight(.bold))
                        }

                        Spacer()

                        if !secretInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button {
                                UIPasteboard.general.string = secretInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                viewModel.showToast("已复制同步密钥，可粘贴到另一台设备")
                            } label: {
                                Label("复制密钥", systemImage: "doc.on.doc")
                                    .font(.caption.weight(.bold))
                            }
                        }
                    }
                } header: {
                    Text("同步密钥（双端保持一致即可互通）")
                }

                Section {
                    TextField("https://sync.course.ysqgd.top", text: $endpointInput)
                        .font(.system(.subheadline, design: .monospaced))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("同步服务器地址")
                }

                Section {
                    Button {
                        viewModel.enableCloudSync(secret: secretInput, endpoint: endpointInput)
                    } label: {
                        HStack {
                            Spacer()
                            Text(viewModel.cloudSyncEnabled ? "保存配置并立即同步" : "启用并立即同步")
                                .fontWeight(.bold)
                            Spacer()
                        }
                    }
                    .disabled(secretInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isCloudSyncing)

                    if viewModel.cloudSyncEnabled {
                        Button {
                            Task { await viewModel.syncCloudNow(silent: false) }
                        } label: {
                            HStack {
                                Spacer()
                                Text("立即双向同步")
                                Spacer()
                            }
                        }
                        .disabled(viewModel.isCloudSyncing)

                        Button("暂停云同步（保留本地数据）") {
                            viewModel.disableCloudSync()
                        }
                        .foregroundStyle(EcutTheme.proOrange)
                    }
                }

                if !viewModel.cloudSyncSecret.isEmpty || !secretInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section {
                        Button("清空云端加密库并断开同步", role: .destructive) {
                            showDeleteVaultConfirm = true
                        }
                        .disabled(viewModel.isCloudSyncing)
                    }
                }
            }
            .navigationTitle("云端加密同步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear {
                secretInput = viewModel.cloudSyncSecret
                endpointInput = viewModel.cloudSyncEndpoint
            }
            .confirmationDialog(
                "确认永久清空云端加密数据？",
                isPresented: $showDeleteVaultConfirm,
                titleVisibility: .visible
            ) {
                Button("清空云端并断开", role: .destructive) {
                    Task {
                        await viewModel.deleteCloudVaultAndDisable()
                        secretInput = ""
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("仅删除云端 D1/R2 密文数据，不会删除本机已有的课表与提醒。")
            }
        }
    }
}
