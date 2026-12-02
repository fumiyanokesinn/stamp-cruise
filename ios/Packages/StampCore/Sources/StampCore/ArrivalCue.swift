import Foundation
import Observation

/// 到着の画面について、端末に覚える印
public enum ArrivalMark: Sendable, Equatable {
    /// まだ 1 回も状態を読んでいない
    case none
    /// 向かっている状態を見た
    case seenTraveling
    /// その航行の到着の画面を見せた
    case shown(UUID)
}

public protocol ArrivalMarkStore: Sendable {
    func load() -> ArrivalMark
    func save(_ mark: ArrivalMark)
}

/// 到着の画面を 1 回だけ出す判定（voyage.md 7.3）
@MainActor
@Observable
public final class ArrivalCue {
    /// 到着の画面を出す航行。出さないときは nil
    public private(set) var arrival: VoyageState?

    private let store: any ArrivalMarkStore

    public init(store: some ArrivalMarkStore) {
        self.store = store
    }

    /// サーバーから届いた状態で呼ぶ（端末に置いた前の状態では呼ばない）
    public func update(_ voyage: VoyageState) {
        let mark = store.load()
        switch (voyage.status, mark) {
        case (.traveling, .none):
            store.save(.seenTraveling)
        case (.traveling, _):
            break
        case (.arrived, .none):
            // 入れ直しのたびに、昔の到着を祝わない
            store.save(.shown(voyage.id))
        case (.arrived, .shown(let id)) where id == voyage.id:
            break
        case (.arrived, _):
            arrival = voyage
        }
    }

    /// 「探検を始める」を押した
    public func dismiss() {
        guard let arrival else { return }
        store.save(.shown(arrival.id))
        self.arrival = nil
    }

    /// 持ち主を選び直したとき
    public func reset() {
        store.save(.none)
        arrival = nil
    }
}

public protocol AllReportedMarkStore: Sendable {
    /// 最後に「全部報告」を見せた日と人
    func load() -> String?
    func save(_ mark: String?)
}

/// 「今日のぶんを全部報告」を、1 人 1 日 1 回だけ見せる判定（D-438・D-542）
@MainActor
public final class AllReportedCue {
    private let store: any AllReportedMarkStore

    public init(store: some AllReportedMarkStore) {
        self.store = store
    }

    /// 自分の報告が確定したときに呼ぶ。この報告で全部そろい、今日まだ見せていなければ true（見せた印を付ける）
    public func take(
        report: PendingReport, previous: ReportOutcome, snapshot: VoyageSnapshot,
        memberId: UUID, routineIds: [UUID]
    ) -> Bool {
        guard previous == .pending, report.outcome != .pending, report.date == snapshot.today,
              routineIds.contains(report.routineId),
              routineIds.allSatisfy({ snapshot.outcome(routineId: $0) != .pending })
        else { return false }
        let mark = "\(memberId.uuidString) \(snapshot.today.isoDate)"
        guard store.load() != mark else { return false }
        store.save(mark)
        return true
    }

    /// 持ち主を選び直したとき
    public func reset() {
        store.save(nil)
    }
}
