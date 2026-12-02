import Foundation
import Observation

public enum OwnerSignInFailure: Error, Sendable, Equatable {
    /// 資格情報が断られた（400・401・403・422）
    case rejected
    /// 届かない（応答なし・429・5xx）
    case unreachable

    public init(httpStatus: Int?) {
        switch httpStatus {
        case 400, 401, 403, 422: self = .rejected
        default: self = .unreachable
        }
    }
}

public protocol OwnerChoiceStorage: Sendable {
    func load() -> OwnerSlot?
    func save(_ slot: OwnerSlot)
    func clear()
}

public protocol OwnerAuthenticator: Sendable {
    /// 選んだ大人の資格情報でサインインする。投げるのは OwnerSignInFailure
    func signIn(_ account: OwnerAccount) async throws
    /// 選択済みの起動: 保存済みセッションが使えればそれを使い、使えなければサインインし直す
    func restore(_ account: OwnerAccount) async throws
    func discardSession() async
}

public enum OwnerDestination: Sendable, Equatable {
    case notConfigured
    case choosing
    case home(OwnerSlot)
}

public enum OwnerText {
    public static let title = "この iPhone はどちら？"
    public static let guidance = "この iPhone を使う人をえらんでね"
    public static let notConfigured = "この iPhone の設定がまだみたい。Mac から入れ直してね"
    public static let rejected = "アカウントの設定が合わないみたい。Mac から入れ直してね"
    /// 選ぶ →「はじめる」の 2 段の画面の見出しとボタン
    public static let startTitle = "この iPhone を使うのは？"
    public static let start = "はじめる"
}

@MainActor
@Observable
public final class OwnerStore {
    public private(set) var destination: OwnerDestination
    /// 選んでいるカード。失敗してもそのまま残す
    public private(set) var picked: OwnerSlot?
    public private(set) var signingIn: OwnerSlot?
    public private(set) var failure: OwnerSignInFailure?

    private let accounts: OwnerAccounts?
    private let storage: any OwnerChoiceStorage
    private let authenticator: any OwnerAuthenticator
    private let cache: (any CoreCache)?

    /// cache は、持ち主を選び直したときに消す
    public init(
        accounts: OwnerAccounts?,
        storage: some OwnerChoiceStorage,
        authenticator: some OwnerAuthenticator,
        cache: (any CoreCache)? = nil
    ) {
        self.accounts = accounts
        self.storage = storage
        self.authenticator = authenticator
        self.cache = cache
        if accounts == nil {
            destination = .notConfigured
        } else if let slot = storage.load() {
            destination = .home(slot)
        } else {
            destination = .choosing
        }
    }

    public var message: String? {
        switch failure {
        case .rejected: OwnerText.rejected
        case .unreachable: HomeText.offline
        case nil: nil
        }
    }

    public var canStart: Bool {
        destination == .choosing && picked != nil && signingIn == nil
    }

    /// カードを選ぶだけ。もう 1 枚を押すと選び直し
    public func pick(_ slot: OwnerSlot) {
        guard destination == .choosing, signingIn == nil else { return }
        picked = slot
    }

    /// 「はじめる」。選んだ人でサインインし、保存してホームへ
    public func start() async {
        guard let picked else { return }
        await choose(picked)
    }

    /// 連打を防ぐため、判定してから signingIn にするまでに await を挟まない
    public func choose(_ slot: OwnerSlot) async {
        guard let accounts, destination == .choosing, signingIn == nil else { return }
        failure = nil
        signingIn = slot
        defer { signingIn = nil }
        do {
            try await authenticator.signIn(accounts.account(for: slot))
            cache?.clear()
            storage.save(slot)
            destination = .home(slot)
        } catch let error as OwnerSignInFailure {
            failure = error
        } catch {
            failure = .unreachable
        }
    }

    /// HomeSession のサインイン。選択済みの持ち主で restore する
    public func signInForHome() async throws {
        // clear の後など、持ち主がいないときに成功させない
        guard let accounts, case .home(let slot) = destination else { throw OwnerSignInFailure.rejected }
        try await authenticator.restore(accounts.account(for: slot))
    }

    /// 選択とセッションを消して選び直せるようにする（E-016）
    public func clear() async {
        guard signingIn == nil else { return }
        storage.clear()
        cache?.clear()
        picked = nil
        await authenticator.discardSession()
        failure = nil
        if accounts != nil {
            destination = .choosing
        }
    }
}
