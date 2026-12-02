import Foundation

/// 押印の丸を指すキー（ルーティン × 担当者）
public struct SlotKey: Sendable, Hashable {
    public let routineId: UUID
    public let memberId: UUID

    public init(routineId: UUID, memberId: UUID) {
        self.routineId = routineId
        self.memberId = memberId
    }
}

public struct HomeSlot: Sendable, Equatable {
    public let key: SlotKey
    public let memberName: String

    public init(key: SlotKey, memberName: String) {
        self.key = key
        self.memberName = memberName
    }
}

public struct HomeRow: Sendable, Equatable {
    public let routineId: UUID
    public let title: String
    public let icon: String
    public let slots: [HomeSlot]

    public init(routineId: UUID, title: String, icon: String, slots: [HomeSlot]) {
        self.routineId = routineId
        self.title = title
        self.icon = icon
        self.slots = slots
    }
}

/// ホームの並び。押印状態は持たない（HomeStore が持つ）。
public struct HomeSnapshot: Sendable, Equatable {
    public let rows: [HomeRow]

    /// 行はアーカイブされていないルーティンの (sortOrder, id) 順、丸はメンバーの (createdAt, id) 順。
    /// 担当者 0 人の行は出さない。
    public static func build(from data: HomeData) -> HomeSnapshot {
        let members = data.members.sorted {
            ($0.createdAt, $0.id.uuidString.lowercased()) < ($1.createdAt, $1.id.uuidString.lowercased())
        }
        let routines = data.routines
            .filter { $0.archivedAt == nil }
            .sorted {
                ($0.sortOrder, $0.id.uuidString.lowercased()) < ($1.sortOrder, $1.id.uuidString.lowercased())
            }
        let rows = routines.compactMap { routine -> HomeRow? in
            let assigned = Set(data.assignees.filter { $0.routineId == routine.id }.map(\.memberId))
            let slots = members
                .filter { assigned.contains($0.id) }
                .map { HomeSlot(key: SlotKey(routineId: routine.id, memberId: $0.id), memberName: $0.displayName) }
            guard !slots.isEmpty else { return nil }
            return HomeRow(routineId: routine.id, title: routine.title, icon: routine.icon, slots: slots)
        }
        return HomeSnapshot(rows: rows)
    }
}
