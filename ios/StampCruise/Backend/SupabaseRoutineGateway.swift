import Foundation
import StampCore
import Supabase

/// StampCore の RoutineGateway の Supabase 実装（D-204・D-310）。サインイン済みの client を受け取る。
struct SupabaseRoutineGateway: RoutineGateway {
    let client: SupabaseClient

    func loadRoutines() async throws -> RoutineListData {
        do {
            return try await fetchRoutines()
        } catch {
            throw SupabaseHomeGateway.gatewayError(from: error)
        }
    }

    func create(familyId: UUID, values: RoutineValues, clientId: UUID) async throws -> RoutineItem {
        do {
            let result: RoutineResult = try await client
                .rpc("create_routine", params: CreateParams(
                    familyId: familyId,
                    clientId: clientId,
                    title: values.title,
                    icon: values.icon,
                    rule: values.rule,
                    assigneeIds: values.assigneeIds,
                    timeOfDay: values.timeOfDay
                ))
                .execute()
                .value
            return result.routine.item
        } catch {
            throw SupabaseHomeGateway.gatewayError(from: error)
        }
    }

    func update(id: UUID, values: RoutineValues) async throws -> RoutineItem {
        do {
            let result: RoutineResult = try await client
                .rpc("update_routine", params: UpdateParams(
                    routineId: id,
                    title: values.title,
                    icon: values.icon,
                    rule: values.rule,
                    assigneeIds: values.assigneeIds,
                    timeOfDay: values.timeOfDay
                ))
                .execute()
                .value
            return result.routine.item
        } catch {
            throw SupabaseHomeGateway.gatewayError(from: error)
        }
    }

    func archive(id: UUID) async throws {
        do {
            try await client
                .rpc("archive_routine", params: ArchiveParams(routineId: id))
                .execute()
        } catch {
            throw SupabaseHomeGateway.gatewayError(from: error)
        }
    }

    func reorder(familyId: UUID, freq: RoutineFreq, ids: [UUID]) async throws {
        do {
            try await client
                .rpc("reorder_routines", params: ReorderParams(familyId: familyId, freq: freq.rawValue, routineIds: ids))
                .execute()
        } catch {
            throw SupabaseHomeGateway.gatewayError(from: error)
        }
    }

    private func fetchRoutines() async throws -> RoutineListData {
        let userId = try await client.auth.session.user.id

        // RLS で見えるのは自分の家族だけ。自分の行から family_id と ownMemberId を得る
        let members: [MemberRow] = try await client
            .from("members")
            .select("id,family_id,user_id,display_name,role,created_at")
            .execute()
            .value
        guard let own = members.first(where: { $0.userId == userId }) else {
            throw HomeGatewayError.server(code: nil)
        }
        let familyId = own.familyId

        let todayDate: String = try await client
            .rpc("family_today", params: FamilyTodayParams(familyId: familyId))
            .execute()
            .value
        guard let today = FamilyDay(isoDate: todayDate) else {
            throw HomeGatewayError.server(code: nil)
        }

        let routines: [RoutineTableRow] = try await client
            .from("routines")
            .select("id,title,icon,rule,time_of_day,sort_order")
            .eq("family_id", value: familyId)
            .is("archived_at", value: nil)
            .execute()
            .value

        let assignees: [AssigneeRow] = try await client
            .from("routine_assignees")
            .select("routine_id,member_id")
            .eq("family_id", value: familyId)
            .execute()
            .value
        let assigneeIds = Dictionary(grouping: assignees, by: \.routineId).mapValues { $0.map(\.memberId) }

        return RoutineListData(
            familyId: familyId,
            today: today,
            members: members.filter { $0.familyId == familyId }.map(\.record),
            ownMemberId: own.id,
            routines: routines.map { $0.item(assigneeIds: assigneeIds[$0.id] ?? []) }
        )
    }
}

// MARK: - RPC の引数

private struct FamilyTodayParams: Encodable {
    let familyId: UUID

    enum CodingKeys: String, CodingKey {
        case familyId = "p_family_id"
    }
}

