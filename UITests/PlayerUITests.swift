import XCTest

final class PlayerUITests: XCTestCase {
    @MainActor
    func testPlaysAnAlbum() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()

        let album = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Paper Lanterns'")).firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 30))
        album.tap()
        let song = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Song 2'")).firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 10))
        song.tap()

        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
        attachScreenshot(named: "mini-player")
        app.buttons["Next"].tap()
        let miniPlayer = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Song 3, The Examples'")).firstMatch
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))
        miniPlayer.tap()

        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 10))
        attachScreenshot(named: "now-playing")
        XCTAssertTrue(app.staticTexts["320 kbps"].waitForExistence(timeout: 10))
        app.buttons["Queue"].tap()
        XCTAssertTrue(app.staticTexts["Continue Playing"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["From Paper Lanterns"].exists)
        app.buttons["Autoplay"].tap()
        attachScreenshot(named: "up-next")
        app.buttons["Lyrics"].tap()
        XCTAssertTrue(app.buttons["Line 1 of a made-up song"].waitForExistence(timeout: 10))
        attachScreenshot(named: "lyrics")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForNonExistence(timeout: 10))

        miniPlayer.swipeUp()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 10))
        app.buttons["Close"].swipeDown()
        XCTAssertTrue(app.buttons["Close"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(miniPlayer.isHittable)
    }
}
