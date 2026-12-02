import Foundation
import Observation
import StampCore

/// 持ち主が決まった後のアプリの中身: サインイン → 状態の読み込み → 合図を聞く。
/// 届いた状態を、報告（ReportSender）・演出（VoyageDirector）・探検（ExploreStore）へ配る
@MainActor
@Observable
final class FamilySession {
    enum SignInState: Equatable {
        case signingIn
        case failed
        /// サーバーに資格情報を断られた
        case rejected
        case signedIn
    }

    /// 日付の変わり目を過ぎても今日が変わらないとき・サインインできないときの、やり直しの間隔
    static let retryInterval: Duration = .seconds(30)

    let store: CoreStore
    let sender: ReportSender
    let director: VoyageDirector
    let explore: ExploreStore

    private(set) var signInState: SignInState = .signingIn
    /// 「もう一度」のたびに変わる。run を始め直す
    private(set) var attempt = 0
    /// ホームの探検のバーに見せる値。演出に合わせて少しずつ進む
    private(set) var exploration: ExplorationState?
    /// シートを出している間は、洞くつを出さない（2 つの画面は同時に出せない）
    var isSheetOpen = false {
        didSet { if oldValue, !isSheetOpen { applyExplore() } }
    }

    @ObservationIgnored private var plannedExploration: Int?
    private let signals: any SignalSource
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private let signIn: @MainActor () async throws -> Void
    private let announce: @MainActor (String) -> Void

    init(
        gateway: some CoreGateway,
        cache: some CoreCache,
        signals: some SignalSource,
        clock: AppClock,
        announce: @escaping @MainActor (String) -> Void = VoiceOver.announce,
        signIn: @escaping @MainActor () async throws -> Void
    ) {
        let store = CoreStore(gateway: gateway, cache: cache, now: clock.now)
        let acks = MomentAcks(store: store, gateway: gateway)
        let director = VoyageDirector(
            ack: { id in Task { await acks.send(id) } },
            onCue: { SoundPlayer.shared.follow($0) },
            announce: announce
        )
        self.store = store
        self.director = director
        self.signals = signals
        self.now = clock.now
        self.sleep = clock.sleep
        self.announce = announce
        self.signIn = signIn
        sender = ReportSender(
            actions: ReportActions(
                send: { report in
                    do throws(CoreGatewayError) {
                        try await store.send { try await gateway.report(report) }
                    } catch {
                        throw error == .transport ? ReportSendError.transport : .refused
                    }
                    guard let snapshot = VoyageSnapshot(store) else { throw ReportSendError.transport }
                    return snapshot
                },
                refresh: {
                    await store.refresh()
                    return VoyageSnapshot(store)
                }
            ),
            onEvent: { director.handle($0) }
        )
        explore = ExploreStore(actions: ExploreActions(
            openDiscovery: { id, clientId in
                do throws(CoreGatewayError) {
                    try await store.send { try await gateway.openDiscovery(id, clientId: clientId) }
                } catch {
                    throw error == .transport ? ExploreOpenError.transport : .refused
                }
                guard let new = ExploreSnapshot(store) else { throw ExploreOpenError.transport }
                return new
            },
            refresh: {
                await store.refresh()
                return ExploreSnapshot(store)
            },
            ack: { await acks.send($0) }
        ))
        store.onChange = { [weak self] in self?.distribute() }
        director.onIdle = { [weak self] in self?.applyExplore() }
        director.exploreSteps = { [weak self] _ in self?.exploreSteps() ?? [] }
    }

    // MARK: 起動

    /// 画面にいる間だけ動かす（キャンセルで止まる）
    func run() async {
        await start()
        // 端末に置いた前の状態を見せている間は、「もう一度」を押さなくてもやり直す
        while signInState == .failed, store.state != nil {
            guard (try? await sleep(Self.retryInterval)) != nil else { return }
            await start()
        }
        guard signInState == .signedIn else { return }
        for await _ in signals.signals() {
            await refresh()
        }
    }

    private func start() async {
        store.showCached()
        if signInState != .signedIn {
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
        }
        await store.load()
    }

    /// 「もう一度」
    func retry() {
        attempt += 1
    }

    /// 合図が届いた・前面に戻った・引っぱって更新した
    func refresh() async {
        guard signInState == .signedIn else {
            if signInState == .failed { retry() }
            return
        }
        await store.refresh()
        await sender.resend()
    }

    struct WatchKey: Equatable {
        let nextDayStart: Date?
        let signInState: SignInState
    }

