import Foundation
import StampCore
import XCTest

/// E-002-ios 受入テスト（QA 作成）。D-087 (2): アプリを開いたまま家族の日付が変わったあと、今日の分を押せる。
/// 実装役のモック・fixture は使わず、このファイルだけで完結させる。
@MainActor
final class E002AcceptanceDayChangeTests: XCTestCase {
    /// 2026-12-01 12:00 JST
    private let noon = Date(timeIntervalSince1970: 1_796_094_000)
    /// 家族の 12-02 が始まる 2026-12-02 04:00 JST
    private let dayStart = Date(timeIntervalSince1970: 1_796_151_600)

    func testNextDayStartIsFamilyDayStartHour() async {
        let store = HomeStore(gateway: QADayGateway(), now: { [noon] in noon })
        await store.load()
        XCTAssertEqual(store.nextDayStart, dayStart)
    }

    /// 前の日に押印済みの丸も、変わり目の後のタップで今日の分として 1 回だけ送る（差し戻しの再現手順）
    func testTapOnYesterdaysStampedSlotAfterDayStartStampsToday() async {
        let gateway = QADayGateway()
        await gateway.setStamps([(QADay.water, "2026-12-01"), (QADay.sleep, "2026-12-01")])
        let clock = QAClock(noon)
        let store = HomeStore(gateway: gateway, now: { clock.now })
        await store.load()
        XCTAssertEqual(store.slotState(QADay.water), .stamped)

        await gateway.setToday("2026-12-02")
        clock.now = dayStart
        await store.tap(QADay.water)

        let calls = await gateway.calls
        XCTAssertEqual(calls.map(\.date), ["2026-12-02"])
        XCTAssertEqual(calls.map(\.key), [QADay.water])
        XCTAssertEqual(store.slotState(QADay.water), .stamped)
        XCTAssertEqual(store.slotState(QADay.sleep), .unstamped, "前の日の押印が今日に残った")
        XCTAssertEqual(store.today?.isoDate, "2026-12-02")
    }

    /// 変わり目の前は、押印済みの丸を押しても読み直さず送らない
    func testTapOnStampedSlotBeforeDayStartDoesNothing() async {
        let gateway = QADayGateway()
        await gateway.setStamps([(QADay.water, "2026-12-01")])
        let clock = QAClock(noon)
        let store = HomeStore(gateway: gateway, now: { clock.now })
        await store.load()

        clock.now = dayStart.addingTimeInterval(-1)
        await store.tap(QADay.water)

        let calls = await gateway.calls
        let loads = await gateway.loads
        XCTAssertEqual(calls.count, 0)
        XCTAssertEqual(loads, 1)
    }

    /// 前面復帰: refresh だけで新しい今日の一覧になり、途中で読み込み中の表示にならない
    func testRefreshAfterDayChangeShowsNewDay() async {
        let gateway = QADayGateway()
        await gateway.setStamps([(QADay.water, "2026-12-01")])
        let store = HomeStore(gateway: gateway, now: { [noon] in noon })
        await store.load()

        await gateway.setToday("2026-12-02")
        await store.refresh()

        XCTAssertEqual(store.today?.heading, "12月2日(水)")
        XCTAssertEqual(store.slotState(QADay.water), .unstamped)
        guard case .loaded = store.phase else { return XCTFail("一覧が消えた: \(store.phase)") }
    }

    /// 日付が変わっていなければ、refresh 失敗で一覧を消さない
    func testRefreshFailureBeforeDayStartKeepsList() async {
        let gateway = QADayGateway()
        let store = HomeStore(gateway: gateway, now: { [noon] in noon })
        await store.load()

        await gateway.failLoads(true)
        await store.refresh()

        guard case .loaded = store.phase else { return XCTFail("一覧が消えた: \(store.phase)") }
    }

    /// 変わり目の後に読み直せないときは、前の日の一覧を見せ続けず、つながらないときの表示にする。つながれば押せる
    func testOfflineAfterDayStartThenRetryRecovers() async {
        let gateway = QADayGateway()
        await gateway.setStamps([(QADay.water, "2026-12-01")])
        let clock = QAClock(noon)
        let store = HomeStore(gateway: gateway, now: { clock.now })
        await store.load()

        await gateway.setToday("2026-12-02")
        await gateway.failLoads(true)
        clock.now = dayStart
        await store.tap(QADay.water)
        XCTAssertEqual(store.phase, .offline)
        var calls = await gateway.calls
        XCTAssertEqual(calls.count, 0, "前の日に押印済みの丸を、読み直せないまま送った")

        await gateway.failLoads(false)
        await store.load()
        await store.tap(QADay.water)
        calls = await gateway.calls
        XCTAssertEqual(calls.map(\.date), ["2026-12-02"])
        XCTAssertEqual(store.slotState(QADay.water), .stamped)
    }

