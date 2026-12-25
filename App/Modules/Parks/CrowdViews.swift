import AuroraCore
import SwiftUI

/// Expected crowds at the family's parks on one day.
struct ParkCrowds {
    struct Entry: Identifiable {
        let park: FollowedPark
        let estimate: CrowdEstimate

        var id: String { park.id }
    }

    let day: LocalDay
    let entries: [Entry]

    /// The parks taken together, for a chip on the calendar.
    var overall: CrowdLevel {
        CrowdForecast.overall(entries.map(\.estimate)) ?? .quiet
    }

    /// Whether any of the levels came from Queue-Times, which is then credited.
    var usesQueueTimes: Bool {
        entries.contains { $0.estimate.isFromQueueTimes }
    }
}

/// One park's crowds across the days of the crowd calendar.
struct ParkCrowdRow: Identifiable {
    let park: FollowedPark
    let estimates: [CrowdEstimate]

    var id: String { park.id }
}

extension CrowdLevel {
    var palette: PaletteColor {
        switch self {
        case .veryQuiet: .mint
        case .quiet: .lime
        case .busy: .tangerine
        case .veryBusy: .coral
        }
    }

    var color: Color {
        Color(palette)
    }

    /// Whether text and symbols on a square of this color should be dark, judged on the
    /// color as drawn: laid at `opacity` over a card of a dark or light theme.
    func usesDarkContent(opacity: Double, isDark: Bool) -> Bool {
        let card = isDark ? CardSurface.dark : CardSurface.light
        let fill = card.mixed(with: palette.rgb, amount: opacity)
        // Dark content is black at 0.75 opacity.
        return fill.mixed(with: .black, amount: 0.75).contrast(with: fill) > RGBColor.white.contrast(with: fill)
    }

    /// More people as it gets busier: one walking figure when very quiet, a crowd when
    /// very busy.
    var symbol: String {
        switch self {
        case .veryQuiet: "figure.walk"
        case .quiet: "person.2.fill"
        case .busy: "person.3.fill"
        case .veryBusy: "person.3.sequence.fill"
        }
    }
}

extension CrowdEstimate {
    /// "Busy, 65%" from Queue-Times, or the level alone for Aurora's own estimate.
    var summary: String {
        isFromQueueTimes ? "\(level.label), \(score)%" : level.label
    }
}

/// "Crowd levels from Queue-Times.com", linking to the site, wherever its levels show.
struct QueueTimesCredit: View {
    var page: URL = QueueTimes.siteURL

    var body: some View {
        Link(destination: page) {
            // One text, so that it wraps as a sentence does.
            Text("Crowd levels from \(Text("Queue-Times.com").fontWeight(.semibold).underline())")
                .multilineTextAlignment(.leading)
        }
        .font(.footnote)
        .foregroundStyle(.subdued)
        .accessibilityLabel("Crowd levels from Queue-Times.com. Opens the site.")
    }
}

extension HubModel {
    /// Whether any of these days' crowd levels on the calendar came from Queue-Times, so
    /// the screen showing them credits it.
    func crowdsUseQueueTimes(on days: [LocalDay], today: LocalDay) -> Bool {
        days.contains { parkCrowds(on: $0, today: today)?.usesQueueTimes == true }
    }
}

// MARK: Calendar marks

/// The parks' crowds on a calendar day: "Parks busy".
struct CrowdPill: View {
    let crowds: ParkCrowds

    var body: some View {
        let level = crowds.overall
        Pill(text: "Parks \(level.label.lowercased())", symbol: level.symbol, color: level.color)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Expected crowds at the parks: \(level.label)")
    }
}

/// A smaller mark for narrow places, such as a column of the week.
struct CrowdBadge: View {
    let level: CrowdLevel

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: level.symbol)
            Text(level.label)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .font(.caption2.weight(.bold))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(level.color.opacity(0.2), in: Capsule())
        .foregroundStyle(.ink(level.color))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Expected crowds at the parks: \(level.label)")
    }
}

