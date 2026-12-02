import Foundation
import StampCore
@testable import StampCruise
import Synchronization
import XCTest

private final class StubOwnerAuthenticator: OwnerAuthenticator {
    private let signInError = Mutex<(any Error)?>(nil)
    private let discards = Mutex(0)

    func failNextSignIn(_ error: (any Error)?) { signInError.withLock { $0 = error } }
    var discardCount: Int { discards.withLock { $0 } }

    func signIn(_ account: OwnerAccount) async throws {
        if let error = signInError.withLock({ $0 }) { throw error }
    }

    func restore(_ account: OwnerAccount) async throws {}
    func discardSession() async { discards.withLock { $0 += 1 } }
}

@MainActor
final class OwnerFlowTests: XCTestCase {
    private let accounts = OwnerAccounts(
        adult1: OwnerAccount(slot: .adult1, displayName: "パパ", email: "papa@test.invalid", password: "pw"),
        adult2: OwnerAccount(slot: .adult2, displayName: "ママ", email: "mama@test.invalid", password: "pw")
    )!

    private struct Rig {
        let flow: OwnerFlow
        let auth: StubOwnerAuthenticator
        let announced: Announced
    }

    @MainActor
    final class Announced {
        var texts: [String] = []
    }

    private func makeFlow(stored: OwnerSlot? = nil) -> Rig {
        let auth = StubOwnerAuthenticator()
        let announced = Announced()
        let store = OwnerStore(accounts: accounts, storage: SpyOwnerChoice(slot: stored), authenticator: auth)
        let client = SupabaseBackend.makeClient(url: URL(string: OwnerFixtures.url)!, key: OwnerFixtures.key)
        let flow = OwnerFlow(
            accounts: accounts,
            store: store,
            client: client,
            clock: .system,
            announce: { announced.texts.append($0) }
        )
        return Rig(flow: flow, auth: auth, announced: announced)
    }

    func testChoosingCreatesHomeSessionAndClearDiscardsIt() async {
        let rig = makeFlow()
        XCTAssertNil(rig.flow.homeSession)

        await rig.flow.choose(.adult2)
        XCTAssertNotNil(rig.flow.homeSession)

        await rig.flow.clear()
        XCTAssertEqual(rig.flow.store.destination, .choosing)
        XCTAssertNil(rig.flow.homeSession, "選択を消したのにホームが残った")
        XCTAssertEqual(rig.auth.discardCount, 1)
    }

    func testChoosingAnotherOwnerAfterClearMakesNewHomeSession() async throws {
        let rig = makeFlow(stored: .adult1)
        let first = try XCTUnwrap(rig.flow.homeSession)

        await rig.flow.clear()
        await rig.flow.choose(.adult2)

        let second = try XCTUnwrap(rig.flow.homeSession)
        XCTAssertFalse(first === second)
        XCTAssertEqual(rig.flow.store.destination, .home(.adult2))
    }

    func testClearedHomeSessionCannotSignIn() async {
        let rig = makeFlow(stored: .adult1)
        let session = try? XCTUnwrap(rig.flow.homeSession)

        await rig.flow.clear()
        await session?.start()

        XCTAssertEqual(session?.signInState, .rejected, "持ち主がいないのに signedIn になった")
    }

    func testFailureMessageIsAnnouncedEveryTime() async {
        let rig = makeFlow()
        rig.auth.failNextSignIn(OwnerSignInFailure.rejected)

        await rig.flow.choose(.adult1)
        await rig.flow.choose(.adult1)

        XCTAssertEqual(rig.announced.texts, [OwnerText.rejected, OwnerText.rejected])
        XCTAssertNil(rig.flow.homeSession)
    }

    func testSuccessAnnouncesNothing() async {
        let rig = makeFlow()

        await rig.flow.choose(.adult1)

        XCTAssertEqual(rig.announced.texts, [])
    }
}
