import SwiftUI

extension EnvironmentValues {
    /// 背の低い iPhone（SE）。上半分の絵を縮めて、やることを 2 行以上見せる
    @Entry var isHomeCompact = false
}

extension View {
    /// 画面の高さから isHomeCompact を決めて、中の部品に渡す
    func homeCompact() -> some View {
        modifier(HomeCompact())
    }
}

private struct HomeCompact: ViewModifier {
    @State private var isCompact = false

    func body(content: Content) -> some View {
        content
            .environment(\.isHomeCompact, isCompact)
            .background {
                Color.clear
                    .onGeometryChange(for: Bool.self) { proxy in
                        // 端末の表示やタブの裏も入れた、画面全体の高さ
                        proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom < 740
                    } action: { isCompact = $0 }
            }
    }
}
