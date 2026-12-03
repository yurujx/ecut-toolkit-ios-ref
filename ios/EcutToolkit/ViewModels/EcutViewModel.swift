import Foundation
import Observation
import SwiftData
import WebKit

@Observable
@MainActor
final class EcutViewModel {
    // MARK: - Network & Credential State
    var networkDetectMode: NetworkDetectMode = .auto
    var networkRoute: NetworkRoute = .campusEhall
    var networkProbeDetail: String = "正在探测 172.20.130.13 校园内网…"
    var isProbingNetwork: Bool = false

    var savedCredentials: SecureCredentialStore.SavedCredentials = .empty
    var autoLoginEnabled: Bool = false
    var isAutoLoggingIn: Bool = false
    var studentName: String = ""

    // MARK: - Web & Session State
    var sessionState: SessionState = .notLoggedIn
    var showAuthSheet: Bool = false
    var shouldAutoDismissAuthOnSync = false
    var currentWebUrl: String = ""
    var currentWebTitle: String = "东华理工统一身份认证"
    var authBannerText: String = "登录后将自动进入正方教务并同步课表与成绩"
    var syncSummaryText: String = ""
    var toastMessage: String?

    // MARK: - Schedule Config & UI State
    var selectedYear: Int
    var selectedTerm: Int
    var selectedWeek: Int = 1
    var firstMondayDateStr: String
    var totalWeeks: Int = 18
    var showWeekend: Bool = true
    var scheduleFontScale: Double = 1.0
    var scheduleViewMode: String = "week" // "week" | "day"
    var selectedDayIdx: Int = ScheduleAndExportUtils.todayDayIndex()

    // MARK: - Pre-Class Notification Settings
    var preClassNotifyEnabled: Bool = false
    var preClassLeadMinutes: Int = 15

    // MARK: - Empty Classroom State
    var emptyRoomMeta: EmptyRoomMeta?
    var emptyClassrooms: [EmptyClassroomItem] = []
    var isQueryingEmptyRooms: Bool = false
    var emptyRoomStatusText: String = ""
    var emptyPreset: String = "now"
    var emptyCampusId: String = ""
    var emptyBuildingId: String = ""
    var emptyCategoryId: String = "1"
    var emptyWeek: Int = 1
    var emptyDay: Int = 1
    var emptySections: [Int] = [1, 2]
    var emptyMinSeats: Int = 0
    var emptyKeyword: String = ""

    // MARK: - Grabber & Course Selection State
    var selectableTabs: [SelectableTabItem] = []
    var selectableCourses: [SelectableCourseItem] = []
    var selectableNotice: String = ""
    var isLoadingSelectable: Bool = false
    var selectableSearchQuery: String = ""
    var onlyAvailableFilter: Bool = false
    var hideConflictFilter: Bool = false
    var isMonitoringGrabber: Bool = false
    var grabIntervalSec: Int = 3
    var grabCountdownSec: Int = 0
    var grabAttempts: Int = 0
    var grabberLogs: [TerminalLog] = []
    private var grabberTask: Task<Void, Never>?

    // MARK: - Pingjiao State
    var pingjiaoList: [PingjiaoCourseItem] = []
    var pingjiaoCurrentIndex: Int = 0
    var pingjiaoStatusText: String = "点击下方按钮拉取教务评教列表"

    // MARK: - Academic Progress & Transcript PDF
    var academicProgress: AcademicProgressSnapshot?
    var isLoadingAcademicProgress: Bool = false
    var academicProgressError: String?
    var transcriptPdfState: TranscriptPdfState = .idle
    var transcriptDebugLogs: [String] = []
    var incomingICSImport: ExternalICSImportPackage?
    var incomingJSONImport: ExternalJSONImportPackage?

    // MARK: - E2EE Cloud Sync State
    var cloudSyncEnabled: Bool = false
    var cloudSyncEndpoint: String = SyncCredentialStore.defaultEndpointUrl
    var cloudSyncSecret: String = ""
    var cloudSyncVaultId: String = ""
    var isCloudSyncing: Bool = false
    var cloudSyncStatusText: String = "未启用"
    var cloudSyncLastSuccessText: String = ""
    var cloudSyncErrorText: String?

    // MARK: - Dependencies
    private let networkDetector = NetworkAutoDetector()
    private let credentialStore = SecureCredentialStore()
    private let syncStore = SyncCredentialStore()
    private let syncClient = SyncClient()
    let webEngine = JwglxtWebEngine()
    private var modelContext: ModelContext?
    private var isApplyingRemoteSync = false
    private var autoSyncTask: Task<Void, Never>?
    private var hasAutoSyncedCurrentLogin = false
    private var emptyRoomInitialized = false
    private var pendingStartupAutoLogin = false
    private var suppressAutoLoginThisSession = false
    private var autoLoginAttemptedKeys = Set<String>()
    private var autoLoginNavRetryCount = 0
    private var autoLoginTimeoutTask: Task<Void, Never>?
    private var authAutoDismissTask: Task<Void, Never>?
    private var pendingPostLoginAction: (() -> Void)?

    init() {
        let (initYear, initTerm) = ScheduleAndExportUtils.getCurrentAcademicSemester()
        let savedYear = UserDefaults.standard.integer(forKey: "ecut_selected_year")
        let savedTerm = UserDefaults.standard.integer(forKey: "ecut_selected_term")
        let effectiveYear = savedYear > 2000 ? savedYear : initYear
        let effectiveTerm = (savedTerm == 1 || savedTerm == 2) ? savedTerm : initTerm

        self.selectedYear = effectiveYear
        self.selectedTerm = effectiveTerm

        let semKey = "ecut_first_monday_\(effectiveYear)_\(effectiveTerm)"
        let savedMonday = UserDefaults.standard.string(forKey: semKey)
        let firstMon = (savedMonday?.isEmpty == false)
            ? savedMonday!
            : ScheduleAndExportUtils.firstMonday(year: effectiveYear, term: effectiveTerm)
        self.firstMondayDateStr = firstMon

        let savedTotalWeeks = UserDefaults.standard.integer(forKey: "ecut_total_weeks")
        let totWeeks = savedTotalWeeks >= 10 ? savedTotalWeeks : 18
        self.totalWeeks = totWeeks

        let status = ScheduleAndExportUtils.getWeekStatus(firstMondayStr: firstMon, totalWeeks: totWeeks)
        self.selectedWeek = status.week
        self.emptyWeek = status.week
        self.emptyDay = ScheduleAndExportUtils.todayDayIndex() + 1

        if UserDefaults.standard.object(forKey: "ecut_show_weekend") != nil {
            self.showWeekend = UserDefaults.standard.bool(forKey: "ecut_show_weekend")
        }
        let savedScale = UserDefaults.standard.double(forKey: "ecut_font_scale")
        if savedScale >= 0.8 { self.scheduleFontScale = savedScale }
        if let vm = UserDefaults.standard.string(forKey: "ecut_schedule_view_mode") {
            self.scheduleViewMode = vm
        }

        self.preClassNotifyEnabled = UserDefaults.standard.bool(forKey: "ecut_preclass_notify")
        let savedLead = UserDefaults.standard.integer(forKey: "ecut_preclass_lead_mins")
        if savedLead > 0 { self.preClassLeadMinutes = savedLead }

        if let rawMode = UserDefaults.standard.string(forKey: "ecut_network_detect_mode"),
           let mode = NetworkDetectMode(rawValue: rawMode) {
            self.networkDetectMode = mode
        }
        switch self.networkDetectMode {
        case .manualCampus: self.networkRoute = .campusEhall
        case .manualVpn: self.networkRoute = .atrustWebVpn
        case .auto:
            // Auto mode always probes cleanly on cold launch; top-bar switches in-session are NOT persisted
            self.networkRoute = .campusEhall
        }
        self.autoLoginEnabled = UserDefaults.standard.bool(forKey: "ecut_auto_login_enabled")
        self.studentName = UserDefaults.standard.string(forKey: "ecut_student_name") ?? ""
        self.webEngine.studentDisplayName = self.studentName
        self.savedCredentials = credentialStore.load()
        self.academicProgress = LocalAcademicProgressStore.load()
        self.currentWebUrl = networkRoute.portalUrl

        if self.autoLoginEnabled && self.savedCredentials.rememberEnabled
            && !self.savedCredentials.username.isEmpty && !self.savedCredentials.password.isEmpty {
            self.pendingStartupAutoLogin = true
        }

        bindWebEngineCallbacks()
        startNetworkMonitoring()
        loadCloudSyncState()
    }

    private var didRunSyncMetadataBackfill = false

    func attachModelContext(_ context: ModelContext) {
        self.modelContext = context
        if !didRunSyncMetadataBackfill {
            didRunSyncMetadataBackfill = true
            _ = EcutTheme.loadCourseColorOverrides()
            _ = DeviceIdentityStore.deviceId
            backfillSyncMetadataAndPurgeExpiredTombstones(context: context)
            if cloudSyncEnabled && !cloudSyncSecret.isEmpty {
                Task { [weak self] in
                    await self?.syncCloudNow(silent: true)
                }
            }
        }
    }

    private func backfillSyncMetadataAndPurgeExpiredTombstones(context: ModelContext) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let expiryCutoff = nowMs - 60 * 86_400_000
        let localDevId = DeviceIdentityStore.deviceId
        var changed = false

