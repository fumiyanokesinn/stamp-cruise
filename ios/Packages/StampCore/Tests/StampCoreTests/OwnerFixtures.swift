import Foundation
import StampCore

enum OwnerSeed {
    static let papa = OwnerAccount(slot: .adult1, displayName: "パパ", email: "papa@example.com", password: "pw-papa")
    static let mama = OwnerAccount(slot: .adult2, displayName: "ママ", email: "mama@example.com", password: "pw-mama")
    static let accounts = OwnerAccounts(adult1: papa, adult2: mama)!
}

final class MockOwnerStorage: OwnerChoiceStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var slot: OwnerSlot?
    private var log: [String] = []

    init(_ slot: OwnerSlot? = nil) { self.slot = slot }

    var events: [String] { lock.withLock { log } }

    func load() -> OwnerSlot? { lock.withLock { slot } }
    func save(_ slot: OwnerSlot) { lock.withLock { self.slot = slot; log.append("save \(slot.rawValue)") } }
    func clear() { lock.withLock { slot = nil; log.append("clear") } }
}

actor MockOwnerAuthenticator: OwnerAuthenticator {
    private(set) var signInCalls: [OwnerAccount] = []
    private(set) var restoreCalls: [OwnerAccount] = []
    private(set) var discardCount = 0
    /// 先頭から 1 回の signIn につき 1 つ使う。尽きたら成功
    private var signInErrors: [(any Error)?] = []
    private var holdsNextSignIn = false
    private var held: CheckedContinuation<Void, Never>?
    private var heldWaiter: CheckedContinuation<Void, Never>?

    func setSignInErrors(_ errors: [(any Error)?]) { signInErrors = errors }
    func holdNextSignIn() { holdsNextSignIn = true }

    func waitUntilSignInIsHeld() async {
        if held != nil { return }
        await withCheckedContinuation { heldWaiter = $0 }
    }

    func releaseSignIn() {
        held?.resume()
        held = nil
    }

    func signIn(_ account: OwnerAccount) async throws {
        signInCalls.append(account)
        let error = signInErrors.isEmpty ? nil : signInErrors.removeFirst()
        if holdsNextSignIn {
            holdsNextSignIn = false
            await withCheckedContinuation { continuation in
                held = continuation
                heldWaiter?.resume()
                heldWaiter = nil
            }
        }
        if let error { throw error }
    }

    func restore(_ account: OwnerAccount) async throws { restoreCalls.append(account) }
    func discardSession() async { discardCount += 1 }
}
