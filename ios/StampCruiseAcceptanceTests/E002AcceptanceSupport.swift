import XCTest

// E-002-ios 受入テスト（QA 作成）の定数・画面の操作・サーバーの読み取り。

/// 受入条件・D-109・D-302 の文言のリテラル（StampCore を読まない）
enum E002Text {
    static let sectionTitle = "今日のやること"
    static let empty = "今日のやることはまだありません"
    static let offline = "つながらないみたい。つながったらもう一度ためしてね"
    static let retry = "もう一度"
    static let notConfigured = "この iPhone の設定がまだみたい。Mac から入れ直してね"
    static let unstamped = "未押印"
    static let stamped = "押印済み"
    static let exhausted = "未押印の丸がありません。make verify-db で seed に戻す"
}

struct E002SlotID: Hashable {
    let routineId: String
    let memberId: String
}

struct E002SeedRoutine {
    let id: String
    let title: String
    let members: [String]
}

/// seed（D-200 (backend PM)）の固定値
enum E002Seed {
    static let family = "10000000-0000-4000-8000-000000000001"
    static let papa = "20000000-0000-4000-8000-000000000001"
    static let mama = "20000000-0000-4000-8000-000000000002"
    static let kid = "20000000-0000-4000-8000-000000000003"
    static let members = ["パパ": papa, "ママ": mama, "こども": kid]

    static let routines = [
        E002SeedRoutine(id: "30000000-0000-4000-8000-000000000001", title: "水を飲む", members: ["ママ"]),
        E002SeedRoutine(id: "30000000-0000-4000-8000-000000000002", title: "ストレッチ", members: ["パパ"]),
        E002SeedRoutine(
            id: "30000000-0000-4000-8000-000000000003", title: "早めに寝る", members: ["パパ", "ママ", "こども"]
        ),
        E002SeedRoutine(id: "30000000-0000-4000-8000-000000000004", title: "絵本を読む", members: ["ママ"])
    ]

    /// 丸の label「<ルーティン名> <メンバー名>」→（routine_id, member_id）
    static var slots: [String: E002SlotID] {
        var result: [String: E002SlotID] = [:]
        for routine in routines {
            for member in routine.members {
                result["\(routine.title) \(member)"] = E002SlotID(routineId: routine.id, memberId: members[member]!)
            }
        }
        return result
    }

    /// D-407 (qa PM): 未押印の多い側（ママ／ママ以外、同数ならママ以外）から、label の昇順で最初の 1 つ
    static func chooseSlot(_ values: [String: String]) -> String? {
        let unstamped = values.filter { $0.value == E002Text.unstamped }.keys.sorted()
        let mama = unstamped.filter { $0.hasSuffix(" ママ") }
        let others = unstamped.filter { !$0.hasSuffix(" ママ") }
        return others.count >= mama.count ? others.first : mama.first
    }

    /// 「12月1日(火)」の形の自前の計算（グレゴリオ暦、曜日は日付だけから決める）
    static func heading(isoDate: String) throws -> String {
        let parts = isoDate.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { throw ReaderError(description: "日付の形が違う: \(isoDate)") }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        guard let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            throw ReaderError(description: "日付にできない: \(isoDate)")
        }
        let weekday = ["日", "月", "火", "水", "木", "金", "土"][calendar.component(.weekday, from: date) - 1]
        return "\(parts[1])月\(parts[2])日(\(weekday))"
    }
}

// MARK: - 画面の操作

@MainActor
enum E002Screen {
    static let timeout: TimeInterval = 20

