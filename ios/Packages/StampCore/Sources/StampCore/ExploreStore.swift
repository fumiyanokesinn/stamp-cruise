import Foundation
import Observation

public enum ExplorePhase: Sendable, Equatable {
    /// 未開封なし、または閉じた後
    case idle
    /// 洞くつが光っている
    case waiting(UUID)
    /// 送信中
    case opening(UUID)
    /// 届いたか分からない。もう一度のぞくと同じ client_id で送り直す
    case retry(UUID)
    /// 発見の画面
    case revealed(AquariumItem)
}

/// のぞくときの失敗
public enum ExploreOpenError: Error, Sendable, Equatable {
    /// 返事が無い
    case transport
    /// サーバーが返事をして断った
    case refused
}

/// explore が土台（CoreStore・CoreGateway）に頼む 3 つの操作
public struct ExploreActions: Sendable {
    /// open_discovery を呼び、返った最新状態を土台に当ててから、その explore の部分を返す。
    /// 断られたら ExploreOpenError.refused、返事が無いときは ExploreOpenError.transport を投げる
    public let openDiscovery: @MainActor @Sendable (_ id: UUID, _ clientId: UUID) async throws -> ExploreSnapshot
    /// 最新状態を取り直す。取れなければ nil
    public let refresh: @MainActor @Sendable () async -> ExploreSnapshot?
    /// 出来事を見せたことを知らせる（ack_moment）。client_id と送り直し、返った状態を当てることは、つなぐ側が持つ
    public let ack: @MainActor @Sendable (_ momentId: UUID) async -> Void

    public init(
        openDiscovery: @escaping @MainActor @Sendable (UUID, UUID) async throws -> ExploreSnapshot,
        refresh: @escaping @MainActor @Sendable () async -> ExploreSnapshot?,
        ack: @escaping @MainActor @Sendable (UUID) async -> Void
    ) {
        self.openDiscovery = openDiscovery
        self.refresh = refresh
        self.ack = ack
    }
}

@MainActor
@Observable
public final class ExploreStore {
    public private(set) var phase: ExplorePhase = .idle
    public private(set) var snapshot: ExploreSnapshot?

    /// サーバーの返事がまだの、のぞく操作の client_id。発見の id ごとに 1 つ
    private var pendingClientIds: [UUID: UUID] = [:]
    /// もう見せた出来事。サーバーに届く前に、同じ出来事で開き直さない
    private var shownMomentIds: Set<UUID> = []
    /// 見せたことを今送っている出来事
    private var sendingAckIds: Set<UUID> = []

    private let actions: ExploreActions
    private let makeClientId: @Sendable () -> UUID

    public init(actions: ExploreActions, makeClientId: @escaping @Sendable () -> UUID = UUID.init) {
        self.actions = actions
        self.makeClientId = makeClientId
    }

    /// 洞くつか発見の画面を全画面で出しているか
    public var isPresented: Bool { phase != .idle }

    /// ホームに「のぞいてみる」を置くか
    public var canPeek: Bool { snapshot?.discovery.nextId != nil }

    /// 土台の状態が変わるたびに呼ぶ
    public func apply(_ new: ExploreSnapshot) {
        snapshot = new
        switch phase {
        case .idle:
            // 洞くつを自動で出すかどうかは、サーバーの出来事が決める（D-441）
            if let moment = new.discoveryMoments.first(where: { !shownMomentIds.contains($0.id) }), canPeek {
                shownMomentIds.insert(moment.id)
                showNext()
            }
        case .waiting:
            // 相手が先にのぞいた。演出は出さず、次の 1 つか、閉じた状態に直す
            showNext()
        case .opening, .retry, .revealed:
            // 送った操作の答えが出るまで、発見を見ている間は変えない
            break
        }
        sendAcks()
    }

    /// ホームの「のぞいてみる」
    public func enterCave() {
        guard phase == .idle else { return }
        showNext()
        sendAcks()
    }

    /// 洞くつの「のぞいてみる」
    public func peek() async {
        let id: UUID
        switch phase {
        case .waiting(let waiting): id = waiting
        case .retry(let retrying): id = retrying
        case .idle, .opening, .revealed: return
        }
        // 連打を防ぐため、判定してから opening にするまでに await を挟まない
        phase = .opening(id)
        let clientId = pendingClientIds[id] ?? makeClientId()
        pendingClientIds[id] = clientId
        do {
            let new = try await actions.openDiscovery(id, clientId)
            pendingClientIds[id] = nil
            apply(new)
            if let item = new.aquarium.item(id) {
                phase = .revealed(item)
            } else {
                showNext()
            }
        } catch ExploreOpenError.refused {
            pendingClientIds[id] = nil
            if let new = await actions.refresh() {
                apply(new)
            }
            phase = .idle
        } catch {
            phase = .retry(id)
        }
    }

    /// 洞くつの画面を閉じる・発見の「ホームへ」。送信中は閉じない
    public func close() {
        switch phase {
        case .waiting, .retry: phase = .idle
        case .revealed:
            showNext()
            sendAcks()
        case .idle, .opening: break
        }
    }

    /// 発見の「アクアリウムで見る」。列に次があっても、洞くつは出さずにアクアリウムへ行ける
    public func closeForAquarium() {
        guard case .revealed = phase else { return }
        phase = .idle
    }

    private func showNext() {
        phase = snapshot?.discovery.nextId.map(ExplorePhase.waiting) ?? .idle
        // 手で開いたときも、その発見の出来事は見せたことになる
        guard case .waiting(let shownId) = phase else { return }
        for moment in snapshot?.discoveryMoments ?? [] where moment.discoveryId == shownId {
            shownMomentIds.insert(moment.id)
        }
    }

    /// 見せた出来事がまだ残っていれば知らせる。届かなかったときは、次に状態が届いたときにもう一度知らせる
    private func sendAcks() {
        for moment in snapshot?.discoveryMoments ?? []
        where shownMomentIds.contains(moment.id) && sendingAckIds.insert(moment.id).inserted {
            Task {
                await actions.ack(moment.id)
                sendingAckIds.remove(moment.id)
            }
        }
    }
}
