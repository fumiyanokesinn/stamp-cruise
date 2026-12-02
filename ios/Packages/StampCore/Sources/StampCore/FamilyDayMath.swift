import Foundation

extension FamilyDay: Comparable {
    public static func < (lhs: FamilyDay, rhs: FamilyDay) -> Bool { lhs.isoDate < rhs.isoDate }

    public var year: Int { Int(isoDate.prefix(4))! }
    public var month: Int { Int(isoDate.dropFirst(5).prefix(2))! }
    public var day: Int { Int(isoDate.suffix(2))! }
    public var isoWeekday: Int { (Self.utc.component(.weekday, from: utcDate) + 5) % 7 + 1 }
    public var shortHeading: String { "\(month)/\(day)(\(RoutineWeekday(rawValue: isoWeekday)!.symbol))" }
    public var longHeading: String { "\(year)年\(month)月\(day)日(\(RoutineWeekday(rawValue: isoWeekday)!.symbol))" }

    /// Gregorian・UTC の暦で加算する。結果は FamilyDay が表せる年（1〜9999）であること。
    public func adding(days: Int) -> FamilyDay {
        Self.from(Self.utc.date(byAdding: .day, value: days, to: utcDate)!)!
    }

    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }
    var utcDate: Date { Self.utc.date(from: DateComponents(year: year, month: month, day: day))! }
    static func from(_ date: Date) -> FamilyDay? {
        let parts = utc.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, (1...9999).contains(year), let month = parts.month, let day = parts.day else { return nil }
        return FamilyDay(isoDate: String(format: "%04d-%02d-%02d", year, month, day))
    }
    static func make(year: Int, month: Int, day: Int) -> FamilyDay? {
        FamilyDay(isoDate: String(format: "%04d-%02d-%02d", year, month, day))
    }
    static func daysInMonth(year: Int, month: Int) -> Int {
        let date = utc.date(from: DateComponents(year: year, month: month, day: 1))!
        return utc.range(of: .day, in: .month, for: date)!.count
    }
    func distance(to other: FamilyDay) -> Int {
        Self.utc.dateComponents([.day], from: utcDate, to: other.utcDate).day!
    }
}
