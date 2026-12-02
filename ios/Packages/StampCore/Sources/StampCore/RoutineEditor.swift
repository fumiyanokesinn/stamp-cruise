import Foundation
import Observation

/// やることを登録・直すシート 1 枚ぶんの状態。
/// save と archive は、シートを閉じてよいときに true を返す
@MainActor
@Observable
public final class RoutineEditor {
    public let routineId: UUID
    /// 直す前のやること。登録のときは nil
    public let original: Routine?
    public var title: String
    public var cueId: UUID?
    public private(set) var isSaving = false
    public private(set) var message: String?

    private struct SaveRequest: Equatable, Sendable {
        let cueId: UUID
        let title: String
    }

    private let store: CoreStore
    private let saveTicket = WriteTicket<SaveRequest>()
    private let archiveTicket = WriteTicket<UUID>()

    /// やることを登録。きっかけは「朝ごはんのあと」、無ければ並びの 1 番目
    public init(store: CoreStore) {
        self.store = store
        routineId = store.makeId()
        original = nil
        title = ""
        let cues = store.state.map { $0.cues(for: $0.me) } ?? []
        cueId = (cues.first { $0.standardKey == .breakfast } ?? cues.first)?.id
    }

    /// やることを直す
    public init(store: CoreStore, editing routine: Routine) {
        self.store = store
        routineId = routine.id
        original = routine
        title = routine.title
        cueId = routine.cueId
    }

    /// 今のきっかけ
    public var cue: Cue? { store.state?.cues.first { $0.id == cueId } }

    public var canSave: Bool { !trimmedTitle.isEmpty && cueId != nil && !isSaving }

    /// 確かめの 1 行。例「朝ごはんのあとに、歯みがき」。名前が空なら nil
    public var sentence: String? {
        guard let cue, !trimmedTitle.isEmpty else { return nil }
        return CoreText.sentence(cue: cue.title, routine: trimmedTitle)
    }

    /// 入力らんの下の候補。直すときは出さない
    public var suggestions: [String] { original == nil ? CoreText.routineSuggestions : [] }

    public func save() async -> Bool {
        guard canSave, let cueId else { return false }
        let request = SaveRequest(cueId: cueId, title: trimmedTitle)
        // 前の保存が届いたか分からない間は、元の値に戻したときも送る
        if let original, !saveTicket.isPending,
           original.cueId == request.cueId, original.title == request.title {
            return true
        }
        return await run { [store, saveTicket, routineId] () async throws(CoreGatewayError) in
            try await store.write(request, ticket: saveTicket) { gateway, clientId in
                try await gateway.saveRoutine(
                    routineId: routineId, cueId: request.cueId, title: request.title, clientId: clientId
                )
            }
        }
    }

    /// このやることを消す
    public func archive() async -> Bool {
        guard original != nil, !isSaving else { return false }
        return await run { [store, archiveTicket, routineId] () async throws(CoreGatewayError) in
            try await store.write(routineId, ticket: archiveTicket) { gateway, clientId in
                try await gateway.archiveRoutine(routineId: routineId, clientId: clientId)
            }
        }
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func run(_ operation: () async throws(CoreGatewayError) -> Void) async -> Bool {
        isSaving = true
        defer { isSaving = false }
        message = nil
        do {
            try await operation()
            return true
        } catch {
            if error.needsRefresh { await store.refresh() }
            // もう消されていたら、シートを閉じてホームで知らせる
            if error.code == CoreErrorCode.routineArchived {
                store.notice = error.message
                return true
            }
            message = error.message
            return false
        }
    }
}
