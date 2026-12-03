import EventKit
import Foundation
import UIKit

struct SectionTime: Identifiable {
    var id: Int { section }
    let section: Int
    let startTime: String
    let endTime: String
}

struct WeekStatus {
    let week: Int
    let inRange: BooleanLike
    let raw: Int
    typealias BooleanLike = Bool
}

enum ScheduleAndExportUtils {
    static let sections: [SectionTime] = [
        SectionTime(section: 1, startTime: "08:00", endTime: "08:45"),
        SectionTime(section: 2, startTime: "08:55", endTime: "09:40"),
        SectionTime(section: 3, startTime: "10:00", endTime: "10:45"),
        SectionTime(section: 4, startTime: "10:55", endTime: "11:40"),
        SectionTime(section: 5, startTime: "14:00", endTime: "14:45"),
        SectionTime(section: 6, startTime: "14:55", endTime: "15:40"),
        SectionTime(section: 7, startTime: "16:00", endTime: "16:45"),
        SectionTime(section: 8, startTime: "16:55", endTime: "17:40"),
        SectionTime(section: 9, startTime: "19:00", endTime: "19:45"),
        SectionTime(section: 10, startTime: "19:55", endTime: "20:40"),
        SectionTime(section: 11, startTime: "21:00", endTime: "21:45"),
        SectionTime(section: 12, startTime: "21:55", endTime: "22:40")
    ]

    static let praisePool: [String] = [
        "老师授课认真负责，讲解清晰，重点突出，课堂氛围好，受益匪浅。",
        "教学内容充实，条理清楚，注重启发引导，对学生很有帮助。",
        "老师备课充分，讲课生动，耐心解答疑问，是一位很好的老师。",
        "课程安排合理，讲授深入浅出，能理论联系实际，收获很大。",
        "老师治学严谨，认真负责，课堂互动良好，教学效果显著。"
    ]

    static func getCurrentAcademicSemester(now: Date = Date()) -> (year: Int, term: Int) {
        let cal = Calendar(identifier: .gregorian)
        let y = cal.component(.year, from: now)
        let m = cal.component(.month, from: now)
        if m >= 9 { return (y, 1) }
        if m == 1 { return (y - 1, 1) }
        return (y - 1, 2)
    }

    static func firstMonday(year: Int, term: Int) -> String {
        let targetYear = term == 1 ? year : year + 1
        let targetMonth = term == 1 ? 9 : 3
        let targetDay = term == 1 ? 7 : 1

        var comps = DateComponents()
        comps.year = targetYear
        comps.month = targetMonth
        comps.day = targetDay
        let cal = Calendar(identifier: .gregorian)
        guard let baseDate = cal.date(from: comps) else { return "\(targetYear)-09-01" }

        let jsDay = cal.component(.weekday, from: baseDate) - 1 // 0=Sun..6=Sat
        let offset: Int
        if jsDay == 0 {
            offset = 1
        } else if jsDay > 4 {
            offset = 8 - jsDay
        } else {
            offset = 1 - jsDay
        }
        let monday = cal.date(byAdding: .day, value: offset, to: baseDate) ?? baseDate
        return formatYMD(monday)
    }

    private static let gregorianCal = Calendar(identifier: .gregorian)

    private static let sectionMinuteBounds: [(section: Int, startMin: Int, endMin: Int)] = sections.map { sec in
        func parse(_ hhmm: String) -> Int {
            let p = hhmm.split(separator: ":").compactMap { Int($0) }
            return p.count == 2 ? p[0] * 60 + p[1] : 0
        }
        return (sec.section, parse(sec.startTime), parse(sec.endTime))
    }

