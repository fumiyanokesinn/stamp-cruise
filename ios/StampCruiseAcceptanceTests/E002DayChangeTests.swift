import XCTest

/// E-002-ios 受入テスト（QA 作成）。D-087 (2): アプリを開いたまま家族の日付が変わったあと、
/// 前面復帰・日付の変わり目・その後のタップで今日の一覧を読み直し、今日の分を押せる。
/// どれも、前の日に全部押印済み（差し戻しの再現手順）から始め、アプリを再起動しない。
@MainActor
final class E002DayChangeTests: XCTestCase {
    private typealias Screen = E002Screen

    private let labels = ["水を飲む ママ", "ストレッチ ママ"]

    /// 家族の日付が変わる時刻と、その前後の日付
    private struct Boundary {
        let instant: Date
        let timeZone: String
        let dayStartHour: Int
        let before: String
        let after: String

        /// 変わり目が instant（秒は切り捨て）になる時刻帯と day_start_hour を作る
        init(around date: Date) {
            let minutes = Int(date.timeIntervalSince1970 / 60)
            let offset = (60 - minutes % 60) % 60
            let local = minutes + offset
            instant = Date(timeIntervalSince1970: Double(minutes) * 60)
            timeZone = String(format: "GMT+00%02d", offset)
            dayStartHour = (local / 60) % 24
            after = Self.isoDate(dayNumber: local / 1_440)
            before = Self.isoDate(dayNumber: local / 1_440 - 1)
        }

        private static func isoDate(dayNumber: Int) -> String {
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.string(from: Date(timeIntervalSince1970: Double(dayNumber) * 86_400))
        }
    }

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func makeServer(_ boundary: Boundary, today: @escaping @Sendable () -> String) throws -> E002StubServer {
        let stamps = E002Seed.routines.prefix(2).map {
            E002StubServer.StampCall(
                routineId: $0.id, memberId: E002Seed.mama, date: boundary.before, clientId: UUID().uuidString
            )
        }
        let server = try E002StubServer(
            timeZone: boundary.timeZone, dayStartHour: boundary.dayStartHour, stamps: stamps, today: today
        )
        addTeardownBlock { server.stop() }
        return server
    }

    private func launch(_ server: E002StubServer, testNow: Date? = nil) throws -> XCUIApplication {
        guard let testNow else {
            let app = Screen.launch(email: "qa@example.com", url: try server.start())
            Screen.waitForList(app)
            return app
        }
        let app = XCUIApplication()
        app.launchEnvironment = LocalSupabase.launchEnvironment(email: "qa@example.com", url: try server.start())
        app.launchEnvironment["STAMPCRUISE_TEST_NOW"] = testNow.formatted(.iso8601)
        app.launch()
        Screen.waitForList(app)
        return app
    }

