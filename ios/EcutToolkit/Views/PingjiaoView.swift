import SwiftUI

struct PingjiaoView: View {
    @Environment(EcutViewModel.self) private var viewModel

    @State private var mixMode = true
    @State private var praiseText = ScheduleAndExportUtils.praisePool.first ?? "老师授课认真负责，讲解清晰。"

    private var totalCount: Int { viewModel.pingjiaoList.count }
    private var pendingCount: Int { viewModel.pingjiaoList.filter(\.isPending).count }
    private var doneCount: Int { totalCount - pendingCount }
    private var progress: Double { totalCount > 0 ? Double(doneCount) / Double(totalCount) : 0 }
    private var currentCourse: PingjiaoCourseItem? {
        guard viewModel.pingjiaoList.indices.contains(viewModel.pingjiaoCurrentIndex) else { return nil }
        return viewModel.pingjiaoList[viewModel.pingjiaoCurrentIndex]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if viewModel.pingjiaoList.isEmpty {
                    EmptySyncStateCard(
                        icon: "star.bubble.fill",
                        title: "尚未拉取教务评教列表",
                        subtitle: "登录正方教务后点击下方按钮，自动读取当前学期教学评价课程列表并支持全优/混合一键填充。",
                        buttonLabel: "拉取教务评教列表",
                        onAction: { viewModel.openPingjiaoAndLoadList() }
                    )
                    .padding(.top, 20)
                } else {
                    // 1. Progress & Current Course Console Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(currentCourse.map { "\($0.courseName) (\($0.teacherName))" } ?? "教学评价控制台")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(EcutTheme.textPrimary)
                                Text(pendingCount > 0 ? "剩余 \(pendingCount) 门待评 · 已完成 \(doneCount)/\(totalCount)" : "当前列表已全部评完")
                                    .font(.caption)
                                    .foregroundStyle(pendingCount == 0 ? EcutTheme.proGreen : EcutTheme.textSecondary)
                            }
                            Spacer()
                            Button {
                                viewModel.moveToNextPendingPingjiao()
                            } label: {
                                Label("下一门", systemImage: "arrow.forward.circle.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(EcutTheme.brandPrimary)
                            }
                            .buttonStyle(.plain)
                        }

                        ProgressView(value: progress)
                            .tint(pendingCount == 0 ? EcutTheme.proGreen : EcutTheme.brandPrimary)

                        Toggle("混合模式（随机1题选良好，防全优限制）", isOn: $mixMode)
                            .font(.caption.weight(.medium))
                            .tint(EcutTheme.brandPrimary)

                        HStack {
                            Text("评语内容").font(.caption.weight(.semibold)).foregroundStyle(EcutTheme.textSecondary)
                            Spacer()
                            Button("换一句") {
                                if let next = ScheduleAndExportUtils.praisePool.randomElement() {
                                    praiseText = next
                                }
                            }
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(EcutTheme.brandPrimary)
                        }

                        TextField("输入课程评语", text: $praiseText, axis: .vertical)
                            .font(.caption)
                            .lineLimit(2...4)
                            .padding(9)
                            .background(RoundedRectangle(cornerRadius: 9).fill(EcutTheme.cardSecondary.opacity(0.6)))

                        HStack(spacing: 8) {
                            Button {
                                viewModel.webEngine.executeDomPingjiaoFill(mixMode: mixMode, onlyText: false, praiseText: praiseText)
                            } label: {
                                Label("一键填充", systemImage: "wand.and.stars")
                                    .font(.caption.weight(.bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(EcutTheme.brandPrimary))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)

                            Button {
                                viewModel.webEngine.clickPingjiaoSaveOrSubmit(isFinalSubmit: false)
                            } label: {
                                Text("保存")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(EcutTheme.cardSecondary))
                                    .foregroundStyle(EcutTheme.textPrimary)
                            }
                            .buttonStyle(.plain)

                            Button {
                                viewModel.webEngine.clickPingjiaoSaveOrSubmit(isFinalSubmit: true)
                            } label: {
                                Text("提交")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(EcutTheme.proGreen))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .ecutCard(cornerRadius: 15)

                    if !viewModel.pingjiaoStatusText.isEmpty {
                        Text(viewModel.pingjiaoStatusText)
                            .font(.caption)
                            .foregroundStyle(EcutTheme.brandPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 9).fill(EcutTheme.brandPrimary.opacity(0.1)))
                    }

                    // 2. Course List
                    VStack(alignment: .leading, spacing: 8) {
                        Text("评教课程列表 (\(totalCount))")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(EcutTheme.textSecondary)

                        ForEach(Array(viewModel.pingjiaoList.enumerated()), id: \.element.id) { idx, item in
                            let isCurrent = idx == viewModel.pingjiaoCurrentIndex
                            Button {
                                viewModel.selectPingjiaoCourse(at: idx)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.courseName)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(EcutTheme.textPrimary)
                                        Text("\(item.teacherName) · \(item.courseCategory)")
                                            .font(.caption2)
                                            .foregroundStyle(EcutTheme.textSecondary)
                                    }
                                    Spacer()
                                    Text(item.status)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(item.isPending ? EcutTheme.proOrange : EcutTheme.proGreen)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule().fill((item.isPending ? EcutTheme.proOrange : EcutTheme.proGreen).opacity(0.13))
                                        )
                                }
                                .padding(12)
                                .ecutCard(
                                    cornerRadius: 12,
                                    borderColor: isCurrent ? EcutTheme.brandPrimary : EcutTheme.borderSubtle
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(12)
        }
        .background(EcutTheme.canvasBg)
        .navigationTitle("一键教学评价")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    viewModel.openPingjiaoAndLoadList()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
    }
}
