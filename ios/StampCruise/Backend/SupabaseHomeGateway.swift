import Foundation
import StampCore
import Supabase

/// StampCore の HomeGateway の Supabase 実装（D-200・D-310）。サインイン済みの client を受け取る。
struct SupabaseHomeGateway: HomeGateway {
    let client: SupabaseClient

    func loadHome() async throws -> HomeData {
        do {
            return try await fetchHome()
        } catch {
            throw Self.gatewayError(from: error)
        }
    }

    func stamp(_ key: SlotKey, date: FamilyDay, clientId: UUID) async throws {
        do {
            try await client
                .rpc("stamp", params: StampParams(
                    routineId: key.routineId,
                    memberId: key.memberId,
                    date: date.isoDate,
                    clientId: clientId
                ))
                .execute()
        } catch {
            throw Self.gatewayError(from: error)
        }
    }

    /// HTTP の応答があるエラーは server、それ以外（応答が無い・届かない）は transport。
    static func gatewayError(from error: any Error) -> HomeGatewayError {
        switch error {
        case let error as HomeGatewayError:
            error
        case is URLError:
            .transport
        case let error as PostgrestError:
            .server(code: error.code)
        case is HTTPError, is DecodingError:
            .server(code: nil)
        case let AuthError.api(_, errorCode, _, _):
            .server(code: errorCode.rawValue)
        default:
            .transport
        }
    }

    private func fetchFamily(_ familyId: UUID) async throws -> FamilyRow {
        let families: [FamilyRow] = try await client
            .from("families")
            .select("timezone,day_start_hour")
            .eq("id", value: familyId)
            .execute()
            .value
        guard let family = families.first else {
            throw HomeGatewayError.server(code: nil)
        }
        return family
    }

    private func fetchHome() async throws -> HomeData {
        let userId = try await client.auth.session.user.id

        // RLS で見えるのは自分の家族だけ。自分の行から family_id を得る
        let members: [MemberRow] = try await client
            .from("members")
            .select("id,family_id,user_id,display_name,role,created_at")
            .execute()
            .value
        guard let familyId = members.first(where: { $0.userId == userId })?.familyId else {
            throw HomeGatewayError.server(code: nil)
        }

        let family = try await fetchFamily(familyId)

        let result: TodayResult = try await client
            .rpc("get_today", params: GetTodayParams(familyId: familyId))
            .execute()
            .value
        guard let today = FamilyDay(isoDate: result.date) else {
            throw HomeGatewayError.server(code: nil)
        }

        return HomeData(
            today: today,
            members: members.filter { $0.familyId == familyId }.map(\.record),
            routines: [],
            assignees: [],
            stamps: [],
            timeZoneIdentifier: family.timezone,
            dayStartHour: family.dayStartHour,
            todayRows: result.rows
        )
    }
}

// MARK: - RPC の引数

private struct GetTodayParams: Encodable {
    let familyId: UUID

    enum CodingKeys: String, CodingKey {
        case familyId = "p_family_id"
    }
}

private struct StampParams: Encodable {
    let routineId: UUID
    let memberId: UUID
    let date: String
    let clientId: UUID

    enum CodingKeys: String, CodingKey {
        case routineId = "p_routine_id"
        case memberId = "p_member_id"
        case date = "p_date"
        case clientId = "p_client_id"
    }
}

// MARK: - テーブルの行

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

private struct FamilyRow: Decodable {
    let timezone: String
    let dayStartHour: Int

    enum CodingKeys: String, CodingKey {
        case timezone
        case dayStartHour = "day_start_hour"
    }
}

private struct TodayResult: Decodable {
    let date: String
    let rows: [TodayRow]
}
