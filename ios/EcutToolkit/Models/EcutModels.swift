import Foundation
import SwiftData

// MARK: - SwiftData Persistent Models

@Model
final class CourseEntity {
    var year: Int
    var term: Int // 1 = 上学期(秋), 2 = 下学期(春)
    var name: String
    var teacher: String
    var position: String
    var day: Int? // 1...7 (周一...周日), nil 表示实践课程
    var sectionsCsv: String
    var weeksCsv: String
    var weekType: String // "all", "odd", "even"
    var originalWeeks: String
    var isManual: Bool
    var syncId: String = ""
    var updatedAtMillis: Int64 = 0
    var deletedAtMillis: Int64? = nil
    var updatedByDeviceId: String = ""

    init(
        year: Int,
        term: Int,
        name: String,
        teacher: String = "",
        position: String = "",
        day: Int? = nil,
        sectionsCsv: String = "",
        weeksCsv: String = "",
        weekType: String = "all",
        originalWeeks: String = "",
        isManual: Bool = false,
        syncId: String = UUID().uuidString.lowercased(),
        updatedAtMillis: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        deletedAtMillis: Int64? = nil,
        updatedByDeviceId: String = DeviceIdentityStore.deviceId
    ) {
        self.year = year
        self.term = term
        self.name = name
        self.teacher = teacher
        self.position = position
        self.day = day
        self.sectionsCsv = sectionsCsv
        self.weeksCsv = weeksCsv
        self.weekType = weekType
        self.originalWeeks = originalWeeks
        self.isManual = isManual
        let cleanSync = syncId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.syncId = cleanSync.isEmpty ? UUID().uuidString.lowercased() : cleanSync.lowercased()
        self.updatedAtMillis = updatedAtMillis > 0 ? updatedAtMillis : Int64(Date().timeIntervalSince1970 * 1000)
        self.deletedAtMillis = deletedAtMillis
        let cleanDev = updatedByDeviceId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.updatedByDeviceId = cleanDev.isEmpty ? DeviceIdentityStore.deviceId : cleanDev.lowercased()
    }

    var sections: [Int] {
        guard !sectionsCsv.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return sectionsCsv
            .split(separator: ",")
            .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            .sorted()
    }

    var weeks: [Int] {
        guard !weeksCsv.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return weeksCsv
            .split(separator: ",")
            .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            .sorted()
    }

    var isPracticeCourse: Bool {
        day == nil || sections.isEmpty
    }

