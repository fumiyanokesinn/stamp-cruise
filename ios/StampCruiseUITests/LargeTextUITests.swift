import XCTest

/// 文字を最大（AccessibilityXXXL）にしても、全部の画面で文字が切れず、スクロールで全部に届く（D-504・D-309）。
/// スクリーンショットは名前の末尾に -large を付けて残す。文言は OwnerUITests と同じくリテラルで確かめる。
@MainActor
final class LargeTextUITests: XCTestCase {
    private let timeout: TimeInterval = 15
    private let rejected = "アカウントの設定が合わないみたい。Mac から入れ直してね"
    private let notConfigured = "この iPhone の設定がまだみたい。Mac から入れ直してね"
    private let offlineText = "つながらないみたい。つながったらもう一度ためしてね"
    private let seedTitles = ["水を飲む", "ストレッチ", "早めに寝る", "絵本を読む"]

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testOwnerChoiceReachableAtLargestText() {
        let app = launchOwnerApp(reset: true)
        XCTAssertTrue(element("owner.title", in: app).waitForExistence(timeout: timeout))
        XCTAssertTrue(element("owner.choice", in: app).waitForExistence(timeout: timeout))
        attachScreenshot(of: app, name: "owner-choice-large")

        for name in ["パパ", "ママ"] {
            let button = choiceButton(name, in: app)
            scrollUntilHittable(button, in: app)
            XCTAssertTrue(button.isHittable, "\(name) の選択肢に届かない")
            XCTAssertTrue(button.isEnabled)
        }
        attachScreenshot(of: app, name: "owner-choice-bottom-large")
    }

    func testOwnerErrorReachableAtLargestText() {
        let app = launchOwnerApp(reset: true, mamaPassword: LocalSupabase.wrongPassword)
        choose("ママ", in: app)

        let message = element("owner.message", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: timeout), "拒否の文言が出ない")
        XCTAssertEqual(message.label, rejected)
        attachScreenshot(of: app, name: "owner-error-large")
        scrollUntilHittable(message, in: app)
        XCTAssertTrue(message.isHittable, "拒否の文言に届かない")
        attachScreenshot(of: app, name: "owner-error-bottom-large")
    }

    func testOwnerOfflineReachableAtLargestText() {
        let app = launchOwnerApp(reset: true, url: LocalSupabase.unreachableURL)
        choose("ママ", in: app)

        let message = element("owner.message", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: timeout), "つながらないときの文言が出ない")
        XCTAssertEqual(message.label, offlineText)
        attachScreenshot(of: app, name: "owner-offline-large")
        scrollUntilHittable(message, in: app)
        XCTAssertTrue(message.isHittable, "文言に届かない")
        attachScreenshot(of: app, name: "owner-offline-bottom-large")
    }

    func testMissingConfigurationReachableAtLargestText() {
        let app = XCUIApplication()
        app.launchArguments = Self.largestText
        app.launch()

        let message = element("owner.missingMessage", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: timeout), "「設定がまだ」の文言が出ない")
        XCTAssertEqual(message.label, notConfigured)
        attachScreenshot(of: app, name: "owner-missing-large")
        scrollUntilHittable(message, in: app)
        XCTAssertTrue(message.isHittable, "文言に届かない")
        let appName = app.staticTexts["スタンプクルーズ"]
        scrollUntilHittable(appName, in: app, thenBack: false)
        XCTAssertTrue(appName.isHittable, "アプリ名に届かない")
        attachScreenshot(of: app, name: "owner-missing-bottom-large")
    }

    func testHomeReachableAtLargestText() {
        let app = XCUIApplication()
        app.launchEnvironment = LocalSupabase.launchEnvironment(email: LocalSupabase.mamaEmail)
        app.launchArguments = Self.largestText
        app.launch()

        XCTAssertTrue(element("home.routineRow", in: app).waitForExistence(timeout: timeout), "ホームの行が出ない")
        attachScreenshot(of: app, name: "home-large")

        for title in seedTitles {
            let label = app.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch
            scrollUntilHittable(label, in: app)
            XCTAssertTrue(label.isHittable, "\(title) に届かない")
        }
        let last = app.buttons.matching(identifier: "home.stampButton")
            .matching(NSPredicate(format: "label == %@", "絵本を読む ママ")).firstMatch
        scrollUntilHittable(last, in: app)
        XCTAssertTrue(last.isHittable, "いちばん下の丸に届かない")
        attachScreenshot(of: app, name: "home-bottom-large")
    }

    // MARK: - 起動と操作

    private static let largestText = [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
    ]

    private func launchOwnerApp(
        reset: Bool = false,
        url: String = LocalSupabase.url,
        mamaPassword: String = LocalSupabase.password
    ) -> XCUIApplication {
        var environment = LocalSupabase.ownerEnvironment(url: url, mamaPassword: mamaPassword)
        if reset { environment["STAMPCRUISE_OWNER_RESET"] = "1" }
        let app = XCUIApplication()
        app.launchEnvironment = environment
        app.launchArguments = Self.largestText
        app.launch()
        return app
    }

    private func element(_ identifier: String, in container: XCUIElement) -> XCUIElement {
        container.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func choiceButton(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: "owner.choice").matching(
            NSPredicate(format: "label == %@", name)
        ).firstMatch
    }

    private func choose(_ name: String, in app: XCUIApplication) {
        let button = choiceButton(name, in: app)
        XCTAssertTrue(button.waitForExistence(timeout: timeout), "\(name)の選択肢が出ない")
        scrollUntilHittable(button, in: app)
        button.tap()
    }

    /// 見えるまで画面をスクロールする（最大 8 回）。下へ進めても見えなければ上へ戻して探す
    private func scrollUntilHittable(_ target: XCUIElement, in app: XCUIApplication, thenBack: Bool = true) {
        for _ in 0..<8 where !target.isHittable {
            app.swipeUp()
        }
        guard thenBack else { return }
        for _ in 0..<8 where !target.isHittable {
            app.swipeDown()
        }
    }

    private func attachScreenshot(of app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        attachment.name = name
        add(attachment)
    }
}
