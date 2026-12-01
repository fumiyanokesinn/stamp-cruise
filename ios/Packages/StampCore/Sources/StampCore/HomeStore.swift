import Foundation
import Observation

public enum HomePhase: Sendable, Equatable {
    case loading
    case loaded(HomeSnapshot)
    case empty(FamilyDay)
    case offline
}

public enum SlotState: Sendable, Equatable {
    case unstamped
    case sending
    case stamped
}

@MainActor
@Observable
public final class HomeStore {
    public private(set) var phase: HomePhase = .loading
    /// 最後に成功した load で得た家族の「今日」
    public private(set) var today: FamilyDay?
    /// 押印失敗の短い案内
    public private(set) var notice: String?

    private var stamped: Set<SlotKey> = []
    private var sending: Set<SlotKey> = []
    /// 通信に失敗した押印の client_id。同じ丸の次の tap で再送する
    private var pendingClientIds: [SlotKey: UUID] = [:]

    private let gateway: any HomeGateway
    private let makeClientId: @Sendable () -> UUID

    public init(gateway: some HomeGateway, makeClientId: @escaping @Sendable () -> UUID = UUID.init) {
        self.gateway = gateway
        self.makeClientId = makeClientId
    }

    public func slotState(_ key: SlotKey) -> SlotState {
        if stamped.contains(key) { return .stamped }
        return sending.contains(key) ? .sending : .unstamped
    }

    public func load() async {
        phase = .loading
        notice = nil
        do {
            let data = try await gateway.loadHome()
            let snapshot = HomeSnapshot.build(from: data)
            // 前の日の client_id を新しい日に送ると client_id_conflict になる
            if data.today != today {
                pendingClientIds = [:]
            }
            today = data.today
            stamped = Set(
                data.stamps
                    .filter { $0.date == data.today.isoDate }
                    .map { SlotKey(routineId: $0.routineId, memberId: $0.memberId) }
            )
            phase = snapshot.rows.isEmpty ? .empty(data.today) : .loaded(snapshot)
        } catch {
            phase = .offline
        }
    }

    public func tap(_ key: SlotKey) async {
        guard let date = today, slotState(key) == .unstamped else { return }
        // 連打を防ぐため、最初の await より前に sending にする
        sending.insert(key)
        defer { sending.remove(key) }
        notice = nil
        let clientId = pendingClientIds[key] ?? makeClientId()
        pendingClientIds[key] = clientId
        do {
            try await gateway.stamp(key, date: date, clientId: clientId)
            // 送信中に日付が変わったら、前の日の成功は今日の丸に付けない（読み直した状態のまま）
            if today == date {
                stamped.insert(key)
            }
            pendingClientIds[key] = nil
        } catch {
            // サーバーが応答して断ったときだけ client_id を捨てる。届いたか分からない失敗は同じ値で再送する
            if case HomeGatewayError.server = error {
                pendingClientIds[key] = nil
            }
            // 家族の日付が変わった（not_today）。読み直して新しい今日にする
            if case HomeGatewayError.server(code: "SC001") = error {
                await load()
            }
            // load が notice を消すので、読み直しの後に入れる
            notice = HomeText.offline
        }
    }
}