    /// 前の日に失敗した押印の client_id を、新しい日の押印に使わない（別の操作なので新しい id）
    func testPendingClientIdIsNotCarriedIntoNewDay() async {
        let gateway = QADayGateway()
        await gateway.failStamps(1)
        let clock = QAClock(noon)
        let store = HomeStore(gateway: gateway, now: { clock.now })
        await store.load()
        await store.tap(QADay.water)

        await gateway.setToday("2026-12-02")
        clock.now = dayStart
        await store.tap(QADay.water)

        let calls = await gateway.calls
        XCTAssertEqual(calls.map(\.date), ["2026-12-01", "2026-12-02"])
        XCTAssertNotEqual(calls[0].clientId, calls[1].clientId)
        XCTAssertEqual(store.slotState(QADay.water), .stamped)
    }

    /// 端末の時計が遅れていても、サーバーが「今日ではない」と断ったら読み直し、次のタップで今日の分を押せる
    func testServerNotTodayReloadsAndNextTapStampsToday() async {
        let gateway = QADayGateway()
        let store = HomeStore(gateway: gateway, now: { [noon] in noon })
        await store.load()

        await gateway.setToday("2026-12-02")
        await store.tap(QADay.water)
        XCTAssertEqual(store.today?.isoDate, "2026-12-02")
        XCTAssertEqual(store.slotState(QADay.water), .unstamped)

        await store.tap(QADay.water)
        let accepted = await gateway.accepted
        XCTAssertEqual(accepted, ["2026-12-02"])
        XCTAssertEqual(store.slotState(QADay.water), .stamped)
    }
}

// MARK: - QA 専用のモック

private final class QAClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ date: Date) { current = date }

    var now: Date {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
}

private struct QADayCall: Sendable {
    let key: SlotKey
    let date: String
    let clientId: UUID
}

/// 日付を自由に変えられるサーバー役。今日でない date は SC001 で断り、押印を覚えて読み直しに返す
private actor QADayGateway: HomeGateway {
    private(set) var calls: [QADayCall] = []
    private(set) var accepted: [String] = []
    private(set) var loads = 0
    private var today = "2026-12-01"
    private var stamps: [StampRecord] = []
    private var loadsFail = false
    private var stampFailures = 0

    func setToday(_ date: String) { today = date }
    func failLoads(_ value: Bool) { loadsFail = value }
    func failStamps(_ count: Int) { stampFailures = count }

    func setStamps(_ values: [(SlotKey, String)]) {
        stamps = values.map { StampRecord(routineId: $0.0.routineId, memberId: $0.0.memberId, date: $0.1) }
    }

    func loadHome() async throws -> HomeData {
        loads += 1
        if loadsFail { throw HomeGatewayError.transport }
        let mama = QADay.water.memberId
        return HomeData(
            today: FamilyDay(isoDate: today)!,
            members: [
                MemberRecord(id: mama, userId: UUID(), displayName: "ママ", role: "adult", createdAt: .distantPast)
            ],
            routines: [
                RoutineRecord(id: QADay.water.routineId, title: "水を飲む", icon: "drop", sortOrder: 1, archivedAt: nil),
                RoutineRecord(id: QADay.sleep.routineId, title: "早めに寝る", icon: "moon", sortOrder: 2, archivedAt: nil)
            ],
            assignees: [
                AssigneeRecord(routineId: QADay.water.routineId, memberId: mama),
                AssigneeRecord(routineId: QADay.sleep.routineId, memberId: mama)
            ],
            stamps: stamps,
            timeZoneIdentifier: "Asia/Tokyo",
            dayStartHour: 4
        )
    }

    func stamp(_ key: SlotKey, date: FamilyDay, clientId: UUID) async throws {
        calls.append(QADayCall(key: key, date: date.isoDate, clientId: clientId))
        if stampFailures > 0 {
            stampFailures -= 1
            throw HomeGatewayError.transport
        }
        guard date.isoDate == today else { throw HomeGatewayError.server(code: "SC001") }
        accepted.append(date.isoDate)
        stamps.append(StampRecord(routineId: key.routineId, memberId: key.memberId, date: date.isoDate))
    }
}

private enum QADay {
    static let mama = UUID(uuidString: "a0000000-0000-4000-8000-000000000002")!
    static let water = SlotKey(routineId: UUID(uuidString: "b0000000-0000-4000-8000-000000000001")!, memberId: mama)
    static let sleep = SlotKey(routineId: UUID(uuidString: "b0000000-0000-4000-8000-000000000003")!, memberId: mama)
}
