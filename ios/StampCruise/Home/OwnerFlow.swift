import Foundation
import Observation
import StampCore
import Supabase

/// 持ち主の流れ: 選択の画面 → サインイン → ホーム。HomeSession は持ち主が決まってから作り、選択を消したら捨てる。
@MainActor
@Observable
final class OwnerFlow {
    let accounts: OwnerAccounts
    let store: OwnerStore
    /// 前のホームのもの。画面では familySession を使う
    private(set) var homeSession: HomeSession?
    private(set) var familySession: FamilySession?

    private let client: SupabaseClient
    private let clock: AppClock
    private let cache: FileCoreCache
    private let announce: @MainActor (String) -> Void

    /// announce は VoiceOver の読み上げ（テストで差し替える）。HomeSession にも同じものを渡す
    init(
        accounts: OwnerAccounts,
        store: OwnerStore,
        client: SupabaseClient,
        clock: AppClock,
        cache: FileCoreCache = FileCoreCache(),
        announce: @escaping @MainActor (String) -> Void = VoiceOver.announce
    ) {
        self.accounts = accounts
        self.store = store
        self.client = client
        self.clock = clock
        self.cache = cache
        self.announce = announce
        syncHome()
    }

    convenience init(
        launch: OwnerLaunch,
        choiceStorage: any OwnerChoiceStorage,
        authStorage: any AuthLocalStorage,
        clock: AppClock
    ) {
        let client = SupabaseBackend.makeClient(url: launch.url, key: launch.key, storage: authStorage)
        let cache = FileCoreCache()
        let store = OwnerStore(
            accounts: launch.accounts,
            storage: choiceStorage,
            authenticator: SupabaseOwnerAuthenticator(client: SupabaseOwnerAuthClient(client: client)),
            cache: cache
        )
        self.init(accounts: launch.accounts, store: store, client: client, clock: clock, cache: cache)
    }

    /// 選んだ大人でサインインし、成功したらホームを用意する。失敗の文言は読み上げる
    func choose(_ slot: OwnerSlot) async {
        await store.choose(slot)
        if let message = store.message { announce(message) }
        syncHome()
    }

    /// 「はじめる」
    func start() async {
        guard let slot = store.picked else { return }
        await choose(slot)
    }

    /// 選択とセッションを消して選択の画面に戻る（E-016 が使う）。ホームの HomeSession も捨てる
    func clear() async {
        await store.clear()
        syncHome()
    }

    #if DEBUG
    /// サインイン中の auth ユーザーの id（小文字）。owner.current の値
    var currentUserID: String? {
        SupabaseOwnerAuthClient(client: client).currentUserID()
    }
    #endif

    /// ホームは destination が home の間だけ持つ。別の大人を選んだら新しい HomeSession になる
    private func syncHome() {
        guard case .home = store.destination else {
            homeSession = nil
            familySession?.reset()
            familySession = nil
            return
        }
        guard homeSession == nil else { return }
        let store = store
        familySession = FamilySession(
            gateway: SupabaseCoreGateway(client: client),
            cache: cache,
            signals: SupabaseSignalSource(client: client),
            clock: clock,
            announce: announce
        ) {
            try await store.signInForHome()
        }
        homeSession = HomeSession(
            store: HomeStore(gateway: SupabaseHomeGateway(client: client), now: clock.now),
            announce: announce,
            now: clock.now,
            sleep: clock.sleep
        ) {
            try await store.signInForHome()
        }
    }
}
