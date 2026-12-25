import AuroraCore
import Foundation
import UIKit

/// A made-up family with a full calendar, for trying Aurora without setting anything up.
///
/// Launch with `-AuroraDemo YES` (in Xcode: Product → Scheme → Edit Scheme → Run →
/// Arguments). Demo mode uses its own throwaway settings and never reads the real
/// calendar. Weather and waits are still live. The screenshots in the README and the
/// UI smoke tests both run in demo mode.
enum DemoMode {
    static var isOn: Bool {
        UserDefaults.standard.bool(forKey: "AuroraDemo")
    }

    /// Adds a sample storm warning, so the banner can be seen and tested. Launch with
    /// `-AuroraDemoAlert YES` as well as `-AuroraDemo YES`.
    static var showsSampleAlert: Bool {
        isOn && UserDefaults.standard.bool(forKey: "AuroraDemoAlert")
    }

    /// Moves the demo family's Magic Kingdom day to today, so park day mode can be seen
    /// and tested. Launch with `-AuroraDemoParkDay YES` as well as `-AuroraDemo YES`.
    static var showsParkDay: Bool {
        isOn && UserDefaults.standard.bool(forKey: "AuroraDemoParkDay")
    }

    /// Gives Mom a sample photo in place of her emoji, so photos can be seen and tested.
    /// Launch with `-AuroraDemoPhoto YES` as well as `-AuroraDemo YES`.
    static var showsSamplePhoto: Bool {
        isOn && UserDefaults.standard.bool(forKey: "AuroraDemoPhoto")
    }

    /// Shows a ride alert that has just gone off, so its banner can be seen and tested.
    /// Launch with `-AuroraDemoRideAlert YES` as well as `-AuroraDemo YES`.
    static var showsRideAlert: Bool {
        isOn && UserDefaults.standard.bool(forKey: "AuroraDemoRideAlert")
    }

    /// How many seconds after launch a ride alert goes off, to see one arrive while the board
    /// is on screen. Launch with `-AuroraDemoRideAlertAfter 6` as well as `-AuroraDemo YES`.
    static var rideAlertDelay: Double? {
        let seconds = UserDefaults.standard.double(forKey: "AuroraDemoRideAlertAfter")
        return isOn && seconds > 0 ? seconds : nil
    }

    /// Shows the briefing's words without reading them aloud, until Stop is pressed. A Mac
    /// without a graphics card has too much to do with the voice and its moving waves to
    /// answer a test as well. Launch with `-AuroraDemoSilent YES` as well as `-AuroraDemo YES`.
    static var isSilent: Bool {
        isOn && UserDefaults.standard.bool(forKey: "AuroraDemoSilent")
    }

    /// Shows a made-up pick for tonight, as it would look at 4:30 PM, so the banner and
    /// the Tonight tab can be seen and tested at any hour. Launch with
    /// `-AuroraDemoTonight YES` as well as `-AuroraDemo YES`.
    static var showsTonight: Bool {
        isOn && UserDefaults.standard.bool(forKey: "AuroraDemoTonight")
    }

    /// The theme to show the demo in, by its id, such as `sunrise`. Launch with
    /// `-AuroraDemoTheme sunrise` as well as `-AuroraDemo YES`.
    static var theme: String? {
        isOn ? UserDefaults.standard.string(forKey: "AuroraDemoTheme") : nil
    }

    /// Tonight's pick from made-up waits, drives and shows, weighed up as real ones are.
    static func sampleTonight(today: LocalDay = .today) -> TonightsPick {
        func at(_ hour: Double) -> Date {
            today.start(in: .current).addingTimeInterval(hour * 3600)
        }
        let dry = (12..<24).map { hour in
            HourlyWeather(time: at(Double(hour)), temperatureC: 24, precipitationChance: 5, condition: .mostlyClear, isDay: hour < 18)
        }
        func evening(_ name: String, closes: Double, wait: Int, crowd: CrowdLevel, drive: Double, show: (name: String, hour: Double)? = nil, starred: Int = 0) -> ParkEvening? {
            guard let park = ParksSettings.orlandoParks.first(where: { ParkDayFinder.shortName($0.name) == name }) else { return nil }
            return ParkEvening(
                park: park,
                hours: ParkHours(day: today, kind: .operating, opens: at(9), closes: at(closes)),
                averageWait: wait,
                crowd: crowd,
                drive: drive * 60,
                forecast: dry,
                shows: show.map { [ShowTimes(name: $0.name, times: [at($0.hour)])] } ?? [],
                starredRidesOpen: starred,
                timeZone: .current
            )
        }
        // Magic Kingdom closes early, as on the night of a ticketed party.
        let evenings = [
            evening("Magic Kingdom", closes: 18, wait: 31, crowd: .busy, drive: 38, starred: 2),
            evening("EPCOT", closes: 21, wait: 22, crowd: .quiet, drive: 31, show: ("Luminous The Symphony of Us", 21)),
            evening("Hollywood Studios", closes: 21, wait: 41, crowd: .busy, drive: 33, show: ("Fantasmic!", 20.5), starred: 1),
            evening("Animal Kingdom", closes: 18, wait: 27, crowd: .quiet, drive: 36),
            evening("Universal Studios", closes: 20, wait: 28, crowd: .quiet, drive: 24),
            evening("Islands of Adventure", closes: 20, wait: 34, crowd: .busy, drive: 24, starred: 1),
            evening("Epic Universe", closes: 21, wait: 48, crowd: .veryBusy, drive: 27, starred: 2),
        ].compactMap { $0 }
        return TonightsPick.make(from: evenings, at: at(16.5), homeTimeZone: .current)
    }

