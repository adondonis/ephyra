import XCTest

final class DownloadsUITests: XCTestCase {
    @MainActor
    func testDownloadsAndRemovesAnAlbum() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        func button(_ title: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        }

        XCTAssertTrue(button("Paper Lanterns").waitForExistence(timeout: 30))
        button("Paper Lanterns").tap()
        XCTAssertTrue(app.buttons["Download"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Download"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Remove Download"].waitForExistence(timeout: 20))
        attachScreenshot(named: "album-downloaded")

        let inBar = app.tabBars.buttons["Downloads"]
        (inBar.exists ? inBar : app.buttons["Downloads"].firstMatch).tap()
        XCTAssertTrue(app.buttons["Songs"].waitForExistence(timeout: 10))
        attachScreenshot(named: "downloads-album")
        button("Paper Lanterns").tap()

        // The other tests expect no downloads.
        XCTAssertTrue(app.buttons["Remove Download"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Remove Download"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Remove this download?"].waitForExistence(timeout: 10))
        app.buttons["Remove Download"].allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.buttons["Download"].firstMatch.waitForExistence(timeout: 10))
    }
}
