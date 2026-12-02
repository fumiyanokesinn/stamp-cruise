import SwiftUI

/// 光の粒 1 つ。位置は「生まれてからの時間」だけで決まる。座標は画面全体（global）のポイント
struct LightParticle: Identifiable {
    enum Motion {
        /// まっすぐ流れて消える光
        case spark(from: CGPoint, velocity: CGVector, twinkle: Double)
        /// ふる粒。明るい背景でも見えるよう、光を足さずに色のまま描く
        case flake(from: CGPoint, velocity: CGVector, twinkle: Double)
        /// 尾を引いて、曲がりながら目的地へ向かう光
        case orb(from: CGPoint, control: CGPoint, to: CGPoint)
        /// まわりから渦を巻いて集まる光
        case gather(to: CGPoint, angle: Double, distance: CGFloat)
        /// のぼっていく泡
        case bubble(from: CGPoint, speed: CGFloat, phase: Double)
        /// 水面のように広がる輪
        case ring(center: CGPoint, from: CGFloat, to: CGFloat)
    }

    let id = UUID()
    let motion: Motion
    let color: Color
    let radius: CGFloat
    let born: Date
    let life: TimeInterval

    var end: Date { born.addingTimeInterval(life) }
}

/// 光の粒の置き場。粒を足すだけで、LightLayer が描く。終わった粒は自分で消える。
/// 大きさと速さは、演出案の 644 ピクセル幅を iPhone の 402 ポイント幅に直した値
@MainActor
@Observable
final class LightField {
    private(set) var particles: [LightParticle] = []
    /// 「視差効果を減らす」のとき true。粒を足さない
    var isStill = false {
        didSet { if isStill { clear() } }
    }

    @ObservationIgnored private var cleanup: Task<Void, Never>?

    /// 中心からふわっと散る光
    func burst(at point: CGPoint, color: Color, count: Int = 12, speed: CGFloat = 80) {
        add(count) {
            let angle = Double.random(in: 0..<(2 * .pi))
            let velocity = speed * .random(in: 0.35...1)
            return LightParticle(
                motion: .spark(
                    from: point,
                    velocity: CGVector(dx: cos(angle) * velocity, dy: sin(angle) * velocity - 6),
                    twinkle: .random(in: 0..<6)
                ),
                color: color, radius: .random(in: 1.2...3), born: .now, life: .random(in: 0.9...1.8)
            )
        }
    }

    /// 尾を引いて point から target へ向かう光。届くまでの時間は delay + duration
    func orb(
        from point: CGPoint, to target: CGPoint, color: Color,
        duration: TimeInterval = 0.62, delay: TimeInterval = 0
    ) {
        let control = CGPoint(
            x: (point.x + target.x) / 2 + .random(in: -44...44),
            y: min(point.y, target.y) - .random(in: 25...69)
        )
        add(1) {
            LightParticle(
                motion: .orb(from: point, control: control, to: target),
                color: color, radius: 5.6, born: .now.addingTimeInterval(delay), life: duration
            )
        }
    }

    /// まわりから target へ集まる光
    func gather(to target: CGPoint, color: Color, count: Int, duration: TimeInterval) {
        add(count) {
            LightParticle(
                motion: .gather(
                    to: target, angle: .random(in: 0..<(2 * .pi)), distance: .random(in: 137...300)
                ),
                color: color, radius: .random(in: 1.2...3),
                born: .now.addingTimeInterval(.random(in: 0...(duration * 0.5))),
                life: duration * .random(in: 0.5...1)
            )
        }
    }

    /// area の下の方から泡がのぼる
    func bubbles(in area: CGRect, count: Int) {
        add(count) {
            LightParticle(
                motion: .bubble(
                    from: CGPoint(
                        x: .random(in: area.minX...max(area.minX, area.maxX)),
                        y: area.maxY - .random(in: 0...max(0, area.height * 0.36))
                    ),
                    speed: .random(in: 37...100), phase: .random(in: 0..<6)
                ),
                color: Color(red: 0.87, green: 0.96, blue: 1), radius: .random(in: 2.5...8),
                born: .now.addingTimeInterval(.random(in: 0...0.9)), life: .random(in: 2.6...4.4)
            )
        }
    }

    /// area の上から星くずがゆっくりふる
    func rain(in area: CGRect, color: Color, count: Int, over span: TimeInterval = 1.4) {
        add(count) {
            LightParticle(
                motion: .spark(
                    from: CGPoint(
                        x: .random(in: area.minX...max(area.minX, area.maxX)),
                        y: area.minY - .random(in: 12...50)
                    ),
                    velocity: CGVector(dx: .random(in: -9...9), dy: .random(in: 31...87)),
                    twinkle: .random(in: 0..<6)
                ),
                color: color, radius: .random(in: 1.2...3),
                born: .now.addingTimeInterval(.random(in: 0...span)), life: .random(in: 3.2...4.8)
            )
        }
    }

    /// area の上から、はっきり見える大きめの粒がふる。明るい背景で使う
    func flakes(in area: CGRect, color: Color, count: Int, over span: TimeInterval) {
        add(count) {
            LightParticle(
                motion: .flake(
                    from: CGPoint(
                        x: .random(in: area.minX...max(area.minX, area.maxX)),
                        y: area.minY - .random(in: 12...50)
                    ),
                    velocity: CGVector(dx: .random(in: -12...12), dy: .random(in: 90...190)),
                    twinkle: .random(in: 0..<6)
                ),
                color: color, radius: .random(in: 2.4...4.6),
                born: .now.addingTimeInterval(.random(in: 0...span)), life: .random(in: 3.2...4.8)
            )
        }
    }

    /// 水面のような輪。from・to は直径
    func ring(
        at center: CGPoint, color: Color, from: CGFloat = 23, to: CGFloat = 127,
        duration: TimeInterval = 1.1, delay: TimeInterval = 0
    ) {
        add(1) {
            LightParticle(
                motion: .ring(center: center, from: from, to: to),
                color: color, radius: 1.3, born: .now.addingTimeInterval(delay), life: duration
            )
        }
    }

    func clear() {
        cleanup?.cancel()
        cleanup = nil
        particles = []
    }

    private func add(_ count: Int, make: () -> LightParticle) {
        guard !isStill, count > 0 else { return }
        particles += (0..<count).map { _ in make() }
        scheduleCleanup()
    }

    /// 全部の粒が終わったら空にして、LightLayer の描き直しを止める
    private func scheduleCleanup() {
        cleanup?.cancel()
        cleanup = Task { [weak self] in
            while let last = self?.particles.map(\.end).max() {
                try? await Task.sleep(for: .seconds(max(0.05, min(1, last.timeIntervalSinceNow))))
                guard !Task.isCancelled else { return }
                self?.particles.removeAll { $0.end <= .now }
            }
        }
    }
}
