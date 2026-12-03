import Foundation

// MARK: - Scope Payloads (Decrypted JSON DTOs)

struct SyncCourseDTO: Codable, Equatable {
    let syncId: String
    let year: Int
    let term: Int
    let name: String
    let teacher: String
    let position: String
    let day: Int?
    let sectionsCsv: String
    let weeksCsv: String
    let weekType: String
    let originalWeeks: String
    let isManual: Bool
    let updatedAtMillis: Int64
    let deletedAtMillis: Int64?
    let updatedByDeviceId: String

    init(from entity: CourseEntity) {
        self.syncId = entity.syncId.lowercased()
        self.year = entity.year
        self.term = entity.term
        self.name = entity.name
        self.teacher = entity.teacher
        self.position = entity.position
        self.day = entity.day
        self.sectionsCsv = entity.sectionsCsv
        self.weeksCsv = entity.weeksCsv
        self.weekType = entity.weekType
        self.originalWeeks = entity.originalWeeks
        self.isManual = entity.isManual
        self.updatedAtMillis = entity.updatedAtMillis
        self.deletedAtMillis = entity.deletedAtMillis
        self.updatedByDeviceId = entity.updatedByDeviceId
    }

    init(
        syncId: String,
        year: Int,
        term: Int,
        name: String,
        teacher: String,
        position: String,
        day: Int?,
        sectionsCsv: String,
        weeksCsv: String,
        weekType: String,
        originalWeeks: String,
        isManual: Bool,
        updatedAtMillis: Int64,
        deletedAtMillis: Int64?,
        updatedByDeviceId: String
    ) {
        self.syncId = syncId.lowercased()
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
        self.updatedAtMillis = updatedAtMillis
        self.deletedAtMillis = deletedAtMillis
        self.updatedByDeviceId = updatedByDeviceId
    }

    func toEntity() -> CourseEntity {
        CourseEntity(
            year: year,
            term: term,
            name: name,
            teacher: teacher,
            position: position,
            day: day,
            sectionsCsv: sectionsCsv,
            weeksCsv: weeksCsv,
            weekType: weekType,
            originalWeeks: originalWeeks,
            isManual: isManual,
            syncId: syncId,
            updatedAtMillis: updatedAtMillis,
            deletedAtMillis: deletedAtMillis,
            updatedByDeviceId: updatedByDeviceId
        )
    }
}

struct SyncManualCoursesPayload: Codable, Equatable {
    let schemaVersion: Int
    let courses: [SyncCourseDTO]
}

struct SyncReminderDTO: Codable, Equatable {
    let syncId: String
    let courseName: String
    let title: String
    let note: String
    let triggerAtMillis: Int64
    let leadMinutes: Int
    let isDone: Bool
    let createdAt: Int64
    let updatedAtMillis: Int64
    let deletedAtMillis: Int64?
    let updatedByDeviceId: String

    init(from entity: CourseReminderEntity) {
        self.syncId = entity.syncId.lowercased()
        self.courseName = entity.courseName
        self.title = entity.title
        self.note = entity.note
        self.triggerAtMillis = entity.triggerAtMillis
        self.leadMinutes = entity.leadMinutes
        self.isDone = entity.isDone
        self.createdAt = entity.createdAt
        self.updatedAtMillis = entity.updatedAtMillis
        self.deletedAtMillis = entity.deletedAtMillis
        self.updatedByDeviceId = entity.updatedByDeviceId
    }

    init(
        syncId: String,
        courseName: String,
        title: String,
        note: String,
        triggerAtMillis: Int64,
        leadMinutes: Int,
        isDone: Bool,
        createdAt: Int64,
        updatedAtMillis: Int64,
        deletedAtMillis: Int64?,
        updatedByDeviceId: String
    ) {
        self.syncId = syncId.lowercased()
        self.courseName = courseName
        self.title = title
        self.note = note
        self.triggerAtMillis = triggerAtMillis
        self.leadMinutes = leadMinutes
        self.isDone = isDone
        self.createdAt = createdAt
        self.updatedAtMillis = updatedAtMillis
        self.deletedAtMillis = deletedAtMillis
        self.updatedByDeviceId = updatedByDeviceId
    }

