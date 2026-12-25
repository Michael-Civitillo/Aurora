import AuroraCore
import Observation
import SwiftUI

/// Current conditions and the forecast for the family's places.
@MainActor
final class WeatherModule: HubModule {
    let id = "weather"
    let title = "Weather"
    let symbol = "cloud.sun.fill"
    let tint = PaletteColor.ocean
    let boardWeight = 1.6

    let store: WeatherStore
    private unowned let hub: HubModel

    init(hub: HubModel) {
        self.hub = hub
        store = WeatherStore(hub: hub)
    }

    func tile() -> AnyView { AnyView(WeatherTile(store: store)) }
    func detail() -> AnyView { AnyView(WeatherDetailView(store: store)) }
    func settingsPane() -> AnyView? { AnyView(WeatherSettingsView(store: store)) }
    func start() { store.start() }
    func refresh() async { await store.refreshNow() }
    func stop() { store.stop() }

    func notices(at now: Date) -> [AnyView] {
        guard let alert = store.bannerAlert(at: now) else { return [] }
        return [AnyView(AlertBanner(store: store, alert: alert, now: now) { [weak self] in
            guard let self else { return }
            self.hub.open(self)
        })]
    }

    func ambient() -> AnyView? {
        guard let report = store.primary, let current = report.current else { return nil }
        let units = hub.settings.units
        return AnyView(
            Label {
                Text("\(WeatherFormat.temperature(celsius: current.temperatureC, in: units)) \(current.condition.label) in \(report.place.name)")
            } icon: {
                Image(systemName: current.condition.symbolName(isDay: current.isDay))
                    .symbolRenderingMode(.multicolor)
            }
            .font(.title3.weight(.semibold))
        )
    }
}

/// Holds the latest forecast for each saved place.
@MainActor
@Observable
final class WeatherStore {
    /// Forecasts by place identifier.
    private(set) var reports: [String: WeatherReport] = [:]
    private(set) var updatedAt: Date?
    private(set) var problem: String?
    /// National Weather Service alerts by place identifier.
    private(set) var alerts: [String: [WeatherAlert]] = [:]

    private unowned let hub: HubModel
    private let client: OpenMeteoClient
    private let alertsClient = NWSAlertsClient()
    private let loop = RefreshLoop()
    private let alertsLoop = RefreshLoop()

    /// Forecast models update hourly at most, so a quarter of an hour is frequent enough.
    static let refreshInterval: TimeInterval = 900

    init(hub: HubModel, client: OpenMeteoClient = OpenMeteoClient()) {
        self.hub = hub
        self.client = client
    }

    var places: [Place] {
        hub.settings.weather.places
    }

    /// The forecast for the first place, which is the one the home board shows.
    var primary: WeatherReport? {
        places.first.flatMap { reports[$0.id] }
    }

    /// Alerts in effect for a place, most serious first. None while alerts are switched off.
    func activeAlerts(for place: Place, at now: Date = Date()) -> [WeatherAlert] {
        guard hub.settings.weather.showsAlerts else { return [] }
        return NWSAlerts.active(alerts[place.id] ?? [], at: now)
    }

    /// A severe or extreme alert for the home board's place, worth a banner.
    func bannerAlert(at now: Date) -> WeatherAlert? {
        guard hub.settings.weather.showsAlerts, let home = places.first else { return nil }
        return NWSAlerts.bannerAlert(in: alerts[home.id] ?? [], at: now)
    }

    /// For the alerts switch in Settings: fetches them at once when switched on, and
    /// drops them at once when switched off.
    func showsAlertsChanged() {
        if hub.settings.weather.showsAlerts {
            Task { await alertsLoop.refreshSoon() }
        } else {
            alerts = [:]
        }
    }

    func start() {
        loop.start(every: Self.refreshInterval) { [weak self] in
            await self?.refresh() ?? .failed
        }
        // Warnings matter by the minute, so they are checked more often than the forecast.
        alertsLoop.start(every: 300) { [weak self] in
            await self?.refreshAlerts() ?? .failed
        }
    }

