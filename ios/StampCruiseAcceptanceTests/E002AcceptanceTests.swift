import XCTest

/// E-002-ios 受入テスト（QA 作成）。実装役のテストとは独立に、受入条件 1〜7・9・10 を UI とサーバーの両方から確かめる。
/// 文言・見出しの書式は受入条件のリテラルで比べ、StampCore を読まない（文言の誤りも検出するため）。
/// 接続先とテストユーザーは `LocalSupabase`（StampCruiseUITests と共有。D-302・D-303）。
///
/// 押印の回数（D-110・D-407 (qa PM)）: このクラスが 1 回の e2e で押す丸は 1 つだけ。
/// 未押印の多い側（ママ／ママ以外、同数ならママ以外）から選ぶので、実装役の UI テスト（ママ 1・ママ以外 1）と合わせて
/// seed の 6 つで `make verify` → `make e2e` の 2 回を、テストの実行順によらず回せる。
@MainActor
final class E002AcceptanceTests: XCTestCase {
    private typealias Screen = E002Screen
    private typealias Seed = E002Seed
    private typealias Text = E002Text

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // MARK: - 受入条件 1

    /// ママで起動すると、日付の見出しと「今日のやること」に 4 行が sort_order 順に並び、各行にアイコン・名前・
    /// 担当者のチップ・押印の丸があり、「早めに寝る」は担当者ごと（パパ・ママ・こども）に並ぶ。頻度は出ない
    func testHomeListsSeedRoutinesInSortOrder() {
        let app = Screen.launch(email: LocalSupabase.mamaEmail)
        Screen.waitForList(app)

        XCTAssertTrue(Screen.element("home.dateHeading", in: app).exists, "日付の見出しが無い")
        XCTAssertEqual(Screen.element("home.sectionTitle", in: app).label, Text.sectionTitle)

        let rows = Screen.rowsFromTop(app)
        XCTAssertEqual(rows.count, Seed.routines.count, "行の数")
        XCTAssertEqual(Screen.rowTitles(app), Seed.routines.map(\.title), "行の順")
        for (row, routine) in zip(rows, Seed.routines) {
            assertRow(row, matches: routine)
        }
        XCTAssertEqual(app.buttons.matching(identifier: "home.stampButton").count, 6, "丸の総数")

        let labels = Screen.allLabels(app)
        for word in ["毎日", "毎週", "毎月", "不定期", "daily", "weekly", "monthly", "irregular"] {
            XCTAssertFalse(labels.contains { $0.localizedCaseInsensitiveContains(word) }, "頻度が出ている: \(word)")
        }
        add(Screen.screenshot(of: app, name: "E-002-acceptance-home-before"))
    }

    private func assertRow(_ row: XCUIElement, matches routine: E002SeedRoutine) {
        let title = routine.title
        let icon = Screen.element("home.routineIcon", in: row)
        XCTAssertTrue(icon.exists, "\(title): アイコンが無い")
        XCTAssertEqual(icon.elementType, .image, "\(title): アイコンが画像でない")
        XCTAssertGreaterThan(icon.frame.width, 0, "\(title): アイコンの幅が 0")

        let chips = Screen.inScreenOrder(Screen.elements("home.assigneeChip", in: row))
        XCTAssertEqual(chips.map(\.label), routine.members, "\(title): 担当者のチップ（メンバーの固定順）")

        let buttons = Screen.inScreenOrder(row.buttons.matching(identifier: "home.stampButton"))
        XCTAssertEqual(buttons.map(\.label), routine.members.map { "\(title) \($0)" }, "\(title): 押印の丸")
        for button in buttons {
            XCTAssertTrue(button.isHittable, "\(button.label): 押せる位置に無い")
            let value = button.value as? String ?? "nil"
            XCTAssertTrue([Text.unstamped, Text.stamped].contains(value), "\(button.label): value が違う: \(value)")
        }
        // 担当者ごとに、チップと丸が同じ高さで組になる
        for (chip, button) in zip(chips, buttons) {
            XCTAssertLessThan(abs(chip.frame.midY - button.frame.midY), button.frame.height, "\(title): チップと丸が組でない")
        }
    }

    // MARK: - 受入条件 2・3・4

