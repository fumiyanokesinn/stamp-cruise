import StampCore
import SwiftUI

/// ホームの上半分: ハミー、見出し、「あと N」、バー
struct VoyageHeaderView: View {
    let director: VoyageDirector

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let voyage = director.voyage {
            VStack(alignment: .leading, spacing: 10) {
                HammyPerch(pose: director.hammy, isThanking: director.isThanking)
                titleRow(voyage)
                bar(voyage)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func titleRow(_ voyage: VoyageState) -> some View {
        // 大きい文字では横に並べると見出しが潰れるので、縦に並べる
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        let remaining = max(0, voyage.required - director.progress)

        return layout {
            Text(VoyageText.heading(voyage.planetName))
                .font(Theme.font(.title2))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            Text(director.isBarFull ? VoyageText.arrivedLabel : VoyageText.remaining(remaining))
                .font(Theme.font(.headline))
                .monospacedDigit()
                .foregroundStyle(director.isBarFull ? VoyageStyle.gold : .white)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : .snappy, value: remaining)
                // バーの読み上げと同じ中身なので、二重に読まない
                .accessibilityHidden(true)
        }
        .largeTextPlate()
    }

    private func bar(_ voyage: VoyageState) -> some View {
        let nearness = VoyageState.nearness(progress: director.progress, required: voyage.required)
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                Capsule()
                    .fill(LinearGradient(
                        colors: [VoyageStyle.sea, VoyageStyle.gold], startPoint: .leading, endPoint: .trailing
                    ))
                    .overlay { BarSweep(isOn: director.isBarFull && !reduceMotion) }
                    .clipShape(.capsule)
                    // 0 のときも、左はしに小さな点を見せる
                    .frame(width: max(14, proxy.size.width * nearness))
                    .shadow(color: VoyageStyle.gold.opacity(0.7), radius: 8)
                    .animation(
                        reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.3),
                        value: nearness
                    )
            }
        }
        .frame(height: 14)
        .voyageBar(director)
        .accessibilityElement()
        .accessibilityLabel(VoyageText.barLabel(voyage.planetName))
        .accessibilityValue(VoyageText.barValue(
            remaining: max(0, voyage.required - director.progress),
            required: voyage.required, progress: director.progress
        ))
        .accessibilityIdentifier("voyage.bar")
    }
}

/// バーがいっぱいになったときに走る光
private struct BarSweep: View {
    let isOn: Bool

    var body: some View {
        if isOn {
            GeometryReader { proxy in
                LinearGradient(colors: [.clear, .white.opacity(0.9), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 74)
                    .phaseAnimator([false, true]) { content, moved in
                        content.offset(x: moved ? proxy.size.width : -90)
                    } animation: { moved in
                        moved ? .easeIn(duration: 0.7) : nil
                    }
            }
            .allowsHitTesting(false)
        }
    }
}

/// ホームの左下のハミー。うなずく・ばんざい・お礼を言う
struct HammyPerch: View {
    enum Pose: String {
        case sit = "hammy-sit-tablet"
        case nod = "hammy-nod"
        case cheer = "hammy-cheer"
    }

    let pose: Pose
    let isThanking: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isHomeCompact) private var isCompact

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            VoyageArt(names: [pose.rawValue, Pose.sit.rawValue]) { Color.clear }
                .frame(width: 82, height: 96)
            Text(VoyageText.thanks)
                .font(Theme.font(.subheadline))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                // 明るい惑星に重なっても読める濃さ
                .background(VoyageStyle.navy.opacity(0.85), in: .rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.3)) }
                .opacity(isThanking ? 1 : 0)
                .offset(y: isThanking || reduceMotion ? 0 : 5)
                .animation(.easeOut(duration: 0.4), value: isThanking)
        }
        .frame(maxWidth: .infinity, minHeight: isCompact ? 108 : 208, alignment: .bottomLeading)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: pose)
        // かざりなので読ませない
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("見出しとバー") {
    let model = VoyagePreview.Model(progress: 4)
    VoyageHeaderView(director: model.director)
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { PlanetSkyView(nearness: 0.4) }
}

#Preview("見出しとバー・大きい文字") {
    let model = VoyagePreview.Model(progress: 0)
    ScrollView { VoyageHeaderView(director: model.director).padding(20) }
        .background { PlanetSkyView(nearness: 0) }
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
