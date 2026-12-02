import StampCore
import SwiftUI
import UIKit

/// 探検・発見・アクアリウムの色と文字（画面イメージ 12land〜20info）
enum ExploreStyle {
    static let sea = Color(red: 0.36, green: 0.85, blue: 0.96)
    static let gold = Color(red: 1, green: 0.79, blue: 0.33)
    static let lavender = Color(red: 0.74, green: 0.68, blue: 1)
    static let navy = Color(red: 0.027, green: 0.06, blue: 0.16)

    /// 全画面の大きい見出し
    static var largeTitle: Font {
        guard Theme.registerFonts() else { return .system(.largeTitle, design: .rounded, weight: .heavy) }
        return .custom(Theme.extraBoldFontName, size: 34, relativeTo: .largeTitle)
    }

    static func color(of rarity: Rarity) -> Color {
        switch rarity {
        case .common: sea
        case .rare: lavender
        case .superRare: gold
        }
    }
}

/// アセットカタログの絵。絵がまだ無いときは、代わりの記号（無ければ何も）を出す
struct ArtImage: View {
    let name: String
    var contentMode: ContentMode = .fit
    var fallbackSymbol: String?

    var body: some View {
        if let image = UIImage(named: name) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: contentMode)
        } else if let fallbackSymbol {
            Image(systemName: fallbackSymbol)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(.white.opacity(0.85))
                .padding(12)
        } else {
            Color.clear
        }
    }
}

/// 画面いっぱいの背景。絵が無いときはネイビーだけ
struct ArtBackground: View {
    let name: String
    /// 1 より大きいと、洞くつの入口を中心に拡大する
    var zoom: CGFloat = 1
    var zoomAnchor: UnitPoint = .center

    var body: some View {
        ExploreStyle.navy
            .overlay {
                ArtImage(name: name, contentMode: .fill)
                    .scaleEffect(zoom, anchor: zoomAnchor)
            }
            .clipped()
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 下に置く文字とボタンを読みやすくする、下から濃くなる影
struct BottomShade: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.45),
                .init(color: ExploreStyle.navy.opacity(0.75), location: 0.75),
                .init(color: ExploreStyle.navy, location: 1)
            ],
            startPoint: .top, endPoint: .bottom
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 金色の大きいボタン
struct GoldButton: View {
    let title: String
    var symbol: String?
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isBusy {
                    ProgressView().tint(ExploreStyle.navy)
                } else if let symbol {
                    Image(systemName: symbol).font(Theme.iconFont(.headline))
                }
                Text(title)
                    .font(Theme.font(.headline))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(ExploreStyle.navy)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.vertical, 4)
        }
        .buttonStyle(.glassProminent)
        .tint(ExploreStyle.gold)
        .disabled(isBusy)
    }
}

/// レア度。色だけで伝えず、星の数と文字を必ず出す
struct RarityLabel: View {
    let rarity: Rarity

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<rarity.stars, id: \.self) { _ in
                Image(systemName: "star.fill").font(Theme.iconFont(.headline))
            }
            Text(rarity.label).font(Theme.font(.headline))
        }
        .foregroundStyle(ExploreStyle.color(of: rarity))
        .accessibilityElement()
        .accessibilityLabel(rarity.label)
    }
}