        if let courses = try? context.fetch(FetchDescriptor<CourseEntity>()) {
            for c in courses {
                if let deleted = c.deletedAtMillis, deleted < expiryCutoff {
                    context.delete(c)
                    changed = true
                    continue
                }
                if c.syncId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    c.syncId = UUID().uuidString.lowercased()
                    changed = true
                }
                if c.updatedAtMillis <= 0 {
                    c.updatedAtMillis = nowMs
                    changed = true
                }
                if c.updatedByDeviceId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    c.updatedByDeviceId = localDevId
                    changed = true
                }
            }
        }

        if let reminders = try? context.fetch(FetchDescriptor<CourseReminderEntity>()) {
            for rem in reminders {
                if let deleted = rem.deletedAtMillis, deleted < expiryCutoff {
                    NotificationScheduler.cancelReminder(rem)
                    context.delete(rem)
                    changed = true
                    continue
                }
                var remBackfilled = false
                if rem.syncId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    rem.syncId = UUID().uuidString.lowercased()
                    remBackfilled = true
                    changed = true
                }
                if rem.updatedAtMillis <= 0 {
                    rem.updatedAtMillis = rem.createdAt > 0 ? rem.createdAt : nowMs
                    changed = true
                }
                if rem.updatedByDeviceId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    rem.updatedByDeviceId = localDevId
                    changed = true
                }
                if remBackfilled && !rem.isDone && rem.deletedAtMillis == nil {
                    NotificationScheduler.scheduleReminder(rem)
                }
            }
        }

        if changed {
            try? context.save()
        }
    }

    // MARK: - Network Probing

    private var hasCompletedInitialProbe = false
    private var hasManualSessionRouteOverride = false

    func startNetworkMonitoring() {
        networkDetector.startMonitoring {}
        Task { await refreshNetworkDetection() }
    }

    func setNetworkDetectMode(_ mode: NetworkDetectMode) {
        networkDetectMode = mode
        hasManualSessionRouteOverride = false
        UserDefaults.standard.set(mode.rawValue, forKey: "ecut_network_detect_mode")
        Task { await refreshNetworkDetection() }
    }

    func switchNetworkRouteForSession(_ route: NetworkRoute) {
        hasManualSessionRouteOverride = true
        guard networkRoute != route || !webEngine.isSessionLiveVerified else {
            showToast("当前已在\(route.shortLabel)通道")
            return
        }
        networkRoute = route
        networkProbeDetail = "本次会话已切换至\(route.label)（不记忆）"
        hasCompletedInitialProbe = true

        let baseMismatch: Bool = {
            if let base = webEngine.detectedJwglxtBase {
                return base.lowercased().contains("atrust") != (route == .atrustWebVpn)
            }
            return webEngine.isSessionLiveVerified || sessionState != .notLoggedIn
        }()

        if baseMismatch {
            webEngine.logoutAndClearSession { [weak self] in
                guard let self else { return }
                self.sessionState = .notLoggedIn
                self.hasAutoSyncedCurrentLogin = false
                if self.autoLoginEnabled && self.hasSavedCredentials() && !self.suppressAutoLoginThisSession {
                    self.startBackgroundAutoLogin()
                }
            }
        } else if autoLoginEnabled && hasSavedCredentials() && !suppressAutoLoginThisSession && !webEngine.isSessionLiveVerified {
            startBackgroundAutoLogin()
        }
        showToast("本次已切换至\(route.shortLabel)（不记忆）")
    }

    func refreshNetworkDetection() async {
        switch networkDetectMode {
        case .manualCampus:
            networkRoute = .campusEhall
            networkProbeDetail = "手动模式：强制校内直连"
        case .manualVpn:
            networkRoute = .atrustWebVpn
            networkProbeDetail = "手动模式：强制校外 aTrust WebVPN"
        case .auto:
            guard !isProbingNetwork else { return }
            isProbingNetwork = true
            let result = await networkDetector.probeNetworkRoute()
            isProbingNetwork = false
            if !hasManualSessionRouteOverride {
                networkRoute = result.route
                networkProbeDetail = result.detail
            }
            hasCompletedInitialProbe = true
        }
        if pendingStartupAutoLogin {
            pendingStartupAutoLogin = false
            maybeStartAutoLoginOnLaunch()
        }
    }

    func switchToAdjacentSemester(direction: Int) {
        let nextY: Int
        let nextT: Int
        if direction < 0 {
            if selectedTerm == 2 {
                nextY = selectedYear
                nextT = 1
            } else {
                nextY = selectedYear - 1
                nextT = 2
            }
        } else {
            if selectedTerm == 1 {
                nextY = selectedYear
                nextT = 2
            } else {
                nextY = selectedYear + 1
                nextT = 1
            }
        }
        updateSemester(year: nextY, term: nextT)
        selectedWeek = direction < 0 ? totalWeeks : 1
        selectedDayIdx = direction < 0 ? 6 : 0
        showToast("已切换至 \(nextY)-\(nextY + 1) 第 \(nextT) 学期")
    }

    // MARK: - Schedule Config & Apple Calendar

    func updateSemester(year: Int, term: Int) {
        selectedYear = year
        selectedTerm = term
        UserDefaults.standard.set(year, forKey: "ecut_selected_year")
        UserDefaults.standard.set(term, forKey: "ecut_selected_term")
        let key = "ecut_first_monday_\(year)_\(term)"
        let savedMon = UserDefaults.standard.string(forKey: key)
        firstMondayDateStr = (savedMon?.isEmpty == false)
            ? savedMon!
            : ScheduleAndExportUtils.firstMonday(year: year, term: term)
        let status = ScheduleAndExportUtils.getWeekStatus(firstMondayStr: firstMondayDateStr, totalWeeks: totalWeeks)
        selectedWeek = status.week
    }

    func updateFirstMonday(_ date: Date) {
        let formatted = ScheduleAndExportUtils.formatYMD(date)
        firstMondayDateStr = formatted
        UserDefaults.standard.set(formatted, forKey: "ecut_first_monday_\(selectedYear)_\(selectedTerm)")
        let status = ScheduleAndExportUtils.getWeekStatus(firstMondayStr: formatted, totalWeeks: totalWeeks)
        selectedWeek = status.week
        reschedulePreClassNotificationsIfNeeded()
        markSyncDirty(.prefs)
    }

    func updateTotalWeeks(_ weeks: Int) {
        let clamped = min(max(weeks, 10), 26)
        totalWeeks = clamped
        UserDefaults.standard.set(clamped, forKey: "ecut_total_weeks")
        if selectedWeek > clamped { selectedWeek = clamped }
        markSyncDirty(.prefs)
    }

    func setShowWeekend(_ show: Bool) {
        showWeekend = show
        UserDefaults.standard.set(show, forKey: "ecut_show_weekend")
        markSyncDirty(.prefs)
    }

    func setScheduleFontScale(_ scale: Double) {
        scheduleFontScale = min(max(scale, 0.85), 1.35)
        UserDefaults.standard.set(scheduleFontScale, forKey: "ecut_font_scale")
    }

    func setScheduleViewMode(_ mode: String) {
        scheduleViewMode = mode
        UserDefaults.standard.set(mode, forKey: "ecut_schedule_view_mode")
    }

    func jumpToCurrentWeekAndToday() {
        let (curY, curT) = ScheduleAndExportUtils.getCurrentAcademicSemester()
        if selectedYear != curY || selectedTerm != curT {
            updateSemester(year: curY, term: curT)
        }
        let status = ScheduleAndExportUtils.getWeekStatus(firstMondayStr: firstMondayDateStr, totalWeeks: totalWeeks)
        selectedWeek = status.week
        selectedDayIdx = ScheduleAndExportUtils.todayDayIndex()
        showToast("已定位至第 \(status.week) 周")
    }

    func generateScheduleICSForAppleCalendar(courses: [CourseEntity], alarmMinutes: Int?) -> URL? {
        guard !courses.isEmpty else {
            showToast("当前学期暂无课程可导入日历")
            return nil
        }
        guard let url = ScheduleAndExportUtils.exportScheduleToICS(
            courses: courses,
            year: selectedYear,
            term: selectedTerm,
            firstMondayStr: firstMondayDateStr,
            alarmMinutesBefore: alarmMinutes
        ) else {
            showToast("生成 ICS 日历文件失败")
            return nil
        }
        return url
    }

    func importScheduleFromURL(_ url: URL) {
        if let pkg = ScheduleAndExportUtils.parseJSONBackupFile(
            at: url,
            defaultYear: selectedYear,
            defaultTerm: selectedTerm
        ) {
            incomingJSONImport = pkg
        } else {
            showToast("无法从该 JSON 文件中解析到有效课程备份")
        }
    }

    func commitExternalJSONImport(
        _ package: ExternalJSONImportPackage,
        targetYear: Int,
        targetTerm: Int,
        replaceExisting: Bool
    ) -> (added: Int, skipped: Int) {
        guard let context = modelContext else { return (0, 0) }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let desc = FetchDescriptor<CourseEntity>(predicate: #Predicate { $0.year == targetYear && $0.term == targetTerm })
        let existingAll = (try? context.fetch(desc)) ?? []

        var existingKeys = Set<String>()
        if replaceExisting {
            for old in existingAll {
                if old.isManual {
                    if old.deletedAtMillis == nil {
                        old.deletedAtMillis = nowMs
                        old.updatedAtMillis = nowMs
                        old.updatedByDeviceId = DeviceIdentityStore.deviceId
                    }
                } else {
                    context.delete(old)
                }
            }
        } else {
            for old in existingAll where old.deletedAtMillis == nil {
                existingKeys.insert(ScheduleAndExportUtils.courseDedupeKey(for: old))
            }
        }

        var maxWeekFound = totalWeeks
        var added = 0
        var skipped = 0
        for c in package.courses {
            let copy = CourseEntity(
                year: targetYear,
                term: targetTerm,
                name: c.name,
                teacher: c.teacher,
                position: c.position,
                day: c.day,
                sectionsCsv: c.sectionsCsv,
                weeksCsv: c.weeksCsv,
                weekType: c.weekType,
                originalWeeks: c.originalWeeks,
                isManual: c.isManual,
                syncId: c.syncId,
                updatedAtMillis: nowMs,
                deletedAtMillis: nil,
                updatedByDeviceId: c.updatedByDeviceId
            )
            if !replaceExisting {
                let dKey = ScheduleAndExportUtils.courseDedupeKey(for: copy)
                if existingKeys.contains(dKey) {
                    skipped += 1
                    continue
                }
                existingKeys.insert(dKey)
            }
            if let mx = copy.weeks.max(), mx > maxWeekFound {
                maxWeekFound = mx
            }
            context.insert(copy)
            added += 1
        }
        if maxWeekFound > totalWeeks {
            updateTotalWeeks(min(maxWeekFound, 26))
        }
        if targetYear != selectedYear || targetTerm != selectedTerm {
            updateSemester(year: targetYear, term: targetTerm)
        }
        try? context.save()
        reschedulePreClassNotificationsIfNeeded()
        if added > 0 || replaceExisting {
            markSyncDirty(.manualCourses)
            markSyncDirty(.eduSnapshot)
        }
        return (added, skipped)
    }

    func handleIncomingFileURL(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        let accessed = url.startAccessingSecurityScopedResource()
        let headSnippet: String = {
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { return "" }
            return String(data: data.prefix(256), encoding: .utf8) ?? ""
        }()

        let trimmedHead = headSnippet.trimmingCharacters(in: .whitespacesAndNewlines)
        let looksLikeICS = ext == "ics"
            || headSnippet.uppercased().contains("BEGIN:VCALENDAR")
            || headSnippet.uppercased().contains("BEGIN:VEVENT")
        let looksLikeJSON = ext == "json"
            || trimmedHead.hasPrefix("{")
            || trimmedHead.hasPrefix("[")

        if looksLikeICS {
            if let pkg = ScheduleAndExportUtils.parseICSFile(at: url) {
                incomingICSImport = pkg
            } else {
                showToast("无法从该 ICS 文件中解析出有效日程")
            }
        } else if looksLikeJSON {
            if let pkg = ScheduleAndExportUtils.parseJSONBackupFile(
                at: url,
                defaultYear: selectedYear,
                defaultTerm: selectedTerm
            ) {
                incomingJSONImport = pkg
            } else {
                showToast("未能识别该 JSON 文件中的课程备份数据")
            }
        } else {
            showToast("不支持的文件格式：\(url.lastPathComponent)")
        }
    }

    func importExternalICSEventsToTimetable(_ events: [ParsedICSEvent]) -> (added: Int, skipped: Int) {
        guard let context = modelContext else { return (0, 0) }
        let scanMaxWeeks = max(totalWeeks, 24)
        let courses = ScheduleAndExportUtils.convertICSEventsToCourses(
            events,
            defaultYear: selectedYear,
            defaultTerm: selectedTerm,
            firstMondayStr: firstMondayDateStr,
            totalWeeks: scanMaxWeeks
        )
        guard !courses.isEmpty else { return (0, 0) }

        let yr = selectedYear
        let tm = selectedTerm
        let desc = FetchDescriptor<CourseEntity>(predicate: #Predicate { $0.year == yr && $0.term == tm })
        var existingKeys = Set(
            ((try? context.fetch(desc)) ?? [])
                .filter { $0.deletedAtMillis == nil }
                .map { ScheduleAndExportUtils.courseDedupeKey(for: $0) }
        )

        var added = 0
        var skipped = 0
        var maxFoundWeek = totalWeeks
        for c in courses {
            let dKey = ScheduleAndExportUtils.courseDedupeKey(for: c)
            if existingKeys.contains(dKey) {
                skipped += 1
                continue
            }
            existingKeys.insert(dKey)
            if let mx = c.weeks.max(), mx > maxFoundWeek {
                maxFoundWeek = mx
            }
            context.insert(c)
            added += 1
        }
        if added > 0 {
            if maxFoundWeek > totalWeeks {
                updateTotalWeeks(min(maxFoundWeek, 26))
            }
            try? context.save()
            reschedulePreClassNotificationsIfNeeded()
            if added > 0 {
                markSyncDirty(.manualCourses)
            }
        }
        return (added, skipped)
    }

    func togglePreClassNotify(_ enabled: Bool) {
        Task {
            if enabled {
                let ok = await NotificationScheduler.requestAuthorization()
                if !ok {
                    showToast("请先在系统设置中开启通知权限")
                    return
                }
            }
            preClassNotifyEnabled = enabled
            UserDefaults.standard.set(enabled, forKey: "ecut_preclass_notify")
            if enabled {
                reschedulePreClassNotificationsIfNeeded()
                showToast("已开启课前 \(preClassLeadMinutes) 分钟提醒")
            } else {
                NotificationScheduler.clearPreClassNotifications()
                showToast("已关闭课前自动提醒")
            }
            markSyncDirty(.prefs)
        }
    }

    func setPreClassLeadMinutes(_ mins: Int) {
        preClassLeadMinutes = mins
        UserDefaults.standard.set(mins, forKey: "ecut_preclass_lead_mins")
        reschedulePreClassNotificationsIfNeeded()
        markSyncDirty(.prefs)
    }

    func reschedulePreClassNotificationsIfNeeded() {
        guard preClassNotifyEnabled, let context = modelContext else { return }
        let yr = selectedYear
        let tm = selectedTerm
        let desc = FetchDescriptor<CourseEntity>(predicate: #Predicate { $0.year == yr && $0.term == tm })
        if let courses = try? context.fetch(desc) {
            let active = courses.filter { $0.deletedAtMillis == nil }
            NotificationScheduler.rescheduleUpcomingClasses(
                courses: active,
                firstMondayStr: firstMondayDateStr,
                totalWeeks: totalWeeks,
                leadMinutes: preClassLeadMinutes
            )
        }
    }

    // MARK: - Auth & Sync Actions

    var hasLiveJwglxtSession: Bool {
        webEngine.isSessionLiveVerified
    }

    func hasSavedCredentials() -> Bool {
        savedCredentials.rememberEnabled
            && !savedCredentials.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !savedCredentials.password.isEmpty
    }

    private func maybeStartAutoLoginOnLaunch() {
        guard autoLoginEnabled,
              !suppressAutoLoginThisSession,
              hasSavedCredentials(),
              !webEngine.isSessionLiveVerified,
              !isAutoLoggingIn else { return }
        startBackgroundAutoLogin()
    }

    func startBackgroundAutoLogin() {
        pendingStartupAutoLogin = false
        guard hasSavedCredentials() else {
            openLoginPortal()
            return
        }
        suppressAutoLoginThisSession = false
        autoLoginAttemptedKeys.removeAll()
        autoLoginNavRetryCount = 0
        autoLoginTimeoutTask?.cancel()
        hasAutoSyncedCurrentLogin = false
        isAutoLoggingIn = true
        authBannerText = "已选定\(networkRoute.shortLabel)，正在静默自动登录…"
        webEngine.loadPortal(route: networkRoute)

        autoLoginTimeoutTask = Task { @MainActor [weak self] in
            // First mid-flight check: nudge late-rendered aTrust/CAS SPA login or app_center jump
            try? await Task.sleep(for: .seconds(4.2))
            guard let self else { return }
            if self.isAutoLoggingIn && !self.webEngine.isSessionLiveVerified {
                if self.sessionState == .portalLoggedIn {
                    self.webEngine.nudgeAtrustOrLoginIfStuck(
                        username: self.savedCredentials.username,
                        password: self.savedCredentials.password,
                        route: self.networkRoute,
                        isBackgroundAuto: !self.showAuthSheet
                    )
                } else if self.sessionState == .notLoggedIn {
                    self.webEngine.nudgeAtrustOrLoginIfStuck(
                        username: self.savedCredentials.username,
                        password: self.savedCredentials.password,
                        route: self.networkRoute,
                        isBackgroundAuto: !self.showAuthSheet
                    )
                }
            }

            // Second mid-flight check: if still on eHall/aTrust portal intermediate page, directly advance via SSO
            try? await Task.sleep(for: .seconds(4.3))
            if self.isAutoLoggingIn && self.sessionState == .portalLoggedIn && !self.webEngine.isSessionLiveVerified {
                let cur = self.webEngine.currentLoadedUrl.lowercased()
                if cur.contains("app_center") || cur.contains("/portal/") || cur.contains("ehall") || cur.contains("atrust") {
                    self.webEngine.enterJwglxtViaSso(route: self.networkRoute)
                }
            }

            try? await Task.sleep(for: .seconds(17.5))
            if self.isAutoLoggingIn && !self.webEngine.isSessionLiveVerified {
                self.isAutoLoggingIn = false
                self.resetInFlightFeatureSpinners()
                self.pendingPostLoginAction = nil
                self.authBannerText = "自动登录超时，请手动确认或检查验证码"
                self.showToast("自动登录超时，可点顶部「登录教务」查看")
            }
        }
    }

    func runWithLiveJwglxt(_ action: @escaping () -> Void) {
        if webEngine.isSessionLiveVerified {
            action()
            return
        }
        pendingPostLoginAction = action
        if autoLoginEnabled && hasSavedCredentials() && !suppressAutoLoginThisSession {
            if !isAutoLoggingIn {
                startBackgroundAutoLogin()
            }
            showToast("正在自动登录教务，完成后自动继续…")
        } else {
            openLoginPortal()
        }
    }

    private func consumeAndRunPendingPostLoginAction() {
        guard let action = pendingPostLoginAction else { return }
        pendingPostLoginAction = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            action()
        }
    }

    private func resetInFlightFeatureSpinners() {
        isQueryingEmptyRooms = false
        isLoadingAcademicProgress = false
        isLoadingSelectable = false
    }

    func openLoginPortal(autoDismissWhenReady: Bool = true) {
        authAutoDismissTask?.cancel()
        shouldAutoDismissAuthOnSync = autoDismissWhenReady
        suppressAutoLoginThisSession = false
        showAuthSheet = true
        if webEngine.isSessionLiveVerified {
            if !webEngine.currentLoadedUrl.lowercased().contains("/jwglxt"), let base = webEngine.detectedJwglxtBase {
                webEngine.loadUrl("\(base)/xtgl/index_initMenu.html")
            }
            if autoDismissWhenReady {
                scheduleAuthAutoDismissIfNeeded(delaySeconds: 1.0, banner: "✅ 已连接正方教务，1 秒后自动收起…")
            } else {
                authBannerText = "已连接正方教务（手动浏览模式）"
            }
        } else {
            authBannerText = (autoLoginEnabled && hasSavedCredentials())
                ? "全自动流程进行中：正在自动登录并同步，完成后 1 秒自动收起…"
                : "请在下方网页完成登录后，将自动进入教务并同步"
            if !isAutoLoggingIn {
                hasAutoSyncedCurrentLogin = false
                autoLoginAttemptedKeys.removeAll()
                if autoLoginEnabled && hasSavedCredentials() {
                    isAutoLoggingIn = true
                }
                webEngine.loadPortal(route: networkRoute)
            }
        }
    }

    func openManualWebBrowser() {
        openLoginPortal(autoDismissWhenReady: !webEngine.isSessionLiveVerified)
    }

    private func scheduleAuthAutoDismissIfNeeded(delaySeconds: Double = 1.0, banner: String = "✅ 全过程自动化完成，1 秒后自动收起…") {
        guard shouldAutoDismissAuthOnSync && showAuthSheet else { return }
        shouldAutoDismissAuthOnSync = false
        authAutoDismissTask?.cancel()
        authBannerText = banner
        authAutoDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delaySeconds))
            guard let self else { return }
            if self.showAuthSheet && self.webEngine.isSessionLiveVerified {
                self.showAuthSheet = false
            }
        }
    }

    func saveCredentials(username: String, password: String, rememberEnabled: Bool, autoLogin: Bool) {
        credentialStore.save(username: username, password: password, rememberEnabled: rememberEnabled)
        savedCredentials = credentialStore.load()
        autoLoginEnabled = rememberEnabled && autoLogin
        UserDefaults.standard.set(autoLoginEnabled, forKey: "ecut_auto_login_enabled")
        suppressAutoLoginThisSession = false
        autoLoginAttemptedKeys.removeAll()
        if autoLoginEnabled && !webEngine.isSessionLiveVerified && hasSavedCredentials() {
            if sessionState == .notLoggedIn {
                webEngine.injectCredentialsToLoginPage(
                    username: savedCredentials.username,
                    password: savedCredentials.password,
                    isBackgroundAuto: !showAuthSheet
                )
            }
        }
    }

    func toggleAutoLogin(_ enabled: Bool) {
        autoLoginEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "ecut_auto_login_enabled")
        if enabled {
            suppressAutoLoginThisSession = false
            maybeStartAutoLoginOnLaunch()
        } else {
            pendingStartupAutoLogin = false
            autoLoginTimeoutTask?.cancel()
            isAutoLoggingIn = false
        }
    }

    func clearSavedCredentials() {
        credentialStore.clear()
        savedCredentials = .empty
        autoLoginEnabled = false
        pendingStartupAutoLogin = false
        UserDefaults.standard.set(false, forKey: "ecut_auto_login_enabled")
        showToast("已清除本地保存的账号密码")
    }

    func logout(clearCreds: Bool = false) {
        pendingStartupAutoLogin = false
        suppressAutoLoginThisSession = true
        autoLoginTimeoutTask?.cancel()
        isAutoLoggingIn = false
        pendingPostLoginAction = nil
        resetInFlightFeatureSpinners()
        stopGrabberMonitoring()
        if clearCreds {
            clearSavedCredentials()
            LocalAcademicProgressStore.clear()
            academicProgress = nil
        }
        webEngine.logoutAndClearSession { [weak self] in
            guard let self else { return }
            self.sessionState = .notLoggedIn
            self.hasAutoSyncedCurrentLogin = false
            self.emptyRoomInitialized = false
            self.syncSummaryText = ""
            self.showToast("已退出教务登录并清理会话")
        }
    }

    func syncSchedule() {
        runWithLiveJwglxt { [weak self] in
            guard let self else { return }
            self.sessionState = .syncing
            _ = self.webEngine.fetchScheduleFromJwglxt(year: self.selectedYear, term: self.selectedTerm, allowAutoDetect: true)
        }
    }

    func syncGrades() {
        runWithLiveJwglxt { [weak self] in
            guard let self else { return }
            self.sessionState = .syncing
            _ = self.webEngine.fetchAllGradesFromJwglxt()
        }
    }

    // MARK: - Empty Classrooms Actions ("Open & Immediate Query")

    func initEmptyClassroomFinderIfNeeded() {
        guard !emptyRoomInitialized else { return }
        if webEngine.isSessionLiveVerified {
            emptyRoomInitialized = true
            selectEmptyRoomPreset("now", triggerQuery: false)
            loadEmptyRoomMeta()
        } else if autoLoginEnabled && hasSavedCredentials() && !suppressAutoLoginThisSession {
            pendingPostLoginAction = { [weak self] in
                self?.initEmptyClassroomFinderIfNeeded()
            }
            if !isAutoLoggingIn {
                startBackgroundAutoLogin()
            }
        }
    }

    func selectEmptyRoomPreset(_ preset: String, triggerQuery: Bool = true) {
        emptyPreset = preset
        let computed = ScheduleAndExportUtils.computeEmptyRoomPreset(
            preset: preset,
            firstMondayStr: firstMondayDateStr,
            totalWeeks: totalWeeks
        )
        emptyWeek = computed.week
        emptyDay = computed.day
        emptySections = computed.sections
        if triggerQuery { queryEmptyRoomsNow() }
    }

    func selectEmptyRoomQuickSections(_ pair: [Int]) {
        emptyPreset = "custom"
        emptySections = pair
        queryEmptyRoomsNow()
    }

    func loadEmptyRoomMeta() {
        runWithLiveJwglxt { [weak self] in
            guard let self else { return }
            self.emptyRoomInitialized = true
            self.isQueryingEmptyRooms = true
            _ = self.webEngine.loadEmptyClassroomMeta()
        }
    }

    func changeEmptyRoomCampus(_ campusId: String) {
        emptyCampusId = campusId
        emptyBuildingId = ""
        webEngine.changeEmptyClassroomCampus(campusId)
    }

    func queryEmptyRoomsNow() {
        guard let meta = emptyRoomMeta else {
            loadEmptyRoomMeta()
            return
        }
        runWithLiveJwglxt { [weak self] in
            guard let self else { return }
            self.isQueryingEmptyRooms = true
            self.emptyRoomStatusText = "正在查询空教室…"
            let xnm = meta.xnm.isEmpty ? String(self.selectedYear) : meta.xnm
            let xqm = meta.xqm.isEmpty ? (self.selectedTerm == 1 ? "3" : "12") : meta.xqm
            _ = self.webEngine.queryEmptyClassrooms(
                xnm: xnm, xqm: xqm, campusId: self.emptyCampusId, buildingId: self.emptyBuildingId,
                categoryId: self.emptyCategoryId, week: self.emptyWeek, dayOfWeek: self.emptyDay,
                sections: self.emptySections, keyword: self.emptyKeyword
            )
        }
    }

    // MARK: - Grabber & Course Selection Actions

    func openGrabberAndRefresh() {
        runWithLiveJwglxt { [weak self] in
            guard let self else { return }
            self.isLoadingSelectable = true
            _ = self.webEngine.openGrabberPage(route: self.networkRoute)
            self.appendGrabLog("正在载入正方自主选课页面…", level: .info)
        }
    }

    func addGrabTarget(code: String, context: ModelContext) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        context.insert(GrabTargetEntity(code: trimmed, priority: 1))
        try? context.save()
        showToast("已加入捡漏队列：\(trimmed)")
    }

    func startGrabberMonitoring(targets: [GrabTargetEntity]) {
        let pending = targets.filter { $0.status == "PENDING" }
        guard !pending.isEmpty else {
            showToast("请先添加待抢目标课程")
            return
        }
        stopGrabberMonitoring()
        isMonitoringGrabber = true
        grabAttempts = 0
        appendGrabLog("启动捡漏监控（每 \(grabIntervalSec) 秒巡检一次）", level: .info)

        let payload = pending.map { ["code": $0.code, "priority": $0.priority] }
        let jsonData = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
        let jsonStr = String(data: jsonData, encoding: .utf8) ?? "[]"

        grabberTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.isMonitoringGrabber else { break }
                self.grabAttempts += 1
                self.webEngine.executeDomGrabStep(targetsJson: jsonStr, autoRefresh: true)
                for rem in stride(from: self.grabIntervalSec, through: 1, by: -1) {
                    guard !Task.isCancelled, self.isMonitoringGrabber else { break }
                    self.grabCountdownSec = rem
                    try? await Task.sleep(for: .seconds(1))
                }
                self.grabCountdownSec = 0
            }
        }
    }

    func stopGrabberMonitoring() {
        isMonitoringGrabber = false
        grabCountdownSec = 0
        grabberTask?.cancel()
        grabberTask = nil
    }

    func appendGrabLog(_ message: String, level: LogLevel, code: String? = nil) {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        let log = TerminalLog(time: fmt.string(from: Date()), message: message, level: level, courseCode: code)
        grabberLogs.insert(log, at: 0)
        if grabberLogs.count > 120 { grabberLogs.removeLast() }
    }

    // MARK: - Pingjiao Actions

    func openPingjiaoAndLoadList() {
        runWithLiveJwglxt { [weak self] in
            guard let self else { return }
            self.pingjiaoStatusText = "正在进入教学评价页面并读取课程…"
            _ = self.webEngine.openPingjiaoPage(route: self.networkRoute)
        }
    }

    func selectPingjiaoCourse(at index: Int) {
        guard pingjiaoList.indices.contains(index) else { return }
        pingjiaoCurrentIndex = index
        webEngine.selectPingjiaoRowInWeb(pingjiaoList[index].id)
    }

    func moveToNextPendingPingjiao() {
        if let nextIdx = pingjiaoList.indices.first(where: { $0 > pingjiaoCurrentIndex && pingjiaoList[$0].isPending })
            ?? pingjiaoList.indices.first(where: { pingjiaoList[$0].isPending }) {
            selectPingjiaoCourse(at: nextIdx)
        } else {
            showToast("当前列表没有更多待评课程")
        }
    }

    // MARK: - Academic Progress & Transcript PDF

    func loadAcademicProgress() {
        runWithLiveJwglxt { [weak self] in
            guard let self else { return }
            self.isLoadingAcademicProgress = true
            self.academicProgressError = nil
            _ = self.webEngine.fetchAcademicProgress()
        }
    }

    func requestTranscriptPdf(isA3: Bool, formatLabel: String? = nil) {
        let label = formatLabel ?? (isA3 ? "中文成绩单(A3)" : "中文成绩单")
        webEngine.studentDisplayName = studentName
        transcriptDebugLogs = ["[启动] 格式=\(label), isA3=\(isA3), live=\(webEngine.isSessionLiveVerified), base=\(webEngine.detectedJwglxtBase ?? "nil")"]
        transcriptPdfState = .loading(formatLabel: label)
        runWithLiveJwglxt { [weak self] in
            guard let self else { return }
            self.transcriptPdfState = .loading(formatLabel: label)
            _ = self.webEngine.fetchOfficialTranscriptPdf(isA3: isA3, formatLabel: label)
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            if toastMessage == message { toastMessage = nil }
        }
    }

    // MARK: - WebEngine Callback Binding

    private func bindWebEngineCallbacks() {
        webEngine.onPageUrlChanged = { [weak self] url, title in
            self?.currentWebUrl = url
            if !title.isEmpty { self?.currentWebTitle = title }
        }

        webEngine.onPortalStageChanged = { [weak self] stage, _, info in
            guard let self else { return }
            self.authBannerText = info
            switch stage {
            case .idle:
                self.sessionState = .notLoggedIn
            case .loginPage:
                self.sessionState = .notLoggedIn
                if !self.isAutoLoggingIn {
                    self.resetInFlightFeatureSpinners()
                }
            case .atrustCenter, .ehallReady:
                self.sessionState = .portalLoggedIn
            case .jwglxtReady:
                if self.sessionState != .syncing { self.sessionState = .liveJwglxt }
            }
        }

        webEngine.onLoginPageReady = { [weak self] pageUrl in
            guard let self else { return }
            guard self.autoLoginEnabled,
                  !self.suppressAutoLoginThisSession,
                  self.hasSavedCredentials() else { return }

            let originKey: String = {
                if let u = URL(string: pageUrl) {
                    let hostPath = "\((u.host ?? "").lowercased())\(u.path.lowercased())"
                    if let frag = u.fragment?.lowercased(), !frag.isEmpty, frag.contains("login") {
                        return "\(hostPath)#\(frag.components(separatedBy: "?").first ?? frag)"
                    }
                    return hostPath
                }
                return pageUrl.components(separatedBy: "?").first?.lowercased() ?? pageUrl.lowercased()
            }()

            if self.autoLoginAttemptedKeys.contains(originKey) || self.autoLoginAttemptedKeys.count >= 4 {
                self.autoLoginTimeoutTask?.cancel()
                self.isAutoLoggingIn = false
                self.shouldAutoDismissAuthOnSync = false
                self.resetInFlightFeatureSpinners()
                self.authBannerText = "自动登录未通过，请确认账号密码或验证码后手动登录"
                self.showAuthSheet = true
                self.showToast("自动登录未通过，请核对学号密码或验证码")
                return
            }

            self.autoLoginAttemptedKeys.insert(originKey)
            self.isAutoLoggingIn = true
            self.webEngine.injectCredentialsToLoginPage(
                username: self.savedCredentials.username,
                password: self.savedCredentials.password,
                isBackgroundAuto: !self.showAuthSheet
            )
        }

        webEngine.onLoginInjectResult = { [weak self] status, detail, isBg in
            guard let self else { return }
            self.authBannerText = detail
            switch status {
            case "CAPTCHA", "LOGIN_ERROR", "ERROR", "NO_FORM":
                self.autoLoginTimeoutTask?.cancel()
                self.isAutoLoggingIn = false
                self.shouldAutoDismissAuthOnSync = false
                self.resetInFlightFeatureSpinners()
                if isBg || !self.showAuthSheet {
                    self.showAuthSheet = true
                }
                self.showToast(detail)
            default:
                break
            }
        }

        webEngine.onNavigationFailed = { [weak self] reason in
            guard let self else { return }
            guard self.isAutoLoggingIn, !self.suppressAutoLoginThisSession, !self.webEngine.isSessionLiveVerified else { return }
            guard self.autoLoginNavRetryCount < 2 else { return }
            self.autoLoginNavRetryCount += 1
            self.authBannerText = "通道连接波动（\(reason)），正在重试自动登录…"
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(0.85))
                guard let self, self.isAutoLoggingIn, !self.webEngine.isSessionLiveVerified else { return }
                self.webEngine.loadPortal(route: self.networkRoute)
            }
        }

        webEngine.onJwglxtReady = { [weak self] base in
            guard let self else { return }
            let wasAutoLogging = self.isAutoLoggingIn
            self.autoLoginTimeoutTask?.cancel()
            self.isAutoLoggingIn = false
            self.autoLoginAttemptedKeys.removeAll()
            UserDefaults.standard.set(base, forKey: "ecut_jwglxt_base")
            if wasAutoLogging {
                self.showToast("已自动登录教务（\(self.networkRoute.shortLabel)）")
            }
            if !self.hasAutoSyncedCurrentLogin {
                self.hasAutoSyncedCurrentLogin = true
                self.sessionState = .syncing
                if self.shouldAutoDismissAuthOnSync && self.showAuthSheet {
                    self.authBannerText = "✅ 已进入正方教务，正在全自动同步课表与成绩（无需操作）…"
                    // Safety net: ensure AuthWebViewSheet auto-closes even if remote sync takes too long
                    self.authAutoDismissTask?.cancel()
                    self.authAutoDismissTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .seconds(4.5))
                        guard let self, self.shouldAutoDismissAuthOnSync, self.showAuthSheet else { return }
                        self.scheduleAuthAutoDismissIfNeeded(delaySeconds: 1.0, banner: "✅ 登录自动化完成，1 秒后自动收起…")
                    }
                }
                _ = self.webEngine.fetchScheduleFromJwglxt(year: self.selectedYear, term: self.selectedTerm, allowAutoDetect: true)
            } else {
                self.sessionState = .liveJwglxt
                self.scheduleAuthAutoDismissIfNeeded(delaySeconds: 1.0)
                self.consumeAndRunPendingPostLoginAction()
            }
        }

        webEngine.onScheduleFetched = { [weak self] jsonStr, year, term in
            guard let self else { return }
            let count = self.parseAndSaveSchedule(jsonStr: jsonStr, year: year, term: term)
            self.updateSemester(year: year, term: term)
            self.reschedulePreClassNotificationsIfNeeded()
            self.syncSummaryText = "已同步 \(year)-\(year + 1) 第\(term)学期 \(count) 条课程"
            self.showToast(self.syncSummaryText)
            if self.shouldAutoDismissAuthOnSync && self.showAuthSheet {
                self.authBannerText = "✅ 课表已同步（\(count)条），正在同步成绩，完成后 1 秒自动收起…"
            }
            _ = self.webEngine.fetchAllGradesFromJwglxt()
        }

        webEngine.onScheduleError = { [weak self] reason in
            guard let self else { return }
            self.sessionState = .liveJwglxt
            self.showToast(reason)
            self.scheduleAuthAutoDismissIfNeeded(delaySeconds: 1.0, banner: "✅ 登录已完成，1 秒后自动收起…")
            self.consumeAndRunPendingPostLoginAction()
        }

        webEngine.onGradesFetched = { [weak self] jsonStr in
            guard let self else { return }
            let count = self.parseAndSaveGrades(jsonStr: jsonStr)
            self.sessionState = .liveJwglxt
            self.showToast("已同步 \(count) 条成绩记录")
            self.scheduleAuthAutoDismissIfNeeded(delaySeconds: 1.0, banner: "✅ 全过程自动化完成（课表与成绩已同步），1 秒后自动收起…")
            self.consumeAndRunPendingPostLoginAction()
        }

        webEngine.onGradesError = { [weak self] reason in
            guard let self else { return }
            self.sessionState = .liveJwglxt
            self.showToast("成绩同步提示: \(reason)")
            self.scheduleAuthAutoDismissIfNeeded(delaySeconds: 1.0, banner: "✅ 登录与课表自动化完成，1 秒后自动收起…")
            self.consumeAndRunPendingPostLoginAction()
        }

        webEngine.onSelectableCoursesFetched = { [weak self] jsonStr in
            self?.isLoadingSelectable = false
            self?.parseSelectableCourses(jsonStr)
        }

        webEngine.onDirectSelectFeedback = { [weak self] msg, _ in
            self?.appendGrabLog(msg, level: .info)
            self?.showToast(msg)
        }

        webEngine.onGrabberEvent = { [weak self] msg, level, code in
            self?.appendGrabLog(msg, level: level, code: code)
        }

        webEngine.onGrabSuccess = { [weak self] code, detail in
            self?.appendGrabLog("🎉 \(code): \(detail)", level: .success, code: code)
            self?.showToast("抢课成功：\(code)")
            self?.stopGrabberMonitoring()
        }

        webEngine.onPingjiaoListFetched = { [weak self] jsonStr in
            self?.parsePingjiaoList(jsonStr)
        }

        webEngine.onPingjiaoFeedback = { [weak self] msg, _ in
            self?.pingjiaoStatusText = msg
            self?.showToast(msg)
        }

        webEngine.onAcademicProgressFetched = { [weak self] jsonStr in
            self?.isLoadingAcademicProgress = false
            self?.academicProgressError = nil
            self?.parseAcademicProgress(jsonStr)
        }

        webEngine.onAcademicProgressError = { [weak self] reason in
            self?.isLoadingAcademicProgress = false
            self?.academicProgressError = reason
            self?.showToast(reason)
        }

        webEngine.onEmptyRoomMetaFetched = { [weak self] jsonStr in
            self?.parseEmptyRoomMeta(jsonStr)
        }

        webEngine.onEmptyRoomBuildingsUpdated = { [weak self] jsonStr in
            self?.parseEmptyRoomBuildings(jsonStr)
        }

        webEngine.onEmptyClassroomsFetched = { [weak self] jsonStr in
            self?.isQueryingEmptyRooms = false
            self?.parseEmptyClassrooms(jsonStr)
        }

        webEngine.onEmptyClassroomsError = { [weak self] reason in
            self?.isQueryingEmptyRooms = false
            self?.emptyRoomStatusText = reason
            self?.showToast(reason)
        }

        webEngine.onTranscriptPdfReady = { [weak self] url, fileName, isA3 in
            self?.transcriptPdfState = .ready(fileURL: url, fileName: fileName, isA3: isA3)
            if self?.showAuthSheet == true {
                self?.showAuthSheet = false
            }
        }

        webEngine.onTranscriptPdfError = { [weak self] msg in
            self?.transcriptPdfState = .error(message: msg)
            self?.showToast(msg)
        }

        webEngine.onTranscriptDebugLog = { [weak self] line in
            guard let self else { return }
            self.transcriptDebugLogs.append(line)
            if self.transcriptDebugLogs.count > 120 {
                self.transcriptDebugLogs.removeFirst()
            }
        }
    }

    // MARK: - JSON Parsers

    private func parseSelectableCourses(_ jsonStr: String) {
        guard let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        selectableTabs = (obj["tabs"] as? [[String: Any]] ?? []).map {
            SelectableTabItem(
                index: $0["index"] as? Int ?? 0,
                name: $0["name"] as? String ?? "",
                isActive: $0["active"] as? Bool ?? false
            )
        }
        selectableCourses = (obj["courses"] as? [[String: Any]] ?? []).map {
            SelectableCourseItem(
                id: $0["id"] as? String ?? "",
                kch: $0["kch"] as? String ?? "",
                name: $0["name"] as? String ?? "",
                teacher: $0["teacher"] as? String ?? "",
                credit: $0["credit"] as? String ?? "",
                timeInfo: $0["timeInfo"] as? String ?? "",
                location: $0["location"] as? String ?? "",
                capacityText: $0["capacity"] as? String ?? "-",
                isSelected: $0["isSelected"] as? Bool ?? false,
                isFull: $0["isFull"] as? Bool ?? false,
                canSelect: $0["canSelect"] as? Bool ?? false
            )
        }
        selectableNotice = obj["notice"] as? String ?? ""
    }

    private func parsePingjiaoList(_ jsonStr: String) {
        guard let data = jsonStr.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
        pingjiaoList = arr.map {
            PingjiaoCourseItem(
                id: $0["id"] as? String ?? "",
                courseName: $0["courseName"] as? String ?? "",
                teacherName: $0["teacherName"] as? String ?? "",
                courseCategory: $0["category"] as? String ?? "",
                status: $0["status"] as? String ?? "未评"
            )
        }
        pingjiaoCurrentIndex = pingjiaoList.firstIndex(where: { $0.isPending }) ?? 0
        pingjiaoStatusText = "已读取 \(pingjiaoList.count) 门课程"
    }

    private func parseAcademicProgress(_ jsonStr: String) {
        guard let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let officialGpa = obj["officialGpa"] as? String ?? ""
        let summaryText = obj["summaryText"] as? String ?? ""
        let rawNodes = obj["nodes"] as? [[String: Any]] ?? []
        var nodes: [CreditRequirementNode] = []
        var totalReq = 0.0, totalEarn = 0.0
        var cTotal = 0, cPassed = 0, cFailed = 0, cUntaken = 0, cInProg = 0

        for n in rawNodes {
            let req = n["req"] as? Double ?? 0
            let earn = n["earn"] as? Double ?? 0
            let parentId = n["parentId"] as? String ?? ""
            let depth = n["depth"] as? Int ?? (parentId.isEmpty ? 0 : 1)
            let rawCourses = n["courses"] as? [[String: Any]] ?? []
            let courses: [PlanCourseItem] = rawCourses.map { c in
                let st = PlanCourseStatus(rawValue: c["status"] as? String ?? "UNTAKEN") ?? .untaken
                cTotal += 1
                switch st {
                case .passed, .replaced: cPassed += 1
                case .failed: cFailed += 1
                case .untaken: cUntaken += 1
                case .inProgress: cInProg += 1
                }
                return PlanCourseItem(
                    courseCode: c["code"] as? String ?? "",
                    courseName: c["name"] as? String ?? "",
                    credit: c["credit"] as? Double ?? 0,
                    nature: c["nature"] as? String ?? "",
                    status: st,
                    score: c["score"] as? String ?? "",
                    gradePoint: c["gp"] as? String ?? "",
                    termLabel: c["term"] as? String ?? ""
                )
            }
            nodes.append(CreditRequirementNode(
                id: n["id"] as? String ?? UUID().uuidString,
                parentId: parentId,
                title: n["title"] as? String ?? "",
                requiredCredits: req,
                earnedCredits: earn,
                passed: n["passed"] as? Bool ?? false,
                depth: depth,
                courses: courses
            ))
        }

        // Prefer top-level requirement nodes with req > 0 (like Android AcademicProgress parsing)
        let rootNodes = nodes.filter { $0.requiredCredits > 0 && ($0.parentId.isEmpty || $0.depth <= 1) }
        if let maxRoot = rootNodes.max(by: { $0.requiredCredits < $1.requiredCredits }), maxRoot.requiredCredits > 100 {
            totalReq = maxRoot.requiredCredits
            totalEarn = maxRoot.earnedCredits
        } else {
            let sumNodes = nodes.filter { $0.parentId.isEmpty || $0.depth == 0 }
            totalReq = sumNodes.reduce(0) { $0 + $1.requiredCredits }
            totalEarn = sumNodes.reduce(0) { $0 + $1.earnedCredits }
        }

        let pTotal = (obj["plannedTotal"] as? Int).flatMap { $0 >= 0 ? $0 : nil } ?? cTotal
        let pPassed = (obj["plannedPassed"] as? Int).flatMap { $0 >= 0 ? $0 : nil } ?? cPassed
        let pFailed = (obj["plannedFailed"] as? Int).flatMap { $0 >= 0 ? $0 : nil } ?? cFailed
        let pUntaken = (obj["plannedUntaken"] as? Int).flatMap { $0 >= 0 ? $0 : nil } ?? cUntaken
        let pInProg = (obj["plannedInProgress"] as? Int).flatMap { $0 >= 0 ? $0 : nil } ?? cInProg

        let snapshot = AcademicProgressSnapshot(
            officialGpa: officialGpa,
            summaryText: summaryText,
            plannedTotal: pTotal,
            plannedPassed: pPassed,
            plannedFailed: pFailed,
            plannedUntaken: pUntaken,
            plannedInProgress: pInProg,
            totalRequiredCredits: totalReq,
            totalEarnedCredits: totalEarn,
            nodes: nodes,
            updatedAtMillis: Int64(Date().timeIntervalSince1970 * 1000)
        )
        academicProgress = snapshot
        LocalAcademicProgressStore.save(snapshot)
    }

    private func parseEmptyRoomMeta(_ jsonStr: String) {
        guard let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            isQueryingEmptyRooms = false
            return
        }
        func mapOpts(_ key: String) -> [EmptyRoomOption] {
            (obj[key] as? [[String: Any]] ?? []).map {
                EmptyRoomOption(value: $0["value"] as? String ?? "", label: $0["label"] as? String ?? "")
            }
        }
        let defCampus = obj["defaultCampusId"] as? String ?? ""
        let campuses = mapOpts("campuses")
        let guanglanId = campuses.first(where: { $0.label.contains("广兰") })?.value
        let preferredCampus = (emptyCampusId.isEmpty ? (guanglanId ?? defCampus) : emptyCampusId)

        emptyRoomMeta = EmptyRoomMeta(
            xnm: obj["xnm"] as? String ?? "",
            xqm: obj["xqm"] as? String ?? "",
            semesterLabel: obj["semesterLabel"] as? String ?? "",
            campuses: campuses,
            buildings: mapOpts("buildings"),
            categories: mapOpts("categories"),
            defaultCampusId: guanglanId ?? defCampus
        )
        emptyCampusId = preferredCampus

        // If Guanglan campus differs from page's default selection, cascade-fetch Guanglan buildings first
        if !preferredCampus.isEmpty && preferredCampus != defCampus {
            webEngine.changeEmptyClassroomCampus(preferredCampus)
        } else {
            queryEmptyRoomsNow()
        }
    }

    private func parseEmptyRoomBuildings(_ jsonStr: String) {
        guard let data = jsonStr.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
        emptyRoomMeta?.buildings = arr.map {
            EmptyRoomOption(value: $0["value"] as? String ?? "", label: $0["label"] as? String ?? "")
        }
        queryEmptyRoomsNow()
    }

    private func parseEmptyClassrooms(_ jsonStr: String) {
        guard let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let items = (obj["items"] as? [[String: Any]]) ?? (obj["rows"] as? [[String: Any]]) ?? []
        emptyClassrooms = items.map {
            EmptyClassroomItem(
                name: $0["cdmc"] as? String ?? $0["cdbh"] as? String ?? "",
                code: $0["cdbh"] as? String ?? "",
                building: $0["lhmc"] as? String ?? $0["jxlmc"] as? String ?? "其他教学楼",
                campus: $0["xqmc"] as? String ?? "",
                category: $0["cdlbmc"] as? String ?? "",
                seats: Int(String(describing: $0["zws"] ?? "")) ?? 0,
                examSeats: Int(String(describing: $0["kszws1"] ?? "")) ?? 0,
                floor: String(describing: $0["lc"] ?? ""),
                department: $0["sydwmc"] as? String ?? ""
            )
        }
        emptyRoomStatusText = "共查到 \(emptyClassrooms.count) 间空闲教室"
    }

    private func parseAndSaveSchedule(jsonStr: String, year: Int, term: Int) -> Int {
        guard let context = modelContext,
              let data = jsonStr.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return 0 }

        if let xsxx = root["xsxx"] as? [String: Any], let xm = xsxx["XM"] as? String, !xm.isEmpty {
            studentName = xm
            webEngine.studentDisplayName = xm
            UserDefaults.standard.set(xm, forKey: "ecut_student_name")
        }

        let kbList = root["kbList"] as? [[String: Any]] ?? []
        let sjkList = root["sjkList"] as? [[String: Any]] ?? []

        let descriptor = FetchDescriptor<CourseEntity>(
            predicate: #Predicate { $0.year == year && $0.term == term && $0.isManual == false }
        )
        if let existing = try? context.fetch(descriptor) {
            for item in existing { context.delete(item) }
        }

        var inserted = 0
        for item in kbList {
            let name = (item["kcmc"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let jcs = item["jcs"] as? String ?? ""
            let zcd = item["zcd"] as? String ?? ""
            let (weeksCsv, weekType) = expandWeeksCsv(zcd)
            context.insert(CourseEntity(
                year: year, term: term, name: name,
                teacher: item["xm"] as? String ?? "",
                position: item["cdmc"] as? String ?? "",
                day: Int(String(describing: item["xqj"] ?? "")),
                sectionsCsv: expandRangeCsv(jcs), weeksCsv: weeksCsv, weekType: weekType,
                originalWeeks: zcd, isManual: false
            ))
            inserted += 1
        }

        for item in sjkList {
            let name = (item["kcmc"] as? String ?? item["sjkcgs"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let zcd = item["qsjsz"] as? String ?? ""
            let (weeksCsv, weekType) = expandWeeksCsv(zcd)
            context.insert(CourseEntity(
                year: year, term: term, name: name,
                teacher: item["jsxm"] as? String ?? item["xm"] as? String ?? "",
                position: "实践环节", day: nil, sectionsCsv: "", weeksCsv: weeksCsv,
                weekType: weekType, originalWeeks: zcd, isManual: false
            ))
            inserted += 1
        }
        try? context.save()
        if inserted > 0 {
            markSyncDirty(.eduSnapshot)
        }
        return inserted
    }

    private func parseAndSaveGrades(jsonStr: String) -> Int {
        guard let context = modelContext,
              let data = jsonStr.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return 0 }
        let items = (root["items"] as? [[String: Any]]) ?? (root["rows"] as? [[String: Any]]) ?? (root["datas"] as? [[String: Any]]) ?? []
        guard !items.isEmpty else { return 0 }

        if let existing = try? context.fetch(FetchDescriptor<GradeEntity>()) {
            for item in existing { context.delete(item) }
        }

        var inserted = 0
        for item in items {
            let name = (item["kcmc"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let xnm = String(describing: item["xnm"] ?? "")
            let xqm = String(describing: item["xqm"] ?? "")
            let termNum = xqm == "12" ? 2 : 1
            let yInt = Int(xnm) ?? 0
            let semKey = "\(xnm)|\(xqm)"
            let semLabel = yInt > 0 ? "\(yInt)-\(yInt + 1) 第\(termNum)学期" : (item["xnmmc"] as? String ?? "未知学期")
            let semSort = yInt * 100 + (Int(xqm) ?? 0)
            let scoreStr = String(describing: item["cj"] ?? "")
            let scoreNum = Double(scoreStr) ?? mapTextScore(scoreStr)
            let credit = Double(String(describing: item["xf"] ?? "")) ?? 0
            let point = Double(String(describing: item["jd"] ?? "")) ?? 0
            let creditPoint = Double(String(describing: item["xfjd"] ?? "")) ?? (credit * point)

            context.insert(GradeEntity(
                semKey: semKey, semLabel: semLabel, semSort: semSort, name: name,
                nature: item["kcxzmc"] as? String ?? "", credit: credit, score: scoreStr,
                scoreNum: scoreNum, point: point, creditPoint: creditPoint,
                kch: item["kch"] as? String ?? "", khfs: item["khfsmc"] as? String ?? ""
            ))
            inserted += 1
        }
        try? context.save()
        if inserted > 0 {
            markSyncDirty(.eduSnapshot)
        }
        return inserted
    }

    private func expandRangeCsv(_ raw: String) -> String {
        let parts = raw.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        if parts.count == 2, parts[0] <= parts[1] {
            return (parts[0]...parts[1]).map(String.init).joined(separator: ",")
        } else if let single = Int(raw.trimmingCharacters(in: .whitespaces)) {
            return String(single)
        }
        return ""
    }

    private func expandWeeksCsv(_ raw: String) -> (String, String) {
        var weekType = "all"
        if raw.contains("单") { weekType = "odd" }
        else if raw.contains("双") { weekType = "even" }
        var result: [Int] = []
        for seg in raw.components(separatedBy: CharacterSet(charactersIn: ",，")) {
            let digitsOnly = seg.replacingOccurrences(of: "[^0-9\\-]", with: "", options: .regularExpression)
            let rangeParts = digitsOnly.split(separator: "-").compactMap { Int($0) }
            if rangeParts.count == 2, rangeParts[0] <= rangeParts[1] {
                for w in rangeParts[0]...rangeParts[1] {
                    if weekType == "odd" && w % 2 == 0 { continue }
                    if weekType == "even" && w % 2 != 0 { continue }
                    result.append(w)
                }
            } else if let w = Int(digitsOnly) {
                result.append(w)
            }
        }
        return (Array(Set(result)).sorted().map(String.init).joined(separator: ","), weekType)
    }

    private func mapTextScore(_ text: String) -> Double {
        switch text.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "优秀", "优": return 95
        case "良好", "良": return 85
        case "中等", "中": return 75
        case "及格", "合格": return 65
        default: return 0
        }
    }

    // MARK: - Cloud Sync (E2EE)

    private func loadCloudSyncState() {
        cloudSyncEnabled = syncStore.isEnabled
        cloudSyncEndpoint = syncStore.endpointUrl
        cloudSyncSecret = syncStore.loadSecret()
        cloudSyncVaultId = cloudSyncSecret.isEmpty ? "" : SyncCrypto.deriveVaultId(secret: cloudSyncSecret)
        refreshCloudSyncStatusLabels()
    }

    private func refreshCloudSyncStatusLabels() {
        let lastMs = syncStore.lastSyncMillis
        if lastMs > 0 {
            let dt = Date(timeIntervalSince1970: Double(lastMs) / 1000.0)
            let fmt = DateFormatter()
            fmt.dateFormat = "MM-dd HH:mm:ss"
            cloudSyncLastSuccessText = fmt.string(from: dt)
        } else {
            cloudSyncLastSuccessText = ""
        }
        if !cloudSyncEnabled || cloudSyncSecret.isEmpty {
            cloudSyncStatusText = "未启用"
        } else if !syncStore.lastSyncStatusText.isEmpty {
            cloudSyncStatusText = syncStore.lastSyncStatusText
        } else {
            cloudSyncStatusText = "已就绪"
        }
    }

    func generateNewSyncSecret() -> String {
        SyncCrypto.generateSyncSecret()
    }

    func enableCloudSync(secret: String, endpoint: String) {
        let normalizedSecret = SyncCrypto.normalizeSecret(secret)
        guard !normalizedSecret.isEmpty else {
            showToast("请输入或生成同步密钥")
            return
        }
        let prevSecret = syncStore.loadSecret()
        if prevSecret != normalizedSecret {
            syncStore.resetSyncCursors()
        }
        syncStore.saveSecret(normalizedSecret)
        syncStore.endpointUrl = endpoint
        syncStore.isEnabled = true

        cloudSyncSecret = normalizedSecret
        cloudSyncEndpoint = syncStore.endpointUrl
        cloudSyncVaultId = SyncCrypto.deriveVaultId(secret: normalizedSecret)
        cloudSyncEnabled = true
        cloudSyncErrorText = nil
        cloudSyncStatusText = "已连接，正在首次同步…"

        Task { [weak self] in
            await self?.syncCloudNow(silent: false)
        }
    }

    func updateCloudSyncEndpoint(_ endpoint: String) {
        syncStore.endpointUrl = endpoint
        cloudSyncEndpoint = syncStore.endpointUrl
        showToast("已更新同步服务器地址")
    }

    func disableCloudSync() {
        autoSyncTask?.cancel()
        syncStore.isEnabled = false
        cloudSyncEnabled = false
        cloudSyncErrorText = nil
        cloudSyncStatusText = "已暂停（保留本地数据）"
        showToast("已关闭云同步")
    }

    func deleteCloudVaultAndDisable() async {
        let secret = SyncCrypto.normalizeSecret(cloudSyncSecret)
        guard !secret.isEmpty else {
            disableCloudSync()
            return
        }
        isCloudSyncing = true
        defer { isCloudSyncing = false }
        do {
            let vaultId = SyncCrypto.deriveVaultId(secret: secret)
            let token = SyncCrypto.deriveAuthToken(secret: secret)
            try await syncClient.deleteVault(endpoint: cloudSyncEndpoint, vaultId: vaultId, authToken: token)
            syncStore.deleteSecret()
            syncStore.resetSyncCursors()
            syncStore.lastSyncMillis = 0
            syncStore.lastSyncStatusText = ""
            syncStore.isEnabled = false
            cloudSyncSecret = ""
            cloudSyncVaultId = ""
            cloudSyncEnabled = false
            cloudSyncErrorText = nil
            refreshCloudSyncStatusLabels()
            showToast("已清空云端保险库并断开同步")
        } catch {
            cloudSyncErrorText = error.localizedDescription
            showToast("清空云端失败：\(error.localizedDescription)")
        }
    }

    func markSyncDirty(_ scope: SyncScope) {
        guard !isApplyingRemoteSync else { return }
        syncStore.setScopeDirty(scope, dirty: true)
        if scope == .prefs {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            UserDefaults.standard.set(Int(truncatingIfNeeded: nowMs), forKey: "ecut_prefs_updated_at_millis")
        }
        guard cloudSyncEnabled, !cloudSyncSecret.isEmpty else { return }
        autoSyncTask?.cancel()
        autoSyncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            await self?.syncCloudNow(silent: true)
        }
    }

    func syncCloudNow(silent: Bool = false) async {
        guard cloudSyncEnabled else { return }
        let secret = SyncCrypto.normalizeSecret(cloudSyncSecret)
        guard !secret.isEmpty, let context = modelContext else { return }
        guard !isCloudSyncing else { return }

        isCloudSyncing = true
        cloudSyncErrorText = nil
        cloudSyncStatusText = "正在同步…"
        defer { isCloudSyncing = false }

        let endpoint = syncStore.endpointUrl
        let vaultId = SyncCrypto.deriveVaultId(secret: secret)
        let authToken = SyncCrypto.deriveAuthToken(secret: secret)
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        do {
            let hasAnyDirty = SyncScope.allCases.contains { syncStore.isScopeDirty($0) }
            let ifNoneMatchMeta: String? = (!hasAnyDirty && syncStore.globalRev > 0)
                ? "\"\(syncStore.globalRev)\""
                : nil

            let metaResult = try await syncClient.fetchMeta(
                endpoint: endpoint,
                vaultId: vaultId,
                authToken: authToken,
                ifNoneMatch: ifNoneMatchMeta
            )

            switch metaResult {
            case .notModified:
                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                syncStore.lastSyncMillis = nowMs
                syncStore.lastSyncStatusText = "已是最新"
                refreshCloudSyncStatusLabels()
                if !silent { showToast("云端已是最新") }
                return

            case .meta(let meta, _):
                if let serverSalt = meta.kdfSalt, !serverSalt.isEmpty {
                    syncStore.kdfSaltBase64 = serverSalt
                } else if syncStore.kdfSaltBase64 == nil || syncStore.kdfSaltBase64?.isEmpty == true {
                    syncStore.kdfSaltBase64 = SyncCrypto.generateRandomSaltBase64()
                }
                guard let activeSalt = syncStore.kdfSaltBase64, !activeSalt.isEmpty else {
                    throw SyncCryptoError.invalidSalt
                }

                var remindersChanged = false
                var coursesOrPrefsChanged = false

                // 1. manual_courses
                if try await syncManualCoursesScope(
                    context: context, meta: meta, endpoint: endpoint,
                    vaultId: vaultId, authToken: authToken, secret: secret,
                    salt: activeSalt, encoder: encoder, decoder: decoder
                ) {
                    coursesOrPrefsChanged = true
                }

                // 2. reminders
                if try await syncRemindersScope(
                    context: context, meta: meta, endpoint: endpoint,
                    vaultId: vaultId, authToken: authToken, secret: secret,
                    salt: activeSalt, encoder: encoder, decoder: decoder
                ) {
                    remindersChanged = true
                }

                // 3. prefs
                if try await syncPrefsScope(
                    meta: meta, endpoint: endpoint,
                    vaultId: vaultId, authToken: authToken, secret: secret,
                    salt: activeSalt, encoder: encoder, decoder: decoder
                ) {
                    coursesOrPrefsChanged = true
                }

                // 4. edu_snapshot
                if try await syncEduSnapshotScope(
                    context: context, meta: meta, endpoint: endpoint,
                    vaultId: vaultId, authToken: authToken, secret: secret,
                    salt: activeSalt, encoder: encoder, decoder: decoder
                ) {
                    coursesOrPrefsChanged = true
                }

                // Refresh globalRev after sync
                if case .meta(let refreshedMeta, _) = try await syncClient.fetchMeta(
                    endpoint: endpoint, vaultId: vaultId, authToken: authToken
                ) {
                    syncStore.globalRev = refreshedMeta.globalRev
                }

                if coursesOrPrefsChanged || remindersChanged {
                    reschedulePreClassNotificationsIfNeeded()
                }

                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                syncStore.lastSyncMillis = nowMs
                syncStore.lastSyncStatusText = "同步成功"
                refreshCloudSyncStatusLabels()
                if !silent { showToast("云端加密同步完成") }
            }
        } catch {
            cloudSyncErrorText = error.localizedDescription
            syncStore.lastSyncStatusText = "同步失败"
            cloudSyncStatusText = "同步失败"
            if !silent {
                showToast("同步失败：\(error.localizedDescription)")
            }
        }
    }

    private func syncManualCoursesScope(
        context: ModelContext,
        meta: SyncMetaResponse,
        endpoint: String,
        vaultId: String,
        authToken: String,
        secret: String,
        salt: String,
        encoder: JSONEncoder,
        decoder: JSONDecoder
    ) async throws -> Bool {
        let scope = SyncScope.manualCourses
        let remoteRev = meta.scopes[scope.rawValue]?.rev ?? 0
        let localRev = syncStore.scopeRev(scope)
        let dirty = syncStore.isScopeDirty(scope)

        let allCourses = (try? context.fetch(FetchDescriptor<CourseEntity>())) ?? []
        let localManual = allCourses.filter { $0.isManual }
        var localDTOs = localManual.map { SyncCourseDTO(from: $0) }
        var appliedLocalChanges = false

        var remoteDTOs: [SyncCourseDTO] = []
        var activeRemoteRev = remoteRev
        var activeSalt = salt

        if remoteRev > localRev {
            if case .envelope(let env, _) = try await syncClient.fetchScope(
                endpoint: endpoint, vaultId: vaultId, authToken: authToken, scope: scope
            ) {
                activeSalt = env.salt
                syncStore.kdfSaltBase64 = env.salt
                let plain = try SyncCrypto.decrypt(envelope: env, secret: secret, vaultId: vaultId, scope: scope)
                let decoded = try decoder.decode(SyncManualCoursesPayload.self, from: plain)
                remoteDTOs = decoded.courses
                let merged = SyncMerger.mergeCourses(local: localDTOs, remote: remoteDTOs)
                if merged != localDTOs {
                    applyMergedCourses(merged, isManual: true, context: context)
                    localDTOs = merged
                    appliedLocalChanges = true
                }
            }
        }

        let needsPush = dirty || (remoteRev == 0 && !localDTOs.isEmpty) || (remoteRev > 0 && localDTOs != remoteDTOs && !remoteDTOs.isEmpty)
        if needsPush {
            var attempt = 0
            while attempt < 3 {
                attempt += 1
                let payloadData = try encoder.encode(SyncManualCoursesPayload(schemaVersion: scope.schemaVersion, courses: localDTOs))
                let env = try SyncCrypto.encrypt(
                    plaintext: payloadData, secret: secret, saltBase64: activeSalt,
                    vaultId: vaultId, scope: scope, schemaVersion: scope.schemaVersion
                )
                switch try await syncClient.putScope(
                    endpoint: endpoint, vaultId: vaultId, authToken: authToken,
                    scope: scope, envelope: env, expectedRev: activeRemoteRev
                ) {
                case .ok(let putResp, _):
                    syncStore.kdfSaltBase64 = putResp.salt
                    syncStore.setScopeRev(scope, rev: putResp.rev)
                    syncStore.setScopeDirty(scope, dirty: false)
                    return appliedLocalChanges
                case .conflict(let latestEnv):
                    activeRemoteRev = latestEnv.currentRev ?? latestEnv.rev ?? activeRemoteRev
                    activeSalt = latestEnv.salt
                    syncStore.kdfSaltBase64 = latestEnv.salt
                    let plain = try SyncCrypto.decrypt(envelope: latestEnv, secret: secret, vaultId: vaultId, scope: scope)
                    let decoded = try decoder.decode(SyncManualCoursesPayload.self, from: plain)
                    let merged = SyncMerger.mergeCourses(local: localDTOs, remote: decoded.courses)
                    if merged != localDTOs {
                        applyMergedCourses(merged, isManual: true, context: context)
                        localDTOs = merged
                        appliedLocalChanges = true
                    }
                }
            }
        } else {
            syncStore.setScopeRev(scope, rev: remoteRev)
            syncStore.setScopeDirty(scope, dirty: false)
        }
        return appliedLocalChanges
    }

    private func syncRemindersScope(
        context: ModelContext,
        meta: SyncMetaResponse,
        endpoint: String,
        vaultId: String,
        authToken: String,
        secret: String,
        salt: String,
        encoder: JSONEncoder,
        decoder: JSONDecoder
    ) async throws -> Bool {
        let scope = SyncScope.reminders
        let remoteRev = meta.scopes[scope.rawValue]?.rev ?? 0
        let localRev = syncStore.scopeRev(scope)
        let dirty = syncStore.isScopeDirty(scope)

        let allReminders = (try? context.fetch(FetchDescriptor<CourseReminderEntity>())) ?? []
        var localDTOs = allReminders.map { SyncReminderDTO(from: $0) }
        var appliedLocalChanges = false

        var remoteDTOs: [SyncReminderDTO] = []
        var activeRemoteRev = remoteRev
        var activeSalt = salt

        if remoteRev > localRev {
            if case .envelope(let env, _) = try await syncClient.fetchScope(
                endpoint: endpoint, vaultId: vaultId, authToken: authToken, scope: scope
            ) {
                activeSalt = env.salt
                syncStore.kdfSaltBase64 = env.salt
                let plain = try SyncCrypto.decrypt(envelope: env, secret: secret, vaultId: vaultId, scope: scope)
                let decoded = try decoder.decode(SyncRemindersPayload.self, from: plain)
                remoteDTOs = decoded.reminders
                let merged = SyncMerger.mergeReminders(local: localDTOs, remote: remoteDTOs)
                if merged != localDTOs {
                    applyMergedReminders(merged, context: context)
                    localDTOs = merged
                    appliedLocalChanges = true
                }
            }
        }

        let needsPush = dirty || (remoteRev == 0 && !localDTOs.isEmpty) || (remoteRev > 0 && localDTOs != remoteDTOs && !remoteDTOs.isEmpty)
        if needsPush {
            var attempt = 0
            while attempt < 3 {
                attempt += 1
                let payloadData = try encoder.encode(SyncRemindersPayload(schemaVersion: scope.schemaVersion, reminders: localDTOs))
                let env = try SyncCrypto.encrypt(
                    plaintext: payloadData, secret: secret, saltBase64: activeSalt,
                    vaultId: vaultId, scope: scope, schemaVersion: scope.schemaVersion
                )
                switch try await syncClient.putScope(
                    endpoint: endpoint, vaultId: vaultId, authToken: authToken,
                    scope: scope, envelope: env, expectedRev: activeRemoteRev
                ) {
                case .ok(let putResp, _):
                    syncStore.kdfSaltBase64 = putResp.salt
                    syncStore.setScopeRev(scope, rev: putResp.rev)
                    syncStore.setScopeDirty(scope, dirty: false)
                    return appliedLocalChanges
                case .conflict(let latestEnv):
                    activeRemoteRev = latestEnv.currentRev ?? latestEnv.rev ?? activeRemoteRev
                    activeSalt = latestEnv.salt
                    syncStore.kdfSaltBase64 = latestEnv.salt
                    let plain = try SyncCrypto.decrypt(envelope: latestEnv, secret: secret, vaultId: vaultId, scope: scope)
                    let decoded = try decoder.decode(SyncRemindersPayload.self, from: plain)
                    let merged = SyncMerger.mergeReminders(local: localDTOs, remote: decoded.reminders)
                    if merged != localDTOs {
                        applyMergedReminders(merged, context: context)
                        localDTOs = merged
                        appliedLocalChanges = true
                    }
                }
            }
        } else {
            syncStore.setScopeRev(scope, rev: remoteRev)
            syncStore.setScopeDirty(scope, dirty: false)
        }
        return appliedLocalChanges
    }

    private func syncPrefsScope(
        meta: SyncMetaResponse,
        endpoint: String,
        vaultId: String,
        authToken: String,
        secret: String,
        salt: String,
        encoder: JSONEncoder,
        decoder: JSONDecoder
    ) async throws -> Bool {
        let scope = SyncScope.prefs
        let remoteRev = meta.scopes[scope.rawValue]?.rev ?? 0
        let localRev = syncStore.scopeRev(scope)
        let dirty = syncStore.isScopeDirty(scope)

        var localPrefs = buildLocalPrefsPayload()
        var appliedLocalChanges = false
        var remotePrefs: SyncPrefsPayload?
        var activeRemoteRev = remoteRev
        var activeSalt = salt

        if remoteRev > localRev {
            if case .envelope(let env, _) = try await syncClient.fetchScope(
                endpoint: endpoint, vaultId: vaultId, authToken: authToken, scope: scope
            ) {
                activeSalt = env.salt
                syncStore.kdfSaltBase64 = env.salt
                let plain = try SyncCrypto.decrypt(envelope: env, secret: secret, vaultId: vaultId, scope: scope)
                let decoded = try decoder.decode(SyncPrefsPayload.self, from: plain)
                remotePrefs = decoded
                let merged = SyncMerger.mergePrefs(local: localPrefs, remote: decoded)
                if merged != localPrefs {
                    applyMergedPrefs(merged)
                    localPrefs = merged
                    appliedLocalChanges = true
                }
            }
        }

        let needsPush = dirty || remoteRev == 0 || (remotePrefs != nil && localPrefs != remotePrefs!)
        if needsPush {
            var attempt = 0
            while attempt < 3 {
                attempt += 1
                let payloadData = try encoder.encode(localPrefs)
                let env = try SyncCrypto.encrypt(
                    plaintext: payloadData, secret: secret, saltBase64: activeSalt,
                    vaultId: vaultId, scope: scope, schemaVersion: scope.schemaVersion
                )
                switch try await syncClient.putScope(
                    endpoint: endpoint, vaultId: vaultId, authToken: authToken,
                    scope: scope, envelope: env, expectedRev: activeRemoteRev
                ) {
                case .ok(let putResp, _):
                    syncStore.kdfSaltBase64 = putResp.salt
                    syncStore.setScopeRev(scope, rev: putResp.rev)
                    syncStore.setScopeDirty(scope, dirty: false)
                    return appliedLocalChanges
                case .conflict(let latestEnv):
                    activeRemoteRev = latestEnv.currentRev ?? latestEnv.rev ?? activeRemoteRev
                    activeSalt = latestEnv.salt
                    syncStore.kdfSaltBase64 = latestEnv.salt
                    let plain = try SyncCrypto.decrypt(envelope: latestEnv, secret: secret, vaultId: vaultId, scope: scope)
                    let decoded = try decoder.decode(SyncPrefsPayload.self, from: plain)
                    let merged = SyncMerger.mergePrefs(local: localPrefs, remote: decoded)
                    if merged != localPrefs {
                        applyMergedPrefs(merged)
                        localPrefs = merged
                        appliedLocalChanges = true
                    }
                }
            }
        } else {
            syncStore.setScopeRev(scope, rev: remoteRev)
            syncStore.setScopeDirty(scope, dirty: false)
        }
        return appliedLocalChanges
    }

    private func syncEduSnapshotScope(
        context: ModelContext,
        meta: SyncMetaResponse,
        endpoint: String,
        vaultId: String,
        authToken: String,
        secret: String,
        salt: String,
        encoder: JSONEncoder,
        decoder: JSONDecoder
    ) async throws -> Bool {
        let scope = SyncScope.eduSnapshot
        let remoteRev = meta.scopes[scope.rawValue]?.rev ?? 0
        let localRev = syncStore.scopeRev(scope)
        let dirty = syncStore.isScopeDirty(scope)

        let allCourses = (try? context.fetch(FetchDescriptor<CourseEntity>())) ?? []
        let officialCourses = allCourses.filter { !$0.isManual }.map { SyncCourseDTO(from: $0) }
        let allGrades = (try? context.fetch(FetchDescriptor<GradeEntity>())) ?? []
        let gradeDTOs = allGrades.map { SyncGradeDTO(from: $0) }

        let maxCourseUpdated = officialCourses.map(\.updatedAtMillis).max() ?? 0
        var localSnapshot = SyncEduSnapshotPayload(
            schemaVersion: scope.schemaVersion,
            updatedAtMillis: maxCourseUpdated,
            updatedByDeviceId: DeviceIdentityStore.deviceId,
            courses: officialCourses,
            grades: gradeDTOs
        )
        var appliedLocalChanges = false
        var remoteSnapshot: SyncEduSnapshotPayload?
        var activeRemoteRev = remoteRev
        var activeSalt = salt

        if remoteRev > localRev {
            if case .envelope(let env, _) = try await syncClient.fetchScope(
                endpoint: endpoint, vaultId: vaultId, authToken: authToken, scope: scope
            ) {
                activeSalt = env.salt
                syncStore.kdfSaltBase64 = env.salt
                let plain = try SyncCrypto.decrypt(envelope: env, secret: secret, vaultId: vaultId, scope: scope)
                let decoded = try decoder.decode(SyncEduSnapshotPayload.self, from: plain)
                remoteSnapshot = decoded
                let merged = SyncMerger.mergeEduSnapshot(local: localSnapshot, remote: decoded)
                if merged != localSnapshot {
                    applyMergedEduSnapshot(merged, context: context)
                    localSnapshot = merged
                    appliedLocalChanges = true
                }
            }
        }

        let hasLocalData = !localSnapshot.courses.isEmpty || !localSnapshot.grades.isEmpty
        let needsPush = dirty || (remoteRev == 0 && hasLocalData) || (remoteSnapshot != nil && localSnapshot != remoteSnapshot!)
        if needsPush {
            var attempt = 0
            while attempt < 3 {
                attempt += 1
                let payloadData = try encoder.encode(localSnapshot)
                let env = try SyncCrypto.encrypt(
                    plaintext: payloadData, secret: secret, saltBase64: activeSalt,
                    vaultId: vaultId, scope: scope, schemaVersion: scope.schemaVersion
                )
                switch try await syncClient.putScope(
                    endpoint: endpoint, vaultId: vaultId, authToken: authToken,
                    scope: scope, envelope: env, expectedRev: activeRemoteRev
                ) {
                case .ok(let putResp, _):
                    syncStore.kdfSaltBase64 = putResp.salt
                    syncStore.setScopeRev(scope, rev: putResp.rev)
                    syncStore.setScopeDirty(scope, dirty: false)
                    return appliedLocalChanges
                case .conflict(let latestEnv):
                    activeRemoteRev = latestEnv.currentRev ?? latestEnv.rev ?? activeRemoteRev
                    activeSalt = latestEnv.salt
                    syncStore.kdfSaltBase64 = latestEnv.salt
                    let plain = try SyncCrypto.decrypt(envelope: latestEnv, secret: secret, vaultId: vaultId, scope: scope)
                    let decoded = try decoder.decode(SyncEduSnapshotPayload.self, from: plain)
                    let merged = SyncMerger.mergeEduSnapshot(local: localSnapshot, remote: decoded)
                    if merged != localSnapshot {
                        applyMergedEduSnapshot(merged, context: context)
                        localSnapshot = merged
                        appliedLocalChanges = true
                    }
                }
            }
        } else {
            syncStore.setScopeRev(scope, rev: remoteRev)
            syncStore.setScopeDirty(scope, dirty: false)
        }
        return appliedLocalChanges
    }

    private func applyMergedCourses(_ merged: [SyncCourseDTO], isManual: Bool, context: ModelContext) {
        isApplyingRemoteSync = true
        defer { isApplyingRemoteSync = false }

        let all = (try? context.fetch(FetchDescriptor<CourseEntity>())) ?? []
        var bySyncId: [String: CourseEntity] = [:]
        for c in all where c.isManual == isManual {
            bySyncId[c.syncId.lowercased()] = c
        }

        for dto in merged {
            let key = dto.syncId.lowercased()
            if let existing = bySyncId[key] {
                existing.year = dto.year
                existing.term = dto.term
                existing.name = dto.name
                existing.teacher = dto.teacher
                existing.position = dto.position
                existing.day = dto.day
                existing.sectionsCsv = dto.sectionsCsv
                existing.weeksCsv = dto.weeksCsv
                existing.weekType = dto.weekType
                existing.originalWeeks = dto.originalWeeks
                existing.isManual = dto.isManual
                existing.updatedAtMillis = dto.updatedAtMillis
                existing.deletedAtMillis = dto.deletedAtMillis
                existing.updatedByDeviceId = dto.updatedByDeviceId
            } else {
                context.insert(dto.toEntity())
            }
        }
        try? context.save()
    }

    private func applyMergedReminders(_ merged: [SyncReminderDTO], context: ModelContext) {
        isApplyingRemoteSync = true
        defer { isApplyingRemoteSync = false }

        let all = (try? context.fetch(FetchDescriptor<CourseReminderEntity>())) ?? []
        var bySyncId: [String: CourseReminderEntity] = [:]
        for r in all {
            bySyncId[r.syncId.lowercased()] = r
        }

        for dto in merged {
            let key = dto.syncId.lowercased()
            let entity: CourseReminderEntity
            if let existing = bySyncId[key] {
                existing.courseName = dto.courseName
                existing.title = dto.title
                existing.note = dto.note
                existing.triggerAtMillis = dto.triggerAtMillis
                existing.leadMinutes = dto.leadMinutes
                existing.isDone = dto.isDone
                existing.createdAt = dto.createdAt
                existing.updatedAtMillis = dto.updatedAtMillis
                existing.deletedAtMillis = dto.deletedAtMillis
                existing.updatedByDeviceId = dto.updatedByDeviceId
                entity = existing
            } else {
                entity = dto.toEntity()
                context.insert(entity)
            }
            if entity.deletedAtMillis != nil || entity.isDone {
                NotificationScheduler.cancelReminder(entity)
            } else {
                NotificationScheduler.scheduleReminder(entity)
            }
        }
        try? context.save()
    }

    private func buildLocalPrefsPayload() -> SyncPrefsPayload {
        let updatedMs = Int64(UserDefaults.standard.integer(forKey: "ecut_prefs_updated_at_millis"))
        var mondays: [String: String] = [:]
        for (k, v) in UserDefaults.standard.dictionaryRepresentation() {
            if k.hasPrefix("ecut_first_monday_"), let s = v as? String, !s.isEmpty {
                let semKey = String(k.dropFirst("ecut_first_monday_".count))
                mondays[semKey] = s
            }
        }
        return SyncPrefsPayload(
            schemaVersion: SyncScope.prefs.schemaVersion,
            updatedAtMillis: updatedMs,
            updatedByDeviceId: DeviceIdentityStore.deviceId,
            courseColorOverrides: EcutTheme.loadCourseColorOverrides(),
            semesterFirstMondays: mondays,
            totalWeeks: totalWeeks,
            showWeekend: showWeekend,
            preClassNotifyEnabled: preClassNotifyEnabled,
            preClassLeadMinutes: preClassLeadMinutes
        )
    }

    private func applyMergedPrefs(_ merged: SyncPrefsPayload) {
        isApplyingRemoteSync = true
        defer { isApplyingRemoteSync = false }

        UserDefaults.standard.set(merged.courseColorOverrides, forKey: "ecut_course_color_overrides")
        for (semKey, dateStr) in merged.semesterFirstMondays {
            UserDefaults.standard.set(dateStr, forKey: "ecut_first_monday_\(semKey)")
        }
        let currentSemKey = "\(selectedYear)_\(selectedTerm)"
        if let updatedMonday = merged.semesterFirstMondays[currentSemKey], !updatedMonday.isEmpty {
            firstMondayDateStr = updatedMonday
        }
        totalWeeks = min(max(merged.totalWeeks, 10), 26)
        UserDefaults.standard.set(totalWeeks, forKey: "ecut_total_weeks")
        showWeekend = merged.showWeekend
        UserDefaults.standard.set(showWeekend, forKey: "ecut_show_weekend")
        preClassNotifyEnabled = merged.preClassNotifyEnabled
        UserDefaults.standard.set(preClassNotifyEnabled, forKey: "ecut_preclass_notify")
        preClassLeadMinutes = merged.preClassLeadMinutes
        UserDefaults.standard.set(preClassLeadMinutes, forKey: "ecut_preclass_lead_mins")
        UserDefaults.standard.set(Int(truncatingIfNeeded: merged.updatedAtMillis), forKey: "ecut_prefs_updated_at_millis")
    }

    private func applyMergedEduSnapshot(_ merged: SyncEduSnapshotPayload, context: ModelContext) {
        applyMergedCourses(merged.courses, isManual: false, context: context)
        isApplyingRemoteSync = true
        defer { isApplyingRemoteSync = false }

        if !merged.grades.isEmpty {
            if let existingGrades = try? context.fetch(FetchDescriptor<GradeEntity>()) {
                for g in existingGrades { context.delete(g) }
            }
            for dto in merged.grades {
                context.insert(dto.toEntity())
            }
            try? context.save()
        }
    }
}
