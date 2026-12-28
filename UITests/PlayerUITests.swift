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
        // Long enough to end up in the history.
        Thread.sleep(forTimeInterval: 4)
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
        app.tables.firstMatch.swipeDown()
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: 10))
        attachScreenshot(named: "history")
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

        miniPlayer.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 10))
        app.buttons["The Examples"].tap()
        let goToArtist = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Go to Artist'")).firstMatch
        XCTAssertTrue(goToArtist.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Go to Album'")).firstMatch.exists)
        // The song was played from an album.
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Go to Playlist'")).firstMatch.exists)
        attachScreenshot(named: "artist-menu")
        goToArtist.tap()
        XCTAssertTrue(app.buttons["Close"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Top Songs"].waitForExistence(timeout: 10))
    }

    /// The minimized tab bar keeps the button for the search.
    @MainActor
    func testSearchStaysAvailable() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "The tabs of an iPad do not minimize")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()

        let album = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Paper Lanterns'")).firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 30))
        album.tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
        app.buttons["Play"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
        app.swipeUp()
        XCTAssertTrue(app.buttons["Next"].waitForNonExistence(timeout: 10))
        attachScreenshot(named: "minimized-search")
        app.buttons["Search"].firstMatch.tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    func testSwipesSongsToTheQueue() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        func button(_ format: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: format)).firstMatch
        }

        let album = button("label BEGINSWITH 'Paper Lanterns'")
        XCTAssertTrue(album.waitForExistence(timeout: 30))
        album.tap()
        let song = button("label CONTAINS 'Song 2'")
        XCTAssertTrue(song.waitForExistence(timeout: 10))
        song.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
        button("label CONTAINS 'Song 1'").swipeRight(velocity: .slow)
        XCTAssertTrue(app.buttons["Play Next"].waitForExistence(timeout: 10))
        XCTAssertLessThan(app.buttons["Add to Queue"].frame.minX, app.buttons["Play Next"].frame.minX)
        attachScreenshot(named: "swipe-to-queue")
        app.buttons["Add to Queue"].tap()
        XCTAssertTrue(app.staticTexts["Added to Queue"].waitForExistence(timeout: 2))
        attachScreenshot(named: "queue-toast")
        XCTAssertTrue(app.buttons["Add to Queue"].waitForNonExistence(timeout: 10))

        song.tap()
        XCTAssertTrue(app.alerts.buttons["Clear Queue"].waitForExistence(timeout: 10))
        attachScreenshot(named: "clear-queue")
        app.alerts.buttons["Cancel"].tap()

        button("label BEGINSWITH 'Song 2, The Examples'").tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 10))
        app.buttons["Queue"].tap()
        XCTAssertTrue(app.buttons["Clear Queue"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Continue Playing"].exists)
        attachScreenshot(named: "queue")
        app.buttons["Clear Queue"].tap()
        XCTAssertTrue(app.buttons["Clear Queue"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Continue Playing"].exists)
    }

    @MainActor
    func testMenusOfASongFromAPlaylist() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        func button(_ title: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        }

        XCTAssertTrue(app.staticTexts["Recently Played"].waitForExistence(timeout: 30))
        for _ in 0..<6 where !(button("Evening Mix").exists && button("Evening Mix").isHittable) { app.swipeUp() }
        button("Evening Mix").tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
        app.buttons["Play"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
        // The playlist has a row with the same label as the mini player, and this tab has no songs.
        let inBar = app.tabBars.buttons["Downloads"]
        (inBar.exists ? inBar : app.buttons["Downloads"].firstMatch).tap()
        XCTAssertTrue(app.staticTexts["No Downloads"].waitForExistence(timeout: 10))
        XCTAssertTrue(button("Song 1, The Examples").waitForExistence(timeout: 10))
        button("Song 1, The Examples").tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 10))

        app.buttons["More"].firstMatch.tap()
        XCTAssertTrue(button("Add to Playlist").waitForExistence(timeout: 10))
        XCTAssertTrue(button("Create Station").exists)
        XCTAssertTrue(button("Go to Album").exists)
        attachScreenshot(named: "more-menu")
        button("Add to Playlist").tap()
        XCTAssertTrue(app.navigationBars["Add to Playlist"].waitForExistence(timeout: 10))
        XCTAssertTrue(button("Evening Mix").waitForExistence(timeout: 10))
        attachScreenshot(named: "add-to-playlist")
        button("Evening Mix").tap()
        XCTAssertTrue(app.navigationBars["Add to Playlist"].waitForNonExistence(timeout: 10))

        app.buttons["The Examples"].tap()
        XCTAssertTrue(button("Go to Playlist").waitForExistence(timeout: 10))
        XCTAssertLessThan(button("Go to Album").frame.minY, button("Go to Artist").frame.minY)
        XCTAssertLessThan(button("Go to Artist").frame.minY, button("Go to Playlist").frame.minY)
        button("Go to Playlist").tap()
        XCTAssertTrue(app.buttons["Close"].waitForNonExistence(timeout: 10))
    }

    /// An iPad on its side keeps the artwork and controls on screen next to a list.
    @MainActor
    func testWidePlayer() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Only on iPad")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()

        let album = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Paper Lanterns'")).firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 30))
        album.tap()
        let song = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Song 2'")).firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 10))
        song.tap()
        let miniPlayer = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Song 2, The Examples'")).firstMatch
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 10))
        miniPlayer.tap()

        let close = app.buttons["Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        // Elsewhere, this one is only in the queue.
        XCTAssertTrue(app.buttons["Repeat"].waitForExistence(timeout: 10))
        attachScreenshot(named: "now-playing-wide")
        app.buttons["Lyrics"].tap()
        let line = app.buttons["Line 1 of a made-up song"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(line.frame.minX, app.buttons["Repeat"].frame.maxX)
        attachScreenshot(named: "lyrics-wide")
        app.buttons["Queue"].tap()
        XCTAssertTrue(app.staticTexts["Continue Playing"].waitForExistence(timeout: 10))
        attachScreenshot(named: "up-next-wide")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))
    }
}
