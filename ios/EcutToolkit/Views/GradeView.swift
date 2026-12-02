import SwiftUI
import SwiftData
import PDFKit

struct GradeView: View {
    @Environment(EcutViewModel.self) private var viewModel
    @Query(sort: \GradeEntity.semSort, order: .reverse) private var grades: [GradeEntity]

    @State private var subTab = 0 // 0 = 成绩单, 1 = 学业进度
    @State private var searchText = ""
    @State private var selectedSemKeys: Set<String> = []
    @State private var semExpanded = false
    @State private var selectedNatures: Set<GradeNatureCategory> = Set(GradeNatureCategory.allCases)
    @State private var excludeFail = false
    @State private var sortKey: GradeSortKey = .score
    @State private var sortAsc = false
    @State private var expandedGradeId: PersistentIdentifier?
    @State private var showPdfFormatDialog = false
    @State private var showPdfPreview = false

    private var semesterOptions: [(key: String, label: String)] {
        var seen = Set<String>()
        var result: [(String, String)] = []
        for g in grades {
            if !seen.contains(g.semKey) {
                seen.insert(g.semKey)
                result.append((g.semKey, g.semLabel))
            }
        }
        return result
    }

    private var semScopedGrades: [GradeEntity] {
        if selectedSemKeys.isEmpty { return grades }
        return grades.filter { selectedSemKeys.contains($0.semKey) }
    }

    private var natureCounts: [GradeNatureCategory: Int] {
        var dict: [GradeNatureCategory: Int] = [:]
        for cat in GradeNatureCategory.allCases {
            dict[cat] = semScopedGrades.filter { $0.natureCategory == cat }.count
        }
        return dict
    }

    private var failCountInScope: Int {
        semScopedGrades.filter { selectedNatures.contains($0.natureCategory) && $0.isFail }.count
    }

