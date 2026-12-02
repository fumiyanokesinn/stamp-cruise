import Foundation

public struct MemberRecord: Sendable, Equatable {
    public let id: UUID
    public let userId: UUID?
    public let displayName: String
    public let role: String
    public let createdAt: Date

    public init(id: UUID, userId: UUID?, displayName: String, role: String, createdAt: Date) {
        self.id = id
        self.userId = userId
        self.displayName = displayName
        self.role = role
        self.createdAt = createdAt
    }
}

public struct RoutineRecord: Sendable, Equatable {
    public let id: UUID
    public let title: String
    public let icon: String
    public let sortOrder: Int
    public let archivedAt: Date?

    public init(id: UUID, title: String, icon: String, sortOrder: Int, archivedAt: Date?) {
        self.id = id
        self.title = title
        self.icon = icon
        self.sortOrder = sortOrder
        self.archivedAt = archivedAt
    }
}

public struct AssigneeRecord: Sendable, Equatable {
    public let routineId: UUID
    public let memberId: UUID

    public init(routineId: UUID, memberId: UUID) {
        self.routineId = routineId
        self.memberId = memberId
    }
}

public struct StampRecord: Sendable, Equatable {
    public let routineId: UUID
    public let memberId: UUID
    /// "yyyy-MM-dd"
    public let date: String

    public init(routineId: UUID, memberId: UUID, date: String) {
        self.routineId = routineId
        self.memberId = memberId
        self.date = date
    }
}

public struct HomeData: Sendable, Equatable {
    public let today: FamilyDay
    public let members: [MemberRecord]
    public let routines: [RoutineRecord]
    public let assignees: [AssigneeRecord]
    public let stamps: [StampRecord]
    /// 家族の時刻帯（families.timezone）
    public let timeZoneIdentifier: String
    /// 家族の日付が変わる時（families.day_start_hour）
    public let dayStartHour: Int

    public init(
        today: FamilyDay,
        members: [MemberRecord],
        routines: [RoutineRecord],
        assignees: [AssigneeRecord],
        stamps: [StampRecord],
        timeZoneIdentifier: String,
        dayStartHour: Int
    ) {
        self.today = today
        self.members = members
        self.routines = routines
        self.assignees = assignees
        self.stamps = stamps
        self.timeZoneIdentifier = timeZoneIdentifier
        self.dayStartHour = dayStartHour
    }
}