    var watchKey: WatchKey {
        WatchKey(nextDayStart: store.state?.nextDayStart, signInState: signInState)
    }

    /// 日付の変わり目まで待って取り直す。サーバーの今日が変わるまで 30 秒ごとにくり返す
    func watchDayChange() async {
        guard signInState == .signedIn, let state = store.state else { return }
        do {
            let wait = state.nextDayStart.timeIntervalSince(now())
            if wait > 0 { try await sleep(.seconds(wait)) }
            await refresh()
            while store.state?.today == state.today {
                try await sleep(Self.retryInterval)
                await refresh()
            }
        } catch {
            return
        }
    }

    /// 持ち主を選び直すとき
    func reset() {
        sender.reset()
        director.reset()
    }

    // MARK: 状態を配る

    private func distribute() {
        guard let state = store.state, let voyage = VoyageSnapshot(store) else { return }
        sender.sync(voyage)
        director.update(
            voyage,
            routineIds: state.sections(for: state.me).flatMap(\.routines).map(\.id),
            isFresh: !store.isStale
        )
        applyExplore()
    }

    /// 報告と到着の演出が終わってから当てる。洞くつが演出の途中で開かないようにする
    private func applyExplore() {
        guard !isSheetOpen, director.isIdle, let new = ExploreSnapshot(store) else { return }
        plannedExploration = nil
        exploration = new.exploration
        explore.apply(new)
    }

    /// 今見せている所から、サーバーの新しい値まで。満ちて次へ進んだときは、いっぱいになる所まで
    private func exploreSteps() -> [BarStep] {
        guard let shown = exploration, let new = ExploreSnapshot(store)?.exploration else { return [] }
        let from = plannedExploration ?? shown.progress
        let target = new.progress >= from ? new.progress : shown.required
        guard target > from else { return [] }
        plannedExploration = target
        return ((from + 1)...target).map { value in
            BarStep(fraction: VoyageState.nearness(progress: value, required: shown.required)) { [weak self] in
                self?.exploration = ExplorationState(
                    planetId: shown.planetId, progress: value, required: shown.required,
                    remaining: max(0, shown.required - value),
                    speciesTotal: shown.speciesTotal, speciesFound: shown.speciesFound
                )
            }
        }
    }
}

/// 出来事を見せたことを知らせる。返事が無かったものは、次に同じ client_id で送り直す
@MainActor
private final class MomentAcks {
    private let store: CoreStore
    private let gateway: any CoreGateway
    private var clientIds: [UUID: UUID] = [:]

    init(store: CoreStore, gateway: any CoreGateway) {
        self.store = store
        self.gateway = gateway
    }

    func send(_ momentId: UUID) async {
        let clientId = clientIds[momentId] ?? UUID()
        clientIds[momentId] = clientId
        do throws(CoreGatewayError) {
            try await store.send { [gateway] in try await gateway.ackMoment(momentId, clientId: clientId) }
            clientIds[momentId] = nil
        } catch {
            guard error != .transport else { return }
            clientIds[momentId] = nil
            await store.refresh()
        }
    }
}

/// サーバーの moments の 1 つ
private struct ServerMoment: Decodable {
    let id: UUID
    let kind: String

    var voyageKind: VoyageMoment.Kind? {
        switch kind {
        case "arrived": .arrived
        case "all_reported": .allReported
        default: nil
        }
    }
}

private extension VoyageSnapshot {
    @MainActor
    init?(_ store: CoreStore) {
        guard let state = store.state else { return nil }
        let moments = (try? state.decode(.moments, as: [ServerMoment].self)) ?? []
        guard let snapshot = try? state.voyageSnapshot(moments: moments.compactMap { moment in
            moment.voyageKind.map { VoyageMoment(id: moment.id, kind: $0) }
        }) else { return nil }
        self = snapshot
    }
}

private extension ExploreSnapshot {
    @MainActor
    init?(_ store: CoreStore) {
        guard let state = store.state,
              let discovery = try? state.decode(.discovery, as: DiscoveryQueue.self),
              let aquarium = try? state.decode(.aquarium, as: AquariumState.self)
        else { return nil }
        self.init(
            exploration: try? state.decode(.exploration, as: ExplorationState.self),
            discovery: discovery,
            aquarium: aquarium,
            // 端末に置いた前の状態では、洞くつを出さない（のぞけないため）
            moments: store.isStale ? [] : (try? state.decode(.moments, as: [ExploreMoment].self)) ?? []
        )
    }
}
