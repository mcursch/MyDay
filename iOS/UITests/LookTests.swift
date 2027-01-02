import XCTest

/// Walks through the app with made-up data. Set TEST_RUNNER_SHOTS to a folder on the Mac to keep the pictures.
@MainActor
final class LookTests: XCTestCase {
    private func launch(_ options: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "YES"] + options
        app.launch()
        return app
    }

    private func shoot(_ name: String) throws {
        Thread.sleep(forTimeInterval: 1.5)
        guard let folder = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }

    private func button(_ app: XCUIApplication, _ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    func testHabitsAndWater() throws {
        let app = launch("-scene", "night")
        XCTAssertTrue(app.staticTexts["47 days"].exists || app.descendants(matching: .any)["47 days in a row"].waitForExistence(timeout: 20))
        app.swipeUp()
        let skincare = button(app, "Skincare, Not yet")
        XCTAssertTrue(skincare.waitForExistence(timeout: 5))
        skincare.tap()
        XCTAssertTrue(button(app, "Skincare, Done, 47 day").waitForExistence(timeout: 5))
        button(app, "Meditation").tap()
        XCTAssertTrue(button(app, "Meditation, 10m / 10m").waitForExistence(timeout: 5))
        try shoot("2-habits")
        let pour = app.buttons["Pour a glass"]
        for _ in 0..<4 where !pour.isHittable { app.swipeUp() }
        for _ in 0..<5 { pour.tap() }
        XCTAssertTrue(app.staticTexts["5 of 8 glasses"].waitForExistence(timeout: 5))
        app.buttons["Take one glass back"].tap()
        XCTAssertTrue(app.staticTexts["4 of 8 glasses"].waitForExistence(timeout: 5))
        pour.tap()
        XCTAssertTrue(app.staticTexts["5 of 8 glasses"].waitForExistence(timeout: 5))
        try shoot("3-water")
        let goals = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Read, goal met on")).firstMatch
        for _ in 0..<5 where !goals.isHittable { app.swipeUp() }
        XCTAssertTrue(goals.isHittable)
        try shoot("3-goals")
        for _ in 0..<7 { app.swipeDown() }
        XCTAssertTrue(app.buttons["Settings"].isHittable)
        XCTAssertFalse(app.buttons["Add entry"].exists)
        try shoot("1-today")
        let time = app.buttons["Time Read"]
        for _ in 0..<4 where !time.isHittable { app.swipeUp(velocity: .slow) }
        time.tap()
        XCTAssertTrue(app.buttons["Stop timing Read"].waitForExistence(timeout: 5))
        app.buttons["Stop timing Read"].tap()
        app.buttons["Edit Sleep"].tap()
        XCTAssertTrue(app.navigationBars["Edit habit"].waitForExistence(timeout: 5))
        try shoot("4-edit")
    }

    func testOtherTabs() throws {
        for (n, tab) in ["events", "workouts", "journal", "finance"].enumerated() {
            let app = launch("-scene", "night", "-tab", tab)
            XCTAssertTrue(app.navigationBars[tab == "finance" ? "Finance" : tab == "journal" ? "Journals" : tab.capitalized].waitForExistence(timeout: 20))
            try shoot("\(n + 5)-\(tab)")
        }
    }

    /// Left on automatic, the colors follow the clock.
    func testClockSetsTheScene() throws {
        for (hour, tab) in [(6, "today"), (13, "events"), (18, "workouts"), (13, "finance"), (22, "today")] {
            let app = launch("-scene", "auto", "-clock", "\(hour)", "-tab", tab)
            XCTAssertTrue(app.navigationBars[tab.capitalized].waitForExistence(timeout: 20))
            try shoot("a-\(hour)-\(tab)")
        }
    }

    func testScenesAndSettings() throws {
        for (scene, theme) in [("dawn", "blossom"), ("day", "blossom"), ("dusk", "blossom"), ("night", "mono")] {
            let app = launch("-scene", scene, "-theme", theme)
            XCTAssertTrue(button(app, "Drink water").waitForExistence(timeout: 20))
            try shoot("9-\(scene)-\(theme)")
            if scene == "day" || scene == "dusk" {
                app.swipeUp()
                try shoot("9-\(scene)-habits")
                app.swipeUp(); app.swipeUp()
                try shoot("9-\(scene)-goals")
                for _ in 0..<5 { app.swipeDown() }
            }
            if theme == "mono" { continue }
            if scene == "dusk" {
                app.buttons["Settings"].tap()
                XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
                try shoot("9-settings")
            }
        }
    }
}
