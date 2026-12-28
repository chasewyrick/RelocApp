import XCTest

final class RelocUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["RELOC_SERVER_ADDRESS"] = "127.0.0.1:8464"
        app.launchEnvironment["RELOC_RESET_STATE"] = "1"
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - Helpers

    private func waitForConnected(timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line) {
        let status = app.staticTexts["serverStatusTitle"]
        XCTAssertTrue(status.waitForExistence(timeout: timeout), "Server status text never appeared", file: file, line: line)
        waitForLabel(status, equals: "Server connected", timeout: timeout, file: file, line: line)
    }

    private func waitForLabel(
        _ element: XCUIElement,
        equals expected: String,
        timeout: TimeInterval = 15,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let predicate = NSPredicate(format: "label == %@", expected)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        if result != .completed {
            XCTFail("Expected label \"\(expected)\" but got \"\(element.label)\"", file: file, line: line)
        }
    }

    private func waitForLabelContaining(
        _ element: XCUIElement,
        _ text: String,
        timeout: TimeInterval = 15,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        if result != .completed {
            XCTFail("Expected label containing \"\(text)\" but got \"\(element.label)\"", file: file, line: line)
        }
    }

    private func waitForDisappearance(
        _ element: XCUIElement,
        timeout: TimeInterval = 8,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        if result != .completed {
            XCTFail("Element \(element) still exists", file: file, line: line)
        }
    }

    /// Drags along the left margin (over the scroll background) so the
    /// ScrollView scrolls even when the map fills the middle of the screen.
    private func scrollUp() {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.72))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.32))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.05)
        usleep(500_000)
    }

    @discardableResult
    private func scrollTo(
        _ element: XCUIElement,
        maxSwipes: Int = 10,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> Bool {
        for _ in 0..<maxSwipes {
            if element.exists && element.isHittable {
                return true
            }
            scrollUp()
        }
        let ok = element.exists && element.isHittable
        if !ok {
            XCTFail("Could not scroll to \(element)", file: file, line: line)
        }
        return ok
    }

    private var mapElement: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "pinMap").firstMatch
    }

    private func searchCoordinates(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let searchField = app.textFields["searchField"]
        XCTAssertTrue(scrollTo(searchField, file: file, line: line), "Search field should be reachable")
        searchField.tap()
        searchField.typeText(text)
        let searchButton = app.buttons["searchButton"]
        XCTAssertTrue(searchButton.isEnabled, file: file, line: line)
        searchButton.tap()
        let result = app.buttons["searchResult_0"]
        XCTAssertTrue(result.waitForExistence(timeout: 10), "Expected a coordinate result row", file: file, line: line)
        result.tap()
    }

    // MARK: - Tests

    func testAutoConfigureConnectsToServer() {
        waitForConnected()

        let address = app.textFields["serverAddressField"]
        XCTAssertTrue(address.exists)
        XCTAssertEqual(address.value as? String, "127.0.0.1:8464")

        let note = app.staticTexts["autoSetupNote"]
        XCTAssertTrue(note.exists)
        waitForLabelContaining(note, "Configured automatically", timeout: 8)

        XCTAssertTrue(app.staticTexts["deviceModelName"].exists)
        XCTAssertTrue(app.buttons["autoConfigureButton"].exists)
    }

    func testCoordinateSearchSetAndRestoreLocation() {
        waitForConnected()
        searchCoordinates("48.8584, 2.2945")

        let title = app.staticTexts["placeTitle"]
        let coordinate = app.staticTexts["placeCoordinate"]
        XCTAssertTrue(scrollTo(coordinate), "Selection summary should be reachable")
        waitForLabel(title, equals: "Coordinates", timeout: 5)
        waitForLabel(coordinate, equals: "48.85840, 2.29450", timeout: 5)

        let setButton = app.buttons["setLocationButton"]
        XCTAssertTrue(scrollTo(setButton), "Set Location should be reachable")
        setButton.tap()

        let live = app.staticTexts["Live on the server"]
        XCTAssertTrue(live.waitForExistence(timeout: 10), "Live on the server card should appear")
        let note = app.staticTexts["statusNote"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        waitForLabelContaining(note, "Location set on the server", timeout: 8)

        let restore = app.buttons["restoreLocationButton"]
        XCTAssertTrue(scrollTo(restore), "Restore button should be reachable")
        XCTAssertTrue(restore.isEnabled)
        restore.tap()

        waitForDisappearance(live, timeout: 10)
        waitForLabelContaining(note, "Spoofing stopped", timeout: 8)
    }

    func testSavedPlaceBookmarkAndDelete() {
        waitForConnected()
        searchCoordinates("51.5074, -0.1278")

        let bookmark = app.buttons["bookmarkButton"]
        XCTAssertTrue(scrollTo(bookmark), "Bookmark button should be reachable")
        bookmark.tap()

        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Save alert should appear")
        let nameField = alert.textFields.firstMatch
        XCTAssertTrue(nameField.exists, "Save alert should contain a text field")
        nameField.tap()
        nameField.typeText("London Office")
        alert.buttons["Save"].tap()

        let header = app.staticTexts["savedPlacesHeader"]
        XCTAssertTrue(scrollTo(header), "Saved Places card should appear after saving")
        let savedRow = app.buttons.matching(NSPredicate(format: "label CONTAINS 'London Office'")).firstMatch
        XCTAssertTrue(savedRow.waitForExistence(timeout: 5), "Saved place row should exist")
        XCTAssertTrue(savedRow.isHittable)

        // Opening the saved place restores its custom name.
        savedRow.tap()
        let title = app.staticTexts["placeTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        waitForLabel(title, equals: "London Office", timeout: 5)

        let delete = app.buttons["deleteSavedPlace"].firstMatch
        XCTAssertTrue(scrollTo(delete), "Delete button should be reachable")
        delete.tap()
        waitForDisappearance(header, timeout: 8)
    }

    func testRefreshLocationAssistantTimer() {
        waitForConnected()

        let refresh = app.buttons["refreshGuideButton"]
        XCTAssertTrue(scrollTo(refresh), "Refresh Location button should be reachable")
        refresh.tap()

        let navBar = app.navigationBars["Refresh Location"]
        XCTAssertTrue(navBar.waitForExistence(timeout: 6), "Refresh guide sheet should open")

        let timerButton = app.buttons["timerButton"]
        XCTAssertTrue(timerButton.waitForExistence(timeout: 5))
        XCTAssertTrue(timerButton.label.contains("Start 10-Second Timer"), "Unexpected timer label: \(timerButton.label)")
        timerButton.tap()

        let pausePredicate = NSPredicate(format: "label CONTAINS 'Pause'")
        let pauseExpectation = XCTNSPredicateExpectation(predicate: pausePredicate, object: timerButton)
        XCTAssertEqual(XCTWaiter().wait(for: [pauseExpectation], timeout: 4), .completed, "Timer should show Pause while counting")

        let tip = app.staticTexts["timerTip"]
        XCTAssertTrue(tip.exists)
        let finishedPredicate = NSPredicate(format: "label CONTAINS 'Time' AND label CONTAINS 'up'")
        let finishedExpectation = XCTNSPredicateExpectation(predicate: finishedPredicate, object: tip)
        XCTAssertEqual(XCTWaiter().wait(for: [finishedExpectation], timeout: 16), .completed, "Timer should finish after 10 seconds")

        let againPredicate = NSPredicate(format: "label CONTAINS 'Start Again'")
        let againExpectation = XCTNSPredicateExpectation(predicate: againPredicate, object: timerButton)
        XCTAssertEqual(XCTWaiter().wait(for: [againExpectation], timeout: 4), .completed, "Timer should offer Start Again")

        navBar.buttons["Done"].tap()
        waitForDisappearance(navBar, timeout: 6)
    }

    func testSetupGuideOpensAndCloses() {
        waitForConnected()

        let guideButton = app.buttons["Setup guide"].firstMatch
        XCTAssertTrue(guideButton.waitForExistence(timeout: 8), "Setup guide toolbar button should exist")
        guideButton.tap()

        XCTAssertTrue(app.staticTexts["How Reloc works"].waitForExistence(timeout: 6), "Setup guide should open")
        XCTAssertTrue(app.buttons["Open iOS Settings"].exists)

        app.buttons["Done"].firstMatch.tap()
        waitForDisappearance(app.staticTexts["How Reloc works"], timeout: 6)
        XCTAssertTrue(app.navigationBars["Reloc"].waitForExistence(timeout: 5))
    }

    func testMapTapDropsPinAndDragMovesIt() {
        waitForConnected()

        let map = mapElement
        XCTAssertTrue(map.waitForExistence(timeout: 8), "Map should exist")

        // Scroll the map fully into view using the left margin.
        scrollUp()
        usleep(600_000)
        XCTAssertTrue(map.isHittable, "Map should be hittable after scrolling")

        let center = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.tap()

        let coordinate = app.staticTexts["placeCoordinate"]
        XCTAssertTrue(coordinate.waitForExistence(timeout: 6), "Tapping the map should drop a pin")
        let dropped = coordinate.label
        XCTAssertFalse(dropped.isEmpty)

        let end = map.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.35))
        center.press(forDuration: 0.3, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        usleep(900_000)

        let moved = coordinate.label
        XCTAssertNotEqual(dropped, moved, "Dragging the pin should move it to a new coordinate")
    }
}
