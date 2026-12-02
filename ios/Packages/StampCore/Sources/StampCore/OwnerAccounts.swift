import Foundation

/// この iPhone の持ち主の候補（画面の並び順は adult1・adult2）
public enum OwnerSlot: String, Sendable, Equatable, Hashable, CaseIterable {
    case adult1
    case adult2
}

public struct OwnerAccount: Sendable, Equatable {
    public let slot: OwnerSlot
    public let displayName: String
    public let email: String
    public let password: String

    public init(slot: OwnerSlot, displayName: String, email: String, password: String) {
        self.slot = slot
        self.displayName = displayName
        self.email = email
        self.password = password
    }

    /// メールの比較の規則はここだけに置く（前後の空白と大文字小文字を無視する）
    public func hasEmail(_ other: String) -> Bool {
        Self.normalized(email) == Self.normalized(other)
    }

    fileprivate static func normalized(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

public struct OwnerAccounts: Sendable, Equatable {
    public let adult1: OwnerAccount
    public let adult2: OwnerAccount

    /// 空の値・slot の取り違え・同じメールは断る
    public init?(adult1: OwnerAccount, adult2: OwnerAccount) {
        guard adult1.slot == .adult1, adult2.slot == .adult2 else { return nil }
        for account in [adult1, adult2] {
            guard !Self.isBlank(account.displayName),
                  !Self.isBlank(account.email),
                  !Self.isBlank(account.password) else { return nil }
        }
        guard !adult1.hasEmail(adult2.email) else { return nil }
        self.adult1 = adult1
        self.adult2 = adult2
    }

    public var all: [OwnerAccount] { [adult1, adult2] }

    public func account(for slot: OwnerSlot) -> OwnerAccount {
        switch slot {
        case .adult1: adult1
        case .adult2: adult2
        }
    }

    private static func isBlank(_ value: String) -> Bool {
        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

private struct AccountsJSON: Decodable {
    struct Supabase: Decodable {
        let url: String
        let publishableKey: String
    }

    struct Adult: Decodable {
        let slot: String
        let displayName: String
        let email: String
        let password: String
    }

    let supabase: Supabase
    let adults: [Adult]
}

/// `ios/accounts.local.json` の読み取り（D-306 (a)）
public enum AccountsFile {
    // swiftlint:disable:next large_tuple
    public static func decode(_ data: Data) -> (url: URL, publishableKey: String, accounts: OwnerAccounts)? {
        guard let file = try? JSONDecoder().decode(AccountsJSON.self, from: data),
              let url = URL(string: file.supabase.url),
              url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false,
              !file.supabase.publishableKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              file.adults.count == 2,
              file.adults[0].slot == OwnerSlot.adult1.rawValue,
              file.adults[1].slot == OwnerSlot.adult2.rawValue
        else { return nil }
        let first = file.adults[0]
        let second = file.adults[1]
        let adult1 = OwnerAccount(
            slot: .adult1, displayName: first.displayName, email: first.email, password: first.password
        )
        let adult2 = OwnerAccount(
            slot: .adult2, displayName: second.displayName, email: second.email, password: second.password
        )
        guard let accounts = OwnerAccounts(adult1: adult1, adult2: adult2) else { return nil }
        return (url, file.supabase.publishableKey, accounts)
    }
}