    /// Slinky Dog Dash, down to a 25 minute wait just now.
    static func sampleRideAlert(now: Date = Date()) -> FiredWaitAlert {
        let alert = WaitAlert(
            rideID: "399aa0a1-98e2-4d2b-b297-2b451e9665e1",
            rideName: "Slinky Dog Dash",
            parkName: "Disney's Hollywood Studios",
            trigger: .waitAtMost(30),
            setAt: now.addingTimeInterval(-3600),
            expires: now.addingTimeInterval(6 * 3600)
        )
        return FiredWaitAlert(alert: alert, wait: 25, firedAt: now)
    }

    /// A made-up storm warning for Orlando, clearly marked as a sample.
    static func sampleAlert(now: Date = Date()) -> WeatherAlert {
        WeatherAlert(
            id: "demo-alert",
            event: "Severe Thunderstorm Warning",
            headline: "Sample warning for demo mode",
            severity: .severe,
            urgency: "Immediate",
            area: "Orange, FL (sample)",
            onset: now.addingTimeInterval(-600),
            ends: now.addingTimeInterval(45 * 60),
            details: "This is a sample warning that only appears in demo mode. A real warning reads like this: severe thunderstorms with wind gusts to 60 mph and quarter-size hail are moving across the area.",
            instruction: "For safety, move to an interior room on the lowest floor of a building.",
            sender: "Aurora demo mode"
        )
    }

    /// A settings file in the temporary folder, rewritten on every launch.
    static func makeStore() -> SettingsStore {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuroraDemo", isDirectory: true)
            .appendingPathComponent("settings.json")
        let store = SettingsStore(fileURL: file)
        var demo = settings
        if showsSamplePhoto, let photo = saveSamplePhoto(beside: file),
           let index = demo.family.firstIndex(where: { $0.id == mom.id }) {
            demo.family[index].photoID = photo
        }
        try? store.save(demo)
        return store
    }

