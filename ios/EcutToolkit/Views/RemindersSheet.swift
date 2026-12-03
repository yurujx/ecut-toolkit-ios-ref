import SwiftUI
import SwiftData

struct RemindersSheet: View {
    @Environment(EcutViewModel.self) private var viewModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CourseReminderEntity.triggerAtMillis) private var allReminders: [CourseReminderEntity]

    @State private var showAdd = false
    @State private var editingItem: CourseReminderEntity?

    private var reminders: [CourseReminderEntity] {
        allReminders.filter { $0.deletedAtMillis == nil }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("课前自动上课提醒") {
                    Toggle("每节课前自动通知", isOn: Binding(
                        get: { viewModel.preClassNotifyEnabled },
                        set: { viewModel.togglePreClassNotify($0) }
                    ))
                    .tint(EcutTheme.brandPrimary)

                    if viewModel.preClassNotifyEnabled {
                        Picker("提前提醒时间", selection: Binding(
                            get: { viewModel.preClassLeadMinutes },
                            set: { viewModel.setPreClassLeadMinutes($0) }
                        )) {
                            ForEach([5, 10, 15, 20, 30], id: \.self) { min in
                                Text("提前 \(min) 分钟").tag(min)
                            }
                        }
                    }
                }

                Section("提醒事项 (\(reminders.filter { !$0.isDone }.count) 待办)") {
                    if reminders.isEmpty {
                        Text("暂无待办事项，点击右上角 + 添加作业/实验/考试提醒。")
                            .font(.caption)
                            .foregroundStyle(EcutTheme.textSecondary)
                    } else {
                        ForEach(reminders) { item in
                            let dueInfo = Self.relativeDateLabel(item.triggerAtMillis, isDone: item.isDone)
                            HStack(alignment: .top, spacing: 12) {
                                Button {
                                    item.isDone.toggle()
                                    item.updatedAtMillis = Int64(Date().timeIntervalSince1970 * 1000)
                                    item.updatedByDeviceId = DeviceIdentityStore.deviceId
                                    if item.isDone {
                                        NotificationScheduler.cancelReminder(item)
                                    } else {
                                        NotificationScheduler.scheduleReminder(item)
                                    }
                                    try? modelContext.save()
                                    viewModel.markSyncDirty(.reminders)
                                } label: {
                                    Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(item.isDone ? EcutTheme.proOrange : EcutTheme.textTertiary)
                                        .padding(.top, 2)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    editingItem = item
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.title)
                                            .font(.subheadline.weight(.medium))
                                            .strikethrough(item.isDone)
                                            .foregroundStyle(item.isDone ? EcutTheme.textTertiary : EcutTheme.textPrimary)
                                            .multilineTextAlignment(.leading)

                                        if !item.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                            Text(item.note)
                                                .font(.caption2)
                                                .foregroundStyle(EcutTheme.textSecondary)
                                                .lineLimit(2)
                                        }

                                        HStack(spacing: 6) {
                                            Label(dueInfo.text, systemImage: "calendar")
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(dueInfo.isOverdue ? EcutTheme.proRed : EcutTheme.textSecondary)

                                            if !item.courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                                Text("#\(item.courseName)")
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
                            .padding(.vertical, 3)
                        }
                        .onDelete { idxSet in
                            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                            let visible = reminders
                            for idx in idxSet where visible.indices.contains(idx) {
                                let target = visible[idx]
                                target.deletedAtMillis = nowMs
                                target.updatedAtMillis = nowMs
                                target.updatedByDeviceId = DeviceIdentityStore.deviceId
                                NotificationScheduler.cancelReminder(target)
                            }
                            try? modelContext.save()
                            viewModel.markSyncDirty(.reminders)
                        }
                    }
                }
            }
            .navigationTitle("提醒事项")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showAdd) {
                ReminderEditorSheet(editingReminder: nil)
                    .environment(viewModel)
            }
            .sheet(item: $editingItem) { item in
                ReminderEditorSheet(editingReminder: item)
                    .environment(viewModel)
            }
        }
    }

    static func relativeDateLabel(_ millis: Int64, isDone: Bool) -> (text: String, isOverdue: Bool) {
        let dt = Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0)
        let cal = Calendar.current
        let tf = DateFormatter()
        tf.dateFormat = "HH:mm"
        let timeStr = tf.string(from: dt)
        let text: String
        if cal.isDateInToday(dt) {
            text = "今天 \(timeStr)"
        } else if cal.isDateInTomorrow(dt) {
            text = "明天 \(timeStr)"
        } else if cal.isDateInYesterday(dt) {
            text = "昨天 \(timeStr)"
        } else {
            let df = DateFormatter()
            df.dateFormat = "M月d日 HH:mm"
            text = df.string(from: dt)
        }
        return (text, !isDone && dt < Date())
    }
}

