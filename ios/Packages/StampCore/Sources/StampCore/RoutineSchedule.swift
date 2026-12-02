import Foundation

/// 編集中の表示用。押印の可否と全達成はサーバーが決める。
public enum RoutineSchedule: Sendable {
    public static func isScheduled(_ rule: RoutineRule, on day: FamilyDay) -> Bool {
        guard rule.validate() == nil, day >= rule.startDate else { return false }
        if rule.freq == .anytime { return true }
        return occurrences(rule, from: day, through: day, limit: 1).first == day
    }

    public static func isFinished(_ rule: RoutineRule, today: FamilyDay) -> Bool {
        guard rule.validate() == nil else { return false }
        if let until = rule.until { return until < today }
        if rule.freq == .once { return rule.startDate < today }
        if let count = rule.count {
            let days = occurrences(rule, from: rule.startDate, limit: count)
            return days.count == count && days.last! < today
        }
        return false
    }

    public static func nextDays(_ rule: RoutineRule, today: FamilyDay, limit: Int = 4) -> [FamilyDay] {
        guard rule.validate() == nil, rule.freq != .anytime, limit > 0 else { return [] }
        return occurrences(rule, from: max(rule.startDate, today), limit: limit)
    }

    private static func occurrences(
        _ rule: RoutineRule, from lower: FamilyDay, through upper: FamilyDay? = nil, limit: Int
    ) -> [FamilyDay] {
        let ceiling = min(upper ?? FamilyDay.make(year: 9999, month: 12, day: 31)!,
                          rule.until ?? FamilyDay.make(year: 9999, month: 12, day: 31)!)
        guard lower <= ceiling else { return [] }
        // 回数のある規則だけ開始日から数える。それ以外は表示範囲の周期へ直接進む。
        let anchor = rule.count == nil ? max(lower, rule.startDate) : rule.startDate
        var results: [FamilyDay] = []
        var ordinal = 0
        func accept(_ day: FamilyDay) -> Bool {
            if day < rule.startDate { return false }
            if day > ceiling { return true }
            ordinal += 1
            if let count = rule.count, ordinal > count { return true }
            if day >= lower { results.append(day) }
            return results.count >= limit || ordinal == rule.count
        }
        switch rule.freq {
        case .once:
            _ = accept(rule.startDate)
        case .anytime:
            break
        case .daily:
            let delta = rule.startDate.distance(to: anchor)
            var offset = ((delta + rule.interval - 1) / rule.interval) * rule.interval
            let lastOffset = rule.startDate.distance(to: ceiling)
            while offset <= lastOffset {
                if accept(rule.startDate.adding(days: offset)) { break }
                offset += rule.interval
            }
        case .weekly:
            let startMonday = rule.startDate.adding(days: 1 - rule.startDate.isoWeekday)
            let weeks = startMonday.distance(to: anchor) / 7
            var offset = (weeks / rule.interval) * rule.interval * 7
            let lastOffset = startMonday.distance(to: ceiling)
            while offset <= lastOffset {
                for weekday in rule.weekdays!.sorted() {
                    let dayOffset = offset + weekday - 1
                    if dayOffset > lastOffset { return results }
                    if accept(startMonday.adding(days: dayOffset)) { return results }
                }
                offset += rule.interval * 7
            }
        case .monthly:
            let delta = (anchor.year - rule.startDate.year) * 12 + anchor.month - rule.startDate.month
            var offset = (delta / rule.interval) * rule.interval
            let lastOffset = (ceiling.year - rule.startDate.year) * 12 + ceiling.month - rule.startDate.month
            while offset <= lastOffset {
                let absolute = rule.startDate.year * 12 + rule.startDate.month - 1 + offset
                if let candidate = monthlyDay(rule, year: absolute / 12, month: absolute % 12 + 1),
                   accept(candidate) { break }
                offset += rule.interval
            }
        case .yearly:
            var offset = ((anchor.year - rule.startDate.year) / rule.interval) * rule.interval
            while rule.startDate.year + offset <= ceiling.year {
                let year = rule.startDate.year + offset
                let day = min(rule.monthDay!, FamilyDay.daysInMonth(year: year, month: rule.month!))
                if let candidate = FamilyDay.make(year: year, month: rule.month!, day: day), accept(candidate) { break }
                offset += rule.interval
            }
        }
        return results
    }

    private static func monthlyDay(_ rule: RoutineRule, year: Int, month: Int) -> FamilyDay? {
        let last = FamilyDay.daysInMonth(year: year, month: month)
        if let monthDay = rule.monthDay {
            return FamilyDay.make(year: year, month: month, day: min(monthDay, last))
        }
        let weekday = rule.weekday!
        let day: Int
        if rule.weekOfMonth == -1 {
            let lastDay = FamilyDay.make(year: year, month: month, day: last)!
            day = last - (lastDay.isoWeekday - weekday + 7) % 7
        } else {
            let first = FamilyDay.make(year: year, month: month, day: 1)!
            day = 1 + (weekday - first.isoWeekday + 7) % 7 + (rule.weekOfMonth! - 1) * 7
        }
        guard day <= last else { return nil }
        return FamilyDay.make(year: year, month: month, day: day)
    }
}
