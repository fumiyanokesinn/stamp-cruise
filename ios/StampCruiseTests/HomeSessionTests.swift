import Foundation
import StampCore
@testable import StampCruise
import XCTest

@MainActor
final class HomeSessionTests: XCTestCase {
    func testSignInFailureShowsOfflineAndDoesNotLoad() async {
        let gateway = StubHomeGateway()
        let session = HomeSession(store: HomeStore(gateway: gateway)) { throw SignInError.other }

        await session.start()

        XCTAssertEqual(session.phase, .offline)
        let loads = await gateway.loadCount
        XCTAssertEqual(loads, 0)
    }

    func testRejectedSignInShowsRejectedAndDoesNotLoad() async {
        let gateway = StubHomeGateway()
        let session = HomeSession(store: HomeStore(gateway: gateway)) { throw OwnerSignInFailure.rejected }

        await session.start()

        XCTAssertEqual(session.signInState, .rejected)
        XCTAssertEqual(session.phase, .offline)
        let loads = await gateway.loadCount
        XCTAssertEqual(loads, 0)
    }

    func testUnreachableOwnerSignInShowsOfflineNotRejected() async {
        let session = HomeSession(store: HomeStore(gateway: StubHomeGateway())) { throw OwnerSignInFailure.unreachable }

        await session.start()

        XCTAssertEqual(session.signInState, .failed)
    }

    func testRetryAfterRejectedSignsInAgainAndLoads() async {
        var attempts = 0
        let session = HomeSession(store: HomeStore(gateway: StubHomeGateway())) {
            attempts += 1
            if attempts == 1 { throw OwnerSignInFailure.rejected }
        }

        await session.start()
        await session.start()

        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(session.signInState, .signedIn)
    }

    func testLegacySignInFailureStaysFailedNotRejected() async {
        let session = HomeSession(store: HomeStore(gateway: StubHomeGateway())) { throw SignInError.other }

        await session.start()

        XCTAssertEqual(session.signInState, .failed)
    }

    func testRetryAfterSignInFailureSignsInAgainAndLoads() async {
        let gateway = StubHomeGateway()
        var attempts = 0
        let session = HomeSession(store: HomeStore(gateway: gateway)) {
            attempts += 1
            if attempts == 1 { throw SignInError.transport }
        }

        await session.start()
        await session.start()

        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(session.phase, .empty(StubHomeGateway.today))
    }

    func testRetryAfterLoadFailureStartsFromSignIn() async {
        let gateway = StubHomeGateway(failingLoads: 1)
        var attempts = 0
        let session = HomeSession(store: HomeStore(gateway: gateway)) { attempts += 1 }

        await session.start()
        XCTAssertEqual(session.phase, .offline)
        await session.start()

        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(session.phase, .empty(StubHomeGateway.today))
    }

    func testEveryFailedStampIsAnnounced() async {
        var announced: [String] = []
        let session = makeSession(gateway: StubHomeGateway(failingStamps: 2)) { announced.append($0) }

        await session.start()
        await session.tap(slotKey)
        await session.tap(slotKey)

        XCTAssertEqual(announced, [HomeText.offline, HomeText.offline])
    }

    func testSuccessfulAndIgnoredTapsAreNotAnnounced() async {
        var announced: [String] = []
        let session = makeSession(gateway: StubHomeGateway(failingStamps: 1)) { announced.append($0) }
        await session.start()
        let other = SlotKey(routineId: UUID(), memberId: UUID())

        await session.tap(slotKey)
        await session.tap(other)
        // 押印済みの丸。案内が残っていても読み直さない
        await session.tap(other)

        XCTAssertEqual(announced, [HomeText.offline])
        XCTAssertEqual(session.store.slotState(other), .stamped)
    }

    func testShowsLoadingBeforeSignInFinishes() {
        let session = HomeSession(store: HomeStore(gateway: StubHomeGateway())) {}

        XCTAssertEqual(session.phase, .loading)
    }

    // MARK: - 日付の変わり目（D-087・D-305 (2)）

    func testRefreshBeforeSignInDoesNothing() async {
        let gateway = ScriptedHomeGateway(days: ["2026-12-01"])
        let session = HomeSession(store: HomeStore(gateway: gateway)) {}

        await session.refresh()

        let loads = await gateway.loadCount
        XCTAssertEqual(loads, 0)
    }

    func testRefreshAfterSignInReloadsWithoutLoadingPhase() async {
        let gateway = ScriptedHomeGateway(days: ["2026-12-01", "2026-12-02"])
        let session = HomeSession(store: HomeStore(gateway: gateway)) {}
        await session.start()

        await session.refresh()

        let loads = await gateway.loadCount
        XCTAssertEqual(loads, 2)
        XCTAssertEqual(session.store.today, FamilyDay(isoDate: "2026-12-02"))
    }

