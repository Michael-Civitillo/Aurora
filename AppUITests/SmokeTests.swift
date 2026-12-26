import UIKit
import XCTest

/// Launches Aurora with the demo family and walks through every screen.
///
/// The aim is to catch crashes and screens that fail to open. Waits and weather are
/// live, so nothing here asserts on their values. Each screen is attached to the
/// test results as a screenshot, and its text is printed between `=== SCREEN` and
/// `=== END SCREEN` so a log shows what was on it.
final class SmokeTests: XCTestCase {
    @MainActor private var app: XCUIApplication!
    /// True while a failure has its picture taken. One that can't be taken is a failure too,
    /// and must not ask for another.
    private var isPicturingFailure = false

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    /// Keeps a picture of the screen with each failure. Xcode's own film of the test shows more,
    /// but GitHub's Intel Macs go without it (see ui-smoke.yml).
    override func record(_ issue: XCTIssue) {
        super.record(issue)
        guard !isPicturingFailure, Thread.isMainThread else { return }
        isPicturingFailure = true
        let picture = MainActor.assumeIsolated { XCUIScreen.main.screenshot().pngRepresentation }
        add(XCTAttachment(data: picture, uniformTypeIdentifier: "public.png"))
        isPicturingFailure = false
    }

    @MainActor
    func testEveryScreenOpens() throws {
        try skipOnPhone()
        XCUIDevice.shared.orientation = .landscapeLeft
        app = aurora()
        app.launchArguments = ["-AuroraDemo", "YES"]
        app.launch()
        noteLaunch("every-screen")

        // Home board
        XCTAssertTrue(text("Calendar").waitForExistence(timeout: 40), "The home board did not appear")
        XCTAssertTrue(text("Weather").exists, "The weather tile is missing")
        XCTAssertTrue(text("Parks").exists, "The parks tile is missing")
        XCTAssertTrue(text("Countdowns").exists, "The countdowns tile is missing")
        XCTAssertTrue(text("Meals").exists, "The meals tile is missing")
        XCTAssertTrue(text("Traffic").exists, "The traffic tile is missing")
        XCTAssertTrue(text("Soccer practice").waitForExistence(timeout: 10), "The demo family's events are missing")
        XCTAssertTrue(text("Taco night").exists, "Tonight's dinner is missing from the meals tile")
        let crowds = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Expected crowds at the parks'")).firstMatch
        XCTAssertTrue(crowds.exists, "The calendar tile does not show the parks' expected crowds")
        let hasLiveData = liveTemperature.waitForExistence(timeout: 45)
        record("01-home", note: hasLiveData ? "live data arrived" : "no live data within 45 seconds")

        // Parks
        text("Parks").tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "The parks screen did not open")
        record("02-parks-favorites")
        // A starred ride from the favorites, which stay near the top at any hour. A park's
        // full list sorts closed rides by name, so at night a ride can be out of view.
        if openRide("TRON Lightcycle / Run") {
            record("03b-ride-detail")
            app.buttons["Done"].tap()
        }
        tap("Magic Kingdom Park")
        record("03-parks-one-park")
        tap("Shows")
        XCTAssertTrue(text("Disney's Hollywood Studios").waitForExistence(timeout: 10), "The shows tab did not list every park")
        record("03c-parks-shows")
        tap("Crowds")
        XCTAssertTrue(text("Expected crowds").waitForExistence(timeout: 10), "The crowds tab did not open")
        record("03d-parks-crowds")
        tap("Home")

