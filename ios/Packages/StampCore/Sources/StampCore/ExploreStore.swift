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

/// 状態がどこから届いたか
public enum ExploreUpdateSource: Sendable, Equatable {
    /// この端末の報告の返事
    case report
    /// 読み込み・合図による取り直し・ほかの書き込みの返事
    case refresh
}

/// explore が土台（CoreStore・CoreGateway）に頼む 2 つの操作
public struct ExploreActions: Sendable {
    /// open_discovery を呼び、返った最新状態を土台に当ててから、その explore の部分を返す。
    /// 断られたら ExploreOpenError.refused、返事が無いときは ExploreOpenError.transport を投げる
    public let openDiscovery: @MainActor @Sendable (_ id: UUID, _ clientId: UUID) async throws -> ExploreSnapshot
    /// 最新状態を取り直す。取れなければ nil
    public let refresh: @MainActor @Sendable () async -> ExploreSnapshot?

    public init(
        openDiscovery: @escaping @MainActor @Sendable (UUID, UUID) async throws -> ExploreSnapshot,
        refresh: @escaping @MainActor @Sendable () async -> ExploreSnapshot?
    ) {
        self.openDiscovery = openDiscovery
        self.refresh = refresh
    }
}

@MainActor
@Observable
public final class ExploreStore {
    public private(set) var phase: ExplorePhase = .idle
    public private(set) var snapshot: ExploreSnapshot?

    /// サーバーの返事がまだの、のぞく操作の client_id。発見の id ごとに 1 つ
    private var pendingClientIds: [UUID: UUID] = [:]
    /// 洞くつの画面を出すかどうかを比べる、前の未開封の数
    private var knownWaitingCount: Int?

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
    public func apply(_ new: ExploreSnapshot, from source: ExploreUpdateSource = .refresh) {
        snapshot = new
        let count = new.discovery.waitingCount
        // 初めての状態では全画面を出さない。報告の返事でだけ、増えていたら出す
        let increased = source == .report && knownWaitingCount.map { count > $0 } == true
        // 取り直しで先に増えた分は、次の報告の返事で気づけるように、減ったときだけ当て直す
        if source == .report {
            knownWaitingCount = count
        } else {
            knownWaitingCount = min(knownWaitingCount ?? count, count)
        }
        switch phase {
        case .idle:
            if increased { showNext() }
        case .waiting:
            // 相手が先にのぞいた。演出は出さず、次の 1 つか、閉じた状態に直す
            showNext()
        case .opening, .retry, .revealed:
            // 送った操作の答えが出るまで、発見を見ている間は変えない
            break
        }
    }

    /// ホームの「のぞいてみる」
    public func enterCave() {
        guard phase == .idle else { return }
        showNext()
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
            if let item = new.aquarium.first(where: { $0.discoveryId == id }) {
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
        case .revealed: showNext()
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
    }
}
