import Foundation

public protocol HomeGateway: Sendable {
    func loadHome() async throws -> HomeData
    func stamp(_ key: SlotKey, date: FamilyDay, clientId: UUID) async throws
}

public enum HomeGatewayError: Error, Sendable, Equatable {
    /// 応答が無い・届かない
    case transport
    /// HTTP の応答があるエラー
    case server(code: String?)
}
