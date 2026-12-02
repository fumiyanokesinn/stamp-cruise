import Foundation
import StampCore
import XCTest

/// 家族の日付が変わった後の押印（SC001 not_today）
@MainActor
final class HomeStoreNotTodayTests: XCTestCase {
    private let waterMama = SlotKey(routineId: Seed.water, memberId: Seed.mama)

    private func makeStore(_ gateway: MockHomeGateway, _ ids: ClientIdSource = ClientIdSource()) -> HomeStore {
        HomeStore(gateway: gateway, makeClientId: { ids.make() }, now: { Seed.beforeDayStart })
    }

    func testNotTodayFailureReloadsAndNextTapUsesNewDay() async throws {
        let tomorrow = try XCTUnwrap(FamilyDay(isoDate: "2026-12-02"))
        let newRoutines = Seed.routines.filter { $0.id != Seed.book }
        let newData = Seed.data(today: tomorrow, routines: newRoutines)
        let gateway = MockHomeGateway(Seed.data())
        await gateway.setStampErrors([HomeGatewayError.server(code: "SC001")])
        let ids = ClientIdSource()
        let store = makeStore(gateway, ids)
        await store.load()
        await gateway.setLoadResult(.success(newData))

        await store.tap(waterMama)

        let loadCount = await gateway.loadCount
        XCTAssertEqual(loadCount, 2)
        XCTAssertEqual(store.today, tomorrow)
        XCTAssertEqual(store.phase, .loaded(HomeSnapshot.build(from: newData)))
        XCTAssertEqual(store.slotState(waterMama), .unstamped)
        XCTAssertEqual(store.notice, HomeText.offline)

        await store.tap(waterMama)

        XCTAssertEqual(ids.ids.count, 2)
        let calls = await gateway.stampCalls
        XCTAssertEqual(calls, [
            .init(key: waterMama, date: Seed.today, clientId: ids.ids[0]),
            .init(key: waterMama, date: tomorrow, clientId: ids.ids[1])
        ])
        XCTAssertEqual(store.slotState(waterMama), .stamped)
    }

    func testNotTodayFailureWithFailedReloadIsOfflineWithNotice() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.setStampErrors([HomeGatewayError.server(code: "SC001")])
        let store = makeStore(gateway)
        await store.load()
        await gateway.setLoadResult(.failure(HomeGatewayError.transport))

        await store.tap(waterMama)

        XCTAssertEqual(store.phase, .offline)
        XCTAssertEqual(store.notice, HomeText.offline)
        XCTAssertEqual(store.slotState(waterMama), .unstamped)
    }

    func testOtherFailuresDoNotReload() async {
        let others: [any Error] = [
            HomeGatewayError.transport, HomeGatewayError.server(code: "SC002"),
            HomeGatewayError.server(code: nil), CancellationError()
        ]
        for failure in others {
            let gateway = MockHomeGateway(Seed.data())
            await gateway.setStampErrors([failure])
            let store = makeStore(gateway)
            await store.load()

            await store.tap(waterMama)

            let loadCount = await gateway.loadCount
            XCTAssertEqual(loadCount, 1, "\(failure)")
        }
    }
}
