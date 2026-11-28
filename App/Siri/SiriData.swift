import AuroraCore
import EventKit
import MapKit
import Foundation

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

    static func settings() -> HubSettings {
        HubModel.defaultStore.load()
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
        if !entries.isEmpty {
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
            let closing = schedule.flatMap { $0.operatingHours(on: $0.parkDay(at: now))?.closes }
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
        for id in settings.parks.destinationIDs {
            if let live = try? await client.live(destinationID: id) {
                reachedAny = true
                attractions += live.attractions
            }
        }
        guard reachedAny else { return offline }
        return SpokenAnswers.favoriteWaits(ParkBoard.favorites(from: attractions, ids: ids, sort: settings.parks.sort))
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
            return SpokenAnswers.briefing(briefing)
        }
        let calendarIDs = Set(EKEventStore().calendars(for: .event).map(\.calendarIdentifier))
            .subtracting(settings.calendar.hiddenCalendarIDs)
        let dedicated = settings.countdowns.calendarIDs.union(settings.meals.calendarID.map { [$0] } ?? [])

        var parkDayTitle: String?
        if enabled.contains("parks") {
            let nearby = calendarEvents(in: calendarIDs.subtracting(settings.meals.calendarID.map { [$0] } ?? []), from: today, days: 2)
            let schedules = await parkSchedules(for: settings.parks.parks, at: now, events: nearby)
            if let featured = ParkDayFinder.featured(at: now, events: nearby, parks: settings.parks.parks, timeZone: .current, closing: { day in
                schedules[day.park.id]?.operatingHours(on: day.day)?.closes
            }) {
                briefing.park = await parkPlan(for: featured, schedule: schedules[featured.parkDay.park.id], now: now)
                if !featured.isTomorrow {
                    parkDayTitle = featured.parkDay.eventTitle
                }
            }
        }
        if enabled.contains("calendar") {
            let events = calendarEvents(in: calendarIDs.subtracting(dedicated), from: today, days: 1)
            let day = Agenda.days(events: events, from: today, count: 1, timeZone: .current).first
            briefing.events = (day?.events ?? []).filter { $0.title != parkDayTitle }
        }
        if enabled.contains("meals"), let mealsID = settings.meals.calendarID {
            let events = calendarEvents(in: [mealsID], from: today, days: 1)
            let day = Agenda.days(events: events, from: today, count: 1, timeZone: .current).first
            briefing.dinner = day.flatMap { MealPlan.headline(for: $0, timeZone: .current) }
        }
        if enabled.contains("countdowns") {
            briefing.countdown = countdowns().first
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
        async let attractions = showAttractions(destinationID: park.destinationID, wanted: !featured.isTomorrow)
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

    private static func parkForecast(parkID: String) async -> [HourlyWeather] {
        guard let location = try? await ThemeParksWikiClient().location(ofPark: parkID),
              let report = try? await OpenMeteoClient().report(for: location.place)
        else { return [] }
        return report.hourly
    }

    private static func showAttractions(destinationID: String, wanted: Bool) async -> [LiveAttraction] {
        guard wanted else { return [] }
        return (try? await ThemeParksWikiClient().live(destinationID: destinationID))?.attractions ?? []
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
            let lineup = ShowSchedule.lineup(
                in: live.attractions,
                parkID: parkID,
                on: day,
                timeZone: zone,
                ticketedEvents: schedule?.ticketedEvents(on: day) ?? []
            )
            return SpokenAnswers.parkShows(parkName: name, lineup: lineup, now: now, timeZone: zone)
        } catch {
            return "I couldn't reach the show times right now. Try again in a minute."
        }
    }

    private static func allSchedules(_ destinationID: String) async -> [ParkSchedule] {
        (try? await ThemeParksWikiClient().schedules(destinationID: destinationID)) ?? []
    }

    // MARK: Drive times

    /// "The drive to Magic Kingdom takes about 24 minutes right now."
    static func driveAnswer(parkID: String, name: String) async -> String {
        guard let home = settings().traffic.home else {
            return "Open Aurora and choose where drives start, in Settings under Traffic."
        }
        do {
            let location = try await ThemeParksWikiClient().location(ofPark: parkID)
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: home.latitude, longitude: home.longitude)))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)))
            request.transportType = .automobile
            request.departureDate = Date()
            let eta = try await MKDirections(request: request).calculateETA()
            let key = DriveBaseline.key(latitude: home.latitude, longitude: home.longitude)
            let usual = driveBaselineFile.load()?.usual(for: parkID, homeKey: key)
            return SpokenAnswers.drive(parkName: name, seconds: eta.expectedTravelTime, usual: usual)
        } catch {
            return "I couldn't work out the drive right now. Try again in a minute."
        }
    }

    // MARK: Calendar

    static var hasCalendarAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    static func countdowns() -> [Countdown] {
        let settings = settings()
        guard hasCalendarAccess, !settings.countdowns.calendarIDs.isEmpty else { return [] }
        let today = LocalDay(Date(), in: .current)
        let events = calendarEvents(in: settings.countdowns.calendarIDs, from: today, days: 367)
        return Countdowns.upcoming(Countdowns.make(from: events, timeZone: .current), on: today)
    }

    static func countdownAnswer(id: String?) -> String {
        let settings = settings()
        guard !settings.countdowns.calendarIDs.isEmpty else {
            return "Choose a countdowns calendar in Aurora's settings first."
        }
        guard hasCalendarAccess else {
            return "Aurora needs calendar access for that. Open Aurora and connect the calendar."
        }
        let all = countdowns()
        let chosen = id.flatMap { id in all.first { $0.id == id } } ?? all.first
        return SpokenAnswers.countdown(chosen, today: LocalDay(Date(), in: .current), unit: settings.countdowns.unit)
    }

    static func dinnerAnswer() -> String {
        let settings = settings()
        guard let calendarID = settings.meals.calendarID else {
            return "Choose a meals calendar in Aurora's settings first."
        }
        guard hasCalendarAccess else {
            return "Aurora needs calendar access for that. Open Aurora and connect the calendar."
        }
        let today = LocalDay(Date(), in: .current)
        let events = calendarEvents(in: [calendarID], from: today, days: 1)
        let day = Agenda.days(events: events, from: today, count: 1, timeZone: .current).first
        return SpokenAnswers.dinner(day.flatMap { MealPlan.headline(for: $0, timeZone: .current) })
    }

    private static func calendarEvents(in calendarIDs: Set<String>, from first: LocalDay, days: Int) -> [AgendaEvent] {
        let store = EKEventStore()
        let calendars = store.calendars(for: .event).filter { calendarIDs.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(
            withStart: first.start(in: .current),
            end: first.adding(days: days).start(in: .current),
            calendars: calendars
        )
        return store.events(matching: predicate).compactMap { event in
            guard let start = event.startDate, let end = event.endDate else { return nil }
            return AgendaEvent(
                id: "\(event.calendarItemIdentifier)|\(Int(start.timeIntervalSince1970))",
                title: event.title ?? "Untitled",
                start: start,
                end: end,
                isAllDay: event.isAllDay,
                calendarID: event.calendar?.calendarIdentifier ?? ""
            )
        }
    }
}
