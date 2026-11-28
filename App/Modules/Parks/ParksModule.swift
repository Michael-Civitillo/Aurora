import AppIntents
import AuroraCore
import Observation
import SwiftUI

/// Live ride waits and park hours, and the plan for a day at a park.
@MainActor
final class ParksModule: HubModule {
    let id = "parks"
    let title = "Parks"
    let symbol = "ticket.fill"
    let tint = PaletteColor.grape

    let store: ParksStore
    private unowned let hub: HubModel

    init(hub: HubModel) {
        self.hub = hub
        store = ParksStore(hub: hub)
    }

    func tile() -> AnyView { AnyView(ParksTile(store: store)) }
    func detail() -> AnyView { AnyView(ParksDetailView(store: store)) }
    func settingsPane() -> AnyView? { AnyView(ParksSettingsView(store: store)) }
    func start() { store.start() }
    func refresh() async { await store.refreshNow() }
    func stop() { store.stop() }

    /// On a park day, and the evening before one, the plan sits across the top of the board.
    func banner() -> AnyView? {
        guard let featured = store.featuredParkDay else { return nil }
        return AnyView(ParkDayBanner(store: store, featured: featured) { [weak self] in
            guard let self else { return }
            self.hub.open(self)
        })
    }
}

/// Holds the latest park data and keeps it fresh.
@MainActor
@Observable
final class ParksStore {
    /// Live data by destination identifier.
    private(set) var live: [String: DestinationLive] = [:]
    /// Published hours by park identifier.
    private(set) var schedules: [String: ParkSchedule] = [:]
    private(set) var updatedAt: Date?
    private(set) var problem: String?
    /// Every destination the feed covers, loaded when the park picker opens.
    private(set) var destinations: [ParkDestination] = []
    private(set) var destinationsProblem: String?

    /// The park visit the board features: today's, or tomorrow's the evening before.
    private(set) var featuredParkDay: FeaturedParkDay?
    /// Forecasts for the parks of featured park days, by park identifier.
    private(set) var parkWeather: [String: WeatherReport] = [:]
    /// Parks whose forecast could not be fetched last time it was tried.
    private(set) var parkWeatherFailed: Set<String> = []
    /// Typical waits, learned by watching the feed.
    private(set) var history: WaitHistory
    /// Queue-Times' crowd calendars, by park identifier.
    private(set) var queueTimesDays: [String: [LocalDay: QueueTimesDay]] = [:]
    /// Set when Queue-Times' calendars could not be read last time they were tried.
    private(set) var queueTimesProblem: String?

    private unowned let hub: HubModel
    private let provider: any ParksProvider
    private let weatherClient = OpenMeteoClient()
    private let loop = RefreshLoop()
    private let clockLoop = RefreshLoop()
    @ObservationIgnored private var schedulesLoadedAt: Date?
    @ObservationIgnored private var queueTimesLoadedAt: Date?
    @ObservationIgnored private var queueTimesTriedAt: Date?
    /// Queue-Times' list of parks, fetched only to match parks outside Orlando.
    @ObservationIgnored private var queueTimesParks: [QueueTimesPark]?
    @ObservationIgnored private let queueTimesClient = QueueTimesClient()
    /// Today's and tomorrow's events from the family's calendars, where park visits are found.
    @ObservationIgnored private var nearEvents: [AgendaEvent] = []
    @ObservationIgnored private var parkLocations: [String: ParkLocation] = [:]
    @ObservationIgnored private var parkWeatherLoadedAt: [String: Date] = [:]
    /// Crowd estimates already worked out, by park and day. Each comes from the park's
    /// hours and Queue-Times' calendar, so a park's are cleared when either changes.
    @ObservationIgnored private var crowdCache: [String: [LocalDay: CrowdEstimate]] = [:]

    /// The feed caches for a minute and waits change every few minutes, so two minutes is plenty.
    static let refreshInterval: TimeInterval = 120

