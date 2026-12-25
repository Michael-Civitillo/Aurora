import AuroraCore
import SwiftUI

// MARK: Wait badge

/// The colored block that shows a ride's wait, or why it has none.
struct WaitBadge: View {
    let attraction: LiveAttraction
    let thresholds: WaitBandThresholds
    var isCompact = false

    var body: some View {
        content
            .frame(width: isCompact ? 58 : 68, height: isCompact ? 46 : 54)
            .background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenText)
    }

    @ViewBuilder
    private var content: some View {
        if let wait = attraction.currentWait {
            VStack(spacing: -3) {
                Text("\(wait)")
                    .font(.system(size: isCompact ? 21 : 25, weight: .heavy))
                    .monospacedDigit()
                Text("min")
                    .font(.caption2.weight(.bold))
            }
            .foregroundStyle(.black.opacity(0.8))
        } else {
            VStack(spacing: 1) {
                Image(systemName: statusSymbol)
                    .font(.subheadline.weight(.bold))
                Text(statusText)
                    .font(.caption2.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(attraction.status == .down ? AnyShapeStyle(Color.black.opacity(0.8)) : AnyShapeStyle(.subdued))
        }
    }

    private var fill: Color {
        if let wait = attraction.currentWait {
            return thresholds.band(forMinutes: wait).color
        }
        return attraction.status == .down ? Color(PaletteColor.tangerine) : Color.gray.opacity(0.28)
    }

    private var statusSymbol: String {
        switch attraction.status {
        case .operating: "checkmark"
        case .down: "exclamationmark.triangle.fill"
        case .refurbishment: "wrench.and.screwdriver.fill"
        case .closed, .unknown: "moon.zzz.fill"
        }
    }

    private var statusText: String {
        switch attraction.status {
        case .operating: "Open"
        case .down: "Down"
        case .refurbishment: "Refurb"
        case .closed: "Closed"
        case .unknown: "No info"
        }
    }

    private var spokenText: String {
        attraction.currentWait.map { "\($0) minute wait" } ?? statusText
    }
}

// MARK: Ride row

struct RideRow: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let attraction: LiveAttraction
    let store: ParksStore
    var showsPark = false
    var isCompact = false
    /// Opens the ride's own screen. Nil on the tile, where a tap opens the parks screen.
    var onOpen: (() -> Void)?

    /// The tile's smaller row, or any row on a phone.
    private var isSmall: Bool {
        isCompact || sizeClass == .compact
    }

    var body: some View {
        HStack(spacing: isSmall ? 10 : 14) {
            if let onOpen {
                Button(action: onOpen) {
                    summary
                }
                .buttonStyle(.plain)
            } else {
                summary
            }
            if !isCompact {
                Button {
                    store.toggleFavorite(attraction)
                } label: {
                    Image(systemName: store.isFavorite(attraction) ? "star.fill" : "star")
                        .font(isSmall ? .title3 : .title2)
                        .foregroundStyle(store.isFavorite(attraction) ? AnyShapeStyle(Color(PaletteColor.sunshine)) : AnyShapeStyle(.subdued))
                        .frame(width: isSmall ? 44 : 52, height: isSmall ? 44 : 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(store.isFavorite(attraction) ? "Remove from favorites" : "Add to favorites")
            }
        }
    }

    /// The badge, name, and what the feed says about the ride.
    private var summary: some View {
        HStack(spacing: isSmall ? 12 : 14) {
            WaitBadge(attraction: attraction, thresholds: hub.settings.parks.thresholds, isCompact: isSmall)
            VStack(alignment: .leading, spacing: 3) {
                Text(attraction.name)
                    .font(isSmall ? .headline : .title3.weight(.semibold))
                    .lineLimit(2)
                if let detail = detailLine {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.subdued)
                        .lineLimit(2)
                }
                if let suggestion = store.suggestion(for: attraction) {
                    Label(suggestionText(suggestion), systemImage: "clock.arrow.circlepath")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PaletteColor.mint.ink)
                        .lineLimit(sizeClass == .compact ? 2 : 1)
                }
                if let alert = store.waitAlert(for: attraction) {
                    Label(WaitAlerts.describe(alert.trigger), systemImage: "bell.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PaletteColor.ocean.ink)
                        .lineLimit(1)
                        .accessibilityLabel("Ride alert: \(WaitAlerts.describe(alert.trigger))")
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    /// Park name on the favorites list, plus whatever else the feed knows about the ride.
    private var detailLine: String? {
        var parts: [String] = []
        if showsPark, let park = store.parkName(for: attraction) {
            parts.append(park)
        }
        if attraction.status == .operating {
            if let single = attraction.singleRiderWait {
                parts.append("Single rider \(single) min")
            }
            if let window = attraction.returnTime, window.state == .available, let start = window.start {
                parts.append("Return time \(clock(start))")
            }
            if let paid = attraction.paidReturnTime, paid.state == .available, let price = paid.formattedPrice {
                parts.append("Line skip \(price)")
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }

    /// In the park's own time, like the suggestion below it.
    private func clock(_ date: Date) -> String {
        ClockText.time(date, style: hub.settings.timeStyle, in: store.timeZone(for: attraction))
    }

    private func suggestionText(_ point: WaitForecastPoint) -> String {
        let time = ClockText.hour(point.time, style: hub.settings.timeStyle, in: store.timeZone(for: attraction))
        return point.waitMinutes == 0 ? "No wait around \(time)" : "About \(point.waitMinutes) min around \(time)"
    }
}

// MARK: Tile

/// On a park day, that park's rides; otherwise favorites when the family has starred
/// rides, or how busy each park is.
struct ParksTile: View {
    @Environment(HubModel.self) private var hub
    let store: ParksStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if store.followedParks.isEmpty {
                    hint("Choose parks to follow in Settings.")
                } else if store.live.isEmpty {
                    Color.clear
                } else if let featured = store.featuredParkDay, !featured.isTomorrow {
                    parkDayRows(featured.parkDay.park)
                } else if store.favorites.isEmpty {
                    parkPulses
                } else {
                    favoriteRows
                }
            }
            // The rows have all the room the tile has, down to the note on how fresh they are.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // With no parks there is nothing to fetch, so no freshness to report.
            if !store.followedParks.isEmpty {
                FreshnessLabel(updated: store.updatedAt, problem: store.problem, quietFor: 10 * 60, gapAbove: 12)
            }
        }
    }

    private var favoriteRows: some View {
        TileRows {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(store.favorites) { attraction in
                    RideRow(attraction: attraction, store: store, showsPark: true, isCompact: true)
                }
            }
        }
    }

    /// The day's park first: its starred rides, or all its rides when none are starred.
    private func parkDayRows(_ park: FollowedPark) -> some View {
        TileRows {
            VStack(alignment: .leading, spacing: 12) {
                Label("\(ParkDayFinder.shortName(park.name)) today", systemImage: "sparkles")
                    .font(.headline)
                    .foregroundStyle(PaletteColor.grape.ink)
                ForEach(store.parkDayRides(in: park.id)) { attraction in
                    RideRow(attraction: attraction, store: store, isCompact: true)
                }
            }
        }
    }

    private var parkPulses: some View {
        TileRows {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(store.followedParks) { park in
                    ParkPulseRow(park: park, pulse: store.pulse(for: park.id), thresholds: hub.settings.parks.thresholds)
                }
                hint("Star rides to pin them here.")
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.subdued)
    }
}

/// One park's average wait and its longest line.
struct ParkPulseRow: View {
    let park: FollowedPark
    let pulse: ParkPulse
    let thresholds: WaitBandThresholds

    var body: some View {
        HStack(spacing: 12) {
            averageBadge
            VStack(alignment: .leading, spacing: 2) {
                Text(park.name)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.subdued)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var averageBadge: some View {
        VStack(spacing: -3) {
            Text(pulse.averageWait.map(String.init) ?? "–")
                .font(.system(size: 21, weight: .heavy))
                .monospacedDigit()
            Text("avg")
                .font(.caption2.weight(.bold))
        }
        .foregroundStyle(pulse.averageWait == nil ? AnyShapeStyle(.subdued) : AnyShapeStyle(Color.black.opacity(0.8)))
        .frame(width: 58, height: 46)
        .background(
            pulse.averageWait.map { thresholds.band(forMinutes: $0).color } ?? Color.gray.opacity(0.28),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }

    private var summary: String {
        guard let longest = pulse.longest, let wait = longest.currentWait else {
            return "No waits posted right now"
        }
        // The number comes first so a long ride name never pushes it out of view.
        return "Longest \(wait) min: \(longest.name)"
    }
}

// MARK: Full screen

/// Every ride in a park, the family's favorites across parks, and on a park day, the plan.
struct ParksDetailView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let store: ParksStore
    @State private var selection = ParksDetailView.favoritesID
    @State private var openRide: LiveAttraction?

    private static let favoritesID = "favorites"
    private static let parkDayID = "park-day"
    private static let tonightID = "tonight"
    private static let showsID = "shows"
    private static let crowdsID = "crowds"

    var body: some View {
        VStack(spacing: 4) {
            parkPicker
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if selection == Self.parkDayID, let featured = store.featuredParkDay {
                        ParkDayPlanView(store: store, featured: featured) { openRide = $0 }
                    } else if selection == Self.tonightID, let tonight = store.tonight {
                        TonightView(pick: tonight) { selection = $0 }
                    } else if selection == Self.showsID {
                        ParkShowsOverview(store: store)
                    } else if selection == Self.crowdsID {
                        CrowdCalendarView(store: store, now: Date())
                    } else if [Self.favoritesID, Self.parkDayID, Self.tonightID].contains(selection) {
                        favoritesSection
                    } else {
                        parkSection(parkID: selection)
                    }
                    if !store.followedParks.isEmpty {
                        FreshnessLabel(updated: store.updatedAt, problem: store.problem)
                            .padding(.top, 4)
                    }
                }
                // A fresh list for each tab: rows never carry over from the one before.
                .id(selection)
                .adaptivePadding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .hubCard()
                .padding(.horizontal, margin)
                .padding(.bottom, margin)
                // Room for the fade, so the card is whole until it is scrolled.
                .padding(.top, 12)
            }
            .fadesTopEdge()
        }
        .padding(.top, 12)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort", selection: hub.binding(\.parks.sort)) {
                        Text("Longest wait first").tag(RideSort.longestWait)
                        Text("Shortest wait first").tag(RideSort.shortestWait)
                        Text("By name").tag(RideSort.name)
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                .skyBarButton()
            }
        }
        .onAppear {
            if store.opensTonight, store.tonight != nil {
                selection = Self.tonightID
            } else if store.featuredParkDay != nil {
                selection = Self.parkDayID
            } else if store.favorites.isEmpty, let first = store.followedParks.first {
                selection = first.id
            }
            store.opensTonight = false
        }
        // A ride whose notification was tapped opens as soon as its waits are in, which on a
        // fresh launch takes a moment.
        .onChange(of: store.rideToOpen.flatMap { store.attraction(id: $0) }, initial: true) { _, ride in
            guard let ride else { return }
            store.rideToOpen = nil
            openRide = ride
        }
        .refreshable { await store.refreshNow() }
        .sheet(item: $openRide) { ride in
            RideDetailView(rideID: ride.id, store: store)
                .environment(hub)
                .hubAppearance(hub.theme)
        }
    }

    private var parkPicker: some View {
        ScrollViewReader { proxy in
            tabs
                // A tab opened from elsewhere, such as a park from tonight's pick, can be off
                // the side of a phone's screen.
                .onChange(of: selection) {
                    withAnimation { proxy.scrollTo(selection, anchor: .center) }
                }
                .onAppear { proxy.scrollTo(selection, anchor: .center) }
        }
    }

    private var tabs: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                if let featured = store.featuredParkDay {
                    chip(
                        id: Self.parkDayID,
                        title: featured.isTomorrow ? "Tomorrow" : "\(ParkDayFinder.shortName(featured.parkDay.park.name)) day",
                        symbol: "sparkles"
                    )
                }
                // Once it is too late to go, only a screen already open on it keeps the tab.
                if store.tonight?.best != nil || selection == Self.tonightID {
                    chip(id: Self.tonightID, title: "Tonight", symbol: "moon.stars.fill")
                }
                chip(id: Self.favoritesID, title: "Favorites", symbol: "star.fill")
                chip(id: Self.showsID, title: "Shows", symbol: "theatermasks.fill")
                chip(id: Self.crowdsID, title: "Crowds", symbol: "person.3.fill")
                ForEach(store.followedParks) { park in
                    chip(id: park.id, title: park.name, symbol: nil)
                }
            }
            .padding(.horizontal, margin)
        }
        .scrollIndicators(.hidden)
    }

    /// The screen's side margins: narrower on a phone.
    private var margin: CGFloat {
        sizeClass == .compact ? 12 : 24
    }

    private func chip(id: String, title: String, symbol: String?) -> some View {
        Button {
            selection = id
        } label: {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                }
                Text(title)
            }
            .font(.headline)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(selection == id ? AnyShapeStyle(Color(PaletteColor.grape)) : AnyShapeStyle(Material.regular), in: Capsule())
            .foregroundStyle(selection == id ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .id(id)
    }

    @ViewBuilder
    private var favoritesSection: some View {
        if store.favorites.isEmpty {
            ContentUnavailableView(
                "No favorites yet",
                systemImage: "star",
                description: Text("Pick a park above and tap the star beside the rides your family loves.")
            )
        } else {
            ForEach(store.favorites) { attraction in
                RideRow(attraction: attraction, store: store, showsPark: true) { openRide = attraction }
            }
        }
    }

    @ViewBuilder
    private func parkSection(parkID: String) -> some View {
        let rows = store.rows(for: parkID)
        ParkHoursHeader(schedule: store.schedules[parkID], pulse: store.pulse(for: parkID))
        let lineup = store.lineup(for: parkID)
        if !lineup.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Label("Parades and fireworks today", systemImage: "sparkles")
                    .font(.headline)
                    .foregroundStyle(PaletteColor.grape.ink)
                ShowLineupView(
                    lineup: lineup,
                    timeZone: store.parkTimeZone(parkID),
                    now: Date(),
                    ticketedTitle: store.ticketedTitle(for: parkID)
                )
            }
            .padding(18)
            .background(Color(PaletteColor.grape).opacity(0.12), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        if rows.isEmpty {
            ContentUnavailableView(
                "Nothing to show yet",
                systemImage: "hourglass",
                description: Text("This park has not posted any waits.")
            )
        } else {
            ForEach(rows) { attraction in
                RideRow(attraction: attraction, store: store) { openRide = attraction }
            }
        }
    }
}

