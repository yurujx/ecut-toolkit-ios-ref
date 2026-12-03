import Foundation
import UserNotifications

final class EcutForegroundNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = EcutForegroundNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound, .badge])
    }
}

enum NotificationScheduler {
    static func configureDelegate() {
        UNUserNotificationCenter.current().delegate = EcutForegroundNotificationDelegate.shared
    }

    static func requestAuthorization() async -> Bool {
        configureDelegate()
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    static func effectiveFireDate(dueMillis: Int64, leadMinutes: Int, now: Date = Date()) -> Date? {
        let dueDate = Date(timeIntervalSince1970: TimeInterval(dueMillis) / 1000.0)
        let leadDate = Date(timeIntervalSince1970: TimeInterval(dueMillis - Int64(max(0, leadMinutes)) * 60_000) / 1000.0)
        if leadDate > now {
            return leadDate
        }
        // If "X min early" has already passed while the actual due time is still upcoming, notify on the due time instead of silently dropping it.
        if dueDate > now {
            return dueDate
        }
        return nil
    }

    static func reminderIdentifier(for reminder: CourseReminderEntity) -> String {
        let key = reminder.syncId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return key.isEmpty ? "ecut_reminder_\(reminder.createdAt)" : "ecut_reminder_\(key)"
    }

    static func legacyReminderIdentifier(for reminder: CourseReminderEntity) -> String {
        "ecut_reminder_\(reminder.createdAt)"
    }

    static func scheduleReminder(_ reminder: CourseReminderEntity) {
        configureDelegate()
        let center = UNUserNotificationCenter.current()
        let identifier = reminderIdentifier(for: reminder)
        let legacyId = legacyReminderIdentifier(for: reminder)
        center.removePendingNotificationRequests(withIdentifiers: Array(Set([identifier, legacyId])))

        guard !reminder.isDone && reminder.deletedAtMillis == nil else {
            return
        }

        let now = Date()
        guard let fireDate = effectiveFireDate(dueMillis: reminder.triggerAtMillis, leadMinutes: reminder.leadMinutes, now: now) else {
            return
        }

        let content = UNMutableNotificationContent()
        let titleTrim = reminder.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let courseTrim = reminder.courseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let noteTrim = reminder.note.trimmingCharacters(in: .whitespacesAndNewlines)
        content.title = "待办提醒：\(titleTrim)"
        let detailParts = [courseTrim, noteTrim].filter { !$0.isEmpty }
        if !detailParts.isEmpty {
            content.body = detailParts.joined(separator: " ")
        } else {
            let fmt = DateFormatter()
            fmt.dateFormat = "MM-dd HH:mm"
            let dueDate = Date(timeIntervalSince1970: TimeInterval(reminder.triggerAtMillis) / 1000.0)
            content.body = "截止时间：\(fmt.string(from: dueDate))"
        }
        content.sound = .default

        let delta = fireDate.timeIntervalSince(now)
        let trigger: UNNotificationTrigger
        if delta <= 120 {
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, delta), repeats: false)
        } else {
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
            trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        }
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        center.add(request)
    }

    static func cancelReminder(_ reminder: CourseReminderEntity) {
        let ids = Array(Set([reminderIdentifier(for: reminder), legacyReminderIdentifier(for: reminder)]))
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    static func clearPreClassNotifications() {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let ids = requests.map(\.identifier).filter { $0.hasPrefix("ecut_preclass_") }
            if !ids.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: ids)
            }
        }
    }

    /// Schedules local UNNotification alerts for upcoming classes within the next 7 days.
    static func rescheduleUpcomingClasses(
        courses: [CourseEntity],
        firstMondayStr: String,
        totalWeeks: Int,
        leadMinutes: Int
    ) {
        configureDelegate()
        let center = UNUserNotificationCenter.current()
        let cal = Calendar(identifier: .gregorian)
        let now = Date()
        let horizon = cal.date(byAdding: .day, value: 7, to: now) ?? now

        var requestsToAdd: [UNNotificationRequest] = []
        for dayOffset in 0..<7 {
            guard let targetDate = cal.date(byAdding: .day, value: dayOffset, to: now) else { continue }
            let weekStatus = ScheduleAndExportUtils.getWeekStatus(firstMondayStr: firstMondayStr, totalWeeks: totalWeeks, now: targetDate)
            guard weekStatus.inRange else { continue }
            let dayOfWeek = ScheduleAndExportUtils.todayDayIndex(now: targetDate) + 1

            let dayCourses = courses.filter {
                $0.deletedAtMillis == nil && !$0.isPracticeCourse && $0.day == dayOfWeek && $0.weeks.contains(weekStatus.week)
            }

            for course in dayCourses {
                guard let firstSec = course.sections.first,
                      let secInfo = ScheduleAndExportUtils.sections.first(where: { $0.section == firstSec }) else { continue }
                let timeParts = secInfo.startTime.split(separator: ":").compactMap { Int($0) }
                guard timeParts.count == 2 else { continue }

                var comps = cal.dateComponents([.year, .month, .day], from: targetDate)
                comps.hour = timeParts[0]
                comps.minute = timeParts[1]
                comps.second = 0
                guard let classStart = cal.date(from: comps) else { continue }
                let fireDate = classStart.addingTimeInterval(-TimeInterval(leadMinutes * 60))
                guard fireDate > now, fireDate <= horizon, requestsToAdd.count < 50 else { continue }

                let content = UNMutableNotificationContent()
                content.title = "上课提醒：\(course.cleanName)"
                let sanitized = ScheduleAndExportUtils.sanitizeLocationAndTeacher(
                    rawLocation: course.position,
                    rawTeacher: course.teacher
                )
                let roomPart = sanitized.location.isEmpty ? "@教室待定" : "@\(sanitized.location)"
                let teacherPart = sanitized.teacher.isEmpty ? "" : " \(sanitized.teacher)"
                content.body = "\(roomPart)\(teacherPart)"
                content.sound = .default

                let fireComps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
                let trigger = UNCalendarNotificationTrigger(dateMatching: fireComps, repeats: false)
                let id = "ecut_preclass_\(weekStatus.week)_\(dayOfWeek)_\(firstSec)_\(abs(course.cleanName.hashValue))"
                requestsToAdd.append(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }

        // Remove stale pre-class notifications before adding new ones inside the same completion callback (avoids async clear wiping new additions).
        center.getPendingNotificationRequests { existing in
            let staleIds = existing.map(\.identifier).filter { $0.hasPrefix("ecut_preclass_") }
            if !staleIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: staleIds)
            }
            for req in requestsToAdd {
                center.add(req)
            }
        }
    }
}
