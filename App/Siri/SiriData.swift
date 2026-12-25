import AuroraCore
import EventKit
import MapKit
import Foundation
import UIKit

/// What Siri's questions need. Siri can ask while Aurora is closed, so everything is
/// read fresh from the saved settings, the feeds, and the iPad's calendars.
enum SiriData {
    /// Where Aurora keeps its files: Application Support/Aurora.
    static var folder: URL {
        HubModel.defaultStore.fileURL.deletingLastPathComponent()
    }

    /// The names of rides in followed parks, saved by the parks tile after each refresh.
    static var rideDirectoryFile: JSONFile<[RideDirectoryEntry]> {
        JSONFile(url: folder.appendingPathComponent("rides.json"))
    }

    /// The quickest drive seen to each park, kept by the traffic tile.
    static var driveBaselineFile: JSONFile<DriveBaseline> {
        JSONFile(url: folder.appendingPathComponent("drive-times.json"))
    }

    /// Typical waits the parks tile has learned.
    static var waitHistoryFile: JSONFile<WaitHistory> {
        JSONFile(url: folder.appendingPathComponent("wait-history.json"))
    }

    /// Queue-Times' crowd calendars for the followed parks, by park, kept by the parks tile.
    static var crowdCalendarFile: JSONFile<[String: [QueueTimesDay]]> {
        JSONFile(url: folder.appendingPathComponent("crowd-calendar.json"))
    }

    /// The same for the demo's parks, kept apart so trying the demo leaves the family's alone.
    static var demoCrowdCalendarFile: JSONFile<[String: [QueueTimesDay]]> {
        JSONFile(url: folder.appendingPathComponent("demo-crowd-calendar.json"))
    }

    /// Show times the parks tile has seen in the last day, kept after the feed drops them.
    static var showtimeLogFile: JSONFile<ShowtimeLog> {
        JSONFile(url: folder.appendingPathComponent("showtimes.json"))
    }

    /// Where each park is. Parks don't move, so each is looked up once.
    static var parkLocationsFile: JSONFile<[ParkLocation]> {
        JSONFile(url: folder.appendingPathComponent("park-locations.json"))
    }

    /// The rides the family asked to hear about. The widget checks them too, so they are
    /// kept in the folder it shares with the app, where there is one.
    static var rideWatchFile: JSONFile<RideWatch> {
        SharedFolder.rideWatchFile ?? JSONFile(url: folder.appendingPathComponent("ride-watch.json"))
    }

    /// The saved settings, with the tile list lined up with this build's tiles as the hub
    /// does when it starts, so tiles not saved yet count as switched on.
    static func settings() -> HubSettings {
        var settings = HubModel.defaultStore.load()
        settings.reconcileModules(available: ModuleRegistry.ids)
        return settings
    }

    /// Whether the saved settings can be read now, and with them the rest that Aurora keeps on
    /// disk. They can't before an iPad that restarted is first unlocked.
    static var canReadSettings: Bool {
        HubModel.defaultStore.isReadable
    }

    static let offline = "I couldn't reach the wait times right now. Try again in a minute."

    // MARK: Rides and parks

    /// Rides Siri can be asked about. Saved names are used when there are any;
    /// otherwise they are fetched once and saved.
    static func rides() async -> [RideDirectoryEntry] {
        if let saved = rideDirectoryFile.load(), !saved.isEmpty {
            return saved
        }
        let settings = settings()
        let client = ThemeParksWikiClient()
        var live: [DestinationLive] = []
        for id in settings.parks.destinationIDs {
            if let destination = try? await client.live(destinationID: id) {
                live.append(destination)
            }
        }
        let entries = RideDirectory.entries(from: live, parks: settings.parks.parks)
        // Saved only when every resort answered, as saved names are used from then on.
        if !entries.isEmpty, live.count == settings.parks.destinationIDs.count {
            try? rideDirectoryFile.save(entries)
        }
        return entries
    }