    /// Draws a made-up photo of someone, makes it into a picture the way a photo picked from
    /// the library is made into one, and saves it beside the demo's settings.
    private static func saveSamplePhoto(beside settingsFile: URL) -> UUID? {
        let size = CGSize(width: 1200, height: 900)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let photo = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { context in
            // A warm evening sky behind someone in a coral shirt.
            let sky = [
                UIColor(red: 0.99, green: 0.84, blue: 0.62, alpha: 1).cgColor,
                UIColor(red: 0.55, green: 0.78, blue: 0.95, alpha: 1).cgColor,
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sky, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            UIColor(red: 1, green: 0.42, blue: 0.42, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 380, y: 560, width: 440, height: 520)).fill()
            UIColor(red: 0.96, green: 0.80, blue: 0.66, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 480, y: 250, width: 240, height: 290)).fill()
            UIColor(red: 0.35, green: 0.22, blue: 0.15, alpha: 1).setFill()
            UIBezierPath(arcCenter: CGPoint(x: 600, y: 330), radius: 130, startAngle: .pi, endAngle: 0, clockwise: true).fill()
        }
        guard let picture = FamilyPhotos.square(from: photo) else { return nil }
        let id = UUID(uuidString: "00000000-0000-4000-8000-0000000000A0")!
        return try? FamilyPhotoStore(besideSettingsFile: settingsFile).save(picture, as: id)
    }

    private static let mia = FamilyMember(
        id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!,
        name: "Mia", emoji: "🦄", color: .orchid, calendarIDs: ["demo-mia"]
    )
    private static let sam = FamilyMember(
        id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!,
        name: "Sam", emoji: "🚀", color: .ocean, calendarIDs: ["demo-sam"]
    )
    private static let mom = FamilyMember(
        id: UUID(uuidString: "00000000-0000-4000-8000-000000000003")!,
        name: "Mom", emoji: "🌟", color: .coral, calendarIDs: ["demo-mom"]
    )
    private static let dad = FamilyMember(
        id: UUID(uuidString: "00000000-0000-4000-8000-000000000004")!,
        name: "Dad", emoji: "🎧", color: .mint, calendarIDs: ["demo-dad"]
    )

    static var settings: HubSettings {
        var settings = HubSettings()
        settings.family = [mia, sam, mom, dad]
        settings.parks.favoriteAttractionIDs = [
            "5a43d1a7-ad53-4d25-abfe-25625f0da304",   // TRON Lightcycle / Run
            "9d4d5229-7142-44b6-b4fb-528920969a2c",   // Seven Dwarfs Mine Train
            "399aa0a1-98e2-4d2b-b297-2b451e9665e1",   // Slinky Dog Dash
            "dbc4f0d8-fdef-4dfc-a1c2-33917f742f40",   // Harry Potter and the Battle at the Ministry
            "43df71bf-aa7c-46c0-925c-46f69d8bf23f",   // Mario Kart: Bowser's Challenge
            "61079a31-4165-4fb0-b36f-c01c5971f80a",   // Jurassic World VelociCoaster
        ]
        settings.countdowns.calendarIDs = ["demo-countdowns"]
        // One countdown made on the iPad, beside those from the countdowns calendar.
        let today = LocalDay.today
        settings.countdowns.localCountdowns = [
            LocalCountdown(title: "Camping trip", emoji: "🏕️", firstDay: today.adding(days: 60), lastDay: today.adding(days: 62), color: .lime),
        ]
        // The demo family lives in Winter Park, about half an hour from Disney.
        settings.traffic = TrafficSettings(
            usesDeviceLocation: false,
            home: Place(id: "demo-home", name: "Home", latitude: 28.5999, longitude: -81.3392, timeZoneID: "America/New_York")
        )
        settings.meals.calendarID = "demo-meals"
        // Made-up numbers from the 555-01xx range, which is kept for fiction.
        settings.emergency = EmergencyInfo(
            address: "45 Sample Lane, Winter Park, FL 32789",
            emergencyContact: EmergencyContact(name: "Aunt Jess", role: "Lives five minutes away and has a key", phone: "(407) 555-0166"),
            contacts: [
                EmergencyContact(name: "Mom", role: "Cell", phone: "(407) 555-0142"),
                EmergencyContact(name: "Dad", role: "Cell", phone: "(407) 555-0177"),
                EmergencyContact(name: "Grandma Rose", role: "Ten minutes away", phone: "(407) 555-0123"),
                EmergencyContact(name: "The Garcias", role: "Next-door neighbors", phone: "(407) 555-0188"),
            ],
            healthNotes: [
                HealthNote(
                    memberID: sam.id,
                    allergies: "Peanuts and tree nuts",
                    medications: "EpiPen Jr. in the kitchen drawer by the fridge",
                    notes: "His allergy action plan is on the fridge."
                ),
                HealthNote(memberID: mia.id, allergies: "Penicillin", medications: "Asthma inhaler, in the front pocket of her backpack"),
            ],
            doctors: [
                EmergencyContact(name: "Dr. Rivera", role: "Pediatrician", phone: "(407) 555-0110"),
                EmergencyContact(name: "Nurse line", role: "Nights and weekends", phone: "(407) 555-0111"),
                .poisonControl,
            ],
            notes: "Bedtime is 8:00 for Sam and 8:30 for Mia. The first-aid kit is under the bathroom sink, and there's a flashlight in the hall closet."
        )
        // A demo should look the same at any hour, so it never dims, closes screens,
        // or starts the photo frame on its own. Settings can still preview the frame.
        settings.hubMode.dimAtNight = false
        settings.hubMode.returnHomeAfterSeconds = 0
        settings.photoFrame.isEnabled = false
        if let theme {
            settings.themeID = theme
        }
        return settings
    }

    static let calendars = [
        CalendarInfo(id: "demo-mia", title: "Mia", account: "Demo", color: PaletteColor.orchid.rgb),
        CalendarInfo(id: "demo-sam", title: "Sam", account: "Demo", color: PaletteColor.ocean.rgb),
        CalendarInfo(id: "demo-mom", title: "Mom", account: "Demo", color: PaletteColor.coral.rgb),
        CalendarInfo(id: "demo-dad", title: "Dad", account: "Demo", color: PaletteColor.mint.rgb),
        CalendarInfo(id: "demo-family", title: "Family", account: "Demo", color: PaletteColor.sunshine.rgb),
        CalendarInfo(id: "demo-countdowns", title: "Countdowns", account: "Demo", color: PaletteColor.grape.rgb),
        CalendarInfo(id: "demo-meals", title: "Meals", account: "Demo", color: PaletteColor.tangerine.rgb),
    ]

    /// Three weeks of plans arranged around `today`.
    static func events(around today: LocalDay, family: [FamilyMember]) -> [AgendaEvent] {
        var events: [AgendaEvent] = []

        func add(_ title: String, calendar: String, day offset: Int, at hour: Double? = nil, hours: Double = 1, days: Int = 1, place: String? = nil) {
            let dayStart = today.adding(days: offset).start(in: .current)
            let start = dayStart.addingTimeInterval((hour ?? 0) * 3600)
            let end = hour == nil
                ? today.adding(days: offset + days).start(in: .current).addingTimeInterval(-1)
                : start.addingTimeInterval(hours * 3600)
            let info = calendars.first { $0.id == calendar }
            events.append(AgendaEvent(
                id: "demo-\(events.count)",
                title: title,
                start: start,
                end: end,
                isAllDay: hour == nil,
                calendarID: calendar,
                calendarName: info?.title ?? "",
                color: family.owner(ofCalendar: calendar)?.color.rgb ?? info?.color ?? PaletteColor.sky.rgb,
                location: place
            ))
        }

        add("Pajama day at school", calendar: "demo-mia", day: 0)
        add("School drop-off", calendar: "demo-mom", day: 0, at: 8.25, hours: 0.5)
        add("Soccer practice", calendar: "demo-sam", day: 0, at: 15.5, place: "Field 3")
        add("Dentist", calendar: "demo-mia", day: 1, at: 9, place: "Dr. Patel")
        add("Piano lesson", calendar: "demo-sam", day: 1, at: 17, hours: 0.75)
        add("Date night", calendar: "demo-dad", day: 1, at: 19, hours: 2.5)
        add("Grandma visits", calendar: "demo-family", day: 2, days: 3)
        add("Magic Kingdom day", calendar: "demo-family", day: showsParkDay ? 0 : 2, at: 9, hours: 10, place: "Rope drop!")
        add("Library books due", calendar: "demo-mia", day: 4)
        add("Swim lessons", calendar: "demo-sam", day: 4, at: 16)
        add("Book club", calendar: "demo-mom", day: 5, at: 19, hours: 1.5)
        add("Farmers market", calendar: "demo-family", day: 6, at: 9, hours: 2)
        add("Science fair", calendar: "demo-mia", day: 8, at: 13, hours: 2, place: "School gym")
        add("Band rehearsal", calendar: "demo-dad", day: 9, at: 20, hours: 2)
        add("Sam's birthday", calendar: "demo-sam", day: 11)
        add("Birthday party", calendar: "demo-family", day: 11, at: 14, hours: 3, place: "Our house")
        add("Epic Universe trip", calendar: "demo-family", day: 16, days: 2)
        add("Parent-teacher night", calendar: "demo-mom", day: -2, at: 18)
        add("Movie night", calendar: "demo-family", day: -1, at: 19, hours: 2)

        // Countdowns
        add("🎂 Sam turns 9", calendar: "demo-countdowns", day: 11)
        add("🎢 Epic Universe", calendar: "demo-countdowns", day: 16, days: 2)
        add("🏖️ Beach week", calendar: "demo-countdowns", day: 40, days: 5)
        let christmas = LocalDay(year: today.month == 12 && today.day > 25 ? today.year + 1 : today.year, month: 12, day: 25)
        add("🎄 Christmas", calendar: "demo-countdowns", day: today.days(until: christmas))

        // Dinners for the next week and a half
        let dinners = [
            "🌮 Taco night", "🍝 Spaghetti and meatballs", "🍕 Homemade pizza", "🍔 Grill burgers",
            "🥘 Slow-cooker chili", "🍣 Sushi takeout", "🥞 Breakfast for dinner", "🍗 Roast chicken",
            "🥗 Big salad night", "🌯 Burrito bowls", "🍜 Ramen night",
        ]
        for (offset, dinner) in dinners.enumerated() {
            add(dinner, calendar: "demo-meals", day: offset)
        }
        add("🥯 Bagels", calendar: "demo-meals", day: 2, at: 8, hours: 0.5)
        return events
    }
}