/// A dot for the month grid.
struct CrowdDot: View {
    let level: CrowdLevel

    var body: some View {
        Circle()
            .fill(level.color)
            .frame(width: 10, height: 10)
            .overlay {
                Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1)
            }
            .accessibilityLabel("Expected crowds at the parks: \(level.label)")
    }
}

/// Each park's crowd on one day, for the month view's day panel. The month grid credits
/// Queue-Times for every day it shows, this one included.
struct CrowdDayList: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let crowds: ParkCrowds

    var body: some View {
        // At the accessibility text sizes a park's name needs the whole line, so its level
        // goes beneath, with as many lines as they take.
        let isStacked = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: isStacked ? 16 : 10) {
            Label("Expected crowds", systemImage: crowds.overall.symbol)
                .font(.headline)
            ForEach(crowds.entries) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle()
                        .fill(entry.estimate.level.color)
                        .frame(width: 11, height: 11)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ParkDayFinder.shortName(entry.park.name))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(isStacked ? nil : 1)
                            .minimumScaleFactor(0.7)
                        if isStacked {
                            level(entry.estimate)
                        }
                        if let reason = entry.estimate.reasons.first {
                            Text(reason)
                                .font(.caption)
                                .foregroundStyle(.subdued)
                                .lineLimit(isStacked ? nil : 1)
                        }
                    }
                    if !isStacked {
                        Spacer(minLength: 6)
                        level(entry.estimate)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func level(_ estimate: CrowdEstimate) -> some View {
        Text(estimate.summary)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.ink(estimate.level.color))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

// MARK: Crowd calendar

/// The next two weeks at every followed park, a square of color per day with Queue-Times'
/// crowd level. Tapping a square says more.
struct CrowdCalendarView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    let store: ParksStore
    let now: Date
    @State private var picked: CrowdEstimate?

    private static let dayCount = 14

    private var isCompact: Bool { sizeClass == .compact }

    private var cellWidth: CGFloat { isCompact ? 54 : 66 }

    var body: some View {
        let today = LocalDay(now, in: .current)
        let days = (0..<Self.dayCount).map { today.adding(days: $0) }
        let rows = store.crowdCalendar(days: days)
        let usesEstimates = rows.contains { $0.estimates.contains { !$0.isFromQueueTimes } }
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Expected crowds", symbol: "person.3.fill")
                Text("How full each park should be, from 0% on the quietest day Queue-Times has measured there to 100% on the busiest. Queue-Times predicts each day from past waits, opening hours and the weather. Tap a day for more.")
                    .font(.subheadline)
                    .foregroundStyle(.subdued)
                legend
            }
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        Color.clear
                            .frame(width: 1, height: 1)
                        ForEach(days, id: \.self) { day in
                            dayHeader(day, today: today)
                        }
                    }
                    ForEach(rows) { row in
                        GridRow {
                            Text(ParkDayFinder.shortName(row.park.name))
                                .font(isCompact ? .subheadline.weight(.semibold) : .headline)
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                                .frame(width: isCompact ? 92 : 150, alignment: .leading)
                            ForEach(row.estimates, id: \.day) { estimate in
                                cell(estimate, park: row.park)
                            }
                        }
                    }
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.hidden)
            // The squares stay the size they are. Tapping one says the same in full-size text.
            .capsTextSize()
            VStack(alignment: .leading, spacing: 6) {
                if let problem = store.queueTimesProblem {
                    Label(problem, systemImage: "wifi.exclamationmark")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.subdued)
                }
                if usesEstimates {
                    Text("Paler squares are Aurora's own estimate, for days Queue-Times hasn't covered yet.")
                        .font(.footnote)
                        .foregroundStyle(.subdued)
                }
                QueueTimesCredit()
            }
        }
    }

    /// The key to the colors. VoiceOver reads it once as a key, not as four forecasts.
    private var legend: some View {
        FlowLayout(spacing: 8) {
            ForEach(CrowdLevel.allCases, id: \.self) { level in
                CrowdBadge(level: level)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Crowd levels, quietest to busiest: " + CrowdLevel.allCases.map(\.label).joined(separator: ", "))
    }

    private func dayHeader(_ day: LocalDay, today: LocalDay) -> some View {
        VStack(spacing: 2) {
            Text(day == today ? "Today" : DayText.weekday(day, abbreviated: true))
                .font(.caption.weight(.bold))
                .foregroundStyle(day == today ? AnyShapeStyle(PaletteColor.grape.ink) : AnyShapeStyle(.subdued))
            Text("\(day.day)")
                .font(.headline)
                .monospacedDigit()
        }
        .frame(width: cellWidth)
    }

    private func cell(_ estimate: CrowdEstimate, park: FollowedPark) -> some View {
        let level = estimate.level
        // Aurora's own estimates are paler, so their content is picked for the paler color.
        let opacity = estimate.isFromQueueTimes ? 1.0 : 0.5
        let isDarkContent = level.usesDarkContent(opacity: opacity, isDark: colorScheme == .dark)
        return Button {
            picked = estimate
        } label: {
            VStack(spacing: 3) {
                Image(systemName: level.symbol)
                    .font(.subheadline.weight(.bold))
                Text(estimate.isFromQueueTimes ? "\(estimate.score)%" : level.label)
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    // "Very busy" in the largest text these squares take.
                    .minimumScaleFactor(0.45)
                    .padding(.horizontal, 2)
            }
            .foregroundStyle(isDarkContent ? Color.black.opacity(0.75) : Color.white)
            .frame(width: cellWidth, height: 54)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(level.color.opacity(opacity))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(ParkDayFinder.shortName(park.name)), \(DayText.long(estimate.day)): \(estimate.summary)")
        .popover(isPresented: Binding(
            get: { picked == estimate },
            set: { if !$0 { picked = nil } }
        )) {
            CrowdReasons(
                estimate: estimate,
                parkName: park.name,
                // The month of the day tapped, which may be next month.
                queueTimesPage: store.queueTimesNumber(for: park).map {
                    QueueTimes.calendarURL(park: $0, year: estimate.day.year, month: estimate.day.month)
                }
            )
            .hubAppearance(hub.theme)
            .dynamicTypeSize(typeSize)
            // A phone would otherwise show these few lines on a sheet the height of the screen.
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// More about a day at a park: Queue-Times' level, or why Aurora estimates what it does.
struct CrowdReasons: View {
    let estimate: CrowdEstimate
    let parkName: String
    let queueTimesPage: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ParkDayFinder.shortName(parkName))
                    .font(.headline)
                Text(DayText.long(estimate.day))
                    .font(.subheadline)
                    .foregroundStyle(.subdued)
            }
            Label(estimate.summary, systemImage: estimate.level.symbol)
                .font(.title3.weight(.bold))
                .foregroundStyle(.ink(estimate.level.color))
            switch estimate.source {
            case .queueTimes(let isForecast):
                Text(isForecast
                    ? "Queue-Times predicts this from past waits, opening hours and the weather."
                    : "Queue-Times measured this from the day's posted waits.")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                if let queueTimesPage {
                    Link("See the month on Queue-Times.com", destination: queueTimesPage)
                        .font(.subheadline.weight(.semibold))
                }
            case .aurora:
                Text("Queue-Times hasn't covered this day yet, so this is Aurora's own estimate.")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(estimate.reasons, id: \.self) { reason in
                        Label(reason, systemImage: "circle.fill")
                            .labelStyle(BulletLabelStyle())
                            .font(.subheadline)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 320, alignment: .leading)
    }
}

/// A small dot before each line of a list.
private struct BulletLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon
                .font(.system(size: 6))
                .foregroundStyle(.subdued)
            configuration.title
        }
    }
}
