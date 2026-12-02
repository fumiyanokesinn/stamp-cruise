import Foundation

/// 報告の 3 つの選択
public enum ReportOutcome: String, Codable, Sendable, CaseIterable {
    case done
    case notDone = "not_done"
    case pending
}

/// get_core_state の reports の 1 つ。「まだ」のやることは入らない
public struct ReportItem: Codable, Sendable, Equatable {
    public let routineId: UUID
    public let memberId: UUID
    public let outcome: ReportOutcome

    public init(routineId: UUID, memberId: UUID, outcome: ReportOutcome) {
        self.routineId = routineId
        self.memberId = memberId
        self.outcome = outcome
    }

    private enum CodingKeys: String, CodingKey {
        case routineId = "routine_id"
        case memberId = "member_id"
        case outcome
    }
}

/// get_core_state の voyage。航行が無い家族では無い。
/// arrived_at は画面で使わないので読まない（到着したかどうかは status で決まる）
public struct VoyageState: Codable, Sendable, Equatable, Identifiable {
    public enum Status: String, Codable, Sendable {
        case traveling, arrived
    }

    public let id: UUID
    public let planetId: String
    public let planetName: String
    public let status: Status
    public let progress: Int
    public let required: Int
    public let remaining: Int

    public init(
        id: UUID, planetId: String, planetName: String, status: Status,
        progress: Int, required: Int, remaining: Int
    ) {
        self.id = id
        self.planetId = planetId
        self.planetName = planetName
        self.status = status
        self.progress = progress
        self.required = required
        self.remaining = remaining
    }

    private enum CodingKeys: String, CodingKey {
        case id, status, progress, required, remaining
        case planetId = "planet_id"
        case planetName = "planet_name"
    }

    /// 惑星への近さ。0〜1
    public var nearness: Double { Self.nearness(progress: progress, required: required) }

    public static func nearness(progress: Int, required: Int) -> Double {
        guard required > 0 else { return 0 }
        return min(1, max(0, Double(progress) / Double(required)))
    }
}

/// サーバーが「見せる」と決めた出来事のうち、報告と航行が演出するもの。
/// moments の読み取りは E-064-ios。出すかどうか・見せたかどうかは、サーバーが決める（D-441）
public struct VoyageMoment: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case arrived, allReported
    }

    public let id: UUID
    public let kind: Kind

    public init(id: UUID, kind: Kind) {
        self.id = id
        self.kind = kind
    }
}

/// 最新の状態のうち、報告と航行が使う部分
public struct VoyageSnapshot: Sendable, Equatable {
    public let today: FamilyDay
    public let reports: [ReportItem]
    public let voyage: VoyageState?
    /// 古い順
    public let moments: [VoyageMoment]

    public init(
        today: FamilyDay, reports: [ReportItem], voyage: VoyageState?, moments: [VoyageMoment]
    ) {
        self.today = today
        self.reports = reports
        self.voyage = voyage
        self.moments = moments
    }

    /// 無いものは「まだ」
    public func outcome(routineId: UUID) -> ReportOutcome {
        reports.first { $0.routineId == routineId }?.outcome ?? .pending
    }
}

extension CoreState {
    /// 報告と航行の部分。まだサーバーに無い部分は「報告なし」「航行なし」にする
    public func voyageSnapshot(moments: [VoyageMoment]) throws -> VoyageSnapshot {
        VoyageSnapshot(
            today: today,
            reports: try decode(.reports, as: [ReportItem].self) ?? [],
            voyage: try decode(.voyage, as: VoyageState.self),
            moments: moments
        )
    }
}

public enum VoyageText {
    public static let arrivedLabel = "到着！"
    public static let thanks = "教えてくれて、ありがとう"
    public static let constellation = "今日の星座が\nできました"
    public static let arrivalMessage = "報告するたびに、奥へ進みます。"
    public static let startExploring = "探検を始める"
    public static let notDelivered = "まだ届いていません。つながったら、もう一度送ります"
    public static let sending = "送っています"

    public static func outcome(_ outcome: ReportOutcome) -> String {
        switch outcome {
        case .done: "できた"
        case .notDone: "できなかった"
        case .pending: "まだ"
        }
    }

    public static func heading(_ planetName: String) -> String { "\(planetName)へ" }
    public static func remaining(_ count: Int) -> String { "あと \(count)" }
    public static func barLabel(_ planetName: String) -> String { "\(planetName)まで" }
    public static func barValue(remaining: Int, required: Int, progress: Int) -> String {
        "あと \(remaining)。\(required) のうち \(progress)"
    }
    public static func progressSpoken(_ planetName: String, remaining: Int) -> String {
        "\(planetName)まで、あと \(remaining)"
    }
    public static func arrivalTitle(_ planetName: String) -> String { "\(planetName)に着いた！" }
    public static func reportLabel(_ routineTitle: String) -> String { "\(routineTitle)を報告" }
    public static func reportValue(_ outcome: ReportOutcome, isSending: Bool) -> String {
        isSending ? "\(Self.outcome(outcome))、\(sending)" : Self.outcome(outcome)
    }
    public static func partnerSpoken(_ routineTitle: String, _ outcome: ReportOutcome) -> String {
        "\(routineTitle)、\(Self.outcome(outcome))"
    }
}