    func toEntity() -> CourseReminderEntity {
        CourseReminderEntity(
            courseName: courseName,
            title: title,
            note: note,
            triggerAtMillis: triggerAtMillis,
            leadMinutes: leadMinutes,
            isDone: isDone,
            createdAt: createdAt,
            syncId: syncId,
            updatedAtMillis: updatedAtMillis,
            deletedAtMillis: deletedAtMillis,
            updatedByDeviceId: updatedByDeviceId
        )
    }
}

struct SyncRemindersPayload: Codable, Equatable {
    let schemaVersion: Int
    let reminders: [SyncReminderDTO]
}

struct SyncPrefsPayload: Codable, Equatable {
    let schemaVersion: Int
    let updatedAtMillis: Int64
    let updatedByDeviceId: String
    let courseColorOverrides: [String: Int]
    let semesterFirstMondays: [String: String]
    let totalWeeks: Int
    let showWeekend: Bool
    let preClassNotifyEnabled: Bool
    let preClassLeadMinutes: Int
}

struct SyncGradeDTO: Codable, Equatable {
    let semKey: String
    let semLabel: String
    let semSort: Int
    let name: String
    let pyInitials: String
    let nature: String
    let credit: Double
    let score: String
    let scoreNum: Double
    let point: Double
    let creditPoint: Double
    let kch: String
    let khfs: String

    init(from entity: GradeEntity) {
        self.semKey = entity.semKey
        self.semLabel = entity.semLabel
        self.semSort = entity.semSort
        self.name = entity.name
        self.pyInitials = entity.pyInitials
        self.nature = entity.nature
        self.credit = entity.credit
        self.score = entity.score
        self.scoreNum = entity.scoreNum
        self.point = entity.point
        self.creditPoint = entity.creditPoint
        self.kch = entity.kch
        self.khfs = entity.khfs
    }

    func toEntity() -> GradeEntity {
        GradeEntity(
            semKey: semKey,
            semLabel: semLabel,
            semSort: semSort,
            name: name,
            pyInitials: pyInitials,
            nature: nature,
            credit: credit,
            score: score,
            scoreNum: scoreNum,
            point: point,
            creditPoint: creditPoint,
            kch: kch,
            khfs: khfs
        )
    }
}

struct SyncEduSnapshotPayload: Codable, Equatable {
    let schemaVersion: Int
    let updatedAtMillis: Int64
    let updatedByDeviceId: String
    let courses: [SyncCourseDTO]
    let grades: [SyncGradeDTO]
}

// MARK: - Deterministic LWW + Tie-Breaker Merge

enum SyncMerger {
    /// Tie-breaker: deletedAtMillis != nil > lexicographically larger updatedByDeviceId.
    static func shouldPreferCourse(candidate: SyncCourseDTO, over current: SyncCourseDTO) -> Bool {
        if candidate.updatedAtMillis != current.updatedAtMillis {
            return candidate.updatedAtMillis > current.updatedAtMillis
        }
        let candDeleted = candidate.deletedAtMillis != nil
        let currDeleted = current.deletedAtMillis != nil
        if candDeleted != currDeleted {
            return candDeleted
        }
        return candidate.updatedByDeviceId > current.updatedByDeviceId
    }

    static func mergeCourses(local: [SyncCourseDTO], remote: [SyncCourseDTO]) -> [SyncCourseDTO] {
        var map: [String: SyncCourseDTO] = [:]
        for item in local {
            let key = item.syncId.lowercased()
            if let existing = map[key] {
                if shouldPreferCourse(candidate: item, over: existing) {
                    map[key] = item
                }
            } else {
                map[key] = item
            }
        }
        for item in remote {
            let key = item.syncId.lowercased()
            if let existing = map[key] {
                if shouldPreferCourse(candidate: item, over: existing) {
                    map[key] = item
                }
            } else {
                map[key] = item
            }
        }
        return map.values.sorted { $0.syncId < $1.syncId }
    }

    /// Tie-breaker: deletedAtMillis != nil > isDone == true > lexicographically larger updatedByDeviceId.
    static func shouldPreferReminder(candidate: SyncReminderDTO, over current: SyncReminderDTO) -> Bool {
        if candidate.updatedAtMillis != current.updatedAtMillis {
            return candidate.updatedAtMillis > current.updatedAtMillis
        }
        let candDeleted = candidate.deletedAtMillis != nil
        let currDeleted = current.deletedAtMillis != nil
        if candDeleted != currDeleted {
            return candDeleted
        }
        if candidate.isDone != current.isDone {
            return candidate.isDone
        }
        return candidate.updatedByDeviceId > current.updatedByDeviceId
    }