struct ReminderEditorSheet: View {
    @Environment(EcutViewModel.self) private var viewModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CourseEntity.day) private var allCourses: [CourseEntity]

    let editingReminder: CourseReminderEntity?
    var defaultCourseName: String = ""
    var defaultDate: Date = Date().addingTimeInterval(3600)

    @State private var title = ""
    @State private var courseName = ""
    @State private var note = ""
    @State private var date = Date().addingTimeInterval(3600)
    @State private var leadMinutes = 0

    private let leadMinuteOptions: [(mins: Int, label: String)] = [
        (0, "准时提醒"),
        (5, "提前 5 分钟"),
        (10, "提前 10 分钟"),
        (15, "提前 15 分钟"),
        (30, "提前 30 分钟"),
        (60, "提前 1 小时"),
        (120, "提前 2 小时")
    ]

    private var scheduledPushDescription: String {
        let triggerMs = Int64(date.timeIntervalSince1970 * 1000)
        if let fire = NotificationScheduler.effectiveFireDate(dueMillis: triggerMs, leadMinutes: leadMinutes) {
            let df = DateFormatter()
            df.dateFormat = "M月d日 HH:mm"
            return "预计于 \(df.string(from: fire)) 发送系统通知"
        }
        return "所选时间已过，仅保存为待办记录"
    }

    private var courseSuggestions: [String] {
        var seen = Set<String>()
        return allCourses
            .filter { $0.deletedAtMillis == nil && $0.year == viewModel.selectedYear && $0.term == viewModel.selectedTerm }
            .map(\.cleanName)
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("提醒内容") {
                    TextField("标题（如：高数作业提交 / 测量期末考试）", text: $title)
                    TextField("备注（如：教学楼 3-201 / 第5章习题）", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                }

                Section {
                    DatePicker("设定时间", selection: $date)
                    Picker("推送时机", selection: $leadMinutes) {
                        ForEach(leadMinuteOptions, id: \.mins) { opt in
                            Text(opt.label).tag(opt.mins)
                        }
                    }
                    .pickerStyle(.menu)
                } header: {
                    Text("时间与通知")
                } footer: {
                    Text(scheduledPushDescription)
                }

                Section {
                    TextField("关联课程名称（可选）", text: $courseName)
                    if !courseSuggestions.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(courseSuggestions, id: \.self) { name in
                                    let selected = courseName == name
                                    Button {
                                        courseName = selected ? "" : name
                                    } label: {
                                        Text(name)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(selected ? .white : EcutTheme.brandPrimary)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(Capsule().fill(selected ? EcutTheme.brandPrimary : EcutTheme.brandPrimary.opacity(0.11)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    Text("关联课程")
                }

                if let editingReminder {
                    Section {
                        Button("删除此提醒事项", role: .destructive) {
                            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                            editingReminder.deletedAtMillis = nowMs
                            editingReminder.updatedAtMillis = nowMs
                            editingReminder.updatedByDeviceId = DeviceIdentityStore.deviceId
                            NotificationScheduler.cancelReminder(editingReminder)
                            try? modelContext.save()
                            viewModel.markSyncDirty(.reminders)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(editingReminder == nil ? "新建提醒事项" : "编辑提醒事项")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let rem = editingReminder {
                    title = rem.title
                    courseName = rem.courseName
                    note = rem.note
                    date = Date(timeIntervalSince1970: TimeInterval(rem.triggerAtMillis) / 1000.0)
                    leadMinutes = rem.leadMinutes
                } else {
                    courseName = defaultCourseName
                    date = defaultDate
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        Task {
                            let granted = await NotificationScheduler.requestAuthorization()
                            let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                            let cleanCourse = courseName.trimmingCharacters(in: .whitespacesAndNewlines)
                            let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
                            // Normalize seconds to 0 if due > 90s ahead, or keep current seconds accuracy when scheduling right within this minute
                            let normalizedDate: Date = {
                                if date.timeIntervalSinceNow > 90 {
                                    var c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                                    c.second = 0
                                    return Calendar.current.date(from: c) ?? date
                                }
                                return date
                            }()
                            let triggerMs = Int64(normalizedDate.timeIntervalSince1970 * 1000)

                            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                            if let rem = editingReminder {
                                NotificationScheduler.cancelReminder(rem)
                                rem.title = cleanTitle
                                rem.courseName = cleanCourse
                                rem.note = cleanNote
                                rem.triggerAtMillis = triggerMs
                                rem.leadMinutes = leadMinutes
                                rem.updatedAtMillis = nowMs
                                rem.deletedAtMillis = nil
                                rem.updatedByDeviceId = DeviceIdentityStore.deviceId
                                try? modelContext.save()
                                if !rem.isDone {
                                    NotificationScheduler.scheduleReminder(rem)
                                }
                                viewModel.markSyncDirty(.reminders)
                            } else {
                                let entity = CourseReminderEntity(
                                    courseName: cleanCourse,
                                    title: cleanTitle,
                                    note: cleanNote,
                                    triggerAtMillis: triggerMs,
                                    leadMinutes: leadMinutes
                                )
                                modelContext.insert(entity)
                                try? modelContext.save()
                                NotificationScheduler.scheduleReminder(entity)
                                viewModel.markSyncDirty(.reminders)
                            }
                            if !granted {
                                viewModel.showToast("系统通知权限未开启，请到 iOS 设置中允许通知")
                            }
                            dismiss()
                        }
                    }
                    .fontWeight(.bold)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