    /// 未押印の丸を 1 つ押すと、その丸だけが押印済みになり、並びは変わらない。サーバーには
    /// （routine, member, サーバーの今日）の stamp が 1 つ増え、client_id と押した人（ママ）が記録され、残高が +1。
    /// 起動し直しても押印済みのまま。選んだ丸がママ以外なら代理押印（受入条件 4）
    func testStampOneSlotPersistsAcrossRelaunch() async throws {
        let api = try await ServerReader.signIn(email: LocalSupabase.mamaEmail)
        let today = try await api.familyToday()
        let stampsBefore = try await api.stamps(date: today)
        let balanceBefore = try await api.energyBalance()

        let app = Screen.launch(email: LocalSupabase.mamaEmail)
        Screen.waitForList(app)
        let valuesBefore = Screen.stampValues(app)
        let titlesBefore = Screen.rowTitles(app)
        XCTAssertEqual(Set(valuesBefore.keys), Set(Seed.slots.keys), "丸の label")

        // 画面の押印済み＝サーバーの今日の stamps（サーバーが正）
        let onServer = Set(stampsBefore.map { E002SlotID(routineId: $0.routineId, memberId: $0.memberId) })
        let onScreen = Set(valuesBefore.filter { $0.value == Text.stamped }.compactMap { Seed.slots[$0.key] })
        XCTAssertEqual(onScreen, onServer, "画面の押印済みがサーバーと違う")

        let label = try XCTUnwrap(Seed.chooseSlot(valuesBefore), Text.exhausted)
        let slot = try XCTUnwrap(Seed.slots[label])

        Screen.stampButton(label, in: app).tap()
        Screen.waitForValue(Text.stamped, of: Screen.stampButton(label, in: app), "押した丸が押印済みにならない: \(label)")
        var expected = valuesBefore
        expected[label] = Text.stamped
        XCTAssertEqual(Screen.stampValues(app), expected, "押した丸以外の状態が変わった")
        XCTAssertEqual(Screen.rowTitles(app), titlesBefore, "行の並びが変わった")
        add(Screen.screenshot(of: app, name: "E-002-acceptance-home-after"))

        let added = try await assertStampRecorded(
            slot, today: today, before: stampsBefore, balanceBefore: balanceBefore
        )

        // 受入条件 3: 終了して起動し直しても押印済み（サーバーから読み直す）
        app.terminate()
        app.launch()
        Screen.waitForList(app)
        Screen.waitForValue(Text.stamped, of: Screen.stampButton(label, in: app), "起動し直すと押印済みでない: \(label)")
        XCTAssertEqual(Screen.stampValues(app), expected, "起動し直した後の丸の状態")

        // 受入条件 4: 代理押印（seed 直後の run では必ずママ以外を選ぶ）
        if slot.memberId != Seed.mama {
            XCTAssertNotEqual(added.memberId, added.createdBy, "代理押印が記録されていない")
        } else {
            // 代理押印は seed 直後の run で確認する
            XCTContext.runActivity(named: "ママ以外の未押印が少ない run なのでママの丸を押した") { _ in }
        }
    }

    /// サーバーに stamp RPC の結果がある（直接の INSERT はできない＝D-200）
    private func assertStampRecorded(
        _ slot: E002SlotID, today: String, before: [ServerStampRow], balanceBefore: Int
    ) async throws -> ServerStampRow {
        let api = try await ServerReader.signIn(email: LocalSupabase.mamaEmail)
        let after = try await api.stamps(date: today)
        XCTAssertEqual(after.count, before.count + 1, "stamps が 1 行だけ増えていない")
        let added = try XCTUnwrap(
            after.first { $0.routineId == slot.routineId && $0.memberId == slot.memberId },
            "押した丸の stamp がサーバーに無い"
        )
        XCTAssertEqual(added.date, today, "date がサーバーの今日でない")
        XCTAssertNotNil(UUID(uuidString: added.clientId), "client_id が uuid でない: \(added.clientId)")
        XCTAssertFalse(before.contains { $0.clientId == added.clientId }, "client_id が既存の押印と同じ")
        XCTAssertEqual(added.createdBy, Seed.mama, "押した人がママで記録されていない")
        let balanceAfter = try await api.energyBalance()
        XCTAssertEqual(balanceAfter, balanceBefore + 1, "残高が +1 されていない")
        return added
    }

    // MARK: - 受入条件 5

    /// 日付の見出しは、サーバーの family_today を「12月1日(火)」の形にしたもの
    func testDateHeadingIsServerFamilyToday() async throws {
        let api = try await ServerReader.signIn(email: LocalSupabase.mamaEmail)
        let today = try await api.familyToday()

        let app = Screen.launch(email: LocalSupabase.mamaEmail)
        let heading = Screen.element("home.dateHeading", in: app)
        XCTAssertTrue(heading.waitForExistence(timeout: Screen.timeout), "日付の見出しが出ない")

        XCTAssertEqual(heading.label, try Seed.heading(isoDate: today), "見出しがサーバーの今日と違う（today=\(today)）")
        let pattern = #"^(1[0-2]|[1-9])月([1-9]|[12][0-9]|3[01])日\([日月火水木金土]\)$"#
        XCTAssertNotNil(heading.label.range(of: pattern, options: .regularExpression), "書式が違う: \(heading.label)")
    }