    /// For pull to refresh: through the loops, so their pauses after errors still hold.
    func refreshNow() async {
        await loop.refreshNow()
        await alertsLoop.refreshNow()
    }

    func stop() {
        loop.stop()
        alertsLoop.stop()
    }

    @discardableResult
    func refreshAlerts() async -> RefreshOutcome {
        let wanted = places
        guard hub.settings.weather.showsAlerts else {
            alerts = [:]
            return .ok
        }
        if DemoMode.showsSampleAlert, let home = wanted.first {
            alerts = [home.id: [DemoMode.sampleAlert()]]
            return .ok
        }
        var outcome = RefreshOutcome.ok
        var found: [String: [WeatherAlert]] = [:]
        for place in wanted where NWSAlerts.covers(place) {
            do {
                found[place.id] = try await alertsClient.alerts(for: place)
            } catch {
                // Keep the last known alerts rather than hiding a warning because of a hiccup,
                // but not the ones that have ended.
                found[place.id] = alerts[place.id]?.filter { $0.isActive(at: Date()) }
                outcome = (error as? FeedError) == .rateLimited ? .rateLimited : .failed
            }
        }
        // Against the places now, not when this began: a place added meanwhile keeps what a
        // newer refresh found for it, and a place removed meanwhile stays removed.
        let current = Set(places.map(\.id))
        var updated = alerts.filter { current.contains($0.key) }
        for place in wanted where current.contains(place.id) {
            updated[place.id] = found[place.id]
        }
        alerts = updated
        return outcome
    }

    @discardableResult
    func refresh() async -> RefreshOutcome {
        let wanted = self.places
        var failure: (any Error)?
        var failed: [Place] = []
        for place in wanted {
            do {
                var report = try await client.report(for: place)
                if DemoMode.showsSampleAlert {
                    // The sample warning is about a storm, so the sky should have one.
                    report.current?.condition = .thunderstorm
                }
                // A place removed while this ran stays removed.
                if places.contains(where: { $0.id == place.id }) {
                    reports[place.id] = report
                }
            } catch {
                failed.append(place)
                failure = failure ?? error
            }
        }
        // Against the places now, not when this began, so a place added meanwhile keeps the
        // forecast a newer refresh found for it.
        let current = Set(places.map(\.id))
        for id in reports.keys where !current.contains(id) {
            reports[id] = nil
        }
        // The places that did update count, even when another failed.
        if failure == nil || failed.count < wanted.count {
            updatedAt = Date()
        }
        // Cut short, as when the app leaves the screen. That isn't a failure.
        guard !Task.isCancelled else { return .failed }
        if let failure {
            let names = failed.map(\.name).joined(separator: ", ")
            problem = failed.count < wanted.count ? "Couldn't update \(names). \(failure.friendlyMessage)" : failure.friendlyMessage
            return (failure as? FeedError) == .rateLimited ? .rateLimited : .failed
        }
        problem = nil
        return .ok
    }

    func search(_ text: String) async throws -> [Place] {
        try await client.places(matching: text, limit: 8)
    }

    func add(_ place: Place) {
        hub.update { settings in
            guard !settings.weather.places.contains(where: { $0.id == place.id }) else { return }
            settings.weather.places.append(place)
        }
        // Through the loops, so a refresh already running is followed by one with the new place.
        Task {
            await loop.refreshSoon()
            await alertsLoop.refreshSoon()
        }
    }
}

// MARK: Tile

