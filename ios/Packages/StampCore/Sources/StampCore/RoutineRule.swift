import Foundation

public enum RoutineFreq: String, Codable, CaseIterable, Sendable {
    case daily, weekly, monthly, yearly, once, anytime

    public var sectionTitle: String {
        switch self {
        case .daily: "日ごとのやること"
        case .weekly: "週ごとのやること"
        case .monthly: "月ごとのやること"
        case .yearly: "年ごとのやること"
        case .once: "1回だけのやること"
        case .anytime: "いつでもやること"
        }
    }
}

public enum RoutineRuleProblem: String, Sendable {
    case rule, freq, interval, weekdays, monthDay = "month_day", weekOfMonth = "week_of_month"
    case weekday, month, startDate = "start_date", until, count, combination
}

public struct RoutineRule: Codable, Equatable, Sendable {
    public var freq: RoutineFreq
    public var interval: Int
    public var weekdays: [Int]?
    public var monthDay: Int?
    public var weekOfMonth: Int?
    public var weekday: Int?
    public var month: Int?
    public var startDate: FamilyDay
    public var until: FamilyDay?
    public var count: Int?

    public init(freq: RoutineFreq, interval: Int = 1, weekdays: [Int]? = nil,
                monthDay: Int? = nil, weekOfMonth: Int? = nil, weekday: Int? = nil,
                month: Int? = nil, startDate: FamilyDay, until: FamilyDay? = nil, count: Int? = nil) {
        self.freq = freq
        self.interval = interval
        self.weekdays = weekdays?.sorted()
        self.monthDay = monthDay
        self.weekOfMonth = weekOfMonth
        self.weekday = weekday
        self.month = month
        self.startDate = startDate
        self.until = until
        self.count = count
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case freq, interval, weekdays, monthDay = "month_day", weekOfMonth = "week_of_month"
        case weekday, month, startDate = "start_date", until, count
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        freq = try container.decode(RoutineFreq.self, forKey: .freq)
        interval = try container.decode(Int.self, forKey: .interval)
        weekdays = try container.decodeIfPresent([Int].self, forKey: .weekdays)?.sorted()
        monthDay = try container.decodeIfPresent(Int.self, forKey: .monthDay)
        weekOfMonth = try container.decodeIfPresent(Int.self, forKey: .weekOfMonth)
        weekday = try container.decodeIfPresent(Int.self, forKey: .weekday)
        month = try container.decodeIfPresent(Int.self, forKey: .month)
        func date(_ key: CodingKeys) throws -> FamilyDay? {
            guard let value = try container.decodeIfPresent(String.self, forKey: key) else { return nil }
            guard let day = FamilyDay(isoDate: value) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "Invalid family date")
            }
            return day
        }
        guard let start = try date(.startDate) else {
            throw DecodingError.valueNotFound(String.self, .init(codingPath: decoder.codingPath, debugDescription: "start_date is required"))
        }
        startDate = start
        until = try date(.until)
        count = try container.decodeIfPresent(Int.self, forKey: .count)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(freq, forKey: .freq)
        try container.encode(interval, forKey: .interval)
        try container.encode(weekdays?.sorted(), forKey: .weekdays)
        try container.encode(monthDay, forKey: .monthDay)
        try container.encode(weekOfMonth, forKey: .weekOfMonth)
        try container.encode(weekday, forKey: .weekday)
        try container.encode(month, forKey: .month)
        try container.encode(startDate.isoDate, forKey: .startDate)
        try container.encode(until?.isoDate, forKey: .until)
        try container.encode(count, forKey: .count)
    }

    public func validate() -> RoutineRuleProblem? {
        let fixed = freq == .once || freq == .anytime
        if !(1...99).contains(interval) || (fixed && interval != 1) { return .interval }
        if freq == .weekly {
            guard let weekdays, !weekdays.isEmpty, weekdays.allSatisfy({ (1...7).contains($0) }),
                  Set(weekdays).count == weekdays.count else { return .weekdays }
        } else if weekdays != nil { return .weekdays }
        if let monthDay {
            if (freq != .monthly && freq != .yearly) || !(1...31).contains(monthDay) { return .monthDay }
            if freq == .yearly, let month, (1...12).contains(month),
               monthDay > FamilyDay.daysInMonth(year: 2000, month: month) { return .monthDay }
        } else if freq == .yearly { return .monthDay }
        if let weekOfMonth, freq != .monthly || !([-1] + Array(1...5)).contains(weekOfMonth) { return .weekOfMonth }
        if let weekday, freq != .monthly || !(1...7).contains(weekday) { return .weekday }
        if freq == .yearly {
            guard let month, (1...12).contains(month) else { return .month }
        } else if month != nil { return .month }
        if !(2000...2099).contains(startDate.year) { return .startDate }
        if let until, fixed || until < startDate || until.year > 2099 { return .until }
        if let count, fixed || !(1...999).contains(count) { return .count }
        if freq == .monthly {
            if (weekOfMonth == nil) != (weekday == nil) { return .combination }
            if (monthDay != nil) == (weekOfMonth != nil) { return .combination }
        }
        if until != nil && count != nil { return .combination }
        return nil
    }
}
