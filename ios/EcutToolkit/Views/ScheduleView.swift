import EventKit
import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct ScheduleView: View {
    @Environment(EcutViewModel.self) private var viewModel
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CourseEntity.day) private var courses: [CourseEntity]
    @Query(sort: \CourseReminderEntity.triggerAtMillis) private var rawReminders: [CourseReminderEntity]

    @State private var selectedCourse: CourseEntity?
    @State private var editingCourse: CourseEntity?
    @State private var showAddOrEditCourse = false
    @State private var showSettingsSheet = false
    @State private var showRemindersSheet = false
    @State private var editingReminderItem: CourseReminderEntity?
    @State private var showAddReminderSheet = false
    @State private var colorOverrideVersion = 0
    @State private var pendingSemesterSwitchDir: Int?
    @State private var showImportPicker = false
    @State private var showAppleCalendarSheet = false
    @State private var memoBox = TermScheduleMemoBox()

    private var reminders: [CourseReminderEntity] {
        rawReminders.filter { $0.deletedAtMillis == nil }
    }

    private var termCourses: [CourseEntity] {
        courses.filter { $0.deletedAtMillis == nil && $0.year == viewModel.selectedYear && $0.term == viewModel.selectedTerm }
    }

    private var pendingReminders: [CourseReminderEntity] {
        reminders.filter { !$0.isDone }
    }

    private var pendingReminderCourseNames: Set<String> {
        Set(pendingReminders.map(\.courseName).filter { !$0.isEmpty })
    }

    private var weekStatus: WeekStatus {
        ScheduleAndExportUtils.getWeekStatus(
            firstMondayStr: viewModel.firstMondayDateStr,
            totalWeeks: viewModel.totalWeeks
        )
    }

    private var isCurrentAcademicSemester: Bool {
        let cur = ScheduleAndExportUtils.getCurrentAcademicSemester()
        return viewModel.selectedYear == cur.year && viewModel.selectedTerm == cur.term
    }

    var body: some View {
        @Bindable var vm = viewModel
        let currentTermCourses = termCourses
        let allReminders = reminders
        let prepared = memoBox.resolve(
            termCourses: currentTermCourses,
            reminders: allReminders,
            year: viewModel.selectedYear,
            term: viewModel.selectedTerm,
            firstMondayStr: viewModel.firstMondayDateStr,
            totalWeeks: viewModel.totalWeeks,
            colorVersion: colorOverrideVersion
        )

        VStack(spacing: 0) {
            scheduleControlStrip(prepared: prepared)

            if currentTermCourses.isEmpty && allReminders.filter({ !$0.isDone }).isEmpty {
                ScrollView {
                    EmptySyncStateCard(
                        icon: "calendar",
                        title: "\(viewModel.selectedYear)-\(viewModel.selectedYear + 1) \(viewModel.selectedTerm == 1 ? "上" : "下")学期暂无课表",
                        subtitle: "登录正方教务自动同步真实课表，也可点击右上角课表设置手动添加课程或导入本地 JSON / ICS 课程。",
                        buttonLabel: "登录教务并同步课表",
                        secondaryLabel: "手动添加课程",
                        onAction: { viewModel.syncSchedule() },
                        onSecondaryAction: {
                            editingCourse = nil
                            showAddOrEditCourse = true
                        }
                    )
                    .padding(.top, 24)
                }
                .background(EcutTheme.canvasBg)
            } else if viewModel.scheduleViewMode == "week" {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    WeekPagerView(
                        selectedWeek: $vm.selectedWeek,
                        totalWeeks: viewModel.totalWeeks,
                        prepared: prepared,
                        showWeekend: viewModel.showWeekend,
                        fontScale: viewModel.scheduleFontScale,
                        now: context.date,
                        onCourseIdTap: { courseId in
                            if let match = currentTermCourses.first(where: { $0.persistentModelID == courseId }) {
                                selectedCourse = match
                            }
                        },
                        onToggleReminderId: { toggleReminderDone(id: $0) },
                        onEditReminderId: { remId in
                            if let match = allReminders.first(where: { $0.persistentModelID == remId }) {
                                editingReminderItem = match
                            }
                        },
                        onAddReminder: { showAddReminderSheet = true },
                        onOpenReminders: { showRemindersSheet = true },
                        onRequestSwitchSemester: { dir in
                            if pendingSemesterSwitchDir == nil {
                                pendingSemesterSwitchDir = dir
                            }
                        }
                    )
                }
                .background(EcutTheme.canvasBg)
            } else {
                DayScheduleView(
                    weekNum: $vm.selectedWeek,
                    totalWeeks: viewModel.totalWeeks,
                    prepared: prepared,
                    selectedDayIdx: $vm.selectedDayIdx,
                    onCourseIdTap: { courseId in
                        if let match = currentTermCourses.first(where: { $0.persistentModelID == courseId }) {
                            selectedCourse = match
                        }
                    },
                    onToggleReminderId: { toggleReminderDone(id: $0) },
                    onEditReminderId: { remId in
                        if let match = allReminders.first(where: { $0.persistentModelID == remId }) {
                            editingReminderItem = match
                        }
                    },
                    onAddReminder: { showAddReminderSheet = true },
                    onOpenReminders: { showRemindersSheet = true },
                    onRequestSwitchSemester: { dir in
                        if pendingSemesterSwitchDir == nil {
                            pendingSemesterSwitchDir = dir
                        }
                    }
                )
                .background(EcutTheme.canvasBg)
            }
        }
        .sheet(item: $selectedCourse) { course in
            let targetKey = courseCanonicalKey(course)
            let siblings = currentTermCourses.filter { courseCanonicalKey($0) == targetKey }
            CourseDetailSheet(
                course: course,
                siblingCourses: siblings,
                currentWeek: viewModel.selectedWeek,
                reminders: reminders.filter {
                    let rCourse = ScheduleAndExportUtils.normalizeCourseNameForMatch($0.courseName)
                    let cCourse = ScheduleAndExportUtils.normalizeCourseNameForMatch(course.cleanName)
                    return !rCourse.isEmpty && rCourse == cCourse
                },
                onColorChanged: {
                    colorOverrideVersion &+= 1
                    viewModel.markSyncDirty(.prefs)
                },
                onEdit: {
                    selectedCourse = nil
                    editingCourse = course
                    showAddOrEditCourse = true
                },
                onDeleteSingleWeek: {
                    let targetWeek = viewModel.selectedWeek
                    let remaining = course.weeks.filter { $0 != targetWeek }
                    let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                    let devId = DeviceIdentityStore.deviceId
                    if remaining.isEmpty {
                        let name = course.cleanName
                        if course.isManual {
                            course.deletedAtMillis = nowMs
                            course.updatedAtMillis = nowMs
                            course.updatedByDeviceId = devId
                        } else {
                            modelContext.delete(course)
                        }
                        try? modelContext.save()
                        viewModel.showToast("已删除「\(name)」")
                    } else {
                        course.weeksCsv = remaining.map(String.init).joined(separator: ",")
                        if remaining.count > 1 && remaining.allSatisfy({ $0 % 2 == 1 }) {
                            course.weekType = "odd"
                        } else if remaining.count > 1 && remaining.allSatisfy({ $0 % 2 == 0 }) {
                            course.weekType = "even"
                        } else {
                            course.weekType = "all"
                        }
                        course.originalWeeks = ScheduleAndExportUtils.formatWeeksSummary(remaining)
                        course.updatedAtMillis = nowMs
                        course.updatedByDeviceId = devId
                        try? modelContext.save()
                        viewModel.showToast("已仅删除第 \(targetWeek) 周的「\(course.cleanName)」")
                    }
                    viewModel.reschedulePreClassNotificationsIfNeeded()
                    viewModel.markSyncDirty(course.isManual ? .manualCourses : .eduSnapshot)
                    selectedCourse = nil
                },
                onDeleteAll: {
                    let name = course.cleanName
                    let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                    if course.isManual {
                        course.deletedAtMillis = nowMs
                        course.updatedAtMillis = nowMs
                        course.updatedByDeviceId = DeviceIdentityStore.deviceId
                    } else {
                        modelContext.delete(course)
                    }
                    try? modelContext.save()
                    viewModel.reschedulePreClassNotificationsIfNeeded()
                    viewModel.markSyncDirty(course.isManual ? .manualCourses : .eduSnapshot)
                    viewModel.showToast("已删除「\(name)」本时段全部周次")
                    selectedCourse = nil
                },
                onDeleteAllMatchingCourses: {
                    let name = course.cleanName
                    let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                    let devId = DeviceIdentityStore.deviceId
                    let hasManual = siblings.contains(where: \.isManual)
                    let hasOfficial = siblings.contains(where: { !$0.isManual })
                    for s in siblings {
                        if s.isManual {
                            s.deletedAtMillis = nowMs
                            s.updatedAtMillis = nowMs
                            s.updatedByDeviceId = devId
                        } else {
                            modelContext.delete(s)
                        }
                    }
                    try? modelContext.save()
                    viewModel.reschedulePreClassNotificationsIfNeeded()
                    if hasManual { viewModel.markSyncDirty(.manualCourses) }
                    if hasOfficial { viewModel.markSyncDirty(.eduSnapshot) }
                    viewModel.showToast("已删除同名同师「\(name)」全部 \(siblings.count) 处排课")
                    selectedCourse = nil
                },
                onEditReminder: { rem in
                    selectedCourse = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        editingReminderItem = rem
                    }
                }
            )
        }
        .sheet(isPresented: $showAddReminderSheet) {
            let status = weekStatus
            let defaultAddDate: Date = {
                if isCurrentAcademicSemester && viewModel.selectedWeek == status.week {
                    return Date().addingTimeInterval(3600)
                }
                let dayNum = viewModel.scheduleViewMode == "day" ? (viewModel.selectedDayIdx + 1) : 1
                let nowComps = Calendar(identifier: .gregorian).dateComponents([.hour, .minute], from: Date())
                return ScheduleAndExportUtils.occurrenceDate(
                    firstMondayStr: viewModel.firstMondayDateStr,
                    week: viewModel.selectedWeek,
                    day: dayNum,
                    startSection: nil,
                    fallbackHour: nowComps.hour ?? 9,
                    fallbackMinute: 0
                )
            }()
            ReminderEditorSheet(editingReminder: nil, defaultDate: defaultAddDate)
                .environment(viewModel)
        }
        .sheet(item: $editingReminderItem) { item in
            ReminderEditorSheet(editingReminder: item)
                .environment(viewModel)
        }
        .alert(
            semesterSwitchAlertTitle,
            isPresented: Binding(
                get: { pendingSemesterSwitchDir != nil },
                set: { if !$0 { pendingSemesterSwitchDir = nil } }
            )
        ) {
            Button("切换学期") {
                if let dir = pendingSemesterSwitchDir {
                    pendingSemesterSwitchDir = nil
                    viewModel.switchToAdjacentSemester(direction: dir)
                }
            }
            Button("取消", role: .cancel) {
                pendingSemesterSwitchDir = nil
            }
        } message: {
            Text(semesterSwitchAlertMessage)
        }
        .sheet(isPresented: $showAddOrEditCourse) {
            ManualCourseSheet(
                year: viewModel.selectedYear,
                term: viewModel.selectedTerm,
                totalWeeks: viewModel.totalWeeks,
                editingCourse: editingCourse
            ) {
                viewModel.reschedulePreClassNotificationsIfNeeded()
                viewModel.markSyncDirty(.manualCourses)
            }
        }
        .sheet(isPresented: $showRemindersSheet) {
            RemindersSheet()
                .environment(viewModel)
        }
        .sheet(isPresented: $showSettingsSheet) {
            ScheduleSettingsSheet(
                termCourses: termCourses,
                pendingReminderCount: pendingReminders.count,
                onOpenAppleCalendarImport: {
                    showSettingsSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showAppleCalendarSheet = true
                    }
                },
                onOpenManualCourse: {
                    showSettingsSheet = false
                    editingCourse = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showAddOrEditCourse = true
                    }
                },
                onOpenReminders: {
                    showSettingsSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showRemindersSheet = true
                    }
                },
                onImportJSON: {
                    showSettingsSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showImportPicker = true
                    }
                },
                onShareFile: { url in
                    SharePresenter.share(url: url)
                }
            )
            .environment(viewModel)
        }
        .sheet(isPresented: $showAppleCalendarSheet) {
            AppleCalendarImportSheet(termCourses: termCourses)
                .environment(viewModel)
        }
        .fileImporter(
            isPresented: $showImportPicker,
            allowedContentTypes: [
                .json,
                .plainText,
                UTType(filenameExtension: "ics") ?? .data
            ],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let first = urls.first {
                viewModel.handleIncomingFileURL(first)
            }
        }
    }

    // MARK: - Single-Row Control Strip (Aligned with Android ScheduleScreen.kt)

    private func courseCanonicalKey(_ c: CourseEntity) -> String {
        let t = ScheduleAndExportUtils.sanitizeLocationAndTeacher(rawLocation: c.position, rawTeacher: c.teacher).teacher
        return EcutTheme.canonicalCourseKey(name: c.cleanName, teacher: t)
    }

    private func adjacentSemesterTuple(_ dir: Int) -> (year: Int, term: Int) {
        if dir < 0 {
            return viewModel.selectedTerm == 2 ? (viewModel.selectedYear, 1) : (viewModel.selectedYear - 1, 2)
        }
        return viewModel.selectedTerm == 1 ? (viewModel.selectedYear, 2) : (viewModel.selectedYear + 1, 1)
    }

    private var semesterSwitchAlertTitle: String {
        guard let dir = pendingSemesterSwitchDir else { return "" }
        let adj = adjacentSemesterTuple(dir)
        return dir < 0
            ? "切换到上一学期（\(adj.year)-\(adj.year + 1) 第 \(adj.term) 学期）？"
            : "切换到下一学期（\(adj.year)-\(adj.year + 1) 第 \(adj.term) 学期）？"
    }

    private var semesterSwitchAlertMessage: String {
        guard let dir = pendingSemesterSwitchDir else { return "" }
        return dir < 0
            ? "当前已位于第 1 周起点，确认切换回上一学期的最后一周？"
            : "当前已位于本学期最后一周，确认前往下一学期的第 1 周？"
    }

    private func toggleReminderDone(id: PersistentIdentifier) {
        guard let rem = reminders.first(where: { $0.persistentModelID == id }) else { return }
        rem.isDone.toggle()
        rem.updatedAtMillis = Int64(Date().timeIntervalSince1970 * 1000)
        rem.updatedByDeviceId = DeviceIdentityStore.deviceId
        if rem.isDone {
            NotificationScheduler.cancelReminder(rem)
        } else {
            NotificationScheduler.scheduleReminder(rem)
        }
        try? modelContext.save()
        viewModel.markSyncDirty(.reminders)
    }

    private func scheduleControlStrip(prepared: PreparedTermSchedule) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 5) {
                Menu {
                    Text("\(viewModel.selectedYear)-\(viewModel.selectedYear + 1) \(viewModel.selectedTerm == 1 ? "上" : "下")学期")
                    ForEach(1...max(1, viewModel.totalWeeks), id: \.self) { w in
                        let cnt = prepared.weekData(for: w).totalMenuCourseCount
                        let isCur = isCurrentAcademicSemester && weekStatus.inRange && w == weekStatus.week
                        Button {
                            var tx = Transaction()
                            tx.disablesAnimations = true
                            withTransaction(tx) {
                                viewModel.selectedWeek = w
                            }
                        } label: {
                            HStack {
                                Text("第 \(w) 周 (\(cnt) 门课\(isCur ? " · 本周" : ""))")
                                if w == viewModel.selectedWeek {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("第 \(viewModel.selectedWeek) 周")
                            .font(.subheadline.weight(.heavy))
                            .foregroundStyle(EcutTheme.brandPrimary)
                            .lineLimit(1)
                        if isCurrentAcademicSemester && weekStatus.inRange && viewModel.selectedWeek == weekStatus.week {
                            Circle()
                                .fill(EcutTheme.proGreen)
                                .frame(width: 6, height: 6)
                        }
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(EcutTheme.brandPrimary)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(EcutTheme.brandPrimary.opacity(0.12)))
                }

                if !isCurrentAcademicSemester || viewModel.selectedWeek != weekStatus.week {
                    Button {
                        var tx = Transaction()
                        tx.disablesAnimations = true
                        withTransaction(tx) {
                            viewModel.jumpToCurrentWeekAndToday()
                        }
                    } label: {
                        HStack(spacing: 2.5) {
                            Image(systemName: "location.fill")
                                .font(.system(size: 9.5))
                            Text("本周")
                                .font(.caption2.weight(.bold))
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(EcutTheme.brandPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(EcutTheme.cardSecondary))
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 2)

            HStack(spacing: 5) {
                CompactConnectionStatusPill(showChannelLabel: true)
                    .fixedSize(horizontal: true, vertical: false)

                HStack(spacing: 2) {
                    ForEach([("week", "周表"), ("day", "日程")], id: \.0) { mode, title in
                        let active = viewModel.scheduleViewMode == mode
                        Button {
                            viewModel.setScheduleViewMode(mode)
                        } label: {
                            Text(title)
                                .font(.caption.weight(active ? .bold : .medium))
                                .foregroundStyle(active ? EcutTheme.brandPrimary : EcutTheme.textSecondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(active ? EcutTheme.cardSurface : .clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(EcutTheme.cardSecondary))

                Button {
                    showSettingsSheet = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(EcutTheme.textPrimary)
                            .padding(5)
                        if !pendingReminders.isEmpty {
                            Text("\(pendingReminders.count)")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(EcutTheme.proOrange))
                                .offset(x: 3, y: -2)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(EcutTheme.cardSurface)
    }
}

// MARK: - Precomputed Schedule Data Cache (Zero Recomputation on Swipe)

private struct PreparedCourseCard: Identifiable, Equatable {
    let id: PersistentIdentifier
    let cleanName: String
    let displayRoom: String
    let displayTeacher: String
    let day: Int
    let minSec: Int
    let maxSec: Int
    let timeRangeText: String
    let originalWeeks: String
    let style: EcutTheme.CourseCardStyle
    let pendingReminderCount: Int

    var hasReminder: Bool { pendingReminderCount > 0 }
}

private struct PreparedPracticeItem: Identifiable, Equatable {
    let id: PersistentIdentifier
    let cleanName: String
    let displayTeacher: String
}

private struct PreparedWeekDate: Equatable {
    let label: String
    let isToday: Bool
}

private struct PreparedReminderItem: Identifiable, Equatable {
    let id: PersistentIdentifier
    let title: String
    let courseName: String
    let note: String
    let triggerAtMillis: Int64
    let timeHHMM: String
    let weekDayTimeLabel: String
    let isDone: Bool
    let weekNum: Int?
    let dayIdx: Int?
}

private struct PreparedWeekData: Equatable {
    let weekNum: Int
    let timedCourses: [PreparedCourseCard]
    let dayCourses: [[PreparedCourseCard]]
    let dayHasClass: [Bool]
    let dayReminders: [[PreparedReminderItem]]
    let dayHasPendingReminder: [Bool]
    let weekReminders: [PreparedReminderItem]
    let practiceCourses: [PreparedPracticeItem]
    let hasWeekendClass: Bool
    let highestSection: Int
    let dates: [PreparedWeekDate]
    let monthLabel: String
    let hasToday: Bool
    let totalMenuCourseCount: Int

    static func empty(weekNum: Int) -> PreparedWeekData {
        PreparedWeekData(
            weekNum: weekNum,
            timedCourses: [],
            dayCourses: Array(repeating: [], count: 7),
            dayHasClass: Array(repeating: false, count: 7),
            dayReminders: Array(repeating: [], count: 7),
            dayHasPendingReminder: Array(repeating: false, count: 7),
            weekReminders: [],
            practiceCourses: [],
            hasWeekendClass: false,
            highestSection: 8,
            dates: (0..<7).map { _ in PreparedWeekDate(label: "", isToday: false) },
            monthLabel: "",
            hasToday: false,
            totalMenuCourseCount: 0
        )
    }
}

private struct PreparedTermSchedule {
    let weeks: [Int: PreparedWeekData]
    let firstMondayStr: String

    static let empty = PreparedTermSchedule(weeks: [:], firstMondayStr: "")

    func weekData(for week: Int) -> PreparedWeekData {
        if let existing = weeks[week] { return existing }
        let dates = ScheduleAndExportUtils.weekDayDates(firstMondayStr: firstMondayStr, week: week).map {
            PreparedWeekDate(label: $0.label, isToday: $0.isToday)
        }
        let monthLabel: String = {
            let first = dates.first?.label ?? ""
            let m = first.split(separator: "/").first.map(String.init) ?? ""
            return m.isEmpty ? "" : "\(m)月"
        }()
        return PreparedWeekData(
            weekNum: week,
            timedCourses: [],
            dayCourses: Array(repeating: [], count: 7),
            dayHasClass: Array(repeating: false, count: 7),
            dayReminders: Array(repeating: [], count: 7),
            dayHasPendingReminder: Array(repeating: false, count: 7),
            weekReminders: [],
            practiceCourses: [],
            hasWeekendClass: false,
            highestSection: 8,
            dates: dates,
            monthLabel: monthLabel,
            hasToday: dates.contains(where: \.isToday),
            totalMenuCourseCount: 0
        )
    }
}

private final class TermScheduleMemoBox {
    private struct Signature: Equatable {
        let year: Int
        let term: Int
        let firstMondayStr: String
        let totalWeeks: Int
        let todayStamp: Int
        let colorVersion: Int
        let courseCount: Int
        let courseDigest: Int
        let reminderCount: Int
        let reminderDigest: Int
    }

    private var lastSignature: Signature?
    private var cached: PreparedTermSchedule = .empty

    func resolve(
        termCourses: [CourseEntity],
        reminders: [CourseReminderEntity],
        year: Int,
        term: Int,
        firstMondayStr: String,
        totalWeeks: Int,
        colorVersion: Int,
        now: Date = Date()
    ) -> PreparedTermSchedule {
        let cal = Calendar(identifier: .gregorian)
        let todayComps = cal.dateComponents([.year, .month, .day], from: now)
        let todayStamp = (todayComps.year ?? 0) * 10000 + (todayComps.month ?? 0) * 100 + (todayComps.day ?? 0)

        var cHasher = Hasher()
        for c in termCourses {
            cHasher.combine(c.persistentModelID)
            cHasher.combine(c.name)
            cHasher.combine(c.teacher)
            cHasher.combine(c.position)
            cHasher.combine(c.day)
            cHasher.combine(c.sectionsCsv)
            cHasher.combine(c.weeksCsv)
            cHasher.combine(c.originalWeeks)
        }
        var rHasher = Hasher()
        for r in reminders {
            rHasher.combine(r.persistentModelID)
            rHasher.combine(r.title)
            rHasher.combine(r.courseName)
            rHasher.combine(r.note)
            rHasher.combine(r.triggerAtMillis)
            rHasher.combine(r.isDone)
        }

        let sig = Signature(
            year: year,
            term: term,
            firstMondayStr: firstMondayStr,
            totalWeeks: max(1, totalWeeks),
            todayStamp: todayStamp,
            colorVersion: colorVersion,
            courseCount: termCourses.count,
            courseDigest: cHasher.finalize(),
            reminderCount: reminders.count,
            reminderDigest: rHasher.finalize()
        )
        if sig == lastSignature {
            return cached
        }

        let built = Self.build(
            termCourses: termCourses,
            reminders: reminders,
            firstMondayStr: firstMondayStr,
            totalWeeks: max(1, totalWeeks),
            now: now
        )
        lastSignature = sig
        cached = built
        return built
    }

    private static func build(
        termCourses: [CourseEntity],
        reminders: [CourseReminderEntity],
        firstMondayStr: String,
        totalWeeks: Int,
        now: Date
    ) -> PreparedTermSchedule {
        let styleMap = EcutTheme.assignNonAdjacentCourseStyles(courses: termCourses)
        let sectionStartLookup = Dictionary(uniqueKeysWithValues: ScheduleAndExportUtils.sections.map { ($0.section, $0.startTime) })
        let sectionEndLookup = Dictionary(uniqueKeysWithValues: ScheduleAndExportUtils.sections.map { ($0.section, $0.endTime) })

        let cal = Calendar(identifier: .gregorian)
        let termStartDay = cal.startOfDay(for: ScheduleAndExportUtils.parseLocalDate(firstMondayStr))
        let dayLabels = ["一", "二", "三", "四", "五", "六", "日"]

        struct BellSlotKey: Hashable {
            let courseId: PersistentIdentifier
            let week: Int
        }

        func hhmmMinutes(_ hhmm: String) -> Int {
            let parts = hhmm.split(separator: ":").compactMap { Int($0) }
            return parts.count == 2 ? parts[0] * 60 + parts[1] : 0
        }

        var timedCoursesByNormName: [String: [CourseEntity]] = [:]
        for course in termCourses where !course.isPracticeCourse && course.day != nil && !course.sections.isEmpty {
            let norm = ScheduleAndExportUtils.normalizeCourseNameForMatch(course.cleanName)
            if !norm.isEmpty {
                timedCoursesByNormName[norm, default: []].append(course)
            }
        }

        var slotBellCounts: [BellSlotKey: Int] = [:]
        var remindersByWeek: [Int: [PreparedReminderItem]] = [:]

        for rem in reminders {
            let trimmedCourse = rem.courseName.trimmingCharacters(in: .whitespacesAndNewlines)
            let dt = Date(timeIntervalSince1970: TimeInterval(rem.triggerAtMillis) / 1000.0)
            let dtDay = cal.startOfDay(for: dt)
            let diffDays = cal.dateComponents([.day], from: termStartDay, to: dtDay).day ?? -999
            let week = diffDays >= 0 ? (diffDays / 7 + 1) : Int(floor(Double(diffDays) / 7.0)) + 1
            let dIdx = ScheduleAndExportUtils.todayDayIndex(now: dt)
            let comps = cal.dateComponents([.hour, .minute], from: dt)
            let remMins = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
            let hhmm = String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
            let wdLabel = "周\(dayLabels[dIdx]) \(hhmm)"

            // Attach orange bell ONLY to the matching week + specific class slot (same day & closest section, or next upcoming slot in that week).
            if !rem.isDone && !trimmedCourse.isEmpty && (1...totalWeeks).contains(week) {
                let normC = ScheduleAndExportUtils.normalizeCourseNameForMatch(trimmedCourse)
                let remDay = dIdx + 1
                let weekSlots = (timedCoursesByNormName[normC] ?? []).filter { $0.weeks.contains(week) }
                if !weekSlots.isEmpty {
                    let sameDaySlots = weekSlots.filter { $0.day == remDay }
                    let chosen: CourseEntity? = {
                        if !sameDaySlots.isEmpty {
                            return sameDaySlots.min { a, b in
                                let aStart = hhmmMinutes(sectionStartLookup[a.sections.first ?? 1] ?? "08:00")
                                let bStart = hhmmMinutes(sectionStartLookup[b.sections.first ?? 1] ?? "08:00")
                                let aEnd = hhmmMinutes(sectionEndLookup[a.sections.last ?? 1] ?? "08:45")
                                let bEnd = hhmmMinutes(sectionEndLookup[b.sections.last ?? 1] ?? "08:45")
                                let aIn = (aStart - 30...aEnd).contains(remMins)
                                let bIn = (bStart - 30...bEnd).contains(remMins)
                                if aIn != bIn { return aIn }
                                return abs(remMins - aStart) < abs(remMins - bStart)
                            }
                        }
                        let upcoming = weekSlots.filter { ($0.day ?? 8) >= remDay }
                        let pool = upcoming.isEmpty ? weekSlots : upcoming
                        return pool.min { a, b in
                            let ad = a.day ?? 8
                            let bd = b.day ?? 8
                            if ad != bd { return ad < bd }
                            return (a.sections.first ?? 99) < (b.sections.first ?? 99)
                        }
                    }()
                    if let targetSlot = chosen {
                        slotBellCounts[BellSlotKey(courseId: targetSlot.persistentModelID, week: week), default: 0] += 1
                    }
                }
            }

            let pItem = PreparedReminderItem(
                id: rem.persistentModelID,
                title: rem.title,
                courseName: trimmedCourse,
                note: rem.note.trimmingCharacters(in: .whitespacesAndNewlines),
                triggerAtMillis: rem.triggerAtMillis,
                timeHHMM: hhmm,
                weekDayTimeLabel: wdLabel,
                isDone: rem.isDone,
                weekNum: (1...totalWeeks).contains(week) ? week : nil,
                dayIdx: (0...6).contains(dIdx) ? dIdx : nil
            )
            if (1...totalWeeks).contains(week) {
                remindersByWeek[week, default: []].append(pItem)
            }
        }

        var timedByWeek: [Int: [PreparedCourseCard]] = [:]
        var practiceByWeek: [Int: [(item: PreparedPracticeItem, normName: String)]] = [:]
        var menuCountByWeek: [Int: Int] = [:]

        for course in termCourses {
            let clean = course.cleanName
            let weeks = course.weeks
            guard !weeks.isEmpty else { continue }
            for w in weeks {
                menuCountByWeek[w, default: 0] += 1
            }

            let sanitized = ScheduleAndExportUtils.sanitizeLocationAndTeacher(
                rawLocation: course.position,
                rawTeacher: course.teacher
            )
            let colorKey = EcutTheme.canonicalCourseKey(name: clean, teacher: sanitized.teacher)

            if course.isPracticeCourse {
                let pItem = PreparedPracticeItem(
                    id: course.persistentModelID,
                    cleanName: clean,
                    displayTeacher: sanitized.teacher
                )
                let norm = ScheduleAndExportUtils.normalizeCourseNameForMatch(clean)
                for w in weeks where (1...totalWeeks).contains(w) {
                    practiceByWeek[w, default: []].append((pItem, norm))
                }
            } else if let day = course.day, let minS = course.sections.first, let maxS = course.sections.last, (1...7).contains(day) {
                let startT = sectionStartLookup[minS] ?? ""
                let endT = sectionEndLookup[maxS] ?? ""
                let style = styleMap[colorKey] ?? EcutTheme.pickCourseStyle(clean, teacher: sanitized.teacher)
                for w in weeks where (1...totalWeeks).contains(w) {
                    let remCount = slotBellCounts[BellSlotKey(courseId: course.persistentModelID, week: w)] ?? 0
                    let card = PreparedCourseCard(
                        id: course.persistentModelID,
                        cleanName: clean,
                        displayRoom: sanitized.location,
                        displayTeacher: sanitized.teacher,
                        day: day,
                        minSec: minS,
                        maxSec: maxS,
                        timeRangeText: "第\(minS)-\(maxS)节 (\(startT)-\(endT))",
                        originalWeeks: course.originalWeeks,
                        style: style,
                        pendingReminderCount: remCount
                    )
                    timedByWeek[w, default: []].append(card)
                }
            }
        }

        var weeksDict: [Int: PreparedWeekData] = [:]
        weeksDict.reserveCapacity(totalWeeks)

        for w in 1...totalWeeks {
            let timed = timedByWeek[w] ?? []
            var dayBuckets: [[PreparedCourseCard]] = Array(repeating: [], count: 7)
            var highest = 8
            var hasWeekend = false
            var scheduledNormNames = Set<String>()

            for card in timed {
                let dIdx = card.day - 1
                dayBuckets[dIdx].append(card)
                if card.day >= 6 { hasWeekend = true }
                if card.maxSec > highest { highest = card.maxSec }
                scheduledNormNames.insert(ScheduleAndExportUtils.normalizeCourseNameForMatch(card.cleanName))
            }
            for d in 0..<7 where dayBuckets[d].count > 1 {
                dayBuckets[d].sort { $0.minSec < $1.minSec }
            }

            let weekRems = (remindersByWeek[w] ?? []).sorted {
                if $0.isDone != $1.isDone { return !$0.isDone }
                return $0.triggerAtMillis < $1.triggerAtMillis
            }
            var dayRemBuckets: [[PreparedReminderItem]] = Array(repeating: [], count: 7)
            for r in weekRems {
                if let dIdx = r.dayIdx, (0...6).contains(dIdx) {
                    dayRemBuckets[dIdx].append(r)
                }
            }

            var seenPractice = Set<String>()
            var filteredPractice: [PreparedPracticeItem] = []
            for entry in (practiceByWeek[w] ?? []) {
                guard !scheduledNormNames.contains(entry.normName) else { continue }
                if seenPractice.insert(entry.item.cleanName).inserted {
                    filteredPractice.append(entry.item)
                }
            }

            let hasLateReminder = weekRems.contains { r in
                let d = Date(timeIntervalSince1970: TimeInterval(r.triggerAtMillis) / 1000.0)
                let mins = cal.component(.hour, from: d) * 60 + cal.component(.minute, from: d)
                return mins > 20 * 60 + 40
            }
            if hasLateReminder && highest < 12 {
                highest = 12
            }
            let hasWeekendReminder = weekRems.contains { ($0.dayIdx ?? 0) >= 5 }
            if hasWeekendReminder { hasWeekend = true }

            let rawDates = ScheduleAndExportUtils.weekDayDates(firstMondayStr: firstMondayStr, week: w, now: now)
            let dates = rawDates.map { PreparedWeekDate(label: $0.label, isToday: $0.isToday) }
            let monthLabel: String = {
                let first = dates.first?.label ?? ""
                let m = first.split(separator: "/").first.map(String.init) ?? ""
                return m.isEmpty ? "" : "\(m)月"
            }()

            weeksDict[w] = PreparedWeekData(
                weekNum: w,
                timedCourses: timed,
                dayCourses: dayBuckets,
                dayHasClass: dayBuckets.map { !$0.isEmpty },
                dayReminders: dayRemBuckets,
                dayHasPendingReminder: dayRemBuckets.map { list in list.contains(where: { !$0.isDone }) },
                weekReminders: weekRems,
                practiceCourses: filteredPractice,
                hasWeekendClass: hasWeekend,
                highestSection: highest,
                dates: dates,
                monthLabel: monthLabel,
                hasToday: dates.contains(where: \.isToday),
                totalMenuCourseCount: menuCountByWeek[w, default: 0]
            )
        }

        return PreparedTermSchedule(weeks: weeksDict, firstMondayStr: firstMondayStr)
    }
}

// MARK: - Week Pager (Lazy Paging ScrollView on iOS 17+)

private struct WeekPagerOverscrollObserver: UIViewRepresentable {
    let selectedWeek: Int
    let totalWeeks: Int
    let onHintChanged: (Int?) -> Void
    let onTriggerSwitch: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onHintChanged: onHintChanged, onTriggerSwitch: onTriggerSwitch)
    }

    func makeUIView(context: Context) -> UIView {
        let probe = UIView(frame: .zero)
        probe.isUserInteractionEnabled = false
        probe.backgroundColor = .clear
        context.coordinator.selectedWeek = selectedWeek
        context.coordinator.totalWeeks = totalWeeks
        DispatchQueue.main.async {
            context.coordinator.attachIfNeeded(from: probe)
        }
        return probe
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.selectedWeek = selectedWeek
        context.coordinator.totalWeeks = totalWeeks
        context.coordinator.onHintChanged = onHintChanged
        context.coordinator.onTriggerSwitch = onTriggerSwitch
        DispatchQueue.main.async {
            context.coordinator.attachIfNeeded(from: uiView)
        }
    }

    final class Coordinator: NSObject {
        var onHintChanged: (Int?) -> Void
        var onTriggerSwitch: (Int) -> Void
        var selectedWeek: Int = 1
        var totalWeeks: Int = 18

        private weak var observedScrollView: UIScrollView?
        private var contentOffsetObservation: NSKeyValueObservation?
        private var maxPullDir: Int = 0
        private var maxPullAmount: CGFloat = 0
        private var wasDragging = false
        private var lastTriggerAt: Date = .distantPast

        init(onHintChanged: @escaping (Int?) -> Void, onTriggerSwitch: @escaping (Int) -> Void) {
            self.onHintChanged = onHintChanged
            self.onTriggerSwitch = onTriggerSwitch
        }

        deinit {
            contentOffsetObservation?.invalidate()
        }

        func attachIfNeeded(from view: UIView) {
            var cursor = view.superview
            while let current = cursor {
                if let scrollView = current as? UIScrollView {
                    if scrollView !== observedScrollView {
                        contentOffsetObservation?.invalidate()
                        observedScrollView = scrollView
                        scrollView.bounces = true
                        scrollView.alwaysBounceHorizontal = true
                        contentOffsetObservation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] sv, _ in
                            self?.handleScroll(sv)
                        }
                    }
                    return
                }
                cursor = current.superview
            }
        }

        private func handleScroll(_ sv: UIScrollView) {
            guard sv.bounds.width > 10, sv.contentSize.width >= sv.bounds.width * 1.2 else { return }
            let minX = -sv.adjustedContentInset.left
            let maxX = max(minX, sv.contentSize.width - sv.bounds.width + sv.adjustedContentInset.right)
            let leftPull = minX - sv.contentOffset.x
            let rightPull = sv.contentOffset.x - maxX
            let isDraggingNow = sv.isDragging || sv.isTracking

            if isDraggingNow {
                wasDragging = true
                if selectedWeek <= 1 && leftPull > 12 {
                    maxPullDir = -1
                    maxPullAmount = max(maxPullAmount, leftPull)
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.onHintChanged(-1)
                        if leftPull >= 52 {
                            self.fireTrigger(-1)
                        }
                    }
                } else if selectedWeek >= totalWeeks && rightPull > 12 {
                    maxPullDir = 1
                    maxPullAmount = max(maxPullAmount, rightPull)
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.onHintChanged(1)
                        if rightPull >= 52 {
                            self.fireTrigger(1)
                        }
                    }
                } else if maxPullDir != 0 && leftPull <= 4 && rightPull <= 4 {
                    maxPullDir = 0
                    maxPullAmount = 0
                    DispatchQueue.main.async { [weak self] in
                        self?.onHintChanged(nil)
                    }
                }
            } else if wasDragging {
                wasDragging = false
                let dir = maxPullDir
                let pulled = maxPullAmount
                maxPullDir = 0
                maxPullAmount = 0
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.onHintChanged(nil)
                    if dir != 0 && pulled >= 28 {
                        self.fireTrigger(dir)
                    }
                }
            }
        }

        private func fireTrigger(_ dir: Int) {
            let now = Date()
            guard now.timeIntervalSince(lastTriggerAt) > 0.7 else { return }
            lastTriggerAt = now
            maxPullDir = 0
            maxPullAmount = 0
            onHintChanged(nil)
            onTriggerSwitch(dir)
        }
    }
}

private struct WeekPagerView: View {
    @Binding var selectedWeek: Int
    let totalWeeks: Int
    let prepared: PreparedTermSchedule
    let showWeekend: Bool
    let fontScale: Double
    let now: Date
    let onCourseIdTap: (PersistentIdentifier) -> Void
    let onToggleReminderId: (PersistentIdentifier) -> Void
    let onEditReminderId: (PersistentIdentifier) -> Void
    let onAddReminder: () -> Void
    let onOpenReminders: () -> Void
    let onRequestSwitchSemester: (Int) -> Void

    @State private var scrollWeek: Int?
    @State private var overscrollHintDir: Int?

    init(
        selectedWeek: Binding<Int>,
        totalWeeks: Int,
        prepared: PreparedTermSchedule,
        showWeekend: Bool,
        fontScale: Double,
        now: Date,
        onCourseIdTap: @escaping (PersistentIdentifier) -> Void,
        onToggleReminderId: @escaping (PersistentIdentifier) -> Void,
        onEditReminderId: @escaping (PersistentIdentifier) -> Void,
        onAddReminder: @escaping () -> Void,
        onOpenReminders: @escaping () -> Void,
        onRequestSwitchSemester: @escaping (Int) -> Void
    ) {
        self._selectedWeek = selectedWeek
        self.totalWeeks = totalWeeks
        self.prepared = prepared
        self.showWeekend = showWeekend
        self.fontScale = fontScale
        self.now = now
        self.onCourseIdTap = onCourseIdTap
        self.onToggleReminderId = onToggleReminderId
        self.onEditReminderId = onEditReminderId
        self.onAddReminder = onAddReminder
        self.onOpenReminders = onOpenReminders
        self.onRequestSwitchSemester = onRequestSwitchSemester
        self._scrollWeek = State(initialValue: selectedWeek.wrappedValue)
    }

    var body: some View {
        let weekCount = max(1, totalWeeks)
        let isLateEvening = ScheduleAndExportUtils.isLateEveningWindow(now: now)

        GeometryReader { geo in
            let pageWidth = geo.size.width
            let pageHeight = geo.size.height
            if pageWidth > 1, pageHeight > 1 {
                ZStack {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 0) {
                            ForEach(1...weekCount, id: \.self) { weekNum in
                                let wData = prepared.weekData(for: weekNum)
                                let maxSec = (wData.highestSection > 10 || (wData.hasToday && isLateEvening)) ? 12 : 10
                                let nowPos = wData.hasToday
                                    ? ScheduleAndExportUtils.computeCurrentTimeGridUnits(maxSection: maxSec, now: now)
                                    : nil

                                WeekPageContent(
                                    weekData: wData,
                                    pageWidth: pageWidth,
                                    showWeekend: showWeekend,
                                    fontScale: fontScale,
                                    maxSection: maxSec,
                                    nowPos: nowPos,
                                    onCourseIdTap: onCourseIdTap,
                                    onToggleReminderId: onToggleReminderId,
                                    onEditReminderId: onEditReminderId,
                                    onAddReminder: onAddReminder,
                                    onOpenReminders: onOpenReminders
                                )
                                .equatable()
                                .frame(width: pageWidth, height: pageHeight)
                                .id(weekNum)
                            }
                        }
                        .scrollTargetLayout()
                        .background(
                            WeekPagerOverscrollObserver(
                                selectedWeek: selectedWeek,
                                totalWeeks: weekCount,
                                onHintChanged: { dir in
                                    if overscrollHintDir != dir {
                                        overscrollHintDir = dir
                                    }
                                },
                                onTriggerSwitch: { dir in
                                    onRequestSwitchSemester(dir)
                                }
                            )
                            .frame(width: 1, height: 1)
                            .allowsHitTesting(false)
                        )
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $scrollWeek)
                    .onAppear {
                        if scrollWeek != selectedWeek {
                            var tx = Transaction()
                            tx.disablesAnimations = true
                            withTransaction(tx) {
                                scrollWeek = selectedWeek
                            }
                        }
                    }

                    if let dir = overscrollHintDir {
                        HStack {
                            if dir > 0 { Spacer() }
                            Text(dir < 0 ? "← 松手切换上一学期" : "松手切换下一学期 →")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(EcutTheme.brandPrimary.opacity(0.92)))
                                .padding(.horizontal, 12)
                            if dir < 0 { Spacer() }
                        }
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }
                }
            }
        }
        .onChange(of: selectedWeek) { _, newWeek in
            if scrollWeek != newWeek {
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    scrollWeek = newWeek
                }
            }
        }
        .onChange(of: scrollWeek) { _, newScroll in
            if let w = newScroll, w != selectedWeek {
                selectedWeek = w
            }
        }
    }
}

