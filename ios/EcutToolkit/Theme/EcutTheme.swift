import SwiftUI
import UIKit

/// Unified Calm Campus Blue Design System aligned with Android's Color.kt / Theme.kt
enum EcutTheme {
    // MARK: - Adaptive Brand & Surface Palette
    static let brandPrimary = Color(light: Color(hex: 0x2B5CE6), dark: Color(hex: 0x5B86FF))
    static let brandContainer = Color(light: Color(hex: 0xE8EEFF), dark: Color(hex: 0x1E3266))

    static let canvasBg = Color(light: Color(hex: 0xF5F6FA), dark: Color(hex: 0x101318))
    static let cardSurface = Color(light: Color(hex: 0xFFFFFF), dark: Color(hex: 0x1B1F27))
    static let cardSecondary = Color(light: Color(hex: 0xEDF0F7), dark: Color(hex: 0x262C37))

    static let textPrimary = Color(light: Color(hex: 0x0F172A), dark: Color(hex: 0xF8FAFC))
    static let textSecondary = Color(light: Color(hex: 0x475569), dark: Color(hex: 0xCBD5E1))
    static let textTertiary = Color(light: Color(hex: 0x64748B), dark: Color(hex: 0x94A3B8))
    static let borderSubtle = Color(light: Color(hex: 0x0F172A).opacity(0.09), dark: Color.white.opacity(0.12))

    // MARK: - Semantic Status Colors
    static let proBlue = Color(hex: 0x2B5CE6)
    static let proGreen = Color(hex: 0x16A34A)
    static let proRed = Color(hex: 0xDC2626)
    static let proOrange = Color(hex: 0xEA580C)
    static let proPurple = Color(hex: 0x7C3AED)
    static let proCyan = Color(hex: 0x0891B2)
    static let proIndigo = Color(hex: 0x4F46E5)

    // MARK: - Terminal Drawer Colors
    static let terminalBg = Color(hex: 0x0F1117)
    static let terminalBorder = Color(hex: 0x242834)
    static let terminalTimestamp = Color(hex: 0x8B949E)

    // MARK: - Curated 10-Hue Morandi Course Styles & Conflict-Free Coloring
    struct CourseCardStyle: Equatable {
        let background: Color
        let foreground: Color
        let accent: Color
    }

    static let morandiCourseStyles: [CourseCardStyle] = [
        // 1. 雾霾蓝
        CourseCardStyle(
            background: Color(light: Color(hex: 0xDCE7F2), dark: Color(hex: 0x223347)),
            foreground: Color(light: Color(hex: 0x294866), dark: Color(hex: 0xB6D1EB)),
            accent: Color(hex: 0x5B7FA6)
        ),
        // 2. 枯玫瑰
        CourseCardStyle(
            background: Color(light: Color(hex: 0xF3DCDE), dark: Color(hex: 0x42262A)),
            foreground: Color(light: Color(hex: 0x7A3941), dark: Color(hex: 0xECB2B8)),
            accent: Color(hex: 0xB86E77)
        ),
        // 3. 鼠尾草绿
        CourseCardStyle(
            background: Color(light: Color(hex: 0xDCEAD9), dark: Color(hex: 0x213828)),
            foreground: Color(light: Color(hex: 0x2D5237), dark: Color(hex: 0xADD9B5)),
            accent: Color(hex: 0x628E6C)
        ),
        // 4. 燕麦奶杏
        CourseCardStyle(
            background: Color(light: Color(hex: 0xF4E7D4), dark: Color(hex: 0x3E301E)),
            foreground: Color(light: Color(hex: 0x734B1F), dark: Color(hex: 0xEDC998)),
            accent: Color(hex: 0xB68B56)
        ),
        // 5. 烟灰香芋
        CourseCardStyle(
            background: Color(light: Color(hex: 0xE7DEF0), dark: Color(hex: 0x322840)),
            foreground: Color(light: Color(hex: 0x4D3968), dark: Color(hex: 0xCFBCE8)),
            accent: Color(hex: 0x8670A3)
        ),
        // 6. 海盐薄荷
        CourseCardStyle(
            background: Color(light: Color(hex: 0xD6EAE7), dark: Color(hex: 0x1D3736)),
            foreground: Color(light: Color(hex: 0x235652), dark: Color(hex: 0x9FDAD4)),
            accent: Color(hex: 0x538E89)
        ),
        // 7. 陶土焦糖
        CourseCardStyle(
            background: Color(light: Color(hex: 0xF0DFD4), dark: Color(hex: 0x3E2A20)),
            foreground: Color(light: Color(hex: 0x6E3F26), dark: Color(hex: 0xE6B59A)),
            accent: Color(hex: 0xAF7558)
        ),
        // 8. 灰梅豆沙
        CourseCardStyle(
            background: Color(light: Color(hex: 0xEEDCE6), dark: Color(hex: 0x3C2332)),
            foreground: Color(light: Color(hex: 0x6C3451), dark: Color(hex: 0xE2AFC9)),
            accent: Color(hex: 0xA66788)
        ),
        // 9. 抹茶苔绿
        CourseCardStyle(
            background: Color(light: Color(hex: 0xE5ECD6), dark: Color(hex: 0x2C371E)),
            foreground: Color(light: Color(hex: 0x425622), dark: Color(hex: 0xC2D99B)),
            accent: Color(hex: 0x7E9453)
        ),
        // 10. 普鲁士灰靛
        CourseCardStyle(
            background: Color(light: Color(hex: 0xDFE3F2), dark: Color(hex: 0x262B42)),
            foreground: Color(light: Color(hex: 0x353E6C), dark: Color(hex: 0xB4BFEB)),
            accent: Color(hex: 0x6874A8)
        )
    ]

