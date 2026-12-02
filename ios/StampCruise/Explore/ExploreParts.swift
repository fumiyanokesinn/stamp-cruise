import StampCore
import SwiftUI
import UIKit

/// 探検・発見・アクアリウムの色と文字（画面イメージ 12land〜20info）
enum ExploreStyle {
    static let sea = Color(red: 0.36, green: 0.85, blue: 0.96)
    static let gold = Color(red: 1, green: 0.79, blue: 0.33)
    static let lavender = Color(red: 0.74, green: 0.68, blue: 1)
    static let navy = Color(red: 0.027, green: 0.06, blue: 0.16)

    /// 明るい海の上でも見分けられる、濃い金
    static let goldFlake = Color(red: 1, green: 0.66, blue: 0.05)

    /// 洞くつの奥の光。どの生き物でも同じ色
    static let caveLight = Color(red: 1, green: 0.93, blue: 0.67)
    /// 洞くつの絵の中の、光の場所
    static let caveLightPoint = UnitPoint(x: 0.53, y: 0.335)

    /// 種類が届いた後の、洞くつの奥の光
    static func light(of rarity: Rarity) -> Color {
        switch rarity {
        case .common: Color(red: 0.86, green: 0.96, blue: 1)
        case .rare: lavender
        case .superRare: gold
        }
    }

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

extension UnitPoint {
    func point(in size: CGSize) -> CGPoint {
        CGPoint(x: x * size.width, y: y * size.height)
    }
}

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

/// ゆっくり回る金色の光の筋
struct LightRays: View {
    let time: Double

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            for index in 0..<20 {
                var wedge = Path()
                wedge.move(to: center)
                wedge.addArc(
                    center: center, radius: size.width / 2,
                    startAngle: .degrees(Double(index) * 18), endAngle: .degrees(Double(index) * 18 + 9),
                    clockwise: false
                )
                wedge.closeSubpath()
                context.fill(wedge, with: .radialGradient(
                    Gradient(colors: [ExploreStyle.gold.opacity(0.3), .clear]),
                    center: center, startRadius: size.width * 0.04, endRadius: size.width * 0.45
                ))
            }
        }
        .rotationEffect(.degrees(time.truncatingRemainder(dividingBy: 360) * 12))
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

/// 明るい海の絵の上でも、時刻など端末の表示（白）を読めるようにする、上から濃くなる影
struct TopShade: View {
    var body: some View {
        GeometryReader { proxy in
            // 端末の表示の高さまで濃く、その下でぼかす
            // ナビゲーションの分は入れない
            let bar = min(62, proxy.safeAreaInsets.top)
            LinearGradient(
                stops: [
                    .init(color: ExploreStyle.navy.opacity(0.75), location: 0),
                    .init(color: ExploreStyle.navy.opacity(0.6), location: 0.4),
                    .init(color: ExploreStyle.navy.opacity(0.2), location: 0.75),
                    .init(color: ExploreStyle.navy.opacity(0), location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: bar * 2)
            .offset(y: -proxy.safeAreaInsets.top)
        }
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
    /// 星が順にともる間の大きさ。0〜1
    let stars: [Double]
    var text = 1.0
    /// 星の中心（画面全体の座標）。星から散る光の場所に使う
    var onStarMoved: (Int, CGPoint) -> Void = { _, _ in }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(stars.enumerated()), id: \.offset) { index, scale in
                Image(systemName: "star.fill")
                    .font(Theme.iconFont(.headline))
                    .scaleEffect(scale)
                    .onGeometryChange(for: CGPoint.self) { proxy in
                        proxy.frame(in: .global).center
                    } action: { onStarMoved(index, $0) }
            }
            Text(rarity.label)
                .font(Theme.font(.headline))
                .opacity(text)
        }
        .foregroundStyle(ExploreStyle.color(of: rarity))
        .accessibilityElement()
        .accessibilityLabel(rarity.label)
    }
}
