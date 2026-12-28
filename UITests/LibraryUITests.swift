import XCTest

final class LibraryUITests: XCTestCase {
    @MainActor
    func testTabs() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Recently Played"].waitForExistence(timeout: 30))

        tab("Library", in: app).tap()
        XCTAssertTrue(app.buttons["Artists"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Recently Added"].exists)
        attachScreenshot(named: "library")
        let ember = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ember'")).firstMatch
        for _ in 0..<4 where !(ember.exists && ember.isHittable) { app.swipeUp() }
        ember.press(forDuration: 1)
        app.buttons["Pin Album"].tap()
        for _ in 0..<4 where !app.buttons["Songs"].isHittable { app.swipeDown() }
        // The pin comes before the card among the latest albums.
        XCTAssertTrue(ember.waitForExistence(timeout: 10))
        attachScreenshot(named: "library-pin")
        ember.press(forDuration: 1)
        app.buttons["Unpin Album"].tap()
        XCTAssertTrue(app.buttons["Unpin Album"].waitForNonExistence(timeout: 10))
        app.buttons["Songs"].tap()
        XCTAssertTrue(app.navigationBars["Songs"].waitForExistence(timeout: 10))
        attachScreenshot(named: "songs")
        XCTAssertTrue(app.buttons["Shuffle"].waitForExistence(timeout: 10))
        let letters = app.descendants(matching: .any)["Alphabetical Index"]
        XCTAssertTrue(letters.exists)
        XCTAssertTrue(app.staticTexts["S"].exists)
        app.buttons["Sort"].tap()
        app.buttons["Most Played"].tap()
        XCTAssertTrue(letters.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["S"].exists)
        app.buttons["Sort"].tap()
        app.buttons["Title"].tap()
        XCTAssertTrue(letters.waitForExistence(timeout: 10))
        let song = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Song 1'")).firstMatch
        song.press(forDuration: 1)
        app.buttons["Pin Song"].tap()

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Song 1"].waitForExistence(timeout: 10))
        attachScreenshot(named: "library-pinned-song")
        app.buttons["Song 1"].press(forDuration: 1)
        app.buttons["Unpin Song"].tap()
        XCTAssertTrue(app.buttons["Song 1"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Genres"].waitForExistence(timeout: 10))
        app.buttons["Genres"].tap()
        XCTAssertTrue(app.navigationBars["Genres"].waitForExistence(timeout: 10))
        attachScreenshot(named: "genres")
        app.buttons["Indie"].tap()
        XCTAssertTrue(app.navigationBars["Indie"].waitForExistence(timeout: 10))
        attachScreenshot(named: "genre")

        tab("Downloads", in: app).tap()
        XCTAssertTrue(app.staticTexts["No Downloads"].waitForExistence(timeout: 10))
        attachScreenshot(named: "downloads")

        tab("Search", in: app).tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("ember")
        let album = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ember'")).firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 10))
        attachScreenshot(named: "search")

        album.tap()
        XCTAssertTrue(app.staticTexts["Disc 1"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        app.buttons["Clear text"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Recently Searched"].waitForExistence(timeout: 10))
        XCTAssertTrue(album.exists)
        attachScreenshot(named: "recent-searches")
        app.buttons["Clear Recent Searches"].tap()
        XCTAssertTrue(app.staticTexts["Recently Searched"].waitForNonExistence(timeout: 10))
    }

    /// iPhone has the tabs in a tab bar, iPad may show them elsewhere.
    @MainActor
    private func tab(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        return inBar.exists ? inBar : app.buttons[title].firstMatch
    }
}
