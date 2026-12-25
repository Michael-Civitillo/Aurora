import AuroraCore
import Charts
import SwiftUI

/// One ride up close: its wait now, today's predicted waits by the hour, its typical
/// waits, and the best time to go. Predictions come from the feed for some parks
/// (Disney's, so far); typical waits are learned on this iPad, for every park.
struct RideDetailView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.dismiss) private var dismiss
    let rideID: String
    let store: ParksStore

    var body: some View {
        NavigationStack {
            Group {
                if let ride = store.attraction(id: rideID) {
                    TimelineView(.everyMinute) { timeline in
                        content(ride, now: timeline.date)
                    }
                } else {
                    ContentUnavailableView("This ride is no longer in the feed", systemImage: "questionmark.circle")
                }
            }
            .navigationTitle(store.attraction(id: rideID)?.name ?? "Ride")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .skyBarButton()
                }
                if let ride = store.attraction(id: rideID) {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            store.toggleFavorite(ride)
                        } label: {
                            Label(
                                store.isFavorite(ride) ? "Remove from favorites" : "Add to favorites",
                                systemImage: store.isFavorite(ride) ? "star.fill" : "star"
                            )
                        }
                        // A starred ride's star is the gold it is in the lists.
                        .tint(store.isFavorite(ride) ? Color.star : Color.primary)
                    }
                }
            }
            .background(AuroraBackground(theme: hub.theme))
        }
    }

    private func content(_ ride: LiveAttraction, now: Date) -> some View {
        let zone = store.timeZone(for: ride)
        let closing = store.closing(for: ride, at: now)
        let suggestion = store.suggestion(for: ride, at: now)
        let isLearned = store.forecast(for: ride, at: now).isLearned
        let today = todaysForecast(ride, now: now, zone: zone, closing: closing)
        let typical = store.typicalWaits(for: ride, at: now)
        let isWeekend = WaitHistory.isWeekend(LocalDay(now, in: zone))
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                BadgeRow(spacing: 20) {
                    WaitBadge(attraction: ride, thresholds: hub.settings.parks.thresholds, size: .hero)
                } words: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(headline(ride))
                            .font(.title2.weight(.bold))
                        if let park = store.parkName(for: ride) {
                            Text(park)
                                .font(.headline)
                                .foregroundStyle(.subdued)
                        }
                    }
                }

                if let suggestion {
                    Label {
                        Text(suggestionText(suggestion, zone: zone, isLearned: isLearned))
                            .font(.title3.weight(.semibold))
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(PaletteColor.mint.ink)
                    }
                }

                WaitAlertCard(ride: ride, store: store, now: now)

                if !ride.forecast.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Predicted waits today")
                            .font(.title3.weight(.bold))
                        if today.isEmpty {
                            Text("No more predictions for today.")
                                .foregroundStyle(.subdued)
                        } else {
                            ForecastChart(points: today, now: now, zone: zone, best: suggestion, thresholds: hub.settings.parks.thresholds)
                                .frame(height: 260)
                        }
                    }
                    .adaptivePadding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hubCard()
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text(isWeekend ? "Typical waits at weekends" : "Typical waits on weekdays")
                        .font(.title3.weight(.bold))
                    if typical.isEmpty {
                        Text(learningNote(ride))
                            .foregroundStyle(.subdued)
                    } else {
                        ForecastChart(points: typical, now: now, zone: zone, best: isLearned ? suggestion : nil, thresholds: hub.settings.parks.thresholds)
                            .frame(height: 220)
                        Text(historyCaption(ride, isWeekend: isWeekend))
                            .font(.footnote)
                            .foregroundStyle(.subdued)
                    }
                }
                .adaptivePadding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .hubCard()

                if !extras(ride, zone: zone).isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(extras(ride, zone: zone), id: \.self) { line in
                            Text(line)
                                .font(.body.weight(.medium))
                        }
                    }
                    .adaptivePadding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hubCard()
                }

                Text("Predictions are unofficial and come from ThemeParks.wiki. Typical waits are learned on this \(ThisDevice.name).")
                    .font(.footnote)
                    .foregroundStyle(.subdued)
            }
            .adaptivePadding(24)
        }
    }

    /// The day's predictions, from the hour before now until closing.
    private func todaysForecast(_ ride: LiveAttraction, now: Date, zone: TimeZone, closing: Date?) -> [WaitForecastPoint] {
        let today = LocalDay(now, in: zone)
        return ride.forecast
            .filter { point in LocalDay(point.time, in: zone) == today && (closing.map { point.time < $0 } ?? true) }
            .sorted { $0.time < $1.time }
    }

    private func headline(_ ride: LiveAttraction) -> String {
        switch ride.status {
        case .operating: ride.standbyWait.map { $0 == 0 ? "No wait right now" : "\($0) minute wait" } ?? "Open"
        case .down: "Temporarily down"
        case .closed: "Closed right now"
        case .refurbishment: "Closed for refurbishment"
        case .unknown: "No status right now"
        }
    }

    private func suggestionText(_ point: WaitForecastPoint, zone: TimeZone, isLearned: Bool) -> String {
        let time = ClockText.time(point.time, style: hub.settings.timeStyle, in: zone)
        if isLearned {
            return "Usually shortest around \(time), about \(point.waitMinutes) minutes."
        }
        return point.waitMinutes == 0
            ? "Best time today: around \(time), with no wait predicted."
            : "Best time today: around \(time), about \(point.waitMinutes) minutes."
    }

    /// Why there is no typical-waits chart yet.
    private func learningNote(_ ride: LiveAttraction) -> String {
        let prefix = ride.forecast.isEmpty ? "This park doesn't publish predicted waits, so Aurora learns them by watching. " : ""
        guard hub.settings.parks.recordsHistory else {
            return prefix + "Learning typical waits is off. Turn it on in Settings, under Parks."
        }
        return prefix + "Aurora notes this ride's wait every 15 minutes while it's on screen. Typical waits show up here after a few days."
    }

    /// What the chart above rests on: this ride's own readings on this kind of day, not
    /// every day the history has.
    private func historyCaption(_ ride: LiveAttraction, isWeekend: Bool) -> String {
        if hub.isDemo {
            return "Sample waits for demo mode."
        }
        let record = store.history.rides[ride.id]
        let cells = (isWeekend ? record?.weekend : record?.weekday) ?? []
        let readings = cells.reduce(0) { $0 + $1.count }
        let kind = isWeekend ? "at weekends" : "on weekdays"
        return "Learned on this \(ThisDevice.name) from \(readings) \(readings == 1 ? "reading" : "readings") of this ride's wait \(kind)."
    }

    /// Single rider, return times, paid line-skipping, and show times.
    private func extras(_ ride: LiveAttraction, zone: TimeZone) -> [String] {
        let style = hub.settings.timeStyle
        var lines: [String] = []
        if let single = ride.singleRiderWait {
            lines.append("Single rider line: \(single) minutes")
        }
        if let window = ride.returnTime, window.state == .available, let start = window.start {
            let end = window.end.map { " to \(ClockText.time($0, style: style, in: zone))" } ?? ""
            lines.append("Free return time: \(ClockText.time(start, style: style, in: zone))\(end)")
        } else if ride.returnTime?.state == .temporarilyFull {
            lines.append("Return times are full for now")
        }
        if let paid = ride.paidReturnTime, paid.state == .available, let price = paid.formattedPrice {
            lines.append("Line skip available for \(price)")
        }
        let shows = ride.showtimes.filter { $0.start > Date() }.prefix(6)
        if !shows.isEmpty {
            lines.append("Show times: " + shows.map { ClockText.time($0.start, style: style, in: zone) }.joined(separator: ", "))
        }
        return lines
    }
}

