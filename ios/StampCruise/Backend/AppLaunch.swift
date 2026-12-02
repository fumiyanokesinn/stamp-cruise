import Foundation
import StampCore
import Supabase

/// 持ち主の流れの接続先と 2 アカウント（D-306 (a)(b)）
struct OwnerLaunch: Equatable, Sendable {
    let url: URL
    let key: String
    let accounts: OwnerAccounts

    #if DEBUG
    /// 接続先の 2 つと、大人 2 人の 3 つずつ（計 8 つ）がそろったときだけ値を返す
    static func load(from environment: [String: String]) -> OwnerLaunch? {
        func account(_ slot: OwnerSlot, _ prefix: String) -> OwnerAccount? {
            guard let name = LaunchConfiguration.value("\(prefix)_NAME", in: environment),
                  let email = LaunchConfiguration.value("\(prefix)_EMAIL", in: environment),
                  let password = LaunchConfiguration.value("\(prefix)_PASSWORD", in: environment)
            else { return nil }
            return OwnerAccount(slot: slot, displayName: name, email: email, password: password)
        }

        guard let connection = LaunchConfiguration.connection(from: environment),
              let adult1 = account(.adult1, "STAMPCRUISE_ADULT1"),
              let adult2 = account(.adult2, "STAMPCRUISE_ADULT2"),
              let accounts = OwnerAccounts(adult1: adult1, adult2: adult2)
        else { return nil }
        return OwnerLaunch(url: connection.url, key: connection.key, accounts: accounts)
    }
    #endif
}

/// 起動の設定（D-306 (b)）。DEBUG は環境変数だけ、Release は埋め込みの accounts.json だけを読む。
enum LaunchMode: Equatable {
    /// D-108 のテスト用サインイン（in-memory。持ち主の選択と Keychain を使わない）
    case legacy(LaunchConfiguration)
    case owner(OwnerLaunch)
    case notConfigured

    /// 優先順: 4 つがそろう → legacy、8 つがそろう → owner、どちらでもない → notConfigured
    static func resolve(environment: [String: String], embeddedAccounts: Data?) -> LaunchMode {
        #if DEBUG
        if let configuration = LaunchConfiguration.load(from: environment) { return .legacy(configuration) }
        if let owner = OwnerLaunch.load(from: environment) { return .owner(owner) }
        return .notConfigured
        #else
        guard let data = embeddedAccounts, let file = AccountsFile.decode(data) else { return .notConfigured }
        return .owner(OwnerLaunch(url: file.url, key: file.publishableKey, accounts: file.accounts))
        #endif
    }

    /// Release のアプリに埋め込まれた accounts.json。DEBUG は読まない
    static func bundledAccounts() -> Data? {
        #if DEBUG
        return nil
        #else
        return Bundle.main.url(forResource: "accounts", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
        #endif
    }
}

/// 起動で決まるアプリの中身
@MainActor
enum AppRoot {
    case legacy(HomeSession)
    case owner(OwnerFlow)
    case notConfigured

    /// 保存先は引数で受ける（テストで差し替える）。持ち主の流れのときだけ使う
    static func load(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        embeddedAccounts: Data? = LaunchMode.bundledAccounts(),
        choiceStorage: any OwnerChoiceStorage = UserDefaultsOwnerChoice(),
        authStorage: any AuthLocalStorage = KeychainLocalStorage(service: SupabaseBackend.keychainService)
    ) -> AppRoot {
        let clock = AppClock.load(from: environment)
        switch LaunchMode.resolve(environment: environment, embeddedAccounts: embeddedAccounts) {
        case .legacy(let configuration):
            return .legacy(HomeSession(configuration: configuration, clock: clock))
        case .owner(let launch):
            #if DEBUG
            // 行き先を決める前に、選択とセッションを消す・壊す
            DebugLaunchOverrides.apply(environment: environment, choice: choiceStorage, session: authStorage)
            #endif
            return .owner(OwnerFlow(
                launch: launch, choiceStorage: choiceStorage, authStorage: authStorage, clock: clock
            ))
        case .notConfigured:
            return .notConfigured
        }
    }
}

#if DEBUG
/// DEBUG だけの起動時の差し替え（D-306 (b)）。Release には入らない
enum DebugLaunchOverrides {
    static func apply(
        environment: [String: String],
        choice: any OwnerChoiceStorage,
        session: any AuthLocalStorage
    ) {
        if environment["STAMPCRUISE_OWNER_RESET"] == "1" {
            choice.clear()
            try? session.remove(key: SupabaseBackend.sessionKey)
        }
        if environment["STAMPCRUISE_SESSION_BREAK"] == "1" {
            breakSession(in: session)
        }
    }

    /// 保存済みセッションを期限切れにし、refresh token を無効な値にする。形は保つ（サーバーに断られる経路を通すため）
    static func breakSession(in storage: any AuthLocalStorage) {
        let key = SupabaseBackend.sessionKey
        guard let data = try? storage.retrieve(key: key),
              var session = try? JSONDecoder().decode(Session.self, from: data)
        else { return }
        session.expiresAt = 0
        session.expiresIn = 0
        session.refreshToken = "invalid-refresh-token"
        guard let broken = try? JSONEncoder().encode(session) else { return }
        try? storage.store(key: key, value: broken)
    }
}
#endif
