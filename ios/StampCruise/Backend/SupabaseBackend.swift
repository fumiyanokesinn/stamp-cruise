import Foundation
import Supabase

/// サインインの失敗（D-108 のテスト用サインイン）。呼ぶ側は「届かない」と「それ以外」を見分ける。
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
    /// セッションを置く Keychain の service（D-306 (c)）
    static let keychainService = "io.github.fumiyanokesinn.stampcruise.auth"
    /// セッションの保存キー。リセットと期限切れの書き換えが同じキーを触れるよう、明示する
    static let sessionKey = "supabase.auth.token"

    /// storage を渡さないと in-memory（テスト用サインイン）
    static func makeClient(
        url: URL,
        key: String,
        storage: any AuthLocalStorage = InMemoryAuthStorage()
    ) -> SupabaseClient {
        SupabaseClient(
            supabaseURL: url,
            supabaseKey: key,
            options: SupabaseClientOptions(auth: .init(
                storage: storage,
                storageKey: sessionKey,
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
