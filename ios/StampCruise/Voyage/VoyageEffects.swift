import StampCore
import SwiftUI

extension View {
    /// 丸の場所を演出に知らせる
    func voyageMark(_ director: VoyageDirector, routineId: UUID) -> some View {
        onGeometryChange(for: CGPoint.self) { proxy in
            let frame = proxy.frame(in: .global)
            return CGPoint(x: frame.midX, y: frame.midY)
        } action: { director.setMark(routineId, $0) }
    }

    /// バーの場所を演出に知らせる。到着後は探検のバーに付ける
    func voyageBar(_ director: VoyageDirector) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { director.setBar($0) }
    }

    /// 大きい文字では見出しが明るい惑星や海に重なるので、濃い下地を敷く
    func largeTextPlate() -> some View {
        modifier(LargeTextPlate())
    }

    /// 場面 1〜4 の光と、到着の画面を重ねる。画面の一番外側（タブの外）に 1 つだけ付ける
    func voyageEffects(_ director: VoyageDirector) -> some View {
        modifier(VoyageEffects(director: director))
    }
}

private struct LargeTextPlate: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            content
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(VoyageStyle.navy.opacity(0.85), in: .rect(cornerRadius: 14))
        } else {
            content
        }
    }
}

private struct VoyageEffects: ViewModifier {
    let director: VoyageDirector

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            // ふだんの報告は操作を止めない。どこを押しても演出が飛ぶだけ
            .simultaneousGesture(TapGesture().onEnded { director.skip() })
            .accessibilityHidden(director.arrivalStage != nil)
            .overlay {
                if let constellation = director.constellation {
                    ConstellationView(constellation: constellation)
                        .transition(.opacity)
                }
            }
            .overlay {
                if let stage = director.arrivalStage, let voyage = director.voyage {
                    ArrivalCover(planetName: voyage.planetName, stage: stage) {
                        director.finishArrival()
                    } skip: {
                        director.skip()
                    }
                    .transition(.opacity)
                }
            }
            .overlay { LightLayer(field: director.light) }
            .overlay {
                Color.clear
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                        director.setScreen($0)
                    }
            }
            .animation(.easeInOut(duration: reduceMotion ? 0.25 : 0.4), value: director.arrivalStage == nil)
            .animation(.easeInOut(duration: 0.5), value: director.constellation == nil)
    }
}

/// 今日の星座。座標は画面全体（global）
private struct ConstellationView: View {
    let constellation: Constellation

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            ZStack(alignment: .topLeading) {
                Path { path in path.addLines(constellation.stars.map { shifted($0.point, origin) }) }
                    .trim(from: 0, to: constellation.isLinked ? 1 : 0)
                    .stroke(.white.opacity(0.6), lineWidth: 1.3)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: constellation.isLinked)
                ForEach(constellation.stars.indices, id: \.self) { index in
                    let star = constellation.stars[index]
                    Circle()
                        .fill(VoyageStyle.color(of: star.outcome))
                        .frame(width: 9, height: 9)
                        .shadow(color: VoyageStyle.color(of: star.outcome), radius: 6)
                        .opacity(star.isLit ? 1 : 0)
                        .animation(.easeOut(duration: 0.25), value: star.isLit)
                        .position(shifted(star.point, origin))
                }
                Text(VoyageText.constellation)
                    .font(Theme.font(.title3))
                    .foregroundStyle(.white)
                    .shadow(color: VoyageStyle.sea, radius: 10)
                    .shadow(color: VoyageStyle.gold.opacity(0.8), radius: 3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    // 明るい惑星に重なっても読める濃さ
                    .background(VoyageStyle.navy.opacity(0.85), in: .rect(cornerRadius: 14))
                    .frame(
                        width: proxy.size.width * 0.7,
                        height: max(0, constellation.bannerBottom - origin.y), alignment: .bottomLeading
                    )
                    .offset(x: proxy.size.width * 0.27)
                    .opacity(constellation.showsBanner ? 1 : 0)
                    .animation(.easeOut(duration: reduceMotion ? 0.2 : 1.1), value: constellation.showsBanner)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func shifted(_ point: CGPoint, _ origin: CGPoint) -> CGPoint {
        CGPoint(x: point.x - origin.x, y: point.y - origin.y)
    }
}

#if DEBUG
#Preview("場面 1〜3（全部報告）") { VoyageEffectsPreview(progress: 0) }
#Preview("場面 4（到着）") { VoyageEffectsPreview(progress: 8) }

struct VoyageEffectsPreview: View {
    @State private var model: VoyagePreview.Model

    init(progress: Int) {
        _model = State(initialValue: VoyagePreview.Model(progress: progress))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VoyageHeaderView(director: model.director)
                ReportNoticeView(notice: model.sender.notice)
                ForEach(Array(zip(model.ids, VoyagePreview.Model.titles)), id: \.0) { id, title in
                    HStack {
                        Text(title).font(Theme.font(.title3)).foregroundStyle(.white)
                        Spacer()
                        ReportButton(
                            routineId: id, title: title, sender: model.sender, director: model.director
                        )
                    }
                }
            }
            .padding(20)
        }
        .background { PlanetSkyView(nearness: model.director.nearness, haloCount: model.director.haloCount) }
        .preferredColorScheme(.dark)
        .voyageEffects(model.director)
    }
}
#endif
