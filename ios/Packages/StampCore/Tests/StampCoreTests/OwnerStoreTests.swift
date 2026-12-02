import Foundation
import StampCore
import XCTest

@MainActor
final class OwnerStoreTests: XCTestCase {
    private struct Rig {
        let store: OwnerStore
        let storage: MockOwnerStorage
        let auth: MockOwnerAuthenticator
    }

    private func makeStore(
        accounts: OwnerAccounts? = OwnerSeed.accounts,
        stored: OwnerSlot? = nil,
        _ auth: MockOwnerAuthenticator = MockOwnerAuthenticator()
    ) -> Rig {
        let storage = MockOwnerStorage(stored)
        let store = OwnerStore(accounts: accounts, storage: storage, authenticator: auth)
        return Rig(store: store, storage: storage, auth: auth)
    }

    // MARK: 行き先

    func testNoAccountsIsNotConfigured() {
        let rig = makeStore(accounts: nil, stored: .adult1)
        let store = rig.store
        XCTAssertEqual(store.destination, .notConfigured)
    }

    func testNoChoiceIsChoosing() {
        let rig = makeStore()
        let store = rig.store
        XCTAssertEqual(store.destination, .choosing)
        XCTAssertNil(store.signingIn)
        XCTAssertNil(store.failure)
        XCTAssertNil(store.message)
    }

    func testStoredChoiceGoesHome() {
        XCTAssertEqual(makeStore(stored: .adult1).store.destination, .home(.adult1))
        XCTAssertEqual(makeStore(stored: .adult2).store.destination, .home(.adult2))
    }

    // MARK: 選択・保存・消去

    func testChooseSavesAfterSignInSucceedsAndGoesHome() async {
        let rig = makeStore()
        let store = rig.store
        let storage = rig.storage
        let auth = rig.auth
        await auth.holdNextSignIn()
        let task = Task { await store.choose(.adult2) }
        await auth.waitUntilSignInIsHeld()
        XCTAssertEqual(store.signingIn, .adult2)
        XCTAssertEqual(storage.events, [], "サインイン成功の前に保存しない")
        XCTAssertEqual(store.destination, .choosing)

        await auth.releaseSignIn()
        await task.value
        XCTAssertEqual(storage.events, ["save adult2"])
        XCTAssertEqual(storage.load(), .adult2)
        XCTAssertEqual(store.destination, .home(.adult2))
        XCTAssertNil(store.signingIn)
        let calls = await auth.signInCalls
        XCTAssertEqual(calls, [OwnerSeed.mama])
    }

    func testRapidChooseSignsInOnce() async {
        let rig = makeStore()
        let store = rig.store
        let storage = rig.storage
        let auth = rig.auth
        await auth.holdNextSignIn()
        let first = Task { await store.choose(.adult1) }
        await auth.waitUntilSignInIsHeld()
        await store.choose(.adult1)
        await store.choose(.adult2)
        await auth.releaseSignIn()
        await first.value
        let calls = await auth.signInCalls
        XCTAssertEqual(calls, [OwnerSeed.papa])
        XCTAssertEqual(storage.events, ["save adult1"])
        XCTAssertEqual(store.destination, .home(.adult1))
    }

    func testChooseWhileNotChoosingDoesNothing() async {
        let homeRig = makeStore(stored: .adult1)
        let home = homeRig.store
        let homeAuth = homeRig.auth
        await home.choose(.adult2)
        let rig = makeStore(accounts: nil)
        let none = rig.store
        let noneAuth = rig.auth
        await none.choose(.adult1)
        let homeCalls = await homeAuth.signInCalls
        let noneCalls = await noneAuth.signInCalls
        XCTAssertEqual(homeCalls, [])
        XCTAssertEqual(noneCalls, [])
        XCTAssertEqual(home.destination, .home(.adult1))
        XCTAssertEqual(none.destination, .notConfigured)
    }

    func testClearRemovesChoiceAndSessionAndReturnsToChoosing() async {
        let rig = makeStore(stored: .adult1)
        let store = rig.store
        let storage = rig.storage
        let auth = rig.auth
        await store.clear()
        XCTAssertNil(storage.load())
        XCTAssertEqual(storage.events, ["clear"])
        let discards = await auth.discardCount
        XCTAssertEqual(discards, 1)
        XCTAssertEqual(store.destination, .choosing)
    }