    init(hub: HubModel, provider: any ParksProvider = ThemeParksWikiClient()) {
        self.hub = hub
        self.provider = provider
        // Demo mode starts empty and makes up a history once it has rides to make one for.
        history = hub.isDemo ? WaitHistory() : (SiriData.waitHistoryFile.load() ?? WaitHistory())
        // Last time's crowd calendars, so the calendar has them as soon as the app opens.
        if !hub.isDemo, let saved = SiriData.crowdCalendarFile.load() {
            queueTimesDays = saved.mapValues { days in Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { $1 }) }
        }
        hub.calendarService.onChange { [weak self] in self?.reloadEvents() }
    }

    var followedParks: [FollowedPark] {
        hub.settings.parks.parks
    }

    /// Attractions across every followed destination.
    var attractions: [LiveAttraction] {
        hub.settings.parks.destinationIDs.flatMap { live[$0]?.attractions ?? [] }
    }

    var favorites: [LiveAttraction] {
        ParkBoard.favorites(from: attractions, ids: hub.settings.parks.favoriteAttractionIDs, sort: hub.settings.parks.sort)
    }

    func rows(for parkID: String) -> [LiveAttraction] {
        let settings = hub.settings.parks
        return ParkBoard.rows(
            from: attractions,
            filter: ParkBoardFilter(parkID: parkID, includeShowsWithWaits: settings.includeShowsWithWaits, sort: settings.sort)
        )
    }

    func pulse(for parkID: String) -> ParkPulse {
        ParkBoard.pulse(for: parkID, in: attractions)
    }

    // MARK: Crowds

    /// How far ahead crowds are estimated. The parks publish about a month of hours.
    static let crowdDays = 30

    /// Each followed park's crowd on `day`, in the family's order: Queue-Times' level
    /// where it has one, and Aurora's own estimate otherwise.
    func crowds(on day: LocalDay) -> ParkCrowds {
        let entries = followedParks.compactMap { park in
            crowdEstimate(for: park.id, on: day).map { ParkCrowds.Entry(park: park, estimate: $0) }
        }
        return ParkCrowds(day: day, entries: entries)
    }

    /// One park's crowd on `day`.
    func crowdEstimate(for parkID: String, on day: LocalDay) -> CrowdEstimate? {
        crowdEstimates(for: parkID, on: [day]).first
    }

    /// Every followed park's crowds over `days`, by park, for the crowd calendar.
    func crowdCalendar(days: [LocalDay]) -> [ParkCrowdRow] {
        followedParks.map { park in
            ParkCrowdRow(park: park, estimates: crowdEstimates(for: park.id, on: days))
        }
    }

    /// A park's crowds on `days`, worked out once and kept. The month view asks for one
    /// day at a time, dozens of times a draw, and each estimate first finds the park's
    /// usual hours and prices across its whole schedule. So the month ahead is worked
    /// out in one go, finding those once.
    private func crowdEstimates(for parkID: String, on days: [LocalDay]) -> [CrowdEstimate] {
        // Both are read every time, even when the answer is kept, so a view showing it
        // still updates when either changes.
        let schedule = schedules[parkID]
        let measured = queueTimesDays[parkID] ?? [:]
        var kept = crowdCache[parkID] ?? [:]
        if days.contains(where: { kept[$0] == nil }) {
            let today = LocalDay(Date(), in: .current)
            let ahead = (0...Self.crowdDays).map { today.adding(days: $0) }
            let missing = Set(ahead + days).filter { kept[$0] == nil }
            for estimate in CrowdForecast.estimates(parkID: parkID, schedule: schedule, days: Array(missing), queueTimes: measured) {
                kept[estimate.day] = estimate
            }
            crowdCache[parkID] = kept
        }
        return days.compactMap { kept[$0] }
    }

    /// The park's Queue-Times number, for linking to its calendar.
    func queueTimesNumber(for park: FollowedPark) -> Int? {
        QueueTimes.park(for: park.id, name: park.name, timeZoneID: schedules[park.id]?.timeZoneID, in: queueTimesParks ?? [])
    }

    /// Queue-Times predicts a day's crowds once a day, so its calendars are read twice a
    /// day at most: this month's page and next month's for each followed park, one page
    /// at a time, a second apart. After a failure, it waits an hour before trying again.
    private func refreshCrowdsIfNeeded() async {
        let isOld = queueTimesLoadedAt.map { Date().timeIntervalSince($0) > 12 * 3600 } ?? true
        let triedRecently = queueTimesTriedAt.map { Date().timeIntervalSince($0) < 3600 } ?? false
        guard isOld, !triedRecently else { return }
        queueTimesTriedAt = Date()

        // Parks outside Orlando are matched by name, from Queue-Times' list of parks.
        if queueTimesParks == nil, followedParks.contains(where: { QueueTimes.knownParks[$0.id] == nil }) {
            queueTimesParks = try? await queueTimesClient.parks()
        }
        var found: [String: [LocalDay: QueueTimesDay]] = [:]
        var readAny = false
        var failure: (any Error)?
        for park in followedParks {
            guard let number = queueTimesNumber(for: park) else { continue }
            let today = LocalDay(Date(), in: schedules[park.id]?.timeZone ?? .current)
            let months = [today, today.adding(days: ParksStore.crowdDays)].map { MonthKey(year: $0.year, month: $0.month) }
            var days: [LocalDay: QueueTimesDay] = [:]
            for month in Set(months).sorted() {
                do {
                    for item in try await queueTimesClient.calendar(park: number, year: month.year, month: month.month) {
                        days[item.day] = item
                    }
                    readAny = true
                } catch {
                    failure = failure ?? error
                }
                try? await Task.sleep(for: .seconds(1))
            }
            // Keep what was read last time for a park whose pages failed this time.
            if !days.isEmpty {
                found[park.id] = days
            } else if let previous = queueTimesDays[park.id] {
                found[park.id] = previous
            }
        }
        queueTimesDays = found
        crowdCache = [:]
        guard readAny else {
            // Tried again in an hour. Until then, the last calendars or Aurora's estimate stand in.
            queueTimesProblem = failure.map { "Queue-Times can't be reached right now. \($0.friendlyMessage)" }
            return
        }
        queueTimesProblem = nil
        queueTimesLoadedAt = Date()
        if !hub.isDemo {
            try? SiriData.crowdCalendarFile.save(queueTimesDays.mapValues { $0.values.sorted { $0.day < $1.day } })
        }
    }

    func parkName(for attraction: LiveAttraction) -> String? {
        followedParks.first { $0.id == attraction.parkID }?.name
    }

    /// The latest data for one attraction.
    func attraction(id: String) -> LiveAttraction? {
        attractions.first { $0.id == id }
    }

    /// The park's own time zone, so "8 PM" means 8 PM at the park.
    func timeZone(for attraction: LiveAttraction) -> TimeZone {
        if let parkID = attraction.parkID, let schedule = schedules[parkID] {
            return schedule.timeZone
        }
        return live.values.first { $0.attractions.contains { $0.id == attraction.id } }?.timeZone ?? .current
    }

    /// When the attraction's park closes today, if its hours are known.
    func closing(for attraction: LiveAttraction, at now: Date = Date()) -> Date? {
        guard let parkID = attraction.parkID, let schedule = schedules[parkID] else { return nil }
        return schedule.operatingHours(on: schedule.parkDay(at: now))?.closes
    }

    /// A better time to ride later today, when waiting would save real time. Uses the
    /// park's own predictions, or the waits Aurora has learned where there are none.
    func suggestion(for attraction: LiveAttraction, at now: Date = Date()) -> WaitForecastPoint? {
        var planned = attraction
        planned.forecast = forecast(for: attraction, at: now).points
        return RideForecast.suggestion(for: planned, now: now, closing: closing(for: attraction, at: now))
    }

    /// Hourly waits to plan with: the feed's predictions when the park publishes them,
    /// otherwise the typical waits learned for this kind of day.
    func forecast(for attraction: LiveAttraction, at now: Date = Date()) -> (points: [WaitForecastPoint], isLearned: Bool) {
        if !attraction.forecast.isEmpty {
            return (attraction.forecast, false)
        }
        return (typicalWaits(for: attraction, at: now), true)
    }

    /// The usual wait for each hour on days like today (weekday or weekend).
    func typicalWaits(for attraction: LiveAttraction, at now: Date = Date()) -> [WaitForecastPoint] {
        let zone = timeZone(for: attraction)
        return history.typicalWaits(rideID: attraction.id, on: LocalDay(now, in: zone), timeZone: zone)
    }

    func forgetHistory() {
        history = WaitHistory()
        try? SiriData.waitHistoryFile.save(history)
    }

    // MARK: Park days

    /// The plan for a featured park day: hours, rain at the park, and the shows still to come.
    func plan(for featured: FeaturedParkDay, at now: Date = Date()) -> Briefing.ParkPlan {
        let park = featured.parkDay.park
        return Briefing.ParkPlan(
            featured: featured,
            schedule: schedules[park.id],
            forecast: parkWeather[park.id]?.hourly ?? [],
            attractions: attractions,
            now: now,
            fallbackTimeZone: .current,
            queueTimes: queueTimesDays[park.id]?[featured.parkDay.day]
        )
    }

    // MARK: Parades and fireworks

    /// A park's own time zone.
    func parkTimeZone(_ parkID: String) -> TimeZone {
        if let schedule = schedules[parkID] {
            return schedule.timeZone
        }
        return live.values.first { $0.attractions.contains { $0.parkID == parkID } }?.timeZone ?? .current
    }

    /// A park's parades and fireworks on `day`, or on the park's today. The feed only
    /// has times for today.
    func lineup(for parkID: String, on day: LocalDay? = nil, at now: Date = Date()) -> ShowLineup {
        let zone = parkTimeZone(parkID)
        let day = day ?? LocalDay(now, in: zone)
        return ShowSchedule.lineup(
            in: attractions,
            parkID: parkID,
            on: day,
            timeZone: zone,
            ticketedEvents: schedules[parkID]?.ticketedEvents(on: day) ?? []
        )
    }

    /// The heading over the shows of a park's ticketed event: the event and its hours,
    /// such as "Special Ticketed Event, 7:00 PM to 12:00 AM".
    func ticketedTitle(for parkID: String, on day: LocalDay? = nil, at now: Date = Date()) -> String {
        let zone = parkTimeZone(parkID)
        let day = day ?? LocalDay(now, in: zone)
        guard let event = schedules[parkID]?.ticketedEvents(on: day).first else {
            return "Separately ticketed event"
        }
        let style = hub.settings.timeStyle
        let hours = "\(ClockText.time(event.opens, style: style, in: zone)) to \(ClockText.time(event.closes, style: style, in: zone))"
        return "\(event.label ?? "Ticketed event"), \(hours)"
    }

    /// The rides to show on a park day: the family's favorites in that park, or the park's
    /// rides when none of its rides are starred.
    func parkDayRides(in parkID: String) -> [LiveAttraction] {
        let starred = favorites.filter { $0.parkID == parkID }
        return starred.isEmpty ? rows(for: parkID).filter { $0.kind == .ride } : starred
    }

    /// Reads today's and tomorrow's events, where park visits are found. The meals
    /// calendar is left out, so a dinner booked at a park does not count as a visit.
    private func reloadEvents() {
        let service = hub.calendarService
        var calendarIDs = Set(service.calendars.map(\.id)).subtracting(hub.settings.calendar.hiddenCalendarIDs)
        if let meals = hub.settings.meals.calendarID {
            calendarIDs.remove(meals)
        }
        let today = LocalDay.today
        nearEvents = service.events(from: today, to: today.adding(days: 2), calendarIDs: calendarIDs, family: hub.settings.family).events
        updateFeaturedParkDay()
    }

    private func updateFeaturedParkDay(at now: Date = Date()) {
        let featured = ParkDayFinder.featured(at: now, events: nearEvents, parks: followedParks, timeZone: .current) { day in
            schedules[day.park.id]?.operatingHours(on: day.day)?.closes
        }
        if featured != featuredParkDay {
            featuredParkDay = featured
        }
    }

    /// The park's own forecast, so rain timing is right for the park rather than for home.
    /// Fetched every half hour on park days only.
    private func refreshParkWeatherIfNeeded() async {
        guard let park = featuredParkDay?.parkDay.park else { return }
        if let loaded = parkWeatherLoadedAt[park.id], Date().timeIntervalSince(loaded) < 1800 { return }
        do {
            let location: ParkLocation
            if let known = parkLocations[park.id] {
                location = known
            } else {
                location = try await provider.location(ofPark: park.id)
                parkLocations[park.id] = location
            }
            parkWeather[park.id] = try await weatherClient.report(for: location.place)
            parkWeatherLoadedAt[park.id] = Date()
            parkWeatherFailed.remove(park.id)
        } catch {
            // The plan works without it. Try again in ten minutes rather than at every refresh.
            parkWeatherLoadedAt[park.id] = Date().addingTimeInterval(-1200)
            if parkWeather[park.id] == nil {
                parkWeatherFailed.insert(park.id)
            }
        }
    }

    /// Notes every ride's wait, at most once every fifteen minutes.
    private func recordHistory() {
        let destinations = hub.settings.parks.destinationIDs.compactMap { live[$0] }
        if hub.isDemo {
            if history.rides.isEmpty {
                history = WaitHistory.sample(for: destinations.flatMap(\.attractions), today: .today)
            }
            return
        }
        guard hub.settings.parks.recordsHistory, history.record(destinations, at: Date()) else { return }
        try? SiriData.waitHistoryFile.save(history)
    }

    func isFavorite(_ attraction: LiveAttraction) -> Bool {
        hub.settings.parks.favoriteAttractionIDs.contains(attraction.id)
    }

    func toggleFavorite(_ attraction: LiveAttraction) {
        hub.update { $0.parks.favoriteAttractionIDs.formSymmetricDifference([attraction.id]) }
        // Siri learns favorite ride names, so "What's the wait for Slinky Dog Dash?" works.
        AuroraShortcuts.updateAppShortcutParameters()
    }

    // MARK: Refreshing

    func start() {
        reloadEvents()
        loop.start(every: Self.refreshInterval) { [weak self] in
            await self?.refresh() ?? .failed
        }
        // The featured park day changes with the clock: the evening preview starts at 5 PM.
        clockLoop.start(every: 60) { [weak self] in
            self?.updateFeaturedParkDay()
            return .ok
        }
    }

    func stop() {
        loop.stop()
        clockLoop.stop()
    }

    /// For pull to refresh: through the loop, so its pause after a rate limit still holds.
    func refreshNow() async {
        await loop.refreshNow()
    }

    @discardableResult
    func refresh() async -> RefreshOutcome {
        let destinationIDs = hub.settings.parks.destinationIDs
        guard !destinationIDs.isEmpty else {
            live = [:]
            problem = nil
            return .ok
        }

        var failure: (any Error)?
        for id in destinationIDs {
            do {
                live[id] = try await provider.live(destinationID: id)
            } catch {
                failure = failure ?? error
            }
        }
        for id in live.keys where !destinationIDs.contains(id) {
            live[id] = nil
        }
        await refreshSchedulesIfNeeded(for: destinationIDs)
        updateFeaturedParkDay()

        let outcome: RefreshOutcome
        if let failure {
            problem = failure.friendlyMessage
            outcome = (failure as? FeedError) == .rateLimited ? .rateLimited : .failed
        } else {
            problem = nil
            updatedAt = Date()
            saveRideDirectory()
            recordHistory()
            outcome = .ok
        }
        // The park's forecast and the crowd calendars come last, so a slow service never
        // holds up the waits.
        await refreshParkWeatherIfNeeded()
        await refreshCrowdsIfNeeded()
        return outcome
    }

    /// Keeps the names of the rides in followed parks on disk, for Siri to match
    /// against. Written only when the list changes.
    private func saveRideDirectory() {
        guard !hub.isDemo else { return }
        let entries = RideDirectory.entries(from: Array(live.values), parks: followedParks)
        guard !entries.isEmpty else { return }
        let file = SiriData.rideDirectoryFile
        guard file.load() != entries else { return }
        try? file.save(entries)
        AuroraShortcuts.updateAppShortcutParameters()
    }

    /// Hours change rarely, so they are fetched every three hours, or when a followed park has none.
    private func refreshSchedulesIfNeeded(for destinationIDs: [String]) async {
        let isMissingPark = followedParks.contains { schedules[$0.id] == nil }
        let isOld = schedulesLoadedAt.map { Date().timeIntervalSince($0) > 3 * 3600 } ?? true
        guard isOld || isMissingPark else { return }
        var loadedAny = false
        for id in destinationIDs {
            guard let list = try? await provider.schedules(destinationID: id) else { continue }
            for schedule in list {
                schedules[schedule.id] = schedule
                crowdCache[schedule.id] = nil
            }
            loadedAny = true
        }
        if loadedAny { schedulesLoadedAt = Date() }
    }

    func loadDestinations() async {
        guard destinations.isEmpty else { return }
        do {
            destinations = try await provider.destinations()
            destinationsProblem = nil
        } catch {
            destinationsProblem = error.friendlyMessage
        }
    }
}

/// A month, for asking Queue-Times for its calendar pages.
private struct MonthKey: Hashable, Comparable {
    let year: Int
    let month: Int

    static func < (lhs: MonthKey, rhs: MonthKey) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }
}
