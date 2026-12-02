import StampCore
import SwiftUI

/// E2 洞くつ。どの生き物でも同じ絵・同じ色・同じ動きにする（のぞく前に種類が分からないように）
struct CaveScreen: View {
    enum Status {
        case waiting, opening, retry
    }

    let status: Status
    let peek: () -> Void
    /// 下にスワイプ。送信中は呼ばない
    let close: () -> Void
    var announce: @MainActor (String) -> Void = VoiceOver.announce

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAtTop = true
    /// スワイプを始めたとき、文が一番上だったか（大きい文字のスクロールと取り違えない）
    @State private var dragStartedAtTop: Bool?

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .padding(24)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .bottom)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top <= 1
            } action: { _, atTop in
                isAtTop = atTop
            }
        }
        .contentShape(.rect)
        .simultaneousGesture(swipeDown)
        .background {
            ZStack {
                ArtBackground(name: "background-explore-cave")
                glow
                BottomShade()
            }
        }
        .accessibilityAction(.escape, closeIfAllowed)
        .onChange(of: status) { _, new in
            if new == .retry { announce(ExploreText.retry) }
        }
    }

    private var content: some View {
        VStack(spacing: 12) {
            Text(ExploreText.caveTitle)
                .font(ExploreStyle.largeTitle)
                .accessibilityLabel(ExploreText.caveTitleSpoken)
                .accessibilityAddTraits(.isHeader)
            Text(ExploreText.caveMessage)
                .font(Theme.font(.body))
            if status == .retry {
                SentenceText(ExploreText.retry)
                    .font(Theme.font(.body))
                    .padding(12)
                    .background(Theme.noticeFill, in: .rect(cornerRadius: 16))
                    .accessibilityIdentifier("cave.retry")
            }
            GoldButton(title: ExploreText.peek, isBusy: status == .opening, action: peek)
                .accessibilityValue(status == .opening ? ExploreText.opening : "")
                .accessibilityIdentifier("cave.peek")
                .padding(.top, 10)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
    }

    /// 洞くつの奥の光のゆらぎ。動きを減らす設定では、大きさを変えず、ゆっくり明るさだけ変える
    private var glow: some View {
        GeometryReader { proxy in
            RadialGradient(
                colors: [ExploreStyle.gold.opacity(0.55), .clear], center: .center,
                startRadius: 4, endRadius: proxy.size.width * 0.42
            )
            .frame(width: proxy.size.width, height: proxy.size.width)
            .phaseAnimator([false, true]) { view, bright in
                view
                    .opacity(bright ? 1 : 0.4)
                    .scaleEffect(bright && !reduceMotion ? 1.12 : 1)
            } animation: { _ in
                .easeInOut(duration: reduceMotion ? 3 : 1.4)
            }
            .position(x: proxy.size.width * 0.53, y: proxy.size.height * 0.335)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var swipeDown: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { _ in
                if dragStartedAtTop == nil { dragStartedAtTop = isAtTop }
            }
            .onEnded { value in
                let fromTop = dragStartedAtTop == true
                dragStartedAtTop = nil
                let move = value.translation
                if fromTop, move.height > 110, move.height > abs(move.width) * 1.5 {
                    closeIfAllowed()
                }
            }
    }

    private func closeIfAllowed() {
        if status != .opening { close() }
    }
}

#if DEBUG
#Preview("洞くつ") {
    CaveScreen(status: .waiting, peek: {}, close: {})
}

#Preview("送信中") {
    CaveScreen(status: .opening, peek: {}, close: {})
}

#Preview("つながらない") {
    CaveScreen(status: .retry, peek: {}, close: {})
}

#Preview("大きい文字") {
    CaveScreen(status: .retry, peek: {}, close: {})
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
