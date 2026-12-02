import StampCore
import SwiftUI

/// E4 アクアリウムと E5 生き物のカード
struct AquariumScreen: View {
    /// まだ一度も取れていないときは nil（背景とくるくるだけ出す）
    let aquarium: AquariumState?
    /// メンバーの id から表示名（「ママの報告で届いた」）
    let memberName: (UUID) -> String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedId: UUID?
    @AccessibilityFocusState private var isCardFocused: Bool

    private var shown: AquariumState { aquarium ?? AquariumState(items: [], groups: []) }
    private var selected: AquariumItem? { selectedId.flatMap(shown.item) }

    var body: some View {
        ZStack {
            ArtBackground(name: "background-aquaris")
                .overlay { TopShade() }
            tank
            if let aquarium {
                if aquarium.items.isEmpty { AquariumEmptyView() }
            } else {
                ProgressView()
                    .controlSize(.large)
                    .tint(ExploreStyle.sea)
                    .accessibilityIdentifier("aquarium.loading")
            }
        }
        .safeAreaInset(edge: .top, alignment: .leading) { heading }
        .safeAreaInset(edge: .bottom) { card }
        .foregroundStyle(.white)
    }

    private var tank: some View {
        AquariumTank(aquarium: shown) { select($0) }
            .accessibilityElement(children: .ignore)
            // 泳ぐ絵は押しにくいので、読み上げには種類ごとの並びを出す
            .accessibilityChildren {
                VStack {
                    ForEach(shown.groups) { group in
                        Button(ExploreText.groupSpoken(group)) {
                            guard let newest = shown.swimming(in: group).last else { return }
                            select(newest)
                            isCardFocused = selectedId != nil
                        }
                    }
                }
            }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ExploreText.aquariumTitle)
                .font(Theme.font(.headline))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(in: .rect(cornerRadius: 22))
                .accessibilityAddTraits(.isHeader)
            ForEach(shown.groups.filter { $0.hiddenCount > 0 }) { group in
                Text(ExploreText.hidden(group))
                    .font(Theme.font(.footnote))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(Theme.rowFill, in: .capsule)
                    // 読み上げには、種類ごとの並びに数を入れてある
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var card: some View {
        if let selected {
            CreatureCard(item: selected, finder: memberName(selected.foundBy)) { select(selected) }
                .accessibilityFocused($isCardFocused)
                .padding(16)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// 同じ生き物をもう一度押すと閉じる
    private func select(_ item: AquariumItem) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.4) : .snappy) {
            selectedId = selectedId == item.id ? nil : item.id
        }
    }
}

/// 空の表示
private struct AquariumEmptyView: View {
    var body: some View {
        CenteredScroll {
            VStack(spacing: 10) {
                ArtImage(name: "hammy-watch-tank")
                    .frame(height: 170)
                    .accessibilityHidden(true)
                Text(ExploreText.emptyTitle)
                    .font(Theme.font(.title2))
                    .accessibilityAddTraits(.isHeader)
                Text(ExploreText.emptyMessage)
                    .font(Theme.font(.body))
            }
            .multilineTextAlignment(.center)
            .shadow(color: ExploreStyle.navy.opacity(0.6), radius: 6)
            .padding(24)
        }
        .accessibilityIdentifier("aquarium.empty")
    }
}

#if DEBUG
#Preview("空") {
    AquariumScreen(aquarium: AquariumState(items: [], groups: []), memberName: ExplorePreview.name)
}

#Preview("1 匹") {
    AquariumScreen(aquarium: ExplorePreview.one, memberName: ExplorePreview.name)
}

#Preview("5 種") {
    AquariumScreen(aquarium: ExplorePreview.five, memberName: ExplorePreview.name)
}

#Preview("4 匹以上の種類がある") {
    AquariumScreen(aquarium: ExplorePreview.many, memberName: ExplorePreview.name)
}

#Preview("読み込み中") {
    AquariumScreen(aquarium: nil, memberName: ExplorePreview.name)
}

#Preview("大きい文字") {
    AquariumScreen(aquarium: ExplorePreview.many, memberName: ExplorePreview.name)
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