/// Today's hours for a park and how busy it is.
struct ParkHoursHeader: View {
    @Environment(HubModel.self) private var hub
    let schedule: ParkSchedule?
    let pulse: ParkPulse

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            VStack(alignment: .leading, spacing: 8) {
                FlowLayout(spacing: 10) {
                    ForEach(pills(at: timeline.date), id: \.text) { pill in
                        Pill(text: pill.text, symbol: pill.symbol, color: pill.color)
                    }
                }
                if let note = extrasNote(at: timeline.date) {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(.subdued)
                }
            }
        }
    }

    private struct PillContent {
        let text: String
        let symbol: String
        let color: Color
    }

    private func pills(at now: Date) -> [PillContent] {
        var pills: [PillContent] = []
        if let schedule {
            if let hours = schedule.currentOperatingHours(at: now) {
                let isOpen = schedule.isOpen(at: now)
                let range = "\(clock(hours.opens, schedule)) to \(clock(hours.closes, schedule))"
                pills.append(PillContent(
                    text: isOpen ? "Open \(range)" : "Closed now · \(range)",
                    symbol: "clock.fill",
                    color: isOpen ? Color(PaletteColor.mint) : .gray
                ))
            } else {
                pills.append(PillContent(text: "No hours posted today", symbol: "clock.fill", color: .gray))
            }
        }
        if let average = pulse.averageWait {
            pills.append(PillContent(text: "Average wait \(average) min", symbol: "person.3.fill", color: Color(PaletteColor.sky)))
        }
        if pulse.ridesDown > 0 {
            pills.append(PillContent(text: "\(pulse.ridesDown) down", symbol: "exclamationmark.triangle.fill", color: Color(PaletteColor.tangerine)))
        }
        return pills
    }

    /// Early entry and ticketed events, in the park's own time.
    private func extrasNote(at now: Date) -> String? {
        guard let schedule else { return nil }
        let extras = schedule.extras(on: schedule.currentOperatingHours(at: now)?.day ?? schedule.parkDay(at: now))
        guard !extras.isEmpty else { return nil }
        return extras
            .map { "\($0.label ?? "Special hours") \(clock($0.opens, schedule)) to \(clock($0.closes, schedule))" }
            .joined(separator: "  ·  ")
    }

    private func clock(_ date: Date, _ schedule: ParkSchedule) -> String {
        ClockText.time(date, style: hub.settings.timeStyle, in: schedule.timeZone)
    }
}
