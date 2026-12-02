import Foundation
import Supabase
import Synchronization

/// セッションをプロセス内にだけ持つ。Keychain に保存せず、起動のたびに消える（D-302）。
final class InMemoryAuthStorage: AuthLocalStorage {
    private let values = Mutex<[String: Data]>([:])

    func store(key: String, value: Data) {
        values.withLock { $0[key] = value }
    }

    func retrieve(key: String) -> Data? {
        values.withLock { $0[key] }
    }

    func remove(key: String) {
        values.withLock { $0[key] = nil }
    }
}
