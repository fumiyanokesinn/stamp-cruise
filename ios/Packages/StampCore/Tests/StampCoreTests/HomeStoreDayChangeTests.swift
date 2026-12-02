import Foundation
import StampCore
import XCTest

/// 家族の日付が変わる前後の保留 client_id と、送信中の押印
@MainActor
final class HomeStoreDayChangeTests: XCTestCase {
    private let waterMama = SlotKey(routineId: Seed.water, memberId: Seed.mama)
    private let sleepPapa = SlotKey(routineId: Seed.sleep, memberId: Seed.papa)
    private let tomorrow = FamilyDay(isoDate: "2026-12-02")!

    private func makeStore(_ gateway: MockHomeGateway, _ ids: ClientIdSource = ClientIdSource()) -> HomeStore {
        HomeStore(gateway: gateway, makeClientId: { ids.make() }, now: { Seed.beforeDayStart })
    }

    func testLoadOfNewDayDiscardsPendingClientId() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.setStampErrors([HomeGatewayError.transport])
        let ids = ClientIdSource()
        let store = makeStore(gateway, ids)
        await store.load()
        await store.tap(waterMama)

        await gateway.setLoadResult(.success(Seed.data(today: tomorrow)))
        await store.load()
        await store.tap(waterMama)

        XCTAssertEqual(ids.ids.count, 2)
        let calls = await gateway.stampCalls
        XCTAssertEqual(calls.map(\.date), [Seed.today, tomorrow])
        XCTAssertEqual(calls.map(\.clientId), ids.ids)
        XCTAssertEqual(Set(calls.map(\.clientId)).count, 2)
    }

    func testReloadWithoutNewDayKeepsPendingClientId() async {
        let reloads: [Result<HomeData, any Error>] = [
            .success(Seed.data()), .failure(HomeGatewayError.transport)
        ]
        for reload in reloads {
            let gateway = MockHomeGateway(Seed.data())
            await gateway.setStampErrors([HomeGatewayError.transport])
            let ids = ClientIdSource()
            let store = makeStore(gateway, ids)
            await store.load()
            await store.tap(waterMama)

            await gateway.setLoadResult(reload)
            await store.load()
            await store.tap(waterMama)

            XCTAssertEqual(ids.ids.count, 1)
            let sent = await gateway.stampCalls.map(\.clientId)
            XCTAssertEqual(sent.count, 2)
            XCTAssertEqual(Set(sent), Set(ids.ids))
        }
    }

    func testYesterdaysSuccessAfterNotTodayReloadDoesNotStampNewDay() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.holdFirstStamp()
        // 1 回目（止める）は成功、2 回目は日付が変わっていて断られる
        await gateway.setStampErrors([nil, HomeGatewayError.server(code: "SC001")])
        let ids = ClientIdSource()
        let store = makeStore(gateway, ids)
        await store.load()
        let key = waterMama

        let first = Task { await store.tap(key) }
        await gateway.waitUntilStampIsHeld()
        await gateway.setLoadResult(.success(Seed.data(today: tomorrow)))
        await store.tap(sleepPapa)
        XCTAssertEqual(store.today, tomorrow)
        XCTAssertEqual(store.slotState(key), .sending)

        await gateway.releaseStamp()
        await first.value

        XCTAssertEqual(store.slotState(key), .unstamped)
        await store.tap(key)
        let last = await gateway.stampCalls.last
        XCTAssertEqual(ids.ids.count, 3)
        XCTAssertEqual(last?.date, tomorrow)
        XCTAssertEqual(last?.clientId, ids.ids.last)
    }

    func testYesterdaysSuccessKeepsSlotStampedByReload() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.holdFirstStamp()
        let store = makeStore(gateway)
        await store.load()
        let key = waterMama

        let first = Task { await store.tap(key) }
        await gateway.waitUntilStampIsHeld()
        let stamps = [StampRecord(routineId: Seed.water, memberId: Seed.mama, date: tomorrow.isoDate)]
        await gateway.setLoadResult(.success(Seed.data(today: tomorrow, stamps: stamps)))
        await store.load()
        await gateway.releaseStamp()
        await first.value

        XCTAssertEqual(store.slotState(key), .stamped)
    }

    func testSuccessAfterSameDayReloadIsStamped() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.holdFirstStamp()
        let store = makeStore(gateway)
        await store.load()
        let key = waterMama

        let first = Task { await store.tap(key) }
        await gateway.waitUntilStampIsHeld()
        await store.load()
        await gateway.releaseStamp()
        await first.value

        XCTAssertEqual(store.slotState(key), .stamped)
    }
}