    private func waitForHeading(_ isoDate: String, _ app: XCUIApplication, timeout: TimeInterval) throws {
        let heading = Screen.element("home.dateHeading", in: app)
        let expected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", try E002Seed.heading(isoDate: isoDate)), object: heading
        )
        XCTAssertEqual(
            XCTWaiter().wait(for: [expected], timeout: timeout), .completed,
            "見出しが \(isoDate) にならない: \(heading.label)"
        )
    }

    private func assertAll(_ value: String, _ app: XCUIApplication) {
        XCTAssertEqual(Screen.stampValues(app), Dictionary(uniqueKeysWithValues: labels.map { ($0, value) }))
    }

    private func stampToday(_ boundary: Boundary, _ app: XCUIApplication, _ server: E002StubServer) {
        Screen.stampButton(labels[0], in: app).tap()
        Screen.waitForValue(E002Text.stamped, of: Screen.stampButton(labels[0], in: app), "今日の分を押せない")
        XCTAssertEqual(server.stampCalls.map(\.date), [boundary.after], "送った date")
        XCTAssertEqual(server.stampCalls.map(\.routineId), [E002Seed.routines[0].id])
        XCTAssertEqual(Screen.stampValues(app)[labels[1]], E002Text.unstamped, "押していない丸まで変わった")
    }

    /// 背面に回している間に日付が変わり、前面に戻すと今日の一覧になって押せる（端末の時計では変わり目の前）
    func testForegroundReturnReloadsToday() throws {
        let boundary = Boundary(around: Date().addingTimeInterval(6 * 3_600))
        let server = try makeServer(boundary) { [before = boundary.before] in before }
        let app = try launch(server)
        try waitForHeading(boundary.before, app, timeout: 5)
        assertAll(E002Text.stamped, app)

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 15) || app.state == .runningBackgroundSuspended)
        server.setToday { [after = boundary.after] in after }
        app.activate()

        try waitForHeading(boundary.after, app, timeout: 20)
        assertAll(E002Text.unstamped, app)
        add(Screen.screenshot(of: app, name: "E-002-acceptance-day-change-foreground"))
        stampToday(boundary, app, server)
    }

    /// 開いたまま何も触らなくても、日付の変わり目で今日の一覧になって押せる。
    /// 実時計は待たない: STAMPCRUISE_TEST_NOW で時計を変わり目の 1 時間前に止め、見張りの sleep は実時間で最大 5 秒だけ待って時計を進める（D-095・D-306 (b)）
    func testDayBoundaryReloadsTodayWhileOpen() throws {
        let boundary = Boundary(around: Date().addingTimeInterval(3_600))
        let server = try makeServer(boundary) { [before = boundary.before] in before }
        let app = try launch(server, testNow: boundary.instant.addingTimeInterval(-3_600))
        try waitForHeading(boundary.before, app, timeout: 5)
        assertAll(E002Text.stamped, app)

        // 見張りは変わり目に着くと読み直し、サーバーの日付が変わるまで 5 秒ごとに読み直す。先に変えても後に変えても同じ
        server.setToday { [after = boundary.after] in after }

        try waitForHeading(boundary.after, app, timeout: 30)
        assertAll(E002Text.unstamped, app)
        add(Screen.screenshot(of: app, name: "E-002-acceptance-day-change-boundary"))
        stampToday(boundary, app, server)
    }

    /// 変わり目の時刻にサーバーの日付がまだ前の日でも、その後に変われば押印済みの丸のタップで読み直して今日の分を送る
    func testTapAfterBoundaryReloadsAndStampsToday() throws {
        let boundary = Boundary(around: Date().addingTimeInterval(-60))
        let server = try makeServer(boundary) { [before = boundary.before] in before }
        let app = try launch(server)
        try waitForHeading(boundary.before, app, timeout: 5)
        assertAll(E002Text.stamped, app)

        // 見張りの読み直しは 30 秒ごと。次の読み直しより先に押して、タップの経路を確かめる
        server.setToday { [after = boundary.after] in after }
        Screen.stampButton(labels[0], in: app).tap()

        Screen.waitForValue(E002Text.unstamped, of: Screen.stampButton(labels[1], in: app), "タップで読み直さない")
        try waitForHeading(boundary.after, app, timeout: 5)
        Screen.waitForValue(E002Text.stamped, of: Screen.stampButton(labels[0], in: app), "押した丸が押印済みにならない")
        XCTAssertEqual(server.stampCalls.map(\.date), [boundary.after])
    }

    /// 端末の時計が遅れていて変わり目に気づかなくても、サーバーが断った（SC001）タップで読み直し、次のタップで押せる
    func testServerNotTodayReloadsThenStampsToday() throws {
        let boundary = Boundary(around: Date().addingTimeInterval(6 * 3_600))
        let server = try makeServer(boundary) { [before = boundary.before] in before }
        server.removeStamp(routineId: E002Seed.routines[1].id)
        let app = try launch(server)
        XCTAssertEqual(Screen.stampValues(app)[labels[1]], E002Text.unstamped)

        server.setToday { [after = boundary.after] in after }
        Screen.stampButton(labels[1], in: app).tap()
        try waitForHeading(boundary.after, app, timeout: 20)
        Screen.waitForValue(E002Text.unstamped, of: Screen.stampButton(labels[0], in: app), "読み直していない")

        Screen.stampButton(labels[1], in: app).tap()
        Screen.waitForValue(E002Text.stamped, of: Screen.stampButton(labels[1], in: app), "今日の分を押せない")
        XCTAssertEqual(server.stampCalls.map(\.date), [boundary.before, boundary.after])
    }
}
