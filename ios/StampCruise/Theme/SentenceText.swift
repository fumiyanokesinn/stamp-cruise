import SwiftUI

/// 語の途中で折り返さないよう「。」で改行して見せる。読み上げと label は元の文言のまま。
struct SentenceText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.replacingOccurrences(of: "。", with: "。\n"))
            .multilineTextAlignment(.center)
            .accessibilityLabel(text)
    }
}