    static func rideWaitAnswer(rideID: String, name: String, destinationID: String) async -> String {
        let client = ThemeParksWikiClient()
        do {
            let live = try await client.live(destinationID: destinationID)
            guard let ride = live.attractions.first(where: { $0.id == rideID }) else {
                return "I couldn't find \(SpokenAnswers.spokenName(name)) in today's waits."
            }
            let now = Date()
            let schedules = (try? await client.schedules(destinationID: destinationID)) ?? []
            let schedule = schedules.first { $0.id == ride.parkID }
            let zone = schedule?.timeZone ?? live.timeZone
            let closing = schedule.flatMap { $0.currentOperatingHours(at: now)?.closes }
            // Parks without predictions get the typical waits Aurora has learned.
            var planned = ride
            if planned.forecast.isEmpty, let history = waitHistoryFile.load() {
                planned.forecast = history.typicalWaits(rideID: ride.id, on: LocalDay(now, in: zone), timeZone: zone)
            }
            let suggestion = RideForecast.suggestion(for: planned, now: now, closing: closing)
            return SpokenAnswers.rideWait(ride, suggestion: suggestion, timeZone: zone)
        } catch {
            return offline
        }
    }

    static func favoriteWaitsAnswer() async -> String {
        let settings = settings()
        let ids = settings.parks.favoriteAttractionIDs
        guard !ids.isEmpty else { return SpokenAnswers.favoriteWaits([]) }
        let client = ThemeParksWikiClient()
        var attractions: [LiveAttraction] = []
        var reachedAny = false
        var missedAny = false
        for id in settings.parks.destinationIDs {
            if let live = try? await client.live(destinationID: id) {
                reachedAny = true
                attractions += live.attractions
            } else {
                missedAny = true
            }
        }
        guard reachedAny else { return offline }
        let favorites = ParkBoard.favorites(from: attractions, ids: ids, sort: settings.parks.sort)
        // Rides are starred, so none found means their park didn't load or they are gone.
        guard !favorites.isEmpty else {
            return missedAny ? offline : "I couldn't find your starred rides in today's waits."
        }
        return SpokenAnswers.favoriteWaits(favorites)
    }

    static func parkHoursAnswer(parkID: String, name: String, destinationID: String) async -> String {
        do {
            let schedules = try await ThemeParksWikiClient().schedules(destinationID: destinationID)
            return SpokenAnswers.parkHours(parkName: name, schedule: schedules.first { $0.id == parkID }, now: Date())
        } catch {
            return "I couldn't reach the park hours right now. Try again in a minute."
        }
    }

    // MARK: Morning briefing

