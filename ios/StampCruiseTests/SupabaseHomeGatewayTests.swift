import Foundation
import StampCore
@testable import StampCruise
import Supabase
import Synchronization
import XCTest

/// HTTP を差し替えて、DB なしで adapter の要求・読み取り・エラーの対応を確かめる。
final class SupabaseHomeGatewayTests: XCTestCase {
    private let userId = "40000000-0000-4000-8000-000000000002"
    private let familyId = "10000000-0000-4000-8000-000000000001"
    private let memberId = "20000000-0000-4000-8000-000000000002"
    private let routineId = "30000000-0000-4000-8000-000000000001"

    override func tearDown() {
        StubURLProtocol.reset()
        super.tearDown()
    }

    func testURLErrorIsTransport() {
        XCTAssertEqual(SupabaseHomeGateway.gatewayError(from: URLError(.timedOut)), .transport)
        let bridged = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        XCTAssertEqual(SupabaseHomeGateway.gatewayError(from: bridged), .transport)
    }

    func testErrorsWithResponseAreServer() {
        let postgrest = PostgrestError(code: "SC001", message: "not_today")
        XCTAssertEqual(SupabaseHomeGateway.gatewayError(from: postgrest), .server(code: "SC001"))
        let decoding = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "test"))
        XCTAssertEqual(SupabaseHomeGateway.gatewayError(from: decoding), .server(code: nil))
    }

    func testStampAgainstUnreachableServerIsTransport() async throws {
        StubURLProtocol.fail(with: URLError(.cannotConnectToHost))
        let client = makeStubbedClient()

        // 未知のエラーも transport になるので、ライブラリが URLError のまま投げることを先に確かめる
        do {
            try await client.rpc("stamp").execute()
            XCTFail("エラーになりません")
        } catch {
            XCTAssertTrue(error is URLError, "\(error)")
        }

        let gateway = SupabaseHomeGateway(client: client)
        await assertThrows(.transport) {
            try await gateway.stamp(self.slotKey(), date: self.today(), clientId: UUID())
        }
    }

    func testStampSendsRPCArguments() async throws {
        StubURLProtocol.respond { _ in (200, "{}") }
        let clientId = UUID()

        try await SupabaseHomeGateway(client: makeStubbedClient())
            .stamp(slotKey(), date: today(), clientId: clientId)

        let request = try XCTUnwrap(StubURLProtocol.requests.last)
        XCTAssertEqual(request.path, "/rest/v1/rpc/stamp")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: request.body) as? [String: String])
        XCTAssertEqual(body.mapValues { $0.lowercased() }, [
            "p_routine_id": routineId,
            "p_member_id": memberId,
            "p_date": "2026-12-01",
            "p_client_id": clientId.uuidString.lowercased()
        ])
    }

    func testStampRejectedByServerKeepsCode() async throws {
        StubURLProtocol.respond { _ in (400, #"{"code":"SC001","message":"not_today"}"#) }
        let gateway = SupabaseHomeGateway(client: makeStubbedClient())

        await assertThrows(.server(code: "SC001")) {
            try await gateway.stamp(self.slotKey(), date: self.today(), clientId: UUID())
        }
    }

    func testNonJSONErrorResponseIsServer() async throws {
        StubURLProtocol.respond { _ in (502, "bad gateway") }
        let gateway = SupabaseHomeGateway(client: makeStubbedClient())

        await assertThrows(.server(code: nil)) {
            try await gateway.stamp(self.slotKey(), date: self.today(), clientId: UUID())
        }
    }

    func testLoadHomeReadsOwnFamilyAndToday() async throws {
        let responses = homeResponses()
        StubURLProtocol.respond { path in (200, responses[path] ?? "[]") }
        let client = makeStubbedClient()
        try await SupabaseBackend.signIn(client, email: "user", password: "password")

        let data = try await SupabaseHomeGateway(client: client).loadHome()

        XCTAssertEqual(data.today, today())
        XCTAssertEqual(data.members.map(\.displayName), ["ママ"])
        XCTAssertEqual(data.routines.map(\.title), ["水を飲む"])
        XCTAssertEqual(data.routines.map(\.sortOrder), [1])
        XCTAssertEqual(data.assignees, [
            AssigneeRecord(routineId: slotKey().routineId, memberId: slotKey().memberId)
        ])
        XCTAssertEqual(data.stamps.map(\.date), ["2026-12-01"])
        XCTAssertEqual(data.timeZoneIdentifier, "Asia/Tokyo")
        XCTAssertEqual(data.dayStartHour, 4)

        let requests = StubURLProtocol.requests
        let familyToday = try XCTUnwrap(requests.first { $0.path == "/rest/v1/rpc/family_today" })
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: familyToday.body) as? [String: String])
        XCTAssertEqual(body["p_family_id"]?.lowercased(), familyId)
        let familiesQuery = try XCTUnwrap(requests.first { $0.path == "/rest/v1/families" }).query.lowercased()
        XCTAssertTrue(familiesQuery.contains("id=eq.\(familyId)"), familiesQuery)
        for table in ["routines", "routine_assignees", "stamps"] {
            let query = try XCTUnwrap(requests.first { $0.path == "/rest/v1/\(table)" }).query.lowercased()
            XCTAssertTrue(query.contains("family_id=eq.\(familyId)"), "\(table): \(query)")
        }
        let stampsQuery = try XCTUnwrap(requests.first { $0.path == "/rest/v1/stamps" }).query
        XCTAssertTrue(stampsQuery.contains("date=eq.2026-12-01"), stampsQuery)
    }

    func testLoadHomeWithoutOwnMemberRowIsServer() async throws {
        var responses = homeResponses()
        responses["/rest/v1/members"] = "[]"
        let fixed = responses
        StubURLProtocol.respond { path in (200, fixed[path] ?? "[]") }
        let client = makeStubbedClient()
        try await SupabaseBackend.signIn(client, email: "user", password: "password")
        let gateway = SupabaseHomeGateway(client: client)

        await assertThrows(.server(code: nil)) {
            _ = try await gateway.loadHome()
        }
    }

    func testLoadHomeWithoutFamilyRowIsServer() async throws {
        var responses = homeResponses()
        responses["/rest/v1/families"] = "[]"
        let fixed = responses
        StubURLProtocol.respond { path in (200, fixed[path] ?? "[]") }
        let client = makeStubbedClient()
        try await SupabaseBackend.signIn(client, email: "user", password: "password")
        let gateway = SupabaseHomeGateway(client: client)

        await assertThrows(.server(code: nil)) {
            _ = try await gateway.loadHome()
        }
    }

    // MARK: - 補助

    private func slotKey() -> SlotKey {
        SlotKey(routineId: UUID(uuidString: routineId)!, memberId: UUID(uuidString: memberId)!)
    }

    private func today() -> FamilyDay {
        FamilyDay(isoDate: "2026-12-01")!
    }

    private func makeStubbedClient() -> SupabaseClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return SupabaseClient(
            supabaseURL: URL(string: "http://backend.invalid")!,
            supabaseKey: "test-key",
            options: SupabaseClientOptions(
                auth: .init(storage: InMemoryAuthStorage(), emitLocalSessionAsInitialSession: true),
                global: .init(session: URLSession(configuration: configuration))
            )
        )
    }

    private func homeResponses() -> [String: String] {
        let timestamp = "2026-12-01T00:00:00.123456+00:00"
        return [
            "/auth/v1/token": """
            {"access_token":"token","token_type":"bearer","expires_in":3600,"expires_at":4102444800,
             "refresh_token":"refresh","user":{"id":"\(userId)","aud":"authenticated",
             "app_metadata":{},"user_metadata":{},"created_at":"\(timestamp)","updated_at":"\(timestamp)"}}
            """,
            "/rest/v1/members": """
            [{"id":"\(memberId)","family_id":"\(familyId)","user_id":"\(userId)",
              "display_name":"ママ","role":"adult","created_at":"\(timestamp)"}]
            """,
            "/rest/v1/families": #"[{"id":"\(familyId)","timezone":"Asia/Tokyo","day_start_hour":4}]"#,
            "/rest/v1/rpc/family_today": #""2026-12-01""#,
            "/rest/v1/routines": """
            [{"id":"\(routineId)","title":"水を飲む","icon":"drop","sort_order":1,"archived_at":null}]
            """,
            "/rest/v1/routine_assignees": """
            [{"routine_id":"\(routineId)","member_id":"\(memberId)"}]
            """,
            "/rest/v1/stamps": """
            [{"routine_id":"\(routineId)","member_id":"\(memberId)","date":"2026-12-01"}]
            """
        ]
    }

    private func assertThrows(
        _ expected: HomeGatewayError,
        _ operation: () async throws -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            try await operation()
            XCTFail("エラーになりません", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? HomeGatewayError, expected, file: file, line: line)
        }
    }
}

private final class StubURLProtocol: URLProtocol {
    struct Request: Sendable {
        let path: String
        let query: String
        let body: Data
    }

    private struct State {
        var handler: (@Sendable (String) -> (Int, String))?
        var requests: [Request] = []
        var failure: URLError?
    }

    private static let state = Mutex(State())

    static var requests: [Request] {
        state.withLock { $0.requests }
    }

    static func respond(_ handler: @escaping @Sendable (String) -> (Int, String)) {
        state.withLock { $0.handler = handler }
    }

    /// 応答を返さず、通信の失敗にする。
    static func fail(with error: URLError) {
        state.withLock { $0.failure = error }
    }

    static func reset() {
        state.withLock { $0 = State() }
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let recorded = Request(path: url.path(), query: url.query() ?? "", body: bodyData())
        let (handler, failure) = Self.state.withLock { state in
            state.requests.append(recorded)
            return (state.handler, state.failure)
        }
        if let failure {
            client?.urlProtocol(self, didFailWithError: failure)
            return
        }
        let (status, text) = handler?(recorded.path) ?? (500, "")
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    /// URLSession は本文を stream に置き換えて渡すことがある。
    private func bodyData() -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
