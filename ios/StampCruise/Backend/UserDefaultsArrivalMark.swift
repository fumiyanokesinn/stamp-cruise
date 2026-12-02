import Foundation
import StampCore

/// 到着の画面を見せた印を UserDefaults に置く（D-541 の U-4）
struct UserDefaultsArrivalMark: ArrivalMarkStore {
    static let key = "voyage.arrivalMark"
    private static let traveling = "traveling"

    nonisolated(unsafe) private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> ArrivalMark {
        guard let text = defaults.string(forKey: Self.key) else { return .none }
        if text == Self.traveling { return .seenTraveling }
        return UUID(uuidString: text).map(ArrivalMark.shown) ?? .none
    }

    func save(_ mark: ArrivalMark) {
        switch mark {
        case .none: defaults.removeObject(forKey: Self.key)
        case .seenTraveling: defaults.set(Self.traveling, forKey: Self.key)
        case .shown(let id): defaults.set(id.uuidString, forKey: Self.key)
        }
    }
}

/// 全部報告の演出を見せた印を UserDefaults に置く（D-438）
struct UserDefaultsAllReportedMark: AllReportedMarkStore {
    static let key = "voyage.allReportedMark"

    nonisolated(unsafe) private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> String? { defaults.string(forKey: Self.key) }

    func save(_ mark: String?) {
        if let mark {
            defaults.set(mark, forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }
}
