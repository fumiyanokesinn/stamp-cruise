import Foundation
import Observation
import StampCore
import Supabase

/// 持ち主の流れ: 選択の画面 → サインイン → ホーム。HomeSession は持ち主が決まってから作る。
@MainActor
@Observable
final class OwnerFlow {
    let accounts: OwnerAccounts
    let store: OwnerStore
    private(set) var homeSession: HomeSession?

    private let client: SupabaseClient
    private let clock: AppClock

    init(
        launch: OwnerLaunch,
        choiceStorage: any OwnerChoiceStorage,
        authStorage: any AuthLocalStorage,
        clock: AppClock
    ) {
        let client = SupabaseBackend.makeClient(url: launch.url, key: launch.key, storage: authStorage)
        self.client = client
        self.clock = clock
        accounts = launch.accounts
        store = OwnerStore(
            accounts: launch.accounts,
            storage: choiceStorage,
            authenticator: SupabaseOwnerAuthenticator(client: SupabaseOwnerAuthClient(client: client))
        )
        prepareHome()
    }

    /// 選んだ大人でサインインし、成功したらホームを用意する
    func choose(_ slot: OwnerSlot) async {
        await store.choose(slot)
        prepareHome()
    }

    #if DEBUG
    /// サインイン中の auth ユーザーの id（小文字）。owner.current の値
    var currentUserID: String? {
        SupabaseOwnerAuthClient(client: client).currentUserID()
    }
    #endif

    private func prepareHome() {
        guard homeSession == nil, case .home = store.destination else { return }
        let store = store
        homeSession = HomeSession(
            store: HomeStore(gateway: SupabaseHomeGateway(client: client), now: clock.now),
            now: clock.now,
            sleep: clock.sleep
        ) {
            try await store.signInForHome()
        }
    }
}
