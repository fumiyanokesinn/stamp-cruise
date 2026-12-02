import Foundation
import StampCore
import XCTest

/// E-002-ios 受入テスト（QA 作成）。受入条件 8: 押印のロジック（RPC はモック）。
/// 実装役のモック・fixture は使わず、このファイルだけで完結させる。文言は受入条件のリテラルで比べる。
@MainActor
final class E002AcceptanceStampCoreTests: XCTestCase {
    private let offlineText = "つながらないみたい。つながったらもう一度ためしてね"

    // MARK: - (a) client_id

    /// 1 回の押す操作で client_id を 1 つ作り、通信失敗からの再試行では同じ client_id を使う
    func testRetryAfterTransportFailureReusesClientId() async {
        let gateway = QAGateway(data: QAFixture.data)
        await gateway.enqueue([.transport, nil])
        let ids = QAIdSource()
        let store = HomeStore(gateway: gateway, makeClientId: ids.next, now: { QAFixture.noon })
        await store.load()

        await store.tap(QAFixture.mamaWater)
        XCTAssertEqual(store.slotState(QAFixture.mamaWater), .unstamped)
        await store.tap(QAFixture.mamaWater)

        let calls = await gateway.calls
        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(calls.map(\.clientId), [calls[0].clientId, calls[0].clientId], "再試行で client_id が変わった")
        XCTAssertEqual(ids.count, 1, "1 回の押す操作で client_id を 2 つ以上作った")
        XCTAssertEqual(store.slotState(QAFixture.mamaWater), .stamped)
    }

    /// 別の押す操作（別の丸）は別の client_id
    func testEachTapOperationGetsItsOwnClientId() async {
        let gateway = QAGateway(data: QAFixture.data)
        let ids = QAIdSource()
        let store = HomeStore(gateway: gateway, makeClientId: ids.next, now: { QAFixture.noon })
        await store.load()

        await store.tap(QAFixture.mamaWater)
        await store.tap(QAFixture.papaSleep)

        let calls = await gateway.calls
        XCTAssertEqual(calls.count, 2)
        XCTAssertNotEqual(calls[0].clientId, calls[1].clientId)
        XCTAssertEqual(ids.count, 2)
    }

    /// stamp の date はサーバーから読んだ「今日」（D-107）
    func testStampUsesServerToday() async {
        let gateway = QAGateway(data: QAFixture.data)
        let store = HomeStore(gateway: gateway, now: { QAFixture.noon })
        await store.load()

        await store.tap(QAFixture.papaSleep)

        let calls = await gateway.calls
        XCTAssertEqual(calls.map(\.date), [QAFixture.today.isoDate])
        XCTAssertEqual(calls.map(\.key), [QAFixture.papaSleep])
    }

    // MARK: - (b) 連打

    /// 呼び出し中の連打で RPC は 1 回だけ
    func testRepeatedTapsDuringCallSendOnce() async {
        let gateway = QAGateway(data: QAFixture.data)
        await gateway.holdNextStamp()
        let store = HomeStore(gateway: gateway, now: { QAFixture.noon })
        await store.load()

        let first = Task { await store.tap(QAFixture.mamaWater) }
        await gateway.waitUntilHeld()
        XCTAssertEqual(store.slotState(QAFixture.mamaWater), .sending)

        for _ in 0..<5 {
            await store.tap(QAFixture.mamaWater)
        }
        let callsWhileHeld = await gateway.calls.count
        XCTAssertEqual(callsWhileHeld, 1, "呼び出し中の連打で RPC が増えた")

        await gateway.release()
        await first.value

        let calls = await gateway.calls
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(store.slotState(QAFixture.mamaWater), .stamped)
    }

    // MARK: - (c) 失敗