    private var filteredGrades: [GradeEntity] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = semScopedGrades.filter { item in
            let matchNature = selectedNatures.contains(item.natureCategory)
            let matchFail = !excludeFail || !item.isFail
            let matchQuery = q.isEmpty
                || item.name.localizedCaseInsensitiveContains(q)
                || item.kch.localizedCaseInsensitiveContains(q)
            return matchNature && matchFail && matchQuery
        }
        return base.sorted { a, b in
            let cmp: Bool
            switch sortKey {
            case .score: cmp = a.scoreNum == b.scoreNum ? a.point < b.point : a.scoreNum < b.scoreNum
            case .point: cmp = a.point < b.point
            case .credit: cmp = a.credit < b.credit
            case .creditPoint: cmp = a.creditPoint < b.creditPoint
            case .name: cmp = a.name < b.name
            }
            return sortAsc ? cmp : !cmp
        }
    }

    private var stats: GradeStats {
        ScheduleAndExportUtils.computeGradeStats(grades: filteredGrades)
    }

    private var currentSemSummaryLabel: String {
        if selectedSemKeys.isEmpty { return "全部学期" }
        if selectedSemKeys.count == 1, let first = semesterOptions.first(where: { selectedSemKeys.contains($0.key) }) {
            return first.label
        }
        return "已选\(selectedSemKeys.count)学期"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Native iOS Segmented Control: 成绩单 | 学业进度
            Picker("视图", selection: $subTab) {
                Text("成绩单").tag(0)
                Text("学业进度").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .onChange(of: subTab) { _, idx in
                if idx == 1 && viewModel.academicProgress == nil && !viewModel.isLoadingAcademicProgress {
                    if viewModel.hasLiveJwglxtSession || (viewModel.autoLoginEnabled && viewModel.hasSavedCredentials()) {
                        viewModel.loadAcademicProgress()
                    }
                }
            }

            if subTab == 1 {
                AcademicProgressEmbeddedView()
                    .environment(viewModel)
            } else if grades.isEmpty {
                ScrollView {
                    EmptySyncStateCard(
                        icon: "chart.bar.fill",
                        title: "暂无成绩记录",
                        subtitle: "登录后将自动从正方教务拉取全部历史学期成绩，支持多学期合并统计 GPA、必/限/任/公 + 除挂筛选、官方成绩单 PDF 与表格导出。",
                        buttonLabel: "登录教务并拉取成绩",
                        onAction: { viewModel.syncGrades() }
                    )
                    .padding(.top, 24)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 9) {
                        GpaHeroCard(stats: stats)

                        if !semesterOptions.isEmpty {
                            SemesterFilterCard(
                                semesterOptions: semesterOptions,
                                selectedSemKeys: $selectedSemKeys,
                                semExpanded: $semExpanded
                            )
                        }

                        GradeSearchAndNatureCard(
                            searchText: $searchText,
                            selectedNatures: $selectedNatures,
                            natureCounts: natureCounts,
                            excludeFail: $excludeFail,
                            failCount: failCountInScope
                        )

                        // Sort Chips
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Text("排序")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(EcutTheme.textSecondary)
                                ForEach(GradeSortKey.allCases) { key in
                                    let active = sortKey == key
                                    let arrow = active ? (sortAsc ? " ↑" : " ↓") : ""
                                    Button {
                                        if sortKey == key { sortAsc.toggle() }
                                        else { sortKey = key; sortAsc = false }
                                    } label: {
                                        Text(key.rawValue + arrow)
                                            .font(.caption2.weight(active ? .bold : .medium))
                                            .foregroundStyle(active ? EcutTheme.brandPrimary : EcutTheme.textSecondary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(
                                                Capsule()
                                                    .fill(active ? EcutTheme.brandPrimary.opacity(0.14) : EcutTheme.cardSurface)
                                            )
                                            .overlay(
                                                Capsule()
                                                    .strokeBorder(active ? EcutTheme.brandPrimary.opacity(0.55) : EcutTheme.borderSubtle, lineWidth: 0.7)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        if filteredGrades.isEmpty {
                            Text(selectedNatures.isEmpty ? "请至少勾选一个课程性质（必 / 限 / 任 / 公）" : "当前筛选下暂无匹配课程")
                                .font(.subheadline)
                                .foregroundStyle(EcutTheme.textSecondary)
                                .padding(.vertical, 32)
                        } else {
                            ForEach(filteredGrades) { item in
                                MobileGradeCard(
                                    grade: item,
                                    isExpanded: expandedGradeId == item.persistentModelID,
                                    onTap: {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            expandedGradeId = (expandedGradeId == item.persistentModelID) ? nil : item.persistentModelID
                                        }
                                    }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }

                // Bottom Action Strip: 状态灯 | 官方 PDF | 同步 | 导出
                HStack(spacing: 7) {
                    CompactConnectionStatusPill()
                        .fixedSize(horizontal: true, vertical: false)

                    Button {
                        showPdfFormatDialog = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.richtext")
                                .foregroundStyle(EcutTheme.proRed)
                            Text("官方PDF")
                                .fontWeight(.bold)
                        }
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .ecutCard(cornerRadius: 10)
                    }
                    .buttonStyle(.plain)

                    Button {
                        viewModel.syncGrades()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.clockwise")
                            Text("同步")
                                .fontWeight(.bold)
                        }
                        .font(.caption)
                        .foregroundStyle(EcutTheme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .ecutCard(cornerRadius: 10)
                    }
                    .buttonStyle(.plain)

                    Button {
                        if let url = ScheduleAndExportUtils.exportGradesToCSV(
                            grades: filteredGrades,
                            label: currentSemSummaryLabel
                        ) {
                            SharePresenter.share(url: url)
                        } else {
                            viewModel.showToast("导出成绩单 CSV 失败")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "square.and.arrow.down")
                            Text("导出 (\(filteredGrades.count))")
                                .fontWeight(.bold)
                        }
                        .font(.caption)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(EcutTheme.brandPrimary))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(EcutTheme.cardSurface)
            }
        }
        .background(EcutTheme.canvasBg)
        .sheet(isPresented: $showPdfFormatDialog) {
            OfficialTranscriptFormatSheet { isA3, formatLabel in
                showPdfFormatDialog = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    if viewModel.hasLiveJwglxtSession || (viewModel.autoLoginEnabled && viewModel.hasSavedCredentials()) {
                        showPdfPreview = true
                    }
                    viewModel.requestTranscriptPdf(isA3: isA3, formatLabel: formatLabel)
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showPdfPreview) {
            TranscriptPdfSheet().environment(viewModel)
        }
        .onChange(of: viewModel.showAuthSheet) { _, isAuthOpen in
            if isAuthOpen && showPdfPreview {
                showPdfPreview = false
            } else if !isAuthOpen {
                switch viewModel.transcriptPdfState {
                case .loading, .ready:
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        if !viewModel.showAuthSheet { showPdfPreview = true }
                    }
                default:
                    break
                }
            }
        }
        .onChange(of: viewModel.transcriptPdfState) { _, newState in
            if !viewModel.showAuthSheet && !showPdfPreview {
                switch newState {
                case .ready, .loading:
                    showPdfPreview = true
                default:
                    break
                }
            }
        }
    }
}

// MARK: - Subcomponents

private struct GpaHeroCard: View {
    let stats: GradeStats

    private var gpaValue: Double { Double(stats.gpa) ?? 0 }
    private var ringColor: Color {
        if gpaValue >= 3.5 { return EcutTheme.proGreen }
        if gpaValue >= 2.5 { return EcutTheme.brandPrimary }
        if gpaValue >= 1.5 { return EcutTheme.proOrange }
        return EcutTheme.proRed
    }

    var body: some View {
        let pct = min(max(gpaValue / 5.0, 0), 1)

        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(EcutTheme.cardSecondary, lineWidth: 6)
                Circle()
                    .trim(from: 0, to: pct)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.7), value: pct)
                VStack(spacing: 0) {
                    Text(stats.gpa)
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(EcutTheme.textPrimary)
                    Text("GPA")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(EcutTheme.textSecondary)
                }
            }
            .frame(width: 68, height: 68)

            VStack(spacing: 8) {
                HStack {
                    MiniStatCell(value: String(format: "%.1f", stats.totalCredit), label: "总学分 (\(stats.count)门)")
                    MiniStatCell(value: stats.avgPoint, label: "平均绩点")
                }
                HStack {
                    MiniStatCell(value: stats.arithAvg, label: "算术均分")
                    MiniStatCell(value: stats.weightedAvg, label: "加权均分")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .ecutCard(cornerRadius: 15)
    }
}

private struct MiniStatCell: View {
    let value: String
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(EcutTheme.textPrimary)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(EcutTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SemesterFilterCard: View {
    let semesterOptions: [(key: String, label: String)]
    @Binding var selectedSemKeys: Set<String>
    @Binding var semExpanded: Bool

    var body: some View {
        let latestKey = semesterOptions.first?.key ?? ""
        let latestYear = latestKey.split(separator: "|").first.map(String.init) ?? ""
        let yearKeys = Set(semesterOptions.filter { $0.key.hasPrefix("\(latestYear)|") }.map(\.key))

        let isRecent = !latestKey.isEmpty && selectedSemKeys == [latestKey]
        let isYear = !yearKeys.isEmpty && selectedSemKeys == yearKeys
        let isAll = selectedSemKeys.isEmpty

        VStack(spacing: 8) {
            HStack(spacing: 6) {
                quickChip("本学期", active: isRecent) {
                    selectedSemKeys = latestKey.isEmpty ? [] : [latestKey]
                }
                quickChip("本学年", active: isYear) {
                    selectedSemKeys = yearKeys
                }
                quickChip("全部", active: isAll) {
                    selectedSemKeys = []
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { semExpanded.toggle() }
                } label: {
                    Image(systemName: semExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(semExpanded ? EcutTheme.brandPrimary : EcutTheme.textSecondary)
                        .frame(width: 34, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(semExpanded ? EcutTheme.brandPrimary.opacity(0.14) : EcutTheme.cardSecondary)
                        )
                }
                .buttonStyle(.plain)
            }

            if semExpanded {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 6)], spacing: 6) {
                    ForEach(semesterOptions, id: \.key) { opt in
                        let active = selectedSemKeys.contains(opt.key)
                        Button {
                            if active { selectedSemKeys.remove(opt.key) }
                            else { selectedSemKeys.insert(opt.key) }
                        } label: {
                            Text(opt.label)
                                .font(.caption2.weight(active ? .bold : .medium))
                                .foregroundStyle(active ? EcutTheme.brandPrimary : EcutTheme.textSecondary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(active ? EcutTheme.brandPrimary.opacity(0.15) : EcutTheme.cardSecondary.opacity(0.6))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(8)
        .ecutCard(cornerRadius: 12)
    }

    private func quickChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(active ? .bold : .semibold))
                .foregroundStyle(active ? EcutTheme.brandPrimary : EcutTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(active ? EcutTheme.brandPrimary.opacity(0.14) : EcutTheme.cardSecondary.opacity(0.6))
                )
        }
        .buttonStyle(.plain)
    }
}

private struct GradeSearchAndNatureCard: View {
    @Binding var searchText: String
    @Binding var selectedNatures: Set<GradeNatureCategory>
    let natureCounts: [GradeNatureCategory: Int]
    @Binding var excludeFail: Bool
    let failCount: Int

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(EcutTheme.textTertiary)
                    TextField("搜索课程名 / 课程号", text: $searchText)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(EcutTheme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(EcutTheme.cardSecondary.opacity(0.7)))

                Button {
                    excludeFail.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Text("除挂")
                            .font(.caption.weight(.heavy))
                        if failCount > 0 {
                            Text("\(failCount)")
                                .font(.caption2.weight(.bold))
                        }
                    }
                    .foregroundStyle(excludeFail ? EcutTheme.proRed : EcutTheme.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(excludeFail ? EcutTheme.proRed.opacity(0.14) : EcutTheme.cardSecondary.opacity(0.7))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(excludeFail ? EcutTheme.proRed.opacity(0.6) : EcutTheme.borderSubtle, lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
            }

            // 必 / 限 / 任 / 公 多选复选框
            HStack(spacing: 6) {
                ForEach(GradeNatureCategory.allCases) { cat in
                    let checked = selectedNatures.contains(cat)
                    let tint = natureColor(cat)
                    let cnt = natureCounts[cat] ?? 0
                    Button {
                        if checked { selectedNatures.remove(cat) }
                        else { selectedNatures.insert(cat) }
                    } label: {
                        HStack(spacing: 4) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(checked ? tint : .clear)
                                    .frame(width: 15, height: 15)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4)
                                            .strokeBorder(checked ? tint : EcutTheme.textTertiary.opacity(0.5), lineWidth: 1.2)
                                    )
                                if checked {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                            Text(cat.shortLabel)
                                .font(.caption.weight(.heavy))
                                .foregroundStyle(checked ? tint : EcutTheme.textSecondary)
                            if cnt > 0 {
                                Text("\(cnt)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(checked ? tint.opacity(0.85) : EcutTheme.textTertiary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(checked ? tint.opacity(0.12) : EcutTheme.cardSecondary.opacity(0.45))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(checked ? tint.opacity(0.5) : EcutTheme.borderSubtle, lineWidth: 0.7)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .ecutCard(cornerRadius: 12)
    }

    private func natureColor(_ cat: GradeNatureCategory) -> Color {
        switch cat {
        case .required: return EcutTheme.proRed
        case .limited: return EcutTheme.proOrange
        case .elective: return EcutTheme.proBlue
        case .publicElective: return EcutTheme.proPurple
        }
    }
}

private struct MobileGradeCard: View {
    let grade: GradeEntity
    let isExpanded: Bool
    let onTap: () -> Void

    private var badgeColor: Color {
        switch grade.natureCategory {
        case .required: return EcutTheme.proRed
        case .limited: return EcutTheme.proOrange
        case .elective: return EcutTheme.proBlue
        case .publicElective: return EcutTheme.proPurple
        }
    }

    private var scoreAccent: Color {
        if grade.isFail { return EcutTheme.proRed }
        if grade.scoreNum >= 90 { return EcutTheme.proGreen }
        if grade.scoreNum >= 80 { return EcutTheme.brandPrimary }
        return EcutTheme.proOrange
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(grade.name)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(EcutTheme.textPrimary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            Text(grade.natureCategory.rawValue)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(badgeColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 5).fill(badgeColor.opacity(0.13)))
                        }

                        Text("\(String(format: "%.1f", grade.credit)) 学分 · 绩点 \(String(format: "%.1f", grade.point)) · 学分绩点 \(String(format: "%.2f", grade.creditPoint))")
                            .font(.caption2)
                            .foregroundStyle(EcutTheme.textSecondary)
                    }

                    Spacer()

                    Text(grade.score)
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(scoreAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(scoreAccent.opacity(0.12)))
                }

                if isExpanded {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("学期：\(grade.semLabel) · 课程代码：\(grade.kch.isEmpty ? "-" : grade.kch)")
                        Text("性质：\(grade.nature) · 考核方式：\(grade.khfs.isEmpty ? "-" : grade.khfs)")
                    }
                    .font(.caption2)
                    .foregroundStyle(EcutTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(EcutTheme.cardSecondary.opacity(0.6)))
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .ecutCard(
                cornerRadius: 12,
                borderColor: isExpanded ? EcutTheme.brandPrimary.opacity(0.55) : EcutTheme.borderSubtle
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Embedded Academic Progress SubTab

private struct AcademicProgressEmbeddedView: View {
    @Environment(EcutViewModel.self) private var viewModel

    var body: some View {
        Group {
            if viewModel.isLoadingAcademicProgress {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在从正方教务抓取培养方案与学业要求…")
                        .font(.caption)
                        .foregroundStyle(EcutTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let snap = viewModel.academicProgress {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("培养方案修读总览")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(EcutTheme.textPrimary)
                                if !snap.officialGpa.isEmpty {
                                    Text("官方 GPA \(snap.officialGpa)")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(EcutTheme.brandPrimary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(EcutTheme.brandPrimary.opacity(0.12)))
                                }
                                Spacer()
                                CompactConnectionStatusPill()
                                if let updatedMs = snap.updatedAtMillis {
                                    let fmt: DateFormatter = {
                                        let f = DateFormatter()
                                        f.dateFormat = "MM/dd HH:mm"
                                        return f
                                    }()
                                    Text(fmt.string(from: Date(timeIntervalSince1970: TimeInterval(updatedMs) / 1000.0)))
                                        .font(.system(size: 10))
                                        .foregroundStyle(EcutTheme.textTertiary)
                                }
                                Button {
                                    viewModel.loadAcademicProgress()
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(EcutTheme.brandPrimary)
                                }
                            }
                            if !snap.summaryText.isEmpty {
                                Text(snap.summaryText)
                                    .font(.caption2)
                                    .foregroundStyle(EcutTheme.textSecondary)
                            }
                            HStack {
                                Text("总要求学分：\(String(format: "%.1f", snap.totalRequiredCredits))")
                                Spacer()
                                Text("已修得：\(String(format: "%.1f", snap.totalEarnedCredits))")
                                    .fontWeight(.bold)
                                    .foregroundStyle(EcutTheme.brandPrimary)
                            }
                            .font(.caption)
                            Text("已修 \(snap.plannedPassed) 门 · 在读 \(snap.plannedInProgress) 门 · 未修 \(snap.plannedUntaken) 门 · 未过 \(snap.plannedFailed) 门")
                                .font(.caption2)
                                .foregroundStyle(EcutTheme.textSecondary)
                        }
                        .padding(14)
                        .ecutCard(cornerRadius: 14)

                        ForEach(snap.nodes) { node in
                            DisclosureGroup {
                                VStack(spacing: 6) {
                                    ForEach(node.courses) { c in
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(c.courseName)
                                                    .font(.caption.weight(.medium))
                                                    .foregroundStyle(EcutTheme.textPrimary)
                                                Text("\(c.courseCode) · \(String(format: "%.1f", c.credit)) 学分")
                                                    .font(.caption2)
                                                    .foregroundStyle(EcutTheme.textTertiary)
                                            }
                                            Spacer()
                                            VStack(alignment: .trailing, spacing: 1) {
                                                Text(c.status.label)
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(
                                                        c.status == .passed ? EcutTheme.proGreen
                                                            : (c.status == .failed ? EcutTheme.proRed : EcutTheme.textSecondary)
                                                    )
                                                if !c.score.isEmpty {
                                                    Text("\(c.score)\(c.gradePoint.isEmpty ? "" : " · \(c.gradePoint)绩")")
                                                        .font(.system(size: 10))
                                                        .foregroundStyle(EcutTheme.textTertiary)
                                                }
                                            }
                                        }
                                        .padding(.vertical, 3)
                                    }
                                }
                                .padding(.top, 6)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(node.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(EcutTheme.textPrimary)
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                        Text("\(String(format: "%.1f", node.earnedCredits)) / \(String(format: "%.1f", node.requiredCredits))")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(node.passed ? EcutTheme.proGreen : EcutTheme.brandPrimary)
                                    }
                                    ProgressView(value: node.progressFraction)
                                        .tint(node.passed ? EcutTheme.proGreen : EcutTheme.brandPrimary)
                                }
                            }
                            .padding(12)
                            .ecutCard(cornerRadius: 12)
                            .padding(.leading, CGFloat(min(3, max(0, node.depth - 1)) * 10))
                        }
                    }
                    .padding(12)
                }
            } else {
                ScrollView {
                    EmptySyncStateCard(
                        icon: "graduationcap.fill",
                        title: "尚未同步学业进度",
                        subtitle: viewModel.academicProgressError ?? "点击下方按钮从正方教务抓取培养方案要求及各课程修读状态（已修/在读/未修/未过）。",
                        buttonLabel: "拉取学业进度 (N105515)",
                        onAction: { viewModel.loadAcademicProgress() }
                    )
                    .padding(.top, 24)
                }
            }
        }
    }
}

// MARK: - Official Transcript PDF Preview Sheet

private struct TranscriptPdfSheet: View {
    @Environment(EcutViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.transcriptPdfState {
                case .idle:
                    ContentUnavailableView("准备下载成绩单", systemImage: "doc.text")
                case .loading(let fmt):
                    ProgressView("正在生成「\(fmt)」PDF…")
                case .error(let msg):
                    ScrollView {
                        VStack(spacing: 14) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 38))
                                .foregroundStyle(EcutTheme.proOrange)
                                .padding(.top, 12)

                            Text("生成失败")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(EcutTheme.textPrimary)

                            Text(msg)
                                .font(.footnote)
                                .foregroundStyle(EcutTheme.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)

                            HStack(spacing: 10) {
                                Button("打开教务打印原页") {
                                    dismiss()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                        viewModel.showAuthSheet = true
                                        viewModel.webEngine.openOfficialTranscriptWebPage()
                                    }
                                }
                                .buttonStyle(.borderedProminent)

                                Button("复制 Debug 日志") {
                                    let logText = (["错误: \(msg)"] + viewModel.transcriptDebugLogs).joined(separator: "\n")
                                    UIPasteboard.general.string = logText
                                    viewModel.showToast("已复制 \(viewModel.transcriptDebugLogs.count) 条 PDF 诊断日志")
                                }
                                .buttonStyle(.bordered)
                            }

                            if !viewModel.transcriptDebugLogs.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("PDF 全链路诊断日志 (\(viewModel.transcriptDebugLogs.count))")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(EcutTheme.textPrimary)
                                    Text(viewModel.transcriptDebugLogs.joined(separator: "\n"))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(EcutTheme.textSecondary)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(12)
                                .ecutCard(cornerRadius: 12, background: EcutTheme.cardSecondary.opacity(0.6))
                            }
                        }
                        .padding(16)
                    }
                case .ready(let url, let fileName, _):
                    PDFKitView(url: url)
                        .toolbar {
                            ToolbarItem(placement: .principal) {
                                Text(fileName)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            ToolbarItemGroup(placement: .topBarTrailing) {
                                Button {
                                    SharePresenter.printPdfData(url: url, jobName: fileName)
                                } label: {
                                    Image(systemName: "printer")
                                }
                                Button {
                                    SharePresenter.share(url: url)
                                } label: {
                                    Image(systemName: "square.and.arrow.up")
                                }
                            }
                        }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}

private struct OfficialTranscriptFormatSheet: View {
    let onConfirm: (_ isA3: Bool, _ formatLabel: String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var isA3 = false
    @State private var selectedFormat = "中文成绩单"

    private let formats = [
        "中文成绩单",
        "毕业成绩单（中文）",
        "中文成绩单(归档)",
        "毕业成绩单（中文归档）",
        "英文成绩表(新)",
        "英文成绩表(归档新)",
        "英文成绩单",
        "英文成绩单(归档)"
    ]

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("自动调用正方教务「学生成绩总表打印 (N558020)」生成官方 PDF，支持预览、AirPrint 打印与分享。")
                    .font(.caption)
                    .foregroundStyle(EcutTheme.textSecondary)

                VStack(alignment: .leading, spacing: 6) {
                    Text("纸张规格").font(.caption.weight(.bold)).foregroundStyle(EcutTheme.textPrimary)
                    Picker("纸张规格", selection: $isA3) {
                        Text("A4 标准").tag(false)
                        Text("A3 宽幅").tag(true)
                    }
                    .pickerStyle(.segmented)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("成绩单格式").font(.caption.weight(.bold)).foregroundStyle(EcutTheme.textPrimary)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(formats, id: \.self) { fmt in
                            let active = selectedFormat == fmt
                            Button {
                                selectedFormat = fmt
                            } label: {
                                Text(fmt)
                                    .font(.caption2.weight(active ? .bold : .medium))
                                    .foregroundStyle(active ? EcutTheme.brandPrimary : EcutTheme.textSecondary)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(active ? EcutTheme.brandPrimary.opacity(0.14) : EcutTheme.cardSecondary.opacity(0.65))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .strokeBorder(active ? EcutTheme.brandPrimary : .clear, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer()

                Button {
                    onConfirm(isA3, selectedFormat)
                } label: {
                    Text("生成并预览官方 PDF")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 11).fill(EcutTheme.brandPrimary))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .navigationTitle("获取官方成绩单 PDF")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
    }
}

private struct PDFKitView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = PDFDocument(url: url)
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document?.documentURL != url {
            uiView.document = PDFDocument(url: url)
        }
    }
}
