import SwiftUI

/// 見た目の定数（D-302・state/design-mood.md）。赤・警告の色は置かない（D-026）。
enum Theme {
    /// 深いネイビー → 群青。真っ黒にしない
    static let backgroundColors = [
        Color(red: 0.05, green: 0.10, blue: 0.29),
        Color(red: 0.08, green: 0.17, blue: 0.45),
        Color(red: 0.15, green: 0.14, blue: 0.42)
    ]
    static let cyan = Color(red: 0.36, green: 0.89, blue: 1.0)
    static let gold = Color(red: 0.97, green: 0.71, blue: 0.12)
    static let secondaryText = Color.white.opacity(0.85)

    static let panelTint = cyan.opacity(0.12)
    static let panelEdge = cyan.opacity(0.55)
    static let buttonTint = cyan.opacity(0.35)
    /// 行の下地。ガラスの上で白文字のコントラストを保つ
    static let rowFill = Color(red: 0.03, green: 0.08, blue: 0.24).opacity(0.55)
    static let chipFill = cyan.opacity(0.18)
}

extension View {
    /// シアンの tint と細い縁のガラスのパネル。
    func glassPanel(cornerRadius: CGFloat = 28) -> some View {
        glassEffect(.regular.tint(Theme.panelTint), in: .rect(cornerRadius: cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(Theme.panelEdge, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}