struct WeatherTile: View {
    @Environment(HubModel.self) private var hub
    let store: WeatherStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let report = store.primary {
                    TimelineView(.everyMinute) { timeline in
                        // A tall tile also lists the days ahead; a short one keeps to now.
                        ViewThatFits(in: .vertical) {
                            summary(report, now: timeline.date, days: 5, showsHours: true)
                            summary(report, now: timeline.date, days: 4, showsHours: true)
                            summary(report, now: timeline.date, days: 3, showsHours: true)
                            summary(report, now: timeline.date, days: 2, showsHours: true)
                            summary(report, now: timeline.date, days: 1, showsHours: true)
                            summary(report, now: timeline.date, days: 0, showsHours: true)
                            summary(report, now: timeline.date, days: 0, showsHours: true, tipCount: 1)
                            summary(report, now: timeline.date, days: 0, showsHours: false)
                            // Under a couple of notices there is room for the weather now and no more.
                            CurrentConditions(report: report, now: timeline.date, isLarge: false)
                            CurrentConditions(report: report, now: timeline.date, isLarge: false, isBrief: true)
                        }
                    }
                } else if store.places.isEmpty {
                    Text("Add a place in Settings.")
                        .font(.subheadline)
                        .foregroundStyle(.subdued)
                } else {
                    Color.clear
                }
            }
            // The forecast has all the room the tile has, so it shows as much as fits.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // The age of the forecast on show, which another place's update says nothing about.
            if !store.places.isEmpty {
                FreshnessLabel(updated: store.primary?.fetchedAt, problem: store.problem, quietFor: 45 * 60, gapAbove: 14)
            }
        }
    }

    private func summary(_ report: WeatherReport, now: Date, days: Int, showsHours: Bool, tipCount: Int = 3) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            CurrentConditions(report: report, now: now, isLarge: false)
            if showsHours {
                HourStrip(hours: report.upcomingHours(from: now, count: 5), timeZone: report.timeZone)
            }
            TipList(tips: Array(WeatherAdvice.tips(for: report, at: now).prefix(tipCount)))
            if days > 0 {
                Divider()
                ForEach(report.upcomingDays(from: now, count: days + 1).dropFirst()) { day in
                    CompactDayRow(day: day)
                }
            }
        }
    }
}

/// A day of the week in one short line, for the tile.
struct CompactDayRow: View {
    @Environment(HubModel.self) private var hub
    let day: DailyWeather

    var body: some View {
        HStack(spacing: 10) {
            Text(DayText.weekday(day.day, abbreviated: true))
                .font(.headline)
                .frame(width: 50, alignment: .leading)
            Image(systemName: day.condition.symbolName(isDay: true))
                .weatherSymbol()
                .font(.title3)
                .frame(width: 34, height: 24)
            if let chance = day.precipitationChance, chance >= 20 {
                Text(String(chance) + "%")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(PaletteColor.sky.ink)
            }
            Spacer(minLength: 0)
            Text(WeatherFormat.temperature(celsius: day.lowC, in: hub.settings.units))
                .foregroundStyle(.subdued)
                .monospacedDigit()
            Text(WeatherFormat.temperature(celsius: day.highC, in: hub.settings.units))
                .font(.headline)
                .monospacedDigit()
                .frame(width: 46, alignment: .trailing)
        }
    }
}

private struct WeatherSymbolStyle: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let symbol = content.symbolRenderingMode(.multicolor)
        if colorScheme == .light {
            symbol.shadow(color: Color(red: 0.15, green: 0.25, blue: 0.45).opacity(0.5), radius: 2, y: 1)
        } else {
            symbol
        }
    }
}

extension View {
    /// A weather symbol in its own colors. On a light theme a little shade behind it keeps a
    /// white cloud from getting lost on a pale card.
    func weatherSymbol() -> some View {
        modifier(WeatherSymbolStyle())
    }
}

/// The big temperature, the sky, and today's range.
///
/// The place and the range go at the end of the row. When a long name for the sky, such as
/// "Freezing drizzle", or larger text leaves them too little room there, the row is drawn
/// closer together, and failing that they go beneath.
struct CurrentConditions: View {
    @Environment(HubModel.self) private var hub
    let report: WeatherReport
    let now: Date
    let isLarge: Bool
    /// On a tile with no height to spare, the place and the range are left out rather than
    /// put beneath.
    var isBrief = false

