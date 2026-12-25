import AuroraCore
import SwiftUI

/// Short lines about a park day, for the banner and the plan.
enum ParkDayText {
    /// "Magic Kingdom day!" or "Tomorrow: Magic Kingdom"
    static func title(_ featured: FeaturedParkDay) -> String {
        let name = ParkDayFinder.shortName(featured.parkDay.park.name)
        return featured.isTomorrow ? "Tomorrow: \(name)" : "\(name) day!"
    }

    /// "Opens 8:00 AM, early entry 7:30 AM", "Open until 11:00 PM", or "Closed for the night".
    static func hours(_ plan: Briefing.ParkPlan, now: Date, style: TimeStyle) -> String {
        guard let hours = plan.hours else { return "No hours posted yet" }
        let clock = { (date: Date) in ClockText.time(date, style: style, in: plan.timeZone) }
        if plan.isTomorrow || now < hours.opens {
            let early = plan.earlyEntry.map { ", early entry \(clock($0.opens))" } ?? ""
            return "Opens \(clock(hours.opens))\(early)"
        }
        return now < hours.closes ? "Open until \(clock(hours.closes))" : "Closed for the night"
    }

    /// "Rain likely 3:00 PM to 5:00 PM", "Rain possible" when it isn't likely in any one hour,
    /// or "No rain expected". Nil without a forecast for the hours the park is open.
    static func rain(_ plan: Briefing.ParkPlan, style: TimeStyle) -> String? {
        if let window = plan.rain.first {
            let clock = { (date: Date) in ClockText.time(date, style: style, in: plan.timeZone) }
            return "Rain likely \(clock(window.start)) to \(clock(window.end))"
        }
        return plan.staysDry.map { $0 ? "No rain expected" : "Rain possible" }
    }

    /// "Busy day", from the crowd estimate.
    static func crowd(_ level: CrowdLevel) -> String {
        switch level {
        case .veryQuiet: "Very quiet day"
        case .quiet: "Quiet day"
        case .busy: "Busy day"
        case .veryBusy: "Very busy day"
        }
    }

    /// Everything above, with the crowds, the drive there and the next parade or fireworks,
    /// the ones that matter most first.
    static func facts(_ plan: Briefing.ParkPlan, now: Date, style: TimeStyle, withShow: Bool = true) -> [String] {
        var parts = [hours(plan, now: now, style: style)]
        if let crowd = plan.crowd {
            parts.append(Self.crowd(crowd))
        }
        if let drive = plan.drive, !plan.isTomorrow {
            parts.append("\(DriveText.duration(drive)) drive")
        }
        if let rain = rain(plan, style: style) {
            parts.append(rain)
        }
        if withShow, let show = plan.headliners.first {
            parts.append("\(show.name) \(ClockText.time(show.time, style: style, in: plan.timeZone))")
        }
        return parts
    }
}

// MARK: Banner

/// The park day across the top of the home board. Tapping it opens the day's plan.
struct ParkDayBanner: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let store: ParksStore
    let featured: FeaturedParkDay
    let onTap: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let isCompact = sizeClass == .compact
            let plan = hub.planWithDrive(store.plan(for: featured, at: timeline.date), to: featured.parkDay.park.id)
            // The day's plan names the shows. On a phone's notice a parade's full name would
            // take the room of everything else.
            let facts = ParkDayText.facts(plan, now: timeline.date, style: hub.settings.timeStyle, withShow: !isCompact)
            Button(action: onTap) {
                HStack(spacing: 16) {
                    Image(systemName: featured.isTomorrow ? "moon.stars.fill" : "sparkles")
                        .font(.system(size: 28, weight: .bold))
                        .frame(width: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ParkDayText.title(featured))
                            .font(.title3.weight(.bold))
                            .lineLimit(1)
                        Group {
                            if isCompact {
                                Text(FactLine.text(facts))
                                    .font(.footnote.weight(.medium))
                                    .lineLimit(3)
                            } else {
                                FactsThatFit(facts: facts)
                                    .font(.subheadline.weight(.medium))
                            }
                        }
                        .opacity(0.95)
                    }
                    Spacer(minLength: 8)
                    // On a phone the chevron says it all, leaving room for the summary.
                    if !isCompact {
                        Text(featured.isTomorrow ? "Preview" : "Plan")
                            .font(.headline)
                    }
                    Image(systemName: "chevron.right")
                        .font(.headline)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, isCompact ? 16 : 22)
                .noticeCard(
                    LinearGradient(colors: [Color(PaletteColor.grape), Color(PaletteColor.orchid)], startPoint: .leading, endPoint: .trailing),
                    glow: Color(PaletteColor.grape)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spokenSummary(facts))
            .accessibilityHint("Opens the plan for the day.")
        }
    }

    /// The title and the facts, whether or not the notice has room for them all, for VoiceOver.
    private func spokenSummary(_ facts: [String]) -> String {
        let title = ParkDayText.title(featured)
        return "Park day: \(title)\(title.hasSuffix("!") ? "" : ".") \(facts.joined(separator: ". "))."
    }
}