    /// "Good morning! It's Friday, November 27. In Orlando it's 68 degrees..." Built from
    /// fresh data, the same way the hub builds it, for the tiles that are switched on.
    static func briefingAnswer() async -> String {
        let settings = settings()
        let now = Date()
        let today = LocalDay(now, in: .current)
        let enabled = Set(settings.enabledModuleIDs)
        var briefing = Briefing(now: now, timeZone: .current, units: settings.units, countdownUnit: settings.countdowns.unit)

        // The forecast and the warnings are fetched side by side.
        if enabled.contains("weather"), let home = settings.weather.places.first {
            async let report = forecast(for: home)
            async let alerts = activeAlerts(for: home, enabled: settings.weather.showsAlerts, at: now)
            if let report = await report {
                let day = report.today(at: now)
                briefing.weather = Briefing.Weather(
                    placeName: report.place.name,
                    currentC: report.current?.temperatureC,
                    condition: report.current?.condition ?? day?.condition,
                    highC: day?.highC,
                    tip: day.flatMap { WeatherAdvice.tips(for: $0).first?.text }
                )
                briefing.alertTimeZone = report.timeZone
            }
            briefing.alert = await alerts.first
        }

        guard hasCalendarAccess else {
            // Countdowns made in Aurora need no calendar, and neither does tonight's pick. No
            // park visit is known of without one, so the day counts as free, as on the hub.
            if enabled.contains("countdowns") {
                briefing.countdown = countdowns(settings: settings, store: nil).first
            }
            if enabled.contains("parks") {
                briefing.tonight = await tonightForBriefing(settings: settings, on: today, at: now)
            }
            // The calendar is left out rather than called empty, and the family hears why.
            let answer = SpokenAnswers.briefing(briefing)
            return enabled.contains("calendar") ? answer + " To hear today's events, open Aurora and connect the calendar." : answer
        }
        // One store serves the whole briefing, as EventKit's stores are slow to set up.
        let store = EKEventStore()
        let calendarIDs = Set(store.calendars(for: .event).map(\.calendarIdentifier))
            .subtracting(settings.calendar.hiddenCalendarIDs)
        let dedicated = settings.countdowns.calendarIDs.union(settings.meals.calendarID.map { [$0] } ?? [])

        var parkDayTitle: String?
        if enabled.contains("parks") {
            let nearby = calendarEvents(in: calendarIDs.subtracting(settings.meals.calendarID.map { [$0] } ?? []), from: today, days: 2, store: store)
            let schedules = await parkSchedules(for: settings.parks.parks, at: now, events: nearby)
            if let featured = ParkDayFinder.featured(at: now, events: nearby, parks: settings.parks.parks, timeZone: .current, closing: { day in
                schedules[day.park.id]?.operatingHours(on: day.day)?.closes
            }) {
                let park = featured.parkDay.park
                // As on the hub, the drive is mentioned on the day itself when the traffic tile is on.
                // A phone that starts drives from where it is leaves the drive out, as Siri can't tell where that is.
                let isPhone = await MainActor.run { UIDevice.current.userInterfaceIdiom == .phone }
                let startsAtHome = !(isPhone && settings.traffic.usesDeviceLocation)
                let home = enabled.contains("traffic") && !featured.isTomorrow && startsAtHome ? settings.traffic.home : nil
                async let drive = driveSeconds(from: home, toPark: park.id, named: park.name)
                var plan = await parkPlan(for: featured, schedule: schedules[park.id], now: now)
                plan.drive = await drive
                briefing.park = plan
                if !featured.isTomorrow {
                    parkDayTitle = featured.parkDay.eventTitle
                }
            } else {
                briefing.tonight = await tonightForBriefing(settings: settings, on: today, at: now)
            }
        }
        if enabled.contains("calendar") {
            let events = calendarEvents(in: calendarIDs.subtracting(dedicated), from: today, days: 1, store: store)
            let day = Agenda.days(events: events, from: today, count: 1, timeZone: .current).first
            briefing.events = (day?.events ?? []).filter { $0.title != parkDayTitle }
        }
        if enabled.contains("meals"), let mealsID = settings.meals.calendarID {
            let events = calendarEvents(in: [mealsID], from: today, days: 1, store: store)
            let day = Agenda.days(events: events, from: today, count: 1, timeZone: .current).first
            briefing.dinner = day.flatMap { MealPlan.dinner(for: $0, timeZone: .current) }
        }
        if enabled.contains("countdowns") {
            briefing.countdown = countdowns(settings: settings, store: store).first
        }
        return SpokenAnswers.briefing(briefing)
    }

    private static func forecast(for place: Place) async -> WeatherReport? {
        try? await OpenMeteoClient().report(for: place)
    }

    private static func activeAlerts(for place: Place, enabled: Bool, at now: Date) async -> [WeatherAlert] {
        guard enabled, NWSAlerts.covers(place), let alerts = try? await NWSAlertsClient().alerts(for: place) else { return [] }
        return NWSAlerts.active(alerts, at: now)
    }

