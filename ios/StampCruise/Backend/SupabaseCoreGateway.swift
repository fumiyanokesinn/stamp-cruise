import Foundation
import StampCore
import Supabase

/// StampCore の CoreGateway の Supabase 実装。RPC を呼ぶだけ。サインイン済みの client を受け取る
struct SupabaseCoreGateway: CoreGateway {
    let client: SupabaseClient

    func getCoreState() async throws -> CoreState {
        try await call { try client.rpc("get_core_state") }
    }

    func saveRoutine(routineId: UUID, cueId: UUID, title: String, clientId: UUID) async throws -> CoreState {
        try await call("save_routine", SaveRoutineParams(
            routineId: routineId, cueId: cueId, title: title, clientId: clientId
        ))
    }

    func archiveRoutine(routineId: UUID, clientId: UUID) async throws -> CoreState {
        try await call("archive_routine", ArchiveRoutineParams(routineId: routineId, clientId: clientId))
    }

    func saveCue(cueId: UUID, title: String, clientId: UUID) async throws -> CoreState {
        try await call("save_cue", SaveCueParams(cueId: cueId, title: title, clientId: clientId))
    }

    func reorderCues(cueIds: [UUID], clientId: UUID) async throws -> CoreState {
        try await call("reorder_cues", ReorderCuesParams(cueIds: cueIds, clientId: clientId))
    }

    func report(_ report: PendingReport) async throws -> CoreState {
        try await call("report", ReportParams(
            routineId: report.routineId, date: report.date.isoDate, outcome: report.outcome.rawValue,
            clientId: report.clientId
        ))
    }

    func openDiscovery(_ discoveryId: UUID, clientId: UUID) async throws -> CoreState {
        try await call("open_discovery", OpenDiscoveryParams(discoveryId: discoveryId, clientId: clientId))
    }

    func ackMoment(_ momentId: UUID, clientId: UUID) async throws -> CoreState {
        try await call("ack_moment", AckMomentParams(momentId: momentId, clientId: clientId))
    }

    /// 書き込み RPC を呼ぶ
    private func call(_ function: String, _ params: some Encodable & Sendable) async throws -> CoreState {
        try await call { try client.rpc(function, params: params) }
    }

    private func call(_ request: () throws -> PostgrestFilterBuilder) async throws -> CoreState {
        do {
            return try CoreState(jsonData: try await request().execute().data)
        } catch {
            throw Self.gatewayError(from: error)
        }
    }

    /// HTTP の応答があるエラーは server、それ以外（応答が無い・届かない）は transport
    static func gatewayError(from error: any Error) -> CoreGatewayError {
        switch SupabaseHomeGateway.gatewayError(from: error) {
        case .transport: .transport
        case .server(let code): .server(code: code)
        }
    }
}

// MARK: - RPC の引数

private struct SaveRoutineParams: Encodable {
    let routineId: UUID
    let cueId: UUID
    let title: String
    let clientId: UUID

    enum CodingKeys: String, CodingKey {
        case routineId = "p_routine_id"
        case cueId = "p_cue_id"
        case title = "p_title"
        case clientId = "p_client_id"
    }
}

private struct ArchiveRoutineParams: Encodable {
    let routineId: UUID
    let clientId: UUID

    enum CodingKeys: String, CodingKey {
        case routineId = "p_routine_id"
        case clientId = "p_client_id"
    }
}

private struct SaveCueParams: Encodable {
    let cueId: UUID
    let title: String
    let clientId: UUID

    enum CodingKeys: String, CodingKey {
        case cueId = "p_cue_id"
        case title = "p_title"
        case clientId = "p_client_id"
    }
}

private struct ReorderCuesParams: Encodable {
    let cueIds: [UUID]
    let clientId: UUID

    enum CodingKeys: String, CodingKey {
        case cueIds = "p_cue_ids"
        case clientId = "p_client_id"
    }
}

private struct ReportParams: Encodable {
    let routineId: UUID
    let date: String
    let outcome: String
    let clientId: UUID

    enum CodingKeys: String, CodingKey {
        case routineId = "p_routine_id"
        case date = "p_date"
        case outcome = "p_outcome"
        case clientId = "p_client_id"
    }
}

private struct OpenDiscoveryParams: Encodable {
    let discoveryId: UUID
    let clientId: UUID

    enum CodingKeys: String, CodingKey {
        case discoveryId = "p_discovery_id"
        case clientId = "p_client_id"
    }
}

private struct AckMomentParams: Encodable {
    let momentId: UUID
    let clientId: UUID

    enum CodingKeys: String, CodingKey {
        case momentId = "p_moment_id"
        case clientId = "p_client_id"
    }
}
