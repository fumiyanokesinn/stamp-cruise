import Foundation

/// 返事が無かった書き込みの client_id を覚えておく。画面 1 つの操作 1 種類につき 1 つ持つ。
/// 中身が同じやり直しだけ同じ番号を使う。中身がちがうのに同じ番号だと、サーバーに断られる（SC003）
@MainActor
public final class WriteTicket<Request: Equatable & Sendable> {
    private var pending: (request: Request, clientId: UUID)?

    public init() {}

    /// 届いたか分からない書き込みが残っている
    public var isPending: Bool { pending != nil }

    func clientId(for request: Request, make: () -> UUID) -> UUID {
        if let pending, pending.request == request { return pending.clientId }
        let clientId = make()
        pending = (request, clientId)
        return clientId
    }

    /// 返事があった（成功・断られた）ので番号を捨てる
    func settle(_ clientId: UUID) {
        if pending?.clientId == clientId { pending = nil }
    }
}