    /// 自前の書式計算そのものの確認（スライド 01 の「12月1日(火)」）
    func testHeadingFormatterMatchesSlideExample() throws {
        XCTAssertEqual(try Seed.heading(isoDate: "2026-12-01"), "12月1日(火)")
        XCTAssertEqual(try Seed.heading(isoDate: "2027-01-03"), "1月3日(日)")
    }

    // MARK: - 受入条件 6

    /// ルーティン 0 件の家族（からっぽ家族）は「今日のやることはまだありません」を出し、クラッシュ・空白画面にならない
    func testEmptyFamilyShowsEmptyMessage() {
        let app = Screen.launch(email: LocalSupabase.emptyFamilyEmail)
        let message = Screen.element("home.emptyMessage", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: Screen.timeout), "空の状態の文言が出ない")
        XCTAssertEqual(message.label, Text.empty)
        XCTAssertTrue(message.isHittable, "空の状態の文言が見える位置に無い")

        XCTAssertTrue(Screen.element("home.dateHeading", in: app).exists, "空の状態で日付の見出しが無い")
        XCTAssertEqual(Screen.element("home.sectionTitle", in: app).label, Text.sectionTitle)
        XCTAssertEqual(Screen.elements("home.routineRow", in: app).count, 0)
        XCTAssertEqual(app.buttons.matching(identifier: "home.stampButton").count, 0)
        XCTAssertFalse(Screen.element("home.offlineMessage", in: app).exists, "空の状態でオフライン表示が出た")
        XCTAssertEqual(app.state, .runningForeground, "クラッシュした")
        add(Screen.screenshot(of: app, name: "E-002-acceptance-home-empty"))
    }

    // MARK: - 受入条件 7

    /// 接続先に届かないと、一覧の代わりに案内と「もう一度」を出す。もう一度を押しても届かなければ同じ表示
    func testUnreachableServerShowsGentleOfflineAndRetry() {
        let app = Screen.launch(email: LocalSupabase.mamaEmail, url: LocalSupabase.unreachableURL)
        assertOffline(app)
        add(Screen.screenshot(of: app, name: "E-002-acceptance-home-offline"))

        app.buttons["home.retryButton"].tap()
        assertOffline(app)
    }

    private func assertOffline(_ app: XCUIApplication) {
        let message = Screen.element("home.offlineMessage", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: Screen.timeout), "つながらないときの文言が出ない")
        XCTAssertEqual(message.label, Text.offline)
        XCTAssertTrue(message.isHittable, "文言が見える位置に無い")

        let retry = app.buttons["home.retryButton"]
        XCTAssertTrue(retry.waitForExistence(timeout: Screen.timeout), "「もう一度」ボタンが出ない")
        XCTAssertEqual(retry.label, Text.retry)
        XCTAssertTrue(retry.isHittable, "「もう一度」が押せない")

        // 一覧の代わり: 行も丸も出さない（押せる丸が無い＝未送信キューを作る入口が無い）
        XCTAssertEqual(Screen.elements("home.routineRow", in: app).count, 0)
        XCTAssertEqual(app.buttons.matching(identifier: "home.stampButton").count, 0)
        XCTAssertFalse(Screen.element("home.signInPending", in: app).exists, "届かないのに「ログインは準備中です」")

        // 警告の言い方をしない（D-026・D-040）
        let labels = Screen.allLabels(app)
        for word in ["エラー", "失敗", "警告", "できません", "×", "Error"] {
            XCTAssertFalse(labels.contains { $0.contains(word) }, "警告の言い方: \(word)")
        }
        XCTAssertEqual(app.state, .runningForeground)
    }

    // MARK: - 受入条件 9（DEBUG ビルドの経路）

    /// launch environment に資格情報が無いと「ログインは準備中です」（サインインしない）
    func testWithoutCredentialsShowsSignInPending() {
        let app = XCUIApplication()
        app.launchEnvironment = [:]
        app.launch()
        assertSignInPending(app)
    }

    /// 4 つのうち 1 つでも欠ければサインインしない（パスワードなし）
    func testWithoutPasswordShowsSignInPending() {
        var environment = LocalSupabase.launchEnvironment(email: LocalSupabase.mamaEmail)
        environment["STAMPCRUISE_TEST_PASSWORD"] = nil
        let app = XCUIApplication()
        app.launchEnvironment = environment
        app.launch()
        assertSignInPending(app)
    }

    private func assertSignInPending(_ app: XCUIApplication) {
        let pending = Screen.element("home.signInPending", in: app)
        XCTAssertTrue(pending.waitForExistence(timeout: Screen.timeout), "「ログインは準備中です」が出ない")
        XCTAssertEqual(pending.label, Text.signInPending)
        XCTAssertFalse(Screen.element("home.routineRow", in: app).exists, "サインインしていないのに一覧が出た")
        XCTAssertFalse(Screen.element("home.offlineMessage", in: app).exists, "サインインを試みた（オフライン表示）")
    }
}
