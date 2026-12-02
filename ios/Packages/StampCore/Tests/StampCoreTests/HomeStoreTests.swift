import Foundation
import StampCore
import XCTest

@MainActor
final class HomeStoreTests: XCTestCase {
    private let waterMama = SlotKey(routineId: Seed.water, memberId: Seed.mama)
    private let sleepPapa = SlotKey(routineId: Seed.sleep, memberId: Seed.papa)
    private let sleepMama = SlotKey(routineId: Seed.sleep, memberId: Seed.mama)

    private let failures: [HomeGatewayError] = [.transport, .server(code: "SC001"), .server(code: nil)]

    private func makeStore(_ gateway: MockHomeGateway, _ ids: ClientIdSource = ClientIdSource()) -> HomeStore {
        HomeStore(gateway: gateway, makeClientId: { ids.make() }, now: { Seed.beforeDayStart })
    }

    private func allStates(_ store: HomeStore) -> [SlotKey: SlotState] {
        let keys = HomeSnapshot.build(from: Seed.data()).rows.flatMap(\.slots).map(\.key)
        return Dictionary(uniqueKeysWithValues: keys.map { ($0, store.slotState($0)) })
    }

    // MARK: - load

    func testInitialState() {
        let store = makeStore(MockHomeGateway(Seed.data()))

        XCTAssertEqual(store.phase, .loading)
        XCTAssertNil(store.today)
        XCTAssertNil(store.notice)
    }

    func testLoadSuccessIsLoaded() async {
        let store = makeStore(MockHomeGateway(Seed.data()))

        await store.load()

        XCTAssertEqual(store.phase, .loaded(HomeSnapshot.build(from: Seed.data())))
        XCTAssertEqual(store.today, Seed.today)
    }

    func testLoadWithNoRowsIsEmpty() async {
        // ルーティンはあっても、担当者がいなければ行は 0 件
        for data in [Seed.data(routines: []), Seed.data(assignees: [])] {
            let store = makeStore(MockHomeGateway(data))

            await store.load()

            XCTAssertEqual(store.phase, .empty(Seed.today))
            XCTAssertEqual(store.today, Seed.today)
        }
    }

    func testLoadFailureIsOffline() async {
        let errors: [any Error] = failures + [CancellationError()]
        for error in errors {
            let gateway = MockHomeGateway(Seed.data())
            await gateway.setLoadResult(.failure(error))
            let store = makeStore(gateway)

            await store.load()

            XCTAssertEqual(store.phase, .offline, "\(error)")
            XCTAssertNil(store.today)
        }
    }

    func testRetryAfterOfflineLoads() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.setLoadResult(.failure(HomeGatewayError.transport))
        let store = makeStore(gateway)
        await store.load()

        await gateway.setLoadResult(.success(Seed.data()))
        await store.load()

