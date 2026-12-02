import Foundation
import StampCore
import XCTest

/// 開いたまま日付をまたぐ（D-087・D-305 (2)）。時刻は now の注入で進める。
@MainActor
final class HomeStoreRefreshTests: XCTestCase {
    private let waterMama = SlotKey(routineId: Seed.water, memberId: Seed.mama)
    private let sleepPapa = SlotKey(routineId: Seed.sleep, memberId: Seed.papa)
    private let day2 = FamilyDay(isoDate: "2026-12-02")!
    /// 2026-12-01 の日中（Asia/Tokyo）。nextDayStart は 12-02 04:00 +09:00
    private let day1Noon = Seed.beforeDayStart // 2026-12-01T12:00:00+09:00
    private let boundary = Date(timeIntervalSince1970: 1_796_151_600) // 2026-12-02T04:00:00+09:00

    private func allStamped(_ day: FamilyDay) -> [StampRecord] {
        Seed.assignees.map { StampRecord(routineId: $0.routineId, memberId: $0.memberId, date: day.isoDate) }
    }

    private func makeStore(
        _ gateway: MockHomeGateway, _ clock: TestClock, _ ids: ClientIdSource = ClientIdSource()
    ) -> HomeStore {
        HomeStore(gateway: gateway, makeClientId: { ids.make() }, now: { clock.now })
    }

    func testClockFixturesAreWhatTheyClaim() {
        XCTAssertEqual(Seed.today.nextStart(timeZoneIdentifier: "Asia/Tokyo", dayStartHour: 4), boundary)
        XCTAssertLessThan(day1Noon, boundary)
    }

    // QA の反証: 前日に全部押印済み → 開いたまま日付をまたぐ → 押印済みだった丸が押せない
    func testStampedSlotOfYesterdayCanBeStampedAfterDayChange() async {
        let gateway = MockHomeGateway(Seed.data(stamps: allStamped(Seed.today)))
        let clock = TestClock(day1Noon)
        let store = makeStore(gateway, clock)
        await store.load()
        XCTAssertEqual(store.slotState(waterMama), .stamped)
        XCTAssertEqual(store.nextDayStart, boundary)

        clock.set(boundary)
        await gateway.setLoadResult(.success(Seed.data(today: day2)))
        await store.tap(waterMama)

        let calls = await gateway.stampCalls
        XCTAssertEqual(calls.map(\.date), [day2])
        XCTAssertEqual(calls.map(\.key), [waterMama])
        XCTAssertEqual(store.slotState(waterMama), .stamped)
        XCTAssertEqual(store.today, day2)
    }

    func testTapBeforeBoundaryDoesNotRefresh() async {
        let gateway = MockHomeGateway(Seed.data())
        let clock = TestClock(day1Noon)
        let store = makeStore(gateway, clock)
        await store.load()

        await store.tap(waterMama)
        await store.tap(sleepPapa)

        let loads = await gateway.loadCount
        XCTAssertEqual(loads, 1)
    }

    func testTapAfterBoundaryRefreshesOnEveryTap() async {
        // サーバーの今日が day1 のまま（変わり目を過ぎても nextDayStart は過去のまま）なので、tap のたびに読み直す
        let gateway = MockHomeGateway(Seed.data())
        let clock = TestClock(day1Noon)
        let store = makeStore(gateway, clock)
        await store.load()

        clock.set(boundary)
        await store.tap(waterMama)
        await store.tap(sleepPapa)

        let loads = await gateway.loadCount
        XCTAssertEqual(loads, 3)
        let dates = await gateway.stampCalls.map(\.date)
        XCTAssertEqual(dates, [Seed.today, Seed.today])
    }

    func testTapAfterRefreshToNewDayDoesNotRefreshAgainUntilNextBoundary() async {
        let gateway = MockHomeGateway(Seed.data())
        let clock = TestClock(day1Noon)
        let store = makeStore(gateway, clock)
        await store.load()

        clock.set(boundary)
        await gateway.setLoadResult(.success(Seed.data(today: day2)))
        await store.tap(waterMama)
        await store.tap(sleepPapa)

        let loads = await gateway.loadCount
        XCTAssertEqual(loads, 2)
        let dates = await gateway.stampCalls.map(\.date)
        XCTAssertEqual(dates, [day2, day2])
    }

    func testStampedSlotIsNotSentWhenServerTodayHasNotChanged() async {
        let gateway = MockHomeGateway(Seed.data(stamps: allStamped(Seed.today)))
        let clock = TestClock(day1Noon)
        let store = makeStore(gateway, clock)
        await store.load()

        clock.set(boundary)
        await store.tap(waterMama)

        let loads = await gateway.loadCount
        XCTAssertEqual(loads, 2)
        let calls = await gateway.stampCalls
        XCTAssertTrue(calls.isEmpty)
        XCTAssertEqual(store.slotState(waterMama), .stamped)
    }

