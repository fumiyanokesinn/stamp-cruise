import Foundation
import StampCore
import Supabase

/// OwnerAuthenticator が使う認証クライアントの操作（テストで差し替える）
protocol OwnerAuthClient: Sendable {
    /// 保存済みセッションの user のメール。無ければ nil
    func storedSessionEmail() -> String?
    /// 保存済みセッションを使える状態にする（期限切れなら更新する）
    func refreshStoredSession() async throws
    func signIn(email: String, password: String) async throws
    func removeSession() async
}

struct SupabaseOwnerAuthClient: OwnerAuthClient {
    let client: SupabaseClient

    func storedSessionEmail() -> String? {
        client.auth.currentSession?.user.email
    }

    func refreshStoredSession() async throws {
        _ = try await client.auth.session
    }

    func signIn(email: String, password: String) async throws {
        try await client.auth.signIn(email: email, password: password)
    }

    func removeSession() async {
        try? await client.auth.signOut(scope: .local)
    }

    /// サインイン中の auth ユーザーの id（小文字）
    func currentUserID() -> String? {
        client.auth.currentUser?.id.uuidString.lowercased()
    }
}

/// D-306 の失敗の見分け: HTTP の状態から OwnerSignInFailure を作る
enum OwnerAuthFailure {
    static func classify(_ error: any Error) -> OwnerSignInFailure {
        if let failure = error as? OwnerSignInFailure { return failure }
        return OwnerSignInFailure(httpStatus: httpStatus(of: error))
    }

    /// 応答が無いとき（通信の失敗・応答の形が不明）は nil
    static func httpStatus(of error: any Error) -> Int? {
        guard let authError = error as? AuthError else { return nil }
        switch authError {
        case .api(_, _, _, let response): return response.statusCode
        // ライブラリがサーバーの「このセッションは無い」を受けてセッションを消したときの形
        case .sessionMissing: return 401
        default: return nil
        }
    }
}

struct SupabaseOwnerAuthenticator: OwnerAuthenticator {
    let client: any OwnerAuthClient

    func signIn(_ account: OwnerAccount) async throws {
        do {
            try await client.signIn(email: account.email, password: account.password)
        } catch {
            throw OwnerAuthFailure.classify(error)
        }
    }

    /// 保存済みセッションの user のメールが選んだ大人と同じで使えればそれを使う。
    /// 違う・無い・サーバーに断られたときはサインインし直す。届かないときはセッションを消さずに投げる。
    func restore(_ account: OwnerAccount) async throws {
        if let email = client.storedSessionEmail(), Self.normalized(email) == Self.normalized(account.email) {
            do {
                try await client.refreshStoredSession()
                return
            } catch {
                let failure = OwnerAuthFailure.classify(error)
                if failure == .unreachable { throw failure }
            }
        }
        try await signIn(account)
    }

    func discardSession() async {
        await client.removeSession()
    }

    private static func normalized(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