    var body: some View {
        if let current = report.current {
            let name = current.condition.label
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    sky(current, name: name, spacing: 16)
                        .layoutPriority(1)
                    range(alignment: .trailing, font: .subheadline)
                }
                HStack(spacing: 12) {
                    // A name of two words takes a line for each.
                    sky(current, name: name.split(separator: " ", maxSplits: 1).joined(separator: "\n"), spacing: 12)
                        .layoutPriority(1)
                    range(alignment: .trailing, font: .footnote)
                }
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        sky(current, name: nil, spacing: 16)
                        // The whole width, so that a long word doesn't break in two.
                        Text(name)
                            .font(skyFont)
                    }
                    if !isBrief {
                        range(alignment: .leading, font: .subheadline)
                    }
                }
            }
        } else {
            range(alignment: .leading, font: .subheadline)
        }
    }

    private var skyFont: Font {
        isLarge ? .title2.weight(.semibold) : .headline
    }

    /// The symbol and the temperature, with the sky's name under the temperature.
    private func sky(_ current: CurrentWeather, name: String?, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            Image(systemName: current.condition.symbolName(isDay: current.isDay))
                .weatherSymbol()
                .font(.system(size: isLarge ? 76 : 52))
                .frame(minWidth: isLarge ? 96 : 64)
            VStack(alignment: .leading, spacing: 2) {
                Text(temperature(current.temperatureC))
                    .font(.system(size: isLarge ? 84 : 58, weight: .heavy))
                    .monospacedDigit()
                    // Squeezed, its degree sign would drop to a line of its own.
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.numericText(value: current.temperatureC))
                    .animation(.smooth(duration: 0.6), value: current.temperatureC)
                if let name {
                    Text(name)
                        .font(skyFont)
                }
            }
        }
    }

    private func range(alignment: HorizontalAlignment, font: Font) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            // A town with a long name takes the room there is, and has no say in how much
            // that should be.
            Text(report.place.name)
                .font(.headline)
                .frame(idealWidth: 0, maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
            if let today = report.today(at: now) {
                Text(isLarge
                    ? "High \(temperature(today.highC))  Low \(temperature(today.lowC))"
                    : "H \(temperature(today.highC))  L \(temperature(today.lowC))")
                    .font(font)
                    .foregroundStyle(.subdued)
            }
            if let feelsLike = report.current?.feelsLikeC {
                Text("Feels like \(temperature(feelsLike))")
                    .font(font)
                    .foregroundStyle(.subdued)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func temperature(_ celsius: Double) -> String {
        WeatherFormat.temperature(celsius: celsius, in: hub.settings.units)
    }
}

/// The next few hours, side by side.
struct HourStrip: View {
    @Environment(HubModel.self) private var hub
    let hours: [HourlyWeather]
    let timeZone: TimeZone

    var body: some View {
        let showsRain = hours.contains { rainChance($0) != nil }
        HStack(spacing: 0) {
            ForEach(hours) { hour in
                VStack(spacing: 6) {
                    Text(ClockText.hour(hour.time, style: hub.settings.timeStyle, in: timeZone))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.subdued)
                    Image(systemName: hour.condition.symbolName(isDay: hour.isDay))
                        .weatherSymbol()
                        .font(.title2)
                        .frame(height: 30)
                    Text(WeatherFormat.temperature(celsius: hour.temperatureC, in: hub.settings.units))
                        .font(.headline)
                        .monospacedDigit()
                    // Dry hours keep the room too, so the hours stay in line.
                    if showsRain {
                        Text(rainChance(hour) ?? " ")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PaletteColor.sky.ink)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        // Each hour has the same narrow width, too narrow for "10 AM" in the largest type.
        .capsTextSize()
    }

    /// The chance of rain, once it is worth knowing about.
    private func rainChance(_ hour: HourlyWeather) -> String? {
        guard let chance = hour.precipitationChance, chance >= 20 else { return nil }
        return "\(chance)%"
    }
}

struct TipList: View {
    /// As wide as the widest symbol, so the words line up under each other.
    @ScaledMetric(relativeTo: .subheadline) private var symbolWidth: CGFloat = 22
    let tips: [WeatherTip]

    var body: some View {
        // An empty stack would still have a gap of its own.
        if !tips.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(tips) { tip in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: tip.symbol)
                            .frame(width: symbolWidth)
                            .accessibilityHidden(true)
                        Text(tip.text)
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
        }
    }
}

// MARK: Full screen

struct WeatherDetailView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let store: WeatherStore
    @State private var selectedPlaceID: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if store.places.count > 1 {
                    Picker("Place", selection: $selectedPlaceID) {
                        ForEach(store.places) { place in
                            Text(place.name).tag(Optional(place.id))
                        }
                    }
                    .pickerStyle(.segmented)
                }
                if let place = selectedPlace, !store.activeAlerts(for: place, at: Date()).isEmpty {
                    TimelineView(.everyMinute) { timeline in
                        AlertList(
                            alerts: store.activeAlerts(for: place, at: timeline.date),
                            timeZone: report?.timeZone ?? .current,
                            now: timeline.date
                        )
                    }
                }
                if let report {
                    TimelineView(.everyMinute) { timeline in
                        nearTerm(report, now: timeline.date)
                    }
                } else if store.places.isEmpty {
                    ContentUnavailableView(
                        "No places yet",
                        systemImage: "mappin.and.ellipse",
                        description: Text("Add your town in Settings, under Weather.")
                    )
                    .hubCard()
                } else {
                    FreshnessLabel(updated: nil, problem: store.problem)
                        .adaptivePadding(22)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .hubCard()
                }
                // The radar comes from another service, so it shows even when the forecast cannot.
                if hub.settings.weather.showsRadar, let place = selectedPlace {
                    // A new map for each place, centered on it.
                    RadarCard(place: place)
                        .id(place.id)
                }
                if let report {
                    TimelineView(.everyMinute) { timeline in
                        week(report, now: timeline.date)
                    }
                }
                Text("Weather data by Open-Meteo.com")
                    .font(.footnote)
                    .foregroundStyle(.subdued)
            }
            .adaptivePadding(24)
        }
        .onAppear {
            if selectedPlaceID == nil { selectedPlaceID = store.places.first?.id }
        }
        .refreshable { await store.refreshNow() }
    }

    private var selectedPlace: Place? {
        let id = selectedPlaceID ?? store.places.first?.id
        return store.places.first { $0.id == id }
    }

    private var report: WeatherReport? {
        selectedPlace.flatMap { store.reports[$0.id] }
    }

    /// Now and the next hours.
    private func nearTerm(_ report: WeatherReport, now: Date) -> some View {
        VStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 18) {
                // The large type needs an iPad's width.
                CurrentConditions(report: report, now: now, isLarge: sizeClass != .compact)
                TipList(tips: WeatherAdvice.tips(for: report, at: now))
                FreshnessLabel(updated: report.fetchedAt, problem: store.problem)
            }
            .adaptivePadding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hubCard()

            VStack(alignment: .leading, spacing: 14) {
                SectionTitle("Next hours", symbol: "clock.fill")
                ScrollView(.horizontal) {
                    HourStrip(hours: report.upcomingHours(from: now, count: 24), timeZone: report.timeZone)
                        .frame(width: 24 * 76)
                }
                .scrollIndicators(.hidden)
            }
            .adaptivePadding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hubCard()
        }
    }

    /// The week ahead.
    private func week(_ report: WeatherReport, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("This week", symbol: "calendar")
            let days = report.upcomingDays(from: now, count: 7)
            ForEach(days) { day in
                DayRow(day: day, isToday: day.day == days.first?.day, timeZone: report.timeZone)
            }
        }
        .adaptivePadding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard()
    }
}

