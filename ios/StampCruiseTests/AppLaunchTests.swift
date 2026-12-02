import Foundation
import StampCore
@testable import StampCruise
import Supabase
import XCTest

final class LaunchModeTests: XCTestCase {
    private let owner = OwnerFixtures.ownerEnvironment()
    private let legacy = OwnerFixtures.legacyEnvironment

    func testFourVariablesChooseLegacy() {
        guard case .legacy(let configuration) = LaunchMode.resolve(environment: legacy, embeddedAccounts: nil) else {
            return XCTFail("legacy にならない")
        }
        XCTAssertEqual(configuration.email, "member@test.invalid")
    }

    func testEightVariablesChooseOwner() throws {
        guard case .owner(let launch) = LaunchMode.resolve(environment: owner, embeddedAccounts: nil) else {
            return XCTFail("owner にならない")
        }
        XCTAssertEqual(launch.url, URL(string: OwnerFixtures.url))
        XCTAssertEqual(launch.key, OwnerFixtures.key)
        XCTAssertEqual(launch.accounts.all.map(\.displayName), ["パパ", "ママ"])
        XCTAssertEqual(launch.accounts.all.map(\.slot), [.adult1, .adult2])
    }

    func testBothSetsChooseLegacy() {
        let both = owner.merging(legacy) { first, _ in first }

        guard case .legacy = LaunchMode.resolve(environment: both, embeddedAccounts: nil) else {
            return XCTFail("両方そろったら legacy")
        }
    }

    func testEachMissingOwnerVariableIsNotConfigured() {
        for name in owner.keys {
            var environment = owner
            environment[name] = nil

            XCTAssertEqual(LaunchMode.resolve(environment: environment, embeddedAccounts: nil), .notConfigured, name)
        }
    }

    func testEmptyOwnerVariableIsNotConfigured() {
        var environment = owner
        environment["STAMPCRUISE_ADULT2_NAME"] = ""

        XCTAssertEqual(LaunchMode.resolve(environment: environment, embeddedAccounts: nil), .notConfigured)
    }

    func testSameEmailIsNotConfigured() {
        var environment = owner
        environment["STAMPCRUISE_ADULT2_EMAIL"] = "PAPA@test.invalid"

        XCTAssertEqual(LaunchMode.resolve(environment: environment, embeddedAccounts: nil), .notConfigured)
    }

    func testNothingIsNotConfigured() {
        XCTAssertEqual(LaunchMode.resolve(environment: [:], embeddedAccounts: nil), .notConfigured)
    }

    func testDebugDoesNotReadEmbeddedAccounts() {
        let file = Data("""
        {"supabase":{"url":"https://example.invalid","publishableKey":"k"},
         "adults":[{"slot":"adult1","displayName":"A","email":"a@x.invalid","password":"p"},
                   {"slot":"adult2","displayName":"B","email":"b@x.invalid","password":"p"}]}
        """.utf8)

        XCTAssertEqual(LaunchMode.resolve(environment: [:], embeddedAccounts: file), .notConfigured)
        XCTAssertNil(LaunchMode.bundledAccounts())
    }
}

@MainActor
final class AppRootTests: XCTestCase {
    private func load(
        _ environment: [String: String],
        choice: SpyOwnerChoice,
        auth: SpyAuthStorage
    ) -> AppRoot {
        AppRoot.load(environment: environment, embeddedAccounts: nil, choiceStorage: choice, authStorage: auth)
    }

    func testOwnerResetRunsBeforeDestinationIsDecided() throws {
        let choice = SpyOwnerChoice(slot: .adult2)
        let auth = SpyAuthStorage()
        auth.store(key: SupabaseBackend.sessionKey, value: Data("old".utf8))
        var environment = OwnerFixtures.ownerEnvironment()
        environment["STAMPCRUISE_OWNER_RESET"] = "1"

        guard case .owner(let flow) = load(environment, choice: choice, auth: auth) else {
            return XCTFail("owner にならない")
        }

        XCTAssertEqual(flow.store.destination, .choosing, "選択済みのまま行き先が決まった")
        XCTAssertNil(choice.slot)
        XCTAssertNil(flow.homeSession)
        XCTAssertNil(auth.retrieve(key: SupabaseBackend.sessionKey))
    }

