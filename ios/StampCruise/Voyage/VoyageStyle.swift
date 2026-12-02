import StampCore
import SwiftUI
import UIKit

/// 報告と航行の色と文字（画面イメージ 06first〜12land）
enum VoyageStyle {
    static let sea = Color(red: 0.36, green: 0.85, blue: 0.96)
    static let gold = Color(red: 1, green: 0.79, blue: 0.33)
    static let lavender = Color(red: 0.74, green: 0.68, blue: 1)
    static let navy = Color(red: 0.027, green: 0.06, blue: 0.16)

    /// 到着の画面の大きい見出し
    static var largeTitle: Font {
        guard Theme.registerFonts() else { return .system(.largeTitle, design: .rounded, weight: .heavy) }
        return .custom(Theme.extraBoldFontName, size: 30, relativeTo: .largeTitle)
    }

    static func color(of outcome: ReportOutcome) -> Color {
        switch outcome {
        case .done: gold
        case .notDone: lavender
        case .pending: .white.opacity(0.6)
        }
    }

    static func symbol(of outcome: ReportOutcome) -> String {
        switch outcome {
        case .done: "star.fill"
        case .notDone: "moon.fill"
        case .pending: "circle"
        }
    }

    static func spring(reduced: Bool) -> Animation {
        reduced ? .easeInOut(duration: 0.2) : .spring(duration: 0.9, bounce: 0.25)
    }
}

/// アセットカタログの絵。絵が無くても落ちず、fallback を出す
struct VoyageArt<Fallback: View>: View {
    let names: [String]
    var contentMode: ContentMode = .fit
    @ViewBuilder let fallback: Fallback

    var body: some View {
        if let image = names.lazy.compactMap({ UIImage(named: $0) }).first {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: contentMode)
        } else {
            fallback
        }
    }
}

extension VoyageArt where Fallback == Color {
    init(_ names: String..., contentMode: ContentMode = .fit) {
        self.init(names: names, contentMode: contentMode) { Color.clear }
    }
}

#if DEBUG
enum VoyagePreview {
    static func voyage(progress: Int, required: Int = 10) -> VoyageState {
        VoyageState(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID(),
            planetId: "aquaris", planetName: "アクアリス星",
            status: progress < required ? .traveling : .arrived,
            progress: progress, required: required, remaining: required - progress
        )
    }

    /// 返事をまねする。アプリでは E-064-ios が本物の ReportSender をつなぐ
    @MainActor
    @Observable
    final class Model {
        static let titles = ["水を飲む", "歯みがき", "ストレッチ", "日記を 1 行書く", "絵本を読む"]
        let ids = titles.map { _ in UUID() }
        let member = UUID()
        @ObservationIgnored private(set) var director: VoyageDirector!
        @ObservationIgnored private(set) var sender: ReportSender!
        private var reports: [UUID: ReportOutcome] = [:]
        private var credited: [UUID: Int] = [:]
        private var progress: Int
        private var moments: [VoyageMoment] = []
        private var celebrated = false

        init(progress: Int) {
            self.progress = progress
            director = VoyageDirector(ack: { [unowned self] id in self.moments.removeAll { $0.id == id } })
            sender = ReportSender(
                actions: ReportActions(
                    send: { [unowned self] report in
                        try await Task.sleep(for: .seconds(0.3))
                        return self.accept(report)
                    },
                    refresh: { [unowned self] in self.snapshot }
                ),
                onEvent: { [unowned self] in self.director.handle($0) }
            )
            sender.sync(snapshot)
            director.update(snapshot, routineIds: ids, isFresh: true)
        }

        private var snapshot: VoyageSnapshot {
            VoyageSnapshot(
                today: FamilyDay(isoDate: "2026-12-02")!,
                reports: reports.map { ReportItem(routineId: $0, memberId: member, outcome: $1) },
                voyage: voyage(progress: min(10, progress)),
                moments: moments
            )
        }

        private func accept(_ report: PendingReport) -> VoyageSnapshot {
            reports[report.routineId] = report.outcome == .pending ? nil : report.outcome
            let aim = switch report.outcome { case .done: 2; case .notDone: 1; case .pending: 0 }
            let before = credited[report.routineId] ?? 0
            credited[report.routineId] = max(before, aim)
            let old = progress
            progress += max(0, aim - before)
            if old < 10, progress >= 10 {
                moments.append(VoyageMoment(id: UUID(), kind: .arrived))
            } else if reports.count == ids.count, !celebrated {
                celebrated = true
                moments.append(VoyageMoment(id: UUID(), kind: .allReported))
            }
            return snapshot
        }
    }
}
#endif