    static func mergeReminders(local: [SyncReminderDTO], remote: [SyncReminderDTO]) -> [SyncReminderDTO] {
        var map: [String: SyncReminderDTO] = [:]
        for item in local {
            let key = item.syncId.lowercased()
            if let existing = map[key] {
                if shouldPreferReminder(candidate: item, over: existing) {
                    map[key] = item
                }
            } else {
                map[key] = item
            }
        }
        for item in remote {
            let key = item.syncId.lowercased()
            if let existing = map[key] {
                if shouldPreferReminder(candidate: item, over: existing) {
                    map[key] = item
                }
            } else {
                map[key] = item
            }
        }
        return map.values.sorted { $0.syncId < $1.syncId }
    }

    static func mergePrefs(local: SyncPrefsPayload, remote: SyncPrefsPayload) -> SyncPrefsPayload {
        let remoteWins = remote.updatedAtMillis != local.updatedAtMillis
            ? (remote.updatedAtMillis > local.updatedAtMillis)
            : (remote.updatedByDeviceId > local.updatedByDeviceId)

        var mergedColors = local.courseColorOverrides
        for (k, v) in remote.courseColorOverrides {
            if remoteWins || mergedColors[k] == nil {
                mergedColors[k] = v
            }
        }

        var mergedMondays = local.semesterFirstMondays
        for (k, v) in remote.semesterFirstMondays {
            if remoteWins || mergedMondays[k] == nil {
                mergedMondays[k] = v
            }
        }

        let winner = remoteWins ? remote : local
        return SyncPrefsPayload(
            schemaVersion: 1,
            updatedAtMillis: max(local.updatedAtMillis, remote.updatedAtMillis),
            updatedByDeviceId: winner.updatedByDeviceId,
            courseColorOverrides: mergedColors,
            semesterFirstMondays: mergedMondays,
            totalWeeks: winner.totalWeeks,
            showWeekend: winner.showWeekend,
            preClassNotifyEnabled: winner.preClassNotifyEnabled,
            preClassLeadMinutes: winner.preClassLeadMinutes
        )
    }

    static func mergeEduSnapshot(local: SyncEduSnapshotPayload, remote: SyncEduSnapshotPayload) -> SyncEduSnapshotPayload {
        let mergedCourses = mergeCourses(local: local.courses, remote: remote.courses)
        let remoteWins = remote.updatedAtMillis != local.updatedAtMillis
            ? (remote.updatedAtMillis > local.updatedAtMillis)
            : (remote.updatedByDeviceId > local.updatedByDeviceId)

        let mergedGrades: [SyncGradeDTO]
        if remoteWins && !remote.grades.isEmpty {
            mergedGrades = remote.grades
        } else if !local.grades.isEmpty {
            mergedGrades = local.grades
        } else {
            mergedGrades = remote.grades
        }

        return SyncEduSnapshotPayload(
            schemaVersion: 1,
            updatedAtMillis: max(local.updatedAtMillis, remote.updatedAtMillis),
            updatedByDeviceId: (remoteWins ? remote : local).updatedByDeviceId,
            courses: mergedCourses,
            grades: mergedGrades
        )
    }
}

// MARK: - HTTP Sync Client

enum SyncClientError: LocalizedError {
    case invalidUrl
    case unauthorized
    case httpError(Int, String)
    case missingConflictBody

    var errorDescription: String? {
        switch self {
        case .invalidUrl: return "同步服务器地址无效"
        case .unauthorized: return "云端鉴权失败（密钥不匹配）"
        case .httpError(let code, let detail): return "同步服务异常 (HTTP \(code)): \(detail)"
        case .missingConflictBody: return "服务端返回 409 冲突但缺少最新信封"
        }
    }
}

enum SyncMetaResult {
    case notModified
    case meta(SyncMetaResponse, etag: String?)
}

enum SyncScopeGetResult {
    case notModified
    case notFound
    case envelope(SyncEnvelope, etag: String?)
}

