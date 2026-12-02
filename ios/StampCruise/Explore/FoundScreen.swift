import StampCore
import SwiftUI

/// E3 発見。frame を渡すと、演出の途中の見た目になる（渡さなければ終わった後）
struct FoundScreen: View {
    let item: AquariumItem
    var frame: RevealFrame?
    /// 光の筋と、生き物のゆれの時刻。動きを減らす設定では 0 のまま
    var time = 0.0
    /// 生き物と星の中心（画面全体の座標）。光の粒の場所に使う
    var onCreatureMoved: (CGPoint) -> Void = { _ in }
    var onStarMoved: (Int, CGPoint) -> Void = { _, _ in }
    let seeAquarium: () -> Void
    let goHome: () -> Void

    private var color: Color { ExploreStyle.color(of: item.rarity) }
    private var current: RevealFrame { frame ?? .final(item.rarity) }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content(width: proxy.size.width)
                    .padding(24)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { backdrop }
        .opacity(current.result)
    }

    private var backdrop: some View {
        ZStack {
            ArtBackground(name: "background-aquaris")
            // レア度の色の光
            RadialGradient(
                colors: [color.opacity(0.55), .clear], center: UnitPoint(x: 0.5, y: 0.4),
                startRadius: 10, endRadius: 330
            )
            .opacity(current.lit)
            .ignoresSafeArea()
            if item.rarity == .superRare {
                GeometryReader { proxy in
                    LightRays(time: time)
                        .frame(width: proxy.size.width * 1.4, height: proxy.size.width * 1.4)
                        .position(x: proxy.size.width / 2, y: proxy.size.height * 0.4)
                }
                .ignoresSafeArea()
            }
            BottomShade()
            TopShade()
            // 影だけが見える間は、画面を暗くする
            Color.black.opacity(0.55 * (1 - current.lit)).ignoresSafeArea()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func content(width: CGFloat) -> some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            creature(width: width)
            Spacer(minLength: 0)
            RarityLabel(
                rarity: item.rarity, stars: current.stars, text: current.text, onStarMoved: onStarMoved
            )
            name.opacity(current.text)
            Text(ExploreText.meeting(nth: item.nth))
                .font(Theme.font(.body))
                .opacity(current.text)
                .accessibilityIdentifier("found.meeting")
            buttons
                .opacity(current.buttons)
                .disabled(current.buttons < 1)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
    }

    private func creature(width: CGFloat) -> some View {
        ArtImage(name: item.asset, fallbackSymbol: "fish.fill")
            .frame(height: 280)
            // 黒をかけると影になる
            .colorMultiply(Color(white: current.lit))
            .shadow(color: current.lit < 1 ? color : .white.opacity(0.6), radius: 30)
            .opacity(current.creature)
            .scaleEffect(current.creatureScale)
            .offset(x: width * current.creatureShift, y: 6 * sin(time * 2))
            .onGeometryChange(for: CGPoint.self) { proxy in
                proxy.frame(in: .global).center
            } action: { onCreatureMoved($0) }
            .accessibilityElement()
            .accessibilityLabel(item.displayName)
            .accessibilityAddTraits(.isImage)
    }

    private var name: some View {
        Text(item.displayName)
            .font(ExploreStyle.largeTitle)
            .fixedSize(horizontal: false, vertical: true)
            .overlay {
                // 超レアは、名前の上を金色が 1 回流れる
                if current.shine > 0, current.shine < 1 {
                    LinearGradient(
                        colors: [.clear, ExploreStyle.gold, .clear],
                        startPoint: UnitPoint(x: current.shine * 1.6 - 0.6, y: 0),
                        endPoint: UnitPoint(x: current.shine * 1.6, y: 0)
                    )
                    .mask { Text(item.displayName).font(ExploreStyle.largeTitle) }
                    .accessibilityHidden(true)
                }
            }
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("found.name")
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            GoldButton(title: ExploreText.seeAquarium, symbol: "fish.fill", action: seeAquarium)
                .accessibilityIdentifier("found.aquarium")
            Button(action: goHome) {
                Text(ExploreText.goHome)
                    .font(Theme.font(.headline))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("found.home")
        }
        .padding(.top, 10)
    }
}

#if DEBUG
#Preview("ふつう・3 匹目") {
    FoundScreen(item: ExplorePreview.item(.fish, nth: 3), seeAquarium: {}, goHome: {})
}

#Preview("レア") {
    FoundScreen(item: ExplorePreview.item(.eel), seeAquarium: {}, goHome: {})
}

#Preview("レアの影") {
    FoundScreen(
        item: ExplorePreview.item(.eel), frame: RevealTimeline(rarity: .rare).frame(at: 1.7),
        seeAquarium: {}, goHome: {}
    )
}

#Preview("超レア") {
    FoundScreen(item: ExplorePreview.item(.ray), seeAquarium: {}, goHome: {})
}

#Preview("大きい文字") {
    FoundScreen(item: ExplorePreview.item(.eel), seeAquarium: {}, goHome: {})
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
