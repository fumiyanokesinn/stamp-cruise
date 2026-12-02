import StampCore
import SwiftUI

/// E1 の背景。バーが進むほど、洞くつの入口が近づく。ホーム全体の後ろに敷く
struct ExploreBackdrop: View {
    /// 0〜1
    let fraction: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 絵の中の洞くつの入口
    private static let cave = UnitPoint(x: 0.5, y: 0.3)

    @Environment(\.isHomeCompact) private var isCompact

    var body: some View {
        ArtBackground(name: "background-explore-path", zoom: 1 + 0.8 * fraction, zoomAnchor: Self.cave)
            // 動きを減らす設定では、大きさを切り替えるだけ
            .animation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.25), value: fraction)
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: isCompact ? 0.2 : 0.3),
                        .init(color: ExploreStyle.navy.opacity(0.93), location: isCompact ? 0.38 : 0.52),
                        .init(color: ExploreStyle.navy, location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
            .overlay { TopShade() }
            .accessibilityHidden(true)
    }
}

/// E1 ホーム上部（探検中）
struct ExploreHeader: View {
    let planetName: String
    let exploration: ExplorationState
    /// 未開封の発見があるとき true
    let canPeek: Bool
    var hammy = HammyPerch.Pose.sit
    var isThanking = false
    /// バーの場所が変わったとき（演出の光が向かう先）
    var onBarFrame: (CGRect) -> Void = { _ in }
    let peek: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HammyPerch(pose: hammy, isThanking: isThanking)
            titleRow
            bar
            Text(ExploreText.species(found: exploration.speciesFound, total: exploration.speciesTotal))
                .font(Theme.font(.subheadline))
                .accessibilityIdentifier("explore.species")
            if canPeek {
                GoldButton(title: ExploreText.peek, action: peek)
                    .accessibilityIdentifier("explore.peek")
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleRow: some View {
        // 大きい文字では横に並べると題が潰れるので、縦に並べる
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))

        return layout {
            Text(ExploreText.exploring(planetName))
                .font(Theme.font(.title2))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            Text(ExploreText.remaining(exploration.remaining))
                .font(Theme.font(.headline))
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
                // バーの読み上げと同じ中身なので、二重に読まない
                .accessibilityHidden(true)
                .accessibilityIdentifier("explore.remaining")
        }
        .largeTextPlate()
    }

    private var bar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                Capsule()
                    .fill(LinearGradient(
                        colors: [ExploreStyle.sea, ExploreStyle.gold], startPoint: .leading, endPoint: .trailing
                    ))
                    .frame(width: max(14, proxy.size.width * exploration.fraction))
                    .animation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.25), value: exploration.fraction)
            }
        }
        .frame(height: 14)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onBarFrame($0) }
        .accessibilityElement()
        .accessibilityLabel(ExploreText.remainingSpoken(exploration.remaining))
        .accessibilityIdentifier("explore.bar")
    }
}

#if DEBUG
#Preview("探検の始め") {
    ExploreHeader(planetName: "アクアリス星", exploration: ExplorePreview.start, canPeek: false) {}
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { ExploreBackdrop(fraction: ExplorePreview.start.fraction) }
}

#Preview("奥へ進んだ・未開封あり") {
    ExploreHeader(planetName: "アクアリス星", exploration: ExplorePreview.deeper, canPeek: true) {}
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { ExploreBackdrop(fraction: ExplorePreview.deeper.fraction) }
}

#Preview("大きい文字") {
    ScrollView {
        ExploreHeader(planetName: "アクアリス星", exploration: ExplorePreview.deeper, canPeek: true) {}
            .padding(20)
    }
    .background { ExploreBackdrop(fraction: ExplorePreview.deeper.fraction) }
    .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
