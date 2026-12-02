import Foundation

public enum Rarity: String, Codable, Sendable, CaseIterable {
    case common
    case rare
    case superRare = "super_rare"

    public var label: String {
        switch self {
        case .common: "ふつう"
        case .rare: "レア"
        case .superRare: "超レア"
        }
    }

    public var stars: Int {
        switch self {
        case .common: 1
        case .rare: 2
        case .superRare: 3
        }
    }
}

/// get_core_state の exploration。到着前は無い
public struct ExplorationState: Codable, Sendable, Equatable {
    public let planetId: String
    public let progress: Int
    public let required: Int
    public let speciesTotal: Int
    public let speciesFound: Int

    public init(planetId: String, progress: Int, required: Int, speciesTotal: Int, speciesFound: Int) {
        self.planetId = planetId
        self.progress = progress
        self.required = required
        self.speciesTotal = speciesTotal
        self.speciesFound = speciesFound
    }

    public var remaining: Int { max(0, required - progress) }

    /// バーの長さ。0〜1
    public var fraction: Double {
        guard required > 0 else { return 0 }
        return min(1, max(0, Double(progress) / Double(required)))
    }

    private enum CodingKeys: String, CodingKey {
        case planetId = "planet_id"
        case progress, required
        case speciesTotal = "species_total"
        case speciesFound = "species_found"
    }
}

/// get_core_state の discovery。のぞく前の発見は、id と数だけが届く
public struct DiscoveryQueue: Codable, Sendable, Equatable {
    public let nextId: UUID?
    public let waitingCount: Int

    public init(nextId: UUID?, waitingCount: Int) {
        self.nextId = nextId
        self.waitingCount = waitingCount
    }

    private enum CodingKeys: String, CodingKey {
        case nextId = "next_id"
        case waitingCount = "waiting_count"
    }
}

/// get_core_state の aquarium.items の 1 つ
public struct AquariumItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID { discoveryId }
    public let discoveryId: UUID
    public let speciesId: String
    public let displayName: String
    public let description: String
    public let rarity: Rarity
    public let asset: String
    /// 同じ種類の中で何匹目か
    public let nth: Int
    public let foundBy: UUID
    public let openedBy: UUID
    public let openedAt: Date

    public init(
        discoveryId: UUID, speciesId: String, displayName: String, description: String,
        rarity: Rarity, asset: String, nth: Int, foundBy: UUID, openedBy: UUID, openedAt: Date
    ) {
        self.discoveryId = discoveryId
        self.speciesId = speciesId
        self.displayName = displayName
        self.description = description
        self.rarity = rarity
        self.asset = asset
        self.nth = nth
        self.foundBy = foundBy
        self.openedBy = openedBy
        self.openedAt = openedAt
    }

    private enum CodingKeys: String, CodingKey {
        case discoveryId = "discovery_id"
        case speciesId = "species_id"
        case displayName = "display_name"
        case description, rarity, asset, nth
        case foundBy = "found_by"
        case openedBy = "opened_by"
        case openedAt = "opened_at"
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        discoveryId = try values.decode(UUID.self, forKey: .discoveryId)
        speciesId = try values.decode(String.self, forKey: .speciesId)
        displayName = try values.decode(String.self, forKey: .displayName)
        description = try values.decode(String.self, forKey: .description)
        rarity = try values.decode(Rarity.self, forKey: .rarity)
        asset = try values.decode(String.self, forKey: .asset)
        nth = try values.decode(Int.self, forKey: .nth)
        foundBy = try values.decode(UUID.self, forKey: .foundBy)
        openedBy = try values.decode(UUID.self, forKey: .openedBy)
        // 読み取り役（JSONDecoder）の日付の設定に左右されないよう、文字から自分で読む
        let text = try values.decode(String.self, forKey: .openedAt)
        guard let date = try? Date(text, strategy: Self.timestamp) else {
            throw DecodingError.dataCorruptedError(
                forKey: .openedAt, in: values, debugDescription: "opened_at が日時ではない"
            )
        }
        openedAt = date
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(discoveryId, forKey: .discoveryId)
        try values.encode(speciesId, forKey: .speciesId)
        try values.encode(displayName, forKey: .displayName)
        try values.encode(description, forKey: .description)
        try values.encode(rarity, forKey: .rarity)
        try values.encode(asset, forKey: .asset)
        try values.encode(nth, forKey: .nth)
        try values.encode(foundBy, forKey: .foundBy)
        try values.encode(openedBy, forKey: .openedBy)
        try values.encode(openedAt.formatted(Self.timestamp), forKey: .openedAt)
    }

    /// 秒の小数は、あっても無くても読める
    private static let timestamp = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
}

