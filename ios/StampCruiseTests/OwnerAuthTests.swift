import Foundation
import StampCore
@testable import StampCruise
import Supabase
import Synchronization
import XCTest

private final class FakeOwnerAuthClient: OwnerAuthClient {
    struct State {
        var storedEmail: String?
        var refreshError: (any Error)?
        var signInError: (any Error)?
        var log: [String] = []
    }

    let state: Mutex<State>

    init(storedEmail: String? = nil, refreshError: (any Error)? = nil, signInError: (any Error)? = nil) {
        state = Mutex(State(storedEmail: storedEmail, refreshError: refreshError, signInError: signInError))
    }

    var log: [String] { state.withLock { $0.log } }

    func storedSessionEmail() -> String? { state.withLock { $0.storedEmail } }

    func refreshStoredSession() async throws {
        try state.withLock { state in
            state.log.append("refresh")
            if let error = state.refreshError { throw error }
        }
    }

    func signIn(email: String, password: String) async throws {
        try state.withLock { state in
            state.log.append("signIn:\(email)")
            if let error = state.signInError { throw error }
        }
    }

    func removeSession() async { state.withLock { $0.log.append("remove") } }
}

private func apiError(status: Int) -> AuthError {
    .api(
        message: "x",
        errorCode: .unknown,
        underlyingData: Data(),
        underlyingResponse: HTTPURLResponse(
            url: URL(string: "http://backend.invalid")!, statusCode: status, httpVersion: nil, headerFields: nil
        )!
    )
}

final class OwnerAuthenticatorTests: XCTestCase {
    private let mama = OwnerAccount(slot: .adult2, displayName: "ママ", email: "mama@test.invalid", password: "pw")

    private func restore(_ client: FakeOwnerAuthClient) async -> OwnerSignInFailure? {
        do {
            try await SupabaseOwnerAuthenticator(client: client).restore(mama)
            return nil
        } catch {
            return error as? OwnerSignInFailure
        }
    }

    func testUsableSessionOfSameEmailIsUsedWithoutSignIn() async {
        let client = FakeOwnerAuthClient(storedEmail: "mama@test.invalid")

        let failure = await restore(client)

        XCTAssertNil(failure)
        XCTAssertEqual(client.log, ["refresh"])
    }

    func testEmailComparisonIgnoresCaseAndSpaces() async {
        let client = FakeOwnerAuthClient(storedEmail: " Mama@Test.invalid ")

        let failure = await restore(client)

        XCTAssertNil(failure)
        XCTAssertEqual(client.log, ["refresh"])
    }

    func testDifferentEmailSignsInAgain() async {
        let client = FakeOwnerAuthClient(storedEmail: "papa@test.invalid")

        let failure = await restore(client)

        XCTAssertNil(failure)
        XCTAssertEqual(client.log, ["signIn:mama@test.invalid"])
    }

    func testMissingSessionSignsInAgain() async {
        let client = FakeOwnerAuthClient(storedEmail: nil)

        let failure = await restore(client)

        XCTAssertNil(failure)
        XCTAssertEqual(client.log, ["signIn:mama@test.invalid"])
    }

    func testRejectedRefreshSignsInAgain() async {
        let client = FakeOwnerAuthClient(storedEmail: "mama@test.invalid", refreshError: apiError(status: 400))

        let failure = await restore(client)

        XCTAssertNil(failure)
        XCTAssertEqual(client.log, ["refresh", "signIn:mama@test.invalid"])
    }

    func testSessionMissingDuringRefreshSignsInAgain() async {
        let client = FakeOwnerAuthClient(storedEmail: "mama@test.invalid", refreshError: AuthError.sessionMissing)

        let failure = await restore(client)

        XCTAssertNil(failure)
        XCTAssertEqual(client.log, ["refresh", "signIn:mama@test.invalid"])
    }

    func testUnreachableRefreshThrowsWithoutSigningInOrDiscarding() async {
        for error in [URLError(.cannotConnectToHost) as any Error, apiError(status: 503), apiError(status: 429)] {
            let client = FakeOwnerAuthClient(storedEmail: "mama@test.invalid", refreshError: error)

            let failure = await restore(client)

            XCTAssertEqual(failure, .unreachable, "\(error)")
            XCTAssertEqual(client.log, ["refresh"], "セッションを消さず、サインインし直さない: \(error)")
        }
    }

    func testRejectedSignInAfterRejectedRefreshThrowsRejected() async {
        let client = FakeOwnerAuthClient(
            storedEmail: "mama@test.invalid",
            refreshError: apiError(status: 400),
            signInError: apiError(status: 400)
        )

        let failure = await restore(client)

        XCTAssertEqual(failure, .rejected)
    }

    func testSignInFailuresAreClassifiedByStatus() async {
        let cases: [(any Error, OwnerSignInFailure)] = [
            (apiError(status: 400), .rejected),
            (apiError(status: 401), .rejected),
            (apiError(status: 403), .rejected),
            (apiError(status: 422), .rejected),
            (apiError(status: 429), .unreachable),
            (apiError(status: 500), .unreachable),
            (apiError(status: 503), .unreachable),
            (URLError(.timedOut), .unreachable),
            (NSError(domain: "x", code: 1), .unreachable)
        ]
        for (error, expected) in cases {
            let client = FakeOwnerAuthClient(signInError: error)
            do {
                try await SupabaseOwnerAuthenticator(client: client).signIn(mama)
                XCTFail("投げない: \(error)")
            } catch {
                XCTAssertEqual(error as? OwnerSignInFailure, expected)
            }
        }
    }

    func testDiscardRemovesSession() async {
        let client = FakeOwnerAuthClient()

        await SupabaseOwnerAuthenticator(client: client).discardSession()

        XCTAssertEqual(client.log, ["remove"])
    }
}

final class OwnerAuthFailureTests: XCTestCase {
    func testHTTPStatusOfAPIError() {
        XCTAssertEqual(OwnerAuthFailure.httpStatus(of: apiError(status: 422)), 422)
    }

    func testNoStatusWithoutResponse() {
        XCTAssertNil(OwnerAuthFailure.httpStatus(of: URLError(.notConnectedToInternet)))
        XCTAssertNil(OwnerAuthFailure.httpStatus(of: NSError(domain: "x", code: 1)))
    }

    func testOwnerSignInFailurePassesThrough() {
        XCTAssertEqual(OwnerAuthFailure.classify(OwnerSignInFailure.rejected), .rejected)
    }
}

final class UserDefaultsOwnerChoiceTests: XCTestCase {
    private func makeDefaults() throws -> UserDefaults {
        let name = "owner-choice-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return defaults
    }

    func testSaveLoadClear() throws {
        let defaults = try makeDefaults()
        let choice = UserDefaultsOwnerChoice(defaults: defaults)
        XCTAssertNil(choice.load())

        choice.save(.adult2)
        XCTAssertEqual(choice.load(), .adult2)
        XCTAssertEqual(defaults.string(forKey: "owner.slot"), "adult2")

        choice.save(.adult1)
        XCTAssertEqual(choice.load(), .adult1)

        choice.clear()
        XCTAssertNil(choice.load())
    }

    func testUnknownValueIsNil() throws {
        let defaults = try makeDefaults()
        defaults.set("adult3", forKey: "owner.slot")

        XCTAssertNil(UserDefaultsOwnerChoice(defaults: defaults).load())
    }
}