    /// 通信失敗: 丸は未押印に戻り、短い案内（7 と同じ文言）を出す
    func testTransportFailureRevertsAndShowsNotice() async {
        let gateway = QAGateway(data: QAFixture.data)
        await gateway.enqueue([.transport])
        let store = HomeStore(gateway: gateway, now: { QAFixture.noon })
        await store.load()

        await store.tap(QAFixture.kidSleep)

        XCTAssertEqual(store.slotState(QAFixture.kidSleep), .unstamped)
        XCTAssertEqual(store.notice, offlineText)
        // 一覧は消さない（押印失敗は短い案内だけ）
        guard case .loaded = store.phase else {
            return XCTFail("押印失敗で一覧が消えた: \(store.phase)")
        }
    }

    /// サーバーが断った失敗も、丸は未押印に戻り、同じ案内を出す
    func testServerFailureRevertsAndShowsNotice() async {
        let gateway = QAGateway(data: QAFixture.data)
        await gateway.enqueue([.server(code: "SC002")])
        let store = HomeStore(gateway: gateway, now: { QAFixture.noon })
        await store.load()

        await store.tap(QAFixture.kidSleep)

        XCTAssertEqual(store.slotState(QAFixture.kidSleep), .unstamped)
        XCTAssertEqual(store.notice, offlineText)
    }

    /// 他の丸の状態は失敗で変わらない
    func testFailureDoesNotTouchOtherSlots() async {
        let gateway = QAGateway(data: QAFixture.data(stamped: [QAFixture.papaStretch]))
        await gateway.enqueue([.transport])
        let store = HomeStore(gateway: gateway, now: { QAFixture.noon })
        await store.load()

        await store.tap(QAFixture.kidSleep)

        XCTAssertEqual(store.slotState(QAFixture.papaStretch), .stamped)
        XCTAssertEqual(store.slotState(QAFixture.mamaWater), .unstamped)
    }

    // MARK: - (d) 押印済み

    /// サーバーで押印済みの丸を押しても RPC を呼ばない
    func testTapOnServerStampedSlotDoesNotCall() async {
        let gateway = QAGateway(data: QAFixture.data(stamped: [QAFixture.mamaWater]))
        let store = HomeStore(gateway: gateway, now: { QAFixture.noon })
        await store.load()
        XCTAssertEqual(store.slotState(QAFixture.mamaWater), .stamped)

        await store.tap(QAFixture.mamaWater)

        let calls = await gateway.calls
        XCTAssertEqual(calls.count, 0)
        XCTAssertEqual(store.slotState(QAFixture.mamaWater), .stamped)
    }

    /// このアプリで押印済みにした丸をもう一度押しても RPC を呼ばない
    func testTapAfterSuccessDoesNotCallAgain() async {
        let gateway = QAGateway(data: QAFixture.data)
        let store = HomeStore(gateway: gateway, now: { QAFixture.noon })
        await store.load()

        await store.tap(QAFixture.mamaWater)
        await store.tap(QAFixture.mamaWater)

        let calls = await gateway.calls
        XCTAssertEqual(calls.count, 1)
    }

    /// 前の日の押印は今日の丸を押印済みにしない（サーバーの今日で読む）
    func testStampOfAnotherDayIsNotStamped() async {
        let other = StampRecord(
            routineId: QAFixture.mamaWater.routineId, memberId: QAFixture.mamaWater.memberId, date: "2026-11-30"
        )
        let gateway = QAGateway(data: QAFixture.data(extraStamps: [other]))
        let store = HomeStore(gateway: gateway, now: { QAFixture.noon })
        await store.load()

        XCTAssertEqual(store.slotState(QAFixture.mamaWater), .unstamped)
    }
}

// MARK: - QA 専用のモック

private struct QAStampCall: Sendable {
    let key: SlotKey
    let date: String
    let clientId: UUID
}

