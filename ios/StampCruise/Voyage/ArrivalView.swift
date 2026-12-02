import StampCore
import SwiftUI

/// 到着の画面（12land）。stage までの部品を見せる
struct ArrivalView: View {
    let planetName: String
    var stage = ArrivalStage.button
    let start: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var isTitleFocused: Bool

    var body: some View {
        CenteredScroll {
            VStack(spacing: 12) {
                Spacer(minLength: 24)
                VoyageArt(names: ["hammy-cheer"]) { Color.clear }
                    .frame(height: 230)
                    .opacity(stage >= .hammy ? 1 : 0)
                    .offset(y: stage >= .hammy || reduceMotion ? 0 : -160)
                    .animation(reduceMotion ? nil : .timingCurve(0.15, 0.8, 0.3, 1, duration: 1.5), value: stage >= .hammy)
                    .accessibilityHidden(true)
                    .padding(.bottom, 56)
                Text(VoyageText.arrivalTitle(planetName))
                    .font(VoyageStyle.largeTitle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($isTitleFocused)
                    .modifier(Rise(isOn: stage >= .title))
                Text(VoyageText.arrivalMessage)
                    .font(Theme.font(.body))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .modifier(Rise(isOn: stage >= .message))
                Button(action: start) {
                    Text(VoyageText.startExploring)
                        .font(Theme.font(.headline))
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(VoyageStyle.navy)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .tint(VoyageStyle.gold)
                .padding(.top, 10)
                .modifier(Rise(isOn: stage >= .button))
                .disabled(stage < .button)
                .accessibilityIdentifier("voyage.startExploring")
            }
            .padding(24)
            .padding(.bottom, 32)
        }
        .foregroundStyle(.white)
        .background { background }
        .onChange(of: stage >= .title, initial: true) { _, shown in
            if shown { isTitleFocused = true }
        }
    }

    private var background: some View {
        VoyageStyle.navy
            .overlay {
                // 画面イメージと同じ「光る洞くつへの道」。無ければ洞くつの無い海
                VoyageArt(names: ["background-explore-path", "background-aquaris"], contentMode: .fill) {
                    LinearGradient(
                        colors: [VoyageStyle.sea, Theme.buttonFill], startPoint: .top, endPoint: .bottom
                    )
                }
            }
            .overlay {
                LinearGradient(colors: [.clear, VoyageStyle.navy.opacity(0.95)], startPoint: .center, endPoint: .bottom)
            }
            .clipped()
            .ignoresSafeArea()
            .overlay { TopShade() }
            .accessibilityHidden(true)
    }
}

private struct Rise: ViewModifier {
    let isOn: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isOn ? 1 : 0)
            .offset(y: isOn || reduceMotion ? 0 : 12)
            .animation(.easeOut(duration: reduceMotion ? 0.2 : 0.5), value: isOn)
            .accessibilityHidden(!isOn)
    }
}

/// 惑星に飛びこむ動き → 白い光 → 到着の画面。ホームの上に重ねる
struct ArrivalCover: View {
    let planetName: String
    let stage: ArrivalStage
    let start: () -> Void
    let skip: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDiving = false

    var body: some View {
        ZStack {
            if stage < .sea {
                PlanetSkyView(nearness: 1, isDiving: isDiving)
                    .onAppear { isDiving = true }
            } else {
                ArrivalView(planetName: planetName, stage: stage, start: start)
            }
            Color.white
                .ignoresSafeArea()
                .opacity(stage == .flash && !reduceMotion ? 1 : 0)
                .animation(.easeOut(duration: stage == .flash ? 0.22 : 0.7), value: stage == .flash)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .background(VoyageStyle.navy.ignoresSafeArea())
        .contentShape(.rect)
        .simultaneousGesture(TapGesture().onEnded { if stage < .button { skip() } })
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

#if DEBUG
#Preview("到着") { ArrivalView(planetName: "アクアリス星") {} }

#Preview("到着・大きい文字") {
    ArrivalView(planetName: "アクアリス星") {}
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
