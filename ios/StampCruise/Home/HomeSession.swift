import Observation
import StampCore

/// 起動の流れ: サインイン → ホームの読み込み。失敗したら「もう一度」でサインインからやり直す。
@MainActor
@Observable
final class HomeSession {
    enum SignInState: Equatable {
        case signingIn
        case failed
        case signedIn
    }

    private(set) var signInState: SignInState = .signingIn
    let store: HomeStore

    private let signIn: @MainActor () async throws -> Void
    private var isRunning = false

    init(store: HomeStore, signIn: @escaping @MainActor () async throws -> Void) {
        self.store = store
        self.signIn = signIn
    }

    convenience init(configuration: LaunchConfiguration) {
        let client = SupabaseBackend.makeClient(url: configuration.url, key: configuration.key)
        self.init(store: HomeStore(gateway: SupabaseHomeGateway(client: client))) {
            try await SupabaseBackend.signIn(client, email: configuration.email, password: configuration.password)
        }
    }

    /// 画面に出す状態。サインインの途中と失敗は、読み込み中・オフラインと同じ見せ方にする。
    var phase: HomePhase {
        switch signInState {
        case .signingIn: .loading
        case .failed: .offline
        case .signedIn: store.phase
        }
    }

    func start() async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }

        signInState = .signingIn
        do {
            try await signIn()
        } catch {
            signInState = .failed
            return
        }
        signInState = .signedIn
        await store.load()
    }
}
