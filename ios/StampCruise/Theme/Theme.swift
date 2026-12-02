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

    /// パネル全体に敷くシアン。白文字が読める濃さにする
    static let panelTint = Color(red: 0.0, green: 0.55, blue: 0.72).opacity(0.45)
    static let panelEdge = cyan.opacity(0.55)
    /// 白文字を載せる濃いシアン
    static let buttonFill = Color(red: 0.0, green: 0.42, blue: 0.57)
    static let noticeFill = Color(red: 0.03, green: 0.16, blue: 0.34)
    /// 行の下地。ガラスの上で白文字のコントラストを保つ
    static let rowFill = Color(red: 0.03, green: 0.08, blue: 0.24).opacity(0.55)
    /// 選択のカードの塗り。ガラスの上で白文字のコントラストを保つ濃いネイビー
    static let choiceFill = Color(red: 0.03, green: 0.09, blue: 0.26)
    static let chipFill = cyan.opacity(0.18)
}

extension View {
    /// シアンの tint と細い縁のガラスのパネル。
    func glassPanel(cornerRadius: CGFloat = 28) -> some View {
        background(Theme.panelTint, in: .rect(cornerRadius: cornerRadius))
            .glassEffect(.regular.tint(Theme.panelTint), in: .rect(cornerRadius: cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(Theme.panelEdge, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}
