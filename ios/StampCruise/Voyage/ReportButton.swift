import StampCore
import SwiftUI

/// 丸の絵。できた = 星、できなかった = 月、まだ = 輪（色だけで区別しない）
struct ReportMark: View {
    let outcome: ReportOutcome

    var body: some View {
        ZStack {
            switch outcome {
            case .done, .notDone:
                let color = VoyageStyle.color(of: outcome)
                Circle()
                    .fill(color.gradient)
                    .shadow(color: color.opacity(0.6), radius: 8)
                Image(systemName: VoyageStyle.symbol(of: outcome))
                    .font(Theme.iconFont(size: 16, weight: .bold))
                    .foregroundStyle(VoyageStyle.navy)
            case .pending:
                Circle().strokeBorder(.white.opacity(0.5), lineWidth: 2)
            }
        }
        .frame(width: 34, height: 34)
    }
}

/// 自分のやることの丸。押すと標準のメニューが開く
struct ReportButton: View {
    /// 押せる大きさ。絵は画面イメージの大きさのまま
    static let side: CGFloat = 48

    let routineId: UUID
    let title: String
    let sender: ReportSender
    let director: VoyageDirector

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let outcome = sender.outcome(routineId: routineId)
        let isUnsettled = sender.isUnsettled(routineId: routineId)

        Menu {
            // Picker は今と同じ選択を押しても何も起きない。届いていない報告を押し直せるよう、Toggle にする
            ForEach(ReportOutcome.allCases, id: \.self) { choice in
                Toggle(isOn: Binding(get: { choice == outcome }, set: { _ in choose(choice) })) {
                    Label(VoyageText.outcome(choice), systemImage: VoyageStyle.symbol(of: choice))
                }
            }
        } label: {
            ReportMark(outcome: outcome)
                .opacity(isUnsettled ? 0.55 : 1)
                .animation(.easeOut(duration: 0.2), value: isUnsettled)
                .modifier(MarkPop(
                    count: director.litCount(routineId), outcome: outcome, isStill: reduceMotion
                ))
                .frame(width: Self.side, height: Self.side)
                .contentShape(.rect)
                .voyageMark(director, routineId: routineId)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityLabel(VoyageText.reportLabel(title))
        .accessibilityValue(VoyageText.reportValue(outcome, isSending: sender.isInFlight(routineId: routineId)))
        .accessibilityIdentifier("voyage.reportButton")
    }

    private func choose(_ outcome: ReportOutcome) {
        Task { await sender.choose(outcome, routineId: routineId) }
    }
}

/// 印が灯る動き。できたは少しはずみ、できなかったはふわっと灯る
private struct MarkPop: ViewModifier {
    let count: Int
    let outcome: ReportOutcome
    let isStill: Bool

    func body(content: Content) -> some View {
        if isStill {
            content
        } else {
            content.keyframeAnimator(initialValue: Frame(), trigger: count) { view, frame in
                view.scaleEffect(frame.scale).brightness(frame.brightness)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    MoveKeyframe(outcome == .done ? 0.7 : 0.82)
                    LinearKeyframe(
                        outcome == .done ? 1.12 : 1, duration: outcome == .done ? 0.31 : 0.8, timingCurve: .easeOut
                    )
                    LinearKeyframe(1, duration: 0.38, timingCurve: .easeInOut)
                }
                KeyframeTrack(\.brightness) {
                    MoveKeyframe(outcome == .done ? 0.5 : 0.15)
                    LinearKeyframe(0, duration: 0.7)
                }
            }
        }
    }

    private struct Frame {
        var scale = 1.0
        var brightness = 0.0
    }
}

/// 相手の行の右側。言葉と丸の絵。押せない
struct PartnerReportView: View {
    let outcome: ReportOutcome

    var body: some View {
        HStack(spacing: 8) {
            Text(VoyageText.outcome(outcome))
                .font(Theme.font(.subheadline))
                .foregroundStyle(VoyageStyle.color(of: outcome))
                .fixedSize(horizontal: false, vertical: true)
            ReportMark(outcome: outcome)
                .opacity(outcome == .pending ? 0 : 1)
                .frame(width: ReportButton.side, height: ReportButton.side)
        }
    }
}

/// 相手の行。大きい文字では、言葉と絵を名前の下に送る
struct PartnerReportRow: View {
    let title: String
    let outcome: ReportOutcome

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))

        layout {
            Text(title)
                .font(Theme.font(.title3))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            PartnerReportView(outcome: outcome)
        }
        .frame(minHeight: ReportButton.side)
        .accessibilityElement()
        .accessibilityLabel(VoyageText.partnerSpoken(title, outcome))
    }
}

/// 届いたか分からない報告があるときの短い案内。赤や警告の印は使わない
struct ReportNoticeView: View {
    let notice: String?

    var body: some View {
        if let notice {
            Text(notice)
                .font(Theme.font(.footnote))
                .foregroundStyle(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.noticeFill, in: .rect(cornerRadius: 12))
        }
    }
}

#if DEBUG
#Preview("丸と相手の行") {
    VStack(alignment: .leading, spacing: 12) {
        HStack { ForEach(ReportOutcome.allCases, id: \.self) { ReportMark(outcome: $0) } }
        PartnerReportRow(title: "白湯を飲む", outcome: .done)
        PartnerReportRow(title: "ヨガ", outcome: .notDone)
        PartnerReportRow(title: "早めに寝る", outcome: .pending)
        ReportNoticeView(notice: VoyageText.notDelivered)
    }
    .padding(20)
    .frame(maxHeight: .infinity)
    .background(VoyageStyle.navy)
}

#Preview("相手の行・大きい文字") {
    ScrollView { PartnerReportRow(title: "ストレッチ", outcome: .notDone).padding(20) }
        .background(VoyageStyle.navy)
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
