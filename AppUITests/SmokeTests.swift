import XCTest

/// Launches Aurora with the demo family and walks through every screen.
///
/// The aim is to catch crashes and screens that fail to open. Waits and weather are
/// live, so nothing here asserts on their values. Each screen is attached to the
/// test results as a screenshot, and its text is printed between `=== SCREEN` and
/// `=== END SCREEN` so a log shows what was on it.
final class SmokeTests: XCTestCase {
    @MainActor private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testEveryScreenOpens() {
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-AuroraDemo", "YES"]
        app.launch()

        // Home board
        XCTAssertTrue(text("Calendar").waitForExistence(timeout: 40), "The home board did not appear")
        XCTAssertTrue(text("Weather").exists, "The weather tile is missing")
        XCTAssertTrue(text("Parks").exists, "The parks tile is missing")
        XCTAssertTrue(text("Taco night").waitForExistence(timeout: 10), "The demo family's events are missing")
        let updated = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Updated'")).firstMatch
        let hasLiveData = updated.waitForExistence(timeout: 45)
        record("01-home", note: hasLiveData ? "live data arrived" : "no live data within 45 seconds")

        // Parks
        text("Parks").tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "The parks screen did not open")
        record("02-parks-favorites")
        tap("Magic Kingdom Park")
        record("03-parks-one-park")
        tap("Home")

        // Weather
        XCTAssertTrue(text("Weather").waitForExistence(timeout: 15), "Did not return to the home board from parks")
        text("Weather").tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "The weather screen did not open")
        record("04-weather")
        tap("Home")

        // Calendar, in each of its three views
        XCTAssertTrue(text("Calendar").waitForExistence(timeout: 15), "Did not return to the home board from weather")
        text("Calendar").tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "The calendar screen did not open")
        record("05-calendar-week")
        tap("Month")
        record("06-calendar-month")
        tap("Agenda")
        record("07-calendar-agenda")
        tap("Home")

        // Settings and each of its pages
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 15), "Did not return to the home board from the calendar")
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15), "Settings did not open")
        record("08-settings")

        let pages = [
            ("Family", "Family"),
            ("Home board and look", "Home board and look"),
            ("Hub mode", "Hub mode"),
            ("Calendar", "Calendar"),
            ("Weather", "Weather"),
            ("Parks", "Parks"),
            ("About and credits", "About"),
        ]
        for (index, page) in pages.enumerated() {
            tap(page.0)
            XCTAssertTrue(app.navigationBars[page.1].waitForExistence(timeout: 10), "The \(page.0) page did not open")
            record("\(index + 9 < 10 ? "0" : "")\(index + 9)-settings-\(page.1.lowercased().replacingOccurrences(of: " ", with: "-"))")
            if page.0 == "Family" {
                tap("Mia")
                XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 10), "The person editor did not open")
                record("09b-settings-family-person")
                tap("Done")
            }
            app.navigationBars[page.1].buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), "Did not return to Settings from \(page.0)")
        }
        tap("Done")

        // The home board again, upright
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(text("Calendar").waitForExistence(timeout: 15), "The home board did not come back")
        record("16-home-portrait")
    }

    // MARK: Helpers

    @MainActor
    private func text(_ label: String) -> XCUIElement {
        app.staticTexts[label].firstMatch
    }

    /// Taps the button with this label, or failing that the text with this label.
    @MainActor
    private func tap(_ label: String) {
        let button = app.buttons[label].firstMatch
        if button.waitForExistence(timeout: 8) {
            button.tap()
            return
        }
        let text = text(label)
        XCTAssertTrue(text.exists, "Nothing on screen is labelled \(label)")
        if text.exists { text.tap() }
    }

    /// Attaches a screenshot and prints the text on screen with its position.
    @MainActor
    private func record(_ name: String, note: String = "") {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        var lines: [String] = []
        if let snapshot = try? app.snapshot() {
            collect(snapshot, into: &lines)
        }
        print("=== SCREEN \(name) \(note)")
        lines.prefix(170).forEach { print($0) }
        if lines.count > 170 { print("(\(lines.count - 170) more)") }
        print("=== END SCREEN")
    }

    @MainActor
    private func collect(_ element: any XCUIElementSnapshot, into lines: inout [String]) {
        let kind: String? = switch element.elementType {
        case .staticText: "text"
        case .button: "button"
        case .switch: "switch"
        case .textField: "field"
        case .navigationBar: "bar"
        default: nil
        }
        if let kind, !element.label.isEmpty {
            let frame = element.frame
            lines.append("\(kind) [\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))] \(element.label.prefix(90))")
        }
        for child in element.children {
            collect(child, into: &lines)
        }
    }
}
