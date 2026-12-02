import StampCore
import SwiftUI

/// E5 生き物のカード。押すと閉じる（大きい文字で生き物が隠れても閉じられるように）
struct CreatureCard: View {
    let item: AquariumItem
    let finder: String?
    let close: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .glassEffect(in: .rect(cornerRadius: 24))
        .contentShape(.rect(cornerRadius: 24))
        .onTapGesture(perform: close)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("カードを閉じる")
        .accessibilityAction(.default, close)
        .accessibilityAction(.escape, close)
        .accessibilityIdentifier("aquarium.card")
    }

    private var content: some View {
        // 大きい文字では横に並べると文が潰れるので、縦に並べる
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 14))

        return layout {
            ArtImage(name: item.asset, fallbackSymbol: "fish.fill")
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayName)
                    .font(Theme.font(.title3))
                Text(item.description)
                    .font(Theme.font(.subheadline))
                Text(ExploreText.arrival(rarity: item.rarity, finder: finder))
                    .font(Theme.font(.footnote))
                    .foregroundStyle(ExploreStyle.gold)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.white)
        .padding(14)
    }
}

#if DEBUG
#Preview("カード") {
    CreatureCard(item: ExplorePreview.item(.jellyfish), finder: "ママ") {}
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .background { ArtBackground(name: "background-aquaris") }
}

#Preview("大きい文字") {
    CreatureCard(item: ExplorePreview.item(.jellyfish), finder: "ママ") {}
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .background { ArtBackground(name: "background-aquaris") }
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
