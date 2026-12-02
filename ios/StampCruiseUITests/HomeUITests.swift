import StampCore
import XCTest

/// E-002-ios のホームの UI テスト。要素は D-302 の識別子で探す。
/// ルーティン名・メンバー名は seed（D-200）のリテラルで、アプリの実装と独立に確かめる。
@MainActor
final class HomeUITests: XCTestCase {
    private let timeout: TimeInterval = 15

    private struct ExpectedRow {
        let title: String
        let members: [String]
    }

    private let seedRows = [
        ExpectedRow(title: "水を飲む", members: ["ママ"]),
        ExpectedRow(title: "ストレッチ", members: ["パパ"]),
        ExpectedRow(title: "早めに寝る", members: ["パパ", "ママ", "こども"]),
        ExpectedRow(title: "絵本を読む", members: ["ママ"])
    ]

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // MARK: - 受入 1・2・3・4

    func testListAndStamp() {
        let app = launchApp(email: LocalSupabase.mamaEmail)
        assertSeedList(app)
        attachScreenshot(of: app, name: "home-before")

        // 受入 2: ママの丸を 1 つ押すと、その丸だけが押印済みになる
        let valuesBefore = stampValues(app)
        let titlesBefore = rowTitles(app)
        guard let mamaSlot = unstampedLabel(in: valuesBefore, suffixes: [" ママ"]) else { return }
        stamp(mamaSlot, in: app)

        var expected = valuesBefore
        expected[mamaSlot] = HomeText.stampedValue
        XCTAssertEqual(stampValues(app), expected, "押した丸以外の value が変わった")
        XCTAssertEqual(rowTitles(app), titlesBefore, "行の順が変わった")
        attachScreenshot(of: app, name: "home-after")

        // 受入 3: 起動し直しても押印済み（サーバーから読み直す）
        app.terminate()
        app.launch()
        waitForStamped(stampButton(mamaSlot, in: app))

        // 受入 4: ママ以外の丸も押せる
        let otherSuffixes = [" パパ", " こども"]
        guard let otherSlot = unstampedLabel(in: stampValues(app), suffixes: otherSuffixes) else { return }
        stamp(otherSlot, in: app)
    }

    // MARK: - 受入 5

    func testDateHeadingMatchesServerToday() async throws {
        let app = launchApp(email: LocalSupabase.mamaEmail)
        let heading = element("home.dateHeading", in: app)
        XCTAssertTrue(heading.waitForExistence(timeout: timeout), "日付の見出しが出ない")

        let isoDate = try await LocalSupabase.familyToday()
        let today = try XCTUnwrap(FamilyDay(isoDate: isoDate), "family_today の形が違う: \(isoDate)")

        XCTAssertEqual(heading.label, today.heading)
        XCTAssertNotNil(
            heading.label.range(of: #"^[0-9]{1,2}月[0-9]{1,2}日\([日月火水木金土]\)$"#, options: .regularExpression),
            "見出しの書式が違う: \(heading.label)"
        )
    }

    // MARK: - 受入 6

    func testEmptyFamilyShowsEmptyMessage() {
        let app = launchApp(email: LocalSupabase.emptyFamilyEmail)
        let message = element("home.emptyMessage", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: timeout), "空の状態の文言が出ない")

        XCTAssertEqual(message.label, HomeText.empty)
        XCTAssertEqual(elements("home.routineRow", in: app).count, 0)
        XCTAssertEqual(app.state, .runningForeground)
        attachScreenshot(of: app, name: "home-empty")
    }

    // MARK: - 受入 7

    func testUnreachableServerShowsOfflineAndRetry() {
        let app = launchApp(email: LocalSupabase.mamaEmail, url: LocalSupabase.unreachableURL)
        assertOffline(app)
        attachScreenshot(of: app, name: "home-offline")

        app.buttons["home.retryButton"].tap()
        assertOffline(app)
    }

    // MARK: - 設定がまだ（D-123・D-307）

    func testLaunchWithoutCredentialsShowsNotConfigured() {
        let app = XCUIApplication()
        app.launch()

        let message = element("owner.missingMessage", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: timeout), "「設定がまだ」の文言が出ない")
        XCTAssertEqual(message.label, OwnerText.notConfigured)