// MARK: Plan

/// A day at a park: its hours, the weather there hour by hour, the parades and
/// fireworks, and the family's rides with the best time to ride each.
struct ParkDayPlanView: View {
    @Environment(HubModel.self) private var hub
    let store: ParksStore
    let featured: FeaturedParkDay
    let onOpenRide: (LiveAttraction) -> Void

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            content(now: timeline.date)
        }
    }

    private var park: FollowedPark {
        featured.parkDay.park
    }

    private var shortName: String {
        ParkDayFinder.shortName(park.name)
    }

    /// The date, and the calendar event's own name when it says more than the heading.
    private var subtitle: String {
        let date = DayText.long(featured.parkDay.day)
        let title = EmojiTitle.split(featured.parkDay.eventTitle).title
        let isHeading = RideDirectory.normalize(title) == RideDirectory.normalize("\(shortName) day")
            || RideDirectory.normalize(title) == RideDirectory.normalize(shortName)
        return isHeading ? date : "\(date)  ·  \(title)"
    }

    private func content(now: Date) -> some View {
        let plan = hub.planWithDrive(store.plan(for: featured, at: now), to: park.id)
        return VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text(featured.isTomorrow ? "Tomorrow at \(shortName)" : "\(shortName) day")
                    .font(.largeTitle.weight(.heavy))
                Text(subtitle)
                    .font(.headline)
                    .foregroundStyle(.subdued)
                hoursPills(plan)
                    .padding(.top, 6)
            }
            Divider()
            weather(plan, now: now)
            Divider()
            shows(now: now)
            Divider()
            rides
        }
    }

    // MARK: Hours

    private struct PillContent {
        let text: String
        let symbol: String
        let color: Color
    }

    private func hoursPills(_ plan: Briefing.ParkPlan) -> some View {
        var pills: [PillContent] = []
        if let hours = plan.hours {
            pills.append(PillContent(text: "Open \(clock(hours.opens)) to \(clock(hours.closes))", symbol: "clock.fill", color: Color(PaletteColor.mint)))
        } else {
            pills.append(PillContent(text: "No hours posted yet", symbol: "clock.fill", color: .gray))
        }
        if let early = plan.earlyEntry {
            pills.append(PillContent(text: "Early entry \(clock(early.opens))", symbol: "sunrise.fill", color: Color(PaletteColor.tangerine)))
        }
        if let crowd = plan.crowd {
            pills.append(PillContent(text: ParkDayText.crowd(crowd), symbol: crowd.symbol, color: crowd.color))
        }
        if let drive = plan.drive, !plan.isTomorrow {
            pills.append(PillContent(text: "\(DriveText.duration(drive)) drive now", symbol: "car.fill", color: Color(PaletteColor.sky)))
        }
        // Evening parties and other ticketed events.
        let extras = store.schedules[park.id]?.extras(on: featured.parkDay.day) ?? []
        for extra in extras where extra != plan.earlyEntry {
            pills.append(PillContent(
                text: "\(extra.label ?? "Special hours") \(clock(extra.opens)) to \(clock(extra.closes))",
                symbol: "ticket.fill",
                color: Color(PaletteColor.grape)
            ))
        }
        return FlowLayout(spacing: 10) {
            ForEach(pills, id: \.text) { Pill(text: $0.text, symbol: $0.symbol, color: $0.color) }
        }
    }

    // MARK: Weather

    private func weather(_ plan: Briefing.ParkPlan, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Weather at \(shortName)", symbol: "cloud.sun.fill")
            if let report = store.parkWeather[park.id] {
                let hours = parkHours(report, plan: plan, now: now)
                if let rain = rainSentence(plan, hours: hours) {
                    Text(rain)
                        .font(.headline)
                        .foregroundStyle(plan.staysDry == true ? AnyShapeStyle(.primary) : AnyShapeStyle(PaletteColor.sky.ink))
                }
                if !hours.isEmpty {
                    ScrollView(.horizontal) {
                        HourStrip(hours: hours, timeZone: report.timeZone)
                            .frame(width: CGFloat(hours.count) * 76)
                    }
                    .scrollIndicators(.hidden)
                }
                if let day = report.daily.first(where: { $0.day == featured.parkDay.day }) {
                    // No umbrella for rain that comes while the park is closed.
                    let hasClosed = plan.hours.map { now >= $0.closes } ?? false
                    let staysDry = hasClosed || plan.staysDry == true
                    TipList(tips: featured.isTomorrow
                        ? WeatherAdvice.tips(for: day, staysDry: staysDry)
                        : WeatherAdvice.tips(for: report, at: now, staysDry: staysDry))
                }
            } else if store.parkWeatherFailed.contains(park.id) {
                Text("The forecast for the park isn't available right now. Aurora will try again soon.")
                    .foregroundStyle(.subdued)
            } else {
                Text("Getting the forecast for the park…")
                    .foregroundStyle(.subdued)
            }
        }
    }

    /// The forecast hours while the park is open, from now on.
    private func parkHours(_ report: WeatherReport, plan: Briefing.ParkPlan, now: Date) -> [HourlyWeather] {
        let dayStart = featured.parkDay.day.start(in: plan.timeZone)
        let opens = plan.hours?.opens ?? dayStart.addingTimeInterval(9 * 3600)
        let closes = plan.hours?.closes ?? dayStart.addingTimeInterval(22 * 3600)
        let from = max(opens, now)
        return report.hourly.filter { $0.time.addingTimeInterval(3600) > from && $0.time < closes }
    }

    /// What `hours`, the ones the park is open, have in store. Nil when the forecast doesn't
    /// reach them.
    private func rainSentence(_ plan: Briefing.ParkPlan, hours: [HourlyWeather]) -> String? {
        guard plan.rain.isEmpty else {
            let windows = plan.rain.prefix(2).map { "\(clock($0.start)) to \(clock($0.end)) (\($0.peakChance)%)" }
            return "Rain likely " + windows.joined(separator: " and ") + "."
        }
        guard let staysDry = plan.staysDry else { return nil }
        guard !staysDry else { return "No rain expected while the park is open." }
        let chance = hours.compactMap(\.precipitationChance).max() ?? 0
        return chance > 0
            ? "Rain possible while the park is open, with up to a \(chance)% chance."
            : "Rain possible while the park is open."
    }

    // MARK: Shows

    private func shows(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Parades and fireworks", symbol: "sparkles")
            if featured.isTomorrow {
                Text("Show times are posted on the day.")
                    .foregroundStyle(.subdued)
            } else {
                ShowLineupView(
                    lineup: store.lineup(for: park.id, on: featured.parkDay.day, at: now),
                    timeZone: store.parkTimeZone(park.id),
                    now: now,
                    ticketedTitle: store.ticketedTitle(for: park.id, on: featured.parkDay.day, at: now),
                    isLoaded: store.live[park.destinationID] != nil,
                    problem: store.problem
                )
            }
        }
    }

    // MARK: Rides

    private var rides: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Your rides", symbol: "star.fill")
            if featured.isTomorrow {
                Text("Waits and the best times to ride show here on the day.")
                    .foregroundStyle(.subdued)
            } else {
                let starred = store.favorites.filter { $0.parkID == park.id }
                if starred.isEmpty {
                    Text("Star rides in \(shortName) to see them here, with the best time to ride each one.")
                        .foregroundStyle(.subdued)
                }
                ForEach(starred) { ride in
                    RideRow(attraction: ride, store: store) { onOpenRide(ride) }
                }
            }
        }
    }

    private func clock(_ date: Date) -> String {
        ClockText.time(date, style: hub.settings.timeStyle, in: store.schedules[park.id]?.timeZone ?? .current)
    }
}