    /// Hours for the parks named in today's and tomorrow's events, by park identifier.
    /// Nothing is fetched when no event names a park.
    private static func parkSchedules(for parks: [FollowedPark], at now: Date, events: [AgendaEvent]) async -> [String: ParkSchedule] {
        let today = LocalDay(now, in: .current)
        let named = [today, today.adding(days: 1)].compactMap {
            ParkDayFinder.parkDay(on: $0, events: events, parks: parks, timeZone: .current)?.park
        }
        var schedules: [String: ParkSchedule] = [:]
        for destinationID in Set(named.map(\.destinationID)) {
            for schedule in (try? await ThemeParksWikiClient().schedules(destinationID: destinationID)) ?? [] {
                schedules[schedule.id] = schedule
            }
        }
        return schedules
    }

    /// The day's plan: the park's own forecast and today's show times, fetched side by side.
    private static func parkPlan(for featured: FeaturedParkDay, schedule: ParkSchedule?, now: Date) async -> Briefing.ParkPlan {
        let park = featured.parkDay.park
        async let forecast = parkForecast(parkID: park.id)
        async let attractions = showAttractions(destinationID: park.destinationID, wanted: !featured.isTomorrow, now: now)
        return Briefing.ParkPlan(
            featured: featured,
            schedule: schedule,
            forecast: await forecast,
            attractions: await attractions,
            now: now,
            fallbackTimeZone: .current,
            queueTimes: crowdCalendarFile.load()?[park.id]?.first { $0.day == featured.parkDay.day }
        )
    }

    private static func parkForecast(parkID: String, places: ParkLocationCache? = nil) async -> [HourlyWeather] {
        let places = places ?? ParkLocationCache(provider: ThemeParksWikiClient(), file: parkLocationsFile)
        guard let location = try? await places.location(of: parkID),
              let report = try? await OpenMeteoClient().report(for: location.place)
        else { return [] }
        return report.hourly
    }

    /// Today's live data, with the show times already played that the parks tile has seen
    /// put back, so a show that plays all day isn't taken for an evening show.
    private static func showAttractions(destinationID: String, wanted: Bool, now: Date) async -> [LiveAttraction] {
        guard wanted, let live = try? await ThemeParksWikiClient().live(destinationID: destinationID) else { return [] }
        return showtimeLogFile.load()?.restoring(live.attractions, at: now) ?? live.attractions
    }

    // MARK: Parades and fireworks

    static func parkShowsAnswer(parkID: String, name: String, destinationID: String) async -> String {
        do {
            // The park's hours come alongside, to tell the regular day from a ticketed event.
            async let hours = allSchedules(destinationID)
            let live = try await ThemeParksWikiClient().live(destinationID: destinationID)
            let schedule = await hours.first { $0.id == parkID }
            let zone = schedule?.timeZone ?? live.timeZone
            let now = Date()
            let day = LocalDay(now, in: zone)
            // The times already played that the parks tile has seen are put back, so a show
            // that plays all day isn't taken for an evening show.
            let attractions = showtimeLogFile.load()?.restoring(live.attractions, at: now) ?? live.attractions
            let lineup = ShowSchedule.lineup(
                in: attractions,
                parkID: parkID,
                on: day,
                timeZone: zone,
                ticketedEvents: schedule?.ticketedEvents(on: day) ?? [],
                opens: schedule?.operatingHours(on: day)?.opens,
                now: now
            )
            return SpokenAnswers.parkShows(parkName: name, lineup: lineup, now: now, timeZone: zone)
        } catch {
            return "I couldn't reach the show times right now. Try again in a minute."
        }
    }

    private static func allSchedules(_ destinationID: String) async -> [ParkSchedule] {
        (try? await ThemeParksWikiClient().schedules(destinationID: destinationID)) ?? []
    }

    // MARK: Tonight's pick

