import XCTest

final class HomeUITests: XCTestCase {
    @MainActor
    func testShowsSectionsAndFullLists() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Recently Played"].waitForExistence(timeout: 30))
        attachScreenshot(named: "home")

        let playlists = app.buttons["Playlists"]
        for _ in 0..<5 where !playlists.isHittable {
            app.swipeUp()
        }
        attachScreenshot(named: "home-bottom")
        playlists.tap()
        XCTAssertTrue(app.navigationBars["Playlists"].waitForExistence(timeout: 10))
        attachScreenshot(named: "playlists")
    }
}
