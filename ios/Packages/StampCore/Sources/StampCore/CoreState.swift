import Foundation

public struct Member: Sendable, Equatable, Identifiable, Codable {
    public let id: UUID
    public let displayName: String

    public init(id: UUID, displayName: String) {
        self.id = id
        self.displayName = displayName
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
    }
}

/// 最初から入っているきっかけ
public enum StandardCue: String, Sendable, Equatable, CaseIterable {
    case wake, breakfast, home, bath, anytime

    /// SF Symbols の名前
    public var iconName: String {
        switch self {
        case .wake: "sunrise.fill"
        case .breakfast: "cup.and.saucer.fill"
        case .home: "house.fill"
        case .bath: "bathtub.fill"
        case .anytime: "clock"
        }
    }
}

public struct Cue: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let memberId: UUID
    public let title: String
    /// 自分で作ったきっかけは nil
    public let standardKey: StandardCue?
    public let sortOrder: Int

    public init(id: UUID, memberId: UUID, title: String, standardKey: StandardCue?, sortOrder: Int) {
        self.id = id
        self.memberId = memberId
        self.title = title
        self.standardKey = standardKey
        self.sortOrder = sortOrder
    }

    /// SF Symbols の名前。自分で作ったきっかけは全部同じ
    public var iconName: String { standardKey?.iconName ?? "sparkle" }
}

extension Cue: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, title
        case memberId = "member_id"
        case standardKey = "standard_key"
        case sortOrder = "sort_order"
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(UUID.self, forKey: .id),
            memberId: try values.decode(UUID.self, forKey: .memberId),
            title: try values.decode(String.self, forKey: .title),
            // 知らない目印が来ても、全体の読み取りを失敗させない
            standardKey: try values.decodeIfPresent(String.self, forKey: .standardKey)
                .flatMap(StandardCue.init(rawValue:)),
            sortOrder: try values.decode(Int.self, forKey: .sortOrder)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(memberId, forKey: .memberId)
        try values.encode(title, forKey: .title)
        try values.encodeIfPresent(standardKey?.rawValue, forKey: .standardKey)
        try values.encode(sortOrder, forKey: .sortOrder)
    }
}

public struct Routine: Sendable, Equatable, Identifiable, Codable {
    public let id: UUID
    public let memberId: UUID
    public let cueId: UUID
    public let title: String
    public let sortOrder: Int

    public init(id: UUID, memberId: UUID, cueId: UUID, title: String, sortOrder: Int) {
        self.id = id
        self.memberId = memberId
        self.cueId = cueId
        self.title = title
        self.sortOrder = sortOrder
    }

    private enum CodingKeys: String, CodingKey {
        case id, title
        case memberId = "member_id"
        case cueId = "cue_id"
        case sortOrder = "sort_order"
    }
}

/// 「やることを登録」の最初の値と候補。サーバーが決める（D-441）
public struct RoutineForm: Sendable, Equatable, Decodable {
    public let defaultCueId: UUID?
    public let suggestions: [String]

    public init(defaultCueId: UUID?, suggestions: [String]) {
        self.defaultCueId = defaultCueId
        self.suggestions = suggestions
    }

    private enum CodingKeys: String, CodingKey {
        case defaultCueId = "default_cue_id"
        case suggestions
    }
}

/// ホームの 1 かたまり。きっかけ 1 つと、そのやること（1 つ以上）
public struct CueSection: Sendable, Equatable, Identifiable {
    public let cue: Cue
    public let routines: [Routine]

    public var id: UUID { cue.id }

    public init(cue: Cue, routines: [Routine]) {
        self.cue = cue
        self.routines = routines
    }
}

/// get_core_state() の返り値。書き込み RPC の返り値も同じ形。
/// reports などは、使う機能が形を決めるので中身を読まずに持つ（取り出すのは decode）
public struct CoreState: Sendable, Equatable {
    /// 使う機能が形を決める部分
    public enum Part: String, Sendable, CaseIterable {
        case reports, voyage, exploration, discovery, aquarium
        /// 自分にまだ見せていない出来事
        case moments
        case routineForm = "routine_form"
        /// save_cue の返り値だけにある
        case selectedCueId = "selected_cue_id"
    }

    public let version: Int
    public let today: FamilyDay
    public let nextDayStart: Date
    /// 自分のメンバー id
    public let me: UUID
    public let members: [Member]
    public let cues: [Cue]
    public let routines: [Routine]
    private let parts: [Part: JSONValue]

