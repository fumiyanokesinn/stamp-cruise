import SwiftUI

/// LightField の粒を描く。画面全体に重ねて使う。押す操作と読み上げのじゃまをしない
struct LightLayer: View {
    let field: LightField

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            TimelineView(.animation(paused: field.particles.isEmpty)) { timeline in
                Canvas { context, _ in
                    context.translateBy(x: -origin.x, y: -origin.y)
                    context.blendMode = .plusLighter
                    for particle in field.particles {
                        Self.draw(particle, at: timeline.date, in: &context)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: reduceMotion, initial: true) { field.isStill = reduceMotion }
    }

    private static func draw(_ particle: LightParticle, at date: Date, in context: inout GraphicsContext) {
        let age = date.timeIntervalSince(particle.born)
        let progress = age / particle.life
        guard progress >= 0, progress < 1 else { return }

        switch particle.motion {
        case .spark(let from, let velocity, let twinkle):
            let point = CGPoint(x: from.x + velocity.dx * age, y: from.y + velocity.dy * age)
            let alpha = (1 - progress) * (0.6 + 0.4 * sin(age / 0.09 + twinkle))
            dot(point, particle.radius * (1 - progress * 0.5), particle.color, alpha, &context)

        case .flake(let from, let velocity, let twinkle):
            let point = CGPoint(x: from.x + velocity.dx * age, y: from.y + velocity.dy * age)
            // 終わりの 3 割で消える
            let alpha = min(1, (1 - progress) / 0.3)
            let glint = 0.5 + 0.5 * sin(age / 0.16 + twinkle)
            var plain = context
            plain.blendMode = .normal
            plain.fill(circle(point, particle.radius * 2.2), with: .color(particle.color.opacity(alpha * 0.3)))
            plain.fill(circle(point, particle.radius), with: .color(particle.color.opacity(alpha)))
            plain.fill(circle(point, particle.radius * 0.5), with: .color(.white.opacity(alpha * glint)))

        case .orb(let from, let control, let to):
            // 尾: 少し前の位置を、細く薄くして重ねる
            for trail in stride(from: 10, through: 1, by: -1) {
                let past = progress - Double(trail) * 0.035
                guard past > 0 else { continue }
                let fade = 1 - Double(trail) / 11
                dot(
                    bezier(from, control, to, ease(past)),
                    particle.radius * 0.55 * fade, particle.color, 0.6 * fade, &context
                )
            }
            dot(bezier(from, control, to, ease(progress)), particle.radius, particle.color, 1, &context)

        case .gather(let to, let angle, let distance):
            let eased = progress * progress
            let left = distance * (1 - eased)
            let turned = angle + eased * 2.2
            let point = CGPoint(x: to.x + cos(turned) * left, y: to.y + sin(turned) * left * 0.8)
            let alpha = min(1, progress * 3) * (0.6 + 0.4 * sin(age / 0.08 + angle))
            dot(point, particle.radius, particle.color, alpha, &context)

        case .bubble(let from, let speed, let phase):
            let center = CGPoint(x: from.x + sin(age / 0.4 + phase) * 5, y: from.y - speed * age)
            context.stroke(
                circle(center, particle.radius),
                with: .color(particle.color.opacity(0.55 * (1 - progress))), lineWidth: 1.3
            )

        case .ring(let center, let from, let to):
            let eased = 1 - (1 - progress) * (1 - progress)
            context.stroke(
                circle(center, (from + (to - from) * eased) / 2),
                with: .color(particle.color.opacity(0.9 * (1 - progress))), lineWidth: particle.radius
            )
        }
    }

    private static func dot(
        _ point: CGPoint, _ radius: CGFloat, _ color: Color, _ alpha: Double, _ context: inout GraphicsContext
    ) {
        let alpha = max(0, min(1, alpha))
        context.fill(circle(point, radius * 2.8), with: .color(color.opacity(alpha * 0.22)))
        context.fill(circle(point, radius), with: .color(color.opacity(alpha)))
    }

    private static func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(
            x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2
        ))
    }

    private static func ease(_ value: Double) -> Double {
        value < 0.5 ? 2 * value * value : 1 - pow(-2 * value + 2, 2) / 2
    }

    private static func bezier(_ from: CGPoint, _ control: CGPoint, _ to: CGPoint, _ time: Double) -> CGPoint {
        let rest = 1 - time
        return CGPoint(
            x: rest * rest * from.x + 2 * rest * time * control.x + time * time * to.x,
            y: rest * rest * from.y + 2 * rest * time * control.y + time * time * to.y
        )
    }
}

#if DEBUG
#Preview("光の粒") {
    @Previewable @State var field = LightField()
    let area = CGRect(x: 0, y: 0, width: 402, height: 874)
    let center = CGPoint(x: 200, y: 330)

    VStack {
        Spacer()
        HStack {
            Button("散る") { field.burst(at: center, color: .yellow) }
            Button("流れる") { field.orb(from: CGPoint(x: 340, y: 600), to: center, color: .yellow) }
            Button("集まる") { field.gather(to: center, color: .cyan, count: 26, duration: 1.3) }
        }
        HStack {
            Button("泡") { field.bubbles(in: area, count: 16) }
            Button("ふる") { field.rain(in: area, color: .cyan, count: 26) }
            Button("輪") { field.ring(at: center, color: .yellow) }
            Button("消す") { field.clear() }
        }
    }
    .buttonStyle(.borderedProminent)
    .frame(maxWidth: .infinity)
    .background(Color.black.ignoresSafeArea())
    .overlay { LightLayer(field: field) }
}
#endif