    func testWatchWaitsForDayStartThenRetriesEvery30SecondsUntilServerDayChanges() async {
        // 2026-12-01 12:00 JST。変わり目は 12-02 04:00（16 時間後）、その次は 24 時間後
        let now = Date(timeIntervalSince1970: 1_796_094_000)
        // 起動 → 変わり目の読み直し（まだ 12-01）→ 30 秒後の読み直し（12-02）→ 次の変わり目の読み直し（まだ 12-02）
        let gateway = ScriptedHomeGateway(days: ["2026-12-01", "2026-12-01", "2026-12-02", "2026-12-02"])
        let sleeps = SleepRecorder(cancelOnCall: 5)
        let session = HomeSession(
            store: HomeStore(gateway: gateway, now: { now }),
            now: { now },
            sleep: { try await sleeps.sleep($0) },
            signIn: {}
        )
        await session.start()
        XCTAssertEqual(session.store.nextDayStart, Date(timeIntervalSince1970: 1_796_151_600))

        await session.watchDayChange()

        XCTAssertEqual(sleeps.durations, [
            .seconds(57_600), .seconds(30), .seconds(57_600 + 86_400), .seconds(30), .seconds(30)
        ])
        let loads = await gateway.loadCount
        XCTAssertEqual(loads, 5)
        XCTAssertEqual(session.store.today, FamilyDay(isoDate: "2026-12-02"))
    }

    func testTapOnYesterdaysStampedSlotAfterDayChangeStampsNewDay() async {
        // HomeSession.tap が押印済みの丸を store に渡さないと、変わり目の後に押せない
        let beforeDayStart = Date(timeIntervalSince1970: 1_796_094_000)
        let afterDayStart = Date(timeIntervalSince1970: 1_796_151_600)
        let clock = ClockBox(beforeDayStart)
        let key = SlotKey(routineId: UUID(), memberId: UUID())
        let gateway = DayChangeGateway(stampedKey: key)
        let session = HomeSession(
            store: HomeStore(gateway: gateway, now: { clock.now }),
            signIn: {}
        )
        await session.start()
        XCTAssertEqual(session.store.slotState(key), .stamped)

        clock.now = afterDayStart
        await gateway.advanceToNextDay()
        await session.tap(key)

        let dates = await gateway.stampedDates
        XCTAssertEqual(dates, ["2026-12-02"])
        XCTAssertEqual(session.store.slotState(key), .stamped)
        XCTAssertEqual(session.store.today, FamilyDay(isoDate: "2026-12-02"))
    }

    func testWatchKeyChangesThroughSignInSoRetryRestartsTheWatch() async {
        // 見張りは .task(id: watchKey) で張る。「もう一度」で signingIn を通ると見張りは止まるので、
        // 変わり目が同じままでも signedIn に戻ったときに key が変わって張り直されること
        let now = Date(timeIntervalSince1970: 1_796_094_000)
        let gateway = ScriptedHomeGateway(days: ["2026-12-01"])
        let keys = KeyRecorder()
        var session: HomeSession!
        session = HomeSession(store: HomeStore(gateway: gateway, now: { now }), now: { now }, signIn: {
            keys.record(session.watchKey)
        })
        await session.start()
        let firstKey = session.watchKey
        XCTAssertEqual(firstKey.signInState, .signedIn)
        XCTAssertNotNil(firstKey.nextDayStart)

        await session.start()

        let afterRetry = session.watchKey
        XCTAssertEqual(afterRetry, firstKey)
        XCTAssertEqual(keys.values.map(\.signInState), [.signingIn, .signingIn])
        XCTAssertNotEqual(keys.values[1], firstKey, "サインイン中は key が変わり、見張りが止まる")
        XCTAssertNotEqual(keys.values[1], afterRetry, "サインインから戻ったら key が変わり、見張りが張り直される")
    }

    func testWatchStopsWhileSigningInAndResumesWhenWatchedAgain() async {
        let now = Date(timeIntervalSince1970: 1_796_094_000)
        let gateway = ScriptedHomeGateway(days: ["2026-12-01", "2026-12-01", "2026-12-02"])
        let sleeps = SleepRecorder(cancelOnCall: 3)
        var session: HomeSession!
        var duringSignIn: [Duration] = []
        session = HomeSession(
            store: HomeStore(gateway: gateway, now: { now }),
            now: { now },
            sleep: { try await sleeps.sleep($0) },
            signIn: {
                // サインイン中の見張りは何も待たずに終わる
                await session.watchDayChange()
                duringSignIn = sleeps.durations
            }
        )
        await session.start()
        XCTAssertTrue(duringSignIn.isEmpty)

        // サインインから戻った後の見張り（.task の張り直し）は変わり目まで待てる
        await session.watchDayChange()

        XCTAssertEqual(sleeps.durations.first, .seconds(57_600))
        XCTAssertEqual(session.store.today, FamilyDay(isoDate: "2026-12-02"))
    }

