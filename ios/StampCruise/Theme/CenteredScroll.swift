import SwiftUI

/// 中身を画面の中央に置き、はみ出すときはスクロールできるようにする。
/// 文字を最大にしても切れず、スクロールで全部に届く。
struct CenteredScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}
