#if DEBUG
import Foundation
import StampCore

/// Preview だけで使う見本
@MainActor
enum ExplorePreview {
    enum Kind: CaseIterable {
        case fish, jellyfish, shrimp, eel, ray
    }

    static let papa = UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()
    static let mama = UUID(uuidString: "00000000-0000-0000-0000-000000000002") ?? UUID()

    static func name(_ id: UUID) -> String? {
        [papa: "パパ", mama: "ママ"][id]
    }

    static let start = ExplorationState(
        planetId: "aquaris", progress: 0, required: 6, speciesTotal: 5, speciesFound: 0
    )
    static let deeper = ExplorationState(
        planetId: "aquaris", progress: 4, required: 6, speciesTotal: 5, speciesFound: 2
    )

    static func item(_ kind: Kind, nth: Int = 1, by finder: UUID? = nil, id: UUID = UUID()) -> AquariumItem {
        let (slug, name, note, rarity): (String, String, String, Rarity) = switch kind {
        case .fish:
            ("fish", "ミルフィン", "銀青色の体に、細く光るシアンの筋が一本通っています。", .common)
        case .jellyfish:
            ("jellyfish", "ポヤリア", "淡いシアン色の半透明の傘に、四つ葉のような輪が浮かんでいます。", .common)
        case .shrimp:
            ("shrimp", "コハクル", "サンゴ色の体は殻が透きとおり、内側を淡い金色の光の筋が走ります。", .common)
        case .eel:
            ("garden-eel", "スナニョロ", "細長い体を、砂から出してゆらゆらと揺らします。", .rare)
        case .ray:
            ("ray", "アオヒラリ", "ひれを波打たせて、水中をゆったりと進みます。", .superRare)
        }
        return AquariumItem(
            discoveryId: id, speciesId: "aquaris-\(slug)", displayName: name, description: note,
            rarity: rarity, asset: "creature-aquaris-\(slug)", nth: nth,
            foundBy: finder ?? mama, openedBy: papa, openedAt: .now
        )
    }

    static let five = Kind.allCases.map { item($0) } + [item(.fish, nth: 2, by: papa)]
    static let many = five + (3...8).map { item(.fish, nth: $0) } + (2...4).map { item(.jellyfish, nth: $0) }

    /// 1 つのぞける。最初の 1 回はつながらない
    static func store() -> ExploreStore {
        let id = UUID()
        var attempts = 0
        let store = ExploreStore(actions: ExploreActions(
            openDiscovery: { discoveryId, _ in
                try await Task.sleep(for: .seconds(1))
                attempts += 1
                if attempts == 1 { throw ExploreOpenError.transport }
                return ExploreSnapshot(
                    exploration: deeper,
                    discovery: DiscoveryQueue(nextId: nil, waitingCount: 0),
                    aquarium: [item(.eel, id: discoveryId)]
                )
            },
            refresh: { nil }
        ))
        store.apply(ExploreSnapshot(
            exploration: deeper, discovery: DiscoveryQueue(nextId: id, waitingCount: 1), aquarium: []
        ))
        return store
    }
}
#endif