/// One day of the week: name, sky, rain chance, low and high, and daylight. On a phone,
/// the sky's name and the daylight are left out for room.
struct DayRow: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let day: DailyWeather
    let isToday: Bool
    let timeZone: TimeZone

    var body: some View {
        let isCompact = sizeClass == .compact
        HStack(spacing: isCompact ? 10 : 14) {
            Text(isToday ? "Today" : DayText.weekday(day.day, abbreviated: isCompact))
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: isCompact ? 64 : 130, alignment: .leading)
            Image(systemName: day.condition.symbolName(isDay: true))
                .weatherSymbol()
                .font(.title2)
                .frame(width: 44, height: 28)
            if !isCompact {
                Text(day.condition.label)
                    .font(.body)
                    .foregroundStyle(.subdued)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let chance = day.precipitationChance, chance >= 20 {
                Label(String(chance) + "%", systemImage: "drop.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(PaletteColor.sky.ink)
            }
            if !isCompact, let sunrise = day.sunrise, let sunset = day.sunset {
                Label("\(clock(sunrise)) to \(clock(sunset))", systemImage: "sunrise.fill")
                    .font(.subheadline)
                    .foregroundStyle(.subdued)
            }
            Text(WeatherFormat.temperature(celsius: day.lowC, in: hub.settings.units))
                .font(.title3)
                .foregroundStyle(.subdued)
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
            Text(WeatherFormat.temperature(celsius: day.highC, in: hub.settings.units))
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
        }
        // Its columns line up with those of the other days, so they can't widen for the text.
        .capsTextSize()
    }

    private func clock(_ date: Date) -> String {
        ClockText.time(date, style: hub.settings.timeStyle, in: timeZone)
    }
}

