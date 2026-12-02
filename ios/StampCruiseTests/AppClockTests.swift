import Foundation
@testable import StampCruise
import StampCore
import XCTest

@MainActor
final class AppClockTests: XCTestCase {
    func testWithoutOverrideUsesSystemClock() {
        let clock = AppClock.load(from: [:])

        XCTAssertLessThan(abs(clock.now().timeIntervalSinceNow), 5)
    }

    #if DEBUG
    func testTestNowFreezesClockAndSleepAdvancesIt() async throws {
        let clock = AppClock.load(from: ["STAMPCRUISE_TEST_NOW": "2026-12-01T12:00:00+09:00"])
        let start = Date(timeIntervalSince1970: 1_796_094_000)
        XCTAssertEqual(clock.now(), start)

        try await clock.sleep(.milliseconds(10))

        XCTAssertEqual(clock.now(), start.addingTimeInterval(0.01))
    }

    func testSleepWaitsAtMostFiveRealSecondsButAdvancesFully() async throws {
        let clock = AppClock.stopped(at: Date(timeIntervalSince1970: 0), maxRealWait: .milliseconds(20))
        let began = ContinuousClock.now

        try await clock.sleep(.seconds(57_600))

        XCTAssertEqual(clock.now(), Date(timeIntervalSince1970: 57_600))
        XCTAssertLessThan(ContinuousClock.now - began, .seconds(5))
    }

    func testInvalidTestNowFallsBackToSystemClock() {
        let clock = AppClock.load(from: ["STAMPCRUISE_TEST_NOW": "not a date"])

        XCTAssertLessThan(abs(clock.now().timeIntervalSinceNow), 5)
    }

    func testSameClockDrivesStoreAndSessionAcrossDayBoundary() async {
        // 2026-12-01 12:00 JST から始め、見張りの sleep（16 時間）で時計が進み、変わり目の読み直しが走る
        let clock = AppClock.stopped(at: Date(timeIntervalSince1970: 1_796_094_000), maxRealWait: .milliseconds(1))
        let gateway = ClockScriptedGateway(days: ["2026-12-01", "2026-12-02"])
        let session = HomeSession(
            store: HomeStore(gateway: gateway, now: clock.now), now: clock.now, sleep: clock.sleep
        ) {}
        await session.start()

        let watcher = Task { await session.watchDayChange() }
        for _ in 0..<500 where session.store.today != FamilyDay(isoDate: "2026-12-02") {
            try? await Task.sleep(for: .milliseconds(10))
        }
        watcher.cancel()

        XCTAssertEqual(session.store.today, FamilyDay(isoDate: "2026-12-02"))
        XCTAssertGreaterThanOrEqual(clock.now(), Date(timeIntervalSince1970: 1_796_151_600))
    }
    #endif
}

private actor ClockScriptedGateway: HomeGateway {
    private var loads = 0
    private let days: [String]

    init(days: [String]) {
        self.days = days
    }

    func loadHome() async throws -> HomeData {
        let day = days[min(loads, days.count - 1)]
        loads += 1
        return HomeData(
            today: FamilyDay(isoDate: day)!, members: [], routines: [], assignees: [], stamps: [],
            timeZoneIdentifier: "Asia/Tokyo", dayStartHour: 4
        )
    }

    func stamp(_ key: SlotKey, date: FamilyDay, clientId: UUID) async throws {}
}
