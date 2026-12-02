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
    /// 家族の次の日付の変わり目（load・refresh の成功で更新）
    public private(set) var nextDayStart: Date?

    private var stamped: Set<SlotKey> = []
    private var sending: Set<SlotKey> = []
    /// 通信に失敗した押印の client_id。同じ丸の次の tap で再送する
    private var pendingClientIds: [SlotKey: UUID] = [:]
    /// 押印が成功した順の番号と、成功した押印の記録。読み直しの応答が押印のコミット前の状態でも、
    /// 読み直しを始めた後に成功した押印を消さないために使う
    private var stampEpoch = 0
    /// notice を出した回数。読み直しを始めた後に出た notice を、その読み直しの成功で消さないために使う
    private var noticeSerial = 0
    private var stampLog: [SucceededStamp] = []

    private struct SucceededStamp {
        let epoch: Int
        let key: SlotKey
        let date: FamilyDay
    }

    private let gateway: any HomeGateway
    private let makeClientId: @Sendable () -> UUID
    private let now: @Sendable () -> Date

    public init(
        gateway: some HomeGateway,
        makeClientId: @escaping @Sendable () -> UUID = UUID.init,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.gateway = gateway
        self.makeClientId = makeClientId
        self.now = now
    }

    public func slotState(_ key: SlotKey) -> SlotState {
        if stamped.contains(key) { return .stamped }
        return sending.contains(key) ? .sending : .unstamped
    }

    public func load() async {
        phase = .loading
        let epoch = stampEpoch
        let noticeMark = noticeSerial
        do {
            apply(try await gateway.loadHome(), requestedAt: epoch)
            clearNotice(ifNoNewerThan: noticeMark)
        } catch {
            phase = .offline
        }
    }

    /// 表示を変えずに今日の一覧を読み直す（.loading を挟まない）。
    /// 失敗しても表示はそのまま。ただし日付の変わり目を過ぎていたら、古い一覧を見せ続けないよう .offline にする
    public func refresh() async {
        let epoch = stampEpoch
        let noticeMark = noticeSerial
        do {
            apply(try await gateway.loadHome(), requestedAt: epoch)
            clearNotice(ifNoNewerThan: noticeMark)
        } catch {
            if isPastDayStart {
                phase = .offline
            }
        }
    }

    private func clearNotice(ifNoNewerThan mark: Int) {
        if noticeSerial == mark {
            notice = nil
        }
    }

    private var isPastDayStart: Bool {
        guard let nextDayStart else { return false }
        return now() >= nextDayStart
    }

    private func apply(_ data: HomeData, requestedAt epoch: Int) {
        let snapshot = HomeSnapshot.build(from: data)
        // 前の日の client_id を新しい日に送ると client_id_conflict になる
        if data.today != today {
            pendingClientIds = [:]
        }
        today = data.today
        nextDayStart = data.today.nextStart(
            timeZoneIdentifier: data.timeZoneIdentifier, dayStartHour: data.dayStartHour
        )
        if let todayRows = data.todayRows {
            stamped = Set(todayRows.flatMap { row in
                row.assignees.filter { $0.stampId != nil }.map {
                    SlotKey(routineId: row.routineId, memberId: $0.memberId)
                }
            })
        } else {
            stamped = Set(
                data.stamps
                    .filter { $0.date == data.today.isoDate }
                    .map { SlotKey(routineId: $0.routineId, memberId: $0.memberId) }
            )
        }
        // 読み直しを始めた後に成功した押印は、応答の今日が同じなら消さない（日付が変わっていれば前日の分は残さない）
        stampLog.removeAll { $0.date != data.today }
        for entry in stampLog where entry.epoch > epoch {
            stamped.insert(entry.key)
        }
        phase = snapshot.rows.isEmpty ? .empty(data.today) : .loaded(snapshot)
    }

    public func tap(_ key: SlotKey) async {
        // 家族の日付が変わっているかもしれない間は、前の日の「押印済み」を信じず、送る前に読み直して判定し直す
        if isPastDayStart {
            await refresh()
        }
        guard let date = today, slotState(key) == .unstamped else { return }
        // 連打を防ぐため、判定してから sending にするまでに await を挟まない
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
                stampEpoch += 1
                stampLog.append(SucceededStamp(epoch: stampEpoch, key: key, date: date))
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
            noticeSerial += 1
            notice = HomeText.offline
        }
    }
}