        // Weather
        XCTAssertTrue(text("Weather").waitForExistence(timeout: 15), "Did not return to the home board from parks")
        text("Weather").tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "The weather screen did not open")
        record("04-weather")
        let radar = text("Rain radar")
        for _ in 0..<4 {
            if radar.exists && radar.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(radar.waitForExistence(timeout: 10), "The weather screen has no radar")
        // Bring the whole map into view, and give it and its radar tiles a moment to load.
        app.swipeUp()
        sleep(5)
        // The radar is live, so its frames are noted rather than required. The frame on
        // show is labelled with its time, such as "1:40 PM" or "1:40 PM, latest".
        let frameTime = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]{1,2}:[0-9]{2}.*")).firstMatch
        record("04a-weather-radar", note: frameTime.exists ? "radar frames loaded" : "no radar frames shown")
        tap("Home")

        // Traffic
        XCTAssertTrue(text("Traffic").waitForExistence(timeout: 15), "Did not return to the home board from weather")
        text("Traffic").tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "The traffic screen did not open")
        // Drive times and the route are live, so they are given a moment but not required.
        sleep(6)
        record("04e-traffic")
        tap("Home")

        // Countdowns and meals
        XCTAssertTrue(text("Countdowns").waitForExistence(timeout: 15), "Did not return to the home board from traffic")
        text("Countdowns").tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "The countdowns screen did not open")
        record("04b-countdowns")
        // A countdown made on the iPad, and one picked from the calendar
        tap("Add countdown")
        tap("New Countdown")
        XCTAssertTrue(app.navigationBars["New Countdown"].waitForExistence(timeout: 10), "The countdown editor did not open")
        record("04f-countdowns-new")
        tap("Cancel")
        tap("Add countdown")
        tap("Pick from Calendar")
        XCTAssertTrue(app.navigationBars["Pick from Calendar"].waitForExistence(timeout: 10), "The event picker did not open")
        let pickable = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Soccer practice")).firstMatch
        XCTAssertTrue(pickable.waitForExistence(timeout: 10), "The event picker does not list the demo family's events")
        record("04g-countdowns-pick")
        tap("Done")
        tap("Home")
        XCTAssertTrue(text("Meals").waitForExistence(timeout: 15), "Did not return to the home board from countdowns")
        text("Meals").tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "The meals screen did not open")
        record("04c-meals")
        tap("Home")

        // Calendar, in each of its three views
        XCTAssertTrue(text("Calendar").waitForExistence(timeout: 15), "Did not return to the home board from meals")
        text("Calendar").tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "The calendar screen did not open")
        record("05-calendar-week")
        tap("Month")
        record("06-calendar-month")
        tap("Agenda")
        record("07-calendar-agenda")
        tap("Family")
        XCTAssertTrue(app.otherElements["family-day"].waitForExistence(timeout: 10), "The family view did not open")
        record("07b-calendar-family")
        tap("Home")

        // The emergency page, one number shown large with a code to scan, and the editor
        let emergency = app.buttons["Emergency page"]
        XCTAssertTrue(emergency.waitForExistence(timeout: 15), "The home board has no emergency button")
        emergency.tap()
        let emergencyBanner = app.descendants(matching: .any)["emergency-banner"]
        XCTAssertTrue(emergencyBanner.waitForExistence(timeout: 10), "The emergency page did not open")
        XCTAssertTrue(emergencyBanner.label.contains("call 911"), "The emergency page does not say to call 911")
        let allergy = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Peanuts and tree nuts")).firstMatch
        XCTAssertTrue(allergy.exists, "The emergency page is missing Sam's allergies")
        let emergencyContact = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Emergency contact: Aunt Jess")).firstMatch
        XCTAssertTrue(emergencyContact.exists, "The emergency page is missing the emergency contact")
        record("07c-emergency")
        tap("Dr. Rivera")
        XCTAssertTrue(app.images["A code to scan to call Dr. Rivera"].waitForExistence(timeout: 10), "The doctor's number did not open with a code to scan")
        record("07d-emergency-call")
        tap("Done")
        tap("Edit")
        // The editor's first heading. Its buttons for adding people are further down, and
        // a form only holds the rows that are in view.
        XCTAssertTrue(app.staticTexts["Number for police, fire and ambulance"].waitForExistence(timeout: 10), "The emergency editor did not open")
        record("07e-emergency-edit")
        tap("Done")
        tap("Home")

        // Settings and each of its pages
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 15), "Did not return to the home board from the emergency page")
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15), "Settings did not open")
        record("08-settings")

        let pages = [
            ("Family", "Family"),
            ("Emergency info", "Emergency info"),
            ("Home board and look", "Home board and look"),
            ("Hub mode", "Hub mode"),
            ("Photo frame", "Photo frame"),
            ("Morning briefing", "Morning briefing"),
            ("Ask Siri", "Ask Siri"),
            ("Calendar", "Calendar"),
            ("Weather", "Weather"),
            ("Meals", "Meals"),
            ("Parks", "Parks"),
            ("Traffic", "Traffic"),
            ("Countdowns", "Countdowns"),
            ("iCloud", "iCloud"),
            ("About and credits", "About"),
        ]
        for (index, page) in pages.enumerated() {
            tap(page.0)
            XCTAssertTrue(app.navigationBars[page.1].waitForExistence(timeout: 10), "The \(page.0) page did not open")
            record("\(index + 10)-settings-\(page.1.lowercased().replacingOccurrences(of: " ", with: "-"))")
            app.navigationBars[page.1].buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), "Did not return to Settings from \(page.0)")
        }
        // The photo frame, previewed from its settings page, whose foot is below the
        // screen of a sideways iPad
        tap("Photo frame")
        XCTAssertTrue(app.navigationBars["Photo frame"].waitForExistence(timeout: 10), "The Photo frame page did not open")
        previewPhotoFrame()
        sleep(3)
        record("30-photo-frame")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(text("Calendar").waitForExistence(timeout: 15), "The photo frame did not close")

        // The home board again, upright
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(text("Calendar").waitForExistence(timeout: 15), "The home board did not come back")
        record("31-home-portrait")
    }

    /// Whose events the calendar shows. A person's avatar on the board opens the calendar
    /// on that person, the family at the top of the calendar picks one person or a few,
    /// and a person's calendars are linked on their page in Settings or from the calendar.
    @MainActor
    func testSeeingOnePersonsCalendar() throws {
        try skipOnPhone()
        XCUIDevice.shared.orientation = .landscapeLeft
        app = aurora()
        // The sample storm warning is on the board as well. It plays no part here.
        app.launchArguments = ["-AuroraDemo", "YES", "-AuroraDemoAlert", "YES"]
        app.launch()
        noteLaunch("one-person")

        // A person's avatar on the board opens the calendar with only their events
        let samAvatar = app.buttons["Sam's calendar"].firstMatch
        XCTAssertTrue(samAvatar.waitForExistence(timeout: 40), "The family on the board cannot be tapped")
        samAvatar.tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "A person's avatar did not open the calendar")
        let samChip = app.buttons["Sam"].firstMatch
        XCTAssertTrue(samChip.waitForExistence(timeout: 10) && samChip.isSelected, "The calendar did not open on Sam's events")
        // Today in the demo, Mia has pajama day and Sam has soccer practice.
        tap("Week")
        let soccer = event("Soccer practice")
        let pajamaDay = event("Pajama day at school")
        XCTAssertTrue(soccer.waitForExistence(timeout: 10), "Sam's own event is missing from his calendar")
        XCTAssertFalse(pajamaDay.exists, "Mia's event shows on Sam's calendar")
        record("70-calendar-from-avatar")

        // One person picked from the family at the top of the calendar, then two
        let miaChip = app.buttons["Mia"].firstMatch
        let dadChip = app.buttons["Dad"].firstMatch
        XCTAssertTrue(miaChip.exists && dadChip.exists, "The calendar does not offer everyone in the family")
        tap("All")
        XCTAssertTrue(pajamaDay.waitForExistence(timeout: 10), "All did not bring back everyone's events")
        XCTAssertFalse(samChip.isSelected, "All did not let go of Sam")
        miaChip.tap()
        XCTAssertTrue(miaChip.isSelected, "Picking Mia did not stick")
        XCTAssertTrue(pajamaDay.exists, "Mia's own event is missing from her calendar")
        XCTAssertFalse(soccer.exists, "Sam's event shows on Mia's calendar")
        record("71-calendar-one-person")
        dadChip.tap()
        XCTAssertTrue(miaChip.isSelected && dadChip.isSelected, "Picking a second person dropped the first")
        record("72-calendar-two-people")
        tap("All")
        XCTAssertFalse(miaChip.isSelected, "All did not go back to everyone")
        tap("Home")

        // Settings, Family, then a person: their calendars come straight after their
        // name, listed by account, with a switch for each and one for the whole account.
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 15), "Did not return to the home board from the calendar")
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15), "Settings did not open")
        tap("Family")
        XCTAssertTrue(app.navigationBars["Family"].waitForExistence(timeout: 10), "The Family page did not open")
        // The row in Settings, not Mia's avatar on the board behind it.
        let row = app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Mia")).firstMatch
        if row.waitForExistence(timeout: 10) {
            row.tap()
        } else {
            tap("Mia")
        }
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 10), "The person editor did not open")
        let account = app.switches.matching(NSPredicate(format: "label CONTAINS %@", "All of Demo")).firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 10), "The person editor does not list the calendars to link")
        XCTAssertTrue(account.exists && account.isHittable, "The calendars to link are out of view as the person editor opens")
        record("73-family-person")

        // Unlinking her own calendar leaves her with none, which her row on the Family page says.
        let own = app.switches.matching(NSPredicate(format: "label == %@", "Mia")).firstMatch
        XCTAssertTrue(own.waitForExistence(timeout: 10), "Mia's own calendar is not listed")
        XCTAssertEqual(own.value as? String, "1", "Mia's own calendar is not linked to her to begin with")
        flip(own)
        XCTAssertEqual(own.value as? String, "0", "Switching a calendar off did not unlink it")
        record("74-family-person-unlinked")
        tap("Done")
        let nothingLinked = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "No calendars linked")).firstMatch
        XCTAssertTrue(nothingLinked.waitForExistence(timeout: 10), "The Family page does not say that Mia has no calendars")
        app.navigationBars["Family"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), "Did not return to Settings from Family")
        tap("Done")
        XCTAssertTrue(waitUntilGone(app.navigationBars["Settings"]), "Settings did not close")

        // Her calendar then has nothing to show, and offers to link her calendars there.
        let miaAvatar = app.buttons["Mia's calendar"].firstMatch
        XCTAssertTrue(miaAvatar.waitForExistence(timeout: 15), "The family is missing from the board")
        miaAvatar.tap()
        XCTAssertTrue(text("No calendars linked to Mia yet").waitForExistence(timeout: 15), "The calendar does not offer to link Mia's calendars")
        record("75-calendar-nothing-linked")
        tap("Link calendars")
        XCTAssertTrue(own.waitForExistence(timeout: 10), "Linking from the calendar did not open Mia's page")
        flip(own)
        XCTAssertEqual(own.value as? String, "1", "Switching a calendar on did not link it")
        tap("Done")
        XCTAssertTrue(pajamaDay.waitForExistence(timeout: 10), "Mia's events did not come back once her calendar was linked")
        XCTAssertFalse(soccer.exists, "Sam's event shows on Mia's calendar")
        record("76-calendar-linked-again")
        tap("Home")
    }

    /// Pictures: a photo in place of a person's emoji, wherever their picture shows, and
    /// the emoji to choose from in groups, for a person and for a countdown.
    @MainActor
    func testPicturesForPeopleAndCountdowns() throws {
        try skipOnPhone()
        XCUIDevice.shared.orientation = .landscapeLeft
        app = aurora()
        // Mom's picture is a sample photo, made into a picture as one from the library is.
        app.launchArguments = ["-AuroraDemo", "YES", "-AuroraDemoPhoto", "YES"]
        app.launch()
        noteLaunch("pictures")

        // Her photo on the board, beside everyone else's emoji
        let momAvatar = app.buttons["Mom's calendar"].firstMatch
        XCTAssertTrue(momAvatar.waitForExistence(timeout: 40), "The family is missing from the board")
        XCTAssertTrue(text("Soccer practice").waitForExistence(timeout: 10), "The demo family's events are missing")
        record("90-pictures-home")

        // And on the calendar: the family at the top, each event's row, and her column
        momAvatar.tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "Mom's avatar did not open the calendar")
        record("91-pictures-calendar-mom")
        tap("All")
        tap("Agenda")
        record("92-pictures-calendar-agenda")
        tap("Family")
        XCTAssertTrue(app.otherElements["family-day"].waitForExistence(timeout: 10), "The family view did not open")
        let momColumn = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Photo of Mom")).firstMatch
        XCTAssertTrue(momColumn.waitForExistence(timeout: 10), "Mom's photo is missing from the family view")
        record("93-pictures-calendar-family")
        tap("Home")

        // Settings, Family: her row, then her page, with her photo above the emoji
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 15), "Did not return to the home board from the calendar")
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15), "Settings did not open")
        tap("Family")
        XCTAssertTrue(app.navigationBars["Family"].waitForExistence(timeout: 10), "The Family page did not open")
        record("94-pictures-family")
        let momRow = app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Mom")).firstMatch
        XCTAssertTrue(momRow.waitForExistence(timeout: 10), "Mom is missing from the Family page")
        momRow.tap()
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 10), "The person editor did not open")
        let removePhoto = app.buttons["Remove Photo"].firstMatch
        scrollIntoView(removePhoto)
        XCTAssertTrue(removePhoto.exists, "Mom's page does not offer to remove her photo")
        record("95-pictures-person-photo")

        // Another group of emoji, then one of them in place of the photo
        let animals = app.buttons["Animals"].firstMatch
        scrollIntoView(animals)
        XCTAssertTrue(animals.exists, "The emoji are not in groups")
        animals.tap()
        XCTAssertTrue(animals.isSelected, "Animals is not shown as the group on show")
        record("96-pictures-person-animals")
        let fox = app.buttons["🦊"].firstMatch
        if fox.waitForExistence(timeout: 5) {
            fox.tap()
            XCTAssertTrue(waitUntilGone(removePhoto), "Picking an emoji did not replace the photo")
            XCTAssertTrue(fox.isSelected, "The emoji picked is not shown as chosen")
        } else {
            XCTFail("The Animals group does not offer 🦊: \(app.buttons.allElementsBoundByIndex.prefix(80).map(\.label))")
        }
        record("97-pictures-person-emoji")
        tap("Done")
        XCTAssertTrue(app.navigationBars["Family"].waitForExistence(timeout: 10), "Did not return to the Family page")
        app.navigationBars["Family"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), "Did not return to Settings from Family")
        tap("Done")
        XCTAssertTrue(waitUntilGone(app.navigationBars["Settings"]), "Settings did not close")

        // A countdown's pictures come in groups too
        XCTAssertTrue(text("Countdowns").waitForExistence(timeout: 15), "Did not return to the home board")
        text("Countdowns").tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "The countdowns screen did not open")
        tap("Add countdown")
        tap("New Countdown")
        XCTAssertTrue(app.navigationBars["New Countdown"].waitForExistence(timeout: 10), "The countdown editor did not open")
        let trips = app.buttons["Trips"].firstMatch
        scrollIntoView(trips)
        XCTAssertTrue(trips.exists, "The countdown's pictures are not in groups")
        trips.tap()
        let suitcase = app.buttons["🧳"].firstMatch
        if suitcase.waitForExistence(timeout: 5) {
            suitcase.tap()
            XCTAssertTrue(suitcase.isSelected, "The picture picked is not shown as chosen")
        } else {
            XCTFail("The Trips group does not offer 🧳: \(app.buttons.allElementsBoundByIndex.prefix(80).map(\.label))")
        }
        record("98-pictures-countdown")
        tap("Cancel")
        tap("Home")

        // A photo from the library, as far as this simulator allows: its library and the
        // picker that shows it are Apple's, so a missing photo here is noted, not failed.
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 15), "Did not return to the home board from countdowns")
        app.buttons["Settings"].tap()
        tap("Family")
        let miaRow = app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Mia")).firstMatch
        XCTAssertTrue(miaRow.waitForExistence(timeout: 10), "Mia is missing from the Family page")
        miaRow.tap()
        let choose = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Choose a Photo")).firstMatch
        scrollIntoView(choose)
        XCTAssertTrue(choose.exists, "Mia's page does not offer to choose a photo")
        choose.tap()
        // One photo, such as "Photo, March 30, 2018, 7:14 PM": the grid around the photos
        // is labeled with all of theirs, one after another.
        let libraryPhoto = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT (label CONTAINS %@)", "Photo,", ", Photo,")).firstMatch
        var picked = false
        // The picker can take a slow Mac half a minute to fill.
        if libraryPhoto.waitForExistence(timeout: 40) {
            record("99-pictures-library")
            // The picker is drawn by another process, which can leave its photos looking
            // unhittable to the test, so tap where the photo is.
            libraryPhoto.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            picked = app.buttons["Remove Photo"].firstMatch.waitForExistence(timeout: 20)
        }
        if !picked, let close = ["Cancel", "Close"].map({ app.buttons[$0] }).first(where: { $0.exists }) {
            close.tap()
        }
        record("99b-pictures-person-library-photo", note: picked ? "a library photo was picked" : "no library photo could be picked")
    }

    /// Moving and resizing tiles: a tile dragged onto another trades places with it, a
    /// bar dragged sideways makes a column wider, and Reset puts everything back.
    @MainActor
    func testArrangingTheBoard() throws {
        try skipOnPhone()
        XCUIDevice.shared.orientation = .landscapeLeft
        app = aurora()
        app.launchArguments = ["-AuroraDemo", "YES"]
        app.launch()
        noteLaunch("arranging")
        XCTAssertTrue(text("Calendar").waitForExistence(timeout: 40), "The home board did not appear")

        // Settings has one way in. Touch and hold on a tile, further down, is the other.
        app.buttons["Settings"].tap()
        tap("Home board and look")
        tap("Arrange the board")
        XCTAssertTrue(text("Arrange your board").waitForExistence(timeout: 15), "Arranging did not start from Settings")
        XCTAssertTrue(app.buttons["Emergency page"].firstMatch.exists, "The emergency button is missing while arranging")
        let calendar = app.descendants(matching: .any)["arrange-calendar"]
        let weather = app.descendants(matching: .any)["arrange-weather"]
        let parks = app.descendants(matching: .any)["arrange-parks"]
        XCTAssertTrue(weather.waitForExistence(timeout: 10) && parks.exists && calendar.exists, "The tiles cannot be picked up")
        guard weather.exists, parks.exists, calendar.exists else { return }
        sleep(1)
        record("32-arrange")

        // A tile dropped on the middle of another trades places with it.
        let weatherBefore = weather.frame
        let parksBefore = parks.frame
        weather.press(forDuration: 0.3, thenDragTo: parks)
        waitUntil { abs(parks.frame.height - weatherBefore.height) < 4 && abs(weather.frame.midX - parksBefore.midX) < 4 }
        print("Weather \(weatherBefore) -> \(weather.frame), parks \(parksBefore) -> \(parks.frame)")
        XCTAssertEqual(weather.frame.midX, parksBefore.midX, accuracy: 4, "Weather did not take the parks tile's place")
        XCTAssertEqual(weather.frame.midY, parksBefore.midY, accuracy: 4, "Weather did not take the parks tile's place")
        XCTAssertEqual(parks.frame.midX, weatherBefore.midX, accuracy: 4, "Parks did not take the weather tile's place")
        XCTAssertEqual(parks.frame.height, weatherBefore.height, accuracy: 4, "Parks did not take the weather tile's size")
        record("33-arrange-traded")

        // The bar beside the calendar, dragged to the right, makes the calendar wider.
        let bar = app.descendants(matching: .any)["board-bar-:0"]
        XCTAssertTrue(bar.exists, "There is no bar beside the calendar")
        let widthBefore = calendar.frame.width
        if bar.exists {
            let start = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: 80, dy: 0)))
            waitUntil { calendar.frame.width > widthBefore + 40 }
            print("Calendar width \(widthBefore) -> \(calendar.frame.width)")
            XCTAssertGreaterThan(calendar.frame.width, widthBefore + 40, "Dragging the bar did not widen the calendar")
            record("34-arrange-resized")
        }

        // The arrangement stays once arranging is done.
        tap("Done")
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10), "The greeting did not come back after arranging")
        XCTAssertLessThan(text("Parks").frame.midX, text("Weather").frame.midX, "The tiles did not keep their new places")
        record("35-arranged-home")

        // Touch and hold on a tile starts arranging again, and Reset puts everything back.
        text("Meals").press(forDuration: 1.2)
        XCTAssertTrue(text("Arrange your board").waitForExistence(timeout: 10), "Touch and hold on a tile did not start arranging")
        tap("Reset")
        tap("Reset the layout")
        waitUntil { abs(calendar.frame.width - widthBefore) < 4 && abs(weather.frame.midX - weatherBefore.midX) < 4 }
        XCTAssertEqual(calendar.frame.width, widthBefore, accuracy: 4, "Reset did not put the calendar back")
        XCTAssertEqual(weather.frame.midX, weatherBefore.midX, accuracy: 4, "Reset did not put the weather tile back")
        record("36-arrange-reset")
        tap("Done")
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10), "Arranging did not end")
    }

    /// The storm-warning banner, using demo mode's clearly marked sample alert.
    @MainActor
    func testWeatherAlertBanner() throws {
        try skipOnPhone()
        XCUIDevice.shared.orientation = .landscapeLeft
        app = aurora()
        app.launchArguments = ["-AuroraDemo", "YES", "-AuroraDemoAlert", "YES"]
        app.launch()
        noteLaunch("alert")

        let banner = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Weather warning'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 40), "The warning banner did not appear")
        record("40-alert-banner")
        banner.tap()
        XCTAssertTrue(text("Severe Thunderstorm Warning").waitForExistence(timeout: 15), "The weather screen did not list the warning")
        record("41-weather-alert")
        tap("Home")

        // The board at its most crowded: three notices at once, in the largest text it takes.
        app.terminate()
        app.launchArguments += [
            "-AuroraDemoRideAlert", "YES", "-AuroraDemoTonight", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL",
        ]
        app.launch()
        XCTAssertTrue(banner.waitForExistence(timeout: 40), "The warning banner did not come back")
        let hasLiveData = liveTemperature.waitForExistence(timeout: 30)
        for title in ["Calendar", "Weather", "Meals", "Parks", "Traffic", "Countdowns"] {
            XCTAssertTrue(text(title).isHittable, "The \(title) tile lost its place under three notices")
        }
        record("42-crowded-board", note: hasLiveData ? "live data arrived" : "no live data within 30 seconds")
    }

    /// A ride alert that goes off while the board is on screen has its banner up at once, and
    /// not when the board next looks at all its notices, on the minute.
    @MainActor
    func testRideAlertShowsAtOnce() throws {
        try skipOnPhone()
        XCUIDevice.shared.orientation = .landscapeLeft
        app = aurora()
        app.launchArguments = ["-AuroraDemo", "YES", "-AuroraDemoRideAlertAfter", "6"]
        // The next minute has to be a good way off, or the banner could come up with it.
        let second = Calendar.current.component(.second, from: Date())
        if second > 15 { sleep(UInt32(61 - second)) }
        app.launch()
        noteLaunch("ride-alert-at-once")

        let banner = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ride alert: Slinky Dog Dash'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 20), "The ride alert's banner did not come up as it went off")
        XCTAssertTrue(app.buttons["Settings"].exists, "The ride alert took the board's place")
    }

    /// Ride alerts: one that has gone off, on the board, from demo mode's sample, and one
    /// set and stopped on a ride's own screen.
    @MainActor
    func testRideAlerts() throws {
        try skipOnPhone()
        XCUIDevice.shared.orientation = .landscapeLeft
        app = aurora()
        app.launchArguments = ["-AuroraDemo", "YES", "-AuroraDemoRideAlert", "YES"]
        app.launch()
        noteLaunch("ride-alert")

        let banner = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ride alert: Slinky Dog Dash'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 40), "The ride alert banner did not appear")
        record("80-ride-alert-banner")
        banner.tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "The ride alert did not open the parks")

        // A ride offers a wait to wait for, or to hear when it runs again, depending on
        // how it is doing. A ride whose park has closed for the night offers neither.
        if openRide("TRON Lightcycle / Run") {
            let ask = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tell me when'")).firstMatch
            if ask.waitForExistence(timeout: 5) {
                ask.tap()
                let stop = app.buttons["Stop the ride alert"]
                XCTAssertTrue(stop.waitForExistence(timeout: 10), "Setting a ride alert did not stick")
                record("81-ride-alert-set")
                stop.tap()
                XCTAssertTrue(waitUntilGone(stop), "Stopping the ride alert did not end it")
            } else {
                record("81-ride-alert-none", note: "TRON offers nothing to wait for right now")
            }
            app.buttons["Done"].tap()
        }
        tap("Home")

        XCTAssertTrue(banner.waitForExistence(timeout: 15), "Did not return to the home board from parks")
        app.buttons["Dismiss ride alert"].firstMatch.tap()
        XCTAssertTrue(waitUntilGone(banner), "Dismissing the ride alert did not take it off the board")
        record("82-ride-alert-dismissed")

        // Settings: the alerts, and the page about the widget with its preview
        openSettings(page: "Parks")
        openWidgetPage()
        record("83-ride-alert-widget")
    }

    /// Tonight's pick, from demo mode's sample: the banner, how the parks compare, leaving
    /// a park out in Settings, and putting the pick away.
    @MainActor
    func testTonightsPick() throws {
        try skipOnPhone()
        XCUIDevice.shared.orientation = .landscapeLeft
        app = aurora()
        app.launchArguments = ["-AuroraDemo", "YES", "-AuroraDemoTonight", "YES"]
        app.launch()
        noteLaunch("tonight")

        let banner = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Tonight's pick: EPCOT")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 40), "Tonight's pick did not appear on the board")
        XCTAssertTrue(banner.label.contains("Leave by 7:40") || banner.label.contains("Leave by 19:40"), "The pick does not say when to leave: \(banner.label)")
        let hasLiveData = liveTemperature.waitForExistence(timeout: 45)
        record("87-tonight-board", note: hasLiveData ? "live data arrived" : "no live data within 45 seconds")

        // The parks side by side
        banner.tap()
        XCTAssertTrue(text("How the others compare").waitForExistence(timeout: 15), "The pick did not open the Tonight tab")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Hollywood Studios")).firstMatch.exists, "The other parks are not compared")
        record("88-tonight-compared")
        app.swipeUp()
        XCTAssertTrue(text("Not tonight").waitForExistence(timeout: 10), "The parks that close too soon are not listed")
        record("89-tonight-compared-lower")
        app.swipeDown()
        tap("See the rides")
        XCTAssertFalse(text("How the others compare").exists, "See the rides did not open the park's own tab")
        tap("Home")

        // Settings: the parks it picks from
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 15), "Did not return to the home board from parks")
        openSettings(page: "Parks")
        let parksToPick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Parks to pick from")).firstMatch
        scrollIntoView(parksToPick)
        XCTAssertTrue(parksToPick.exists, "The Parks page has no choice of parks to pick from")
        record("89b-tonight-settings")
        parksToPick.tap()
        XCTAssertTrue(app.navigationBars["Parks to pick from"].waitForExistence(timeout: 10), "The parks to pick from did not open")
        let epic = app.switches["Universal Epic Universe"].firstMatch
        XCTAssertTrue(epic.waitForExistence(timeout: 10), "A followed park is missing from the parks to pick from")
        flip(epic)
        XCTAssertEqual(epic.value as? String, "0", "Leaving a park out did not stick")
        record("89c-tonight-parks")
        app.navigationBars["Parks to pick from"].buttons.element(boundBy: 0).tap()
        app.navigationBars["Parks"].buttons.element(boundBy: 0).tap()
        tap("Done")
        XCTAssertTrue(waitUntilGone(app.navigationBars["Settings"]), "Settings did not close")

        // Put away, it leaves the board
        XCTAssertTrue(banner.waitForExistence(timeout: 15), "The pick did not come back with the board")
        app.buttons["Put tonight's pick away until tomorrow"].firstMatch.tap()
        XCTAssertTrue(waitUntilGone(banner), "Putting the pick away did not take it off the board")
    }

    /// The photo frame with the simulator's own sample photos: allow access when iPadOS
    /// asks, choose the whole library and both kinds of memories, and preview the frame.
    @MainActor
    func testChoosingPhotosForTheFrame() throws {
        try skipOnPhone()
        XCUIDevice.shared.orientation = .landscapeLeft
        app = aurora()
        app.resetAuthorizationStatus(for: .photos)
        app.launchArguments = ["-AuroraDemo", "YES"]
        app.launch()
        noteLaunch("photos")

        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 40), "The home board did not appear")
        app.buttons["Settings"].tap()
        tap("Photo frame")
        XCTAssertTrue(app.navigationBars["Photo frame"].waitForExistence(timeout: 10), "The Photo frame page did not open")
        tap("Choose photos from this iPad…")
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "Full Access")).firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 20), "iPadOS did not ask for photo access")
        // Newer versions of iPadOS ask a second time, to be sure.
        for _ in 0..<2 where allow.waitForExistence(timeout: 5) {
            allow.tap()
            sleep(1)
        }

        tap("Photos to show")
        XCTAssertTrue(app.navigationBars["Photos to show"].waitForExistence(timeout: 10), "The photo picker did not open")
        for source in ["All photos", "On this day", "At the parks"] {
            tap(source)
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", source)).firstMatch
            XCTAssertTrue(row.isSelected, "Choosing \(source) did not stick")
        }
        record("85-photos-to-show")
        app.navigationBars["Photos to show"].buttons.element(boundBy: 0).tap()
        let chosen = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "All photos, On this day and At the parks")).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 10), "The Photo frame page does not say which photos were chosen")

        previewPhotoFrame()
        // A new simulator comes with a few sample photos. They are noted, not required.
        let photo = app.descendants(matching: .any)["frame-photo"]
        let hasPhoto = photo.waitForExistence(timeout: 20)
        record("86-photo-frame-photos", note: hasPhoto ? "a photo is showing" : "no photo showed within 20 seconds")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 15), "The photo frame did not close")
    }

    /// Park day mode, learned waits and the morning briefing. Demo mode moves the demo
    /// family's Magic Kingdom day to today.
    @MainActor
    func testParkDayAndBriefing() throws {
        try skipOnPhone()
        XCUIDevice.shared.orientation = .landscapeLeft
        app = aurora()
        app.launchArguments = ["-AuroraDemo", "YES", "-AuroraDemoParkDay", "YES"]
        #if arch(x86_64)
        // GitHub's Intel Macs can't read the briefing aloud and answer the test in time. The
        // usual ones do both, so the voice is heard there.
        app.launchArguments += ["-AuroraDemoSilent", "YES"]
        #endif
        app.launch()
        noteLaunch("park-day")

        // The plan for the day across the top of the board
        let banner = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Park day'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 40), "The park day banner did not appear")
        let hasLiveData = liveTemperature.waitForExistence(timeout: 45)
        // The park's own forecast follows the waits.
        sleep(4)
        record("60-park-day-board", note: hasLiveData ? "live data arrived" : "no live data within 45 seconds")
        banner.tap()
        XCTAssertTrue(text("Weather at Magic Kingdom").waitForExistence(timeout: 15), "The park day plan did not open")
        record("61-park-day-plan")
        app.swipeUp()
        record("62-park-day-plan-lower")

        // Typical waits for a ride in a park without predictions
        tap("Favorites")
        if openRide("Jurassic World VelociCoaster") {
            let typical = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Typical waits'")).firstMatch
            XCTAssertTrue(typical.waitForExistence(timeout: 10), "The ride's screen has no typical waits")
            record("63-ride-typical-waits")
            app.buttons["Done"].tap()
        }
        tap("Home")

        // The morning briefing, played from its settings page
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 15), "Did not return to the home board from parks")
        app.buttons["Settings"].tap()
        tap("Morning briefing")
        XCTAssertTrue(app.navigationBars["Morning briefing"].waitForExistence(timeout: 10), "The briefing settings did not open")
        record("64-settings-briefing")
        tap("Play it now")
        let stop = app.buttons["Stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 15), "The briefing did not appear")
        sleep(2)
        record("65-briefing")
        // The words leave by themselves once they have been read, and a slow Mac can take
        // that long to get here. It then plays them again, to stop them straight away.
        if !stop.exists {
            openSettings(page: "Morning briefing")
            tap("Play it now")
            XCTAssertTrue(stop.waitForExistence(timeout: 15), "The briefing did not appear a second time")
        }
        stop.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: stop)
        wait(for: [gone], timeout: 10)
        XCTAssertTrue(banner.exists, "The home board did not come back after the briefing")
    }

    /// The real calendar path: grant access when iPadOS asks, then add an event with the system editor.
    @MainActor
    func testConnectingTheCalendarAndAddingAnEvent() throws {
        try skipOnPhone()
        XCUIDevice.shared.orientation = .landscapeLeft
        app = aurora()
        app.resetAuthorizationStatus(for: .calendar)
        app.launch()
        noteLaunch("calendar")

        let connect = app.buttons["Connect Calendar"]
        XCTAssertTrue(connect.waitForExistence(timeout: 40), "The calendar tile did not offer to connect")
        let connectButtons = app.buttons.matching(NSPredicate(format: "label == %@", "Connect Calendar"))
        XCTAssertEqual(connectButtons.count, 1, "Only the calendar tile should offer to connect")
        record("50-calendar-not-connected")
        connect.firstMatch.tap()

        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Full Access"]
        XCTAssertTrue(allow.waitForExistence(timeout: 20), "iPadOS did not ask for calendar access")
        if allow.exists { allow.tap() }
        XCTAssertTrue(text("Today").waitForExistence(timeout: 20), "The calendar tile did not show the agenda once access was granted")
        record("51-calendar-connected")

        text("Calendar").tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 15), "The calendar screen did not open")
        tap("Add event")
        let title = app.textFields["Title"]
        // The editor is iPadOS's own, and a slow simulator takes its time bringing it up.
        XCTAssertTrue(title.waitForExistence(timeout: 60), "The event editor did not open")
        if title.exists {
            title.tap()
            title.typeText("Pancake breakfast")
            record("52-event-editor")
            saveEvent()
        }
        let added = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Pancake breakfast'")).firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 20), "The new event did not appear on the calendar")
        record("53-calendar-with-event")
    }

    /// The iPhone layout: the board as a list to scroll, each tile's screen, the
    /// emergency page's call button, and Settings without the wall-display pages.
    @MainActor
    func testPhoneScreensOpen() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "This test is for an iPhone.")
        app = aurora()
        app.launchArguments = ["-AuroraDemo", "YES"]
        app.launch()
        noteLaunch("phone")

        // The board, top to bottom
        XCTAssertTrue(text("Calendar").waitForExistence(timeout: 40), "The board did not appear")
        XCTAssertTrue(app.buttons["Emergency page"].exists, "The board has no emergency button")
        XCTAssertTrue(app.buttons["Settings"].exists, "The board has no settings button")
        let hasLiveData = liveTemperature.waitForExistence(timeout: 45)
        record("80-phone-home", note: hasLiveData ? "live data arrived" : "no live data within 45 seconds")
        // Tiles answer a touch and hold, which must not stop the list scrolling under a
        // finger that lands on one.
        let calendarTop = text("Calendar").frame.minY
        app.swipeUp()
        // A simulator that has only just started can lose the first touch it is sent.
        if text("Calendar").frame.minY > calendarTop - 50 {
            app.swipeUp()
        }
        XCTAssertLessThan(text("Calendar").frame.minY, calendarTop - 50, "The board did not scroll under a finger on a tile")
        record("81-phone-home-middle")
        app.swipeUp()
        app.swipeUp()
        record("82-phone-home-bottom")

        // Each tile's screen
        for (index, tile) in ["Calendar", "Weather", "Meals", "Parks", "Traffic", "Countdowns"].enumerated() {
            openTile(tile)
            record("\(83 + index)-phone-\(tile.lowercased())")
            tap("Home")
        }

        // The emergency page, with a number to call
        scrollIntoView(app.buttons["Emergency page"])
        app.buttons["Emergency page"].tap()
        let emergencyBanner = app.descendants(matching: .any)["emergency-banner"]
        XCTAssertTrue(emergencyBanner.waitForExistence(timeout: 10), "The emergency page did not open")
        let emergencyContact = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Emergency contact: Aunt Jess")).firstMatch
        XCTAssertTrue(emergencyContact.exists, "The emergency page is missing the emergency contact")
        record("90-phone-emergency")
        let doctor = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Dr. Rivera")).firstMatch
        scrollIntoView(doctor)
        doctor.tap()
        // A button, as the little phone beside each number on the page goes by "Call" too.
        let call = app.buttons["Call"].firstMatch
        #if arch(x86_64)
        // GitHub's Intel Macs can take seconds over a tap, which then does nothing.
        if !call.waitForExistence(timeout: 10) { doctor.tap() }
        #endif
        XCTAssertTrue(call.waitForExistence(timeout: 10), "The number has no call button on iPhone")
        record("91-phone-emergency-call")
        tap("Done")
        tap("Home")

        // Settings, without the pages for an iPad on the wall
        scrollIntoView(app.buttons["Settings"])
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15), "Settings did not open")
        XCTAssertFalse(app.buttons["Hub mode"].exists, "Hub mode is for an iPad, not a phone")
        XCTAssertFalse(app.buttons["Photo frame"].exists, "The photo frame is for an iPad, not a phone")
        record("92-phone-settings")

        // Arranging the list: each tile is a row with arrows and a height
        tap("Home board and look")
        tap("Arrange the board")
        XCTAssertTrue(text("Arrange your board").waitForExistence(timeout: 15), "Arranging did not start from Settings")
        XCTAssertTrue(app.buttons["Emergency page"].firstMatch.exists, "The emergency button is missing while arranging")
        XCTAssertTrue(app.buttons["Move Weather up"].waitForExistence(timeout: 10), "The list has no arrows to move a tile")
        record("93-phone-arrange")
        if app.buttons["Move Weather up"].exists {
            app.buttons["Move Weather up"].tap()
            sleep(1)
            XCTAssertLessThan(text("Weather").frame.minY, text("Calendar").frame.minY, "The weather tile did not move above the calendar")
            record("94-phone-arrange-moved")
            tap("Reset")
            tap("Reset the layout")
            sleep(1)
            XCTAssertLessThan(text("Calendar").frame.minY, text("Weather").frame.minY, "Reset did not put the list back in order")
        }
        tap("Done")
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10), "Arranging did not end")
    }

    /// The parks' news on an iPhone: a ride alert and tonight's pick across the top of the
    /// list, the Tonight tab in its sheet, and the page about the widget.
    @MainActor
    func testPhoneParksNews() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "This test is for an iPhone.")
        app = aurora()
        app.launchArguments = ["-AuroraDemo", "YES", "-AuroraDemoTonight", "YES", "-AuroraDemoRideAlert", "YES"]
        app.launch()
        noteLaunch("phone-parks")

        let pick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Tonight's pick: EPCOT")).firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 40), "Tonight's pick did not appear on the board")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Ride alert: Slinky Dog Dash")).firstMatch.exists, "The ride alert did not appear on the board")
        let hasLiveData = liveTemperature.waitForExistence(timeout: 45)
        record("95-phone-parks-news", note: hasLiveData ? "live data arrived" : "no live data within 45 seconds")
        pick.tap()
        XCTAssertTrue(text("How the others compare").waitForExistence(timeout: 15), "The pick did not open the Tonight tab")
        record("96-phone-tonight")
        tap("Home")

        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 15), "Did not return to the board from parks")
        openSettings(page: "Parks")
        openWidgetPage()
        record("97-phone-widget")
    }

    /// An iPhone at one of the accessibility text sizes, twice as big as usual, where words
    /// wrap and what sits side by side at other sizes is stacked.
    @MainActor
    func testPhoneLargestText() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "This test is for an iPhone.")
        app = aurora()
        app.launchArguments = [
            "-AuroraDemo", "YES", "-AuroraDemoAlert", "YES", "-AuroraDemoTonight", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL",
        ]
        app.launch()
        noteLaunch("phone-largest-text")
        XCTAssertTrue(text("Calendar").waitForExistence(timeout: 40), "The board did not appear")
        let hasLiveData = liveTemperature.waitForExistence(timeout: 45)
        record("100-phone-largest-home", note: hasLiveData ? "live data arrived" : "no live data within 45 seconds")

        // The emergency page, which has to be readable at any size
        app.buttons["Emergency page"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["emergency-banner"].waitForExistence(timeout: 10), "The emergency page did not open")
        record("101-phone-largest-emergency")
        // A number broken in two is easily misread, so each has to stay as tall as one line,
        // like a name, whose type is about the same size.
        let line = text("Aunt Jess").frame.height
        let numbers = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[0-9() -]{10,}$")).allElementsBoundByIndex
        XCTAssertGreaterThan(numbers.count, 5, "The emergency page is missing numbers")
        for number in numbers {
            XCTAssertLessThan(number.frame.height, line * 1.5, "\(number.label) is broken over several lines")
        }
        scrollIntoView(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Dr. Rivera")).firstMatch)
        record("102-phone-largest-emergency-lower")
        tap("Home")

        // The parks: how the evening compares, and the crowd calendar
        let pick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Tonight's pick: EPCOT")).firstMatch
        scrollIntoView(pick)
        XCTAssertTrue(pick.exists, "Tonight's pick is not on the board")
        pick.tap()
        XCTAssertTrue(text("How the others compare").waitForExistence(timeout: 15), "The pick did not open the Tonight tab")
        app.swipeUp()
        app.swipeUp()
        record("103-phone-largest-tonight")
        // Only a tab or two fit beside the open one, so the way there is one at a time.
        for tab in ["Favorites", "Shows", "Crowds"] {
            tap(tab)
            sleep(1)
        }
        XCTAssertTrue(text("Expected crowds").waitForExistence(timeout: 10), "The Crowds tab did not open")
        app.swipeUp()
        record("104-phone-largest-crowds")
        tap("Home")

        // A storm warning in full
        openTile("Weather")
        record("105-phone-largest-weather")
        tap("Home")

        // The calendar as a list, and by person
        openTile("Calendar")
        for (index, view) in ["Agenda", "Family"].enumerated() {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "View, ")).firstMatch.tap()
            let choice = app.buttons[view].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 5), "The calendar has no \(view) view")
            choice.tap()
            sleep(2)
            record("\(106 + index)-phone-largest-calendar-\(view.lowercased())")
        }
        tap("Home")
    }

    // MARK: Helpers

    /// Opens a tile's screen from an iPhone's board, scrolling to the tile first.
    @MainActor
    private func openTile(_ title: String) {
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 15), "Did not return to the board")
        let tile = text(title)
        scrollIntoView(tile)
        XCTAssertTrue(tile.exists, "The \(title) tile is missing")
        guard tile.exists else { return }
        tile.tap()
        let home = app.buttons["Home"]
        #if arch(x86_64)
        // GitHub's Intel Macs can take so long over a tap that it counts as touching and holding
        // the tile, which starts arranging the board. The tile then gets another tap.
        if !home.waitForExistence(timeout: 15), text("Arrange your board").exists {
            tap("Done")
            scrollIntoView(tile)
            tile.tap()
        }
        #endif
        XCTAssertTrue(home.waitForExistence(timeout: 15), "The \(title) screen did not open")
        sleep(2)
    }

    /// Opens one of Settings' pages from the board. Its row can be below the fold, where the
    /// board behind the sheet has something of the same name.
    @MainActor
    private func openSettings(page: String) {
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15), "Settings did not open")
        let row = app.collectionViews.buttons[page].firstMatch
        scrollIntoView(row)
        XCTAssertTrue(row.exists, "Settings has no \(page) page")
        row.tap()
        XCTAssertTrue(app.navigationBars[page].waitForExistence(timeout: 10), "The \(page) page did not open")
    }

    /// Opens a starred ride's screen from the parks' favorites, and says whether it could.
    ///
    /// The rides are live, so they are given time to arrive. While their service can't be
    /// reached there is no ride to open, and then the parks have to say so.
    @MainActor
    private func openRide(_ name: String) -> Bool {
        let ride = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        guard ride.waitForExistence(timeout: 90) else {
            let reason = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "service")).firstMatch
            XCTAssertTrue(reason.exists, "\(name) is not among the favorites, and nothing says why")
            print("No rides to open: \(reason.exists ? reason.label : "no reason given")")
            return false
        }
        ride.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 10), "The ride's screen did not open")
        return true
    }

    /// From Settings' Parks page, opens the page about the starred waits widget.
    @MainActor
    private func openWidgetPage() {
        let link = app.buttons["Waits widget"].firstMatch
        scrollIntoView(link)
        XCTAssertTrue(link.exists, "The Parks page does not lead to the widget")
        link.tap()
        XCTAssertTrue(app.navigationBars["Waits widget"].waitForExistence(timeout: 10), "The page about the widget did not open")
        XCTAssertTrue(text("On the Lock Screen").waitForExistence(timeout: 10), "The page shows no preview of the widget")
        sleep(1)
    }

    /// The iPad tests turn the screen sideways and open the wall-display pages.
    @MainActor
    private func skipOnPhone() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .phone, "This test is for an iPad; testPhoneScreensOpen covers the iPhone.")
    }

    /// Scrolls the board, or a page longer than the screen, until the element can be
    /// touched: down first, then back up.
    ///
    /// The way back is a drag from the middle of the screen, a little at a time. A swipe down
    /// starts near the top, which on an iPad is the title bar of the Settings sheet, and pulls
    /// the whole sheet away instead of scrolling its page.
    ///
    /// A swipe can also take a row too far, up behind the page's title bar. XCTest calls it
    /// hittable there, but a touch lands on the bar, so the row is brought back down first.
    ///
    /// Each look at the element has the app go through all that is on screen, which a slow Mac
    /// takes seconds over, so there is not one more than needed. (A loop's `where` would go on
    /// looking after the element has been found.)
    @MainActor
    private func scrollIntoView(_ element: XCUIElement) {
        func isBehindTitleBar() -> Bool {
            let bar = app.navigationBars.firstMatch
            return bar.exists && element.frame.midY < bar.frame.maxY
        }
        for _ in 0..<6 {
            if element.exists && element.isHittable {
                if !isBehindTitleBar() { return }
                break
            }
            app.swipeUp()
        }
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        for _ in 0..<16 {
            if element.exists && element.isHittable && !isBehindTitleBar() { return }
            middle.press(forDuration: 0.05, thenDragTo: lower)
        }
    }

    /// Opens the photo frame from its settings page.
    ///
    /// A busy simulator has been seen to lose a touch, with nothing on screen reacting to it.
    /// That still counts as a failure, but the test touches the button again and says what
    /// came of it, which tells a lost touch from a button that doesn't work.
    @MainActor
    private func previewPhotoFrame() {
        scrollIntoView(app.buttons["Preview the photo frame"])
        tap("Preview the photo frame")
        let frame = app.otherElements["photo-frame"]
        guard !frame.waitForExistence(timeout: 10) else { return }
        tap("Preview the photo frame")
        let opened = frame.waitForExistence(timeout: 10)
        XCTFail("The photo frame did not appear at the first touch, \(opened ? "but did" : "or") at the second")
    }

    /// The weather tile's temperature, such as "62°", which appears once live weather
    /// arrives. Tiles no longer say "Updated just now", so this stands in for it.
    @MainActor
    private var liveTemperature: XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^-?[0-9]+°$")).firstMatch
    }

    /// Taps the event editor's confirm button. Its label differs between iPadOS
    /// versions, and newer ones draw it as a bare checkmark.
    @MainActor
    private func saveEvent() {
        let names = ["Add", "Done", "Save"]
        let named = NSPredicate(format: "label IN %@ OR identifier IN %@", names, names)
        let bar = app.navigationBars["New Event"]
        if bar.waitForExistence(timeout: 10) {
            let buttons = bar.buttons.allElementsBoundByIndex
            print("Event editor buttons: \(buttons.map { "\($0.identifier)|\($0.label)" })")
            let confirm = bar.buttons.matching(named).firstMatch
            if confirm.exists {
                confirm.tap()
            } else if let last = buttons.last {
                last.tap()
            } else {
                XCTFail("The event editor has no buttons")
            }
            return
        }
        let confirm = app.buttons.matching(named).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "The event editor has no confirm button")
        if confirm.exists { confirm.tap() }
    }

    /// An event on the calendar's week view whose title starts with this. The week draws
    /// its events as buttons, unlike the calendar tile on the board behind it.
    @MainActor
    private func event(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    /// Flips a switch on a form by touching the switch itself, at the end of its row. A
    /// tap in the middle of the row lands on its label and changes nothing.
    ///
    /// On GitHub's Intel Macs a switch has been seen to ignore every quick tap, while buttons
    /// took theirs. So the touch is held for a moment if a tap did nothing, then for longer,
    /// and at last the switch is slid across. Those Macs also take a while to show a change,
    /// and touched again before that, the switch would go back to where it was.
    @MainActor
    private func flip(_ toggle: XCUIElement) {
        let before = toggle.value as? String
        let control = toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5))
        for touch in 1...4 {
            switch touch {
            case 1: control.tap()
            case 2: control.press(forDuration: 0.3)
            case 3: control.press(forDuration: 0.8)
            default:
                // Towards the row's text to switch off, and away from it to switch on.
                let end = CGVector(dx: before == "1" ? 0.78 : 1, dy: 0.5)
                control.press(forDuration: 0.3, thenDragTo: toggle.coordinate(withNormalizedOffset: end))
            }
            for _ in 0..<6 {
                if (toggle.value as? String) != before {
                    if touch > 1 { print("The switch took \(touch) touches to flip") }
                    return
                }
                sleep(1)
            }
        }
    }

    /// Gives a change on screen the time it needs, such as tiles sliding to a new place. That
    /// takes under a second, but a slow Mac can still be drawing it seconds later.
    @MainActor
    private func waitUntil(_ isDone: () -> Bool) {
        for _ in 0..<10 {
            sleep(1)
            if isDone() { return }
        }
    }

    /// Waits for something to leave the screen, such as a sheet being put away.
    @MainActor
    private func waitUntilGone(_ element: XCUIElement, seconds: Int = 10) -> Bool {
        for _ in 0..<seconds {
            if !element.exists { return true }
            sleep(1)
        }
        return !element.exists
    }

    @MainActor
    private func text(_ label: String) -> XCUIElement {
        app.staticTexts[label].firstMatch
    }

    /// Taps the button or text with this label. A row that combines several pieces of
    /// text into one label is matched by the part given here.
    @MainActor
    private func tap(_ label: String) {
        let button = app.buttons[label].firstMatch
        if button.waitForExistence(timeout: 8) {
            button.tap()
            return
        }
        // Buttons come first: text behind an open sheet can carry the same label.
        let contains = NSPredicate(format: "label CONTAINS %@", label)
        let candidates = [
            app.buttons.matching(contains).firstMatch,
            text(label),
            app.staticTexts.matching(contains).firstMatch,
        ]
        // Text behind a full screen can match too, so something that can be touched comes first.
        guard let match = candidates.first(where: { $0.exists && $0.isHittable }) ?? candidates.first(where: { $0.exists }) else {
            XCTFail("Nothing on screen is labelled \(label)")
            return
        }
        match.tap()
    }

    /// Aurora, to be launched without its log.
    ///
    /// Apple's test tool works from inside the app, and writes each thing it reads off the
    /// screen to the app's log, a line at a time. That took longer than the reading itself, and
    /// on GitHub's Intel Macs the app could fall so far behind that the test gave up on it.
    @MainActor
    private func aurora() -> XCUIApplication {
        let aurora = XCUIApplication()
        aurora.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        return aurora
    }

    /// Attaches a screenshot taken as the app launched, kept only if the test goes on to
    /// fail. It shows whether the app had drawn its board when a slow simulator gave up on it.
    @MainActor
    private func noteLaunch(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "00-launch-\(name)"
        attachment.lifetime = .deleteOnSuccess
        add(attachment)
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
        lines.prefix(60).forEach { print($0) }
        if lines.count > 60 { print("(\(lines.count - 60) more)") }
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
            lines.append("\(kind) \(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height)) \(element.label.prefix(70))")
        }
        for child in element.children {
            collect(child, into: &lines)
        }
    }
}
