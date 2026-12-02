import Foundation
import Observation

public enum CorePhase: Sendable, Equatable {
    case loading
    case loaded
    case failed
}

/// だれの今日を見ているか
public enum CoreViewing: Sendable, Equatable {
    case mine
    case partner
}

/// 2 人の状態の置き場。状態を入れ替えるのは apply だけ
@MainActor
@Observable
public final class CoreStore {
    public private(set) var phase: CorePhase = .loading
    public private(set) var state: CoreState?
    /// 端末に置いた前の状態を出している間 true。この間は書き込めない
    public private(set) var isStale = false
    public var viewing: CoreViewing = .mine
    /// 短い案内の文
    public var notice: String?
    /// phase が failed のときの文
    public private(set) var failureMessage: String?
    /// 状態が入れ替わるたびに呼ばれる（端末に置いた前の状態を出したときも）
    @ObservationIgnored public var onChange: (@MainActor () -> Void)?

    private let gateway: any CoreGateway
    private let cache: any CoreCache
    let makeId: @Sendable () -> UUID
    private let now: @Sendable () -> Date
    @ObservationIgnored private var fetchTask: Task<Void, Never>?
    @ObservationIgnored private var fetchAgain = false

    public init(
        gateway: some CoreGateway,
        cache: some CoreCache,
        makeId: @escaping @Sendable () -> UUID = { UUID() },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.gateway = gateway
        self.cache = cache
        self.makeId = makeId
        self.now = now
    }

    public var canWrite: Bool { state != nil && !isStale }

    /// 見ている人のメンバー
    public var viewedMember: Member? {
        switch viewing {
        case .mine: state?.mine
        case .partner: state?.partner
        }
    }

    /// 見ている人のホームの並び
    public var sections: [CueSection] {
        guard let state, let member = viewedMember else { return [] }
        return state.sections(for: member.id)
    }

    // MARK: 読む

    /// 端末に前の状態があれば、サーバーにつながる前に出す
    public func showCached() {
        guard state == nil, let cached = cache.load() else { return }
        state = cached
        isStale = true
        phase = .loaded
        onChange?()
    }

    /// 起動と「もう一度」
    public func load() async {
        showCached()
        if state == nil || phase == .failed { phase = .loading }
        await refresh()
    }

    /// 画面を変えずに取り直す。走っている間に呼ばれたら、終わった後にもう 1 回だけ取り直す
    public func refresh() async {
        if let fetchTask {
            fetchAgain = true
            await fetchTask.value
            return
        }
        let task = Task {
            repeat {
                fetchAgain = false
                await fetch()
            } while fetchAgain
            fetchTask = nil
        }
        fetchTask = task
        await task.value
    }

    private func fetch() async {
        do {
            apply(try await gateway.getCoreState())
        } catch {
            // 日付の変わり目を過ぎたら、古い「今日の報告」を見せ続けない
            if state == nil || isPastDayStart {
                failureMessage = Self.gatewayError(error).message ?? HomeText.offline
                phase = .failed
            }
        }
    }

    private var isPastDayStart: Bool {
        guard let state else { return false }
        return now() >= state.nextDayStart
    }

    /// 古い返事は捨てる。端末の前の状態とは番号を比べない（サーバーが作り直されると番号が戻るため）
    public func apply(_ new: CoreState) {
        if let state, !isStale, new.version < state.version { return }
        state = new
        isStale = false
        failureMessage = nil
        phase = .loaded
        cache.save(new)
        onChange?()
    }

    // MARK: 書く

    /// 書き込みの入口。返ってきた状態を apply する。
    /// 返事が無かったときは番号を ticket に残し、同じ request のやり直しで使う。
    /// 返すのは、この書き込みの返事そのもの
    @discardableResult
    public func write<Request: Equatable & Sendable>(
        _ request: Request,
        ticket: WriteTicket<Request>,
        send: (any CoreGateway, UUID) async throws -> CoreState
    ) async throws(CoreGatewayError) -> CoreState {
        guard canWrite else { throw .transport }
        let clientId = ticket.clientId(for: request, make: makeId)
        do {
            let new = try await send(gateway, clientId)
            ticket.settle(clientId)
            apply(new)
            return new
        } catch {
            let failure = Self.gatewayError(error)
            if failure != .transport { ticket.settle(clientId) }
            throw failure
        }
    }

    /// client_id と送り直しを呼ぶ側が持つ書き込み。返ってきた状態を apply する
    public func send(_ request: () async throws -> CoreState) async throws(CoreGatewayError) {
        guard canWrite else { throw .transport }
        do {
            apply(try await request())
        } catch {
            throw Self.gatewayError(error)
        }
    }

    private static func gatewayError(_ error: any Error) -> CoreGatewayError {
        (error as? CoreGatewayError) ?? .transport
    }
}
