import XCTest

final class SignInUITests: XCTestCase {
    @MainActor
    func testRejectsInsecureServerAddress() {
        let app = XCUIApplication()
        app.launch()

        let address = app.textFields["Server address"]
        XCTAssertTrue(address.waitForExistence(timeout: 30))
        attachScreenshot(named: "server-address")

        address.tap()
        address.typeText("http://example.com")
        app.buttons["Connect"].tap()
        XCTAssertTrue(app.staticTexts["Ephyra only connects over HTTPS."].waitForExistence(timeout: 10))
        attachScreenshot(named: "server-address-error")
    }
}
