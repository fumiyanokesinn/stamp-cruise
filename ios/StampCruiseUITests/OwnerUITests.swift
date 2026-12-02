import XCTest

/// E-010-ios の持ち主の選択の UI テスト。要素は D-306 の識別子で探す。
/// 表示名・文言・seed の値は、アプリの実装と独立にリテラルで確かめる。
/// テスト家族の丸は E-002-ios の繰り返し実行に使うので、このクラスは丸を押さない。
@MainActor
final class OwnerUITests: XCTestCase {
    private let timeout: TimeInterval = 15

    private let title = "この iPhone はどちら？"
    private let guidance = "この iPhone を使う人をえらんでね"
    private let rejected = "アカウントの設定が合わないみたい。Mac から入れ直してね"
    private let notConfigured = "この iPhone の設定がまだみたい。Mac から入れ直してね"
    private let offlineText = "つながらないみたい。つながったらもう一度ためしてね"
    private let appName = "スタンプクルーズ"

    private let seedTitles = ["水を飲む", "ストレッチ", "早めに寝る", "絵本を読む"]
    private let seedStampLabels = [
        "水を飲む ママ", "ストレッチ パパ", "早めに寝る パパ", "早めに寝る ママ", "早めに寝る こども", "絵本を読む ママ"
    ]

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // MARK: - 条件 1

    func testFirstLaunchShowsTwoEqualChoices() {
        let app = launchOwnerApp(reset: true)

        let titleText = element("owner.title", in: app)
        XCTAssertTrue(titleText.waitForExistence(timeout: timeout), "見出しが出ない")
        XCTAssertEqual(titleText.label, title)
        let guidanceText = element("owner.guidance", in: app)
        XCTAssertTrue(guidanceText.waitForExistence(timeout: timeout), "説明が出ない")
        XCTAssertEqual(guidanceText.label, guidance)

        let choices = choiceButtons(app)
        XCTAssertEqual(choices.count, 2)
        XCTAssertEqual(choices.map(\.label), ["パパ", "ママ"], "上か左から パパ、ママ")
        XCTAssertEqual(choices[0].frame.width, choices[1].frame.width, accuracy: 1, "2 つの幅が違う")
        XCTAssertEqual(choices[0].frame.height, choices[1].frame.height, accuracy: 1, "2 つの高さが違う")

        for word in ["ログイン", "サインアップ", "家族", "招待", "準備中"] {
            XCTAssertFalse(allLabels(app).contains { $0.contains(word) }, "選択の画面に出ない文字: \(word)")
        }
        attachScreenshot(of: app, name: "owner-choice")
    }

    // MARK: - 条件 2

    func testChoosingMamaShowsSeedHomeForMama() {
        let app = launchOwnerApp(reset: true)
        chooseMama(in: app)

        assertSeedHome(app)
        assertCurrentOwnerIsMama(app)
        attachScreenshot(of: app, name: "owner-home")
    }

    // MARK: - 条件 3

    func testChoiceSurvivesRelaunch() {
        let app = launchOwnerApp(reset: true)
        chooseMama(in: app)
        assertSeedHome(app)

        app.terminate()
        let relaunched = launchOwnerApp()
        assertSeedHome(relaunched)
        XCTAssertFalse(element("owner.choice", in: relaunched).exists, "選択の画面を経た")
        assertCurrentOwnerIsMama(relaunched)
    }

    // MARK: - 条件 4

    func testBrokenSessionSignsInAgainWithoutChoosing() {
        let app = launchOwnerApp(reset: true)
        chooseMama(in: app)
        assertSeedHome(app)

        app.terminate()
        let relaunched = launchOwnerApp(sessionBreak: true)
        assertSeedHome(relaunched)
        XCTAssertFalse(element("owner.choice", in: relaunched).exists, "選択の画面を経た")
        assertCurrentOwnerIsMama(relaunched)
    }

    // MARK: - 条件 5

