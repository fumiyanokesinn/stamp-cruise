import Foundation
import StampCore

actor MockHomeGateway: HomeGateway {
    struct StampCall: Equatable {
        let key: SlotKey
        let date: FamilyDay
        let clientId: UUID
    }

    private(set) var stampCalls: [StampCall] = []
    private(set) var loadCount = 0
    private var loadResult: Result<HomeData, any Error>
    /// 先頭から 1 回の stamp につき 1 つ使う。尽きたら成功
    private var stampErrors: [(any Error)?] = []
    private var holdsFirstStamp = false
    private var heldStamp: CheckedContinuation<Void, Never>?
    private var heldWaiter: CheckedContinuation<Void, Never>?

    init(_ data: HomeData) {
        loadResult = .success(data)
    }

    func setLoadResult(_ result: Result<HomeData, any Error>) {
        loadResult = result
    }

    func setStampErrors(_ errors: [(any Error)?]) {
        stampErrors = errors
    }

    /// 最初の stamp を release されるまで返さない（2 回目以降は止めないので、余分な呼び出しは件数で落ちる）
    func holdFirstStamp() {
        holdsFirstStamp = true
    }

    func waitUntilStampIsHeld() async {
        if heldStamp != nil { return }
        await withCheckedContinuation { heldWaiter = $0 }
    }

    func releaseStamp() {
        heldStamp?.resume()
        heldStamp = nil
    }

    func loadHome() async throws -> HomeData {
        loadCount += 1
        return try loadResult.get()
    }

    func stamp(_ key: SlotKey, date: FamilyDay, clientId: UUID) async throws {
        stampCalls.append(StampCall(key: key, date: date, clientId: clientId))
        let error = stampErrors.isEmpty ? nil : stampErrors.removeFirst()
        if holdsFirstStamp {
            holdsFirstStamp = false
            await withCheckedContinuation { continuation in
                heldStamp = continuation
                heldWaiter?.resume()
                heldWaiter = nil
            }
        }
        if let error { throw error }
    }
}

/// 呼ぶたびに違う id を返し、呼び出し回数を数える
final class ClientIdSource: @unchecked Sendable {
    private let lock = NSLock()
    private var issued: [UUID] = []

    var ids: [UUID] { lock.withLock { issued } }

    func make() -> UUID {
        lock.withLock {
            let id = UUID()
            issued.append(id)
            return id
        }
    }
}
