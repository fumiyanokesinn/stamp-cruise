import Foundation

/// 家族の「今日」。サーバーが返す "yyyy-MM-dd" を持つ（端末の時計・時刻帯を使わない）。
public struct FamilyDay: Sendable, Equatable {
    public let isoDate: String
    /// 例「12月1日(火)」
    public let heading: String

    public init?(isoDate: String) {
        let parts = isoDate.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.count) == [4, 2, 2],
              parts.allSatisfy({ $0.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) } })
        else { return nil }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let requested = DateComponents(year: numbers[0], month: numbers[1], day: numbers[2])
        guard let date = calendar.date(from: requested) else { return nil }
        // Calendar は 2/30 などを繰り上げるので、往復して一致するものだけ受ける
        let actual = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        guard actual.year == requested.year, actual.month == requested.month, actual.day == requested.day,
              let weekday = actual.weekday
        else { return nil }

        let weekdays = ["日", "月", "火", "水", "木", "金", "土"]
        self.isoDate = isoDate
        self.heading = "\(numbers[1])月\(numbers[2])日(\(weekdays[weekday - 1]))"
    }

    /// この日の翌日の day_start_hour:00（家族の時刻帯）。時刻帯が不正なら nil。
    /// 存在しない時刻（夏時間の飛び）は次の有効な時刻。
    public func nextStart(timeZoneIdentifier: String, dayStartHour: Int) -> Date? {
        guard let timeZone = TimeZone(identifier: timeZoneIdentifier) else { return nil }
        let parts = isoDate.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // 翌日の日付は時刻帯に依らず暦だけで決まるので、UTC の暦で 1 日足す
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        guard let thisDay = utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let nextDay = utc.date(byAdding: .day, value: 1, to: thisDay)
        else { return nil }
        let next = utc.dateComponents([.year, .month, .day], from: nextDay)
        let components = DateComponents(
            year: next.year, month: next.month, day: next.day, hour: dayStartHour, minute: 0, second: 0
        )
        return calendar.nextDate(
            after: calendar.date(byAdding: .day, value: -1, to: nextDay) ?? nextDay,
            matching: components,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        )
    }
}
