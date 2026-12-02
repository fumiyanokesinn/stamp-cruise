import Foundation
import Network

/// E-002-ios 受入テスト（QA 作成）。日付を自由に進められる偽の Supabase（テスト実行側のプロセスで動く）。
/// 本物の DB の丸を減らさず、家族の時計も変えずに、日付の変わり目（D-087 (2)）を画面まで通して確かめる。
/// 応答の形は D-200 の契約（テーブルの列・stamp RPC の引数・SC001）に合わせる。
final class E002StubServer: @unchecked Sendable {
    struct StampCall: Sendable, Equatable {
        let routineId: String
        let memberId: String
        let date: String
        let clientId: String
    }

    static let userId = "40000000-0000-4000-8000-000000000002"

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "qa.stub-server")
    private let listener: NWListener
    private let timeZone: String
    private let dayStartHour: Int
    private var todayProvider: @Sendable () -> String
    private var stamps: [StampCall] = []
    private var received: [StampCall] = []

    init(
        timeZone: String, dayStartHour: Int, stamps: [StampCall], today: @escaping @Sendable () -> String
    ) throws {
        self.timeZone = timeZone
        self.dayStartHour = dayStartHour
        self.stamps = stamps
        todayProvider = today
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
    }

    /// アプリが送った stamp RPC（断ったものも含む）
    var stampCalls: [StampCall] { lock.withLock { received } }

    func setToday(_ provider: @escaping @Sendable () -> String) {
        lock.withLock { todayProvider = provider }
    }

    func removeStamp(routineId: String) {
        lock.withLock { stamps.removeAll { $0.routineId == routineId } }
    }

    /// 待ち受けを始め、アプリに渡す URL を返す
    func start() throws -> String {
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.signal() }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            connection.start(queue: self.queue)
            self.receive(connection, buffer: Data())
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 10) == .success, let port = listener.port else {
            throw ReaderError(description: "偽サーバーが待ち受けを始めない")
        }
        return "http://127.0.0.1:\(port.rawValue)"
    }

    func stop() {
        listener.cancel()
    }

    // MARK: - HTTP

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, error in
            guard let self else { return connection.cancel() }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let request = Self.parse(buffer) {
                let (status, body) = self.respond(request)
                self.send(status: status, body: body, on: connection)
            } else if done || error != nil {
                connection.cancel()
            } else {
                self.receive(connection, buffer: buffer)
            }
        }
    }

    private struct Request {
        let method: String
        let path: String
        let query: String
        let body: Data
    }

    private static func parse(_ buffer: Data) -> Request? {
        guard let split = buffer.range(of: Data("\r\n\r\n".utf8)),
              let head = String(bytes: buffer[..<split.lowerBound], encoding: .utf8)
        else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        let length = lines.first { $0.lowercased().hasPrefix("content-length:") }
            .flatMap { Int($0.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) } ?? 0
        let body = buffer[split.upperBound...]
        guard body.count >= length else { return nil }
        let words = lines[0].components(separatedBy: " ")
        guard words.count >= 2 else { return nil }
        let target = words[1].split(separator: "?", maxSplits: 1).map(String.init)
        return Request(
            method: words[0], path: target[0], query: target.count > 1 ? target[1] : "", body: Data(body.prefix(length))
        )
    }

    private func send(status: Int, body: Data, on connection: NWConnection) {
        let head = "HTTP/1.1 \(status) X\r\nContent-Type: application/json\r\n"
            + "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    // MARK: - 応答

    private func respond(_ request: Request) -> (Int, Data) {
        lock.withLock {
            switch request.path {
            case "/auth/v1/token": (200, json(session))
            case "/rest/v1/families": (200, json([["timezone": timeZone, "day_start_hour": dayStartHour]]))
            case "/rest/v1/members": (200, json(members))
            case "/rest/v1/routines": (200, json(routines))
            case "/rest/v1/routine_assignees": (200, json(assignees))
            case "/rest/v1/stamps": (200, json(stampRows(query: request.query)))
            case "/rest/v1/rpc/family_today": (200, Data("\"\(todayProvider())\"".utf8))
            case "/rest/v1/rpc/stamp": stamp(request.body)
            default: (404, json(["code": "QA404", "message": "stub: \(request.method) \(request.path)"]))
            }
        }
    }

    private func json(_ value: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: value)) ?? Data()
    }

    private func stamp(_ body: Data) -> (Int, Data) {
        guard let params = try? JSONSerialization.jsonObject(with: body) as? [String: String],
              let routine = params["p_routine_id"], let member = params["p_member_id"],
              let date = params["p_date"], let client = params["p_client_id"]
        else { return (400, json(["code": "22023", "message": "invalid_parameter"])) }
        let call = StampCall(
            routineId: routine.lowercased(), memberId: member.lowercased(), date: date, clientId: client.lowercased()
        )
        received.append(call)
        guard date == todayProvider() else { return (400, json(["code": "SC001", "message": "not_today"])) }
        stamps.append(call)
        return (200, json(["status": "created"]))
    }

    private func stampRows(query: String) -> [[String: String]] {
        stamps.filter { query.contains("date=eq.\($0.date)") }
            .map { ["routine_id": $0.routineId, "member_id": $0.memberId, "date": $0.date] }
    }

    private var session: [String: Any] {
        [
            "access_token": "qa-stub", "token_type": "bearer", "expires_in": 86_400,
            "expires_at": Date().timeIntervalSince1970 + 86_400, "refresh_token": "qa-stub",
            "user": [
                "id": Self.userId, "aud": "authenticated", "role": "authenticated", "email": "qa@example.com",
                "app_metadata": [String: String](), "user_metadata": [String: String](),
                "created_at": "2026-12-01T00:00:00Z", "updated_at": "2026-12-01T00:00:00Z"
            ] as [String: Any]
        ]
    }

    private var members: [[String: Any]] {
        [[
            "id": E002Seed.mama, "family_id": E002Seed.family, "user_id": Self.userId,
            "display_name": "ママ", "role": "adult", "created_at": "2026-12-01T00:00:00+00:00"
        ]]
    }

    private var routines: [[String: Any]] {
        E002Seed.routines.prefix(2).enumerated().map { index, routine in
            [
                "id": routine.id, "title": routine.title, "icon": index == 0 ? "drop" : "book",
                "sort_order": index + 1, "archived_at": NSNull()
            ]
        }
    }

    private var assignees: [[String: String]] {
        E002Seed.routines.prefix(2).map { ["routine_id": $0.id, "member_id": E002Seed.mama] }
    }
}