/// Bars for each hour's predicted wait, colored like the wait badges, with a line at now.
private struct ForecastChart: View {
    @Environment(HubModel.self) private var hub
    let points: [WaitForecastPoint]
    let now: Date
    let zone: TimeZone
    let best: WaitForecastPoint?
    let thresholds: WaitBandThresholds

    var body: some View {
        Chart {
            ForEach(points, id: \.time) { point in
                BarMark(
                    x: .value("Hour", point.time, unit: .hour),
                    y: .value("Minutes", point.waitMinutes)
                )
                .foregroundStyle(thresholds.band(forMinutes: point.waitMinutes).color)
                .cornerRadius(6)
                .opacity(point.time < now.addingTimeInterval(-3600) ? 0.45 : 1)
                .annotation(position: .top) {
                    if point.time == best?.time {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(Color.star)
                    }
                }
            }
            // The line at now only when now is on the chart, so a late-night look at
            // typical waits does not stretch the hours out to the small hours.
            if let first = points.first?.time, let last = points.last?.time,
               now >= first.addingTimeInterval(-3600), now <= last.addingTimeInterval(3600) {
                RuleMark(x: .value("Now", now))
                    // White on a dark theme and black on a light one, where white can't be seen.
                    .foregroundStyle(Color.primary.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Now")
                            .font(.caption.weight(.bold))
                    }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 2)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(ClockText.hour(date, style: hub.settings.timeStyle, in: zone))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let minutes = value.as(Int.self) {
                        Text("\(minutes)")
                    }
                }
            }
        }
        // Room at each end, so the first and last hour labels are not cut off.
        .chartXScale(range: .plotDimension(startPadding: 8, endPadding: 24))
        // Room above, for "Now" and the star, which stand over the bars and would
        // otherwise run into the chart's title.
        .padding(.top, 16)
        // Its height is fixed, and bigger labels would take theirs from the bars.
        .capsTextSize()
        .environment(\.timeZone, zone)
        .accessibilityLabel("Waits by hour")
    }
}