    var cleanName: String {
        name.replacingOccurrences(of: "[★○●◇◆]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@Model
final class CourseReminderEntity {
    var courseName: String
    var title: String
    var note: String
    var triggerAtMillis: Int64
    var leadMinutes: Int
    var isDone: Bool
    var createdAt: Int64
    var syncId: String = ""
    var updatedAtMillis: Int64 = 0
    var deletedAtMillis: Int64? = nil
    var updatedByDeviceId: String = ""

    init(
        courseName: String = "",
        title: String,
        note: String = "",
        triggerAtMillis: Int64,
        leadMinutes: Int = 0,
        isDone: Bool = false,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        syncId: String = UUID().uuidString.lowercased(),
        updatedAtMillis: Int64? = nil,
        deletedAtMillis: Int64? = nil,
        updatedByDeviceId: String = DeviceIdentityStore.deviceId
    ) {
        self.courseName = courseName
        self.title = title
        self.note = note
        self.triggerAtMillis = triggerAtMillis
        self.leadMinutes = leadMinutes
        self.isDone = isDone
        self.createdAt = createdAt
        let cleanSync = syncId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.syncId = cleanSync.isEmpty ? UUID().uuidString.lowercased() : cleanSync.lowercased()
        let fallbackMs = createdAt > 0 ? createdAt : Int64(Date().timeIntervalSince1970 * 1000)
        if let updated = updatedAtMillis, updated > 0 {
            self.updatedAtMillis = updated
        } else {
            self.updatedAtMillis = fallbackMs
        }
        self.deletedAtMillis = deletedAtMillis
        let cleanDev = updatedByDeviceId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.updatedByDeviceId = cleanDev.isEmpty ? DeviceIdentityStore.deviceId : cleanDev.lowercased()
    }
}

enum DeviceIdentityStore {
    private static let deviceIdDefaultsKey = "ecut_sync_device_id"

    static var deviceId: String {
        if let existing = UserDefaults.standard.string(forKey: deviceIdDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !existing.isEmpty {
            return existing
        }
        let fresh = UUID().uuidString.lowercased()
        UserDefaults.standard.set(fresh, forKey: deviceIdDefaultsKey)
        return fresh
    }
}

@Model
final class GradeEntity {
    var semKey: String
    var semLabel: String
    var semSort: Int
    var name: String
    var pyInitials: String
    var nature: String
    var credit: Double
    var score: String
    var scoreNum: Double
    var point: Double
    var creditPoint: Double
    var kch: String
    var khfs: String

    init(
        semKey: String,
        semLabel: String,
        semSort: Int,
        name: String,
        pyInitials: String = "",
        nature: String = "",
        credit: Double = 0,
        score: String = "",
        scoreNum: Double = 0,
        point: Double = 0,
        creditPoint: Double = 0,
        kch: String = "",
        khfs: String = ""
    ) {
        self.semKey = semKey
        self.semLabel = semLabel
        self.semSort = semSort
        self.name = name
        self.pyInitials = pyInitials
        self.nature = nature
        self.credit = credit
        self.score = score
        self.scoreNum = scoreNum
        self.point = point
        self.creditPoint = creditPoint
        self.kch = kch
        self.khfs = khfs
    }

    var isElective: Bool { nature.contains("选") }
    var isFail: Bool { point < 1.0 }

    var natureCategory: GradeNatureCategory {
        if nature.contains("公") || nature.contains("通识选") || nature.contains("校选") || nature.contains("素质选") {
            return .publicElective
        } else if nature.contains("限") {
            return .limited
        } else if nature.contains("任") {
            return .elective
        } else {
            return .required
        }
    }
}

@Model
final class GrabTargetEntity {
    var code: String
    var priority: Int
    var replaceCode: String
    var timeFilterCsv: String
    var teacherFilterCsv: String
    var status: String // PENDING, SELECTED, CONFLICT, FAILED

    init(
        code: String,
        priority: Int = 1,
        replaceCode: String = "",
        timeFilterCsv: String = "",
        teacherFilterCsv: String = "",
        status: String = "PENDING"
    ) {
        self.code = code
        self.priority = priority
        self.replaceCode = replaceCode
        self.timeFilterCsv = timeFilterCsv
        self.teacherFilterCsv = teacherFilterCsv
        self.status = status
    }

    var timeFilters: [String] {
        timeFilterCsv.components(separatedBy: CharacterSet(charactersIn: ",，;；"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var teacherFilters: [String] {
        teacherFilterCsv.components(separatedBy: CharacterSet(charactersIn: ",，;；"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

// MARK: - Domain Enums & Value Types

enum GradeNatureCategory: String, CaseIterable, Identifiable {
    case required = "必修"
    case limited = "限选"
    case elective = "任选"
    case publicElective = "公选"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .required: return "必"
        case .limited: return "限"
        case .elective: return "任"
        case .publicElective: return "公"
        }
    }
}

enum GradeSortKey: String, CaseIterable, Identifiable {
    case score = "成绩"
    case point = "绩点"
    case credit = "学分"
    case creditPoint = "学分绩点"
    case name = "课程名称"

    var id: String { rawValue }
}

struct GradeStats: Equatable {
    let count: Int
    let totalCredit: Double
    let totalCreditPoint: Double
    let avgPoint: String
    let gpa: String
    let arithAvg: String
    let weightedAvg: String
    let failCount: Int

    static let empty = GradeStats(
        count: 0,
        totalCredit: 0,
        totalCreditPoint: 0,
        avgPoint: "0.00",
        gpa: "0.00",
        arithAvg: "0.0",
        weightedAvg: "0.0",
        failCount: 0
    )
}

enum NetworkDetectMode: String, Codable, CaseIterable, Identifiable {
    case auto = "AUTO"
    case manualCampus = "MANUAL_CAMPUS"
    case manualVpn = "MANUAL_VPN"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "自动识别 (探测 172 内网)"
        case .manualCampus: return "强制校内直连"
        case .manualVpn: return "强制校外 VPN"
        }
    }

    var shortLabel: String {
        switch self {
        case .auto: return "自动"
        case .manualCampus: return "校内"
        case .manualVpn: return "VPN"
        }
    }
}

enum NetworkRoute: String, Codable, CaseIterable, Identifiable {
    case campusEhall = "CAMPUS_EHALL"
    case atrustWebVpn = "ATRUST_WEBVPN"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .campusEhall: return "校内网直连 (ehall)"
        case .atrustWebVpn: return "校外 aTrust WebVPN"
        }
    }

    var shortLabel: String {
        switch self {
        case .campusEhall: return "校内"
        case .atrustWebVpn: return "VPN"
        }
    }

    var portalUrl: String {
        switch self {
        case .campusEhall: return "https://ehall.ecut.edu.cn/new/index.html"
        case .atrustWebVpn: return "https://atrust1.ecut.edu.cn/portal/#/app_center"
        }
    }

    var ehallOrigin: String {
        switch self {
        case .campusEhall: return "https://ehall.ecut.edu.cn"
        case .atrustWebVpn: return "https://ehall-ecut-edu-cn-s.atrust.ecut.edu.cn"
        }
    }

    var jwglxtBaseUrl: String {
        switch self {
        case .campusEhall: return "http://172.20.130.13/jwglxt"
        case .atrustWebVpn: return "https://172-20-130-13.atrust.ecut.edu.cn/jwglxt"
        }
    }
}

enum SessionState: Equatable {
    case notLoggedIn
    case portalLoggedIn
    case liveJwglxt
    case syncing

    var label: String {
        switch self {
        case .notLoggedIn: return "未登录教务"
        case .portalLoggedIn: return "已登门户 · 待进教务"
        case .liveJwglxt: return "已连接正方教务"
        case .syncing: return "正在同步教务数据…"
        }
    }

    var shortLabel: String {
        switch self {
        case .notLoggedIn: return "未登录"
        case .portalLoggedIn: return "已登大厅"
        case .liveJwglxt: return "已连教务"
        case .syncing: return "同步中"
        }
    }
}

struct SemesterConfig: Codable, Equatable {
    var year: Int
    var term: Int
    var firstMonday: String // YYYY-MM-DD
    var totalWeeks: Int = 18
    var includeBanner: Bool = true
    var includePrac: Bool = true
}

enum LogLevel: String {
    case info, success, warning, error
}

struct TerminalLog: Identifiable {
    let id = UUID()
    let time: String
    let message: String
    let level: LogLevel
    let courseCode: String?
}

// MARK: - Course Selection & Pingjiao Models

struct SelectableTabItem: Identifiable, Equatable {
    var id: Int { index }
    let index: Int
    let name: String
    let isActive: Bool
}

struct SelectableCourseItem: Identifiable, Equatable {
    let id: String
    let kch: String
    let name: String
    let teacher: String
    let credit: String
    let timeInfo: String
    let location: String
    let capacityText: String
    let isSelected: BooleanLike
    let isFull: BooleanLike
    let canSelect: BooleanLike

    typealias BooleanLike = Bool
}

struct PingjiaoCourseItem: Identifiable, Equatable {
    let id: String
    let courseName: String
    let teacherName: String
    let courseCategory: String
    let status: String // "未评", "已评", "已提交"

    var isPending: Bool {
        status == "未评" || status == "未评完" || status == "未提交" || status == "保存"
    }
}

// MARK: - Academic Progress (N105515)

enum PlanCourseStatus: String, Codable {
    case passed = "PASSED"
    case inProgress = "IN_PROGRESS"
    case untaken = "UNTAKEN"
    case failed = "FAILED"
    case replaced = "REPLACED"

    var label: String {
        switch self {
        case .passed: return "已修"
        case .inProgress: return "在读"
        case .untaken: return "未修"
        case .failed: return "未过"
        case .replaced: return "替代"
        }
    }
}

struct PlanCourseItem: Identifiable, Codable {
    let id: UUID
    let courseCode: String
    let courseName: String
    let credit: Double
    let nature: String
    let status: PlanCourseStatus
    let score: String
    let gradePoint: String
    let termLabel: String

    init(
        id: UUID = UUID(),
        courseCode: String,
        courseName: String,
        credit: Double,
        nature: String,
        status: PlanCourseStatus,
        score: String,
        gradePoint: String,
        termLabel: String
    ) {
        self.id = id
        self.courseCode = courseCode
        self.courseName = courseName
        self.credit = credit
        self.nature = nature
        self.status = status
        self.score = score
        self.gradePoint = gradePoint
        self.termLabel = termLabel
    }
}

struct CreditRequirementNode: Identifiable, Codable {
    let id: String
    let parentId: String
    let title: String
    let requiredCredits: Double
    let earnedCredits: Double
    let passed: BooleanLike
    let depth: Int
    let courses: [PlanCourseItem]

    typealias BooleanLike = Bool

    var progressFraction: Double {
        if requiredCredits <= 0 {
            return (passed || earnedCredits > 0) ? 1.0 : 0.0
        }
        return min(max(earnedCredits / requiredCredits, 0.0), 1.0)
    }
}

struct AcademicProgressSnapshot: Codable {
    let officialGpa: String
    let summaryText: String
    let plannedTotal: Int
    let plannedPassed: Int
    let plannedFailed: Int
    let plannedUntaken: Int
    let plannedInProgress: Int
    let totalRequiredCredits: Double
    let totalEarnedCredits: Double
    let nodes: [CreditRequirementNode]
    var updatedAtMillis: Int64? = nil
}

enum LocalAcademicProgressStore {
    private static var cacheFileURL: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ecut_academic_progress.json")
    }

    static func load() -> AcademicProgressSnapshot? {
        guard let url = cacheFileURL,
              let data = try? Data(contentsOf: url),
              !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(AcademicProgressSnapshot.self, from: data)
    }

    static func save(_ snapshot: AcademicProgressSnapshot) {
        guard let url = cacheFileURL,
              let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func clear() {
        guard let url = cacheFileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

// MARK: - Empty Classroom (N2155)

struct EmptyRoomOption: Identifiable, Hashable {
    var id: String { value }
    let value: String
    let label: String
}

struct EmptyRoomMeta {
    let xnm: String
    let xqm: String
    let semesterLabel: String
    let campuses: [EmptyRoomOption]
    var buildings: [EmptyRoomOption]
    let categories: [EmptyRoomOption]
    let defaultCampusId: String
}

struct EmptyClassroomItem: Identifiable {
    var id: String { "\(code)-\(name)" }
    let name: String
    let code: String
    let building: String
    let campus: String
    let category: String
    let seats: Int
    let examSeats: Int
    let floor: String
    let department: String
}

// MARK: - Official Transcript PDF (N558020)

enum TranscriptPdfState: Equatable {
    case idle
    case loading(formatLabel: String)
    case ready(fileURL: URL, fileName: String, isA3: Bool)
    case error(message: String)
}