    static func formatYMD(_ date: Date) -> String {
        let c = gregorianCal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    static func parseLocalDate(_ str: String) -> Date {
        let parts = str.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "-")
        if parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) {
            var comps = DateComponents()
            comps.year = y
            comps.month = m
            comps.day = d
            if let dt = gregorianCal.date(from: comps) {
                return dt
            }
        }
        return Date()
    }

    static func getWeekStatus(firstMondayStr: String, totalWeeks: Int, now: Date = Date()) -> WeekStatus {
        guard !firstMondayStr.trimmingCharacters(in: .whitespaces).isEmpty else {
            return WeekStatus(week: 1, inRange: false, raw: 1)
        }
        let cal = gregorianCal
        let start = cal.startOfDay(for: parseLocalDate(firstMondayStr))
        let today = cal.startOfDay(for: now)
        let diffDays = cal.dateComponents([.day], from: start, to: today).day ?? 0
        let raw = Int(floor(Double(diffDays) / 7.0)) + 1
        let maxW = max(1, totalWeeks)
        let clamped = min(max(raw, 1), maxW)
        return WeekStatus(week: clamped, inRange: (1...maxW).contains(raw), raw: raw)
    }

    static func todayDayIndex(now: Date = Date()) -> Int {
        // Returns 0...6 (Mon...Sun)
        let weekday = gregorianCal.component(.weekday, from: now)
        return (weekday + 5) % 7
    }

    static func weekDayDates(firstMondayStr: String, week: Int, now: Date = Date()) -> [(label: String, isToday: Bool)] {
        let cal = gregorianCal
        let start = parseLocalDate(firstMondayStr)
        let weekStart = cal.date(byAdding: .day, value: (week - 1) * 7, to: start) ?? start
        let today = cal.startOfDay(for: now)

        return (0..<7).map { offset in
            let date = cal.date(byAdding: .day, value: offset, to: weekStart) ?? weekStart
            let isToday = cal.isDate(date, inSameDayAs: today)
            let c = cal.dateComponents([.month, .day], from: date)
            return ("\(c.month ?? 1)/\(c.day ?? 1)", isToday)
        }
    }

    /// Returns true when local time is in late evening (20:40...22:45) so grids without 11-12 courses can expand to show the red indicator.
    static func isLateEveningWindow(now: Date = Date()) -> Bool {
        let mins = gregorianCal.component(.hour, from: now) * 60 + gregorianCal.component(.minute, from: now)
        return mins >= 20 * 60 + 40 && mins <= 22 * 60 + 45
    }

    /// Computes continuous section units (0.0 ... maxSection) matching Android ScheduleViews.kt.
    /// Times inside class breaks (including 11:40-14:00 lunch and 17:40-19:00 dinner) rest on the period-break divider line.
    static func computeCurrentTimeGridUnits(maxSection: Int, now: Date = Date()) -> Double? {
        let mins = gregorianCal.component(.hour, from: now) * 60 + gregorianCal.component(.minute, from: now)
        let visible = sectionMinuteBounds.filter { $0.section <= maxSection }
        guard let first = visible.first, let last = visible.last else { return nil }
        guard mins >= first.startMin - 15, mins <= last.endMin + 5 else { return nil }
        if mins < first.startMin { return 0.0 }

        for (idx, sec) in visible.enumerated() {
            if mins < sec.startMin {
                return Double(idx)
            }
            if mins <= sec.endMin {
                let frac = Double(mins - sec.startMin) / Double(max(1, sec.endMin - sec.startMin))
                return Double(idx) + frac
            }
        }
        return Double(visible.count)
    }

    /// Computes a realistic Date for a course occurrence or viewed week/day when creating a new reminder.
    static func occurrenceDate(
        firstMondayStr: String,
        week: Int,
        day: Int,
        startSection: Int? = nil,
        fallbackHour: Int = 9,
        fallbackMinute: Int = 0
    ) -> Date {
        let start = parseLocalDate(firstMondayStr)
        let offsetDays = max(0, week - 1) * 7 + min(max(day - 1, 0), 6)
        let targetDay = gregorianCal.date(byAdding: .day, value: offsetDays, to: start) ?? start

        let targetHour: Int
        let targetMin: Int
        if let secNum = startSection,
           let bound = sectionMinuteBounds.first(where: { $0.section == secNum }) {
            targetHour = bound.startMin / 60
            targetMin = bound.startMin % 60
        } else {
            targetHour = fallbackHour
            targetMin = fallbackMinute
        }
        var comps = gregorianCal.dateComponents([.year, .month, .day], from: targetDay)
        comps.hour = targetHour
        comps.minute = targetMin
        comps.second = 0
        return gregorianCal.date(from: comps) ?? targetDay
    }

    static func computeEmptyRoomPreset(
        preset: String,
        firstMondayStr: String,
        totalWeeks: Int,
        now: Date = Date()
    ) -> (week: Int, day: Int, sections: [Int]) {
        let status = getWeekStatus(firstMondayStr: firstMondayStr, totalWeeks: totalWeeks, now: now)
        let cal = Calendar(identifier: .gregorian)
        let mins = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        let curDay = todayDayIndex(now: now) + 1 // 1..7

        switch preset {
        case "morning":
            return (status.week, curDay, [1, 2, 3, 4])
        case "afternoon":
            return (status.week, curDay, [5, 6, 7, 8])
        case "evening":
            return (status.week, curDay, [9, 10])
        case "tomorrow":
            let nextDay = curDay == 7 ? 1 : curDay + 1
            let nextWeek = curDay == 7 ? min(totalWeeks, status.week + 1) : status.week
            return (nextWeek, nextDay, [1, 2])
        default: // "now"
            let secPair: [Int]
            if mins < 9 * 60 + 40 { secPair = [1, 2] }
            else if mins < 11 * 60 + 40 { secPair = [3, 4] }
            else if mins < 15 * 60 + 40 { secPair = [5, 6] }
            else if mins < 17 * 60 + 40 { secPair = [7, 8] }
            else if mins < 20 * 60 + 40 { secPair = [9, 10] }
            else { secPair = [11, 12] }
            return (status.week, curDay, secPair)
        }
    }

    static func computeGradeStats(grades: [GradeEntity]) -> GradeStats {
        guard !grades.isEmpty else { return .empty }
        let totalCredit = grades.reduce(0.0) { $0 + $1.credit }
        let totalCreditPoint = grades.reduce(0.0) { $0 + $1.creditPoint }
        let avgPoint = grades.reduce(0.0) { $0 + $1.point } / Double(grades.count)
        let gpa = totalCredit > 0 ? (totalCreditPoint / totalCredit) : 0.0
        let arithAvg = grades.reduce(0.0) { $0 + $1.scoreNum } / Double(grades.count)
        let weightedAvg = totalCredit > 0 ? (grades.reduce(0.0) { $0 + $1.scoreNum * $1.credit } / totalCredit) : 0.0
        let failCount = grades.filter { $0.isFail }.count

        return GradeStats(
            count: grades.count,
            totalCredit: totalCredit,
            totalCreditPoint: totalCreditPoint,
            avgPoint: String(format: "%.2f", avgPoint),
            gpa: String(format: "%.2f", gpa),
            arithAvg: String(format: "%.1f", arithAvg),
            weightedAvg: String(format: "%.1f", weightedAvg),
            failCount: failCount
        )
    }

    // MARK: - Conflict Detection for Course Grabber

    static func hasScheduleConflict(timeInfo: String, existingCourses: [CourseEntity]) -> Bool {
        guard !timeInfo.isEmpty, !existingCourses.isEmpty else { return false }
        let dayMap: [(String, Int)] = [
            ("星期一", 1), ("周一", 1),
            ("星期二", 2), ("周二", 2),
            ("星期三", 3), ("周三", 3),
            ("星期四", 4), ("周四", 4),
            ("星期五", 5), ("周五", 5),
            ("星期六", 6), ("周六", 6),
            ("星期日", 7), ("星期天", 7), ("周日", 7)
        ]
        var matchedDay: Int?
        for (token, d) in dayMap {
            if timeInfo.contains(token) {
                matchedDay = d
                break
            }
        }
        guard let targetDay = matchedDay else { return false }
        // Extract section range like "1-2节" or "第3-4节"
        let pattern = #"(\d{1,2})\s*[-~～]\s*(\d{1,2})\s*节"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: timeInfo, range: NSRange(timeInfo.startIndex..., in: timeInfo)),
              let r1 = Range(match.range(at: 1), in: timeInfo),
              let r2 = Range(match.range(at: 2), in: timeInfo),
              let s1 = Int(timeInfo[r1]),
              let s2 = Int(timeInfo[r2]) else { return false }
        let targetSecs = Set(min(s1, s2)...max(s1, s2))
        return existingCourses.contains { course in
            course.day == targetDay && !Set(course.sections).isDisjoint(with: targetSecs)
        }
    }

    // MARK: - Exports & Imports (ICS / CSV / JSON)

    static func exportScheduleToICS(
        courses: [CourseEntity],
        year: Int,
        term: Int,
        firstMondayStr: String,
        alarmMinutesBefore: Int? = nil
    ) -> URL? {
        let cal = Calendar(identifier: .gregorian)
        let startDate = parseLocalDate(firstMondayStr)
        let icsDateFmt = DateFormatter()
        icsDateFmt.locale = Locale(identifier: "en_US_POSIX")
        icsDateFmt.dateFormat = "yyyyMMdd"

        var lines: [String] = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//EcutToolkit//iOS Schedule//CN",
            "CALSCALE:GREGORIAN",
            "X-WR-CALNAME:东华理工课表 \(year)-\(year + 1) 第\(term)学期",
            "X-WR-TIMEZONE:Asia/Shanghai",
            "BEGIN:VTIMEZONE",
            "TZID:Asia/Shanghai",
            "X-LIC-LOCATION:Asia/Shanghai",
            "BEGIN:STANDARD",
            "TZOFFSETFROM:+0800",
            "TZOFFSETTO:+0800",
            "TZNAME:CST",
            "DTSTART:19700101T000000",
            "END:STANDARD",
            "END:VTIMEZONE"
        ]

        for course in courses where course.deletedAtMillis == nil && !course.isPracticeCourse {
            guard let day = course.day,
                  let minSec = course.sections.first,
                  let maxSec = course.sections.last,
                  let startInfo = sections.first(where: { $0.section == minSec }),
                  let endInfo = sections.first(where: { $0.section == maxSec }) else { continue }

            let startHHMM = startInfo.startTime.replacingOccurrences(of: ":", with: "") + "00"
            let endHHMM = endInfo.endTime.replacingOccurrences(of: ":", with: "") + "00"

            for week in course.weeks {
                let dayOffset = (week - 1) * 7 + (day - 1)
                guard let eventDate = cal.date(byAdding: .day, value: dayOffset, to: startDate) else { continue }
                let dateStr = icsDateFmt.string(from: eventDate)

                lines.append("BEGIN:VEVENT")
                lines.append("UID:\(UUID().uuidString)@ecuttoolkit.ios")
                lines.append("DTSTART;TZID=Asia/Shanghai:\(dateStr)T\(startHHMM)")
                lines.append("DTEND;TZID=Asia/Shanghai:\(dateStr)T\(endHHMM)")
                lines.append("SUMMARY:\(escapeIcs(course.cleanName))")
                if !course.position.isEmpty {
                    lines.append("LOCATION:\(escapeIcs(course.position))")
                }
                lines.append("DESCRIPTION:\(escapeIcs("教师：\(course.teacher) | 第\(minSec)-\(maxSec)节 | 第\(week)周"))")
                if let alarmMin = alarmMinutesBefore, alarmMin > 0 {
                    lines.append("BEGIN:VALARM")
                    lines.append("ACTION:DISPLAY")
                    lines.append("DESCRIPTION:\(escapeIcs("\(course.cleanName) 即将上课"))")
                    lines.append("TRIGGER:-PT\(alarmMin)M")
                    lines.append("END:VALARM")
                }
                lines.append("END:VEVENT")
            }
        }

        lines.append("END:VCALENDAR")
        let content = lines.joined(separator: "\r\n")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("ECUT课表_\(year)_\(term).ics")
        do {
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            return fileURL
        } catch {
            return nil
        }
    }

    static func exportScheduleToCSV(courses: [CourseEntity], year: Int, term: Int) -> URL? {
        var rows = ["课程名称,教师,教室,星期,节次,周次,类型"]
        let dayNames = ["", "周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        for c in courses where c.deletedAtMillis == nil {
            let dayStr = c.day.flatMap { (1...7).contains($0) ? dayNames[$0] : nil } ?? "实践"
            let secStr = c.sections.isEmpty ? "-" : "\(c.sections.first ?? 0)-\(c.sections.last ?? 0)节"
            let row = [c.cleanName, c.teacher, c.position, dayStr, secStr, c.originalWeeks, c.isManual ? "手动" : "教务"]
                .map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }
                .joined(separator: ",")
            rows.append(row)
        }
        let csv = "\u{FEFF}" + rows.joined(separator: "\n")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("ECUT课表_\(year)_\(term).csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            return fileURL
        } catch {
            return nil
        }
    }

    static func exportScheduleToJSON(courses: [CourseEntity], year: Int, term: Int) -> URL? {
        let activeCourses = courses.filter { $0.deletedAtMillis == nil }
        let payload: [[String: Any]] = activeCourses.map { c in
            [
                "name": c.name,
                "teacher": c.teacher,
                "position": c.position,
                "day": c.day as Any,
                // Dual-key compatibility: Android uses "sections"/"weeks", earlier iOS builds read "sectionsCsv"/"weeksCsv"
                "sections": c.sectionsCsv,
                "sectionsCsv": c.sectionsCsv,
                "weeks": c.weeksCsv,
                "weeksCsv": c.weeksCsv,
                "weekType": c.weekType,
                "originalWeeks": c.originalWeeks,
                "isManual": c.isManual,
                "syncId": c.syncId,
                "updatedAtMillis": c.updatedAtMillis,
                "updatedByDeviceId": c.updatedByDeviceId
            ]
        }
        let wrapper: [String: Any] = [
            "format": "ecut_toolkit_schedule_v1",
            "year": year,
            "term": term,
            "exportedAtMillis": Int64(Date().timeIntervalSince1970 * 1000),
            "courses": payload
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: wrapper, options: .prettyPrinted) else { return nil }
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("ECUT课表备份_\(year)_\(term).json")
        do {
            try data.write(to: fileURL, options: .atomic)
            return fileURL
        } catch {
            return nil
        }
    }

    static func exportGradesToCSV(grades: [GradeEntity], label: String) -> URL? {
        var rows = ["学期,课程代码,课程名称,课程性质,学分,成绩,绩点,学分绩点,考核方式"]
        for g in grades {
            let row = [
                g.semLabel, g.kch, g.name, g.nature,
                String(format: "%.1f", g.credit), g.score,
                String(format: "%.1f", g.point), String(format: "%.2f", g.creditPoint), g.khfs
            ]
                .map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }
                .joined(separator: ",")
            rows.append(row)
        }
        let csv = "\u{FEFF}" + rows.joined(separator: "\n")
        let safeLabel = label
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: " ", with: "_")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("ECUT成绩_\(safeLabel).csv")
        do {
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            return fileURL
        } catch {
            return nil
        }
    }

    static func courseDedupeKey(for course: CourseEntity) -> String {
        "\(normalizeCourseNameForMatch(course.name))|\(course.day ?? -1)|\(course.sectionsCsv)|\(course.weeksCsv)"
    }

    static func parseImportedJSONCourses(data: Data, defaultYear: Int, defaultTerm: Int) -> [CourseEntity] {
        guard let parsed = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let arr: [[String: Any]]
        let fileYear: Int
        let fileTerm: Int
        var isKbList = false
        if let obj = parsed as? [String: Any] {
            if let coursesArr = obj["courses"] as? [[String: Any]] {
                arr = coursesArr
                fileYear = (obj["year"] as? Int) ?? defaultYear
                fileTerm = (obj["term"] as? Int) ?? defaultTerm
            } else if let semArr = obj["semesters"] as? [[String: Any]] {
                var pickedArr: [[String: Any]] = []
                var pickedYear = (obj["year"] as? Int) ?? defaultYear
                var pickedTerm = (obj["term"] as? Int) ?? defaultTerm
                for semObj in semArr {
                    guard let cArr = semObj["courses"] as? [[String: Any]], !cArr.isEmpty else { continue }
                    let sy = (semObj["year"] as? Int) ?? pickedYear
                    let st = (semObj["term"] as? Int) ?? pickedTerm
                    if pickedArr.isEmpty || (sy == defaultYear && st == defaultTerm) {
                        pickedArr = cArr
                        pickedYear = sy
                        pickedTerm = st
                    }
                }
                arr = pickedArr
                fileYear = pickedYear
                fileTerm = pickedTerm
            } else if let kbArr = (obj["kbList"] as? [[String: Any]]) ?? (obj["kb"] as? [[String: Any]]) {
                arr = kbArr
                fileYear = (obj["year"] as? Int) ?? defaultYear
                fileTerm = (obj["term"] as? Int) ?? defaultTerm
                isKbList = true
            } else {
                arr = []
                fileYear = (obj["year"] as? Int) ?? defaultYear
                fileTerm = (obj["term"] as? Int) ?? defaultTerm
            }
        } else if let directArr = parsed as? [[String: Any]] {
            arr = directArr
            fileYear = (directArr.first?["year"] as? Int) ?? defaultYear
            fileTerm = (directArr.first?["term"] as? Int) ?? defaultTerm
        } else {
            return []
        }

        func readIntListCsv(_ item: [String: Any], keys: [String]) -> [Int] {
            for k in keys {
                guard let val = item[k], !(val is NSNull) else { continue }
                if let intArr = val as? [Int] {
                    return Array(Set(intArr)).sorted()
                }
                if let anyArr = val as? [Any] {
                    let parsed = anyArr.compactMap { Int(String(describing: $0).trimmingCharacters(in: .whitespaces)) }
                    if !parsed.isEmpty { return Array(Set(parsed)).sorted() }
                }
                if let str = val as? String {
                    let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { continue }
                    if trimmed.contains("-") && !trimmed.contains("周") {
                        let clean = trimmed.replacingOccurrences(of: "第", with: "").replacingOccurrences(of: "节", with: "")
                        let sp = clean.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                        if sp.count == 2, sp[0] <= sp[1] { return Array(sp[0]...sp[1]) }
                        if let first = sp.first { return [first] }
                    } else if trimmed.allSatisfy({ $0.isNumber || $0 == "," || $0.isWhitespace }) {
                        let parsed = trimmed.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                        if !parsed.isEmpty { return Array(Set(parsed)).sorted() }
                    } else {
                        let expanded = expandWeeksFromOriginalText(trimmed)
                        let parsed = expanded.split(separator: ",").compactMap { Int($0) }
                        if !parsed.isEmpty { return parsed }
                    }
                }
            }
            return []
        }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        return arr.compactMap { item in
            if let del = (item["deletedAtMillis"] as? NSNumber)?.int64Value, del > 0 {
                return nil
            }
            let name = (item["name"] as? String ?? item["kcmc"] as? String ?? item["mc"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let dayVal: Int? = (item["day"] as? Int) ?? Int(String(describing: item["xqj"] ?? ""))
            let secList = readIntListCsv(item, keys: ["sectionsCsv", "sections", "jcs", "jcor"])
            let secStr = secList.map(String.init).joined(separator: ",")
            let origWeeksStr = (item["originalWeeks"] as? String)
                ?? (item["zcd"] as? String)
                ?? "1-16周"
            let weeksList = readIntListCsv(item, keys: ["weeksCsv", "weeks"])
            let effectiveWeeks = !weeksList.isEmpty
                ? weeksList.map(String.init).joined(separator: ",")
                : expandWeeksFromOriginalText(origWeeksStr)
            let syncIdRaw = (item["syncId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let updatedAt = (item["updatedAtMillis"] as? NSNumber)?.int64Value ?? 0
            let devIdRaw = (item["updatedByDeviceId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            return CourseEntity(
                year: (item["year"] as? Int) ?? fileYear,
                term: (item["term"] as? Int) ?? fileTerm,
                name: name,
                teacher: item["teacher"] as? String ?? item["xm"] as? String ?? "",
                position: item["position"] as? String ?? item["cdmc"] as? String ?? "",
                day: dayVal,
                sectionsCsv: secStr,
                weeksCsv: effectiveWeeks,
                weekType: item["weekType"] as? String ?? (origWeeksStr.contains("单") ? "odd" : (origWeeksStr.contains("双") ? "even" : "all")),
                originalWeeks: origWeeksStr,
                isManual: (item["isManual"] as? Bool) ?? !isKbList,
                syncId: syncIdRaw.isEmpty ? UUID().uuidString.lowercased() : syncIdRaw.lowercased(),
                updatedAtMillis: updatedAt > 0 ? updatedAt : nowMs,
                deletedAtMillis: nil,
                updatedByDeviceId: devIdRaw.isEmpty ? DeviceIdentityStore.deviceId : devIdRaw.lowercased()
            )
        }
    }

    private static func expandWeeksFromOriginalText(_ raw: String) -> String {
        var result: [Int] = []
        let oddOnly = raw.contains("单")
        let evenOnly = raw.contains("双")
        for seg in raw.components(separatedBy: CharacterSet(charactersIn: ",，")) {
            let digits = seg.replacingOccurrences(of: "[^0-9\\-]", with: "", options: .regularExpression)
            let parts = digits.split(separator: "-").compactMap { Int($0) }
            if parts.count == 2, parts[0] <= parts[1] {
                for w in parts[0]...parts[1] {
                    if oddOnly && w % 2 == 0 { continue }
                    if evenOnly && w % 2 != 0 { continue }
                    result.append(w)
                }
            } else if let single = Int(digits) {
                result.append(single)
            }
        }
        return Array(Set(result)).sorted().map(String.init).joined(separator: ",")
    }

    static func parseJSONBackupFile(at url: URL, defaultYear: Int, defaultTerm: Int) -> ExternalJSONImportPackage? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let parsed = try? JSONSerialization.jsonObject(with: data) else { return nil }

        let fileYear: Int?
        let fileTerm: Int?
        if let obj = parsed as? [String: Any] {
            fileYear = obj["year"] as? Int
            fileTerm = obj["term"] as? Int
        } else if let arr = parsed as? [[String: Any]], let first = arr.first {
            fileYear = first["year"] as? Int
            fileTerm = first["term"] as? Int
        } else {
            fileYear = nil
            fileTerm = nil
        }

        let courses = parseImportedJSONCourses(
            data: data,
            defaultYear: fileYear ?? defaultYear,
            defaultTerm: fileTerm ?? defaultTerm
        )
        guard !courses.isEmpty else { return nil }
        return ExternalJSONImportPackage(
            fileName: url.lastPathComponent,
            year: fileYear ?? courses.first?.year,
            term: fileTerm ?? courses.first?.term,
            courses: courses
        )
    }

    private static func escapeIcs(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}

// MARK: - Native Share & AirPrint Presenter

@MainActor
enum SharePresenter {
    static func share(url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        present(activity)
    }

    static func printPdfData(url: URL, jobName: String) {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return }
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = jobName
        controller.printInfo = info
        controller.printingItem = data
        controller.present(animated: true, completionHandler: nil)
    }

    static func present(_ vc: UIViewController) {
        guard let presenter = topViewController() else { return }
        if let pop = vc.popoverPresentationController {
            pop.sourceView = presenter.view
            pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        presenter.present(vc, animated: true)
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            if presented.isBeingDismissed { break }
            top = presented
        }
        return top
    }
}

// MARK: - EventKit Apple Calendar Exporter

@MainActor
enum AppleCalendarExporter {
    private(set) static var eventStore = EKEventStore()

    static func isWriteOnlyLimited() -> Bool {
        if #available(iOS 17.0, *) {
            return EKEventStore.authorizationStatus(for: .event) == .writeOnly
        }
        return false
    }

    static func requestCalendarAccess() async -> Bool {
        if #available(iOS 17.0, *) {
            let status = EKEventStore.authorizationStatus(for: .event)
            if status == .fullAccess {
                eventStore = EKEventStore()
                eventStore.refreshSourcesIfNecessary()
                return true
            }
            if status == .writeOnly {
                eventStore = EKEventStore()
                return true
            }
            if status == .denied || status == .restricted { return false }
            let granted = (try? await eventStore.requestFullAccessToEvents()) ?? false
            if granted {
                // Re-instantiate store after permission grant so iCloud/CalDAV/Local sources load completely.
                eventStore = EKEventStore()
                eventStore.refreshSourcesIfNecessary()
            }
            return granted
        } else {
            let granted = await withCheckedContinuation { cont in
                eventStore.requestAccess(to: .event) { ok, _ in
                    cont.resume(returning: ok)
                }
            }
            if granted {
                eventStore = EKEventStore()
                eventStore.refreshSourcesIfNecessary()
            }
            return granted
        }
    }

    static func currentAuthorizationDenied() -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        return status == .denied || status == .restricted
    }

    static func fetchWritableCalendars() -> [EKCalendar] {
        eventStore.refreshSourcesIfNecessary()
        let defaultId = eventStore.defaultCalendarForNewEvents?.calendarIdentifier
        return eventStore.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .sorted { a, b in
                if a.calendarIdentifier == defaultId { return true }
                if b.calendarIdentifier == defaultId { return false }
                if a.source.sourceType != b.source.sourceType {
                    return a.source.sourceType.rawValue < b.source.sourceType.rawValue
                }
                return a.title < b.title
            }
    }

    static func defaultCalendarIdentifier() -> String? {
        eventStore.defaultCalendarForNewEvents?.calendarIdentifier ?? fetchWritableCalendars().first?.calendarIdentifier
    }

    static func createDedicatedCalendar(title: String = "东华理工课表") throws -> EKCalendar {
        if let existing = fetchWritableCalendars().first(where: { $0.title == title }) {
            return existing
        }
        var candidateSources: [EKSource] = []
        if let def = eventStore.defaultCalendarForNewEvents?.source { candidateSources.append(def) }
        for s in eventStore.sources where s.sourceType == .calDAV || s.sourceType == .exchange {
            if !candidateSources.contains(where: { $0.sourceIdentifier == s.sourceIdentifier }) { candidateSources.append(s) }
        }
        for s in eventStore.sources where s.sourceType == .local {
            if !candidateSources.contains(where: { $0.sourceIdentifier == s.sourceIdentifier }) { candidateSources.append(s) }
        }
        for s in eventStore.sources {
            if !candidateSources.contains(where: { $0.sourceIdentifier == s.sourceIdentifier }) { candidateSources.append(s) }
        }

        var lastError: Error?
        for src in candidateSources {
            let cal = EKCalendar(for: .event, eventStore: eventStore)
            cal.title = title
            cal.cgColor = UIColor(red: 43 / 255.0, green: 92 / 255.0, blue: 230 / 255.0, alpha: 1.0).cgColor
            cal.source = src
            do {
                try eventStore.saveCalendar(cal, commit: true)
                return cal
            } catch {
                lastError = error
            }
        }
        throw lastError ?? NSError(domain: "AppleCalendarExporter", code: -1, userInfo: [NSLocalizedDescriptionKey: "未找到支持新建日历的账户"])
    }

    static func importCourses(
        _ courses: [CourseEntity],
        year: Int,
        term: Int,
        firstMondayStr: String,
        totalWeeks: Int,
        into calendar: EKCalendar,
        alarmMinutes: Int?,
        replacePreviousSync: Bool
    ) throws -> (added: Int, removed: Int) {
        let syncMarker = "[ECUT_CAL_SYNC:\(year)-\(term)]"
        var removedCount = 0

        if replacePreviousSync {
            let startBound = Calendar(identifier: .gregorian).date(byAdding: .day, value: -7, to: ScheduleAndExportUtils.parseLocalDate(firstMondayStr)) ?? Date()
            let endBound = Calendar(identifier: .gregorian).date(byAdding: .day, value: (max(1, totalWeeks) + 2) * 7, to: startBound) ?? Date()
            let predicate = eventStore.predicateForEvents(withStart: startBound, end: endBound, calendars: [calendar])
            let existing = eventStore.events(matching: predicate)
            for ev in existing where (ev.notes ?? "").contains(syncMarker) {
                try eventStore.remove(ev, span: .thisEvent, commit: false)
                removedCount += 1
            }
        }

        let gregorian = Calendar(identifier: .gregorian)
        let termStart = ScheduleAndExportUtils.parseLocalDate(firstMondayStr)
        var addedCount = 0

        for course in courses where !course.isPracticeCourse {
            guard let day = course.day,
                  let minSec = course.sections.first,
                  let maxSec = course.sections.last,
                  let sInfo = ScheduleAndExportUtils.sections.first(where: { $0.section == minSec }),
                  let eInfo = ScheduleAndExportUtils.sections.first(where: { $0.section == maxSec }) else { continue }

            let sParts = sInfo.startTime.split(separator: ":").compactMap { Int($0) }
            let eParts = eInfo.endTime.split(separator: ":").compactMap { Int($0) }
            guard sParts.count == 2, eParts.count == 2 else { continue }

            for week in course.weeks {
                let offsetDays = (week - 1) * 7 + (day - 1)
                guard let dayDate = gregorian.date(byAdding: .day, value: offsetDays, to: termStart) else { continue }
                var sComps = gregorian.dateComponents([.year, .month, .day], from: dayDate)
                sComps.hour = sParts[0]
                sComps.minute = sParts[1]
                var eComps = sComps
                eComps.hour = eParts[0]
                eComps.minute = eParts[1]
                guard let startDT = gregorian.date(from: sComps),
                      let endDT = gregorian.date(from: eComps) else { continue }

                let ev = EKEvent(eventStore: eventStore)
                ev.calendar = calendar
                ev.title = course.cleanName
                ev.startDate = startDT
                ev.endDate = endDT
                if !course.position.isEmpty {
                    ev.location = course.position
                }
                ev.notes = "教师：\(course.teacher) | 第\(minSec)-\(maxSec)节 | 第\(week)周\n\(syncMarker)"
                if let alarmMin = alarmMinutes, alarmMin > 0 {
                    ev.addAlarm(EKAlarm(relativeOffset: -Double(alarmMin * 60)))
                }
                try eventStore.save(ev, span: .thisEvent, commit: false)
                addedCount += 1
            }
        }

        try eventStore.commit()
        return (addedCount, removedCount)
    }

    static func importParsedICSEvents(
        _ events: [ParsedICSEvent],
        into calendar: EKCalendar,
        alarmMinutes: Int?,
        deduplicateExisting: Bool = true
    ) throws -> (added: Int, skipped: Int) {
        var existingSignatures = Set<String>()
        if deduplicateExisting, let minStart = events.map(\.startDate).min(), let maxEnd = events.map(\.endDate).max() {
            let startBound = Calendar(identifier: .gregorian).date(byAdding: .day, value: -1, to: minStart) ?? minStart
            let endBound = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1, to: maxEnd) ?? maxEnd
            let pred = eventStore.predicateForEvents(withStart: startBound, end: endBound, calendars: [calendar])
            for existing in eventStore.events(matching: pred) {
                let sig = "\(existing.title ?? "")|\(Int(existing.startDate.timeIntervalSince1970 / 60))"
                existingSignatures.insert(sig)
            }
        }

        var added = 0
        var skipped = 0
        for item in events {
            let sig = "\(item.summary)|\(Int(item.startDate.timeIntervalSince1970 / 60))"
            if deduplicateExisting && existingSignatures.contains(sig) {
                skipped += 1
                continue
            }
            existingSignatures.insert(sig)

            let ev = EKEvent(eventStore: eventStore)
            ev.calendar = calendar
            ev.title = item.summary
            ev.startDate = item.startDate
            ev.endDate = item.endDate > item.startDate ? item.endDate : item.startDate.addingTimeInterval(45 * 60)
            if !item.location.isEmpty { ev.location = item.location }
            if !item.descriptionText.isEmpty { ev.notes = item.descriptionText }
            let resolvedAlarm = item.alarmMinutes ?? alarmMinutes
            if let mins = resolvedAlarm, mins > 0 {
                ev.addAlarm(EKAlarm(relativeOffset: -Double(mins * 60)))
            }
            try eventStore.save(ev, span: .thisEvent, commit: false)
            added += 1
        }
        try eventStore.commit()
        return (added, skipped)
    }
}