    func testWatchDoesNothingBeforeSignInOrLoad() async {
        let sleeps = SleepRecorder(cancelOnCall: 1)
        let session = HomeSession(
            store: HomeStore(gateway: ScriptedHomeGateway(days: ["2026-12-01"])),
            sleep: { try await sleeps.sleep($0) },
            signIn: {}
        )

        await session.watchDayChange()

        XCTAssertTrue(sleeps.durations.isEmpty)
    }

    private let slotKey = SlotKey(routineId: UUID(), memberId: UUID())

    private func makeSession(
        gateway: StubHomeGateway,
        announce: @escaping @MainActor (String) -> Void
    ) -> HomeSession {
        HomeSession(store: HomeStore(gateway: gateway), announce: announce) {}
    }
}

private actor StubHomeGateway: HomeGateway {
    static let today = FamilyDay(isoDate: "2026-12-01")!

    private(set) var loadCount = 0
    private var failingLoads: Int
    private var failingStamps: Int

    init(failingLoads: Int = 0, failingStamps: Int = 0) {
        self.failingLoads = failingLoads
        self.failingStamps = failingStamps
    }

    func loadHome() async throws -> HomeData {
        loadCount += 1
        if failingLoads > 0 {
            failingLoads -= 1
            throw HomeGatewayError.transport
        }
        return HomeData(today: Self.today, members: [], routines: [], assignees: [], stamps: [],
                        timeZoneIdentifier: "Asia/Tokyo", dayStartHour: 4)
    }

    func stamp(_ key: SlotKey, date: FamilyDay, clientId: UUID) async throws {
        if failingStamps > 0 {
            failingStamps -= 1
            throw HomeGatewayError.transport
        }
    }
}

/// 呼ばれるたびに次の日付を返す（尽きたら最後のまま）。時刻帯は Asia/Tokyo・4 時
private actor ScriptedHomeGateway: HomeGateway {
    private(set) var loadCount = 0
    private let days: [String]

    init(days: [String]) {
        self.days = days
    }

    func loadHome() async throws -> HomeData {
        let day = days[min(loadCount, days.count - 1)]
        loadCount += 1
        return HomeData(
            today: FamilyDay(isoDate: day)!, members: [], routines: [], assignees: [], stamps: [],
            timeZoneIdentifier: "Asia/Tokyo", dayStartHour: 4
        )
    }

    func stamp(_ key: SlotKey, date: FamilyDay, clientId: UUID) async throws {}
}

/// 待たずに引数を記録する。cancelOnCall 回目の呼び出しでキャンセルにして、見張りを終わらせる
private final class SleepRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Duration] = []
    private let cancelOnCall: Int

    init(cancelOnCall: Int) {
        self.cancelOnCall = cancelOnCall
    }

    var durations: [Duration] { lock.withLock { recorded } }

    func sleep(_ duration: Duration) async throws {
        let count = lock.withLock {
            recorded.append(duration)
            return recorded.count
        }
        if count >= cancelOnCall { throw CancellationError() }
    }
}

private final class KeyRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [HomeSession.WatchKey] = []

    var values: [HomeSession.WatchKey] { lock.withLock { recorded } }

    func record(_ key: HomeSession.WatchKey) {
        lock.withLock { recorded.append(key) }
    }
}

private final class ClockBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ date: Date) {
        current = date
    }

    var now: Date {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
}

/// 12-01 は stampedKey が押印済み、advanceToNextDay の後は 12-02 で押印なし
private actor DayChangeGateway: HomeGateway {
    private(set) var stampedDates: [String] = []
    private let stampedKey: SlotKey
    private var isNextDay = false

    init(stampedKey: SlotKey) {
        self.stampedKey = stampedKey
    }

    func advanceToNextDay() {
        isNextDay = true
    }

    func loadHome() async throws -> HomeData {
        let day = isNextDay ? "2026-12-02" : "2026-12-01"
        let stamps = isNextDay ? [] : [
            StampRecord(routineId: stampedKey.routineId, memberId: stampedKey.memberId, date: day)
        ]
        return HomeData(
            today: FamilyDay(isoDate: day)!, members: [], routines: [], assignees: [], stamps: stamps,
            timeZoneIdentifier: "Asia/Tokyo", dayStartHour: 4
        )
    }

    func stamp(_ key: SlotKey, date: FamilyDay, clientId: UUID) async throws {
        stampedDates.append(date.isoDate)
    }
}
