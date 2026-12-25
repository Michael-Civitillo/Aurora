import AppIntents
import AuroraCore
import Observation
import SwiftUI
import WidgetKit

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

    /// The ride alerts an iPad's board has room for at once. The rest wait their turn.
    private static let alertsOnBoard = 2

    /// Ride alerts that went off, and on a park day, or the evening before one, the plan,
    /// across the top of the board. On a free day, the park to go to tonight.
    func notices(at now: Date) -> [AnyView] {
        let open = { [weak self] in
            guard let self else { return }
            self.hub.open(self)
        }
        // The newest first. A phone's board scrolls, so there they all fit.
        let alerts = store.shownAlerts(at: now)
        let shown = hub.isPhone ? alerts : Array(alerts.prefix(Self.alertsOnBoard))
        var notices = shown.map { fired in
            let isLast = fired.id == shown.last?.id
            return AnyView(WaitAlertBanner(store: store, fired: fired, more: isLast ? alerts.count - shown.count : 0, onOpen: open))
        }
        if let featured = store.featuredParkDay {
            notices.append(AnyView(ParkDayBanner(store: store, featured: featured, onTap: open)))
        }
        if let tonight = store.boardTonight(at: now) {
            notices.append(AnyView(TonightBanner(option: tonight) { [store] in
                store.opensTonight = true
                open()
            } onPutAway: { [store] in
                withAnimation { store.putAwayTonight() }
            }))
        }
        return notices
    }

    /// A ride alert that went off lately, on the photo frame too, or else the park to go
    /// to tonight.
    func ambient() -> AnyView? {
        if let fired = store.shownAlerts().first {
            return AnyView(
                Label(WaitAlerts.headline(fired), systemImage: "bell.fill")
                    .font(.title3.weight(.semibold))
            )
        }
        guard let tonight = store.boardTonight() else { return nil }
        let name = ParkDayFinder.shortName(tonight.park.name)
        let leave = tonight.leaveBy.map { ", leave by \(ClockText.time($0, style: hub.settings.timeStyle, in: tonight.timeZone))" } ?? ""
        return AnyView(
            Label("Tonight's pick: \(name)\(leave)", systemImage: "moon.stars.fill")
                .font(.title3.weight(.semibold))
        )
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
    /// Which park to go to tonight, worked out again every minute. Nil until the parks'
    /// hours are in.
    private(set) var tonight: TonightsPick?
    /// The day the family put tonight's pick away, so it stays off the board until tomorrow.
    private var tonightPutAwayOn: LocalDay?
    /// Where each resort is, by its first followed park.
    @ObservationIgnored private var resortPlaces: [String: Place] = [:]
    /// Set as the pick's banner is tapped. The parks screen opens on the Tonight tab, then
    /// clears this.
    @ObservationIgnored var opensTonight = false
    /// Forecasts for the parks of featured park days, and for tonight's pick one park at
    /// each resort, by park identifier.
    private(set) var parkWeather: [String: WeatherReport] = [:]
    /// Parks whose forecast could not be fetched last time it was tried.
    private(set) var parkWeatherFailed: Set<String> = []
    /// Typical waits, learned by watching the feed.
    private(set) var history: WaitHistory
    /// Queue-Times' crowd calendars, by park identifier.
    private(set) var queueTimesDays: [String: [LocalDay: QueueTimesDay]] = [:]
    /// Set when Queue-Times' calendars could not be read last time they were tried.
    private(set) var queueTimesProblem: String?
    /// The rides the family is waiting on, and the alerts that went off lately.
    private(set) var rideWatch = RideWatch()
    /// Set as a ride alert's notification is tapped. The parks screen opens the ride once
    /// its waits are in, then clears this.
    var rideToOpen: String?

    private unowned let hub: HubModel
    private let provider: any ParksProvider
    private let weatherClient = OpenMeteoClient()
    private let loop = RefreshLoop()
    private let clockLoop = RefreshLoop()
    /// When each resort's hours were last asked for, and whether they came.
    @ObservationIgnored private var schedulePaces: [String: RefreshPace] = [:]
    /// When each park's crowd calendar was last read in full. Kept across launches.
    @ObservationIgnored private var queueTimesReadAt: [String: Date] = [:]
    /// When reading Queue-Times last failed. Kept across launches.
    @ObservationIgnored private var queueTimesFailedAt: Date?
    @ObservationIgnored private var isReadingQueueTimes = false
    /// Queue-Times' list of parks, fetched only to match parks outside Orlando.
    @ObservationIgnored private var queueTimesParks: [QueueTimesPark]?
    @ObservationIgnored private let queueTimesClient = QueueTimesClient()
    /// Today's and tomorrow's events from the family's calendars, where park visits are found.
    @ObservationIgnored private var nearEvents: [AgendaEvent] = []
    @ObservationIgnored private var parkWeatherLoadedAt: [String: Date] = [:]
    /// Crowd estimates already worked out, by park and day. Each comes from the park's
    /// hours and Queue-Times' calendar, so a park's are cleared when either changes.
    @ObservationIgnored private var crowdCache: [String: [LocalDay: CrowdEstimate]] = [:]
    /// Show times seen today, kept once the feed drops them, so a show that plays all day
    /// isn't taken for an evening show. It changes only along with `live`, and is kept on
    /// disk for Siri and the next launch.
    @ObservationIgnored private var showtimeLog = ShowtimeLog()
    /// What the widget was last told, so it is only told when something changes.
    @ObservationIgnored private var widgetSetup: WidgetSetup?

    /// The feed caches for a minute and waits change every few minutes, so two minutes is plenty.
    static let refreshInterval: TimeInterval = 120
    /// Where Queue-Times' calendars and the times of their reads are kept between
    /// launches. The demo keeps its own, apart from the family's, so opening the demo
    /// again doesn't read Queue-Times again either.
    private var crowdCalendarFile: JSONFile<[String: [QueueTimesDay]]> {
        hub.isDemo ? SiriData.demoCrowdCalendarFile : SiriData.crowdCalendarFile
    }
    private var queueTimesReadKey: String {
        hub.isDemo ? "AuroraDemoQueueTimesReadAt" : "AuroraQueueTimesReadAt"
    }
    private var queueTimesFailedKey: String {
        hub.isDemo ? "AuroraDemoQueueTimesFailedAt" : "AuroraQueueTimesFailedAt"
    }

    init(hub: HubModel, provider: any ParksProvider = ThemeParksWikiClient()) {
        self.hub = hub
        self.provider = provider
        // Demo mode starts empty and makes up a history once it has rides to make one for.
        history = hub.isDemo ? WaitHistory() : (SiriData.waitHistoryFile.load() ?? WaitHistory())
        // Last time's crowd calendars, so the calendar has them as soon as the app opens,
        // and when each was read, so opening the app again doesn't read them again.
        if let saved = crowdCalendarFile.load() {
            queueTimesDays = saved.mapValues { days in Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { $1 }) }
            let readAt = UserDefaults.standard.dictionary(forKey: queueTimesReadKey) as? [String: Date] ?? [:]
            queueTimesReadAt = readAt.filter { saved[$0.key] != nil }
        }
        queueTimesFailedAt = UserDefaults.standard.object(forKey: queueTimesFailedKey) as? Date
        if !hub.isDemo {
            // The show times seen earlier today, so a launch in the evening still knows them.
            showtimeLog = SiriData.showtimeLogFile.load() ?? ShowtimeLog()
            rideWatch = SiriData.rideWatchFile.load() ?? RideWatch()
            widgetSetup = SharedFolder.widgetSetupFile?.load()
        }
        if DemoMode.showsRideAlert {
            rideWatch = RideWatch(fired: [DemoMode.sampleRideAlert()])
        }
        if let delay = DemoMode.rideAlertDelay {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                self?.changeRideWatch { $0.wentOff(DemoMode.sampleRideAlert()) }
            }
        }
        if DemoMode.showsTonight {
            tonight = DemoMode.sampleTonight()
        }
        if !hub.isDemo {
            tonightPutAwayOn = UserDefaults.standard.string(forKey: Self.tonightPutAwayKey).flatMap(LocalDay.init(iso:))
        }
        hub.calendarService.onChange(module: "parks") { [weak self] in self?.reloadEvents() }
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

    /// Queue-Times predicts a day's crowds once a day, so each park's calendar is read
    /// twice a day at most, even across launches: the page for every month from today to
    /// a month ahead, one page at a time, a second apart. A park followed since the last
    /// read is read on its own. After a failure, it waits an hour before trying again.
    private func refreshCrowdsIfNeeded() async {
        let now = Date()
        guard !isReadingQueueTimes, !Self.isWithin(3600, of: queueTimesFailedAt, now: now) else { return }
        // Parks outside Orlando are matched by name, from Queue-Times' list of parks. The
        // match also links each park to its page, so the list is fetched even when no
        // calendar is due.
        let needsList = queueTimesParks == nil && followedParks.contains(where: { QueueTimes.knownParks[$0.id] == nil })
        let parks = followedParks.filter { !Self.isWithin(12 * 3600, of: queueTimesReadAt[$0.id], now: now) }
        guard needsList || !parks.isEmpty else { return }
        isReadingQueueTimes = true
        defer { isReadingQueueTimes = false }

        var failure: (any Error)?
        if needsList {
            do {
                queueTimesParks = try await queueTimesClient.parks()
            } catch {
                if !Task.isCancelled { failure = error }
            }
        }
        let followedIDs = Set(followedParks.map(\.id))
        var found = queueTimesDays.filter { followedIDs.contains($0.key) }
        // Whether any page came. One without levels, as for a month Queue-Times hasn't
        // predicted yet, came too: it is looked at again in 12 hours, like the rest.
        var readAny = false
        reading: for park in parks {
            guard let number = queueTimesNumber(for: park) else {
                // Queue-Times doesn't cover this park. Its list is looked at again in 12 hours.
                if queueTimesParks != nil { queueTimesReadAt[park.id] = now }
                continue
            }
            let today = LocalDay(now, in: schedules[park.id]?.timeZone ?? .current)
            // Pages read now replace their days, and a page that fails keeps last time's.
            var days = (found[park.id] ?? [:]).filter { $0.key >= today.firstOfMonth }
            var readAll = true
            for month in MonthKey.months(from: today, through: today.adding(days: Self.crowdDays)) {
                // Cut short, as when the app leaves the screen: the rest is read next time.
                if Task.isCancelled { break reading }
                do {
                    for item in try await queueTimesClient.calendar(park: number, year: month.year, month: month.month) {
                        days[item.day] = item
                    }
                    found[park.id] = days
                    readAny = true
                } catch {
                    readAll = false
                    if !Task.isCancelled { failure = failure ?? error }
                }
                try? await Task.sleep(for: .seconds(1))
            }
            if readAll { queueTimesReadAt[park.id] = now }
        }
        queueTimesReadAt = queueTimesReadAt.filter { followedIDs.contains($0.key) }
        queueTimesFailedAt = failure == nil ? nil : Date()
        if readAny {
            queueTimesDays = found
            crowdCache = [:]
            // No levels at all, for any park, more likely means that the site has changed.
            queueTimesProblem = found.values.allSatisfy(\.isEmpty) ? "Queue-Times has no crowd levels to read right now." : nil
        } else if !Task.isCancelled, !parks.isEmpty {
            // Tried again in an hour. Until then, the last calendars or Aurora's estimate stand in.
            queueTimesProblem = failure.map { "Queue-Times can't be reached right now. \($0.friendlyMessage)" }
        }
        if readAny {
            try? crowdCalendarFile.save(found.mapValues { $0.values.sorted { $0.day < $1.day } })
        }
        UserDefaults.standard.set(queueTimesReadAt, forKey: queueTimesReadKey)
        UserDefaults.standard.set(queueTimesFailedAt, forKey: queueTimesFailedKey)
    }

    /// True when `date` is less than `seconds` before `now`. A date after `now`, as when
    /// the clock was moved back, doesn't count, so nothing is put off for good.
    private static func isWithin(_ seconds: TimeInterval, of date: Date?, now: Date) -> Bool {
        guard let date else { return false }
        return (0..<seconds).contains(now.timeIntervalSince(date))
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
        return schedule.currentOperatingHours(at: now)?.closes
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
            attractions: showtimeLog.restoring(attractions, at: now),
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
            in: showtimeLog.restoring(attractions, at: now),
            parkID: parkID,
            on: day,
            timeZone: zone,
            ticketedEvents: schedules[parkID]?.ticketedEvents(on: day) ?? [],
            opens: schedules[parkID]?.operatingHours(on: day)?.opens,
            now: now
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

    // MARK: Tonight's pick

    private static let tonightPutAwayKey = "AuroraTonightPutAwayOn"

    /// The pick as the board shows it: from the middle of the afternoon, on a day with no
    /// park visit planned, until the family puts it away or it is too late to go.
    func boardTonight(at now: Date = Date()) -> TonightsPick.Option? {
        guard hub.settings.parks.tonight.showsOnBoard, featuredParkDay == nil, tonightPutAwayOn != LocalDay(now, in: .current),
              let best = tonight?.best,
              // A park unfollowed a moment ago is out at once, not at the next refresh.
              followedParks.contains(where: { $0.id == best.park.id })
        else { return nil }
        return DemoMode.showsTonight || TonightsPick.isTimeToAsk(at: now, in: .current) ? best : nil
    }

    func putAwayTonight() {
        tonightPutAwayOn = .today
        guard !hub.isDemo else { return }
        UserDefaults.standard.set(LocalDay.today.description, forKey: Self.tonightPutAwayKey)
    }

    /// Weighs up the parks again, with the waits, drives and forecasts there are now. The
    /// demo's pick is made up, so it looks the same at any hour.
    func updateTonight(at now: Date = Date()) {
        guard !hub.isDemo else { return }
        let settings = hub.settings.parks
        let parks = settings.parksForTonight
        var pick: TonightsPick?
        // Before any hours are in, there is nothing to say yet, rather than nothing to go to.
        if parks.contains(where: { schedules[$0.id] != nil }) {
            let live = showtimeLog.restoring(attractions, at: now)
            // With no home to drive from, the town the weather is for says which parks are near.
            let home = hub.settings.traffic.home ?? hub.settings.weather.places.first
            let evenings = parks.map { park -> ParkEvening in
                var evening = ParkEvening(
                    park: park,
                    schedule: schedules[park.id],
                    attractions: live,
                    queueTimes: queueTimesDays[park.id] ?? [:],
                    // As Aurora opens, the last drives stand in until the new ones are in.
                    drive: hub.liveDrive(to: park.id, within: 2 * 3600),
                    distance: resortPlaces[park.destinationID].flatMap { resort in home?.distance(to: resort) },
                    forecast: forecastForTonight(at: park, now: now),
                    starred: settings.favoriteAttractionIDs,
                    now: now,
                    fallbackTimeZone: parkTimeZone(park.id)
                )
                // Waits from a while ago, as when the feed can't be reached, say nothing about now.
                if let fetched = self.live[park.destinationID]?.fetchedAt, now.timeIntervalSince(fetched) > Self.refreshInterval * 10 {
                    evening.averageWait = nil
                    evening.starredRidesOpen = 0
                }
                return evening
            }
            pick = TonightsPick.make(from: evenings, at: now, homeTimeZone: .current)
        }
        if pick != tonight {
            tonight = pick
        }
    }

    /// Finds where the followed resorts are, for telling the near ones from the far. Each
    /// is looked up once and kept.
    private func locateResorts() async {
        guard !hub.isDemo else { return }
        var resorts = Set(resortPlaces.keys)
        let missing = followedParks.filter { resorts.insert($0.destinationID).inserted }
        guard !missing.isEmpty else { return }
        for location in await hub.parkLocations.locations(of: missing.map(\.id)) {
            guard let park = missing.first(where: { $0.id == location.id }) else { continue }
            resortPlaces[park.destinationID] = location.place
        }
    }

    /// The hours ahead at a park, from the newest forecast for any park at its resort, which
    /// are near enough to share their weather. A park's own can be left from a visit days ago.
    private func forecastForTonight(at park: FollowedPark, now: Date) -> [HourlyWeather]? {
        let reports = followedParks.filter { $0.destinationID == park.destinationID }.compactMap { parkWeather[$0.id] }
        return WeatherReport.newest(of: reports, at: now)?.hourly
    }

    /// The parks whose own forecasts are wanted: the featured park day's, and from noon on
    /// a free day, one at each resort for tonight's pick.
    private func parksWantingWeather(at now: Date) -> [FollowedPark] {
        if let featuredParkDay { return [featuredParkDay.parkDay.park] }
        guard !hub.isDemo, hub.settings.parks.tonight.showsOnBoard,
              NightSchedule.minuteOfDay(for: now, in: .current) >= 12 * 60
        else { return [] }
        var resorts = Set<String>()
        return hub.settings.parks.parksForTonight.filter { resorts.insert($0.destinationID).inserted }
    }

    /// The parks' own forecasts, so rain timing is right for the park rather than for home.
    /// Each is fetched every half hour while it is wanted.
    private func refreshParkWeatherIfNeeded() async {
        for park in parksWantingWeather(at: Date()) {
            await refreshWeather(at: park)
        }
    }

    private func refreshWeather(at park: FollowedPark) async {
        if let loaded = parkWeatherLoadedAt[park.id], Date().timeIntervalSince(loaded) < 1800 { return }
        do {
            let location = try await hub.parkLocations.location(of: park.id)
            parkWeather[park.id] = try await weatherClient.report(for: location.place)
            parkWeatherLoadedAt[park.id] = Date()
            parkWeatherFailed.remove(park.id)
        } catch {
            // Cut short, as when the app leaves the screen: tried again when it opens.
            guard !Task.isCancelled else { return }
            // The plan works without it. Try again in ten minutes rather than at every refresh.
            parkWeatherLoadedAt[park.id] = Date().addingTimeInterval(-1200)
            // This morning's forecast still says something about today. One from a visit last
            // week doesn't.
            if let report = parkWeather[park.id], Date().timeIntervalSince(report.fetchedAt) > 12 * 3600 {
                parkWeather[park.id] = nil
            }
            if parkWeather[park.id] == nil {
                parkWeatherFailed.insert(park.id)
            }
        }
    }

    /// Notes every ride's wait at the destinations just fetched, at most once every
    /// fifteen minutes. One whose fetch failed has nothing new to note.
    private func recordHistory(for destinationIDs: [String]) {
        let destinations = destinationIDs.compactMap { live[$0] }
        if hub.isDemo {
            // Made up once, when every followed destination has its rides.
            if history.rides.isEmpty, destinations.count == hub.settings.parks.destinationIDs.count {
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
        updateWidget()
    }

    // MARK: Ride alerts

    /// The alerts still waiting, one a ride.
    var waitAlerts: [WaitAlert] {
        rideWatch.waiting
    }

    /// The alert waiting on a ride, if any.
    func waitAlert(for ride: LiveAttraction) -> WaitAlert? {
        waitAlerts.first { $0.rideID == ride.id }
    }

    /// What an alert on the ride can wait for now.
    func alertOptions(for ride: LiveAttraction, at now: Date = Date()) -> [WaitAlert.Trigger] {
        WaitAlerts.options(for: ride, closes: closing(for: ride, at: now), now: now)
    }

    /// Waits on the ride, in place of any alert it had, until the end of the park's day.
    func setWaitAlert(_ trigger: WaitAlert.Trigger, for ride: LiveAttraction, at now: Date = Date()) {
        let alert = WaitAlert(
            rideID: ride.id,
            rideName: ride.name,
            parkName: parkName(for: ride),
            destinationID: followedParks.first { $0.id == ride.parkID }?.destinationID,
            trigger: trigger,
            setAt: now,
            expires: WaitAlerts.expiry(at: now, timeZone: timeZone(for: ride), closing: closing(for: ride, at: now))
        )
        changeRideWatch { $0.set(alert) }
        hub.deviceSync.alertSet(alert)
        askToNotify()
    }

    /// Asks to send notifications, once, when a phone has an alert waiting. A phone goes in a
    /// pocket, so its news has to come as one. An iPad on the wall shows it and says it, and
    /// asks only when the family wants a notification there too.
    private func askToNotify() {
        guard hub.isPhone, !hub.isDemo, hub.settings.parks.notifiesRideAlerts, !rideWatch.waiting.isEmpty else { return }
        Task { await hub.notifier.askIfNeeded() }
    }

    func removeWaitAlert(rideID: String) {
        changeRideWatch { $0.stop(rideID: rideID) }
        hub.deviceSync.alertStopped(rideID: rideID)
    }

    /// Takes up the alerts the family set or stopped on another device.
    func takeUpShared(_ alerts: [WaitAlert], at now: Date) {
        // iCloud can bring them while Aurora is in the background, where the widget may have
        // sent one off since. What is on disk knows, and what is in memory doesn't.
        reloadRideWatch()
        changeRideWatch { $0.takeUp(alerts, now: now) }
        askToNotify()
    }

    /// The alerts that went off lately and still belong on the board, newest first.
    func shownAlerts(at now: Date = Date()) -> [FiredWaitAlert] {
        rideWatch.shown(at: now)
    }

    func dismissAlert(_ fired: FiredWaitAlert) {
        changeRideWatch { $0.putAway(fired) }
    }

    /// Sets off the alerts whose moment has come, by the waits just fetched at these
    /// destinations. One whose fetch failed still has its last waits here, which can be from
    /// hours ago on a phone that has just been opened.
    private func checkWaitAlerts(for destinationIDs: [String], at now: Date = Date()) {
        guard !rideWatch.waiting.isEmpty else { return }
        let due = rideWatch.due(rides: destinationIDs.flatMap { live[$0]?.attractions ?? [] }, now: now)
        changeRideWatch { watch in
            // Noted each time, so the widget leaves the alerts to the app while it is open.
            watch.checked(at: now)
            for fired in due {
                watch.wentOff(fired)
            }
        }
        hub.announce(due, now: now)
    }

    /// Lets go of alerts whose day is over, and of news the board has shown long enough.
    private func tidyWaitAlerts(at now: Date = Date()) {
        changeRideWatch { $0.tidy(at: now) }
    }

    /// Changes the alerts, and keeps them on disk too, where they outlast a restart and the
    /// widget finds them. Demo mode keeps its own in memory.
    private func changeRideWatch(_ change: (inout RideWatch) -> Void) {
        var watch = rideWatch
        change(&watch)
        guard watch != rideWatch else { return }
        rideWatch = watch
        guard !hub.isDemo else { return }
        try? SiriData.rideWatchFile.save(watch)
    }

    /// Takes up what happened to the alerts while Aurora was away: one that went off in the
    /// background has its news on the board too, if it is still news.
    private func reloadRideWatch() {
        guard !hub.isDemo, let saved = SiriData.rideWatchFile.load(), saved != rideWatch else { return }
        rideWatch = saved
    }

    // MARK: Off screen

    /// Call as the app leaves the screen. The widget gets the waits the board had, and while
    /// alerts are waiting, iOS is asked to let Aurora look now and then.
    func leaveScreen() {
        guard !hub.isDemo else { return }
        updateWidget()
        if leaveWaits(isSetupNew: false) {
            WidgetCenter.shared.reloadTimelines(ofKind: StarredWaitsState.widgetKind)
        }
        // With other devices to share with, one of them may set an alert while this one is away.
        if hub.settings.parks.notifiesRideAlerts, !rideWatch.waiting.isEmpty || hub.deviceSync.isOn {
            BackgroundAlerts.schedule()
        } else {
            BackgroundAlerts.cancel()
        }
    }

    /// Leaves the widget the starred rides and how to show them, when they have changed.
    private func updateWidget() {
        // Before the first waits are in, the rides' names and resorts aren't known. With no
        // parks followed there are none to wait for.
        guard !hub.isDemo, !live.isEmpty || followedParks.isEmpty, let file = SharedFolder.widgetSetupFile else { return }
        let settings = hub.settings.parks
        let starred = settings.favoriteAttractionIDs
        // A resort that didn't load keeps the rides the widget had for it.
        let rides = RideDirectory.entries(from: Array(live.values), parks: followedParks, keeping: widgetSetup?.rides ?? [])
        let visit = featuredParkDay.flatMap { $0.isTomorrow ? nil : $0.parkDay }
        let setup = WidgetSetup(
            rides: rides.filter { starred.contains($0.id) },
            thresholds: settings.thresholds,
            sort: settings.sort,
            timeStyle: hub.settings.timeStyle,
            notifiesRideAlerts: settings.notifiesRideAlerts,
            parkDay: visit?.day,
            parkID: visit?.park.id
        )
        guard setup != widgetSetup else { return }
        widgetSetup = setup
        try? file.save(setup)
        _ = leaveWaits(isSetupNew: true)
        WidgetCenter.shared.reloadTimelines(ofKind: StarredWaitsState.widgetKind)
    }

    /// Leaves the widget the waits the board has, so that starring one ride after another
    /// doesn't have it fetch them each time. Waits the widget fetched later itself stay, as
    /// when the feed can't be reached from here, unless they are for other rides than the
    /// ones starred now. Returns whether any were left.
    private func leaveWaits(isSetupNew: Bool) -> Bool {
        guard let widgetSetup, let updatedAt, let file = SharedFolder.starredWaitsFile else { return false }
        let last = file.load()
        let isLater = last.map { $0.updatedAt < updatedAt } ?? true
        guard isLater || (isSetupNew && Self.isWithin(300, of: updatedAt, now: Date())),
              let waits = StarredWaits.make(widgetSetup, live: Array(live.values), previous: last, now: updatedAt, homeTimeZone: .current)
        else { return false }
        try? file.save(waits)
        return true
    }

    // MARK: Refreshing

    func start() {
        reloadRideWatch()
        reloadEvents()
        loop.start(every: Self.refreshInterval) { [weak self] in
            await self?.refresh() ?? .failed
        }
        // The featured park day changes with the clock: the evening preview starts at 5 PM.
        clockLoop.start(every: 60) { [weak self] in
            self?.updateFeaturedParkDay()
            self?.tidyWaitAlerts()
            // The drives come from the traffic tile, which keeps its own time.
            self?.updateTonight()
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

    /// For a newly followed park: fetched now, or straight after the refresh under way,
    /// still through the loop.
    func refreshSoon() async {
        await loop.refreshSoon()
    }

    @discardableResult
    func refresh() async -> RefreshOutcome {
        let destinationIDs = hub.settings.parks.destinationIDs
        guard !destinationIDs.isEmpty else {
            // Nothing to fetch, so nothing to be fresh or stale.
            live = [:]
            problem = nil
            updatedAt = nil
            updateWidget()
            return .ok
        }

        var updated: [String] = []
        var failed: [String] = []
        var failure: (any Error)?
        for id in destinationIDs {
            do {
                live[id] = try await provider.live(destinationID: id)
                updated.append(id)
            } catch {
                failed.append(id)
                failure = failure ?? error
            }
        }
        // Against the parks followed now, not when this refresh began, so a park followed
        // while it ran keeps its rides.
        let followed = Set(hub.settings.parks.destinationIDs)
        for id in live.keys where !followed.contains(id) {
            live[id] = nil
        }
        // The destinations that did update count, even when another failed.
        if !updated.isEmpty {
            updatedAt = Date()
            saveRideDirectory()
            recordHistory(for: updated)
            checkWaitAlerts(for: updated)
            let logged = showtimeLog
            for id in updated {
                showtimeLog.record(live[id]?.attractions ?? [], at: Date())
            }
            if !hub.isDemo, showtimeLog != logged {
                try? SiriData.showtimeLogFile.save(showtimeLog)
            }
        }
        // Cut short, as when the app leaves the screen. That isn't a failure, and the rest
        // is fetched when it opens again.
        guard !Task.isCancelled else { return .failed }
        await refreshSchedulesIfNeeded(for: destinationIDs)
        await locateResorts()
        updateFeaturedParkDay()
        updateTonight()
        updateWidget()

        let outcome: RefreshOutcome
        if let failure {
            let names = failed.map { destinationName($0) }.joined(separator: ", ")
            problem = updated.isEmpty ? failure.friendlyMessage : "Couldn't update \(names). \(failure.friendlyMessage)"
            outcome = (failure as? FeedError) == .rateLimited ? .rateLimited : .failed
        } else {
            problem = nil
            outcome = .ok
        }
        // The park's forecast and the crowd calendars come last, so a slow service never
        // holds up the waits.
        await refreshParkWeatherIfNeeded()
        await refreshCrowdsIfNeeded()
        updateTonight()
        return outcome
    }

    /// Keeps the names of the rides in followed parks on disk, for Siri to match
    /// against. Written only when the list changes. A resort that hasn't answered since
    /// Aurora opened keeps the names it has there.
    private func saveRideDirectory() {
        guard !hub.isDemo else { return }
        let file = SiriData.rideDirectoryFile
        let saved = file.load() ?? []
        let entries = RideDirectory.entries(from: Array(live.values), parks: followedParks, keeping: saved)
        guard !entries.isEmpty, entries != saved else { return }
        try? file.save(entries)
        AuroraShortcuts.updateAppShortcutParameters()
    }

    /// Hours change rarely, so each resort's are fetched every three hours. A resort whose
    /// hours didn't come is asked again after a pause. One that answers without a park the
    /// family follows has none for it, and asking sooner wouldn't change that.
    private func refreshSchedulesIfNeeded(for destinationIDs: [String]) async {
        for id in destinationIDs {
            var pace = schedulePaces[id] ?? RefreshPace()
            guard pace.isDue(at: Date(), every: 3 * 3600) else { continue }
            do {
                for schedule in try await provider.schedules(destinationID: id) {
                    schedules[schedule.id] = schedule
                    crowdCache[schedule.id] = nil
                }
                pace.answered(at: Date())
            } catch {
                // Cut short, as when the app leaves the screen: asked again when it opens.
                guard !Task.isCancelled else { return }
                pace.failed(at: Date())
            }
            schedulePaces[id] = pace
        }
    }

    func loadDestinations() async {
        guard destinations.isEmpty else { return }
        do {
            destinations = try await provider.destinations()
            destinationsProblem = nil
        } catch {
            // Leaving the picker cancels the load. That isn't worth a message.
            guard !Task.isCancelled else { return }
            destinationsProblem = error.friendlyMessage
        }
    }

    /// A destination's name, for saying which one couldn't be updated.
    private func destinationName(_ id: String) -> String {
        live[id]?.name ?? followedParks.filter { $0.destinationID == id }.map(\.name).joined(separator: ", ")
    }
}

/// A month, for asking Queue-Times for its calendar pages.
private struct MonthKey: Hashable {
    let year: Int
    let month: Int

    /// Every month from `first`'s to `last`'s, in order. A span can reach into a third
    /// month, as January 30 to March 1 does, so the months between are listed too.
    static func months(from first: LocalDay, through last: LocalDay) -> [MonthKey] {
        var months: [MonthKey] = []
        var day = first.firstOfMonth
        while day <= last {
            months.append(MonthKey(year: day.year, month: day.month))
            day = day.firstOfMonth(adding: 1)
        }
        return months
    }
}
