import XCTest

final class NavigationUITests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        app.launch()
        sleep(2)
    }

    func testSearchAndNavigate() throws {
        // The sample data is already in the DB — search bar should be visible
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        screenshot("01_empty_search")

        // Type PAFA
        searchField.tap()
        searchField.typeText("PAFA")
        sleep(1)
        screenshot("02_search_results_pafa")

        // Tap the result
        XCTAssertTrue(app.staticTexts["PAFA"].waitForExistence(timeout: 3))
        app.staticTexts["PAFA"].tap()
        sleep(1)
        screenshot("03_approach_list")

        // Select ILS 2L
        XCTAssertTrue(app.staticTexts["ILS 2L"].waitForExistence(timeout: 3))
        app.staticTexts["ILS 2L"].tap()
        sleep(1)
        screenshot("04_fix_altitudes")
    }

    func testSearchByName() throws {
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        searchField.typeText("Fairbanks")
        sleep(1)
        screenshot("05_search_by_name")
    }

    private func screenshot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: URL(fileURLWithPath: "/tmp/\(name).png"))
    }
}
