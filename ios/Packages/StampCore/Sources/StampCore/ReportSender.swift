import Foundation
import Observation

/// 届いたか分からない間、覚えておく報告
public struct PendingReport: Sendable, Equatable {
    public let routineId: UUID
    public let date: FamilyDay
    public let outcome: ReportOutcome
    public let clientId: UUID

    public init(routineId: UUID, date: FamilyDay, outcome: ReportOutcome, clientId: UUID) {
        self.routineId = routineId
        self.date = date
        self.outcome = outcome
        self.clientId = clientId
    }
}

public enum ReportSendError: Error, Sendable, Equatable {
    /// 返事が無い。届いたかどうか分からない
    case transport
    /// 返事があって断られた
    case refused
}

/// 報告が土台（CoreStore・CoreGateway）に頼む 2 つの操作
public struct ReportActions: Sendable {
    /// report を呼び、返った状態を土台に当ててから、土台の今の状態を返す。
    /// 断られたら ReportSendError.refused、返事が無いときは ReportSendError.transport を投げる
    public let send: @MainActor @Sendable (PendingReport) async throws -> VoyageSnapshot
    /// 最新状態を取り直す。取れなければ nil
    public let refresh: @MainActor @Sendable () async -> VoyageSnapshot?

    public init(
        send: @escaping @MainActor @Sendable (PendingReport) async throws -> VoyageSnapshot,
        refresh: @escaping @MainActor @Sendable () async -> VoyageSnapshot?
    ) {
        self.send = send
        self.refresh = refresh
    }
}

/// 送った報告に起きた事。演出が使う
public enum ReportEvent: Sendable, Equatable {
    /// 送り始めた（送り直しを含む）
    case started(PendingReport)
    /// サーバーが確定した。previous は、送る前のサーバーの値
    case confirmed(PendingReport, previous: ReportOutcome, snapshot: VoyageSnapshot)
    /// 届いたか分からない、断られた、または日付が変わって捨てた
    case ended(PendingReport)
}

/// 丸の値と、報告を送る順番（voyage.md 7.2）
@MainActor
@Observable
public final class ReportSender {
    private struct Slot {
        var report: PendingReport
        /// 送る前のサーバーの値
        var previous: ReportOutcome
        var isInFlight = false
        /// 次に送りたい値。最後に選んだ 1 つだけ
        var next: ReportOutcome?
    }

    private var slots: [UUID: Slot] = [:]
    private var snapshot: VoyageSnapshot?

    private let actions: ReportActions
    private let makeClientId: @Sendable () -> UUID
    private let onEvent: @MainActor (ReportEvent) -> Void

    public init(
        actions: ReportActions,
        makeClientId: @escaping @Sendable () -> UUID = { UUID() },
        onEvent: @escaping @MainActor (ReportEvent) -> Void = { _ in }
    ) {
        self.actions = actions
        self.makeClientId = makeClientId
        self.onEvent = onEvent
    }

    // MARK: 画面に出す値

    /// 次に送りたい値 → 送っている報告 → サーバーの値 の順で、最初にあるもの
    public func outcome(routineId: UUID) -> ReportOutcome {
        if let slot = slots[routineId] { return slot.next ?? slot.report.outcome }
        return serverOutcome(routineId)
    }

    /// 返事を待っている、または届いたか分からない（丸をうすくする）
    public func isUnsettled(routineId: UUID) -> Bool { slots[routineId] != nil }

    public func isInFlight(routineId: UUID) -> Bool { slots[routineId]?.isInFlight == true }

    /// 届いたか分からない報告があるときの案内
    public var notice: String? {
        slots.values.contains { !$0.isInFlight } ? VoyageText.notDelivered : nil
    }

    // MARK: 操作

    /// メニューで選んだ。届いたか分からない報告が残っていれば、先にそれを同じ client_id で送り直す
    public func choose(_ outcome: ReportOutcome, routineId: UUID) async {
        guard let today = snapshot?.today else { return }
        if slots[routineId] != nil {
            slots[routineId]?.next = outcome
        } else {
            guard outcome != serverOutcome(routineId) else { return }
            slots[routineId] = makeSlot(routineId, outcome, today)
        }
        await drain(routineId)
    }

    /// 土台の状態が変わるたびに呼ぶ。送っている報告と次に送りたい値は消さない。日付が変わったときだけ捨てる
    public func sync(_ new: VoyageSnapshot) {
        let dayChanged = snapshot.map { $0.today != new.today } ?? false
        snapshot = new
        guard dayChanged else { return }
        let dropped = slots.values.map(\.report)
        slots = [:]
        dropped.forEach { onEvent(.ended($0)) }
    }

    /// 取り直しのきっかけ（合図・前面に戻った）で呼ぶ。届いたか分からない報告を送り直す
    public func resend() async {
        for routineId in slots.keys {
            await drain(routineId)
        }
    }

    /// 持ち主を選び直したとき
    public func reset() {
        let dropped = slots.values.map(\.report)
        slots = [:]
        snapshot = nil
        dropped.forEach { onEvent(.ended($0)) }
    }

    // MARK: 送る

    private func serverOutcome(_ routineId: UUID) -> ReportOutcome {
        snapshot?.outcome(routineId: routineId) ?? .pending
    }

    private func makeSlot(_ routineId: UUID, _ outcome: ReportOutcome, _ today: FamilyDay) -> Slot {
        Slot(
            report: PendingReport(
                routineId: routineId, date: today, outcome: outcome, clientId: makeClientId()
            ),
            previous: serverOutcome(routineId)
        )
    }

    /// 丸 1 つにつき、1 つずつ順番に送る。判定から送り始めの印までに await を挟まない
    private func drain(_ routineId: UUID) async {
        while let slot = slots[routineId], !slot.isInFlight {
            slots[routineId]?.isInFlight = true
            let report = slot.report
            onEvent(.started(report))
            do {
                let new = try await actions.send(report)
                let isCurrent = slots[routineId]?.report == report
                sync(new)
                // 待っている間か、この返事で日付が変わった。sync が ended を知らせている
                guard isCurrent, let current = slots[routineId], current.report == report else { return }
                let next = current.next
                slots[routineId] = nil
                onEvent(.confirmed(report, previous: slot.previous, snapshot: new))
                if let next, next != serverOutcome(routineId) {
                    slots[routineId] = makeSlot(routineId, next, new.today)
                }
            } catch {
                guard slots[routineId]?.report == report else { return }
                guard (error as? ReportSendError) == .refused else {
                    slots[routineId]?.isInFlight = false
                    onEvent(.ended(report))
                    return
                }
                slots[routineId] = nil
                onEvent(.ended(report))
                if let new = await actions.refresh() { sync(new) }
                return
            }
        }
    }
}
