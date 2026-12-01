import Foundation
import StampCore
import XCTest

final class HomeSnapshotTests: XCTestCase {
    func testRowsFollowSortOrderAndSlotsFollowMemberOrder() {
        let rows = HomeSnapshot.build(from: Seed.data()).rows

        XCTAssertEqual(rows.map(\.title), ["水を飲む", "ストレッチ", "早めに寝る", "絵本を読む"])
        XCTAssertEqual(rows.map(\.routineId), [Seed.water, Seed.stretch, Seed.sleep, Seed.book])
        XCTAssertEqual(rows.map(\.icon), ["icon-1", "icon-2", "icon-3", "icon-4"])
        XCTAssertEqual(
            rows.map { $0.slots.map(\.memberName) },
            [["ママ"], ["パパ"], ["パパ", "ママ", "こども"], ["ママ"]]
        )
        XCTAssertEqual(
            rows[2].slots.map(\.key),
            [Seed.papa, Seed.mama, Seed.child].map { SlotKey(routineId: Seed.sleep, memberId: $0) }
        )
    }

    func testSortOrderWinsOverId() {
        let last = Seed.id(3, 9)
        let routines = Seed.routines + [Seed.routine(last, "先頭のやること", order: 0)]
        let assignees = Seed.assignees + [AssigneeRecord(routineId: last, memberId: Seed.mama)]
        let rows = HomeSnapshot.build(from: Seed.data(routines: routines, assignees: assignees)).rows

        XCTAssertEqual(rows.map(\.routineId), [last, Seed.water, Seed.stretch, Seed.sleep, Seed.book])
        XCTAssertEqual(
            rows.first,
            HomeRow(
                routineId: last, title: "先頭のやること", icon: "icon-0",
                slots: [HomeSlot(key: SlotKey(routineId: last, memberId: Seed.mama), memberName: "ママ")]
            )
        )
    }

    func testMembersWithSameCreatedAtAreOrderedById() {
        let members = [
            Seed.member(Seed.child, "こども", createdAt: 100),
            Seed.member(Seed.mama, "ママ", createdAt: 100),
            // id は最大でも createdAt が古ければ先頭
            Seed.member(Seed.id(9, 9), "おとな", createdAt: 50),
            Seed.member(Seed.papa, "パパ", createdAt: 100)
        ]
        let assignees = members.map { AssigneeRecord(routineId: Seed.sleep, memberId: $0.id) }
        let rows = HomeSnapshot.build(from: Seed.data(members: members, assignees: assignees)).rows

        XCTAssertEqual(rows.first?.slots.map(\.memberName), ["おとな", "パパ", "ママ", "こども"])
    }

    func testRoutinesWithSameSortOrderAreOrderedById() {
        let routines = [
            Seed.routine(Seed.stretch, "ストレッチ", order: 1),
            Seed.routine(Seed.water, "水を飲む", order: 1)
        ]
        let rows = HomeSnapshot.build(from: Seed.data(routines: routines)).rows

        XCTAssertEqual(rows.map(\.routineId), [Seed.water, Seed.stretch])
    }

    func testArchivedAndUnassignedRoutinesAreHidden() {
        let archived = Seed.id(3, 8)
        let unassigned = Seed.id(3, 9)
        let routines = Seed.routines + [
            Seed.routine(archived, "古いやること", order: 0, archivedAt: Date(timeIntervalSince1970: 0)),
            Seed.routine(unassigned, "担当なし", order: 0)
        ]
        let assignees = Seed.assignees + [AssigneeRecord(routineId: archived, memberId: Seed.mama)]
        let rows = HomeSnapshot.build(from: Seed.data(routines: routines, assignees: assignees)).rows

        XCTAssertEqual(rows.map(\.routineId), [Seed.water, Seed.stretch, Seed.sleep, Seed.book])
    }
}