    /// "EPCOT looks best tonight. Of your parks, it has the shortest lines..." Worked out
    /// from fresh waits, hours, forecasts and drives, the way the board works it out.
    static func tonightAnswer() async -> String {
        let settings = settings()
        guard !settings.parks.parks.isEmpty else {
            return "Choose some parks to follow in Aurora first."
        }
        let now = Date()
        let evenings = await parkEvenings(settings: settings, at: now)
        guard !evenings.isEmpty else {
            return settings.parks.parksForTonight.isEmpty
                ? "Every park is left out of tonight's pick. Choose some in Aurora's settings, under Parks."
                : offline
        }
        // The drives are from home, which isn't where a phone has to be when it is asked.
        let isPhone = await MainActor.run { UIDevice.current.userInterfaceIdiom == .phone }
        return SpokenAnswers.tonight(
            TonightsPick.make(from: evenings, at: now, homeTimeZone: .current),
            fromHome: isPhone && settings.traffic.usesDeviceLocation
        )
    }

    /// The park that looks best tonight, for the briefing of a day with no park visit planned.
    /// Nil on days the briefing doesn't mention one.
    private static func tonightForBriefing(settings: HubSettings, on today: LocalDay, at now: Date) async -> TonightsPick.Option? {
        guard settings.parks.tonight.showsOnBoard, Briefing.mentionsTonight(on: today, hasParkDay: false) else { return nil }
        let evenings = await parkEvenings(settings: settings, at: now)
        return TonightsPick.make(from: evenings, at: now, homeTimeZone: .current).best
    }

    /// What the feeds say about one resort now.
    private struct ResortNow: Sendable {
        let destinationID: String
        var live: DestinationLive?
        var schedules: [ParkSchedule] = []
        var forecast: [HourlyWeather]?
        var place: Place?
    }

    /// The evening each park would give the family. The resorts and the drives are asked
    /// about side by side, as Siri only waits so long for an answer. Empty when no feed
    /// could be reached.
    private static func parkEvenings(settings: HubSettings, at now: Date) async -> [ParkEvening] {
        let parks = settings.parks.parksForTonight
        let places = ParkLocationCache(provider: ThemeParksWikiClient(), file: parkLocationsFile)
        let firstParks = Dictionary(parks.map { ($0.destinationID, $0) }, uniquingKeysWith: { first, _ in first })
        let home = settings.enabledModuleIDs.contains("traffic") ? settings.traffic.home : nil

        async let resorts = withTaskGroup(of: ResortNow.self, returning: [String: ResortNow].self) { group in
            for (destinationID, park) in firstParks {
                group.addTask { await resortNow(destinationID, weatherAt: park, places: places) }
            }
            var found: [String: ResortNow] = [:]
            for await resort in group {
                found[resort.destinationID] = resort
            }
            return found
        }
        async let drives = withTaskGroup(of: (String, TimeInterval?).self, returning: [String: TimeInterval].self) { group in
            for park in parks where home != nil {
                group.addTask { (park.id, await driveSeconds(from: home, toPark: park.id, named: park.name, places: places)) }
            }
            var found: [String: TimeInterval] = [:]
            for await (parkID, seconds) in group {
                found[parkID] = seconds
            }
            return found
        }

        let resortsNow = await resorts
        let seconds = await drives
        guard resortsNow.values.contains(where: { $0.live != nil || !$0.schedules.isEmpty }) else { return [] }
        let showtimes = showtimeLogFile.load()
        let crowds = crowdCalendarFile.load() ?? [:]
        // With no home to drive from, the town the weather is for says which parks are near.
        let town = settings.traffic.home ?? settings.weather.places.first
        return parks.map { park -> ParkEvening in
            let resort = resortsNow[park.destinationID]
            let attractions = resort?.live?.attractions ?? []
            return ParkEvening(
                park: park,
                schedule: resort?.schedules.first { $0.id == park.id },
                attractions: showtimes?.restoring(attractions, at: now) ?? attractions,
                queueTimes: Dictionary((crowds[park.id] ?? []).map { ($0.day, $0) }, uniquingKeysWith: { $1 }),
                drive: seconds[park.id],
                distance: resort?.place.flatMap { place in town?.distance(to: place) },
                forecast: resort?.forecast,
                starred: settings.parks.favoriteAttractionIDs,
                now: now,
                fallbackTimeZone: resort?.live?.timeZone ?? .current
            )
        }
    }

