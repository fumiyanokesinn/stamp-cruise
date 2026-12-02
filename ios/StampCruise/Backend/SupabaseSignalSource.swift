import Foundation
import StampCore
import Supabase
import Synchronization

/// family_signals の変化を合図として流す。行の中身は読まない（どの家族の行が届くかは RLS が決める）。
/// 聞けない間は 30 秒ごとに合図を流し、つなぎ直しを続ける（D-539 の 9）
struct SupabaseSignalSource: SignalSource {
    static let retryInterval: Duration = .seconds(30)

    let client: SupabaseClient

    func signals() -> AsyncStream<Void> {
        // 取り直しの間にたまった合図は 1 つで足りる
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task { await run(continuation) }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(_ continuation: AsyncStream<Void>.Continuation) async {
        let connection = Connection()
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                while await Self.waitForRetry() {
                    if !connection.isLive { continuation.yield() }
                }
            }
            group.addTask {
                repeat {
                    await listenOnce(connection, continuation)
                } while await Self.waitForRetry()
            }
        }
    }

    /// 1 回つないで、切れるまで聞く
    private func listenOnce(_ connection: Connection, _ continuation: AsyncStream<Void>.Continuation) async {
        // 閉じた channel は二度とつながらないので、毎回ちがう名前で作る
        let channel = client.channel("family-signals-\(UUID().uuidString)")
        // どちらも、つなぐ前に登録しないと届かない
        let changes = channel.postgresChange(AnyAction.self, schema: "public", table: "family_signals")
        let systemMessages = channel.system()

        if (try? await channel.subscribeWithError()) != nil {
            connection.isLive = true
            // つながるまでの間の変化を取りこぼさない
            continuation.yield()
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    for await _ in changes { continuation.yield() }
                }
                group.addTask {
                    for await status in channel.statusChange where status != .subscribed { return }
                }
                group.addTask {
                    // つながっても、表の変化を聞けないときはここで分かる
                    for await message in systemMessages where message.status == .error { return }
                }
                // どれか 1 つが終わったら切れたとみなす
                await group.next()
                group.cancelAll()
            }
            connection.isLive = false
        }
        await client.removeChannel(channel)
    }

    /// 待てたら true、キャンセルされたら false
    private static func waitForRetry() async -> Bool {
        do {
            try await Task.sleep(for: retryInterval)
            return true
        } catch {
            return false
        }
    }

    private final class Connection: Sendable {
        private let live = Mutex(false)

        var isLive: Bool {
            get { live.withLock { $0 } }
            set { live.withLock { $0 = newValue } }
        }
    }
}
