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
        CrowdForecast.overall(entries.map(\.estimate)) ?? .moderate
    }
}

/// One park's estimates across the days of the crowd calendar.
struct ParkCrowdRow: Identifiable {
    let park: FollowedPark
    let estimates: [CrowdEstimate]

    var id: String { park.id }
}

extension CrowdLevel {
    var palette: PaletteColor {
        switch self {
        case .quiet: .mint
        case .moderate: .sunshine
        case .busy: .tangerine
        case .veryBusy: .coral
        }
    }

    var color: Color {
        Color(palette)
    }

    /// Whether text and symbols on a square of this color should be dark.
    var usesDarkContent: Bool {
        palette.rgb.prefersDarkText
    }

    /// Fewer people means more room: one figure when quiet, three when very busy.
    var symbol: String {
        switch self {
        case .quiet: "figure.walk"
        case .moderate: "person.2.fill"
        case .busy, .veryBusy: "person.3.fill"
        }
    }
}

// MARK: Calendar marks

/// The parks' crowds on a calendar day: "Parks busy".
struct CrowdPill: View {
    let crowds: ParkCrowds

    var body: some View {
        let level = crowds.overall
        Pill(text: "Parks \(level.label.lowercased())", symbol: level.symbol, color: level.color)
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
                .minimumScaleFactor(0.8)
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

/// Each park's crowd on one day, with the main reason, for the month view's day panel and
/// the park day plan.
struct CrowdDayList: View {
    let crowds: ParkCrowds

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                            .lineLimit(1)
                        if let reason = entry.estimate.reasons.first {
                            Text(reason)
                                .font(.caption)
                                .foregroundStyle(.subdued)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 6)
                    Text(entry.estimate.level.label)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.ink(entry.estimate.level.color))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: Crowd calendar

/// The next two weeks at every followed park, a square of color per day. Tapping a
/// square says why.
struct CrowdCalendarView: View {
    @Environment(HubModel.self) private var hub
    let store: ParksStore
    let now: Date
    @State private var picked: CrowdEstimate?

    private static let dayCount = 14
    private static let cellWidth: CGFloat = 66

    var body: some View {
        let today = LocalDay(now, in: .current)
        let days = (0..<Self.dayCount).map { today.adding(days: $0) }
        let rows = store.crowdCalendar(days: days)
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Expected crowds", symbol: "person.3.fill")
                Text("Aurora's estimate from each park's hours and party nights, Disney's Lightning Lane prices, holidays, school breaks and the day of the week. Tap a day to see why.")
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
                                .font(.headline)
                                .lineLimit(2)
                                .frame(width: 150, alignment: .leading)
                            ForEach(row.estimates, id: \.day) { estimate in
                                cell(estimate, park: row.park)
                            }
                        }
                    }
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.hidden)
            Text("Days past about three weeks are from the time of year alone, until the parks publish their hours and prices.")
                .font(.footnote)
                .foregroundStyle(.subdued)
        }
    }

    private var legend: some View {
        HStack(spacing: 8) {
            ForEach(CrowdLevel.allCases, id: \.self) { level in
                CrowdBadge(level: level)
            }
        }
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
        .frame(width: Self.cellWidth)
    }

    private func cell(_ estimate: CrowdEstimate, park: FollowedPark) -> some View {
        let level = estimate.level
        return Button {
            picked = estimate
        } label: {
            VStack(spacing: 3) {
                Image(systemName: level.symbol)
                    .font(.subheadline.weight(.bold))
                Text(level == .veryBusy ? "Very" : level.label)
                    .font(.caption2.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(level.usesDarkContent ? Color.black.opacity(0.75) : Color.white)
            .frame(width: Self.cellWidth, height: 54)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(level.color.opacity(estimate.usesSchedule ? 1 : 0.55))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(ParkDayFinder.shortName(park.name)), \(DayText.long(estimate.day)): \(level.label)")
        .popover(isPresented: Binding(
            get: { picked == estimate },
            set: { if !$0 { picked = nil } }
        )) {
            CrowdReasons(estimate: estimate, parkName: park.name)
                .hubAppearance(hub.theme)
        }
    }
}

/// Why a day at a park looks the way it does.
struct CrowdReasons: View {
    let estimate: CrowdEstimate
    let parkName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ParkDayFinder.shortName(parkName))
                    .font(.headline)
                Text(DayText.long(estimate.day))
                    .font(.subheadline)
                    .foregroundStyle(.subdued)
            }
            Label(estimate.level.label, systemImage: estimate.level.symbol)
                .font(.title3.weight(.bold))
                .foregroundStyle(.ink(estimate.level.color))
            if estimate.reasons.isEmpty {
                Text("An ordinary day for the time of year.")
                    .font(.subheadline)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(estimate.reasons, id: \.self) { reason in
                        Label(reason, systemImage: "circle.fill")
                            .labelStyle(BulletLabelStyle())
                            .font(.subheadline)
                    }
                }
            }
            if !estimate.usesSchedule {
                Text("The park hasn't published this day's hours yet.")
                    .font(.footnote)
                    .foregroundStyle(.subdued)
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
