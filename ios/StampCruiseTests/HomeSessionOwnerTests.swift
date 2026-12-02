import Foundation
import StampCore
@testable import StampCruise
import XCTest

/// 持ち主の流れのサインイン失敗（D-307 (1)）。旧経路の失敗の表示は変えない
@MainActor
final class HomeSessionOwnerTests: XCTestCase {
    func testRejectedSignInShowsRejectedAndDoesNotLoad() async {
        let gateway = StubHomeGateway()
        let session = HomeSession(store: HomeStore(gateway: gateway)) { throw OwnerSignInFailure.rejected }

        await session.start()

        XCTAssertEqual(session.signInState, .rejected)
        XCTAssertEqual(session.phase, .offline)
        let loads = await gateway.loadCount
        XCTAssertEqual(loads, 0)
    }

    func testRejectedIsAnnouncedOnceAndUnreachableIsNot() async {
        var announced: [String] = []
        let rejected = HomeSession(
            store: HomeStore(gateway: StubHomeGateway()),
            announce: { announced.append($0) },
            signIn: { throw OwnerSignInFailure.rejected }
        )
        let unreachable = HomeSession(
            store: HomeStore(gateway: StubHomeGateway()),
            announce: { announced.append($0) },
            signIn: { throw OwnerSignInFailure.unreachable }
        )

        await rejected.start()
        await unreachable.start()

        XCTAssertEqual(announced, [OwnerText.rejected])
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
}