    func testClearWhileSigningInDoesNothing() async {
        let rig = makeStore()
        let store = rig.store
        let storage = rig.storage
        let auth = rig.auth
        await auth.holdNextSignIn()
        let task = Task { await store.choose(.adult1) }
        await auth.waitUntilSignInIsHeld()
        await store.clear()
        XCTAssertEqual(storage.events, [])
        let discards = await auth.discardCount
        XCTAssertEqual(discards, 0)
        await auth.releaseSignIn()
        await task.value
        XCTAssertEqual(store.destination, .home(.adult1))
    }

    func testSignInForHomeThrowsUnlessHome() async {
        let choosing = makeStore()
        let cleared = makeStore(stored: .adult1)
        await cleared.store.clear()
        let notConfigured = makeStore(accounts: nil)

        for rig in [choosing, cleared, notConfigured] {
            do {
                try await rig.store.signInForHome()
                XCTFail("home でないのに成功した")
            } catch {
                XCTAssertTrue(error is OwnerSignInFailure)
            }
            let restores = await rig.auth.restoreCalls
            XCTAssertEqual(restores.count, 0)
        }
    }

    func testSignInForHomeRestoresChosenOwner() async throws {
        let rig = makeStore(stored: .adult2)
        let store = rig.store
        let auth = rig.auth
        try await store.signInForHome()
        let restores = await auth.restoreCalls
        let signIns = await auth.signInCalls
        XCTAssertEqual(restores, [OwnerSeed.mama])
        XCTAssertEqual(signIns, [])
    }

    // MARK: 失敗

    func testRejectedAndUnreachableAreToldApart() async {
        struct Case { let status: Int?; let failure: OwnerSignInFailure; let text: String }
        let cases = [
            Case(status: 400, failure: .rejected, text: OwnerText.rejected),
            Case(status: 401, failure: .rejected, text: OwnerText.rejected),
            Case(status: 403, failure: .rejected, text: OwnerText.rejected),
            Case(status: 422, failure: .rejected, text: OwnerText.rejected),
            Case(status: 429, failure: .unreachable, text: HomeText.offline),
            Case(status: 500, failure: .unreachable, text: HomeText.offline),
            Case(status: nil, failure: .unreachable, text: HomeText.offline)
        ]
        for item in cases {
            let (status, expected, text) = (item.status, item.failure, item.text)
            XCTAssertEqual(OwnerSignInFailure(httpStatus: status), expected, "\(String(describing: status))")
            let rig = makeStore()
            let store = rig.store
            let storage = rig.storage
            let auth = rig.auth
            await auth.setSignInErrors([OwnerSignInFailure(httpStatus: status)])
            await store.choose(.adult1)
            XCTAssertEqual(store.failure, expected)
            XCTAssertEqual(store.message, text)
            XCTAssertEqual(store.destination, .choosing)
            XCTAssertNil(store.signingIn)
            XCTAssertEqual(storage.events, [], "失敗したら保存しない")
        }
    }

    func testUnknownErrorIsUnreachable() async {
        struct Boom: Error {}
        let rig = makeStore()
        let store = rig.store
        let auth = rig.auth
        await auth.setSignInErrors([Boom()])
        await store.choose(.adult1)
        XCTAssertEqual(store.failure, .unreachable)
        XCTAssertEqual(store.message, HomeText.offline)
    }

    func testCanChooseAgainAfterFailureAndNextChooseClearsFailure() async {
        let rig = makeStore()
        let store = rig.store
        let storage = rig.storage
        let auth = rig.auth
        await auth.setSignInErrors([OwnerSignInFailure.rejected, nil])
        await store.choose(.adult1)
        XCTAssertEqual(store.failure, .rejected)

        await auth.holdNextSignIn()
        let retry = Task { await store.choose(.adult2) }
        await auth.waitUntilSignInIsHeld()
        XCTAssertNil(store.failure, "次の choose の開始で前の failure を消す")
        XCTAssertNil(store.message)
        await auth.releaseSignIn()
        await retry.value

        XCTAssertEqual(store.destination, .home(.adult2))
        XCTAssertEqual(storage.events, ["save adult2"])
        let calls = await auth.signInCalls
        XCTAssertEqual(calls, [OwnerSeed.papa, OwnerSeed.mama])
    }

    func testOwnerTexts() {
        XCTAssertEqual(OwnerText.title, "この iPhone はどちら？")
        XCTAssertEqual(OwnerText.guidance, "この iPhone を使う人をえらんでね")
        XCTAssertEqual(OwnerText.notConfigured, "この iPhone の設定がまだみたい。Mac から入れ直してね")
        XCTAssertEqual(OwnerText.rejected, "アカウントの設定が合わないみたい。Mac から入れ直してね")
    }
}