    static func launch(email: String, url: String = LocalSupabase.url) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = LocalSupabase.launchEnvironment(email: email, url: url)
        app.launch()
        return app
    }

    static func elements(_ identifier: String, in container: XCUIElement) -> XCUIElementQuery {
        container.descendants(matching: .any).matching(identifier: identifier)
    }

    static func element(_ identifier: String, in container: XCUIElement) -> XCUIElement {
        elements(identifier, in: container).firstMatch
    }

    static func stampButton(_ label: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons
            .matching(identifier: "home.stampButton")
            .matching(NSPredicate(format: "label == %@", label))
            .firstMatch
    }

    static func waitForList(_ app: XCUIApplication) {
        XCTAssertTrue(
            element("home.sectionTitle", in: app).waitForExistence(timeout: timeout), "「今日のやること」が出ない"
        )
        XCTAssertTrue(element("home.routineRow", in: app).waitForExistence(timeout: timeout), "行が出ない")
    }

    static func inScreenOrder(_ query: XCUIElementQuery) -> [XCUIElement] {
        query.allElementsBoundByIndex.sorted { first, second in
            if abs(first.frame.midY - second.frame.midY) > 1 {
                return first.frame.midY < second.frame.midY
            }
            return first.frame.minX < second.frame.minX
        }
    }

    static func rowsFromTop(_ app: XCUIApplication) -> [XCUIElement] {
        elements("home.routineRow", in: app).allElementsBoundByIndex.sorted { $0.frame.minY < $1.frame.minY }
    }

    static func rowTitles(_ app: XCUIApplication) -> [String] {
        rowsFromTop(app).map { element("home.routineTitle", in: $0).label }
    }

    /// 全部の丸の label → value
    static func stampValues(_ app: XCUIApplication) -> [String: String] {
        var values: [String: String] = [:]
        for button in app.buttons.matching(identifier: "home.stampButton").allElementsBoundByIndex {
            XCTAssertNil(values[button.label], "同じ label の丸が複数ある: \(button.label)")
            values[button.label] = button.value as? String ?? ""
        }
        return values
    }

    static func waitForValue(_ value: String, of button: XCUIElement, _ message: String) {
        XCTAssertTrue(button.waitForExistence(timeout: timeout), "丸が出ない")
        let predicate = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: button)
        XCTAssertEqual(XCTWaiter().wait(for: [predicate], timeout: timeout), .completed, message)
    }

    static func allLabels(_ app: XCUIApplication) -> [String] {
        app.descendants(matching: .any).allElementsBoundByIndex.map(\.label)
    }

    static func screenshot(of app: XCUIApplication, name: String) -> XCTAttachment {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        attachment.name = name
        return attachment
    }
}

// MARK: - サーバーを直接読む（アプリを通さない）

struct ReaderError: Error, CustomStringConvertible {
    let description: String
}

struct ServerStampRow: Decodable, Sendable {
    let routineId: String
    let memberId: String
    let date: String
    let clientId: String
    let createdBy: String

    enum CodingKeys: String, CodingKey {
        case date
        case routineId = "routine_id"
        case memberId = "member_id"
        case clientId = "client_id"
        case createdBy = "created_by"
    }
}

private struct ServerSession: Decodable {
    let accessToken: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
    }
}

private struct ServerBalance: Decodable {
    let energyBalance: Int

    enum CodingKeys: String, CodingKey {
        case energyBalance = "energy_balance"
    }
}

/// テストユーザーとしてサインインし、RLS 越しに自分の家族を読む（書き込みはしない）
struct ServerReader: Sendable {
    let accessToken: String
    let familyId: String

    static func signIn(email: String, familyId: String = E002Seed.family) async throws -> ServerReader {
        let body = try JSONEncoder().encode(["email": email, "password": LocalSupabase.password])
        let session: ServerSession = try await send("POST", "/auth/v1/token?grant_type=password", body: body)
        return ServerReader(accessToken: session.accessToken, familyId: familyId)
    }

    func familyToday() async throws -> String {
        let body = try JSONEncoder().encode(["p_family_id": familyId])
        return try await Self.send("POST", "/rest/v1/rpc/family_today", body: body, token: accessToken)
    }

    func stamps(date: String) async throws -> [ServerStampRow] {
        let query = "select=routine_id,member_id,date,client_id,created_by&family_id=eq.\(familyId)&date=eq.\(date)"
        return try await Self.send("GET", "/rest/v1/stamps?\(query)", token: accessToken)
    }

    func energyBalance() async throws -> Int {
        let rows: [ServerBalance] = try await Self.send(
            "GET", "/rest/v1/family_state?select=energy_balance&family_id=eq.\(familyId)", token: accessToken
        )
        guard rows.count == 1 else { throw ReaderError(description: "family_state が 1 行でない: \(rows.count)") }
        return rows[0].energyBalance
    }

    private static func send<Response: Decodable>(
        _ method: String, _ path: String, body: Data? = nil, token: String? = nil
    ) async throws -> Response {
        guard let url = URL(string: LocalSupabase.url + path) else { throw ReaderError(description: "URL: \(path)") }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(LocalSupabase.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let text = String(bytes: data, encoding: .utf8) ?? ""
            throw ReaderError(description: "\(method) \(path): HTTP \(status) \(text)")
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}
