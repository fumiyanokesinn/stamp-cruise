import SwiftUI

/// ネイビーのグラデーションと小さな星の点。星の位置は毎回同じ。
struct SpaceBackground: View {
    private static let starCount = 90

    var body: some View {
        LinearGradient(colors: Theme.backgroundColors, startPoint: .top, endPoint: .bottom)
            .overlay {
                Canvas { context, size in
                    for index in 0..<Self.starCount {
                        // 黄金比などの無理数の倍数の小数部で、偏りの少ない固定の配置にする
                        let left = Self.fraction(index, 0.618_033_988_7) * size.width
                        let top = Self.fraction(index, 0.754_877_666_2) * size.height
                        let radius = 0.5 + Self.fraction(index, 0.569_840_290_9) * 1.1
                        let opacity = 0.25 + Self.fraction(index, 0.414_213_562_3) * 0.5
                        let star = CGRect(x: left, y: top, width: radius * 2, height: radius * 2)
                        context.fill(Path(ellipseIn: star), with: .color(.white.opacity(opacity)))
                    }
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private static func fraction(_ index: Int, _ step: Double) -> Double {
        (Double(index + 1) * step).truncatingRemainder(dividingBy: 1)
    }
}
