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

    func testShowsLoadingBeforeSignInFinishes() {
        let session = HomeSession(store: HomeStore(gateway: StubHomeGateway())) {}

        XCTAssertEqual(session.phase, .loading)
    }
}

private actor StubHomeGateway: HomeGateway {
    static let today = FamilyDay(isoDate: "2026-12-01")!

    private(set) var loadCount = 0
    private var failingLoads: Int

    init(failingLoads: Int = 0) {
        self.failingLoads = failingLoads
    }

    func loadHome() async throws -> HomeData {
        loadCount += 1
        if failingLoads > 0 {
            failingLoads -= 1
            throw HomeGatewayError.transport
        }
        return HomeData(today: Self.today, members: [], routines: [], assignees: [], stamps: [])
    }

    func stamp(_ key: SlotKey, date: FamilyDay, clientId: UUID) async throws {}
}