// MARK: Settings

/// Add, remove and reorder the places the hub shows weather for.
struct WeatherSettingsView: View {
    @Environment(HubModel.self) private var hub
    let store: WeatherStore
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var searchProblem: String?

    var body: some View {
        Form {
            Section {
                ForEach(store.places) { place in
                    VStack(alignment: .leading) {
                        Text(place.name)
                        if !place.subtitle.isEmpty {
                            Text(place.subtitle)
                                .font(.footnote)
                                .foregroundStyle(.subdued)
                        }
                    }
                }
                .onDelete { offsets in
                    hub.update { $0.weather.places.remove(atOffsets: offsets) }
                }
                .onMove { source, destination in
                    hub.update { $0.weather.places.move(fromOffsets: source, toOffset: destination) }
                }
            } header: {
                Text("Places")
            } footer: {
                Text("The first place is the one on the home board. Tap Edit to reorder or remove.")
            }

            Section("Add a place") {
                TextField("City or town", text: $query)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                ForEach(results) { place in
                    Button {
                        store.add(place)
                        query = ""
                        results = []
                    } label: {
                        VStack(alignment: .leading) {
                            Text(place.name)
                            Text(place.subtitle)
                                .font(.footnote)
                                .foregroundStyle(.subdued)
                        }
                    }
                }
                if let searchProblem {
                    Text(searchProblem)
                        .font(.footnote)
                        .foregroundStyle(.subdued)
                }
            }

            Section {
                Toggle("Severe weather alerts", isOn: hub.binding(\.weather.showsAlerts))
            } footer: {
                Text("Warnings from the US National Weather Service, for places in the United States. Severe and extreme warnings, such as a tornado warning, show across the top of the home board; advisories show on the weather screen.")
            }

            Section {
                Toggle("Rain radar", isOn: hub.binding(\.weather.showsRadar))
            } footer: {
                Text("An animated map of the last hour of rain around each place, on the weather screen. Radar from RainViewer, whose free maps are for personal use.")
            }

            Section {
                Picker("Units", selection: hub.binding(\.units)) {
                    Text("Fahrenheit, mph").tag(UnitSystem.us)
                    Text("Celsius, km/h").tag(UnitSystem.metric)
                }
            } footer: {
                Text("Weather data by Open-Meteo.com, licensed CC BY 4.0.")
            }
        }
        .navigationTitle("Weather")
        .toolbar { EditButton() }
        .onChange(of: hub.settings.weather.showsAlerts) {
            store.showsAlertsChanged()
        }
        .task(id: query) {
            // Wait for a pause in typing before asking the service.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            do {
                let found = try await store.search(query)
                guard !Task.isCancelled else { return }
                results = found
                searchProblem = nil
            } catch {
                // More typing cancels the search; that is not the service's fault, and a
                // cancelled request can come back looking like a failure to connect.
                guard !Task.isCancelled else { return }
                results = []
                searchProblem = error.friendlyMessage
            }
        }
    }
}
