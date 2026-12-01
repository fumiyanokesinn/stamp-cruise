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
}