/// p_time_of_day は null も必ず送る（省くと時間帯が消える。D-204）
private struct CreateParams: Encodable {
    let familyId: UUID
    let clientId: UUID
    let title: String
    let icon: String
    let rule: RoutineRule
    let assigneeIds: [UUID]
    let timeOfDay: String?

    enum CodingKeys: String, CodingKey {
        case familyId = "p_family_id"
        case clientId = "p_client_id"
        case title = "p_title"
        case icon = "p_icon"
        case rule = "p_rule"
        case assigneeIds = "p_assignee_ids"
        case timeOfDay = "p_time_of_day"
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(familyId, forKey: .familyId)
        try container.encode(clientId, forKey: .clientId)
        try container.encode(title, forKey: .title)
        try container.encode(icon, forKey: .icon)
        try container.encode(rule, forKey: .rule)
        try container.encode(assigneeIds, forKey: .assigneeIds)
        try container.encode(timeOfDay, forKey: .timeOfDay)
    }
}

private struct UpdateParams: Encodable {
    let routineId: UUID
    let title: String
    let icon: String
    let rule: RoutineRule
    let assigneeIds: [UUID]
    let timeOfDay: String?

    enum CodingKeys: String, CodingKey {
        case routineId = "p_routine_id"
        case title = "p_title"
        case icon = "p_icon"
        case rule = "p_rule"
        case assigneeIds = "p_assignee_ids"
        case timeOfDay = "p_time_of_day"
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(routineId, forKey: .routineId)
        try container.encode(title, forKey: .title)
        try container.encode(icon, forKey: .icon)
        try container.encode(rule, forKey: .rule)
        try container.encode(assigneeIds, forKey: .assigneeIds)
        try container.encode(timeOfDay, forKey: .timeOfDay)
    }
}

private struct ArchiveParams: Encodable {
    let routineId: UUID

    enum CodingKeys: String, CodingKey {
        case routineId = "p_routine_id"
    }
}

private struct ReorderParams: Encodable {
    let familyId: UUID
    let freq: String
    let routineIds: [UUID]

    enum CodingKeys: String, CodingKey {
        case familyId = "p_family_id"
        case freq = "p_freq"
        case routineIds = "p_routine_ids"
    }
}

// MARK: - 戻り値・テーブルの行

private struct RoutineResult: Decodable {
    let routine: RoutineJSON
}

/// RPC の戻り値の routine（private.routine_json）
private struct RoutineJSON: Decodable {
    let id: UUID
    let title: String
    let icon: String
    let rule: RoutineRule
    let timeOfDay: String?
    let sortOrder: Int
    let assigneeIds: [UUID]

    enum CodingKeys: String, CodingKey {
        case id, title, icon, rule
        case timeOfDay = "time_of_day"
        case sortOrder = "sort_order"
        case assigneeIds = "assignee_ids"
    }

    var item: RoutineItem {
        RoutineItem(id: id, title: title, icon: icon, rule: rule,
                    timeOfDay: timeOfDay, sortOrder: sortOrder, assigneeIds: assigneeIds)
    }
}

private struct RoutineTableRow: Decodable {
    let id: UUID
    let title: String
    let icon: String
    let rule: RoutineRule
    let timeOfDay: String?
    let sortOrder: Int

    enum CodingKeys: String, CodingKey {
        case id, title, icon, rule
        case timeOfDay = "time_of_day"
        case sortOrder = "sort_order"
    }

    func item(assigneeIds: [UUID]) -> RoutineItem {
        RoutineItem(id: id, title: title, icon: icon, rule: rule,
                    timeOfDay: timeOfDay, sortOrder: sortOrder, assigneeIds: assigneeIds)
    }
}

private struct AssigneeRow: Decodable {
    let routineId: UUID
    let memberId: UUID

    enum CodingKeys: String, CodingKey {
        case routineId = "routine_id"
        case memberId = "member_id"
    }
}

private struct MemberRow: Decodable {
    let id: UUID
    let familyId: UUID
    let userId: UUID?
    let displayName: String
    let role: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, role
        case familyId = "family_id"
        case userId = "user_id"
        case displayName = "display_name"
        case createdAt = "created_at"
    }

    var record: MemberRecord {
        MemberRecord(id: id, userId: userId, displayName: displayName, role: role, createdAt: createdAt)
    }
}
