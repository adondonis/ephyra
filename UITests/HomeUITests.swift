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

        app.buttons["Sort"].tap()
        XCTAssertTrue(app.buttons["Recently Updated"].waitForExistence(timeout: 10))
        attachScreenshot(named: "playlists-sort")
        app.buttons["Recently Updated"].tap()
        app.buttons["New Playlist"].tap()
        XCTAssertTrue(app.alerts["New Playlist"].waitForExistence(timeout: 10))
        attachScreenshot(named: "new-playlist")
        app.alerts.buttons["Cancel"].tap()

        let search = app.searchFields["Search Playlists"]
        // It may take a pull to show.
        if !search.waitForExistence(timeout: 5) || !search.isHittable { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("evening")
        XCTAssertTrue(app.buttons["Favorite Songs"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Evening Mix"].exists)
        attachScreenshot(named: "playlists-search")
    }
}
