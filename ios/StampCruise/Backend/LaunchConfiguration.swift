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
        func value(_ name: String) -> String? {
            environment[name].flatMap { $0.isEmpty ? nil : $0 }
        }

        guard let address = value("STAMPCRUISE_SUPABASE_URL"),
              let url = URL(string: address),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host(), !host.isEmpty,
              let key = value("STAMPCRUISE_SUPABASE_KEY"),
              let email = value("STAMPCRUISE_TEST_EMAIL"),
              let password = value("STAMPCRUISE_TEST_PASSWORD")
        else { return nil }

        return LaunchConfiguration(url: url, key: key, email: email, password: password)
        #else
        return nil
        #endif
    }
}
