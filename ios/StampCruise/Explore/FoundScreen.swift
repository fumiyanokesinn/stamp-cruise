import StampCore
import SwiftUI

/// E3 発見
struct FoundScreen: View {
    let item: AquariumItem
    let seeAquarium: () -> Void
    let goHome: () -> Void
    var announce: @MainActor (String) -> Void = VoiceOver.announce

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    private var color: Color { ExploreStyle.color(of: item.rarity) }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .padding(24)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background {
            ZStack {
                ArtBackground(name: "background-aquaris")
                light
                BottomShade()
            }
        }
        .task(id: item.id) {
            withAnimation(reduceMotion ? .easeInOut(duration: 0.8) : .spring(duration: 0.7, bounce: 0.4)) {
                isShown = true
            }
            announce(ExploreText.foundSpoken(item))
        }
    }

    /// レア度の色の光
    private var light: some View {
        RadialGradient(
            colors: [color.opacity(0.55), .clear], center: UnitPoint(x: 0.5, y: 0.4),
            startRadius: 10, endRadius: 330
        )
        .opacity(isShown ? 1 : 0)
        .scaleEffect(isShown || reduceMotion ? 1 : 0.3, anchor: UnitPoint(x: 0.5, y: 0.4))
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var content: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            ArtImage(name: item.asset, fallbackSymbol: "fish.fill")
                .frame(height: 280)
                .shadow(color: .white.opacity(0.6), radius: 30)
                .opacity(isShown ? 1 : 0)
                // 動きを減らす設定では、拡大せず表示の切り替えだけ
                .scaleEffect(isShown || reduceMotion ? 1 : 0.6)
                .accessibilityElement()
                .accessibilityLabel(item.displayName)
                .accessibilityAddTraits(.isImage)
            Spacer(minLength: 0)
            RarityLabel(rarity: item.rarity)
            Text(item.displayName)
                .font(ExploreStyle.largeTitle)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("found.name")
            Text(ExploreText.meeting(nth: item.nth))
                .font(Theme.font(.body))
                .accessibilityIdentifier("found.meeting")
            GoldButton(title: ExploreText.seeAquarium, symbol: "fish.fill", action: seeAquarium)
                .accessibilityIdentifier("found.aquarium")
                .padding(.top, 10)
            Button(action: goHome) {
                Text(ExploreText.goHome)
                    .font(Theme.font(.headline))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("found.home")
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
    }
}

#if DEBUG
#Preview("ふつう・3 匹目") {
    FoundScreen(item: ExplorePreview.item(.fish, nth: 3), seeAquarium: {}, goHome: {})
}

#Preview("レア") {
    FoundScreen(item: ExplorePreview.item(.eel), seeAquarium: {}, goHome: {})
}

#Preview("超レア") {
    FoundScreen(item: ExplorePreview.item(.ray), seeAquarium: {}, goHome: {})
}

#Preview("大きい文字") {
    FoundScreen(item: ExplorePreview.item(.eel), seeAquarium: {}, goHome: {})
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