    func testRefreshOnNewDayDropsYesterdaysStampsAndPendingClientIds() async {
        let gateway = MockHomeGateway(Seed.data(stamps: [
            StampRecord(routineId: Seed.sleep, memberId: Seed.papa, date: Seed.today.isoDate)
        ]))
        await gateway.setStampErrors([HomeGatewayError.transport])
        let ids = ClientIdSource()
        let clock = TestClock(day1Noon)
        let store = makeStore(gateway, clock, ids)
        await store.load()
        await store.tap(waterMama) // 通信失敗 → 保留
        XCTAssertEqual(store.slotState(sleepPapa), .stamped)

        await gateway.setLoadResult(.success(Seed.data(today: day2)))
        await store.refresh()

        XCTAssertEqual(store.today, day2)
        XCTAssertEqual(store.slotState(sleepPapa), .unstamped)
        await store.tap(waterMama)
        XCTAssertEqual(ids.ids.count, 2)
        let calls = await gateway.stampCalls
        XCTAssertEqual(calls.map(\.date), [Seed.today, day2])
        XCTAssertNotEqual(calls[0].clientId, calls[1].clientId)
    }

    func testRefreshUpdatesNextDayStart() async {
        let gateway = MockHomeGateway(Seed.data())
        let store = makeStore(gateway, TestClock(day1Noon))
        await store.load()
        await gateway.setLoadResult(.success(Seed.data(today: day2)))
        await store.refresh()

        XCTAssertEqual(store.nextDayStart, boundary.addingTimeInterval(24 * 3600))
    }

    func testRefreshNeverShowsLoading() async {
        let gateway = MockHomeGateway(Seed.data())
        let store = makeStore(gateway, TestClock(day1Noon))
        await store.load()
        let phases = PhaseLog()
        await gateway.setOnLoad { await phases.record(store.phase) }

        await gateway.setLoadResult(.success(Seed.data(today: day2)))
        await store.refresh()
        await gateway.setLoadResult(.failure(HomeGatewayError.transport))
        await store.refresh()

        let seen = await phases.values
        XCTAssertEqual(seen.count, 2)
        XCTAssertFalse(seen.contains(.loading))
        XCTAssertEqual(store.phase, .loaded(HomeSnapshot.build(from: Seed.data(today: day2))))
    }

    func testFailedRefreshBeforeBoundaryKeepsDisplay() async {
        let gateway = MockHomeGateway(Seed.data())
        let clock = TestClock(day1Noon)
        let store = makeStore(gateway, clock)
        await store.load()
        let before = store.phase

        await gateway.setLoadResult(.failure(HomeGatewayError.transport))
        await store.refresh()

        XCTAssertEqual(store.phase, before)
        XCTAssertEqual(store.today, Seed.today)
    }

    func testFailedRefreshAtOrAfterBoundaryIsOffline() async {
        let gateway = MockHomeGateway(Seed.data())
        let clock = TestClock(day1Noon)
        let store = makeStore(gateway, clock)
        await store.load()

        clock.set(boundary)
        await gateway.setLoadResult(.failure(HomeGatewayError.transport))
        await store.refresh()

        XCTAssertEqual(store.phase, .offline)
    }

    // 読み直しと押印の並走（orca-review round 7）
    func testStampSucceededDuringRefreshSurvivesStaleResponse() async {
        let gateway = MockHomeGateway(Seed.data())
        let store = makeStore(gateway, TestClock(day1Noon))
        await store.load()

        await gateway.holdNextLoad()
        let refreshing = Task { await store.refresh() }
        await gateway.waitUntilLoadIsHeld()
        await store.tap(waterMama)
        XCTAssertEqual(store.slotState(waterMama), .stamped)
        await gateway.releaseLoad() // 押印を含まない古い応答
        await refreshing.value

        XCTAssertEqual(store.slotState(waterMama), .stamped)
    }

    func testStampSucceededDuringRefreshIsDroppedWhenResponseIsNewDay() async {
        let gateway = MockHomeGateway(Seed.data())
        let store = makeStore(gateway, TestClock(day1Noon))
        await store.load()

        await gateway.holdNextLoad()
        await gateway.setLoadResult(.success(Seed.data(today: day2)))
        let refreshing = Task { await store.refresh() }
        await gateway.waitUntilLoadIsHeld()
        await store.tap(waterMama)
        await gateway.releaseLoad()
        await refreshing.value

        XCTAssertEqual(store.today, day2)
        XCTAssertEqual(store.slotState(waterMama), .unstamped)
    }

    func testStampBeforeRefreshStartedIsNotKeptWhenServerLacksIt() async {
        // 読み直しを始める前の押印は、サーバーの応答が正（押印が消えていれば消える）
        let gateway = MockHomeGateway(Seed.data())
        let store = makeStore(gateway, TestClock(day1Noon))
        await store.load()
        await store.tap(waterMama)

        await store.refresh()

        XCTAssertEqual(store.slotState(waterMama), .unstamped)
    }
}

private actor PhaseLog {
    private(set) var values: [HomePhase] = []

    func record(_ phase: HomePhase) {
        values.append(phase)
    }
}