    private static func resortNow(_ destinationID: String, weatherAt park: FollowedPark, places: ParkLocationCache) async -> ResortNow {
        async let live = liveNow(destinationID)
        async let schedules = allSchedules(destinationID)
        async let forecast = parkForecast(parkID: park.id, places: places)
        // Asked for by the forecast as well, and the two share one answer.
        let place = try? await places.location(of: park.id).place
        let hours = await forecast
        return ResortNow(destinationID: destinationID, live: await live, schedules: await schedules, forecast: hours.isEmpty ? nil : hours, place: place)
    }

    private static func liveNow(_ destinationID: String) async -> DestinationLive? {
        try? await ThemeParksWikiClient().live(destinationID: destinationID)
    }

    // MARK: Drive times

    /// "The drive to Magic Kingdom takes about 24 minutes right now."
    static func driveAnswer(parkID: String, name: String) async -> String {
        let traffic = settings().traffic
        guard let home = traffic.home else {
            return "Open Aurora and choose where drives start, in Settings under Traffic."
        }
        guard let seconds = await driveSeconds(from: home, toPark: parkID, named: name) else {
            return "I couldn't work out the drive right now. Try again in a minute."
        }
        let key = DriveBaseline.key(latitude: home.latitude, longitude: home.longitude)
        let usual = driveBaselineFile.load()?.usual(for: parkID, homeKey: key)
        // A phone that starts drives from where it is may be somewhere else, and Siri
        // can't tell where that is, so the answer says it is the drive from home.
        let isPhone = await MainActor.run { UIDevice.current.userInterfaceIdiom == .phone }
        return SpokenAnswers.drive(parkName: name, seconds: seconds, usual: usual, fromHome: isPhone && traffic.usesDeviceLocation)
    }