        XCTAssertEqual(store.phase, .loaded(HomeSnapshot.build(from: Seed.data())))
    }

    func testOnlyTodaysStampsFromLoadAreStamped() async {
        let stamps = [
            StampRecord(routineId: Seed.water, memberId: Seed.mama, date: "2026-12-01"),
            StampRecord(routineId: Seed.sleep, memberId: Seed.papa, date: "2026-11-30")
        ]
        let store = makeStore(MockHomeGateway(Seed.data(stamps: stamps)))

        await store.load()

        XCTAssertEqual(store.slotState(waterMama), .stamped)
        XCTAssertEqual(store.slotState(sleepPapa), .unstamped)
        XCTAssertEqual(store.slotState(sleepMama), .unstamped)
    }

    // MARK: - tap

    func testTapStampsWithTodayFromLoad() async throws {
        let today = try XCTUnwrap(FamilyDay(isoDate: "2027-01-03"))
        let gateway = MockHomeGateway(Seed.data(today: today))
        let ids = ClientIdSource()
        let store = makeStore(gateway, ids)
        await store.load()

        await store.tap(waterMama)

        XCTAssertEqual(ids.ids.count, 1)
        let calls = await gateway.stampCalls
        XCTAssertEqual(calls, [.init(key: waterMama, date: today, clientId: ids.ids[0])])
        XCTAssertEqual(store.slotState(waterMama), .stamped)
        XCTAssertNil(store.notice)
    }

    func testTapBeforeLoadDoesNothing() async {
        let gateway = MockHomeGateway(Seed.data())
        let ids = ClientIdSource()
        let store = makeStore(gateway, ids)

        await store.tap(waterMama)

        let calls = await gateway.stampCalls
        XCTAssertTrue(calls.isEmpty)
        XCTAssertTrue(ids.ids.isEmpty)
        XCTAssertEqual(store.slotState(waterMama), .unstamped)
    }

    func testRetryAfterTransportFailureReusesClientId() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.setStampErrors([HomeGatewayError.transport, HomeGatewayError.transport])
        let ids = ClientIdSource()
        let store = makeStore(gateway, ids)
        await store.load()

        await store.tap(waterMama)
        await store.tap(waterMama)
        await store.tap(waterMama)

        XCTAssertEqual(ids.ids.count, 1)
        let sent = await gateway.stampCalls.map(\.clientId)
        XCTAssertEqual(sent, Array(repeating: ids.ids[0], count: 3))
        XCTAssertEqual(store.slotState(waterMama), .stamped)
    }

    func testRetryAfterServerFailureMakesNewClientId() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.setStampErrors([HomeGatewayError.server(code: "SC003")])
        let ids = ClientIdSource()
        let store = makeStore(gateway, ids)
        await store.load()

        await store.tap(waterMama)
        await store.tap(waterMama)

        XCTAssertEqual(ids.ids.count, 2)
        let sent = await gateway.stampCalls.map(\.clientId)
        XCTAssertEqual(sent, ids.ids)
    }

    func testServerFailureDiscardsClientIdKeptByTransportFailure() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.setStampErrors([HomeGatewayError.transport, HomeGatewayError.server(code: nil)])
        let ids = ClientIdSource()
        let store = makeStore(gateway, ids)
        await store.load()

        await store.tap(waterMama)
        await store.tap(waterMama)
        await store.tap(waterMama)

        XCTAssertEqual(ids.ids.count, 2)
        let sent = await gateway.stampCalls.map(\.clientId)
        XCTAssertEqual(sent, [ids.ids[0], ids.ids[0], ids.ids[1]])
    }

    func testPendingClientIdIsPerSlot() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.setStampErrors([HomeGatewayError.transport])
        let ids = ClientIdSource()
        let store = makeStore(gateway, ids)
        await store.load()

        await store.tap(waterMama)
        await store.tap(sleepPapa)
        await store.tap(waterMama)

        XCTAssertEqual(ids.ids.count, 2)
        let sent = await gateway.stampCalls.map(\.clientId)
        XCTAssertEqual(sent, [ids.ids[0], ids.ids[1], ids.ids[0]])
    }

    func testSecondTapWhileSendingDoesNotStampAgain() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.holdFirstStamp()
        let ids = ClientIdSource()
        let store = makeStore(gateway, ids)
        await store.load()
        let key = waterMama

        let first = Task { await store.tap(key) }
        await gateway.waitUntilStampIsHeld()
        XCTAssertEqual(store.slotState(key), .sending)
        await store.tap(key)

        let callsWhileHeld = await gateway.stampCalls.count
        XCTAssertEqual(callsWhileHeld, 1)
        XCTAssertEqual(ids.ids.count, 1)
        XCTAssertEqual(store.slotState(key), .sending)

        await gateway.releaseStamp()
        await first.value
        XCTAssertEqual(store.slotState(key), .stamped)
    }

    func testFailureReturnsToUnstampedWithNotice() async {
        for failure in failures {
            let gateway = MockHomeGateway(Seed.data())
            await gateway.setStampErrors([failure])
            let store = makeStore(gateway)
            await store.load()

            await store.tap(waterMama)

            XCTAssertEqual(store.slotState(waterMama), .unstamped, "\(failure)")
            XCTAssertEqual(store.notice, HomeText.offline, "\(failure)")
            XCTAssertEqual(store.phase, .loaded(HomeSnapshot.build(from: Seed.data())), "\(failure)")
        }
    }

    func testNoticeIsClearedByNextSend() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.setStampErrors([HomeGatewayError.transport])
        let store = makeStore(gateway)
        await store.load()
        await store.tap(waterMama)

        await store.tap(waterMama)

        XCTAssertNil(store.notice)
    }

    func testUnknownErrorIsTreatedAsTransport() async {
        let gateway = MockHomeGateway(Seed.data())
        await gateway.setStampErrors([CancellationError()])
        let ids = ClientIdSource()
        let store = makeStore(gateway, ids)
        await store.load()

        await store.tap(waterMama)
        XCTAssertEqual(store.slotState(waterMama), .unstamped)
        XCTAssertEqual(store.notice, HomeText.offline)
        await store.tap(waterMama)

        XCTAssertEqual(ids.ids.count, 1)
    }

    func testTapOnSlotStampedByLoadDoesNotStamp() async {
        let stamps = [StampRecord(routineId: Seed.water, memberId: Seed.mama, date: "2026-12-01")]
        let gateway = MockHomeGateway(Seed.data(stamps: stamps))
        let ids = ClientIdSource()
        let store = makeStore(gateway, ids)
        await store.load()

        await store.tap(waterMama)

        let calls = await gateway.stampCalls
        XCTAssertTrue(calls.isEmpty)
        XCTAssertTrue(ids.ids.isEmpty)
        XCTAssertEqual(store.slotState(waterMama), .stamped)
    }

    func testTapOnSlotStampedByTapDoesNotStampAgain() async {
        let gateway = MockHomeGateway(Seed.data())
        let store = makeStore(gateway)
        await store.load()
        await store.tap(waterMama)

        await store.tap(waterMama)

        let count = await gateway.stampCalls.count
        XCTAssertEqual(count, 1)
        XCTAssertEqual(store.slotState(waterMama), .stamped)
    }

    func testTapChangesOnlyThatSlotAndKeepsRowOrder() async {
        for error in [nil, HomeGatewayError.transport] {
            let gateway = MockHomeGateway(Seed.data())
            await gateway.holdFirstStamp()
            await gateway.setStampErrors([error])
            let store = makeStore(gateway)
            await store.load()
            let phaseBefore = store.phase
            var expected = allStates(store)
            let key = sleepMama

            let tap = Task { await store.tap(key) }
            await gateway.waitUntilStampIsHeld()
            expected[key] = .sending
            XCTAssertEqual(allStates(store), expected)
            XCTAssertEqual(store.phase, phaseBefore)

            await gateway.releaseStamp()
            await tap.value
            expected[key] = error == nil ? .stamped : .unstamped
            XCTAssertEqual(allStates(store), expected)
            XCTAssertEqual(store.phase, phaseBefore)
        }
    }
}
