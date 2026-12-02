import Foundation

public struct RoutineCustomDraft: Equatable, Sendable {
    public enum Unit: String, CaseIterable, Sendable {
        case day, week, month, year
        public var title: String {
            switch self {
            case .day: "日"
            case .week: "週"
            case .month: "月"
            case .year: "年"
            }
        }
    }

    public enum MonthChoice: Equatable, Sendable {
        case day(Int)
        case nth(Int, weekday: Int)
        case last(weekday: Int)
    }

    public struct YearChoice: Equatable, Sendable {
        public let month: Int
        public let day: Int
        public init(month: Int, day: Int) { self.month = month; self.day = day }
    }

    public enum End: Equatable, Sendable {
        case none
        case until(FamilyDay)
        case count(Int)
    }

    public var interval: Int
    public var unit: Unit
    public var weekdays: [Int]
    public var monthChoice: MonthChoice
    public var yearMonth: Int
    public var yearDay: Int
    public var end: End

    public init(rule: RoutineRule) {
        interval = rule.freq == .once || rule.freq == .anytime ? 1 : rule.interval
        switch rule.freq {
        case .weekly: unit = .week
        case .monthly: unit = .month
        case .yearly: unit = .year
        default: unit = .day
        }
        weekdays = rule.weekdays ?? [rule.startDate.isoWeekday]
        if let day = rule.monthDay, rule.freq == .monthly {
            monthChoice = .day(day)
        } else if let week = rule.weekOfMonth, let weekday = rule.weekday {
            monthChoice = week == -1 ? .last(weekday: weekday) : .nth(week, weekday: weekday)
        } else {
            monthChoice = .day(rule.startDate.day)
        }
        yearMonth = rule.month ?? rule.startDate.month
        yearDay = rule.freq == .yearly ? rule.monthDay ?? rule.startDate.day : rule.startDate.day
        if let until = rule.until { end = .until(until) }
        else if let count = rule.count { end = .count(count) }
        else { end = .none }
    }

    public func rule(start: FamilyDay) -> RoutineRule {
        var rule = RoutineRule(freq: .daily, interval: interval, startDate: start)
        switch unit {
        case .day: break
        case .week:
            rule.freq = .weekly
            rule.weekdays = weekdays.sorted()
        case .month:
            rule.freq = .monthly
            switch monthChoice {
            case .day(let day): rule.monthDay = day
            case .nth(let week, let weekday): rule.weekOfMonth = week; rule.weekday = weekday
            case .last(let weekday): rule.weekOfMonth = -1; rule.weekday = weekday
            }
        case .year:
            rule.freq = .yearly
            rule.month = yearMonth
            rule.monthDay = yearDay
        }
        switch end {
        case .none: break
        case .until(let until): rule.until = until
        case .count(let count): rule.count = count
        }
        return rule
    }

    /// 単位を選び直したときだけ、開始日から初期値を作る。
    public mutating func selectUnit(_ unit: Unit, start: FamilyDay) {
        guard self.unit != unit else { return }
        self.unit = unit
        switch unit {
        case .day: break
        case .week: weekdays = [start.isoWeekday]
        case .month: monthChoice = .day(start.day)
        case .year: yearMonth = start.month; yearDay = start.day
        }
    }

    public func monthChoices(start: FamilyDay) -> [MonthChoice] {
        var choices: [MonthChoice] = [
            .day(start.day), .nth((start.day + 6) / 7, weekday: start.isoWeekday), .last(weekday: start.isoWeekday)
        ]
        if !choices.contains(monthChoice) { choices.append(monthChoice) }
        return choices
    }

    public func yearChoices(start: FamilyDay) -> [YearChoice] {
        let initial = YearChoice(month: start.month, day: start.day)
        let current = YearChoice(month: yearMonth, day: yearDay)
        return initial == current ? [initial] : [initial, current]
    }
}