// MARK: - Week Grid Page

private struct WeekPageContent: View, Equatable {
    let weekData: PreparedWeekData
    let pageWidth: CGFloat
    let showWeekend: Bool
    let fontScale: Double
    let maxSection: Int
    let nowPos: Double?
    let onCourseIdTap: (PersistentIdentifier) -> Void
    let onToggleReminderId: (PersistentIdentifier) -> Void
    let onEditReminderId: (PersistentIdentifier) -> Void
    let onAddReminder: () -> Void
    let onOpenReminders: () -> Void

    @State private var expandAllReminders = false
    @State private var fadingHoldIds: Set<PersistentIdentifier> = []
    @State private var fadingOpacityIds: Set<PersistentIdentifier> = []

    private func completeReminderWithFade(_ id: PersistentIdentifier, currentlyDone: Bool) {
        if currentlyDone {
            fadingHoldIds.remove(id)
            fadingOpacityIds.remove(id)
            onToggleReminderId(id)
            return
        }
        fadingHoldIds.insert(id)
        fadingOpacityIds.remove(id)
        onToggleReminderId(id)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.65))
            guard fadingHoldIds.contains(id) else { return }
            withAnimation(.easeOut(duration: 0.35)) {
                _ = fadingOpacityIds.insert(id)
            }
            try? await Task.sleep(for: .seconds(0.36))
            withAnimation(.easeInOut(duration: 0.22)) {
                fadingHoldIds.remove(id)
                fadingOpacityIds.remove(id)
            }
        }
    }

    static func == (lhs: WeekPageContent, rhs: WeekPageContent) -> Bool {
        lhs.weekData == rhs.weekData
            && lhs.pageWidth == rhs.pageWidth
            && lhs.showWeekend == rhs.showWeekend
            && lhs.fontScale == rhs.fontScale
            && lhs.maxSection == rhs.maxSection
            && lhs.nowPos == rhs.nowPos
    }

    private let dayLabels = ["一", "二", "三", "四", "五", "六", "日"]

    var body: some View {
        let dayCount = (showWeekend || weekData.hasWeekendClass) ? 7 : 5
        let clampedScale = min(max(fontScale, 0.85), 1.35)
        let rowHeight: CGFloat = 56 * clampedScale
        let railWidth: CGFloat = 38
        let colWidth = max(1, (pageWidth - railWidth) / CGFloat(dayCount))
        let gridHeight = CGFloat(maxSection) * rowHeight

        VStack(spacing: 0) {
            // Sticky Day Header Row
            HStack(spacing: 2) {
                Text(weekData.monthLabel)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(EcutTheme.textSecondary)
                    .frame(width: railWidth)

                ForEach(0..<dayCount, id: \.self) { idx in
                    let info = weekData.dates[idx]
                    let hasTodo = weekData.dayHasPendingReminder[idx]
                    VStack(spacing: 1) {
                        HStack(spacing: 2) {
                            Text(dayLabels[idx])
                                .font(.caption.weight(.bold))
                                .foregroundStyle(info.isToday ? .white : EcutTheme.textPrimary)
                            if hasTodo {
                                Circle()
                                    .fill(info.isToday ? Color.white : EcutTheme.proOrange)
                                    .frame(width: 5, height: 5)
                            }
                        }
                        Text(info.label)
                            .font(.system(size: 10, weight: info.isToday ? .bold : .regular))
                            .foregroundStyle(info.isToday ? .white.opacity(0.92) : EcutTheme.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(info.isToday ? EcutTheme.brandPrimary : .clear)
                    )
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 5)
            .background(EcutTheme.cardSurface)

            Divider().overlay(EcutTheme.borderSubtle)

            // Compact Pinned Apple-Reminders Bar above Grid (1s smooth check-and-fade-out when completed)
            let activePendingCount = weekData.weekReminders.filter { !$0.isDone }.count
            let pendingItems = weekData.weekReminders.filter { !$0.isDone || fadingHoldIds.contains($0.id) }
            if !pendingItems.isEmpty {
                let displayItems = expandAllReminders ? pendingItems : Array(pendingItems.prefix(2))
                let nowDate = Date()

                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        HStack(spacing: 5) {
                            Image(systemName: "checklist")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(EcutTheme.proOrange)
                            Text("提醒事项")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(EcutTheme.textPrimary)
                            Text("\(activePendingCount)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(activePendingCount == 0 ? EcutTheme.proGreen : EcutTheme.proOrange))
                        }

                        Spacer()

                        if pendingItems.count > 2 {
                            Button {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    expandAllReminders.toggle()
                                }
                            } label: {
                                Text(expandAllReminders ? "收起" : "展开(\(pendingItems.count))")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(EcutTheme.brandPrimary)
                            }
                            .buttonStyle(.plain)
                        }

                        Button(action: onAddReminder) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(EcutTheme.brandPrimary)
                        }
                        .buttonStyle(.plain)

                        Button("全部", action: onOpenReminders)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(EcutTheme.textSecondary)
                            .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)

                    ForEach(Array(displayItems.enumerated()), id: \.element.id) { idx, item in
                        let isOverdue = !item.isDone && Date(timeIntervalSince1970: TimeInterval(item.triggerAtMillis) / 1000.0) < nowDate
                        let isFading = fadingOpacityIds.contains(item.id)
                        if idx > 0 {
                            Divider().padding(.leading, 32).overlay(EcutTheme.borderSubtle)
                        }
                        HStack(spacing: 8) {
                            Button {
                                completeReminderWithFade(item.id, currentlyDone: item.isDone)
                            } label: {
                                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 15.5))
                                    .foregroundStyle(item.isDone ? EcutTheme.proOrange : EcutTheme.textTertiary)
                            }
                            .buttonStyle(.plain)

                            Button {
                                onEditReminderId(item.id)
                            } label: {
                                HStack(spacing: 6) {
                                    Text(item.title)
                                        .font(.caption.weight(.medium))
                                        .strikethrough(item.isDone)
                                        .foregroundStyle(item.isDone ? EcutTheme.textTertiary : EcutTheme.textPrimary)
                                        .lineLimit(1)

                                    if !item.courseName.isEmpty {
                                        Text("#\(item.courseName)")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(EcutTheme.brandPrimary)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(EcutTheme.brandPrimary.opacity(0.10)))
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 4)

                                    Text(item.weekDayTimeLabel)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(isOverdue ? EcutTheme.proRed : (item.isDone ? EcutTheme.textTertiary : EcutTheme.proOrange))

                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(EcutTheme.textTertiary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .opacity(isFading ? 0 : (item.isDone ? 0.68 : 1.0))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .ecutCard(cornerRadius: 11, background: EcutTheme.cardSurface, borderColor: EcutTheme.borderSubtle)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Vertically Scrollable Timetable Grid (aligned with Android uniform section layout)
            ScrollView(.vertical, showsIndicators: false) {
                ZStack(alignment: .topLeading) {
                    // Left Time Rail: startTime / bold section / endTime
                    VStack(spacing: 0) {
                        ForEach(ScheduleAndExportUtils.sections.prefix(maxSection)) { sec in
                            VStack(spacing: 0) {
                                Text(sec.startTime)
                                    .font(.system(size: 8.5 * min(clampedScale, 1.12)))
                                    .foregroundStyle(EcutTheme.textSecondary.opacity(0.88))
                                Spacer(minLength: 1)
                                Text("\(sec.section)")
                                    .font(.system(size: 12 * clampedScale, weight: .heavy))
                                    .foregroundStyle(EcutTheme.textPrimary)
                                Spacer(minLength: 1)
                                Text(sec.endTime)
                                    .font(.system(size: 8.5 * min(clampedScale, 1.12)))
                                    .foregroundStyle(EcutTheme.textTertiary.opacity(0.75))
                            }
                            .padding(.vertical, 3)
                            .frame(width: railWidth, height: rowHeight)
                        }
                    }

                    // Single Canvas pass: dashed inner lines + solid 4|5 & 8|9 period-break lines across rail & columns
                    Canvas { context, size in
                        let gridW = size.width - railWidth
                        let cellW = gridW / CGFloat(dayCount)
                        var dashedPath = Path()
                        var breakPath = Path()

                        for s in 1..<maxSection {
                            let y = CGFloat(s) * rowHeight
                            var line = Path()
                            line.move(to: CGPoint(x: 4, y: y))
                            line.addLine(to: CGPoint(x: size.width, y: y))
                            if s == 4 || s == 8 {
                                breakPath.addPath(line)
                            } else {
                                dashedPath.addPath(line)
                            }
                        }

                        for d in 0..<dayCount {
                            let x = railWidth + CGFloat(d) * cellW
                            dashedPath.move(to: CGPoint(x: x, y: 0))
                            dashedPath.addLine(to: CGPoint(x: x, y: size.height))
                        }

                        context.stroke(
                            dashedPath,
                            with: .color(EcutTheme.borderSubtle.opacity(0.7)),
                            style: StrokeStyle(lineWidth: 0.5, dash: [4, 4])
                        )
                        context.stroke(
                            breakPath,
                            with: .color(EcutTheme.textTertiary.opacity(0.55)),
                            style: StrokeStyle(lineWidth: 1.0)
                        )
                    }
                    .frame(width: pageWidth, height: gridHeight)
                    .allowsHitTesting(false)

                    // Precomputed Course Blocks
                    ForEach(weekData.timedCourses) { card in
                        if card.day <= dayCount {
                            let span = max(1, card.maxSec - card.minSec + 1)
                            let x = railWidth + CGFloat(card.day - 1) * colWidth + 1.5
                            let y = CGFloat(card.minSec - 1) * rowHeight + 1.5
                            let w = max(12, colWidth - 3)
                            let h = max(24, CGFloat(span) * rowHeight - 3)
                            let showTeacher = (span >= 2 || dayCount == 5)
                                && !card.displayTeacher.isEmpty
                                && card.displayTeacher != "未知教师"
                            let titleFontSize = (dayCount == 5 ? 11.0 : 10.2) * clampedScale
                            let roomFontSize = (dayCount == 5 ? 9.2 : 8.8) * min(clampedScale, 1.15)
                            let teacherFontSize = (dayCount == 5 ? 8.5 : 8.0) * min(clampedScale, 1.12)

                            Button {
                                onCourseIdTap(card.id)
                            } label: {
                                ZStack(alignment: .topTrailing) {
                                    VStack(alignment: .leading, spacing: 1.5) {
                                        Text(card.cleanName)
                                            .font(.system(size: titleFontSize, weight: .bold))
                                            .foregroundStyle(card.style.foreground)
                                            .multilineTextAlignment(.leading)
                                            .lineLimit(span >= 3 ? 6 : (span == 2 ? 5 : 2))
                                            .minimumScaleFactor(0.78)
                                            .allowsTightening(true)

                                        Spacer(minLength: 1)

                                        if !card.displayRoom.isEmpty {
                                            Text("@\(card.displayRoom)")
                                                .font(.system(size: roomFontSize, weight: .semibold))
                                                .foregroundStyle(card.style.accent)
                                                .lineLimit(2)
                                                .minimumScaleFactor(0.62)
                                                .allowsTightening(true)
                                                .layoutPriority(2)
                                        }
                                        if showTeacher {
                                            Text(card.displayTeacher)
                                                .font(.system(size: teacherFontSize, weight: .medium))
                                                .foregroundStyle(card.style.foreground.opacity(0.82))
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.72)
                                                .allowsTightening(true)
                                                .layoutPriority(1)
                                        }
                                    }
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 4)
                                    .frame(width: w, height: h, alignment: .topLeading)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(card.style.background)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(card.style.accent.opacity(0.35), lineWidth: 0.75)
                                    )

                                    if card.hasReminder {
                                        HStack(spacing: 2) {
                                            Image(systemName: "bell.fill")
                                                .font(.system(size: 7, weight: .bold))
                                            if card.pendingReminderCount > 1 {
                                                Text("\(card.pendingReminderCount)")
                                                    .font(.system(size: 8, weight: .bold))
                                            }
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(EcutTheme.proOrange))
                                        .padding(3)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .offset(x: x, y: y)
                        }
                    }

                    // Current time indicator line on today's column
                    if let units = nowPos, let todayIdx = weekData.dates.firstIndex(where: \.isToday), todayIdx < dayCount {
                        let lineY = min(max(1.5, CGFloat(units) * rowHeight), gridHeight - 1.5)
                        let lineX = railWidth + CGFloat(todayIdx) * colWidth
                        let dotSize: CGFloat = 8

                        Rectangle()
                            .fill(EcutTheme.proRed.opacity(0.28))
                            .frame(width: colWidth * CGFloat(dayCount), height: 0.75)
                            .offset(x: railWidth, y: lineY - 0.375)
                            .allowsHitTesting(false)
                            .zIndex(9)

                        HStack(spacing: 0) {
                            Circle()
                                .fill(EcutTheme.proRed)
                                .frame(width: dotSize, height: dotSize)
                                .overlay(Circle().stroke(EcutTheme.cardSurface, lineWidth: 1))
                            Rectangle()
                                .fill(EcutTheme.proRed)
                                .frame(width: max(8, colWidth - dotSize / 2 - 1), height: 2)
                        }
                        .offset(x: lineX - dotSize / 2, y: lineY - dotSize / 2)
                        .allowsHitTesting(false)
                        .zIndex(10)
                    }
                }
                .frame(width: pageWidth, height: gridHeight, alignment: .topLeading)
            }

            if !weekData.practiceCourses.isEmpty {
                Button {
                    if let first = weekData.practiceCourses.first { onCourseIdTap(first.id) }
                } label: {
                    HStack(spacing: 6) {
                        Text("实践课")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(EcutTheme.brandPrimary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(EcutTheme.brandPrimary.opacity(0.14)))
                        Text(weekData.practiceCourses.map { "\($0.cleanName)(\($0.displayTeacher))" }.joined(separator: " · "))
                            .font(.caption2)
                            .foregroundStyle(EcutTheme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .ecutCard(cornerRadius: 10, background: EcutTheme.brandPrimary.opacity(0.08), borderColor: EcutTheme.brandPrimary.opacity(0.25))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Day Schedule Mode (Aligned with Android ScheduleScreen Day Pager + Seamless Cross-Week Swipe)

private struct DayScheduleView: View {
    @Binding var weekNum: Int
    let totalWeeks: Int
    let prepared: PreparedTermSchedule
    @Binding var selectedDayIdx: Int
    let onCourseIdTap: (PersistentIdentifier) -> Void
    let onToggleReminderId: (PersistentIdentifier) -> Void
    let onEditReminderId: (PersistentIdentifier) -> Void
    let onAddReminder: () -> Void
    let onOpenReminders: () -> Void
    let onRequestSwitchSemester: (Int) -> Void

    @State private var pagerTag: Int = 0
    @State private var fadingHoldIds: Set<PersistentIdentifier> = []
    @State private var fadingOpacityIds: Set<PersistentIdentifier> = []
    private let dayNames = ["一", "二", "三", "四", "五", "六", "日"]

    private func completeDayReminderWithFade(_ id: PersistentIdentifier, currentlyDone: Bool) {
        if currentlyDone {
            fadingHoldIds.remove(id)
            fadingOpacityIds.remove(id)
            onToggleReminderId(id)
            return
        }
        fadingHoldIds.insert(id)
        fadingOpacityIds.remove(id)
        onToggleReminderId(id)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.65))
            guard fadingHoldIds.contains(id) else { return }
            withAnimation(.easeOut(duration: 0.35)) {
                _ = fadingOpacityIds.insert(id)
            }
            try? await Task.sleep(for: .seconds(0.36))
            withAnimation(.easeInOut(duration: 0.22)) {
                fadingHoldIds.remove(id)
                fadingOpacityIds.remove(id)
            }
        }
    }

    var body: some View {
        let currentWeekData = prepared.weekData(for: weekNum)
        let minTag = -1
        let maxTag = 7

        VStack(spacing: 0) {
            HStack(spacing: 5) {
                ForEach(0..<7, id: \.self) { idx in
                    let hasCourse = currentWeekData.dayHasClass[idx]
                    let hasTodo = currentWeekData.dayHasPendingReminder[idx]
                    let info = currentWeekData.dates[idx]
                    let isSelected = idx == selectedDayIdx

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedDayIdx = idx
                            pagerTag = idx
                        }
                    } label: {
                        VStack(spacing: 2) {
                            Text(dayNames[idx])
                                .font(.caption.weight(.bold))
                                .foregroundStyle(isSelected ? .white : EcutTheme.textPrimary)
                            Text(info.label)
                                .font(.system(size: 10))
                                .foregroundStyle(isSelected ? .white.opacity(0.9) : EcutTheme.textSecondary)
                            HStack(spacing: 3) {
                                if hasCourse {
                                    Circle()
                                        .fill(isSelected ? .white : EcutTheme.brandPrimary)
                                        .frame(width: 5, height: 5)
                                }
                                if hasTodo {
                                    Circle()
                                        .fill(isSelected ? Color.yellow : EcutTheme.proOrange)
                                        .frame(width: 5, height: 5)
                                }
                                if !hasCourse && !hasTodo {
                                    Circle()
                                        .fill(.clear)
                                        .frame(width: 5, height: 5)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? EcutTheme.brandPrimary : EcutTheme.cardSecondary.opacity(0.6))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(info.isToday && !isSelected ? EcutTheme.brandPrimary : .clear, lineWidth: 1.2)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(EcutTheme.cardSurface)

            Divider().overlay(EcutTheme.borderSubtle)

            TabView(selection: $pagerTag) {
                ForEach(minTag...maxTag, id: \.self) { tag in
                    let isPrevTermEdge = (tag == -1 && weekNum <= 1)
                    let isNextTermEdge = (tag == 7 && weekNum >= max(1, totalWeeks))
                    let pageWeek = tag == -1 ? max(1, weekNum - 1) : (tag == 7 ? min(max(1, totalWeeks), weekNum + 1) : weekNum)
                    let pageDay = (isPrevTermEdge ? 0 : (isNextTermEdge ? 6 : (tag == -1 ? 6 : (tag == 7 ? 0 : tag))))
                    let pageData = prepared.weekData(for: pageWeek)
                    let dayList = pageData.dayCourses[pageDay]
                    let dayTodos = pageData.dayReminders[pageDay].filter { !$0.isDone || fadingHoldIds.contains($0.id) }
                    let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

                    Group {
                        if isPrevTermEdge || isNextTermEdge {
                            VStack(spacing: 10) {
                                Image(systemName: isPrevTermEdge ? "arrow.left.circle.fill" : "arrow.right.circle.fill")
                                    .font(.title)
                                    .foregroundStyle(EcutTheme.brandPrimary)
                                Text(isPrevTermEdge ? "已到达第 1 周起点，松手切换上一学期" : "已到达本学期最后一周，松手切换下一学期")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(EcutTheme.textSecondary)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else if dayList.isEmpty && dayTodos.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "sun.max")
                                    .font(.title2)
                                    .foregroundStyle(EcutTheme.textTertiary)
                                Text("第 \(pageWeek) 周 · 周\(dayNames[pageDay])（\(pageData.dates[pageDay].label)）无排课与待办")
                                    .font(.subheadline)
                                    .foregroundStyle(EcutTheme.textSecondary)
                                Button(action: onAddReminder) {
                                    Label("新建提醒事项", systemImage: "plus.circle.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(EcutTheme.brandPrimary)
                                }
                                .buttonStyle(.plain)
                                boundarySwipeHint(pageWeek: pageWeek, pageDay: pageDay)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 10) {
                                    if !dayTodos.isEmpty {
                                        VStack(alignment: .leading, spacing: 0) {
                                            HStack {
                                                Label("提醒事项", systemImage: "checklist")
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(EcutTheme.proOrange)
                                                Spacer()
                                                Button(action: onAddReminder) {
                                                    Image(systemName: "plus.circle.fill")
                                                        .font(.subheadline)
                                                        .foregroundStyle(EcutTheme.brandPrimary)
                                                }
                                                .buttonStyle(.plain)
                                                Button("管理", action: onOpenReminders)
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(EcutTheme.textSecondary)
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 9)

                                            ForEach(Array(dayTodos.enumerated()), id: \.element.id) { idx, todo in
                                                let isOverdue = !todo.isDone && todo.triggerAtMillis < nowMs
                                                let isFading = fadingOpacityIds.contains(todo.id)
                                                if idx > 0 {
                                                    Divider().padding(.leading, 40).overlay(EcutTheme.borderSubtle)
                                                }
                                                HStack(alignment: .top, spacing: 10) {
                                                    Button {
                                                        completeDayReminderWithFade(todo.id, currentlyDone: todo.isDone)
                                                    } label: {
                                                        Image(systemName: todo.isDone ? "checkmark.circle.fill" : "circle")
                                                            .font(.title3)
                                                            .foregroundStyle(todo.isDone ? EcutTheme.proOrange : EcutTheme.textTertiary)
                                                    }
                                                    .buttonStyle(.plain)

                                                    Button {
                                                        onEditReminderId(todo.id)
                                                    } label: {
                                                        VStack(alignment: .leading, spacing: 4) {
                                                            HStack(spacing: 6) {
                                                                Text(todo.title)
                                                                    .font(.subheadline.weight(.medium))
                                                                    .strikethrough(todo.isDone)
                                                                    .foregroundStyle(todo.isDone ? EcutTheme.textTertiary : EcutTheme.textPrimary)
                                                                    .multilineTextAlignment(.leading)
                                                                Spacer()
                                                                Image(systemName: "chevron.right")
                                                                    .font(.system(size: 10, weight: .semibold))
                                                                    .foregroundStyle(EcutTheme.textTertiary)
                                                            }
                                                            if !todo.note.isEmpty {
                                                                Text(todo.note)
                                                                    .font(.caption2)
                                                                    .foregroundStyle(EcutTheme.textSecondary)
                                                                    .lineLimit(2)
                                                            }
                                                            HStack(spacing: 6) {
                                                                Label(todo.timeHHMM + (isOverdue ? " · 已过期" : ""), systemImage: "calendar")
                                                                    .font(.caption2.weight(.medium))
                                                                    .foregroundStyle(isOverdue ? EcutTheme.proRed : EcutTheme.textSecondary)
                                                                if !todo.courseName.isEmpty {
                                                                    Text("#\(todo.courseName)")
                                                                        .font(.caption2.weight(.semibold))
                                                                        .foregroundStyle(EcutTheme.brandPrimary)
                                                                        .padding(.horizontal, 6)
                                                                        .padding(.vertical, 1.5)
                                                                        .background(Capsule().fill(EcutTheme.brandPrimary.opacity(0.11)))
                                                                }
                                                            }
                                                        }
                                                        .frame(maxWidth: .infinity, alignment: .leading)
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 8)
                                                .opacity(isFading ? 0 : (todo.isDone ? 0.68 : 1.0))
                                            }
                                        }
                                        .ecutCard(
                                            cornerRadius: 13,
                                            background: EcutTheme.cardSurface,
                                            borderColor: EcutTheme.borderSubtle
                                        )
                                    }

                                    ForEach(dayList) { card in
                                        Button {
                                            onCourseIdTap(card.id)
                                        } label: {
                                            HStack(spacing: 12) {
                                                RoundedRectangle(cornerRadius: 3)
                                                    .fill(card.style.accent)
                                                    .frame(width: 4)

                                                VStack(alignment: .leading, spacing: 5) {
                                                    HStack {
                                                        Text(card.cleanName)
                                                            .font(.subheadline.weight(.bold))
                                                            .foregroundStyle(EcutTheme.textPrimary)
                                                        Spacer()
                                                        if card.hasReminder {
                                                            HStack(spacing: 3) {
                                                                Image(systemName: "bell.badge.fill")
                                                                    .font(.system(size: 10))
                                                                Text("\(card.pendingReminderCount) 待办")
                                                                    .font(.system(size: 10, weight: .bold))
                                                            }
                                                            .foregroundStyle(EcutTheme.proOrange)
                                                            .padding(.horizontal, 7)
                                                            .padding(.vertical, 2)
                                                            .background(Capsule().fill(EcutTheme.proOrange.opacity(0.12)))
                                                        }
                                                    }

                                                    HStack(spacing: 12) {
                                                        Label(card.timeRangeText, systemImage: "clock")
                                                        if !card.displayRoom.isEmpty {
                                                            Label(card.displayRoom, systemImage: "mappin.and.ellipse")
                                                        }
                                                    }
                                                    .font(.caption)
                                                    .foregroundStyle(EcutTheme.textSecondary)

                                                    HStack(spacing: 10) {
                                                        if !card.displayTeacher.isEmpty {
                                                            Label(card.displayTeacher, systemImage: "person.fill")
                                                        }
                                                        if !card.originalWeeks.isEmpty {
                                                            Text(card.originalWeeks)
                                                        }
                                                    }
                                                    .font(.caption2)
                                                    .foregroundStyle(EcutTheme.textTertiary)
                                                }
                                            }
                                            .padding(13)
                                            .ecutCard(cornerRadius: 13)
                                        }
                                        .buttonStyle(.plain)
                                    }

                                    Button(action: onAddReminder) {
                                        Label("新建提醒事项", systemImage: "plus.circle")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(EcutTheme.brandPrimary)
                                            .padding(.top, 2)
                                    }
                                    .buttonStyle(.plain)

                                    boundarySwipeHint(pageWeek: pageWeek, pageDay: pageDay)
                                        .padding(.top, 2)
                                }
                                .padding(12)
                            }
                        }
                    }
                    .tag(tag)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .onAppear { pagerTag = selectedDayIdx }
            .onChange(of: selectedDayIdx) { _, newDay in
                if (0...6).contains(newDay), pagerTag != newDay {
                    pagerTag = newDay
                }
            }
            .onChange(of: pagerTag) { _, newTag in
                if newTag == -1 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        guard pagerTag == -1 else { return }
                        var tx = Transaction()
                        tx.disablesAnimations = true
                        withTransaction(tx) {
                            if weekNum > 1 {
                                weekNum -= 1
                                selectedDayIdx = 6
                                pagerTag = 6
                            } else {
                                selectedDayIdx = 0
                                pagerTag = 0
                                onRequestSwitchSemester(-1)
                            }
                        }
                    }
                } else if newTag == 7 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        guard pagerTag == 7 else { return }
                        var tx = Transaction()
                        tx.disablesAnimations = true
                        withTransaction(tx) {
                            if weekNum < max(1, totalWeeks) {
                                weekNum += 1
                                selectedDayIdx = 0
                                pagerTag = 0
                            } else {
                                selectedDayIdx = 6
                                pagerTag = 6
                                onRequestSwitchSemester(1)
                            }
                        }
                    }
                } else if (0...6).contains(newTag), selectedDayIdx != newTag {
                    selectedDayIdx = newTag
                }
            }
        }
    }

    @ViewBuilder
    private func boundarySwipeHint(pageWeek: Int, pageDay: Int) -> some View {
        if pageDay == 0 {
            Text(pageWeek > 1 ? "← 继续右滑切换至第 \(pageWeek - 1) 周周日" : "← 继续右滑提示切换上一学期")
                .font(.caption2)
                .foregroundStyle(EcutTheme.textTertiary)
        } else if pageDay == 6 {
            Text(pageWeek < max(1, totalWeeks) ? "继续左滑切换至第 \(pageWeek + 1) 周周一 →" : "继续左滑提示切换下一学期 →")
                .font(.caption2)
                .foregroundStyle(EcutTheme.textTertiary)
        }
    }
}

// MARK: - Detail, Manual Edit & Settings Sheets

private struct CourseDetailSheet: View {
    let course: CourseEntity
    let siblingCourses: [CourseEntity]
    let currentWeek: Int
    let reminders: [CourseReminderEntity]
    let onColorChanged: () -> Void
    let onEdit: () -> Void
    let onDeleteSingleWeek: () -> Void
    let onDeleteAll: () -> Void
    let onDeleteAllMatchingCourses: () -> Void
    let onEditReminder: (CourseReminderEntity) -> Void
    @Environment(EcutViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var showAddRem = false
    @State private var showDeleteConfirm = false
    @State private var selectedColorIndex: Int?

    private var sanitizedMeta: (location: String, teacher: String) {
        ScheduleAndExportUtils.sanitizeLocationAndTeacher(
            rawLocation: course.position,
            rawTeacher: course.teacher
        )
    }

    private var courseDefaultReminderDate: Date {
        let nowComps = Calendar(identifier: .gregorian).dateComponents([.hour, .minute], from: Date())
        return ScheduleAndExportUtils.occurrenceDate(
            firstMondayStr: viewModel.firstMondayDateStr,
            week: currentWeek,
            day: course.day ?? 1,
            startSection: course.sections.first,
            fallbackHour: nowComps.hour ?? 9,
            fallbackMinute: 0
        )
    }

    @ViewBuilder
    private var attachedRemindersSection: some View {
        Section {
            ForEach(reminders) { rem in
                let due = RemindersSheet.relativeDateLabel(rem.triggerAtMillis, isDone: rem.isDone)
                HStack(alignment: .top, spacing: 10) {
                    Button {
                        rem.isDone.toggle()
                        rem.updatedAtMillis = Int64(Date().timeIntervalSince1970 * 1000)
                        rem.updatedByDeviceId = DeviceIdentityStore.deviceId
                        if rem.isDone {
                            NotificationScheduler.cancelReminder(rem)
                        } else {
                            NotificationScheduler.scheduleReminder(rem)
                        }
                        try? modelContext.save()
                        viewModel.markSyncDirty(.reminders)
                    } label: {
                        Image(systemName: rem.isDone ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18))
                            .foregroundStyle(rem.isDone ? EcutTheme.proOrange : EcutTheme.textTertiary)
                            .padding(.top, 1)
                    }
                    .buttonStyle(.plain)

                    Button {
                        onEditReminder(rem)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(rem.title)
                                    .font(.subheadline.weight(.semibold))
                                    .strikethrough(rem.isDone)
                                    .foregroundStyle(rem.isDone ? EcutTheme.textTertiary : EcutTheme.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(EcutTheme.textTertiary)
                            }
                            if !rem.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(rem.note)
                                    .font(.caption)
                                    .foregroundStyle(EcutTheme.textSecondary)
                                    .lineLimit(3)
                            }
                            Text(due.text)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(due.isOverdue ? EcutTheme.proRed : EcutTheme.proOrange)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
            }
            Button {
                showAddRem = true
            } label: {
                Label("为此课程新建提醒事项", systemImage: "plus.circle.fill")
            }
        } header: {
            Label("关联通知 / 提醒 (\(reminders.count))", systemImage: "bell.badge.fill")
                .foregroundStyle(!reminders.isEmpty ? EcutTheme.proOrange : EcutTheme.textSecondary)
        }
    }

    private var hasSlotFocusedPendingReminder: Bool {
        let cal = Calendar(identifier: .gregorian)
        let termStartDay = cal.startOfDay(for: ScheduleAndExportUtils.parseLocalDate(viewModel.firstMondayDateStr))
        return reminders.contains { rem in
            guard !rem.isDone else { return false }
            let dt = Date(timeIntervalSince1970: TimeInterval(rem.triggerAtMillis) / 1000.0)
            let diffDays = cal.dateComponents([.day], from: termStartDay, to: cal.startOfDay(for: dt)).day ?? -999
            let week = diffDays >= 0 ? (diffDays / 7 + 1) : Int(floor(Double(diffDays) / 7.0)) + 1
            let remDay = ScheduleAndExportUtils.todayDayIndex(now: dt) + 1
            return week == currentWeek && (course.isPracticeCourse || course.day == remDay)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if hasSlotFocusedPendingReminder {
                    attachedRemindersSection
                }

                Section("课程详情") {
                    LabeledContent("课程名称", value: course.cleanName)
                    LabeledContent("授课教师", value: sanitizedMeta.teacher.isEmpty ? "未知" : sanitizedMeta.teacher)
                    LabeledContent("上课地点", value: sanitizedMeta.location.isEmpty ? "待定" : sanitizedMeta.location)
                    if let d = course.day {
                        let minS = course.sections.first ?? 0
                        let maxS = course.sections.last ?? minS
                        let startT = ScheduleAndExportUtils.sections.first(where: { $0.section == minS })?.startTime ?? ""
                        let endT = ScheduleAndExportUtils.sections.first(where: { $0.section == maxS })?.endTime ?? ""
                        LabeledContent("上课时间", value: "周\(d) 第\(minS)-\(maxS)节 (\(startT)-\(endT))")
                    }
                    LabeledContent("周次", value: course.originalWeeks)
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            Button {
                                selectedColorIndex = nil
                                EcutTheme.setCourseColorOverride(
                                    name: course.cleanName,
                                    teacher: sanitizedMeta.teacher,
                                    styleIndex: nil
                                )
                                onColorChanged()
                            } label: {
                                Text("自动")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(selectedColorIndex == nil ? .white : EcutTheme.textPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(selectedColorIndex == nil ? EcutTheme.brandPrimary : EcutTheme.cardSecondary))
                            }
                            .buttonStyle(.plain)

                            ForEach(0..<EcutTheme.morandiCourseStyles.count, id: \.self) { idx in
                                let st = EcutTheme.morandiCourseStyles[idx]
                                let isChosen = selectedColorIndex == idx
                                Button {
                                    selectedColorIndex = idx
                                    EcutTheme.setCourseColorOverride(
                                        name: course.cleanName,
                                        teacher: sanitizedMeta.teacher,
                                        styleIndex: idx
                                    )
                                    onColorChanged()
                                } label: {
                                    Circle()
                                        .fill(st.background)
                                        .frame(width: 30, height: 30)
                                        .overlay(Circle().strokeBorder(st.accent, lineWidth: isChosen ? 2.5 : 1))
                                        .overlay {
                                            if isChosen {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 12, weight: .bold))
                                                    .foregroundStyle(st.foreground)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("课程指定颜色（同名同师课程同步生效）")
                } footer: {
                    if let idx = selectedColorIndex, EcutTheme.morandiStyleNames.indices.contains(idx) {
                        Text("已指定「\(EcutTheme.morandiStyleNames[idx])」，未指定颜色的邻近课程会自动避开撞色。")
                    }
                }

                if siblingCourses.count > 1 {
                    Section("同名同师其他排课 (\(siblingCourses.count) 处)") {
                        ForEach(siblingCourses) { sib in
                            let isCurrent = sib.persistentModelID == course.persistentModelID
                            let sRoom = ScheduleAndExportUtils.sanitizeLocationAndTeacher(
                                rawLocation: sib.position,
                                rawTeacher: sib.teacher
                            ).location
                            let dayStr = sib.day.map { "周\($0)" } ?? "实践"
                            let secStr = sib.sections.isEmpty ? "" : " 第\(sib.sections.first ?? 1)-\(sib.sections.last ?? 1)节"
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(dayStr)\(secStr) · \(sib.originalWeeks)")
                                        .font(.caption.weight(isCurrent ? .bold : .medium))
                                        .foregroundStyle(isCurrent ? EcutTheme.brandPrimary : EcutTheme.textPrimary)
                                    if !sRoom.isEmpty {
                                        Text("@\(sRoom)")
                                            .font(.caption2)
                                            .foregroundStyle(EcutTheme.textSecondary)
                                    }
                                }
                                Spacer()
                                if isCurrent {
                                    Text("当前")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(EcutTheme.brandPrimary)
                                }
                            }
                        }
                    }
                }

                if !hasSlotFocusedPendingReminder {
                    attachedRemindersSection
                }

                Section {
                    if course.isManual {
                        Button("编辑此课程") { onEdit() }
                    }
                    Button("删除此课程", role: .destructive) {
                        showDeleteConfirm = true
                    }
                }
            }
            .navigationTitle("课程详情")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                selectedColorIndex = EcutTheme.courseColorOverrideIndex(
                    name: course.cleanName,
                    teacher: sanitizedMeta.teacher
                )
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .confirmationDialog(
                "确认删除「\(course.cleanName)」？",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                if course.weeks.contains(currentWeek) && course.weeks.count > 1 {
                    Button("仅删除这一次（第 \(currentWeek) 周）", role: .destructive) {
                        onDeleteSingleWeek()
                    }
                    Button("删除本时段全部周次（共 \(course.weeks.count) 周）", role: .destructive) {
                        onDeleteAll()
                    }
                } else {
                    Button("删除本时段排课", role: .destructive) {
                        onDeleteAll()
                    }
                }
                if siblingCourses.count > 1 {
                    Button("删除同名同师全部 \(siblingCourses.count) 处排课", role: .destructive) {
                        onDeleteAllMatchingCourses()
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                if course.weeks.contains(currentWeek) && course.weeks.count > 1 {
                    let weekDesc = course.originalWeeks.isEmpty
                        ? ScheduleAndExportUtils.formatWeeksSummary(course.weeks)
                        : course.originalWeeks
                    Text("当前查看第 \(currentWeek) 周，该时段共包含 \(weekDesc)，请选择仅移除本周安排或删除整个时段/整门课。")
                } else {
                    Text("将从当前学期课表中移除这门课程安排。")
                }
            }
            .sheet(isPresented: $showAddRem) {
                ReminderEditorSheet(
                    editingReminder: nil,
                    defaultCourseName: course.cleanName,
                    defaultDate: courseDefaultReminderDate
                )
                .environment(viewModel)
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct ManualCourseSheet: View {
    let year: Int
    let term: Int
    let totalWeeks: Int
    let editingCourse: CourseEntity?
    let onSaved: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var teacher = ""
    @State private var position = ""
    @State private var day = 1
    @State private var startSec = 1
    @State private var endSec = 2
    @State private var startWeek = 1
    @State private var endWeek = 16
    @State private var weekType = "all"

    var body: some View {
        NavigationStack {
            Form {
                Section("课程信息") {
                    TextField("课程名称（必填）", text: $name)
                    TextField("授课教师", text: $teacher)
                    TextField("上课教室", text: $position)
                }
                Section("时间安排") {
                    Picker("星期", selection: $day) {
                        ForEach(1...7, id: \.self) { d in Text("周\(d)").tag(d) }
                    }
                    Stepper("开始节次：第 \(startSec) 节", value: $startSec, in: 1...12)
                    Stepper("结束节次：第 \(endSec) 节", value: $endSec, in: startSec...12)
                    Stepper("起始周：第 \(startWeek) 周", value: $startWeek, in: 1...totalWeeks)
                    Stepper("结束周：第 \(endWeek) 周", value: $endWeek, in: startWeek...totalWeeks)
                    Picker("单双周", selection: $weekType) {
                        Text("全周").tag("all")
                        Text("单周").tag("odd")
                        Text("双周").tag("even")
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle(editingCourse == nil ? "手动添加课程" : "编辑课程")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let c = editingCourse {
                    name = c.cleanName
                    teacher = c.teacher
                    position = c.position
                    day = c.day ?? 1
                    startSec = c.sections.first ?? 1
                    endSec = c.sections.last ?? 2
                    startWeek = c.weeks.first ?? 1
                    endWeek = c.weeks.last ?? min(16, totalWeeks)
                    weekType = c.weekType
                } else {
                    endWeek = min(16, totalWeeks)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let secs = (startSec...max(startSec, endSec)).map(String.init).joined(separator: ",")
                        let wksArr = (startWeek...max(startWeek, endWeek)).filter { w in
                            if weekType == "odd" { return w % 2 == 1 }
                            if weekType == "even" { return w % 2 == 0 }
                            return true
                        }
                        let wksCsv = wksArr.map(String.init).joined(separator: ",")
                        let suffix = weekType == "odd" ? "(单)" : (weekType == "even" ? "(双)" : "")
                        let origWeeks = "\(startWeek)-\(endWeek)周\(suffix)"

                        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                        if let c = editingCourse {
                            c.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                            c.teacher = teacher
                            c.position = position
                            c.day = day
                            c.sectionsCsv = secs
                            c.weeksCsv = wksCsv
                            c.weekType = weekType
                            c.originalWeeks = origWeeks
                            c.updatedAtMillis = nowMs
                            c.deletedAtMillis = nil
                            c.updatedByDeviceId = DeviceIdentityStore.deviceId
                        } else {
                            modelContext.insert(CourseEntity(
                                year: year, term: term,
                                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                teacher: teacher, position: position, day: day,
                                sectionsCsv: secs, weeksCsv: wksCsv, weekType: weekType,
                                originalWeeks: origWeeks, isManual: true
                            ))
                        }
                        try? modelContext.save()
                        onSaved()
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct ScheduleSettingsSheet: View {
    @Environment(EcutViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    let termCourses: [CourseEntity]
    let pendingReminderCount: Int
    let onOpenAppleCalendarImport: () -> Void
    let onOpenManualCourse: () -> Void
    let onOpenReminders: () -> Void
    let onImportJSON: () -> Void
    let onShareFile: (URL) -> Void

    var body: some View {
        @Bindable var vm = viewModel

        NavigationStack {
            List {
                Section {
                    Button {
                        onOpenAppleCalendarImport()
                    } label: {
                        Label("导入到 Apple 日历（选择目标日历）", systemImage: "calendar.badge.plus")
                            .font(.subheadline.weight(.bold))
                    }
                    .disabled(termCourses.isEmpty)
                } header: {
                    Text("Apple 系统日历")
                } footer: {
                    Text("读取您的日历列表后可自由选择目标日历（或一键新建「东华理工课表」日历），支持重复覆盖更新与课前 15 分钟提醒。")
                }

                Section("快捷操作") {
                    Button(action: onOpenManualCourse) {
                        Label("手动添加课程", systemImage: "plus.circle.fill")
                    }
                    Button(action: onOpenReminders) {
                        HStack {
                            Label("作业与课程提醒中心", systemImage: "bell.badge.fill")
                            Spacer()
                            if pendingReminderCount > 0 {
                                Text("\(pendingReminderCount) 待办")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(EcutTheme.proOrange)
                            }
                        }
                    }
                    Button {
                        viewModel.syncSchedule()
                        dismiss()
                    } label: {
                        Label("从正方教务重新同步课表", systemImage: "arrow.triangle.2.circlepath")
                    }
                }

                Section("学期与作息配置") {
                    Picker("当前学期", selection: Binding(
                        get: { "\(viewModel.selectedYear)-\(viewModel.selectedTerm)" },
                        set: { val in
                            let p = val.split(separator: "-").compactMap { Int($0) }
                            if p.count == 2 { viewModel.updateSemester(year: p[0], term: p[1]) }
                        }
                    )) {
                        ForEach(2022...2027, id: \.self) { yr in
                            ForEach([1, 2], id: \.self) { tm in
                                Text("\(yr)-\(yr + 1) 第 \(tm) 学期").tag("\(yr)-\(tm)")
                            }
                        }
                    }

                    DatePicker(
                        "开学第 1 周周一",
                        selection: Binding(
                            get: { ScheduleAndExportUtils.parseLocalDate(viewModel.firstMondayDateStr) },
                            set: { viewModel.updateFirstMonday($0) }
                        ),
                        displayedComponents: .date
                    )

                    Stepper("学期总周数：\(viewModel.totalWeeks) 周", value: Binding(
                        get: { viewModel.totalWeeks },
                        set: { viewModel.updateTotalWeeks($0) }
                    ), in: 10...26)

                    Toggle("周表显示周末（7天 / 5天）", isOn: Binding(
                        get: { viewModel.showWeekend },
                        set: { viewModel.setShowWeekend($0) }
                    ))
                    .tint(EcutTheme.brandPrimary)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("课表字体大小")
                            Spacer()
                            Text("\(Int((viewModel.scheduleFontScale * 100).rounded()))%")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(EcutTheme.brandPrimary)
                        }
                        Slider(
                            value: Binding(
                                get: { viewModel.scheduleFontScale },
                                set: { viewModel.setScheduleFontScale($0) }
                            ),
                            in: 0.85...1.35,
                            step: 0.05
                        )
                        .tint(EcutTheme.brandPrimary)
                    }
                }

                Section("文件备份与导入") {
                    Button {
                        if let url = ScheduleAndExportUtils.exportScheduleToCSV(
                            courses: termCourses, year: viewModel.selectedYear, term: viewModel.selectedTerm
                        ) { onShareFile(url) }
                    } label: {
                        Label("导出 Excel 表格 (CSV)", systemImage: "tablecells")
                    }

                    Button {
                        if let url = ScheduleAndExportUtils.exportScheduleToICS(
                            courses: termCourses,
                            year: viewModel.selectedYear,
                            term: viewModel.selectedTerm,
                            firstMondayStr: viewModel.firstMondayDateStr,
                            alarmMinutesBefore: 15
                        ) { onShareFile(url) }
                    } label: {
                        Label("导出 ICS 日历文件", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        if let url = ScheduleAndExportUtils.exportScheduleToJSON(
                            courses: termCourses, year: viewModel.selectedYear, term: viewModel.selectedTerm
                        ) { onShareFile(url) }
                    } label: {
                        Label("备份为 JSON 文件", systemImage: "curlybraces")
                    }

                    Button(action: onImportJSON) {
                        Label("导入本地 JSON / ICS 课程", systemImage: "doc.badge.plus")
                    }
                }
            }
            .navigationTitle("课表设置与工具")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Apple Calendar Picker & EventKit Import Sheet

private struct AppleCalendarImportSheet: View {
    @Environment(EcutViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    let termCourses: [CourseEntity]

    @State private var isLoadingPermission = true
    @State private var hasAccess = false
    @State private var calendars: [EKCalendar] = []
    @State private var selectedCalendarId: String = ""
    @State private var addAlarm = true
    @State private var replacePreviousSync = true
    @State private var isImporting = false
    @State private var statusError: String?

    private var importableCount: Int {
        termCourses.filter { !$0.isPracticeCourse && $0.day != nil && !$0.sections.isEmpty }.count
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoadingPermission {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在请求 Apple 日历访问权限…")
                            .font(.caption)
                            .foregroundStyle(EcutTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if !hasAccess {
                    ContentUnavailableView {
                        Label("未获得日历权限", systemImage: "calendar.badge.exclamationmark")
                    } description: {
                        Text("请在 iOS 设置中允许「完全访问日历」，以便读取您的日历列表并批量导入/更新课表。")
                    } actions: {
                        Button("前往系统设置") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        if AppleCalendarExporter.isWriteOnlyLimited() {
                            Section {
                                HStack(spacing: 10) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(EcutTheme.proOrange)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("当前为「仅添加日程」权限，系统隐藏了其余日历")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(EcutTheme.textPrimary)
                                        Text("前往设置将日历权限改为「完全访问」即可自由选择或新建日历")
                                            .font(.caption2)
                                            .foregroundStyle(EcutTheme.textSecondary)
                                    }
                                    Spacer()
                                    Button("去设置") {
                                        if let url = URL(string: UIApplication.openSettingsURLString) {
                                            UIApplication.shared.open(url)
                                        }
                                    }
                                    .font(.caption.weight(.bold))
                                    .buttonStyle(.borderedProminent)
                                }
                            }
                        }

                        Section {
                            ForEach(calendars, id: \.calendarIdentifier) { cal in
                                let isSelected = cal.calendarIdentifier == selectedCalendarId
                                Button {
                                    selectedCalendarId = cal.calendarIdentifier
                                } label: {
                                    HStack(spacing: 10) {
                                        Circle()
                                            .fill(Color(cgColor: cal.cgColor))
                                            .frame(width: 12, height: 12)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(cal.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(EcutTheme.textPrimary)
                                            Text(cal.source.title)
                                                .font(.caption2)
                                                .foregroundStyle(EcutTheme.textTertiary)
                                        }
                                        Spacer()
                                        if cal.calendarIdentifier == AppleCalendarExporter.defaultCalendarIdentifier() {
                                            Text("默认")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(EcutTheme.textSecondary)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(EcutTheme.cardSecondary))
                                        }
                                        if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(EcutTheme.brandPrimary)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }

                            if !AppleCalendarExporter.isWriteOnlyLimited() {
                                Button {
                                    createDedicatedCalendar()
                                } label: {
                                    Label("新建并使用「东华理工课表」日历", systemImage: "folder.badge.plus")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(EcutTheme.brandPrimary)
                                }
                            }
                        } header: {
                            Text("选择要导入的目标日历（共 \(calendars.count) 个）")
                        } footer: {
                            if calendars.count <= 1 && !AppleCalendarExporter.isWriteOnlyLimited() {
                                Text("当前账户下仅检测到 1 个可写日历，可点击上方新建「东华理工课表」专属日历以区分日常日程。")
                            }
                        }

                        Section("导入选项") {
                            Toggle("替换此前已导入的同学期课程（去重）", isOn: $replacePreviousSync)
                                .tint(EcutTheme.brandPrimary)
                            Toggle("附加课前 15 分钟日历提醒", isOn: $addAlarm)
                                .tint(EcutTheme.brandPrimary)
                        }

                        if let statusError {
                            Section {
                                Text(statusError)
                                    .font(.caption)
                                    .foregroundStyle(EcutTheme.proRed)
                            }
                        }

                        Section {
                            Button {
                                performImport()
                            } label: {
                                HStack {
                                    Spacer()
                                    if isImporting {
                                        ProgressView().controlSize(.small)
                                    }
                                    Text(isImporting ? "正在写入日历…" : "导入 \(importableCount) 门课程到所选日历")
                                        .font(.subheadline.weight(.bold))
                                    Spacer()
                                }
                                .foregroundStyle(.white)
                                .padding(.vertical, 4)
                            }
                            .listRowBackground(EcutTheme.brandPrimary)
                            .disabled(isImporting || importableCount == 0 || calendars.first(where: { $0.calendarIdentifier == selectedCalendarId }) == nil)
                        }
                    }
                }
            }
            .navigationTitle("导入到 Apple 日历")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .task {
                await requestAndLoadCalendars()
            }
        }
    }

    private func requestAndLoadCalendars() async {
        isLoadingPermission = true
        let ok = await AppleCalendarExporter.requestCalendarAccess()
        hasAccess = ok
        if ok {
            reloadCalendarList()
        }
        isLoadingPermission = false
    }

    private func reloadCalendarList() {
        let list = AppleCalendarExporter.fetchWritableCalendars()
        calendars = list
        if selectedCalendarId.isEmpty || !list.contains(where: { $0.calendarIdentifier == selectedCalendarId }) {
            if let dedicated = list.first(where: { $0.title == "东华理工课表" }) {
                selectedCalendarId = dedicated.calendarIdentifier
            } else {
                selectedCalendarId = AppleCalendarExporter.defaultCalendarIdentifier() ?? list.first?.calendarIdentifier ?? ""
            }
        }
    }

    private func createDedicatedCalendar() {
        do {
            let cal = try AppleCalendarExporter.createDedicatedCalendar(title: "东华理工课表")
            reloadCalendarList()
            selectedCalendarId = cal.calendarIdentifier
        } catch {
            statusError = "创建日历失败: \(error.localizedDescription)"
        }
    }

    private func performImport() {
        guard let target = calendars.first(where: { $0.calendarIdentifier == selectedCalendarId }) else { return }
        isImporting = true
        statusError = nil
        do {
            let res = try AppleCalendarExporter.importCourses(
                termCourses,
                year: viewModel.selectedYear,
                term: viewModel.selectedTerm,
                firstMondayStr: viewModel.firstMondayDateStr,
                totalWeeks: viewModel.totalWeeks,
                into: target,
                alarmMinutes: addAlarm ? 15 : nil,
                replacePreviousSync: replacePreviousSync
            )
            isImporting = false
            let msg = res.removed > 0
                ? "已更新「\(target.title)」：替换 \(res.removed) 条旧日程，写入 \(res.added) 节课程"
                : "已成功导入 \(res.added) 节课程到「\(target.title)」"
            viewModel.showToast(msg)
            dismiss()
        } catch {
            isImporting = false
            statusError = "写入日历失败: \(error.localizedDescription)"
        }
    }
}

// MARK: - System-Wide .ics Open-In Import Sheet

struct ExternalICSImportSheet: View {
    @Environment(EcutViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    let package: ExternalICSImportPackage

    @State private var showAppleCalendarOptions = false
    @State private var isLoadingPermission = false
    @State private var hasAccess = false
    @State private var calendars: [EKCalendar] = []
    @State private var selectedCalendarId: String = ""
    @State private var addFallbackAlarm = true
    @State private var deduplicate = true
    @State private var isImporting = false
    @State private var statusError: String?

    private static let dateRangeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd HH:mm"
        return f
    }()

    private var previewCourses: [CourseEntity] {
        ScheduleAndExportUtils.convertICSEventsToCourses(
            package.events,
            defaultYear: viewModel.selectedYear,
            defaultTerm: viewModel.selectedTerm,
            firstMondayStr: viewModel.firstMondayDateStr,
            totalWeeks: max(viewModel.totalWeeks, 24)
        )
    }

    private func weekdayTitle(_ day: Int) -> String {
        switch day {
        case 1: return "周一"
        case 2: return "周二"
        case 3: return "周三"
        case 4: return "周四"
        case 5: return "周五"
        case 6: return "周六"
        case 7: return "周日"
        default: return "周\(day)"
        }
    }

    private func sectionRangeText(_ csv: String) -> String {
        let secs = csv.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.sorted()
        guard let first = secs.first, let last = secs.last else { return "" }
        return first == last ? "第\(first)节" : "第\(first)-\(last)节"
    }

    var body: some View {
        let mappedCourses = previewCourses
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar.badge.plus")
                            .font(.title3)
                            .foregroundStyle(EcutTheme.brandPrimary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(package.calendarTitle)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(EcutTheme.textPrimary)
                            Text("\(package.fileName) · 原始日程 \(package.events.count) 条 · 匹配课表 \(mappedCourses.count) 条")
                                .font(.caption)
                                .foregroundStyle(EcutTheme.textSecondary)
                        }
                    }
                    .padding(.vertical, 4)

                    if mappedCourses.isEmpty {
                        ForEach(package.events.prefix(6)) { ev in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ev.summary)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(EcutTheme.textPrimary)
                                    .lineLimit(1)
                                HStack(spacing: 8) {
                                    Text(Self.dateRangeFormatter.string(from: ev.startDate))
                                    if !ev.location.isEmpty {
                                        Text("· \(ev.location)")
                                            .lineLimit(1)
                                    }
                                }
                                .font(.caption2)
                                .foregroundStyle(EcutTheme.textTertiary)
                            }
                        }
                        if package.events.count > 6 {
                            Text("以及其余 \(package.events.count - 6) 条日程…")
                                .font(.caption2)
                                .foregroundStyle(EcutTheme.textTertiary)
                        }
                    } else {
                        ForEach(Array(mappedCourses.prefix(12).enumerated()), id: \.offset) { _, course in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(course.cleanName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(EcutTheme.textPrimary)
                                    .lineLimit(1)
                                let weeks = course.weeksCsv
                                    .split(separator: ",")
                                    .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                                let weekText = course.originalWeeks.isEmpty
                                    ? ScheduleAndExportUtils.formatWeeksSummary(weeks)
                                    : course.originalWeeks
                                let dayPart = course.day.map { weekdayTitle($0) } ?? ""
                                let posPart = course.position.isEmpty ? "" : "@\(course.position)"
                                let detailParts = [
                                    dayPart,
                                    sectionRangeText(course.sectionsCsv),
                                    weekText,
                                    posPart
                                ].filter { !$0.isEmpty }
                                Text(detailParts.joined(separator: " · "))
                                    .font(.caption2)
                                    .foregroundStyle(EcutTheme.textTertiary)
                            }
                        }
                        if mappedCourses.count > 12 {
                            Text("以及其余 \(mappedCourses.count - 12) 条课程时段…")
                                .font(.caption2)
                                .foregroundStyle(EcutTheme.textTertiary)
                        }
                    }
                } header: {
                    Text("已识别的 ICS 课表日程")
                }

                if let statusError {
                    Section {
                        Text(statusError)
                            .font(.caption)
                            .foregroundStyle(EcutTheme.proRed)
                    }
                }

                Section {
                    Button {
                        let res = viewModel.importExternalICSEventsToTimetable(package.events)
                        if res.added > 0 {
                            let suffix = res.skipped > 0 ? "（跳过 \(res.skipped) 条重复）" : ""
                            viewModel.showToast("已解析并导入 \(res.added) 条课程安排到 App 课表\(suffix)")
                            dismiss()
                        } else if res.skipped > 0 {
                            viewModel.showToast("课表中已存在全部 \(res.skipped) 条课程，未重复导入")
                            dismiss()
                        } else {
                            statusError = "这些日程时间不在当前设定学期的第 1-\(max(viewModel.totalWeeks, 24)) 周范围内，请先核对课表设置中的开学周一日期（或展开下方选项导出至 Apple 日历）"
                        }
                    } label: {
                        HStack {
                            Spacer()
                            Label(
                                mappedCourses.isEmpty
                                    ? "导入到 App 本学期课表"
                                    : "导入到 App 本学期课表（共 \(mappedCourses.count) 条）",
                                systemImage: "rectangle.grid.2x2.fill"
                            )
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.vertical, 4)
                            Spacer()
                        }
                    }
                    .listRowBackground(EcutTheme.brandPrimary)
                }

                Section {
                    DisclosureGroup("系统日历选项（默认不导入）", isExpanded: $showAppleCalendarOptions) {
                        if isLoadingPermission {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("正在读取系统日历列表…")
                                    .font(.caption)
                                    .foregroundStyle(EcutTheme.textSecondary)
                            }
                        } else if !hasAccess {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("需要日历权限后才能选择并写入 Apple 系统日历。")
                                    .font(.caption)
                                    .foregroundStyle(EcutTheme.textSecondary)
                                HStack(spacing: 12) {
                                    Button("授权并读取日历列表") {
                                        Task { await ensureCalendarAccess() }
                                    }
                                    .font(.caption.weight(.bold))
                                    Button("前往系统设置") {
                                        if let url = URL(string: UIApplication.openSettingsURLString) {
                                            UIApplication.shared.open(url)
                                        }
                                    }
                                    .font(.caption)
                                }
                            }
                            .padding(.vertical, 4)
                        } else {
                            if AppleCalendarExporter.isWriteOnlyLimited() {
                                HStack(spacing: 8) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(EcutTheme.proOrange)
                                    Text("当前仅「仅添加」权限，前往设置改为「完全访问」可选全部日历")
                                        .font(.caption2)
                                        .foregroundStyle(EcutTheme.textSecondary)
                                    Spacer()
                                    Button("去设置") {
                                        if let url = URL(string: UIApplication.openSettingsURLString) {
                                            UIApplication.shared.open(url)
                                        }
                                    }
                                    .font(.caption2.weight(.bold))
                                }
                            }

                            ForEach(calendars, id: \.calendarIdentifier) { cal in
                                let isSelected = cal.calendarIdentifier == selectedCalendarId
                                Button {
                                    selectedCalendarId = cal.calendarIdentifier
                                } label: {
                                    HStack(spacing: 10) {
                                        Circle()
                                            .fill(Color(cgColor: cal.cgColor))
                                            .frame(width: 11, height: 11)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(cal.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(EcutTheme.textPrimary)
                                            Text(cal.source.title)
                                                .font(.caption2)
                                                .foregroundStyle(EcutTheme.textTertiary)
                                        }
                                        Spacer()
                                        if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(EcutTheme.brandPrimary)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }

                            if !AppleCalendarExporter.isWriteOnlyLimited() {
                                Button {
                                    createCalendarForPackage()
                                } label: {
                                    Label("新建并使用「\(package.calendarTitle)」日历", systemImage: "folder.badge.plus")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(EcutTheme.brandPrimary)
                                }
                            }

                            Toggle("自动跳过同时间同名重复日程", isOn: $deduplicate)
                                .tint(EcutTheme.brandPrimary)
                            Toggle("未自带提醒时附加课前 15 分钟提醒", isOn: $addFallbackAlarm)
                                .tint(EcutTheme.brandPrimary)

                            if let targetCal = calendars.first(where: { $0.calendarIdentifier == selectedCalendarId }) {
                                Button {
                                    importIntoAppleCalendar(targetCal)
                                } label: {
                                    HStack {
                                        Spacer()
                                        if isImporting { ProgressView().controlSize(.small) }
                                        Text(isImporting ? "正在导入…" : "同步写入 Apple 日历「\(targetCal.title)」")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(EcutTheme.brandPrimary)
                                        Spacer()
                                    }
                                }
                                .disabled(isImporting)
                            }
                        }
                    }
                } footer: {
                    Text("默认仅导入到 App 内部课表，不会弹窗请求或写入 Apple 系统日历；如需同步系统日历，可手动展开上方选项。")
                }
            }
            .navigationTitle("打开 ICS 日历文件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .onChange(of: showAppleCalendarOptions) { _, expanded in
                if expanded && !hasAccess && !isLoadingPermission {
                    Task { await ensureCalendarAccess() }
                }
            }
        }
    }

    private func ensureCalendarAccess() async {
        isLoadingPermission = true
        let ok = await AppleCalendarExporter.requestCalendarAccess()
        hasAccess = ok
        if ok { reloadCalendars() }
        isLoadingPermission = false
    }

    private func reloadCalendars() {
        let list = AppleCalendarExporter.fetchWritableCalendars()
        calendars = list
        if selectedCalendarId.isEmpty || !list.contains(where: { $0.calendarIdentifier == selectedCalendarId }) {
            selectedCalendarId = list.first(where: { $0.title == package.calendarTitle })?.calendarIdentifier
                ?? AppleCalendarExporter.defaultCalendarIdentifier()
                ?? list.first?.calendarIdentifier
                ?? ""
        }
    }

    private func createCalendarForPackage() {
        do {
            let cal = try AppleCalendarExporter.createDedicatedCalendar(title: package.calendarTitle)
            reloadCalendars()
            selectedCalendarId = cal.calendarIdentifier
        } catch {
            statusError = "创建日历失败: \(error.localizedDescription)"
        }
    }

    private func importIntoAppleCalendar(_ target: EKCalendar) {
        isImporting = true
        statusError = nil
        do {
            let res = try AppleCalendarExporter.importParsedICSEvents(
                package.events,
                into: target,
                alarmMinutes: addFallbackAlarm ? 15 : nil,
                deduplicateExisting: deduplicate
            )
            isImporting = false
            let msg = res.skipped > 0
                ? "已导入 \(res.added) 条日程到「\(target.title)」（跳过 \(res.skipped) 条重复）"
                : "已成功导入 \(res.added) 条日程到「\(target.title)」"
            viewModel.showToast(msg)
            dismiss()
        } catch {
            isImporting = false
            statusError = "写入日历失败: \(error.localizedDescription)"
        }
    }
}

// MARK: - System-Wide .json Backup Open-In Import Sheet

struct ExternalJSONImportSheet: View {
    @Environment(EcutViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    let package: ExternalJSONImportPackage

    @State private var targetYear: Int = 2025
    @State private var targetTerm: Int = 1
    @State private var replaceExisting: Bool = false

    private func weekdayTitle(_ day: Int) -> String {
        switch day {
        case 1: return "周一"
        case 2: return "周二"
        case 3: return "周三"
        case 4: return "周四"
        case 5: return "周五"
        case 6: return "周六"
        case 7: return "周日"
        default: return "周\(day)"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "curlybraces.square.fill")
                            .font(.title3)
                            .foregroundStyle(EcutTheme.brandPrimary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(package.fileName)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(EcutTheme.textPrimary)
                            let semTag = (package.year != nil && package.term != nil)
                                ? "原备份属于 \(package.year!)-\(package.year! + 1) 第 \(package.term!) 学期 · "
                                : ""
                            Text("\(semTag)共识别 \(package.courses.count) 门课程安排")
                                .font(.caption)
                                .foregroundStyle(EcutTheme.textSecondary)
                        }
                    }
                    .padding(.vertical, 4)

                    ForEach(Array(package.courses.prefix(12).enumerated()), id: \.offset) { _, course in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(course.cleanName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(EcutTheme.textPrimary)
                                .lineLimit(1)
                            let secs = course.sections
                            let secStr = secs.isEmpty ? "实践/待定" : "第\(secs.first ?? 1)-\(secs.last ?? 1)节"
                            let dayStr = course.day.map { weekdayTitle($0) } ?? "实践"
                            let roomStr = course.position.isEmpty ? "" : "@\(course.position)"
                            let parts = [dayStr, secStr, course.originalWeeks, roomStr].filter { !$0.isEmpty }
                            Text(parts.joined(separator: " · "))
                                .font(.caption2)
                                .foregroundStyle(EcutTheme.textTertiary)
                        }
                    }
                    if package.courses.count > 12 {
                        Text("以及其余 \(package.courses.count - 12) 门课程…")
                            .font(.caption2)
                            .foregroundStyle(EcutTheme.textTertiary)
                    }
                } header: {
                    Text("已识别的 JSON 课表备份")
                }

                Section("导入设置") {
                    Picker("导入目标学期", selection: Binding(
                        get: { "\(targetYear)-\(targetTerm)" },
                        set: { val in
                            let p = val.split(separator: "-").compactMap { Int($0) }
                            if p.count == 2 {
                                targetYear = p[0]
                                targetTerm = p[1]
                            }
                        }
                    )) {
                        ForEach(2022...2027, id: \.self) { yr in
                            ForEach([1, 2], id: \.self) { tm in
                                Text("\(yr)-\(yr + 1) 第 \(tm) 学期").tag("\(yr)-\(tm)")
                            }
                        }
                    }

                    Toggle("导入前清空目标学期旧课表（覆盖恢复）", isOn: $replaceExisting)
                        .tint(EcutTheme.brandPrimary)
                }

                Section {
                    Button {
                        let res = viewModel.commitExternalJSONImport(
                            package,
                            targetYear: targetYear,
                            targetTerm: targetTerm,
                            replaceExisting: replaceExisting
                        )
                        if res.added > 0 {
                            let suffix = res.skipped > 0 ? "（跳过 \(res.skipped) 条重复）" : ""
                            viewModel.showToast("已从 JSON 备份导入 \(res.added) 门课程\(suffix)")
                        } else if res.skipped > 0 {
                            viewModel.showToast("目标学期已存在全部 \(res.skipped) 门课程，未重复导入")
                        } else {
                            viewModel.showToast("未导入任何课程")
                        }
                        dismiss()
                    } label: {
                        HStack {
                            Spacer()
                            Label("恢复并导入课表（共 \(package.courses.count) 门）", systemImage: "square.and.arrow.down.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.vertical, 4)
                            Spacer()
                        }
                    }
                    .listRowBackground(EcutTheme.brandPrimary)
                }
            }
            .navigationTitle("打开 JSON 课表备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
            .onAppear {
                targetYear = package.year ?? viewModel.selectedYear
                targetTerm = package.term ?? viewModel.selectedTerm
            }
        }
    }
}