    func testWithoutResetSavedChoiceGoesHome() throws {
        let choice = SpyOwnerChoice(slot: .adult2)

        let root = load(OwnerFixtures.ownerEnvironment(), choice: choice, auth: SpyAuthStorage())
        guard case .owner(let flow) = root else {
            return XCTFail("owner にならない")
        }

        XCTAssertEqual(flow.store.destination, .home(.adult2))
        XCTAssertNotNil(flow.homeSession)
    }

    func testFirstLaunchIsChoosing() throws {
        let root = load(OwnerFixtures.ownerEnvironment(), choice: SpyOwnerChoice(), auth: SpyAuthStorage())
        guard case .owner(let flow) = root else {
            return XCTFail("owner にならない")
        }

        XCTAssertEqual(flow.store.destination, .choosing)
        XCTAssertNil(flow.homeSession)
    }

    func testLegacyNeverTouchesChoiceOrKeychain() {
        let choice = SpyOwnerChoice(slot: .adult1)
        let auth = SpyAuthStorage()
        var environment = OwnerFixtures.legacyEnvironment
        environment["STAMPCRUISE_OWNER_RESET"] = "1"
        environment["STAMPCRUISE_SESSION_BREAK"] = "1"

        guard case .legacy = load(environment, choice: choice, auth: auth) else {
            return XCTFail("legacy にならない")
        }

        XCTAssertEqual(choice.calls, 0)
        XCTAssertEqual(choice.slot, .adult1)
        XCTAssertEqual(auth.calls, 0)
    }

    func testBothSetsNeverTouchChoiceOrKeychain() {
        let choice = SpyOwnerChoice(slot: .adult1)
        let auth = SpyAuthStorage()
        var environment = OwnerFixtures.ownerEnvironment()
            .merging(OwnerFixtures.legacyEnvironment) { first, _ in first }
        environment["STAMPCRUISE_OWNER_RESET"] = "1"

        guard case .legacy = load(environment, choice: choice, auth: auth) else {
            return XCTFail("legacy にならない")
        }

        XCTAssertEqual(choice.calls + auth.calls, 0)
    }

    func testNotConfiguredNeverTouchesChoiceOrKeychain() {
        let choice = SpyOwnerChoice(slot: .adult1)
        let auth = SpyAuthStorage()

        guard case .notConfigured = load(["STAMPCRUISE_OWNER_RESET": "1"], choice: choice, auth: auth) else {
            return XCTFail("notConfigured にならない")
        }

        XCTAssertEqual(choice.calls + auth.calls, 0)
    }
}

final class SessionBreakTests: XCTestCase {
    private let key = SupabaseBackend.sessionKey

    func testBreakExpiresSessionAndInvalidatesRefreshTokenKeepingShape() throws {
        let storage = SpyAuthStorage()
        let original = OwnerFixtures.session(email: "mama@test.invalid")
        storage.store(key: key, value: try JSONEncoder().encode(original))

        DebugLaunchOverrides.apply(
            environment: ["STAMPCRUISE_SESSION_BREAK": "1"],
            choice: SpyOwnerChoice(),
            session: storage
        )

        let data = try XCTUnwrap(storage.retrieve(key: key))
        let broken = try JSONDecoder().decode(Session.self, from: data)
        XCTAssertTrue(broken.isExpired)
        XCTAssertNotEqual(broken.refreshToken, original.refreshToken)
        XCTAssertEqual(broken.accessToken, original.accessToken)
        XCTAssertEqual(broken.user, original.user)
    }

    func testBreakWithoutSessionDoesNothing() {
        let storage = SpyAuthStorage()

        DebugLaunchOverrides.apply(
            environment: ["STAMPCRUISE_SESSION_BREAK": "1"],
            choice: SpyOwnerChoice(),
            session: storage
        )

        XCTAssertTrue(storage.keys.isEmpty)
    }

    func testNoVariablesChangeNothing() throws {
        let storage = SpyAuthStorage()
        let choice = SpyOwnerChoice(slot: .adult1)
        let data = try JSONEncoder().encode(OwnerFixtures.session(email: "mama@test.invalid"))
        storage.store(key: key, value: data)

        DebugLaunchOverrides.apply(environment: [:], choice: choice, session: storage)

        XCTAssertEqual(storage.retrieve(key: key), data)
        XCTAssertEqual(choice.slot, .adult1)
    }
}