// MARK: - External .ics Parser & App Timetable Mapper

struct ParsedICSEvent: Identifiable {
    let id = UUID()
    let summary: String
    let location: String
    let descriptionText: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let alarmMinutes: Int?
}

struct ExternalICSImportPackage: Identifiable {
    let id = UUID()
    let fileName: String
    let calendarTitle: String
    let events: [ParsedICSEvent]
}

struct ExternalJSONImportPackage: Identifiable {
    let id = UUID()
    let fileName: String
    let year: Int?
    let term: Int?
    let courses: [CourseEntity]
}

extension ScheduleAndExportUtils {
    static func parseICSFile(at url: URL) -> ExternalICSImportPackage? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        let rawText = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .unicode)
            ?? String(data: data, encoding: .isoLatin1)
        guard let rawText, !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        // Unfold RFC-5545 folded lines
        let normalized = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n ", with: "")
            .replacingOccurrences(of: "\n\t", with: "")
        let lines = normalized.components(separatedBy: "\n")

        var calTitle = ""
        var parsedEvents: [ParsedICSEvent] = []

        var inEvent = false
        var inAlarm = false
        var evSummary = ""
        var evLocation = ""
        var evDesc = ""
        var evStartRaw = ""
        var evStartTz = ""
        var evEndRaw = ""
        var evEndTz = ""
        var evRRule = ""
        var evRDates: [(raw: String, tz: String)] = []
        var evExDates = Set<Int64>()
        var evDurationMins: Int?
        var evAlarmMins: Int?

        func resetEvent() {
            evSummary = ""
            evLocation = ""
            evDesc = ""
            evStartRaw = ""
            evStartTz = ""
            evEndRaw = ""
            evEndTz = ""
            evRRule = ""
            evRDates = []
            evExDates = []
            evDurationMins = nil
            evAlarmMins = nil
        }

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let upper = line.uppercased()

            if upper == "BEGIN:VEVENT" {
                inEvent = true
                inAlarm = false
                resetEvent()
                continue
            }
            if upper == "END:VEVENT" {
                if inEvent, let startDT = parseICSDate(evStartRaw, tzId: evStartTz) {
                    let startIsDateOnly = !evStartRaw.contains("T")
                    let endDT: Date
                    if let parsedEnd = parseICSDate(evEndRaw, tzId: evEndTz), parsedEnd >= startDT {
                        endDT = parsedEnd
                    } else if let dur = evDurationMins, dur > 0 {
                        endDT = startDT.addingTimeInterval(Double(dur * 60))
                    } else if startIsDateOnly {
                        endDT = startDT.addingTimeInterval(24 * 3600)
                    } else {
                        endDT = startDT.addingTimeInterval(90 * 60)
                    }
                    let summaryClean = evSummary.isEmpty ? "日历日程" : evSummary
                    var expandedDates = expandICSRRule(startDate: startDT, rrule: evRRule)
                    for rEntry in evRDates {
                        for tok in rEntry.raw.split(separator: ",") {
                            if let rd = parseICSDate(String(tok), tzId: rEntry.tz) {
                                expandedDates.append(rd)
                            }
                        }
                    }
                    // Deduplicate and drop EXDATE timestamps
                    var seenEpoch = Set<Int64>()
                    let uniqueDates = expandedDates.filter { dt in
                        let key = Int64(dt.timeIntervalSince1970.rounded())
                        if evExDates.contains(key) { return false }
                        return seenEpoch.insert(key).inserted
                    }
                    let spanSecs = endDT.timeIntervalSince(startDT)
                    for occStart in uniqueDates {
                        parsedEvents.append(
                            ParsedICSEvent(
                                summary: summaryClean,
                                location: evLocation,
                                descriptionText: evDesc,
                                startDate: occStart,
                                endDate: occStart.addingTimeInterval(spanSecs),
                                isAllDay: startIsDateOnly,
                                alarmMinutes: evAlarmMins
                            )
                        )
                    }
                }
                inEvent = false
                inAlarm = false
                continue
            }

            if !inEvent {
                if upper.hasPrefix("X-WR-CALNAME:") {
                    calTitle = unescapeICS(String(line.dropFirst("X-WR-CALNAME:".count)))
                }
                continue
            }

            if upper == "BEGIN:VALARM" { inAlarm = true; continue }
            if upper == "END:VALARM" { inAlarm = false; continue }

            guard let colonIdx = line.firstIndex(of: ":") else { continue }
            let propPart = String(line[..<colonIdx])
            let valPart = String(line[line.index(after: colonIdx)...])
            let propComps = propPart.split(separator: ";")
            let propName = String(propComps.first ?? "").uppercased()

            if inAlarm {
                if propName == "TRIGGER", let mins = parseICSTriggerMinutes(valPart) {
                    evAlarmMins = mins
                }
                continue
            }

            switch propName {
            case "SUMMARY":
                evSummary = unescapeICS(valPart)
            case "LOCATION":
                evLocation = unescapeICS(valPart)
            case "DESCRIPTION":
                evDesc = unescapeICS(valPart)
            case "DTSTART":
                evStartRaw = valPart
                evStartTz = extractICSTzId(propComps)
            case "DTEND":
                evEndRaw = valPart
                evEndTz = extractICSTzId(propComps)
            case "DURATION":
                evDurationMins = parseICSDurationMinutes(valPart)
            case "RRULE":
                evRRule = valPart
            case "RDATE":
                evRDates.append((valPart, extractICSTzId(propComps)))
            case "EXDATE":
                let exTz = extractICSTzId(propComps)
                for tok in valPart.split(separator: ",") {
                    if let exDt = parseICSDate(String(tok), tzId: exTz) {
                        evExDates.insert(Int64(exDt.timeIntervalSince1970.rounded()))
                    }
                }
            default:
                break
            }
        }

        let sorted = parsedEvents.sorted { $0.startDate < $1.startDate }
        guard !sorted.isEmpty else { return nil }
        let fname = url.deletingPathExtension().lastPathComponent
        return ExternalICSImportPackage(
            fileName: url.lastPathComponent,
            calendarTitle: calTitle.isEmpty ? (fname.isEmpty ? "外部 ICS 日历" : fname) : calTitle,
            events: sorted
        )
    }

    static func normalizeCourseNameForMatch(_ name: String) -> String {
        var s = name.precomposedStringWithCanonicalMapping
        s = s.replacingOccurrences(of: "[★○●◇◆☆□■△▲·•]", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[（(【\[][^）)】\]]*[）)】\]]"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[\s\-_—–:：,，、.。/／\\]+"#, with: "", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func sanitizeLocationAndTeacher(rawLocation: String, rawTeacher: String) -> (location: String, teacher: String) {
        let trimmedLoc = rawLocation.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        var resolvedTeacher = rawTeacher.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLoc.isEmpty else { return ("", resolvedTeacher) }

        var loc = trimmedLoc

        // 1. Strip parenthesized teacher suffix like "新实验大楼 1219（官云兰）"
        if !resolvedTeacher.isEmpty {
            let escapedTeacher = NSRegularExpression.escapedPattern(for: resolvedTeacher)
            let parenPattern = #"\s*[（(]\s*"# + escapedTeacher + #"\s*[）)]\s*$"#
            loc = loc.replacingOccurrences(of: parenPattern, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // 2. Inspect trailing whitespace-separated tokens (handling both "核工楼410 老师" and "新实验大楼 1219 老师")
        let placeKeywords = [
            "楼", "室", "馆", "场", "区", "房", "厅", "号", "院", "系", "中心", "基地",
            "实验室", "机房", "教室", "校区", "广场", "教研室", "工作室", "线上", "腾讯", "会议"
        ]
        let teacherTokens = resolvedTeacher
            .components(separatedBy: CharacterSet(charactersIn: "、,，/;； \t"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        func looksLikePersonToken(_ token: String) -> Bool {
            if token.rangeOfCharacter(from: .decimalDigits) != nil { return false }
            if placeKeywords.contains(where: { token.contains($0) }) { return false }
            return (2...24).contains(token.count)
        }

        var parts = loc.split(whereSeparator: \.isWhitespace).map(String.init)
        var droppedTrailing: [String] = []

        while parts.count >= 2, let last = parts.last {
            let matchesKnownTeacher = !resolvedTeacher.isEmpty && (
                last == resolvedTeacher ||
                last.localizedCaseInsensitiveContains(resolvedTeacher) ||
                teacherTokens.contains(where: { $0.count >= 2 && last.localizedCaseInsensitiveContains($0) })
            )
            let prefixStr = parts.dropLast().joined(separator: " ")
            let prefixLooksLikePlace = prefixStr.rangeOfCharacter(from: .decimalDigits) != nil
                || placeKeywords.contains(where: { prefixStr.contains($0) })

            if matchesKnownTeacher || (prefixLooksLikePlace && looksLikePersonToken(last)) {
                droppedTrailing.insert(parts.removeLast(), at: 0)
            } else {
                break
            }
        }

        if !droppedTrailing.isEmpty {
            loc = parts.joined(separator: " ")
            let joinedDropped = droppedTrailing.joined(separator: "、")
            if resolvedTeacher.isEmpty || (joinedDropped.count > resolvedTeacher.count && !teacherTokens.isEmpty && joinedDropped.contains(teacherTokens[0])) {
                resolvedTeacher = joinedDropped
            }
        } else if !resolvedTeacher.isEmpty && loc.count > resolvedTeacher.count {
            // Handle rare unspaced suffix such as "新实验大楼1219官云兰"
            if loc.hasSuffix(resolvedTeacher) {
                loc = String(loc.dropLast(resolvedTeacher.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        return (loc.trimmingCharacters(in: .whitespacesAndNewlines), resolvedTeacher)
    }

    static func convertICSEventsToCourses(
        _ events: [ParsedICSEvent],
        defaultYear: Int,
        defaultTerm: Int,
        firstMondayStr: String,
        totalWeeks: Int
    ) -> [CourseEntity] {
        let cal = Calendar(identifier: .gregorian)
        let termStart = cal.startOfDay(for: parseLocalDate(firstMondayStr))
        let maxW = max(1, totalWeeks)

        func toMin(_ hhmm: String) -> Int {
            let p = hhmm.split(separator: ":").compactMap { Int($0) }
            return p.count == 2 ? p[0] * 60 + p[1] : 0
        }

        struct GroupKey: Hashable {
            let name: String
            let location: String
            let day: Int
            let minSec: Int
            let maxSec: Int
        }

        var grouped: [GroupKey: (weeks: Set<Int>, teacher: String)] = [:]
        for ev in events {
            let startDay = cal.startOfDay(for: ev.startDate)
            // RFC-5545 exclusive midnight DTEND ends at 23:59:59 of the previous day
            let endHour = cal.component(.hour, from: ev.endDate)
            let endMinute = cal.component(.minute, from: ev.endDate)
            let endSecond = cal.component(.second, from: ev.endDate)
            let adjustedEnd: Date = (ev.endDate > ev.startDate && endHour == 0 && endMinute == 0 && endSecond == 0)
                ? ev.endDate.addingTimeInterval(-1)
                : ev.endDate
            let endDay = max(startDay, cal.startOfDay(for: adjustedEnd))
            let totalDaySpan = min(max(0, cal.dateComponents([.day], from: startDay, to: endDay).day ?? 0), 30)

            var rawTeacher = ""
            if let r = ev.descriptionText.range(of: #"(?:授课)?教师[：:]\s*([^\r\n|;]+)"#, options: .regularExpression) {
                let m = String(ev.descriptionText[r])
                rawTeacher = m.replacingOccurrences(of: #"^(?:授课)?教师[：:]\s*"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let cleaned = sanitizeLocationAndTeacher(rawLocation: ev.location, rawTeacher: rawTeacher)
            let cleanLocation = cleaned.location
            let teacher = cleaned.teacher

            for dayOffset in 0...totalDaySpan {
                guard let currentDay = cal.date(byAdding: .day, value: dayOffset, to: startDay) else { continue }
                let diffDays = cal.dateComponents([.day], from: termStart, to: currentDay).day ?? 0
                let week = Int(floor(Double(diffDays) / 7.0)) + 1
                guard (1...maxW).contains(week) else { continue }
                let dayIdx = todayDayIndex(now: currentDay) + 1

                let minS: Int
                let maxS: Int
                if ev.isAllDay {
                    minS = 1
                    maxS = 8
                } else {
                    let sMin: Int = (dayOffset == 0)
                        ? (cal.component(.hour, from: ev.startDate) * 60 + cal.component(.minute, from: ev.startDate))
                        : toMin(sections.first?.startTime ?? "08:00")
                    let eMin: Int = (dayOffset == totalDaySpan)
                        ? (cal.component(.hour, from: adjustedEnd) * 60 + cal.component(.minute, from: adjustedEnd))
                        : toMin(sections.last(where: { $0.section == 8 })?.endTime ?? "17:40")

                    if dayOffset > 0 && dayOffset < totalDaySpan {
                        minS = 1
                        maxS = 8
                    } else if sMin == 0 && (eMin >= 23 * 60 || ev.endDate.timeIntervalSince(ev.startDate) >= 20 * 3600) {
                        minS = 1
                        maxS = 8
                    } else {
                        let startSec = sections.min(by: { abs(toMin($0.startTime) - sMin) < abs(toMin($1.startTime) - sMin) })?.section ?? 1
                        let endSec = sections.min(by: { abs(toMin($0.endTime) - eMin) < abs(toMin($1.endTime) - eMin) })?.section ?? startSec
                        minS = min(startSec, endSec)
                        maxS = max(startSec, endSec)
                    }
                }

                let key = GroupKey(name: ev.summary, location: cleanLocation, day: dayIdx, minSec: minS, maxSec: maxS)
                var entry = grouped[key] ?? ([], teacher)
                entry.weeks.insert(week)
                if entry.teacher.isEmpty && !teacher.isEmpty { entry.teacher = teacher }
                grouped[key] = entry
            }
        }

        return grouped.map { key, val in
            let weeksSorted = val.weeks.sorted()
            let weeksCsv = weeksSorted.map(String.init).joined(separator: ",")
            let secCsv = (key.minSec...key.maxSec).map(String.init).joined(separator: ",")
            let origW = formatWeeksSummary(weeksSorted)
            return CourseEntity(
                year: defaultYear,
                term: defaultTerm,
                name: key.name,
                teacher: val.teacher,
                position: key.location,
                day: key.day,
                sectionsCsv: secCsv,
                weeksCsv: weeksCsv,
                weekType: "all",
                originalWeeks: origW,
                isManual: true
            )
        }
        .sorted { ($0.day ?? 9, $0.sections.first ?? 99) < ($1.day ?? 9, $1.sections.first ?? 99) }
    }

    static func formatWeeksSummary(_ weeks: [Int]) -> String {
        let sorted = Array(Set(weeks)).sorted()
        guard !sorted.isEmpty else { return "" }
        var ranges: [String] = []
        var runStart = sorted[0]
        var runEnd = sorted[0]
        for w in sorted.dropFirst() {
            if w == runEnd + 1 {
                runEnd = w
            } else {
                ranges.append(runStart == runEnd ? "\(runStart)" : "\(runStart)-\(runEnd)")
                runStart = w
                runEnd = w
            }
        }
        ranges.append(runStart == runEnd ? "\(runStart)" : "\(runStart)-\(runEnd)")
        return ranges.joined(separator: ",") + "周"
    }

    private static func unescapeICS(_ text: String) -> String {
        text.replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractICSTzId(_ propComps: [Substring]) -> String {
        for c in propComps.dropFirst() {
            let s = String(c)
            if s.uppercased().hasPrefix("TZID=") {
                return String(s.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
        }
        return ""
    }

    private static func parseICSDate(_ raw: String, tzId: String) -> Date? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let tz: TimeZone = {
            if cleaned.hasSuffix("Z") { return TimeZone(secondsFromGMT: 0) ?? .current }
            if !tzId.isEmpty, let matched = TimeZone(identifier: tzId) { return matched }
            return TimeZone(identifier: "Asia/Shanghai") ?? .current
        }()
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = tz
        if cleaned.contains("T") {
            let noZ = cleaned.hasSuffix("Z") ? String(cleaned.dropLast()) : cleaned
            fmt.dateFormat = noZ.count >= 15 ? "yyyyMMdd'T'HHmmss" : "yyyyMMdd'T'HHmm"
            return fmt.date(from: noZ)
        }
        fmt.dateFormat = "yyyyMMdd"
        return fmt.date(from: String(cleaned.prefix(8)))
    }

    private static func parseICSDurationMinutes(_ raw: String) -> Int? {
        let up = raw.uppercased()
        var mins = 0
        if let hMatch = up.range(of: #"(\d+)H"#, options: .regularExpression),
           let h = Int(up[hMatch].dropLast()) {
            mins += h * 60
        }
        if let mMatch = up.range(of: #"(\d+)M"#, options: .regularExpression),
           let m = Int(up[mMatch].dropLast()) {
            mins += m
        }
        return mins > 0 ? mins : nil
    }

    private static func parseICSTriggerMinutes(_ raw: String) -> Int? {
        let up = raw.uppercased()
        if let mMatch = up.range(of: #"(\d+)M"#, options: .regularExpression),
           let m = Int(up[mMatch].dropLast()) {
            return m
        }
        if let hMatch = up.range(of: #"(\d+)H"#, options: .regularExpression),
           let h = Int(up[hMatch].dropLast()) {
            return h * 60
        }
        return nil
    }

    private static func expandICSRRule(startDate: Date, rrule: String) -> [Date] {
        let up = rrule.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !up.isEmpty else { return [startDate] }

        let parts = up.split(separator: ";").reduce(into: [String: String]()) { dict, item in
            let kv = item.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { dict[String(kv[0])] = String(kv[1]) }
        }
        let freq = parts["FREQ"] ?? ""
        let interval = max(1, Int(parts["INTERVAL"] ?? "1") ?? 1)
        let countLimit = parts["COUNT"].flatMap { Int($0) }
        let untilDate = parts["UNTIL"].flatMap { parseICSDate($0, tzId: "") }
        let cal = Calendar(identifier: .gregorian)
        let cap = min(countLimit ?? 120, 120)

        if freq == "DAILY" {
            var results: [Date] = [startDate]
            for step in 1..<200 {
                if let countLimit, results.count >= min(countLimit, 120) { break }
                guard let next = cal.date(byAdding: .day, value: step * interval, to: startDate) else { break }
                if let untilDate, next > untilDate { break }
                results.append(next)
                if countLimit == nil && untilDate == nil && results.count >= 14 { break }
            }
            return results
        }

        guard freq == "WEEKLY" else { return [startDate] }

        // Parse BYDAY=MO,TU,WE,TH,FR... -> weekday integers (1=Sun, 2=Mon..7=Sat)
        let weekdayMap: [String: Int] = ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7]
        let byDaySet: Set<Int> = {
            guard let rawByDay = parts["BYDAY"], !rawByDay.isEmpty else { return [] }
            let codes = rawByDay.split(separator: ",").compactMap { tok -> Int? in
                let code = String(tok.suffix(2))
                return weekdayMap[code]
            }
            return Set(codes)
        }()

        if byDaySet.isEmpty {
            var results: [Date] = [startDate]
            for idx in 1..<cap {
                if let countLimit, results.count >= countLimit { break }
                guard let next = cal.date(byAdding: .weekOfYear, value: idx * interval, to: startDate) else { break }
                if let untilDate, next > untilDate { break }
                results.append(next)
                if countLimit == nil && untilDate == nil && results.count >= 24 { break }
            }
            return results
        }

        // Expand BYDAY within each interval week starting from week of startDate
        let startWeekday = cal.component(.weekday, from: startDate)
        let daysFromMonday = (startWeekday + 5) % 7
        guard let weekMonday = cal.date(byAdding: .day, value: -daysFromMonday, to: startDate) else {
            return [startDate]
        }

        var results: [Date] = []
        for weekIdx in 0..<60 {
            for dayOffset in 0..<7 {
                guard let candidate = cal.date(byAdding: .day, value: weekIdx * interval * 7 + dayOffset, to: weekMonday) else { continue }
                if candidate < startDate { continue }
                let wd = cal.component(.weekday, from: candidate)
                if !byDaySet.contains(wd) { continue }
                if let untilDate, candidate > untilDate { return results.isEmpty ? [startDate] : results }
                results.append(candidate)
                if let countLimit, results.count >= cap { return results }
            }
            if countLimit == nil && untilDate == nil && weekIdx >= 23 { break }
        }
        return results.isEmpty ? [startDate] : results
    }
}
