import XCTest

final class SettingsUITests: XCTestCase {
    @MainActor
    func testChangesSettings() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Recently Added"].waitForExistence(timeout: 30))
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        attachScreenshot(named: "settings")

        for page in ["Music Libraries", "Audio Quality", "Downloads", "Playback", "Lyrics", "Storage & Privacy", "About"] {
            app.buttons[page].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[page].waitForExistence(timeout: 10))
            attachScreenshot(named: "settings-\(page)")
            app.navigationBars[page].buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        }

        app.buttons["Appearance"].firstMatch.tap()
        let recentlyAdded = app.switches["Recently Added"]
        XCTAssertTrue(recentlyAdded.waitForExistence(timeout: 10))
        attachScreenshot(named: "settings-Appearance")
        // The switch itself, because the row around it does not react.
        recentlyAdded.switches.firstMatch.tap()
        app.navigationBars["Appearance"].buttons.firstMatch.tap()
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Recently Played"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Recently Added"].exists)
    }
}