    func testWrongPasswordShowsRejectionAndStaysOnChoice() {
        let app = launchOwnerApp(reset: true, mamaPassword: LocalSupabase.wrongPassword)
        chooseMama(in: app)

        let message = element("owner.message", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: timeout), "拒否の文言が出ない")
        XCTAssertEqual(message.label, rejected)
        assertStillChoosing(app)
        assertNoAlarmingWords(app)
        attachScreenshot(of: app, name: "owner-error")

        // もう一度選べる: パパのパスワードは正しいので、押すとホームが出る
        choose("パパ", in: app)
        assertSeedHome(app)
        assertCurrentOwner(LocalSupabase.papaAuthID, in: app)
    }

    func testWithoutAccountsShowsNotConfigured() {
        let app = XCUIApplication()
        app.launch()

        let message = element("owner.missingMessage", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: timeout), "「設定がまだ」の文言が出ない")
        XCTAssertEqual(message.label, notConfigured)
        let appName = app.staticTexts[appName]
        XCTAssertTrue(appName.waitForExistence(timeout: timeout), "アプリ名が出ない")
        XCTAssertTrue(appName.isHittable, "アプリ名が見える位置に無い")
        XCTAssertFalse(element("owner.choice", in: app).exists, "選択肢が出た")
        assertNoAlarmingWords(app)
        attachScreenshot(of: app, name: "owner-missing")
    }

    // MARK: - 条件 6

    func testUnreachableServerOnChoiceShowsOfflineAndStaysOnChoice() {
        let app = launchOwnerApp(reset: true, url: LocalSupabase.unreachableURL)
        chooseMama(in: app)

        let message = element("owner.message", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: timeout), "つながらないときの文言が出ない")
        XCTAssertEqual(message.label, offlineText)
        assertStillChoosing(app)
        assertNoAlarmingWords(app)
        attachScreenshot(of: app, name: "owner-offline")

        // もう一度選べる: 同じ文言がまた出て、選択の画面に残る
        choose("ママ", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: timeout), "2 回目も文言が出ない")
        XCTAssertEqual(message.label, offlineText)
        assertStillChoosing(app)
    }

    func testChosenLaunchWithUnreachableServerShowsHomeOffline() {
        let app = launchOwnerApp(reset: true)
        chooseMama(in: app)
        assertSeedHome(app)

        app.terminate()
        let relaunched = launchOwnerApp(url: LocalSupabase.unreachableURL)
        let offline = element("home.offlineMessage", in: relaunched)
        XCTAssertTrue(offline.waitForExistence(timeout: timeout), "通信失敗の表示が出ない")
        XCTAssertEqual(offline.label, offlineText)
        XCTAssertTrue(relaunched.buttons["home.retryButton"].waitForExistence(timeout: timeout), "もう一度が出ない")
        XCTAssertFalse(element("owner.choice", in: relaunched).exists, "選択の画面を経た")
    }

    // MARK: - D-307 (1)

    func testChosenLaunchRejectedShowsMessageAndRetryWithoutChoosing() {
        let app = launchOwnerApp(reset: true)
        chooseMama(in: app)
        assertSeedHome(app)

        app.terminate()
        let relaunched = launchOwnerApp(sessionBreak: true, mamaPassword: LocalSupabase.wrongPassword)
        let message = element("owner.message", in: relaunched)
        XCTAssertTrue(message.waitForExistence(timeout: timeout), "拒否の文言が出ない")
        XCTAssertEqual(message.label, rejected)
        XCTAssertTrue(relaunched.buttons["home.retryButton"].waitForExistence(timeout: timeout), "もう一度が出ない")
        XCTAssertFalse(element("owner.choice", in: relaunched).exists, "選択の画面に戻った")
        XCTAssertFalse(element("home.offlineMessage", in: relaunched).exists, "届かない表示が出た")
    }

    // MARK: - 起動と要素

    private func launchOwnerApp(
        reset: Bool = false,
        sessionBreak: Bool = false,
        url: String = LocalSupabase.url,
        mamaPassword: String = LocalSupabase.password
    ) -> XCUIApplication {
        var environment = LocalSupabase.ownerEnvironment(url: url, mamaPassword: mamaPassword)
        if reset { environment["STAMPCRUISE_OWNER_RESET"] = "1" }
        if sessionBreak { environment["STAMPCRUISE_SESSION_BREAK"] = "1" }
        let app = XCUIApplication()
        app.launchEnvironment = environment
        app.launch()
        return app
    }

    private func elements(_ identifier: String, in container: XCUIElement) -> XCUIElementQuery {
        container.descendants(matching: .any).matching(identifier: identifier)
    }

    private func element(_ identifier: String, in container: XCUIElement) -> XCUIElement {
        elements(identifier, in: container).firstMatch
    }

    /// 選択肢のボタン（画面上の上から下、同じ高さなら左から右）
    private func choiceButtons(_ app: XCUIApplication) -> [XCUIElement] {
        XCTAssertTrue(element("owner.choice", in: app).waitForExistence(timeout: timeout), "選択肢が出ない")
        return app.buttons.matching(identifier: "owner.choice").allElementsBoundByIndex.sorted { first, second in
            if abs(first.frame.midY - second.frame.midY) > 1 {
                return first.frame.midY < second.frame.midY
            }
            return first.frame.minX < second.frame.minX
        }
    }

    private func chooseMama(in app: XCUIApplication) {
        choose("ママ", in: app)
    }

    private func choose(_ name: String, in app: XCUIApplication) {
        let button = app.buttons.matching(identifier: "owner.choice").matching(
            NSPredicate(format: "label == %@", name)
        ).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: timeout), "\(name)の選択肢が出ない")
        button.tap()
    }

    private func allLabels(_ app: XCUIApplication) -> [String] {
        (app.staticTexts.allElementsBoundByIndex + app.buttons.allElementsBoundByIndex).map(\.label)
    }

    // MARK: - 確認

    /// seed の 4 行と 6 つの丸が出ている（丸は押さない）
    private func assertSeedHome(_ app: XCUIApplication) {
        XCTAssertTrue(element("home.routineRow", in: app).waitForExistence(timeout: timeout), "ホームの行が出ない")
        let titles = elements("home.routineRow", in: app)
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map { element("home.routineTitle", in: $0).label }
        XCTAssertEqual(titles, seedTitles)

        let stampLabels = app.buttons.matching(identifier: "home.stampButton").allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(Set(stampLabels), Set(seedStampLabels))
        XCTAssertEqual(stampLabels.count, seedStampLabels.count)
    }

    private func assertCurrentOwnerIsMama(_ app: XCUIApplication) {
        assertCurrentOwner(LocalSupabase.mamaAuthID, in: app)
    }

    private func assertCurrentOwner(_ authID: String, in app: XCUIApplication) {
        let current = element("owner.current", in: app)
        XCTAssertTrue(current.waitForExistence(timeout: timeout), "owner.current が無い")
        XCTAssertEqual(current.value as? String, authID)
    }

    /// 選択の画面に残り、2 つとも押せる
    private func assertStillChoosing(_ app: XCUIApplication) {
        let choices = choiceButtons(app)
        XCTAssertEqual(choices.map(\.label), ["パパ", "ママ"])
        for choice in choices {
            XCTAssertTrue(choice.isEnabled, "押せない: \(choice.label)")
            XCTAssertTrue(choice.isHittable, "押せない: \(choice.label)")
        }
        XCTAssertEqual(elements("home.routineRow", in: app).count, 0)
    }

    private func assertNoAlarmingWords(_ app: XCUIApplication) {
        let labels = allLabels(app)
        for word in ["エラー", "失敗", "警告", "できません", "×"] {
            XCTAssertFalse(labels.contains { $0.contains(word) }, "警告の言い方: \(word)")
        }
    }

    private func attachScreenshot(of app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        attachment.name = name
        add(attachment)
    }
}