/// get_core_state のうち explore の 3 つのキー。CoreState と同じ JSON からそのまま読める
public struct ExploreSnapshot: Codable, Sendable, Equatable {
    public let exploration: ExplorationState?
    public let discovery: DiscoveryQueue
    /// のぞいた順
    public let aquarium: [AquariumItem]

    public init(exploration: ExplorationState?, discovery: DiscoveryQueue, aquarium: [AquariumItem]) {
        self.exploration = exploration
        self.discovery = discovery
        self.aquarium = aquarium
    }

    private enum CodingKeys: String, CodingKey {
        case exploration, discovery, aquarium
    }

    private struct Aquarium: Codable {
        let items: [AquariumItem]
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        exploration = try values.decodeIfPresent(ExplorationState.self, forKey: .exploration)
        discovery = try values.decode(DiscoveryQueue.self, forKey: .discovery)
        aquarium = try values.decode(Aquarium.self, forKey: .aquarium).items
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(exploration, forKey: .exploration)
        try values.encode(discovery, forKey: .discovery)
        try values.encode(Aquarium(items: aquarium), forKey: .aquarium)
    }
}

/// アクアリウムの 1 種類ぶん（D-539 の U-3: 種類ごとに 3 匹まで泳がせ、残りは数）
public struct AquariumGroup: Sendable, Equatable, Identifiable {
    public static let swimmingLimit = 3

    public var id: String { speciesId }
    public let speciesId: String
    public let displayName: String
    public let rarity: Rarity
    public let count: Int
    /// 泳がせる生き物。新しい 3 匹（今のぞいた 1 匹が必ず見える）
    public let swimming: [AquariumItem]

    public var hiddenCount: Int { count - swimming.count }

    /// いつも同じ並び: ふつう・レア・超レアの順、その中は種類の id の順
    public static func groups(from items: [AquariumItem]) -> [AquariumGroup] {
        Dictionary(grouping: items, by: \.speciesId)
            .compactMap { speciesId, members in
                guard let first = members.first else { return nil }
                return AquariumGroup(
                    speciesId: speciesId,
                    displayName: first.displayName,
                    rarity: first.rarity,
                    count: members.count,
                    swimming: Array(members.sorted { $0.nth < $1.nth }.suffix(swimmingLimit))
                )
            }
            .sorted { ($0.rarity.stars, $0.speciesId) < ($1.rarity.stars, $1.speciesId) }
    }
}

public enum ExploreText {
    public static let caveTitle = "何かいる…"
    public static let caveTitleSpoken = "何かいる"
    public static let caveMessage = "洞くつの奥が、光っています。"
    public static let peek = "のぞいてみる"
    public static let opening = "のぞいています"
    public static let skip = "演出を飛ばす"
    public static let retry = "つながりませんでした。もう一度、のぞいてみてください。"
    public static let seeAquarium = "アクアリウムで見る"
    public static let goHome = "ホームへ"
    public static let aquariumTitle = "ふたりのアクアリウム"
    public static let emptyTitle = "まだ、だれもいません"
    public static let emptyMessage = "惑星で見つけた生き物が、ここで泳ぎます。"

    public static func exploring(_ planetName: String) -> String { "\(planetName)を探検中" }
    public static func remaining(_ count: Int) -> String { "あと \(count)" }
    public static func remainingSpoken(_ count: Int) -> String { "次の生き物まで、あと \(count)" }
    public static func species(found: Int, total: Int) -> String { "出会った種類 \(found) / \(total)" }

    public static func meeting(nth: Int) -> String {
        nth <= 1 ? "はじめて出会った！" : "また会えた！ \(nth) 匹目"
    }

    public static func foundSpoken(_ item: AquariumItem) -> String {
        let meeting = item.nth <= 1 ? "はじめて出会った" : "また会えた。\(item.nth) 匹目"
        return "\(item.rarity.label)。\(item.displayName)。\(meeting)"
    }

    public static func arrival(rarity: Rarity, finder: String?) -> String {
        guard let finder else { return rarity.label }
        return "\(rarity.label)・\(finder)の報告で届いた"
    }

    public static func hidden(_ group: AquariumGroup) -> String {
        "\(group.displayName) ほか \(group.hiddenCount) 匹"
    }

    public static func groupSpoken(_ group: AquariumGroup) -> String {
        "\(group.displayName)、\(group.rarity.label)、\(group.count) 匹"
    }
}
