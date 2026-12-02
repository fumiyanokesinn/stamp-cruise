import Foundation
import Observation

/// きっかけを選ぶ・並べる・作る画面の状態
@MainActor
@Observable
public final class CuePicker {
    public enum MakeResult: Sendable, Equatable {
        /// 名前が空なので何もしない
        case nothing
        /// 新しく作ったか、同じ名前の前からあるものを選んだ
        case selected(Cue)
        /// 作れなかった。文は message
        case failed
    }

    public var selectedId: UUID?
    public private(set) var isSending = false
    public private(set) var message: String?

    private struct MakeRequest: Equatable, Sendable {
        let cueId: UUID
        let title: String
    }

    private let store: CoreStore
    private let makeTicket = WriteTicket<MakeRequest>()
    private let orderTicket = WriteTicket<[UUID]>()
    /// 返事が無かった「作る」。同じ名前のやり直しで、同じ id を使う
    private var pendingMake: MakeRequest?
    /// 返事を待つ間だけ使う、動かした後の並び
    private var draftOrder: [UUID]?

    public init(store: CoreStore, selectedId: UUID?) {
        self.store = store
        self.selectedId = selectedId
    }

    /// 自分のきっかけ全部
    public var cues: [Cue] {
        let saved = savedCues
        guard let draftOrder, Set(draftOrder) == Set(saved.map(\.id)) else { return saved }
        return draftOrder.compactMap { id in saved.first { $0.id == id } }
    }

    public func select(_ id: UUID) {
        selectedId = id
    }

    // MARK: 作る

    public func make(_ title: String) async -> MakeResult {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .nothing }
        guard !isSending else { return .failed }
        message = nil
        if let existing = selectCue(named: name) { return .selected(existing) }

        let retry = pendingMake.flatMap { $0.title == name ? $0 : nil }
        let request = retry ?? MakeRequest(cueId: store.makeId(), title: name)
        pendingMake = request
        isSending = true
        defer { isSending = false }
        do {
            try await store.write(request, ticket: makeTicket) { gateway, clientId in
                try await gateway.saveCue(cueId: request.cueId, title: request.title, clientId: clientId)
            }
            pendingMake = nil
            selectedId = request.cueId
            guard let cue = savedCues.first(where: { $0.id == request.cueId }) else { return .failed }
            return .selected(cue)
        } catch {
            if error != .transport { pendingMake = nil }
            if error.needsRefresh { await store.refresh() }
            if error.code == CoreErrorCode.duplicateCue, let existing = selectCue(named: name) {
                return .selected(existing)
            }
            message = error.message
            return .failed
        }
    }

    // MARK: 並べる

    /// 数え方は SwiftUI の onMove と同じ（destination は動かす前の並びでの位置）
    public func move(from source: IndexSet, to destination: Int) async {
        guard !isSending else { return }
        let current = cues.map(\.id)
        let moved = source.filter(current.indices.contains).map { current[$0] }
        let split = min(max(destination, 0), current.count)
        let order = current[..<split].filter { !moved.contains($0) } + moved
            + current[split...].filter { !moved.contains($0) }
        guard order != current else { return }

        message = nil
        draftOrder = order
        isSending = true
        defer {
            // 成功したら保存した並び、失敗したら元の並びが出る
            draftOrder = nil
            isSending = false
        }
        do {
            try await store.write(order, ticket: orderTicket) { gateway, clientId in
                try await gateway.reorderCues(cueIds: order, clientId: clientId)
            }
        } catch {
            if error.needsRefresh { await store.refresh() }
            message = error.message
        }
    }

    /// 読み上げの「上へ」
    public func moveUp(_ id: UUID) async {
        guard let index = cues.firstIndex(where: { $0.id == id }), index > 0 else { return }
        await move(from: IndexSet(integer: index), to: index - 1)
    }

    /// 読み上げの「下へ」
    public func moveDown(_ id: UUID) async {
        guard let index = cues.firstIndex(where: { $0.id == id }), index < cues.count - 1 else { return }
        await move(from: IndexSet(integer: index), to: index + 2)
    }

    private var savedCues: [Cue] {
        store.state.map { $0.cues(for: $0.me) } ?? []
    }

    private func selectCue(named name: String) -> Cue? {
        guard let cue = savedCues.first(where: { $0.title == name }) else { return nil }
        selectedId = cue.id
        return cue
    }
}
