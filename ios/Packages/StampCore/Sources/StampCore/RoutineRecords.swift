import Foundation

public struct RoutineItem: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let title: String
    public let icon: String
    public let rule: RoutineRule
    public let timeOfDay: String?
    public let sortOrder: Int
    public let assigneeIds: [UUID]

    public init(id: UUID, title: String, icon: String, rule: RoutineRule,
                timeOfDay: String?, sortOrder: Int, assigneeIds: [UUID]) {
        self.id = id
        self.title = title
        self.icon = icon
        self.rule = rule
        self.timeOfDay = timeOfDay
        self.sortOrder = sortOrder
        self.assigneeIds = assigneeIds
    }
}

public struct RoutineValues: Sendable, Equatable {
    public let title: String
    public let icon: String
    public let rule: RoutineRule
    public let timeOfDay: String?
    public let assigneeIds: [UUID]

    public init(title: String, icon: String, rule: RoutineRule, timeOfDay: String?, assigneeIds: [UUID]) {
        self.title = title
        self.icon = icon
        self.rule = rule
        self.timeOfDay = timeOfDay
        self.assigneeIds = assigneeIds
    }
}

public struct RoutineListData: Sendable, Equatable {
    public let familyId: UUID
    public let today: FamilyDay
    public let members: [MemberRecord]
    public let ownMemberId: UUID
    public let routines: [RoutineItem]

    public init(familyId: UUID, today: FamilyDay, members: [MemberRecord],
                ownMemberId: UUID, routines: [RoutineItem]) {
        self.familyId = familyId
        self.today = today
        self.members = members
        self.ownMemberId = ownMemberId
        self.routines = routines
    }
}
