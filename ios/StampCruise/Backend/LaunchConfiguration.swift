import Foundation

/// DEBUG ビルドで launch environment から渡す接続先とテストユーザー（D-302）。
struct LaunchConfiguration: Equatable, Sendable {
    let url: URL
    let key: String
    let email: String
    let password: String

    /// 4 つ全部がそろい URL が http/https のときだけ値を返す。Release では常に nil。
    static func load(from environment: [String: String]) -> LaunchConfiguration? {
        #if DEBUG
        guard let connection = connection(from: environment),
              let email = value("STAMPCRUISE_TEST_EMAIL", in: environment),
              let password = value("STAMPCRUISE_TEST_PASSWORD", in: environment)
        else { return nil }

        return LaunchConfiguration(url: connection.url, key: connection.key, email: email, password: password)
        #else
        return nil
        #endif
    }
}

#if DEBUG
extension LaunchConfiguration {
    /// 空でない値だけ返す
    static func value(_ name: String, in environment: [String: String]) -> String? {
        environment[name].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// 接続先（D-302 と D-306 (b) で共通の 2 つ）。URL は http/https だけ
    static func connection(from environment: [String: String]) -> (url: URL, key: String)? {
        guard let address = value("STAMPCRUISE_SUPABASE_URL", in: environment),
              let url = URL(string: address),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host(), !host.isEmpty,
              let key = value("STAMPCRUISE_SUPABASE_KEY", in: environment)
        else { return nil }
        return (url, key)
    }
}
#endif