    static let coursePalette: [Color] = morandiCourseStyles.map(\.accent)
    static let morandiStyleNames: [String] = [
        "雾霾蓝", "枯玫瑰", "鼠尾草绿", "燕麦奶杏", "烟灰香芋",
        "海盐薄荷", "陶土焦糖", "灰梅豆沙", "抹茶苔绿", "普鲁士灰靛"
    ]

    private static let colorOverridesDefaultsKey = "ecut_course_color_overrides"

    static func canonicalCourseKey(name: String, teacher: String) -> String {
        let baseName = ScheduleAndExportUtils.normalizeCourseNameForMatch(name)
        let trimmedTeacher = teacher
            .precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTeacher = (trimmedTeacher.isEmpty || trimmedTeacher == "未知教师") ? "" : trimmedTeacher.lowercased()
        return cleanTeacher.isEmpty ? baseName : "\(baseName)|\(cleanTeacher)"
    }

    static func loadCourseColorOverrides() -> [String: Int] {
        guard let raw = UserDefaults.standard.dictionary(forKey: colorOverridesDefaultsKey) as? [String: Int] else {
            return [:]
        }
        var migrated = [String: Int]()
        var didMigrate = false
        for (rawKey, idx) in raw where (0..<morandiCourseStyles.count).contains(idx) {
            let nfcKey = rawKey.precomposedStringWithCanonicalMapping
            let singlePipeKey: String
            if nfcKey.contains("||") {
                singlePipeKey = nfcKey.replacingOccurrences(of: "||", with: "|")
                didMigrate = true
            } else {
                singlePipeKey = nfcKey
                if singlePipeKey != rawKey { didMigrate = true }
            }
            if migrated[singlePipeKey] == nil || nfcKey != rawKey {
                migrated[singlePipeKey] = idx
            }
        }
        if didMigrate {
            UserDefaults.standard.set(migrated, forKey: colorOverridesDefaultsKey)
        }
        return migrated
    }

