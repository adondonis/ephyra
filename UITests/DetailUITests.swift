import XCTest

final class DetailUITests: XCTestCase {
    @MainActor
    func testAlbumSeparatesDiscs() {
        let app = launchDemo()
        open("Paper Lanterns", in: app)
        XCTAssertTrue(app.staticTexts["Disc 1"].waitForExistence(timeout: 10))
        attachScreenshot(named: "album")
        card("A made-up album", in: app).tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 10))
        attachScreenshot(named: "album-overview")
        app.buttons["Close"].tap()
        scroll(to: app.staticTexts["Disc 2"], in: app)
        attachScreenshot(named: "album-bottom")
    }

    @MainActor
    func testArtistNameOnAnAlbumOpensTheirPage() {
        let app = launchDemo()
        open("Paper Lanterns", in: app)
        let artist = app.buttons["The Examples"]
        XCTAssertTrue(artist.waitForExistence(timeout: 10))
        artist.tap()
        XCTAssertTrue(app.buttons["Top Songs"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testSongMenu() {
        let app = launchDemo()
        open("Paper Lanterns", in: app)
        XCTAssertTrue(app.staticTexts["Disc 1"].waitForExistence(timeout: 10))
        app.collectionViews.buttons["More"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Create Station"].waitForExistence(timeout: 10))
        for title in ["Share", "Pin Song", "Add to Playlist"] {
            XCTAssertTrue(app.buttons[title].exists, title)
        }
        XCTAssertFalse(card("Go to", in: app).exists)
        attachScreenshot(named: "song-menu")
        app.buttons["Add to Playlist"].tap()
        XCTAssertTrue(app.navigationBars["Add to Playlist"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testAlbumLinksToOthersByTheArtist() {
        let app = launchDemo()
        open("Paper Lanterns", in: app)
        XCTAssertTrue(app.staticTexts["Disc 1"].waitForExistence(timeout: 10))
        scroll(to: card("Northbound", in: app), in: app)
        XCTAssertTrue(app.staticTexts["More by The Examples"].exists)
        attachScreenshot(named: "album-more")
        open("Northbound", in: app)
        XCTAssertTrue(app.staticTexts["Northbound"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Disc 1"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testArtistPage() {
        let app = launchDemo()
        open("Paper Lanterns", in: app)
        XCTAssertTrue(app.staticTexts["Disc 1"].waitForExistence(timeout: 10))
        app.navigationBars.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Go to Artist"].waitForExistence(timeout: 10))
        for title in ["Favorite", "Share", "Pin Album", "Add to Playlist", "Play Next"] {
            XCTAssertTrue(app.buttons[title].exists, title)
        }
        attachScreenshot(named: "album-menu")
        app.buttons["Go to Artist"].tap()
        XCTAssertTrue(app.buttons["Top Songs"].waitForExistence(timeout: 10))
        attachScreenshot(named: "artist")
        scroll(to: app.staticTexts["Similar Artists"], in: app)
        XCTAssertTrue(app.staticTexts["Albums"].exists)
        attachScreenshot(named: "artist-bottom")
        open("The Samples", in: app)
        XCTAssertTrue(app.staticTexts["The Samples"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testPlaylistShowsRepeatedSongs() {
        let app = launchDemo()
        scroll(to: card("Evening Mix", in: app), in: app)
        open("Evening Mix", in: app)
        XCTAssertTrue(row("Song 1,", in: app).waitForExistence(timeout: 10))
        attachScreenshot(named: "playlist")
        // The summary appears only below the last song.
        scroll(to: app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '12 songs,'")).firstMatch, in: app)
        attachScreenshot(named: "playlist-bottom")
    }

    @MainActor
    func testEditsAPlaylist() {
        let app = launchDemo()
        scroll(to: card("Evening Mix", in: app), in: app)
        open("Evening Mix", in: app)
        XCTAssertTrue(row("Song 1,", in: app).waitForExistence(timeout: 10))
        app.navigationBars.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Edit Playlist"].waitForExistence(timeout: 10))
        attachScreenshot(named: "playlist-menu")
        app.buttons["Edit Playlist"].tap()
        XCTAssertTrue(app.navigationBars["Edit Playlist"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Change Cover"].exists)
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        let name = app.textFields["Name"]
        name.tap()
        name.typeText(" 2")
        attachScreenshot(named: "playlist-editor")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Edit Playlist"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Evening Mix 2"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testFavoriteSongsAreAPlaylist() {
        let app = launchDemo()
        scroll(to: card("Favorite Songs", in: app), in: app)
        open("Favorite Songs", in: app)
        XCTAssertTrue(row("Song 1,", in: app).waitForExistence(timeout: 10))
        attachScreenshot(named: "favorite-songs")
    }

    @MainActor
    private func launchDemo() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Recently Played"].waitForExistence(timeout: 30))
        return app
    }

    @MainActor
    private func card(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    @MainActor
    private func row(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    @MainActor
    private func open(_ title: String, in app: XCUIApplication) {
        let card = card(title, in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
    }

    @MainActor
    private func scroll(to element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(element.exists)
    }
}
