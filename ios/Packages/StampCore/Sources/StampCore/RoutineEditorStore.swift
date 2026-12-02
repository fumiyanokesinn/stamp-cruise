import Foundation
import Observation

public enum RoutineEditorMode: Sendable, Equatable {
    case create
    case edit(UUID)
    /// 元の値を全部入れた新規作成。
    case duplicate
}

/// 案内の優先順は name → assignee → weekday → until。
public enum RoutineInputProblem: Sendable, Equatable {
    case nameRequired, assigneeRequired, weekdayRequired, invalidUntil
    /// 画面から作れない規則。案内の文言は無い。
    case invalidRule

    public var guidance: String? {
        switch self {
        case .nameRequired: RoutineText.nameRequired
        case .assigneeRequired: RoutineText.assigneeRequired
        case .weekdayRequired: RoutineText.weekdayRequired
        case .invalidUntil: RoutineText.invalidUntil
        case .invalidRule: nil
        }
    }
}

@MainActor
@Observable
public final class RoutineEditorStore {
    public static let nameLimit = 20

    public let mode: RoutineEditorMode
    public let members: [MemberRecord]
    public let today: FamilyDay
    public private(set) var icon: String
    public private(set) var name: String
    public private(set) var timeOfDay: String?
    public private(set) var rule: RoutineRule
    public private(set) var assigneeIds: [UUID]
    public private(set) var isSending = false
    public private(set) var notice: String?
    /// SC025 のとき true。呼び出し側は一覧を読み直す。
    public private(set) var shouldReloadList = false

    private let familyId: UUID
    private let gateway: any RoutineGateway
    private var pendingRequest: (values: RoutineValues, clientId: UUID)?

    /// edit・duplicate は source の値で始める。create は source を使わない。
    public init(gateway: any RoutineGateway, data: RoutineListData,
                mode: RoutineEditorMode = .create, source: RoutineItem? = nil) {
        self.gateway = gateway
        self.mode = mode
        self.familyId = data.familyId
        self.members = data.members.sorted {
            ($0.createdAt, $0.id.uuidString.lowercased()) < ($1.createdAt, $1.id.uuidString.lowercased())
        }
        self.today = data.today
        if mode != .create, let source {
            icon = source.icon
            name = String(source.title.prefix(Self.nameLimit))
            timeOfDay = source.timeOfDay
            rule = source.rule
            assigneeIds = source.assigneeIds
        } else {
            icon = RoutineIconCatalog.defaultIcon.name
            name = ""
            timeOfDay = nil
            rule = RoutineRule(freq: .daily, startDate: data.today)
            assigneeIds = [data.ownMemberId]
        }
    }

    // MARK: 入力

    public var startDate: FamilyDay { rule.startDate }

    public func setIcon(_ name: String) { icon = name }

    /// 20 文字までにする。
    public func setName(_ text: String) { name = String(text.prefix(Self.nameLimit)) }

    /// nil か "HH:MM"。分は 5 分刻みに切り下げる。形が違う値は無視する。
    public func setTimeOfDay(_ value: String?) {
        guard let value else { timeOfDay = nil; return }
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.map(\.count) == [2, 2],
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute) else { return }
        timeOfDay = String(format: "%02d:%02d", hour, minute / 5 * 5)
    }

    /// 規則の startDate だけを変える。日の項目は変えない（D-147）。
    public func setStartDate(_ day: FamilyDay) { rule.startDate = day }

    public func toggleAssignee(_ id: UUID) {
        var selected = Set(assigneeIds)
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
        assigneeIds = members.map(\.id).filter(selected.contains)
    }

    // MARK: 繰り返し

    public var presets: [RoutinePreset] { RoutineRepeat.presets(start: rule.startDate) }
    public var selectedPreset: RoutinePreset? { RoutineRepeat.matchingPreset(rule) }
    public var customDraft: RoutineCustomDraft { RoutineCustomDraft(rule: rule) }
    /// 繰り返しの欄の文。
    public var summary: String { RoutineRepeat.summary(rule) }

    public func selectPreset(_ preset: RoutinePreset) {
        var next = preset.rule
        next.startDate = rule.startDate
        rule = next
    }

    public func applyCustom(_ draft: RoutineCustomDraft) {
        rule = draft.rule(start: rule.startDate)
    }

    // MARK: 次の予定

    public var nextDays: [FamilyDay] {
        guard rule.validate() == nil else { return [] }
        return RoutineSchedule.nextDays(rule, today: today)
    }

    public var nextDaysText: String {
        let days = nextDays
        return days.isEmpty ? RoutineText.noNextDays : days.map(\.shortHeading).joined(separator: "・")
    }

    // MARK: 案内

    public var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var problem: RoutineInputProblem? {
        if !(1...Self.nameLimit).contains(trimmedName.count) { return .nameRequired }
        if assigneeIds.isEmpty { return .assigneeRequired }
        switch rule.validate() {
        case nil: return nil
        case .weekdays: return .weekdayRequired
        case .until: return .invalidUntil
        default: return .invalidRule
        }
    }

    public var guidance: String? { problem?.guidance }
    public var canSave: Bool { problem == nil && !isSending }

    // MARK: 送る

    public var values: RoutineValues {
        RoutineValues(title: trimmedName, icon: icon, rule: rule, timeOfDay: timeOfDay, assigneeIds: assigneeIds)
    }

    /// 連打では 1 回だけ送る。成功で保存した RoutineItem を返す。失敗では入力を残す。
    public func save() async -> RoutineItem? {
        guard canSave else { return nil }
        isSending = true
        defer { isSending = false }
        notice = nil
        shouldReloadList = false
        let values = values
        do {
            let item: RoutineItem
            switch mode {
            case .edit(let id):
                item = try await gateway.update(id: id, values: values)
            case .create, .duplicate:
                // 届かなかった再送で入力が同じなら同じ client_id、入力を変えたら新しい値。
                let clientId = pendingRequest.flatMap { $0.values == values ? $0.clientId : nil } ?? UUID()
                pendingRequest = (values, clientId)
                item = try await gateway.create(familyId: familyId, values: values, clientId: clientId)
                pendingRequest = nil
            }
            return item
        } catch HomeGatewayError.server(code: "SC024") {
            notice = RoutineText.routineLimit
        } catch HomeGatewayError.server(code: "SC025") {
            notice = RoutineText.alreadyDeleted
            shouldReloadList = true
        } catch {
            notice = HomeText.offline
        }
        return nil
    }

    /// edit のときだけ。連打では 1 回だけ送る。成功で true。失敗では入力を残す。
    public func archive() async -> Bool {
        guard case .edit(let id) = mode, !isSending else { return false }
        isSending = true
        defer { isSending = false }
        notice = nil
        shouldReloadList = false
        do {
            try await gateway.archive(id: id)
            return true
        } catch {
            notice = HomeText.offline
            return false
        }
    }
}
