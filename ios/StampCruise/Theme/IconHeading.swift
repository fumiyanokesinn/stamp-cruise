import SwiftUI

/// 小さなアイコン + 短い見出し。文字が大きい設定（isAccessibilitySize）のときだけ、アイコンを文字の上に置く
/// （横に並べると文字の幅が狭くなり、語の途中で折り返す）。RoutineRowView の heading と同じ作り。
struct IconHeading<Icon: View, Title: View>: View {
    /// 文字の上に置いたときの揃え方
    var alignment: HorizontalAlignment = .leading
    @ViewBuilder let icon: Icon
    @ViewBuilder let title: Title

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: alignment, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))

        layout {
            icon
            title
        }
    }
}