    public init(
        version: Int,
        today: FamilyDay,
        nextDayStart: Date,
        me: UUID,
        members: [Member],
        cues: [Cue],
        routines: [Routine],
        parts: [Part: JSONValue] = [:]
    ) {
        self.version = version
        self.today = today
        self.nextDayStart = nextDayStart
        self.me = me
        self.members = members
        self.cues = cues
        self.routines = routines
        self.parts = parts
    }
}

// MARK: - 画面のためのまとまり（並びはサーバーが届けた順のまま）

extension CoreState {
    public var mine: Member? { members.first { $0.id == me } }
    public var partner: Member? { members.first { $0.id != me } }

    public var routineForm: RoutineForm? {
        try? decode(.routineForm, as: RoutineForm.self)
    }

    /// save_cue で使ったきっかけ。前からある同じ名前のものになることもある
    public var selectedCueId: UUID? {
        try? decode(.selectedCueId, as: UUID.self)
    }

    /// その人のきっかけ全部
    public func cues(for memberId: UUID) -> [Cue] {
        cues.filter { $0.memberId == memberId }
    }

    /// ホームの並び。やることが 1 つもないきっかけは入らない
    public func sections(for memberId: UUID) -> [CueSection] {
        let own = routines.filter { $0.memberId == memberId }
        return cues(for: memberId).compactMap { cue in
            let routines = own.filter { $0.cueId == cue.id }
            return routines.isEmpty ? nil : CueSection(cue: cue, routines: routines)
        }
    }
}

// MARK: - JSON（サーバーの返事と、端末に置く写しの両方で使う）

extension CoreState: Codable {
    private enum CodingKeys: String, CodingKey {
        case version, today, me, members, cues, routines
        case nextDayStart = "next_day_start"
    }

    private struct PartKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }

        init(_ part: Part) { stringValue = part.rawValue }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let isoDate = try values.decode(String.self, forKey: .today)
        guard let today = FamilyDay(isoDate: isoDate) else {
            throw DecodingError.dataCorruptedError(forKey: .today, in: values, debugDescription: "日付ではない")
        }
        // まだサーバーに無い部分は、キーが無くても読めるようにする
        let partValues = try decoder.container(keyedBy: PartKey.self)
        var parts: [Part: JSONValue] = [:]
        for part in Part.allCases {
            parts[part] = try partValues.decodeIfPresent(JSONValue.self, forKey: PartKey(part))
        }
        self.init(
            version: try values.decode(Int.self, forKey: .version),
            today: today,
            nextDayStart: try values.decode(Date.self, forKey: .nextDayStart),
            me: try values.decode(UUID.self, forKey: .me),
            members: try values.decode([Member].self, forKey: .members),
            cues: try values.decode([Cue].self, forKey: .cues),
            routines: try values.decode([Routine].self, forKey: .routines),
            parts: parts
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(version, forKey: .version)
        try values.encode(today.isoDate, forKey: .today)
        try values.encode(nextDayStart, forKey: .nextDayStart)
        try values.encode(me, forKey: .me)
        try values.encode(members, forKey: .members)
        try values.encode(cues, forKey: .cues)
        try values.encode(routines, forKey: .routines)
        var partValues = encoder.container(keyedBy: PartKey.self)
        for (part, value) in parts {
            try partValues.encode(value, forKey: PartKey(part))
        }
    }

    public init(jsonData: Data) throws {
        self = try Self.makeDecoder().decode(CoreState.self, from: jsonData)
    }

    public func jsonData() throws -> Data {
        try Self.makeEncoder().encode(self)
    }

    /// 部分を取り出す。部分が無い・null のときは nil。日時は Date で読める
    public func decode<Value: Decodable>(_ part: Part, as type: Value.Type) throws -> Value? {
        guard let value = parts[part], value != .null else { return nil }
        return try Self.makeDecoder().decode(type, from: Self.makeEncoder().encode(value))
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            // Postgres の日時は小数秒が付くことも付かないこともある。1 秒より細かい値は使わない
            let text = try container.decode(String.self).replacing(/\.\d+/, with: "")
            guard let date = try? Date(text, strategy: .iso8601) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "日時ではない")
            }
            return date
        }
        return decoder
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}
