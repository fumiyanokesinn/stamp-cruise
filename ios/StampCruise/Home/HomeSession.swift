import Foundation
import Observation
import StampCore
import SwiftUI

/// 起動の流れ: サインイン → ホームの読み込み。失敗したら「もう一度」でサインインからやり直す。
@MainActor
@Observable
final class HomeSession {
    enum SignInState: Equatable {
        case signingIn
        case failed
        /// 選択済みの起動でサーバーに資格情報を断られた（D-307 (1)）。選択は消さない
        case rejected
        case signedIn
    }

    private(set) var signInState: SignInState = .signingIn
    let store: HomeStore
    /// 「やること管理」の通信。nil のときは歯車を出さない
    let routineGateway: (any RoutineGateway)?

    private let signIn: @MainActor () async throws -> Void
    private let announce: @MainActor (String) -> Void
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private var isRunning = false

    /// 日付の変わり目を過ぎても、サーバーの今日がまだ変わっていないときの読み直しの間隔
    static let retryInterval: Duration = .seconds(30)

    /// now と sleep はテストで差し替える（待ち方を注入する）
    init(
        store: HomeStore,
        routineGateway: (any RoutineGateway)? = nil,
        announce: @escaping @MainActor (String) -> Void = VoiceOver.announce,
        now: @escaping @Sendable () -> Date = Date.init,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        signIn: @escaping @MainActor () async throws -> Void
    ) {
        self.store = store
        self.routineGateway = routineGateway
        self.announce = announce
        self.now = now
        self.sleep = sleep
        self.signIn = signIn
    }

    /// 時計（now・sleep）は HomeStore と HomeSession の両方に同じものを渡す
    convenience init(configuration: LaunchConfiguration, clock: AppClock = .system) {
        let client = SupabaseBackend.makeClient(url: configuration.url, key: configuration.key)
        self.init(
            store: HomeStore(gateway: SupabaseHomeGateway(client: client), now: clock.now),
            routineGateway: SupabaseRoutineGateway(client: client),
            now: clock.now,
            sleep: clock.sleep
        ) {
            try await SupabaseBackend.signIn(client, email: configuration.email, password: configuration.password)
        }
    }

    /// 日付の見張りを張り直す条件。変わり目かサインインの状態が変わったら張り直す
    /// （「もう一度」で signingIn を通ると見張りは止まるので、signedIn に戻ったときに張り直す必要がある）
    struct WatchKey: Equatable {
        let nextDayStart: Date?
        let signInState: SignInState
    }

    var watchKey: WatchKey {
        WatchKey(nextDayStart: store.nextDayStart, signInState: signInState)
    }

    /// 画面に出す状態。サインインの途中と失敗（rejected も。画面は signInState で見分ける）は、読み込み中・オフラインと同じ見せ方にする。
    var phase: HomePhase {
        switch signInState {
        case .signingIn: .loading
        case .failed, .rejected: .offline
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
            if (error as? OwnerSignInFailure) == .rejected {
                signInState = .rejected
                announce(OwnerText.rejected)
            } else {
                signInState = .failed
            }
            return
        }
        signInState = .signedIn
        await store.load()
    }

    /// 前面に戻ったときなどに今日の一覧を読み直す。サインイン前は何もしない。
    func refresh() async {
        guard signInState == .signedIn else { return }
        await store.refresh()
    }

    /// 日付の変わり目まで待って読み直す。サーバーの今日がまだ変わっていなければ 30 秒ごとに読み直し、
    /// 変わったら次の変わり目まで待つ。画面にいる間だけ動かす（キャンセルで止まる）。
    func watchDayChange() async {
        while !Task.isCancelled, signInState == .signedIn, let start = store.nextDayStart {
            let wait = start.timeIntervalSince(now())
            do {
                if wait > 0 { try await sleep(.seconds(wait)) }
                let before = store.today
                await refresh()
                while store.today == before {
                    try await sleep(Self.retryInterval)
                    await refresh()
                }
            } catch {
                return
            }
        }
    }

    /// 押印する。失敗したら案内を VoiceOver で読み上げる（同じ案内が続いても毎回）。
    func tap(_ key: SlotKey) async {
        // 押印済み・送信中の丸は押印されないまま残らないので、前の案内を読み直すことはない
        await store.tap(key)
        if store.slotState(key) == .unstamped, let notice = store.notice {
            announce(notice)
        }
    }
}