    static func setCourseColorOverride(name: String, teacher: String, styleIndex: Int?) {
        var map = loadCourseColorOverrides()
        let key = canonicalCourseKey(name: name, teacher: teacher)
        let nameOnlyKey = ScheduleAndExportUtils.normalizeCourseNameForMatch(name)
        let cleanTeacher = teacher.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        let legacyDoublePipeKey = cleanTeacher.isEmpty ? nameOnlyKey : "\(nameOnlyKey)||\(cleanTeacher.lowercased())"
        if let idx = styleIndex, (0..<morandiCourseStyles.count).contains(idx) {
            map[key] = idx
            map.removeValue(forKey: legacyDoublePipeKey)
            if key != nameOnlyKey && (cleanTeacher.isEmpty || cleanTeacher == "未知教师") {
                map[nameOnlyKey] = idx
            }
        } else {
            map.removeValue(forKey: key)
            map.removeValue(forKey: legacyDoublePipeKey)
            map.removeValue(forKey: nameOnlyKey)
        }
        UserDefaults.standard.set(map, forKey: colorOverridesDefaultsKey)
    }

    static func courseColorOverrideIndex(name: String, teacher: String, overrides: [String: Int]? = nil) -> Int? {
        let map = overrides ?? loadCourseColorOverrides()
        let key = canonicalCourseKey(name: name, teacher: teacher)
        if let exact = map[key], (0..<morandiCourseStyles.count).contains(exact) {
            return exact
        }
        let nameOnlyKey = ScheduleAndExportUtils.normalizeCourseNameForMatch(name)
        if let fallback = map[nameOnlyKey], (0..<morandiCourseStyles.count).contains(fallback) {
            return fallback
        }
        return nil
    }

    private static func stableHashIndex(_ key: String, modulo: Int) -> Int {
        var hash: Int32 = 0
        for scalar in key.unicodeScalars {
            hash = Int32(truncatingIfNeeded: Int64(scalar.value) &+ (Int64(hash) << 5) &- Int64(hash))
        }
        return Int(abs(Int64(hash))) % max(1, modulo)
    }

    static func pickCourseStyle(_ courseName: String, teacher: String = "") -> CourseCardStyle {
        if let idx = courseColorOverrideIndex(name: courseName, teacher: teacher) {
            return morandiCourseStyles[idx]
        }
        let key = canonicalCourseKey(name: courseName, teacher: teacher)
        return morandiCourseStyles[stableHashIndex(key, modulo: morandiCourseStyles.count)]
    }

    static func pickCourseColor(_ courseName: String, teacher: String = "") -> Color {
        pickCourseStyle(courseName, teacher: teacher).accent
    }

