import Foundation
import Synchronization

/// 時計と待ち方。HomeStore と HomeSession の両方に同じものを渡す。
/// DEBUG だけ launch environment の `STAMPCRUISE_TEST_NOW`（ISO 8601）で差し替えられる（D-095・D-306 (b)）:
/// now() はその時刻で止まり、sleep(d) は実時間で最大 5 秒だけ待ってから時計を d だけ進める。
struct AppClock: Sendable {
    let now: @Sendable () -> Date
    let sleep: @Sendable (Duration) async throws -> Void

    static let system = AppClock(now: { Date() }, sleep: { try await Task.sleep(for: $0) })

    /// 差し替えの指定が無い（Release では常に）ときは実時計
    static func load(from environment: [String: String]) -> AppClock {
        #if DEBUG
        if let text = environment["STAMPCRUISE_TEST_NOW"],
           let start = try? Date(text, strategy: .iso8601) {
            return stopped(at: start)
        }
        #endif
        return .system
    }

    #if DEBUG
    /// start で止まった時計。sleep の分だけ進める
    static func stopped(at start: Date, maxRealWait: Duration = .seconds(5)) -> AppClock {
        let box = SteppedNow(start)
        return AppClock(
            now: { box.now },
            sleep: { duration in
                try await Task.sleep(for: min(duration, maxRealWait))
                box.advance(by: duration)
            }
        )
    }

    private final class SteppedNow: Sendable {
        private let current: Mutex<Date>

        init(_ date: Date) {
            current = Mutex(date)
        }

        var now: Date { current.withLock { $0 } }

        func advance(by duration: Duration) {
            let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
            current.withLock { $0 = $0.addingTimeInterval(seconds) }
        }
    }
    #endif
}
