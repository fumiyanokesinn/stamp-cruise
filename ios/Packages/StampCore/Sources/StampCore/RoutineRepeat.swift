import Foundation

public enum RoutineWeekday: Int, CaseIterable, Codable, Sendable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday

    public static let displayOrder: [Self] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
    public var symbol: String {
        switch self {
        case .monday: "月"
        case .tuesday: "火"
        case .wednesday: "水"
        case .thursday: "木"
        case .friday: "金"
        case .saturday: "土"
        case .sunday: "日"
        }
    }
    public var title: String { "\(symbol)曜日" }
}

public struct RoutinePreset: Equatable, Sendable {
    public let rule: RoutineRule
    public var title: String { RoutineRepeat.summary(rule) }

    public init(rule: RoutineRule) { self.rule = rule }
}

public enum RoutineRepeat: Sendable {
    public static func presets(start: FamilyDay) -> [RoutinePreset] {
        var rules = [
            RoutineRule(freq: .once, startDate: start),
            RoutineRule(freq: .daily, startDate: start),
            RoutineRule(freq: .weekly, weekdays: [start.isoWeekday], startDate: start),
            RoutineRule(freq: .monthly, weekOfMonth: (start.day + 6) / 7, weekday: start.isoWeekday, startDate: start)
        ]
        if start.day + 7 > FamilyDay.daysInMonth(year: start.year, month: start.month) {
            rules.append(RoutineRule(freq: .monthly, weekOfMonth: -1, weekday: start.isoWeekday, startDate: start))
        }
        rules += [
            RoutineRule(freq: .monthly, monthDay: start.day, startDate: start),
            RoutineRule(freq: .yearly, monthDay: start.day, month: start.month, startDate: start),
            RoutineRule(freq: .weekly, weekdays: [1, 2, 3, 4, 5], startDate: start),
            RoutineRule(freq: .anytime, startDate: start)
        ]
        return rules.map { RoutinePreset(rule: $0) }
    }

    public static func matchingPreset(_ rule: RoutineRule) -> RoutinePreset? {
        presets(start: rule.startDate).first { $0.rule == rule }
    }

    /// カスタムの間隔の文。1 は「毎日」、2 以上は「2 週間ごと」の形
    public static func intervalSentence(unit: RoutineCustomDraft.Unit, interval: Int) -> String {
        switch unit {
        case .day: interval == 1 ? "毎日" : "\(interval) 日ごと"
        case .week: interval == 1 ? "毎週" : "\(interval) 週間ごと"
        case .month: interval == 1 ? "毎月" : "\(interval) か月ごと"
        case .year: interval == 1 ? "毎年" : "\(interval) 年ごと"
        }
    }

    public static func summary(_ rule: RoutineRule) -> String {
        let text: String
        switch rule.freq {
        case .once: text = "繰り返さない"
        case .anytime: text = "いつでも（決まった日なし）"
        case .daily: text = rule.interval == 1 ? "毎日" : "\(rule.interval) 日ごと"
        case .weekly:
            let days = RoutineWeekday.displayOrder.filter { rule.weekdays?.contains($0.rawValue) == true }
            let weekdays: String
            if Set(rule.weekdays ?? []) == Set(1...5) {
                weekdays = "平日（月〜金）"
            } else if days.count == 1 {
                weekdays = days[0].title
            } else {
                weekdays = days.map(\.symbol).joined(separator: "・")
            }
            text = (rule.interval == 1 ? "毎週 " : "\(rule.interval) 週間ごとの ") + weekdays
        case .monthly:
            let choice: String
            if let day = rule.monthDay {
                choice = "\(day) 日"
            } else {
                let weekday = rule.weekday.flatMap(RoutineWeekday.init(rawValue:))?.title ?? ""
                choice = rule.weekOfMonth == -1 ? "最後の\(weekday)" : "第 \(rule.weekOfMonth ?? 1) \(weekday)"
            }
            text = (rule.interval == 1 ? "毎月 " : "\(rule.interval) か月ごとの ") + choice
        case .yearly:
            text = (rule.interval == 1 ? "毎年 " : "\(rule.interval) 年ごとの ") + "\(rule.month ?? 1)月\(rule.monthDay ?? 1)日"
        }
        if let until = rule.until { return text + "・\(until.year)年\(until.month)月\(until.day)日まで" }
        if let count = rule.count { return text + "・\(count) 回" }
        return text
    }
}
