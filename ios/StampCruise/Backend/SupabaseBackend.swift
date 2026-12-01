import Foundation
import Supabase

/// サインインの失敗。呼ぶ側は「届かない」と「それ以外」を見分ける。
enum SignInError: Error, Equatable {
    /// 通信の失敗（応答が無い・届かない）。
    case transport
    /// それ以外（認証の拒否・サーバーのエラー応答など）。
    case other

    init(_ error: any Error) {
        self = error is URLError ? .transport : .other
    }
}

enum SupabaseBackend {
    static func makeClient(url: URL, key: String) -> SupabaseClient {
        SupabaseClient(
            supabaseURL: url,
            supabaseKey: key,
            options: SupabaseClientOptions(auth: .init(
                storage: InMemoryAuthStorage(),
                // 次のメジャー版の既定。指定しないと supabase-swift が実行時に警告を出す
                emitLocalSessionAsInitialSession: true
            ))
        )
    }

    static func signIn(_ client: SupabaseClient, email: String, password: String) async throws(SignInError) {
        do {
            try await client.auth.signIn(email: email, password: password)
        } catch {
            throw SignInError(error)
        }
    }
}