    /// Assigns deterministic per-(course, teacher) Morandi styles, honoring explicit user color
    /// overrides first while ensuring unpinned adjacent courses avoid identical styles.
    static func assignNonAdjacentCourseStyles(
        courses: [CourseEntity],
        customOverrides: [String: Int]? = nil
    ) -> [String: CourseCardStyle] {
        let overrides = customOverrides ?? loadCourseColorOverrides()
        func keyFor(_ c: CourseEntity) -> String {
            let cleanTeacher = ScheduleAndExportUtils.sanitizeLocationAndTeacher(
                rawLocation: c.position,
                rawTeacher: c.teacher
            ).teacher
            return canonicalCourseKey(name: c.cleanName, teacher: cleanTeacher)
        }

        let timed = courses.filter { !$0.isPracticeCourse && $0.day != nil && !$0.sections.isEmpty }
        var grouped: [String: [CourseEntity]] = [:]
        for c in timed {
            grouped[keyFor(c), default: []].append(c)
        }
        for c in courses where c.isPracticeCourse {
            let k = keyFor(c)
            if grouped[k] == nil { grouped[k] = [c] }
        }

        var neighbors: [String: Set<String>] = [:]
        let keys = Array(grouped.keys)
        for i in 0..<keys.count {
            for j in (i + 1)..<keys.count {
                let kA = keys[i]
                let kB = keys[j]
                let listA = grouped[kA] ?? []
                let listB = grouped[kB] ?? []
                var isAdjacent = false
                outer: for a in listA {
                    guard let dA = a.day, let sA1 = a.sections.first, let sA2 = a.sections.last else { continue }
                    let wA = Set(a.weeks)
                    for b in listB {
                        guard let dB = b.day, let sB1 = b.sections.first, let sB2 = b.sections.last else { continue }
                        if !wA.isEmpty && !b.weeks.isEmpty && wA.isDisjoint(with: b.weeks) { continue }
                        let sameDayClose = (dA == dB) && (max(sA1, sB1) <= min(sA2, sB2) + 2)
                        let neighborDayOverlap = (abs(dA - dB) == 1) && (max(sA1, sB1) <= min(sA2, sB2))
                        if sameDayClose || neighborDayOverlap {
                            isAdjacent = true
                            break outer
                        }
                    }
                }
                if isAdjacent {
                    neighbors[kA, default: []].insert(kB)
                    neighbors[kB, default: []].insert(kA)
                }
            }
        }

        var assignedIndices: [String: Int] = [:]
        let total = morandiCourseStyles.count

        // Pin user-chosen custom colors first so adjacent auto-colored courses respect them.
        for k in keys {
            if let pinned = overrides[k], (0..<total).contains(pinned) {
                assignedIndices[k] = pinned
            } else if let namePart = k.components(separatedBy: "|").first,
                      let namePinned = overrides[namePart],
                      (0..<total).contains(namePinned) {
                assignedIndices[k] = namePinned
            }
        }

        let orderedUnpinned = keys.filter { assignedIndices[$0] == nil }.sorted {
            let degA = neighbors[$0]?.count ?? 0
            let degB = neighbors[$1]?.count ?? 0
            return degA != degB ? degA > degB : $0 < $1
        }

        for (seqIdx, k) in orderedUnpinned.enumerated() {
            let usedByNeighbors = Set((neighbors[k] ?? []).compactMap { assignedIndices[$0] })
            let startIdx = (stableHashIndex(k, modulo: total) + seqIdx) % total
            var chosen = startIdx
            for step in 0..<total {
                let candidate = (startIdx + step * 3) % total
                if !usedByNeighbors.contains(candidate) {
                    chosen = candidate
                    break
                }
            }
            assignedIndices[k] = chosen
        }

        var result: [String: CourseCardStyle] = [:]
        for (k, idx) in assignedIndices {
            result[k] = morandiCourseStyles[idx]
        }
        return result
    }

    static func assignNonAdjacentCourseColors(courses: [CourseEntity]) -> [String: Color] {
        assignNonAdjacentCourseStyles(courses: courses).mapValues(\.accent)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }
}

// MARK: - Shared Card & Empty State Components

struct EcutCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 14
    var background: Color = EcutTheme.cardSurface
    var borderColor: Color? = EcutTheme.borderSubtle

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(borderColor ?? .clear, lineWidth: 0.6)
            )
    }
}

extension View {
    func ecutCard(cornerRadius: CGFloat = 14, background: Color = EcutTheme.cardSurface, borderColor: Color? = EcutTheme.borderSubtle) -> some View {
        modifier(EcutCardModifier(cornerRadius: cornerRadius, background: background, borderColor: borderColor))
    }
}

struct EmptySyncStateCard: View {
    let icon: String
    let title: String
    let subtitle: String
    let buttonLabel: String
    var secondaryLabel: String? = nil
    let onAction: () -> Void
    var onSecondaryAction: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(EcutTheme.brandPrimary.opacity(0.12))
                    .frame(width: 58, height: 58)
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(EcutTheme.brandPrimary)
            }

            Text(title)
                .font(.headline.weight(.bold))
                .foregroundStyle(EcutTheme.textPrimary)
                .multilineTextAlignment(.center)

            Text(subtitle)
                .font(.caption)
                .foregroundStyle(EcutTheme.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)

            VStack(spacing: 8) {
                Button(action: onAction) {
                    Text(buttonLabel)
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(EcutTheme.brandPrimary))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                if let secLabel = secondaryLabel, let secAction = onSecondaryAction {
                    Button(action: secAction) {
                        Text(secLabel)
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(EcutTheme.cardSecondary))
                            .foregroundStyle(EcutTheme.brandPrimary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
        .ecutCard(cornerRadius: 18)
        .padding(.horizontal, 16)
    }
}