/// stamp の結果を先頭から 1 つずつ使う（nil は成功、尽きたら成功）。holdNextStamp で次の 1 回を止める。
private actor QAGateway: HomeGateway {
    private let data: HomeData
    private(set) var calls: [QAStampCall] = []
    private var outcomes: [HomeGatewayError?] = []
    private var shouldHold = false
    private var held: CheckedContinuation<Void, Never>?
    private var heldWaiters: [CheckedContinuation<Void, Never>] = []

    init(data: HomeData) {
        self.data = data
    }

    func enqueue(_ results: [HomeGatewayError?]) {
        outcomes.append(contentsOf: results)
    }

    func holdNextStamp() {
        shouldHold = true
    }

    func waitUntilHeld() async {
        if held != nil { return }
        await withCheckedContinuation { heldWaiters.append($0) }
    }

    func release() {
        held?.resume()
        held = nil
    }

    func loadHome() async throws -> HomeData {
        data
    }

    func stamp(_ key: SlotKey, date: FamilyDay, clientId: UUID) async throws {
        calls.append(QAStampCall(key: key, date: date.isoDate, clientId: clientId))
        if shouldHold {
            shouldHold = false
            await withCheckedContinuation { continuation in
                held = continuation
                heldWaiters.forEach { $0.resume() }
                heldWaiters = []
            }
        }
        let outcome = outcomes.isEmpty ? nil : outcomes.removeFirst()
        if let outcome {
            throw outcome
        }
    }
}

/// 作った client_id を数える
private final class QAIdSource: @unchecked Sendable {
    private let lock = NSLock()
    private var made = 0

    var count: Int {
        lock.withLock { made }
    }

    var next: @Sendable () -> UUID {
        { [self] in
            lock.withLock { made += 1 }
            return UUID()
        }
    }
}

/// seed（D-200）と同じ形の家族。id はこのテスト専用
private enum QAFixture {
    static let today = FamilyDay(isoDate: "2026-12-01")!
    /// 2026-12-01 12:00 JST（次の変わり目 12-02 04:00 JST より前）
    static let noon = Date(timeIntervalSince1970: 1_796_094_000)

    static let papa = UUID(uuidString: "a0000000-0000-4000-8000-000000000001")!
    static let mama = UUID(uuidString: "a0000000-0000-4000-8000-000000000002")!
    static let kid = UUID(uuidString: "a0000000-0000-4000-8000-000000000003")!
    static let water = UUID(uuidString: "b0000000-0000-4000-8000-000000000001")!
    static let stretch = UUID(uuidString: "b0000000-0000-4000-8000-000000000002")!
    static let sleep = UUID(uuidString: "b0000000-0000-4000-8000-000000000003")!

    static let mamaWater = SlotKey(routineId: water, memberId: mama)
    static let papaStretch = SlotKey(routineId: stretch, memberId: papa)
    static let papaSleep = SlotKey(routineId: sleep, memberId: papa)
    static let kidSleep = SlotKey(routineId: sleep, memberId: kid)

    static var data: HomeData { data() }

    static func data(stamped: [SlotKey] = [], extraStamps: [StampRecord] = []) -> HomeData {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        return HomeData(
            today: today,
            members: [
                MemberRecord(id: papa, userId: UUID(), displayName: "パパ", role: "adult", createdAt: base),
                MemberRecord(id: mama, userId: UUID(), displayName: "ママ", role: "adult", createdAt: base + 1),
                MemberRecord(id: kid, userId: nil, displayName: "こども", role: "child", createdAt: base + 2)
            ],
            routines: [
                RoutineRecord(id: water, title: "水を飲む", icon: "drop", sortOrder: 1, archivedAt: nil),
                RoutineRecord(id: stretch, title: "ストレッチ", icon: "arrow.left.and.right", sortOrder: 2, archivedAt: nil),
                RoutineRecord(id: sleep, title: "早めに寝る", icon: "moon.zzz", sortOrder: 3, archivedAt: nil)
            ],
            assignees: [
                AssigneeRecord(routineId: water, memberId: mama),
                AssigneeRecord(routineId: stretch, memberId: papa),
                AssigneeRecord(routineId: sleep, memberId: papa),
                AssigneeRecord(routineId: sleep, memberId: mama),
                AssigneeRecord(routineId: sleep, memberId: kid)
            ],
            stamps: stamped.map { StampRecord(routineId: $0.routineId, memberId: $0.memberId, date: today.isoDate) }
                + extraStamps,
            timeZoneIdentifier: "Asia/Tokyo",
            dayStartHour: 4
        )
    }
}
