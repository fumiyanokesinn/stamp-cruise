import Foundation
import StampCore

/// 持ち主の選択を UserDefaults に置く（D-306 (c)）。保存するのは slot の名前だけ
struct UserDefaultsOwnerChoice: OwnerChoiceStorage {
    static let key = "owner.slot"

    nonisolated(unsafe) private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> OwnerSlot? {
        defaults.string(forKey: Self.key).flatMap(OwnerSlot.init(rawValue:))
    }

    func save(_ slot: OwnerSlot) {
        defaults.set(slot.rawValue, forKey: Self.key)
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
    }
}