    /// The drive from home to a park right now, with traffic, in seconds. It goes to the
    /// same place the traffic tile learns the usual drive to. Nil without a home or a route.
    private static func driveSeconds(from home: Place?, toPark parkID: String, named name: String, places: ParkLocationCache? = nil) async -> TimeInterval? {
        let places = places ?? ParkLocationCache(provider: ThemeParksWikiClient(), file: parkLocationsFile)
        guard let home, let location = try? await places.location(of: parkID) else { return nil }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: home.latitude, longitude: home.longitude)))
        request.destination = await driveDestination(named: name, near: CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)).item
        request.transportType = .automobile
        request.departureDate = Date()
        return try? await MKDirections(request: request).calculateETA().expectedTravelTime
    }

    /// Where a park is for driving: Apple Maps' own place for it, which routes to the
    /// park's parking rather than its middle, or else the park's location from the feed.
    /// The traffic tile and Siri both drive here, so their times compare with the same usual drive.
    ///
    /// - Returns: The place, and whether that is settled. It isn't when Apple Maps couldn't be
    ///   asked, as without a connection: the location then stands in, and is worth another try.
    static func driveDestination(named name: String, near coordinate: CLLocationCoordinate2D) async -> (item: MKMapItem, isSettled: Bool) {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = name
        request.region = MKCoordinateRegion(center: coordinate, latitudinalMeters: 6000, longitudinalMeters: 6000)
        request.resultTypes = .pointOfInterest
        let target = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        var found: MKMapItem?
        var isSettled = true
        do {
            found = try await MKLocalSearch(request: request).start().mapItems.first { item in
                let spot = item.placemark.coordinate
                return CLLocation(latitude: spot.latitude, longitude: spot.longitude).distance(from: target) < 3000
            }
        } catch {
            // Having no place by that name is an answer too.
            isSettled = (error as? MKError)?.code == .placemarkNotFound
        }
        let item = found ?? MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        return (item, isSettled)
    }

    // MARK: Calendar

    static var hasCalendarAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    static func countdowns() -> [Countdown] {
        let settings = settings()
        let store: EKEventStore? = hasCalendarAccess && settings.countdowns.usesCalendar ? EKEventStore() : nil
        return countdowns(settings: settings, store: store)
    }

    /// Countdowns that have not finished, soonest first: those made in Aurora, and with a
    /// store the caller already has, those from the calendar. A store needs calendar access.
    private static func countdowns(settings: HubSettings, store: EKEventStore?) -> [Countdown] {
        let chosen = settings.countdowns
        let today = LocalDay(Date(), in: .current)
        var all: [Countdown] = []
        if let store {
            let fromCalendars = calendarEvents(in: chosen.calendarIDs, from: today, days: 367, store: store)
            all += Countdowns.make(from: fromCalendars, timeZone: .current)
            let end = today.adding(days: 367).start(in: .current)
            for event in store.occurrences(ofEvents: chosen.pickedEventIDs, from: today.start(in: .current), to: end) {
                guard let pickID = event.eventIdentifier, let agendaEvent = AgendaEvent(event, family: []) else { continue }
                all += Countdowns.make(from: [agendaEvent], timeZone: .current) { _ in CountdownOrigin.pickedEvent(pickID) }
            }
        }
        all += Countdowns.make(from: chosen.localCountdowns, on: today)
        return Countdowns.upcoming(all, on: today)
    }

    static func countdownAnswer(id: String?) -> String {
        let settings = settings()
        let chosen = settings.countdowns
        guard chosen.hasSources else {
            return "Add a countdown in Aurora first."
        }
        let store: EKEventStore? = hasCalendarAccess && chosen.usesCalendar ? EKEventStore() : nil
        let all = countdowns(settings: settings, store: store)
        let found = id.flatMap { id in all.first { $0.id == id } } ?? all.first
        // With nothing to say, the family hears why when the calendar is the reason.
        if found == nil, chosen.usesCalendar {
            guard let store else {
                return "Aurora needs calendar access for that. Open Aurora and connect the calendar."
            }
            // The chosen calendars can be gone, for instance after their account was removed and added again.
            let onlyCalendars = chosen.pickedEventIDs.isEmpty && chosen.localCountdowns.isEmpty
            if onlyCalendars, !chosen.calendarIDs.contains(where: { store.calendar(withIdentifier: $0) != nil }) {
                return "Your countdowns calendar is no longer on this device. Open Aurora and choose it again in Settings."
            }
        }
        return SpokenAnswers.countdown(found, today: LocalDay(Date(), in: .current), unit: chosen.unit)
    }

    static func dinnerAnswer() -> String {
        let settings = settings()
        guard let calendarID = settings.meals.calendarID else {
            return "Choose a meals calendar in Aurora's settings first."
        }
        guard hasCalendarAccess else {
            return "Aurora needs calendar access for that. Open Aurora and connect the calendar."
        }
        // The calendar can be gone, for instance after its account was removed and added again.
        let store = EKEventStore()
        guard store.calendar(withIdentifier: calendarID) != nil else {
            return "Your meals calendar is no longer on this device. Open Aurora and choose it again in Settings."
        }
        let today = LocalDay(Date(), in: .current)
        let events = calendarEvents(in: [calendarID], from: today, days: 1, store: store)
        let day = Agenda.days(events: events, from: today, count: 1, timeZone: .current).first
        return SpokenAnswers.dinner(day.flatMap { MealPlan.dinner(for: $0, timeZone: .current) })
    }

    private static func calendarEvents(in calendarIDs: Set<String>, from first: LocalDay, days: Int, store: EKEventStore) -> [AgendaEvent] {
        let calendars = store.calendars(for: .event).filter { calendarIDs.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(
            withStart: first.start(in: .current),
            end: first.adding(days: days).start(in: .current),
            calendars: calendars
        )
        return store.events(matching: predicate).compactMap { AgendaEvent($0, family: []) }
    }
}
