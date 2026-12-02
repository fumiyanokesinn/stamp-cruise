import Foundation
import UIKit

/// 演出 1 回ぶんの予定表。飛ばしても、動きを減らす設定でも、残りの step を全部行うので結果は同じになる
@MainActor
final class EffectTimeline {
    enum Pace {
        /// 予定の時刻に行った
        case timed
        /// タップで飛ばした
        case skipped
        /// 動きを減らす設定なので、すぐ行った
        case still

        /// 光・動きを出してよいか。音と振動も、飛ばしたときはまとめて鳴らさない
        var isTimed: Bool { self == .timed }
        var allowsHaptic: Bool { self != .skipped }
    }

    struct Step {
        let time: TimeInterval
        let action: @MainActor (Pace) -> Void

        init(_ time: TimeInterval, _ action: @escaping @MainActor (Pace) -> Void) {
            self.time = time
            self.action = action
        }
    }

    private var remaining: [Step] = []
    private var task: Task<Void, Never>?
    private var finish: (@MainActor () -> Void)?

    var isPlaying: Bool { finish != nil }

    /// 動いている予定があれば、先に最後まで飛ばしてから始める
    func play(_ steps: [Step], still: Bool, finish: @escaping @MainActor () -> Void = {}) {
        skip()
        remaining = steps.sorted { $0.time < $1.time }
        self.finish = finish
        if still {
            end(.still)
            return
        }
        let start = ContinuousClock.now
        task = Task { [weak self] in
            while let next = self?.remaining.first {
                try? await Task.sleep(until: start + .seconds(next.time), clock: .continuous)
                guard !Task.isCancelled, let self, !remaining.isEmpty else { return }
                remaining.removeFirst()
                next.action(.timed)
            }
            guard !Task.isCancelled else { return }
            self?.end(.timed)
        }
    }

    /// 残りをすぐに行う
    func skip() {
        guard isPlaying else { return }
        end(.skipped)
    }

    private func end(_ pace: Pace) {
        task?.cancel()
        task = nil
        let steps = remaining
        remaining = []
        let finish = finish
        self.finish = nil
        steps.forEach { $0.action(pace) }
        finish?()
    }
}

/// 演出の振動
@MainActor
enum EffectHaptic {
    case light
    case soft(CGFloat)
    case heavy
    case success

    func play() {
        switch self {
        case .light: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .soft(let intensity): UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: intensity)
        case .heavy: UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}
