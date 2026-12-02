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
    /// 光への近さ。0〜1
    var approach = 0.0
    /// 種類が届いた後の、洞くつの側の演出
    var reveal: RevealFrame?
    /// 光の色。種類が届くまでは、どの生き物でも同じ
    var lightColor = ExploreStyle.caveLight
    /// 光の筋を回す時刻
    var time = 0.0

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
        // 近づく間は文とボタンを消す。動きを減らす設定では近づかないので、残してくるくるを出す
        .opacity(approach > 0 ? max(0, 1 - approach * 6) : 1)
        .animation(nil, value: approach)
        .contentShape(.rect)
        .simultaneousGesture(swipeDown)
        .background { backdrop }
        .accessibilityAction(.escape, closeIfAllowed)
        .onChange(of: status) { _, new in
            switch new {
            case .opening: announce(ExploreText.opening)
            case .retry: announce(ExploreText.retry)
            case .waiting: break
            }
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

    private var backdrop: some View {
        ZStack {
            ArtBackground(
                name: "background-explore-cave", zoom: 1 + 1.3 * approach, zoomAnchor: ExploreStyle.caveLightPoint
            )
            idleGlow
            ExploreStyle.navy.opacity(reveal?.dim ?? 0).ignoresSafeArea()
            lights
            BottomShade().opacity(1 - approach)
            TopShade()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 洞くつの奥の光のゆらぎ。動きを減らす設定では止める
    private var idleGlow: some View {
        GeometryReader { proxy in
            RadialGradient(
                colors: [ExploreStyle.gold.opacity(0.55), .clear], center: .center,
                startRadius: 4, endRadius: proxy.size.width * 0.42
            )
            .frame(width: proxy.size.width, height: proxy.size.width)
            .phaseAnimator([false, true]) { view, bright in
                view
                    .opacity(bright && !reduceMotion ? 1 : 0.5)
                    .scaleEffect(bright && !reduceMotion ? 1.12 : 1)
            } animation: { _ in
                reduceMotion ? nil : .easeInOut(duration: 1.4)
            }
            .position(ExploreStyle.caveLightPoint.point(in: proxy.size))
        }
        .ignoresSafeArea()
    }

    /// 近づくほど大きくなる光・輪・光の筋
    private var lights: some View {
        GeometryReader { proxy in
            let side = proxy.size.width * 0.47
            let center = ExploreStyle.caveLightPoint.point(in: proxy.size)
            ZStack {
                LightRays(time: time)
                    .frame(width: proxy.size.width * 1.4, height: proxy.size.width * 1.4)
                    .opacity(reveal?.rays ?? 0)
                    .position(center)
                RadialGradient(
                    colors: [lightColor.opacity(0.95), .clear], center: .center, startRadius: 0, endRadius: side * 0.5
                )
                .frame(width: side, height: side)
                .scaleEffect((0.6 + 2.6 * approach) * (1 + 0.25 * (reveal?.beat ?? 0)))
                .brightness(0.2 * (reveal?.beat ?? 0))
                .opacity(min(1, approach * 4))
                .blendMode(.screen)
                .position(center)
                ForEach(Array((reveal?.rings ?? []).enumerated()), id: \.offset) { _, progress in
                    Circle()
                        .strokeBorder(lightColor, lineWidth: 2)
                        .frame(width: 60, height: 60)
                        .scaleEffect(0.6 + 2.8 * progress)
                        .opacity(progress > 0 ? 0.9 * (1 - progress) : 0)
                        .position(center)
                }
            }
        }
        .ignoresSafeArea()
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

#Preview("送信中（近づいている）") {
    CaveScreen(status: .opening, peek: {}, close: {}, approach: 0.5)
}

#Preview("送信中（動きを減らす設定）") {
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