enum SyncScopePutResult {
    case ok(SyncPutResponse, etag: String?)
    case conflict(SyncEnvelope)
}

final class SyncClient {
    private let session: URLSession
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 30
            self.session = URLSession(configuration: config)
        }
    }

    func checkHealth(endpoint: String) async throws -> Bool {
        guard let url = URL(string: endpoint + "/health") else { throw SyncClientError.invalidUrl }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return false
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let ok = obj["ok"] as? Bool {
            return ok
        }
        return false
    }

    func fetchMeta(
        endpoint: String,
        vaultId: String,
        authToken: String,
        ifNoneMatch: String? = nil
    ) async throws -> SyncMetaResult {
        guard let url = URL(string: endpoint + "/v1/sync/meta") else { throw SyncClientError.invalidUrl }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        applyAuthHeaders(&req, vaultId: vaultId, authToken: authToken)
        if let etag = ifNoneMatch, !etag.isEmpty {
            req.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw SyncClientError.httpError(-1, "无效响应")
        }
        if http.statusCode == 304 {
            return .notModified
        }
        if http.statusCode == 401 {
            throw SyncClientError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else {
            throw SyncClientError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        let meta = try decoder.decode(SyncMetaResponse.self, from: data)
        return .meta(meta, etag: http.value(forHTTPHeaderField: "ETag"))
    }

    func fetchScope(
        endpoint: String,
        vaultId: String,
        authToken: String,
        scope: SyncScope,
        ifNoneMatch: String? = nil
    ) async throws -> SyncScopeGetResult {
        guard let url = URL(string: endpoint + "/v1/sync/scopes/" + scope.rawValue) else {
            throw SyncClientError.invalidUrl
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        applyAuthHeaders(&req, vaultId: vaultId, authToken: authToken)
        if let etag = ifNoneMatch, !etag.isEmpty {
            req.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw SyncClientError.httpError(-1, "无效响应")
        }
        if http.statusCode == 304 { return .notModified }
        if http.statusCode == 404 { return .notFound }
        if http.statusCode == 401 { throw SyncClientError.unauthorized }
        guard (200..<300).contains(http.statusCode) else {
            throw SyncClientError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        let envelope = try decoder.decode(SyncEnvelope.self, from: data)
        return .envelope(envelope, etag: http.value(forHTTPHeaderField: "ETag"))
    }

    func putScope(
        endpoint: String,
        vaultId: String,
        authToken: String,
        scope: SyncScope,
        envelope: SyncEnvelope,
        expectedRev: Int
    ) async throws -> SyncScopePutResult {
        guard let url = URL(string: endpoint + "/v1/sync/scopes/" + scope.rawValue) else {
            throw SyncClientError.invalidUrl
        }
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        applyAuthHeaders(&req, vaultId: vaultId, authToken: authToken)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("\"\(expectedRev)\"", forHTTPHeaderField: "If-Match")
        req.httpBody = try encoder.encode(envelope)

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw SyncClientError.httpError(-1, "无效响应")
        }
        if http.statusCode == 401 { throw SyncClientError.unauthorized }
        if http.statusCode == 409 {
            guard let latest = try? decoder.decode(SyncEnvelope.self, from: data) else {
                throw SyncClientError.missingConflictBody
            }
            return .conflict(latest)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw SyncClientError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        let putResp = try decoder.decode(SyncPutResponse.self, from: data)
        return .ok(putResp, etag: http.value(forHTTPHeaderField: "ETag"))
    }

    func deleteVault(endpoint: String, vaultId: String, authToken: String) async throws {
        guard let url = URL(string: endpoint + "/v1/sync/vault") else {
            throw SyncClientError.invalidUrl
        }
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        applyAuthHeaders(&req, vaultId: vaultId, authToken: authToken)

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw SyncClientError.httpError(-1, "无效响应")
        }
        if http.statusCode == 401 { throw SyncClientError.unauthorized }
        guard (200..<300).contains(http.statusCode) else {
            throw SyncClientError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
    }

    private func applyAuthHeaders(_ req: inout URLRequest, vaultId: String, authToken: String) {
        req.setValue(vaultId, forHTTPHeaderField: "X-ECUT-Vault-Id")
        req.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
    }
}
