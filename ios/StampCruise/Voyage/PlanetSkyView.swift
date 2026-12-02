import StampCore
import SwiftUI

/// 宇宙の背景と惑星。ホーム全体の後ろに敷く。近さ（0〜1）で惑星の大きさと位置が変わる
struct PlanetSkyView: View {
    let nearness: Double
    /// 変わるたびに、惑星のふちが 1 回光る
    var haloCount = 0
    /// 到着で惑星に飛びこむ
    var isDiving = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isHomeCompact) private var isCompact

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                background
                planet(in: proxy.size)
                LinearGradient(
                    stops: [
                        .init(color: VoyageStyle.navy.opacity(0.55), location: 0),
                        .init(color: .clear, location: 0.14),
                        .init(color: .clear, location: isCompact ? 0.25 : 0.34),
                        .init(color: VoyageStyle.navy.opacity(0.93), location: isCompact ? 0.39 : 0.5),
                        .init(color: VoyageStyle.navy, location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .opacity(isDiving ? 0 : 1)
                .animation(.easeIn(duration: 0.4), value: isDiving)
            }
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var background: some View {
        Color.clear
            .overlay {
                VoyageArt(names: ["background-space"], contentMode: .fill) { SpaceBackground() }
            }
            .clipped()
    }

    private func planet(in size: CGSize) -> some View {
        let width = isDiving ? 1870 : (64 + 300 * nearness) * (isCompact ? 0.6 : 1)
        return VoyageArt(names: ["planet-aquaris"]) {
            Circle().fill(RadialGradient(
                colors: [.white, VoyageStyle.sea, Theme.buttonFill],
                center: .init(x: 0.35, y: 0.3), startRadius: 0, endRadius: width * 0.7
            ))
        }
        .frame(width: width, height: width)
        .shadow(color: VoyageStyle.sea.opacity(0.35 + 0.4 * nearness), radius: 20 + 40 * nearness)
        .background { halo(width: width) }
        // 動きを減らす設定では、動かさずにフェードで切りかえる
        .id(reduceMotion ? nearness : 0)
        .transition(.opacity)
        .position(
            x: size.width * (isDiving ? 0.5 : 0.66 - 0.16 * nearness),
            y: isDiving ? 372 : (isCompact ? 130 : 225)
        )
        .animation(
            isDiving ? .timingCurve(0.6, 0, 0.9, 0.4, duration: 1.15) : VoyageStyle.spring(reduced: false),
            value: isDiving
        )
        .animation(VoyageStyle.spring(reduced: reduceMotion), value: nearness)
    }

    @ViewBuilder
    private func halo(width: CGFloat) -> some View {
        if !reduceMotion {
            Circle()
                .fill(RadialGradient(
                    colors: [VoyageStyle.sea.opacity(0.7), .clear],
                    center: .center, startRadius: width * 0.3, endRadius: width * 0.75
                ))
                .frame(width: width * 1.5, height: width * 1.5)
                .keyframeAnimator(initialValue: HaloFrame(), trigger: haloCount) { content, frame in
                    content.opacity(frame.opacity).scaleEffect(frame.scale)
                } keyframes: { _ in
                    KeyframeTrack(\.opacity) {
                        LinearKeyframe(1, duration: 0.3)
                        LinearKeyframe(0, duration: 0.7)
                    }
                    KeyframeTrack(\.scale) {
                        MoveKeyframe(0.8)
                        LinearKeyframe(1.35, duration: 1, timingCurve: .easeOut)
                    }
                }
        }
    }

    private struct HaloFrame {
        var opacity = 0.0
        var scale = 1.0
    }
}

#if DEBUG
#Preview("惑星の拡大") {
    @Previewable @State var nearness = 0.0
    @Previewable @State var halo = 0

    VStack {
        Spacer()
        Slider(value: $nearness, in: 0...1, step: 0.1)
        Button("ふちが光る") { halo += 1 }
    }
    .padding(40)
    .background { PlanetSkyView(nearness: nearness, haloCount: halo) }
}
#endif
