import Foundation
import StampCore
import Supabase
import Synchronization

/// 呼び出しを数える持ち主の選択の保存先
final class SpyOwnerChoice: OwnerChoiceStorage {
    private let state = Mutex<(slot: OwnerSlot?, calls: Int)>((nil, 0))

    init(slot: OwnerSlot? = nil) {
        state.withLock { $0.slot = slot }
    }

    var calls: Int { state.withLock { $0.calls } }
    var slot: OwnerSlot? { state.withLock { $0.slot } }

    func load() -> OwnerSlot? { state.withLock { $0.calls += 1; return $0.slot } }
    func save(_ slot: OwnerSlot) { state.withLock { $0.calls += 1; $0.slot = slot } }
    func clear() { state.withLock { $0.calls += 1; $0.slot = nil } }
}

/// 呼び出しを数えるセッションの保存先
final class SpyAuthStorage: AuthLocalStorage {
    private let state = Mutex<(values: [String: Data], calls: Int)>(([:], 0))

    var calls: Int { state.withLock { $0.calls } }
    var keys: [String] { state.withLock { Array($0.values.keys) } }

    func store(key: String, value: Data) { state.withLock { $0.calls += 1; $0.values[key] = value } }
    func retrieve(key: String) -> Data? { state.withLock { $0.calls += 1; return $0.values[key] } }
    func remove(key: String) { state.withLock { $0.calls += 1; $0.values[key] = nil } }
}

enum OwnerFixtures {
    static let url = "http://backend.invalid:1234"
    static let key = "dummy-key"

    static func ownerEnvironment(
        mamaPassword: String = "mama-password"
    ) -> [String: String] {
        [
            "STAMPCRUISE_SUPABASE_URL": url,
            "STAMPCRUISE_SUPABASE_KEY": key,
            "STAMPCRUISE_ADULT1_NAME": "パパ",
            "STAMPCRUISE_ADULT1_EMAIL": "papa@test.invalid",
            "STAMPCRUISE_ADULT1_PASSWORD": "papa-password",
            "STAMPCRUISE_ADULT2_NAME": "ママ",
            "STAMPCRUISE_ADULT2_EMAIL": "mama@test.invalid",
            "STAMPCRUISE_ADULT2_PASSWORD": mamaPassword
        ]
    }

    static let legacyEnvironment = [
        "STAMPCRUISE_SUPABASE_URL": url,
        "STAMPCRUISE_SUPABASE_KEY": key,
        "STAMPCRUISE_TEST_EMAIL": "member@test.invalid",
        "STAMPCRUISE_TEST_PASSWORD": "member-password"
    ]

    static func session(
        email: String,
        refreshToken: String = "refresh-1",
        expiresAt: TimeInterval = 4_102_444_800
    ) -> Session {
        Session(
            accessToken: "access-1",
            tokenType: "bearer",
            expiresIn: 3600,
            expiresAt: expiresAt,
            refreshToken: refreshToken,
            user: User(
                id: UUID(uuidString: "40000000-0000-4000-8000-000000000002")!,
                appMetadata: [:],
                userMetadata: [:],
                aud: "authenticated",
                email: email,
                createdAt: Date(timeIntervalSince1970: 0),
                updatedAt: Date(timeIntervalSince1970: 0)
            )
        )
    }
}
