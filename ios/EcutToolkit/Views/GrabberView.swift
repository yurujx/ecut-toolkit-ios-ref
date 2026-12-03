import SwiftUI
import SwiftData

struct GrabberView: View {
    @Environment(EcutViewModel.self) private var viewModel
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \GrabTargetEntity.priority) private var targets: [GrabTargetEntity]
    @Query private var allCourses: [CourseEntity]

    @State private var subTab = 0 // 0=自主选课, 1=捡漏监控
    @State private var newTargetCode = ""
    @State private var pendingDropCourse: SelectableCourseItem?
    @State private var showLogDrawer = false

    private var currentSemesterCourses: [CourseEntity] {
        allCourses.filter { $0.deletedAtMillis == nil && $0.year == viewModel.selectedYear && $0.term == viewModel.selectedTerm }
    }

    private var filteredSelectableCourses: [SelectableCourseItem] {
        let q = viewModel.selectableSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return viewModel.selectableCourses.filter { item in
            let matchQuery = q.isEmpty
                || item.name.localizedCaseInsensitiveContains(q)
                || item.teacher.localizedCaseInsensitiveContains(q)
                || item.kch.localizedCaseInsensitiveContains(q)
            let matchAvail = !viewModel.onlyAvailableFilter || !item.isFull || item.isSelected
            let conflict = ScheduleAndExportUtils.hasScheduleConflict(
                timeInfo: item.timeInfo,
                existingCourses: currentSemesterCourses
            )
            let matchConflict = !viewModel.hideConflictFilter || !conflict || item.isSelected
            return matchQuery && matchAvail && matchConflict
        }
    }

    var body: some View {
        @Bindable var vm = viewModel

        VStack(spacing: 0) {
            // Segmented Switcher
            HStack(spacing: 4) {
                ForEach([(0, "自主选课"), (1, "捡漏监控 (\(targets.filter { $0.status == "PENDING" }.count))")], id: \.0) { idx, title in
                    let active = subTab == idx
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { subTab = idx }
                    } label: {
                        Text(title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(active ? .white : EcutTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 9).fill(active ? EcutTheme.brandPrimary : .clear))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .ecutCard(cornerRadius: 12)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if subTab == 0 {
                courseHallView
            } else {
                monitorView
            }

            // Bottom Terminal Status Bar
            Button {
                showLogDrawer = true
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(viewModel.isMonitoringGrabber ? EcutTheme.proGreen : EcutTheme.textTertiary)
                        .frame(width: 7, height: 7)
                    Text(viewModel.grabberLogs.first?.message ?? "终端就绪 · 点击展开详细日志")
                        .font(.caption2.monospaced())
                        .foregroundStyle(EcutTheme.terminalTimestamp)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up")
                        .font(.caption2)
                        .foregroundStyle(EcutTheme.terminalTimestamp)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(EcutTheme.terminalBg)
            }
            .buttonStyle(.plain)
        }
        .background(EcutTheme.canvasBg)
        .navigationTitle("选课与抢课助手")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    viewModel.openGrabberAndRefresh()
                } label: {
                    if viewModel.isLoadingSelectable {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .alert("确认退选课程？", isPresented: Binding(
            get: { pendingDropCourse != nil },
            set: { if !$0 { pendingDropCourse = nil } }
        )) {
            Button("取消", role: .cancel) { pendingDropCourse = nil }
            Button("确认退选", role: .destructive) {
                if let c = pendingDropCourse {
                    viewModel.webEngine.triggerDirectSelectOrDrop(rowId: c.id, courseName: c.name, isDrop: true)
                    pendingDropCourse = nil
                }
            }
        } message: {
            Text("确定要退选「\(pendingDropCourse?.name ?? "")」吗？退选后名额可能立刻被他人选走。")
        }
        .sheet(isPresented: $showLogDrawer) {
            NavigationStack {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if viewModel.grabberLogs.isEmpty {
                            Text("暂无运行日志").font(.caption.monospaced()).foregroundStyle(EcutTheme.terminalTimestamp)
                        } else {
                            ForEach(viewModel.grabberLogs) { log in
                                HStack(alignment: .top, spacing: 8) {
                                    Text(log.time)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(EcutTheme.terminalTimestamp)
                                    Text(log.message)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(
                                            log.level == .success ? EcutTheme.proGreen
                                                : (log.level == .error ? EcutTheme.proRed
                                                    : (log.level == .warning ? EcutTheme.proOrange : .white))
                                        )
                                }
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(EcutTheme.terminalBg)
                .navigationTitle("选课监控终端日志")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("关闭") { showLogDrawer = false } }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("清空") { viewModel.grabberLogs.removeAll() }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var courseHallView: some View {
        @Bindable var vm = viewModel

        return VStack(spacing: 8) {
            if !viewModel.selectableTabs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(viewModel.selectableTabs) { tab in
                            Button(tab.name) {
                                viewModel.webEngine.switchSelectableCategoryTab(tab.index)
                            }
                            .font(.caption.weight(tab.isActive ? .bold : .medium))
                            .foregroundStyle(tab.isActive ? .white : EcutTheme.textSecondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(tab.isActive ? EcutTheme.brandPrimary : EcutTheme.cardSurface))
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }

            // Search & Conflict/Availability Filters
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(EcutTheme.textTertiary)
                    TextField("搜索课程名 / 教师 / 课程号", text: $vm.selectableSearchQuery)
                        .font(.caption)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9).fill(EcutTheme.cardSecondary.opacity(0.7)))

                HStack(spacing: 8) {
                    togglePill("仅看有余量", isOn: $vm.onlyAvailableFilter)
                    togglePill("隐藏时间冲突", isOn: $vm.hideConflictFilter)
                    Spacer()
                }
            }
            .padding(10)
            .ecutCard(cornerRadius: 12)
            .padding(.horizontal, 12)

            if viewModel.selectableCourses.isEmpty {
                ScrollView {
                    EmptySyncStateCard(
                        icon: "bolt.circle.fill",
                        title: "尚未加载教务选课列表",
                        subtitle: viewModel.selectableNotice.isEmpty ? "点击下方按钮进入正方选课大厅并自动解析当前可选课程。" : viewModel.selectableNotice,
                        buttonLabel: "进入选课系统并拉取列表",
                        onAction: { viewModel.openGrabberAndRefresh() }
                    )
                    .padding(.top, 16)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredSelectableCourses) { c in
                            let isConflict = !c.isSelected && ScheduleAndExportUtils.hasScheduleConflict(
                                timeInfo: c.timeInfo,
                                existingCourses: currentSemesterCourses
                            )
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(c.name)
                                                .font(.subheadline.weight(.bold))
                                                .foregroundStyle(EcutTheme.textPrimary)
                                            if isConflict {
                                                Text("时间冲突")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundStyle(EcutTheme.proOrange)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1.5)
                                                    .background(RoundedRectangle(cornerRadius: 4).fill(EcutTheme.proOrange.opacity(0.14)))
                                            }
                                        }
                                        Text("\(c.teacher) · \(c.credit)学分 · 容量 \(c.capacityText)")
                                            .font(.caption)
                                            .foregroundStyle(EcutTheme.textSecondary)
                                        Text("\(c.timeInfo) \(c.location)")
                                            .font(.caption2)
                                            .foregroundStyle(EcutTheme.textTertiary)
                                    }
                                    Spacer()

                                    VStack(alignment: .trailing, spacing: 6) {
                                        if c.isSelected {
                                            Button("退选") { pendingDropCourse = c }
                                                .font(.caption.weight(.bold))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(RoundedRectangle(cornerRadius: 8).fill(EcutTheme.proRed.opacity(0.14)))
                                                .foregroundStyle(EcutTheme.proRed)
                                                .buttonStyle(.plain)
                                        } else if c.canSelect {
                                            Button("选课") {
                                                viewModel.webEngine.triggerDirectSelectOrDrop(rowId: c.id, courseName: c.name, isDrop: false)
                                            }
                                            .font(.caption.weight(.bold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(RoundedRectangle(cornerRadius: 8).fill(EcutTheme.brandPrimary))
                                            .foregroundStyle(.white)
                                            .buttonStyle(.plain)
                                        } else {
                                            Button("加捡漏") {
                                                viewModel.addGrabTarget(code: c.name, context: modelContext)
                                            }
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(RoundedRectangle(cornerRadius: 8).fill(EcutTheme.proOrange.opacity(0.14)))
                                            .foregroundStyle(EcutTheme.proOrange)
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            .padding(12)
                            .ecutCard(cornerRadius: 12)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
        }
    }

    private var monitorView: some View {
        @Bindable var vm = viewModel

        return ScrollView {
            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("添加捡漏目标")
                        .font(.subheadline.weight(.bold))
                    HStack(spacing: 8) {
                        TextField("输入课程名或课程号关键词", text: $newTargetCode)
                            .font(.subheadline)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 9).fill(EcutTheme.cardSecondary.opacity(0.7)))

                        Button("添加") {
                            viewModel.addGrabTarget(code: newTargetCode, context: modelContext)
                            newTargetCode = ""
                        }
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 9).fill(EcutTheme.brandPrimary))
                        .foregroundStyle(.white)
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .ecutCard(cornerRadius: 13)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("巡检控制")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        if viewModel.isMonitoringGrabber {
                            Text("已巡检 \(viewModel.grabAttempts) 次 · \(viewModel.grabCountdownSec)s 后继续")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(EcutTheme.proGreen)
                        }
                    }

                    Stepper("巡检间隔：\(vm.grabIntervalSec) 秒", value: $vm.grabIntervalSec, in: 2...30)
                        .font(.caption)

                    if viewModel.isMonitoringGrabber {
                        Button {
                            viewModel.stopGrabberMonitoring()
                        } label: {
                            Label("停止巡检监控", systemImage: "stop.fill")
                                .font(.subheadline.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 10).fill(EcutTheme.proRed))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            viewModel.startGrabberMonitoring(targets: targets)
                        } label: {
                            Label("开始自动捡漏巡检", systemImage: "play.fill")
                                .font(.subheadline.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 10).fill(targets.isEmpty ? EcutTheme.textTertiary : EcutTheme.brandPrimary))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .disabled(targets.isEmpty)
                    }
                }
                .padding(12)
                .ecutCard(cornerRadius: 13)

                VStack(alignment: .leading, spacing: 8) {
                    Text("监控队列 (\(targets.count))")
                        .font(.subheadline.weight(.bold))
                    if targets.isEmpty {
                        Text("队列为空，可在上方输入课程名称或在选课大厅点击「加捡漏」。")
                            .font(.caption)
                            .foregroundStyle(EcutTheme.textSecondary)
                    } else {
                        ForEach(targets) { t in
                            HStack {
                                Text(t.code)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(t.status)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(t.status == "SELECTED" ? EcutTheme.proGreen : EcutTheme.brandPrimary)
                                Button {
                                    modelContext.delete(t)
                                    try? modelContext.save()
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(EcutTheme.proRed)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 4)
                            Divider().overlay(EcutTheme.borderSubtle)
                        }
                    }
                }
                .padding(12)
                .ecutCard(cornerRadius: 13)
            }
            .padding(12)
        }
    }

    private func togglePill(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isOn.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .font(.caption2)
                Text(title)
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(isOn.wrappedValue ? EcutTheme.brandPrimary : EcutTheme.textSecondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                Capsule().fill(isOn.wrappedValue ? EcutTheme.brandPrimary.opacity(0.14) : EcutTheme.cardSecondary.opacity(0.6))
            )
        }
        .buttonStyle(.plain)
    }
}
