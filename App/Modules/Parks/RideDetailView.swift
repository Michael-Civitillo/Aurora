import AuroraCore
import Charts
import SwiftUI

/// One ride up close: its wait now, today's predicted waits by the hour, and the best
/// time to go. Predictions come from the feed for some parks (Disney's, so far).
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
        let today = todaysForecast(ride, now: now, zone: zone, closing: closing)
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 18) {
                    WaitBadge(attraction: ride, thresholds: hub.settings.parks.thresholds)
                        .scaleEffect(1.35)
                        .frame(width: 96, height: 76)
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
                        Text(suggestionText(suggestion, zone: zone))
                            .font(.title3.weight(.semibold))
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(Color(PaletteColor.mint))
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Predicted waits today")
                        .font(.title3.weight(.bold))
                    if today.isEmpty {
                        Text(ride.forecast.isEmpty
                            ? "This park doesn't publish predicted waits."
                            : "No more predictions for today.")
                            .foregroundStyle(.subdued)
                    } else {
                        ForecastChart(points: today, now: now, zone: zone, best: suggestion, thresholds: hub.settings.parks.thresholds)
                            .frame(height: 260)
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .hubCard()

                if !extras(ride, zone: zone).isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(extras(ride, zone: zone), id: \.self) { line in
                            Text(line)
                                .font(.body.weight(.medium))
                        }
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hubCard()
                }

                Text("Predictions are unofficial and come from ThemeParks.wiki.")
                    .font(.footnote)
                    .foregroundStyle(.subdued)
            }
            .padding(24)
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

    private func suggestionText(_ point: WaitForecastPoint, zone: TimeZone) -> String {
        let time = ClockText.time(point.time, style: hub.settings.timeStyle, in: zone)
        return point.waitMinutes == 0
            ? "Best time today: around \(time), with no wait predicted."
            : "Best time today: around \(time), about \(point.waitMinutes) minutes."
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
                            .foregroundStyle(Color(PaletteColor.sunshine))
                    }
                }
            }
            RuleMark(x: .value("Now", now))
                .foregroundStyle(.white.opacity(0.8))
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                .annotation(position: .top, alignment: .leading) {
                    Text("Now")
                        .font(.caption.weight(.bold))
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
        .environment(\.timeZone, zone)
        .accessibilityLabel("Predicted waits by hour")
    }
}
