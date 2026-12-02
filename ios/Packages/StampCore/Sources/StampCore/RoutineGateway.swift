import Foundation

/// update は timeOfDay が nil のときも必ず送る。
public protocol RoutineGateway: Sendable {
    func loadRoutines() async throws -> RoutineListData
    func create(familyId: UUID, values: RoutineValues, clientId: UUID) async throws -> RoutineItem
    func update(id: UUID, values: RoutineValues) async throws -> RoutineItem
    func archive(id: UUID) async throws
    func reorder(familyId: UUID, freq: RoutineFreq, ids: [UUID]) async throws
}
