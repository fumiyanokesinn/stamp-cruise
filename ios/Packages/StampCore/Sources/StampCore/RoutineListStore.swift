import Foundation
import Observation

public enum RoutineListPhase: Sendable, Equatable {
    case loading, loaded, offline
}

public struct RoutineRow: Identifiable, Sendable, Equatable {
    public let item: RoutineItem
    public let assigneeLabel: String
    public let timeLabel: String?
    public let isFinished: Bool
    public var id: UUID { item.id }
}

public struct RoutineSection: Identifiable, Sendable, Equatable {
    public let freq: RoutineFreq
    public let title: String
    public let items: [RoutineRow]
    public var id: RoutineFreq { freq }
}

@MainActor
@Observable
public final class RoutineListStore {
    public private(set) var phase: RoutineListPhase = .loading
    public private(set) var data: RoutineListData?
    public private(set) var sections: [RoutineSection] = []
    public private(set) var notice: String?
    public private(set) var isMoving = false
    private var isLoading = false
    private let gateway: any RoutineGateway

    public init(gateway: any RoutineGateway) { self.gateway = gateway }

    public func load() async { await reload() }

    public func reload() async {
        guard !isLoading, !isMoving else { return }
        await read()
    }

    private func read() async {
        isLoading = true
        defer { isLoading = false }
        if data == nil { phase = .loading }
        do {
            let result = try await gateway.loadRoutines()
            data = result
            let members = result.members.sorted {
                ($0.createdAt, $0.id.uuidString.lowercased()) < ($1.createdAt, $1.id.uuidString.lowercased())
            }
            sections = RoutineFreq.allCases.compactMap { freq in
                let items = result.routines.filter { $0.rule.freq == freq }.sorted {
                    ($0.sortOrder, $0.id.uuidString.lowercased()) < ($1.sortOrder, $1.id.uuidString.lowercased())
                }.map { item in
                    let assigned = Set(item.assigneeIds)
                    let everyone = !members.isEmpty && assigned == Set(members.map(\.id))
                    return RoutineRow(
                        item: item,
                        assigneeLabel: everyone ? RoutineText.everyone : members.filter {
                            assigned.contains($0.id)
                        }.map(\.displayName).joined(separator: "・"),
                        timeLabel: item.timeOfDay.map(RoutineText.timeLabel),
                        isFinished: RoutineSchedule.isFinished(item.rule, today: result.today)
                    )
                }
                return items.isEmpty ? nil : RoutineSection(
                    freq: freq, title: RoutineText.sectionTitle(freq, count: items.count), items: items
                )
            }
            phase = .loaded
            notice = nil
        } catch {
            if data == nil { phase = .offline }
            else { notice = HomeText.offline }
        }
    }

    /// SwiftUI の onMove と同じ、移動前の位置で from と to を受け取る。
    public func move(freq: RoutineFreq, from offsets: IndexSet, to destination: Int) async {
        guard !isMoving, !isLoading, let data,
              let index = sections.firstIndex(where: { $0.freq == freq }) else { return }
        let original = sections
        let section = sections[index]
        guard !offsets.isEmpty, offsets.allSatisfy({ section.items.indices.contains($0) }),
              (0...section.items.count).contains(destination) else { return }
        let moving = offsets.sorted().map { section.items[$0] }
        var items = section.items.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        let target = destination - offsets.filter { $0 < destination }.count
        items.insert(contentsOf: moving, at: target)
        guard items != section.items else { return }
        isMoving = true
        defer { isMoving = false }
        notice = nil
        sections[index] = RoutineSection(freq: freq, title: section.title, items: items)
        do {
            try await gateway.reorder(familyId: data.familyId, freq: freq, ids: items.map(\.id))
        } catch HomeGatewayError.server(code: "SC026") {
            await read()
            notice = RoutineText.reorderAgain
        } catch {
            sections = original
            notice = HomeText.offline
        }
    }
}