        let appName = app.staticTexts[AppIdentity.displayName]
        XCTAssertTrue(appName.waitForExistence(timeout: timeout), "アプリ名が出ない")
        XCTAssertTrue(appName.isHittable, "アプリ名が見える位置に無い")
    }

    // MARK: - 起動と要素

    private func launchApp(email: String, url: String = LocalSupabase.url) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = LocalSupabase.launchEnvironment(email: email, url: url)
        app.launch()
        return app
    }

    private func elements(_ identifier: String, in container: XCUIElement) -> XCUIElementQuery {
        container.descendants(matching: .any).matching(identifier: identifier)
    }

    private func element(_ identifier: String, in container: XCUIElement) -> XCUIElement {
        elements(identifier, in: container).firstMatch
    }

    private func stampButton(_ label: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons
            .matching(identifier: "home.stampButton")
            .matching(NSPredicate(format: "label == %@", label))
            .firstMatch
    }

    /// 画面上の並び順（上から下、同じ高さなら左から右）
    private func inScreenOrder(_ query: XCUIElementQuery) -> [XCUIElement] {
        query.allElementsBoundByIndex.sorted { first, second in
            if abs(first.frame.midY - second.frame.midY) > 1 {
                return first.frame.midY < second.frame.midY
            }
            return first.frame.minX < second.frame.minX
        }
    }

    private func rowsFromTop(_ app: XCUIApplication) -> [XCUIElement] {
        elements("home.routineRow", in: app)
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
    }

    private func rowTitles(_ app: XCUIApplication) -> [String] {
        rowsFromTop(app).map { element("home.routineTitle", in: $0).label }
    }

    /// 全部の丸の label → value
    private func stampValues(_ app: XCUIApplication) -> [String: String] {
        var values: [String: String] = [:]
        for button in app.buttons.matching(identifier: "home.stampButton").allElementsBoundByIndex {
            XCTAssertNil(values[button.label], "同じ label の丸が複数ある: \(button.label)")
            values[button.label] = button.value as? String ?? ""
        }
        return values
    }

    // MARK: - 確認と操作

    private func assertSeedList(_ app: XCUIApplication) {
        let sectionTitle = element("home.sectionTitle", in: app)
        XCTAssertTrue(sectionTitle.waitForExistence(timeout: timeout), "見出しが出ない")
        XCTAssertEqual(sectionTitle.label, HomeText.sectionTitle)
        XCTAssertTrue(element("home.routineRow", in: app).waitForExistence(timeout: timeout), "行が出ない")

        let rows = rowsFromTop(app)
        XCTAssertEqual(rows.count, seedRows.count)
        XCTAssertEqual(rowTitles(app), seedRows.map(\.title))
        for (row, expected) in zip(rows, seedRows) {
            assertRow(row, matches: expected)
        }

        for frequency in ["毎日", "毎週", "毎月", "不定期"] {
            let texts = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", frequency))
            XCTAssertEqual(texts.count, 0, "頻度が出ている: \(frequency)")
        }
    }

    private func assertRow(_ row: XCUIElement, matches expected: ExpectedRow) {
        let title = expected.title
        XCTAssertTrue(element("home.routineIcon", in: row).exists, "\(title): アイコンが無い")
        XCTAssertTrue(element("home.routineTitle", in: row).exists, "\(title): 名前が無い")

        let chips = inScreenOrder(elements("home.assigneeChip", in: row))
        XCTAssertEqual(chips.map(\.label), expected.members, "\(title): 担当者のチップ")

        let buttons = inScreenOrder(row.buttons.matching(identifier: "home.stampButton"))
        XCTAssertEqual(buttons.map(\.label), expected.members.map { "\(title) \($0)" }, "\(title): 押印の丸")
    }

    /// 末尾が suffixes のどれかに合う未押印の丸を 1 つ選ぶ（D-110: 固定の丸を押さない）
    private func unstampedLabel(in values: [String: String], suffixes: [String]) -> String? {
        let label = values.keys.sorted().first { label in
            values[label] == HomeText.unstampedValue && suffixes.contains { label.hasSuffix($0) }
        }
        if label == nil {
            XCTFail("未押印の丸がありません。make verify-db で seed に戻す")
        }
        return label
    }

    private func stamp(_ label: String, in app: XCUIApplication) {
        let button = stampButton(label, in: app)
        XCTAssertTrue(button.waitForExistence(timeout: timeout), "丸が無い: \(label)")
        button.tap()
        waitForStamped(button)
    }

    private func waitForStamped(_ button: XCUIElement) {
        XCTAssertTrue(button.waitForExistence(timeout: timeout), "丸が出ない")
        let stamped = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", HomeText.stampedValue),
            object: button
        )
        XCTAssertEqual(XCTWaiter().wait(for: [stamped], timeout: timeout), .completed, "押印済みにならない")
    }

    private func assertOffline(_ app: XCUIApplication) {
        let message = element("home.offlineMessage", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: timeout), "つながらないときの文言が出ない")
        XCTAssertEqual(message.label, HomeText.offline)

        let retry = app.buttons["home.retryButton"]
        XCTAssertTrue(retry.waitForExistence(timeout: timeout), "もう一度ボタンが出ない")
        XCTAssertEqual(retry.label, HomeText.retry)

        XCTAssertEqual(elements("home.routineRow", in: app).count, 0)
        XCTAssertEqual(app.state, .runningForeground)
    }

    private func attachScreenshot(of app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        attachment.name = name
        add(attachment)
    }
}
