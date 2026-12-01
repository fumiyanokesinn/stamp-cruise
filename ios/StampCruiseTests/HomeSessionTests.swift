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
        return HomeData(today: Self.today, members: [], routines: [], assignees: [], stamps: [])
    }

    func stamp(_ key: SlotKey, date: FamilyDay, clientId: UUID) async throws {
        if failingStamps > 0 {
            failingStamps -= 1
            throw HomeGatewayError.transport
        }
    }
}
