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

    /// "Rain likely 3:00 PM to 5:00 PM", or nil when the park's forecast has not arrived.
    static func rain(_ plan: Briefing.ParkPlan, hasForecast: Bool, style: TimeStyle) -> String? {
        guard hasForecast else { return nil }
        guard let window = plan.rain.first else { return "No rain expected" }
        let clock = { (date: Date) in ClockText.time(date, style: style, in: plan.timeZone) }
        return "Rain likely \(clock(window.start)) to \(clock(window.end))"
    }

    /// Everything above in one line, with the next parade or fireworks.
    static func summary(_ plan: Briefing.ParkPlan, now: Date, hasForecast: Bool, style: TimeStyle) -> String {
        var parts = [hours(plan, now: now, style: style)]
        if let rain = rain(plan, hasForecast: hasForecast, style: style) {
            parts.append(rain)
        }
        if let show = plan.headliners.first {
            parts.append("\(show.name) \(ClockText.time(show.time, style: style, in: plan.timeZone))")
        }
        return parts.joined(separator: "  ·  ")
    }
}

// MARK: Banner

/// The park day across the top of the home board. Tapping it opens the day's plan.
struct ParkDayBanner: View {
    @Environment(HubModel.self) private var hub
    let store: ParksStore
    let featured: FeaturedParkDay
    let onTap: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let plan = store.plan(for: featured, at: timeline.date)
            Button(action: onTap) {
                HStack(spacing: 16) {
                    Image(systemName: featured.isTomorrow ? "moon.stars.fill" : "sparkles")
                        .font(.system(size: 28, weight: .bold))
                        .frame(width: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ParkDayText.title(featured))
                            .font(.title3.weight(.bold))
                            .lineLimit(1)
                        Text(ParkDayText.summary(plan, now: timeline.date, hasForecast: hasForecast, style: hub.settings.timeStyle))
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .opacity(0.95)
                    }
                    Spacer(minLength: 8)
                    Text(featured.isTomorrow ? "Preview" : "Plan")
                        .font(.headline)
                    Image(systemName: "chevron.right")
                        .font(.headline)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .background(
                    LinearGradient(colors: [Color(PaletteColor.grape), Color(PaletteColor.orchid)], startPoint: .leading, endPoint: .trailing),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                )
                .shadow(color: Color(PaletteColor.grape).opacity(0.35), radius: 14, y: 6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Park day: \(ParkDayText.title(featured)) Opens the plan for the day.")
        }
    }

    private var hasForecast: Bool {
        store.parkWeather[featured.parkDay.park.id] != nil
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
        let plan = store.plan(for: featured, at: now)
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
        // Evening parties and other ticketed events.
        let extras = store.schedules[park.id]?.extras(on: featured.parkDay.day) ?? []
        for extra in extras where extra != plan.earlyEntry {
            pills.append(PillContent(
                text: "\(extra.label ?? "Special hours") \(clock(extra.opens)) to \(clock(extra.closes))",
                symbol: "ticket.fill",
                color: Color(PaletteColor.grape)
            ))
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                ForEach(pills, id: \.text) { Pill(text: $0.text, symbol: $0.symbol, color: $0.color) }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(pills, id: \.text) { Pill(text: $0.text, symbol: $0.symbol, color: $0.color) }
            }
        }
    }

    // MARK: Weather

    private func weather(_ plan: Briefing.ParkPlan, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Weather at \(shortName)", systemImage: "cloud.sun.fill")
                .font(.title3.weight(.bold))
            if let report = store.parkWeather[park.id] {
                Text(rainSentence(plan))
                    .font(.headline)
                    .foregroundStyle(plan.rain.isEmpty ? AnyShapeStyle(.primary) : AnyShapeStyle(Color(PaletteColor.sky)))
                let hours = parkHours(report, plan: plan, now: now)
                if !hours.isEmpty {
                    ScrollView(.horizontal) {
                        HourStrip(hours: hours, timeZone: report.timeZone)
                            .frame(width: CGFloat(hours.count) * 76)
                    }
                    .scrollIndicators(.hidden)
                }
                if let day = report.daily.first(where: { $0.day == featured.parkDay.day }) {
                    TipList(tips: WeatherAdvice.tips(for: day))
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

    private func rainSentence(_ plan: Briefing.ParkPlan) -> String {
        guard !plan.rain.isEmpty else { return "No rain expected while the park is open." }
        let windows = plan.rain.prefix(2).map { "\(clock($0.start)) to \(clock($0.end)) (\($0.peakChance)%)" }
        return "Rain likely " + windows.joined(separator: " and ") + "."
    }

    // MARK: Shows

    private func shows(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Parades and shows", systemImage: "sparkles")
                .font(.title3.weight(.bold))
            if featured.isTomorrow {
                Text("Show times are posted on the day.")
                    .foregroundStyle(.subdued)
            } else {
                let all = store.headliners(in: park.id, on: featured.parkDay.day)
                let closes = store.schedules[park.id]?.operatingHours(on: featured.parkDay.day)?.closes
                // Shows after closing time belong to separately ticketed events, such as a holiday party.
                let during = ShowSchedule.grouped(all.filter { show in closes.map { show.time < $0 } ?? true })
                let after = ShowSchedule.grouped(all.filter { show in closes.map { show.time >= $0 } ?? false })
                if during.isEmpty {
                    Text("No parades or evening shows are listed during park hours today.")
                        .foregroundStyle(.subdued)
                }
                ForEach(during, id: \.self) { show in
                    showRow(show, now: now)
                }
                if !after.isEmpty {
                    Text("After regular park hours")
                        .font(.headline)
                        .foregroundStyle(.subdued)
                        .padding(.top, 8)
                    ForEach(after, id: \.self) { show in
                        showRow(show, now: now)
                    }
                }
            }
        }
    }

    /// A show's name, with every time it plays. Shows that have finished for the day fade.
    private func showRow(_ show: ShowTimes, now: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(show.name)
                .font(.title3.weight(.semibold))
            Spacer(minLength: 12)
            Text(show.times.map { clock($0) }.joined(separator: ", "))
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(.subdued)
                .multilineTextAlignment(.trailing)
        }
        .opacity(show.times.allSatisfy { $0 < now } ? 0.45 : 1)
    }

    // MARK: Rides

    private var rides: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Your rides", systemImage: "star.fill")
                .font(.title3.weight(.bold))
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
