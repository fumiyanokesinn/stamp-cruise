import Foundation
import StampCore

/// D-200 の seed 相当（4 ルーティン・3 メンバー）。配列はわざと並び順と違う順にしてある。
enum Seed {
    static func id(_ prefix: Int, _ number: Int) -> UUID {
        UUID(uuidString: "\(prefix)0000000-0000-4000-8000-00000000000\(number)")!
    }

    static let papa = id(2, 1)
    static let mama = id(2, 2)
    static let child = id(2, 3)
    static let water = id(3, 1)
    static let stretch = id(3, 2)
    static let sleep = id(3, 3)
    static let book = id(3, 4)

    static let today = FamilyDay(isoDate: "2026-12-01")!
    /// today の日中（Asia/Tokyo 12:00）。日付の変わり目（12-02 04:00）より前に固定し、実際の時計に依らないようにする
    static let beforeDayStart = Date(timeIntervalSince1970: 1_796_094_000)

    static func member(_ id: UUID, _ name: String, createdAt: TimeInterval) -> MemberRecord {
        MemberRecord(
            id: id, userId: nil, displayName: name, role: "adult",
            createdAt: Date(timeIntervalSince1970: createdAt)
        )
    }

    static func routine(_ id: UUID, _ title: String, order: Int, archivedAt: Date? = nil) -> RoutineRecord {
        RoutineRecord(id: id, title: title, icon: "icon-\(order)", sortOrder: order, archivedAt: archivedAt)
    }

    static let members = [
        member(child, "こども", createdAt: 300),
        member(papa, "パパ", createdAt: 100),
        member(mama, "ママ", createdAt: 200)
    ]

    static let routines = [
        routine(sleep, "早めに寝る", order: 3),
        routine(water, "水を飲む", order: 1),
        routine(book, "絵本を読む", order: 4),
        routine(stretch, "ストレッチ", order: 2)
    ]

    static let assignees = [
        AssigneeRecord(routineId: sleep, memberId: child),
        AssigneeRecord(routineId: book, memberId: mama),
        AssigneeRecord(routineId: sleep, memberId: mama),
        AssigneeRecord(routineId: water, memberId: mama),
        AssigneeRecord(routineId: sleep, memberId: papa),
        AssigneeRecord(routineId: stretch, memberId: papa)
    ]

    static func data(
        today: FamilyDay = today,
        members: [MemberRecord] = members,
        routines: [RoutineRecord] = routines,
        assignees: [AssigneeRecord] = assignees,
        stamps: [StampRecord] = [],
        timeZoneIdentifier: String = "Asia/Tokyo",
        dayStartHour: Int = 4
    ) -> HomeData {
        HomeData(
            today: today, members: members, routines: routines, assignees: assignees, stamps: stamps,
            timeZoneIdentifier: timeZoneIdentifier, dayStartHour: dayStartHour
        )
    }
}
