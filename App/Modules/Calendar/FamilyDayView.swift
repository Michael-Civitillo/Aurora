import AuroraCore
import SwiftUI

/// One day with a column per person, so it is clear from across the room who is where:
/// each person's name on top, their all-day events beneath it, then their timed events
/// on an hour grid. Events from calendars nobody owns, such as a shared family calendar,
/// get a column of their own.
struct FamilyDayView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let day: LocalDay
    let columns: [FamilyColumn]
    let now: Date
    let onSelect: (AgendaEvent) -> Void

    private var isCompact: Bool { sizeClass == .compact }
    /// The hours down the side.
    private var gutter: CGFloat { isCompact ? 50 : 70 }
    private var spacing: CGFloat { isCompact ? 8 : 12 }
    /// Below this, columns scroll sideways rather than getting any narrower. A family of
    /// four fits an upright iPad, and a phone shows two people and the edge of a third.
    private var narrowest: CGFloat { isCompact ? 124 : 150 }

    var body: some View {
        GeometryReader { proxy in
            let count = CGFloat(max(columns.count, 1))
            let fitted = (proxy.size.width - gutter - spacing * count) / count
            let width = max(fitted, narrowest)
            if fitted < narrowest {
                ScrollView(.horizontal) {
                    content(columnWidth: width)
                        .frame(height: proxy.size.height)
                }
                .scrollIndicators(.hidden)
            } else {
                content(columnWidth: width)
            }
        }
        // The hours and the columns are as wide as they are.
        .capsTextSize()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("family-day")
    }

    private var isToday: Bool {
        day == LocalDay(now, in: .current)
    }

    private func content(columnWidth: CGFloat) -> some View {
        let placed = columns.map { FamilyDay.place($0.timed, on: day, timeZone: .current) }
        let hours = FamilyDay.hourRange(for: placed.flatMap { $0 })
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom, spacing: spacing) {
                Color.clear.frame(width: gutter, height: 1)
                ForEach(columns) { column in
                    header(column)
                        .frame(width: columnWidth, alignment: .leading)
                }
            }
            if columns.contains(where: { !$0.allDay.isEmpty }) {
                HStack(alignment: .top, spacing: spacing) {
                    Text("All day")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.subdued)
                        .frame(width: gutter, alignment: .trailing)
                        .padding(.top, 6)
                    ForEach(columns) { column in
                        VStack(spacing: 6) {
                            ForEach(column.allDay) { event in
                                Button {
                                    onSelect(event)
                                } label: {
                                    EventChip(event: event, timeStyle: hub.settings.timeStyle, showsTime: false, titleLines: isCompact ? 2 : 1)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(width: columnWidth, alignment: .top)
                    }
                }
            }
            GeometryReader { area in
                // The day fits without scrolling when there is room, with an hour never
                // shorter than a comfortable touch target. When there isn't, a whole number
                // of hours shows, so that the first one's label isn't cut in half.
                let room = max(area.size.height - 16, 52)
                let shown = min(CGFloat(hours.count), (room / 52).rounded(.down))
                let hourHeight = room / shown
                ScrollViewReader { scroller in
                    ScrollView(.vertical) {
                        grid(hours: hours, placed: placed, columnWidth: columnWidth, hourHeight: hourHeight)
                            .padding(.vertical, 8)
                    }
                    .scrollIndicators(.hidden)
                    .onAppear {
                        guard isToday else { return }
                        let hour = NightSchedule.minuteOfDay(for: now, in: .current) / 60
                        // After the first layout, so the rows to scroll to have their places.
                        DispatchQueue.main.async {
                            scroller.scrollTo(min(max(hour - 1, hours.lowerBound), hours.upperBound - 1), anchor: .top)
                        }
                    }
                }
            }
        }
    }

    // MARK: Header

    private func header(_ column: FamilyColumn) -> some View {
        HStack(spacing: isCompact ? 8 : 10) {
            MemberAvatar(
                emoji: column.member?.emoji ?? "🏠",
                photoID: column.member?.photoID,
                color: column.member?.color ?? .sunshine,
                size: isCompact ? 38 : 46,
                emojiFont: isCompact ? .title3 : .title2,
                name: column.member?.name
            )
            VStack(alignment: .leading, spacing: 0) {
                Text(column.member.map { $0.name.isEmpty ? "Someone" : $0.name } ?? "Everyone")
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                Text(summary(column))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.subdued)
                    .lineLimit(1)
            }
            .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }

    /// "Free day", "3 things", or "Next: Soccer at 3:30 PM".
    private func summary(_ column: FamilyColumn) -> String {
        if column.isEmpty {
            return "Free day"
        }
        if isToday, let next = column.timed.first(where: { $0.start > now }) {
            return "Next: \(ClockText.time(next.start, style: hub.settings.timeStyle))"
        }
        let count = column.allDay.count + column.timed.count
        return count == 1 ? "1 thing" : "\(count) things"
    }

    // MARK: Grid

    private func grid(hours: Range<Int>, placed: [[PlacedEvent]], columnWidth: CGFloat, hourHeight: CGFloat) -> some View {
        let height = CGFloat(hours.count) * hourHeight
        let y = { (hour: Double) in CGFloat(hour - Double(hours.lowerBound)) * hourHeight }
        return HStack(alignment: .top, spacing: spacing) {
            // A row per hour, labelled just under its line. The rows are what the grid
            // scrolls to, so they sit in their real places rather than being offset.
            VStack(spacing: 0) {
                ForEach(Array(hours), id: \.self) { hour in
                    Text(hourLabel(hour))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.subdued)
                        .padding(.top, 4)
                        .frame(width: gutter, height: hourHeight, alignment: .topTrailing)
                        .id(hour)
                }
            }
            .frame(width: gutter, height: height, alignment: .top)

            ForEach(Array(columns.enumerated()), id: \.element.id) { index, _ in
                ZStack(alignment: .topLeading) {
                    ForEach(Array(hours), id: \.self) { hour in
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(height: 1)
                            .offset(y: y(Double(hour)))
                    }
                    ForEach(placed[index]) { item in
                        let laneWidth = columnWidth / CGFloat(item.laneCount)
                        let blockHeight = max(CGFloat(item.endHour - item.startHour) * hourHeight - 3, 26)
                        Button {
                            onSelect(item.event)
                        } label: {
                            FamilyEventBlock(
                                event: item.event,
                                day: day,
                                isOver: item.event.end <= now,
                                height: blockHeight,
                                isNarrow: isCompact,
                                timeStyle: hub.settings.timeStyle
                            )
                        }
                        .buttonStyle(.plain)
                        .frame(width: max(laneWidth - 4, 20), height: blockHeight)
                        .offset(x: CGFloat(item.lane) * laneWidth, y: y(item.startHour) + 1)
                    }
                }
                .frame(width: columnWidth, height: height, alignment: .topLeading)
            }
        }
        // Behind the events: drawn over the name of what is on now, it would look as though
        // that had been crossed out.
        .background(alignment: .topLeading) {
            if isToday {
                let hour = Double(NightSchedule.minuteOfDay(for: now, in: .current)) / 60
                if hours.contains(Int(hour)) {
                    nowLine
                        .offset(y: y(hour) - 5)
                }
            }
        }
    }

    /// A line at the current time, across every column with nothing on.
    private var nowLine: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: gutter - 5)
            Circle()
                .fill(Color(PaletteColor.coral))
                .frame(width: 10, height: 10)
            Rectangle()
                .fill(Color(PaletteColor.coral))
                .frame(height: 2)
        }
        .frame(height: 10)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The wall-clock hour, as events and the now line use, even on a day the clocks change.
    private func hourLabel(_ hour: Int) -> String {
        ClockText.hour(Date(timeIntervalSince1970: Double(hour) * 3600), style: hub.settings.timeStyle, in: .gmt)
    }
}

/// A timed event on the family grid, in its owner's color.
private struct FamilyEventBlock: View {
    let event: AgendaEvent
    /// The day on display, which an event running over several days may only cover in part.
    let day: LocalDay
    let isOver: Bool
    /// How tall the block stands on the grid, by how long the event is.
    let height: CGFloat
    /// On a phone, where a block is too narrow for most names on one line. The name has both
    /// lines there, and the hours beside the grid say when, unless the event is a long one.
    let isNarrow: Bool
    let timeStyle: TimeStyle

    var body: some View {
        let showsTime = height >= (isNarrow ? 76 : 47)
        VStack(alignment: .leading, spacing: 2) {
            Text(event.title)
                .font(isNarrow ? .subheadline.weight(.semibold) : .headline)
                .lineLimit(showsTime || isNarrow ? 2 : 1)
                // A little smaller rather than cut short: a block is as tall as its hours.
                .minimumScaleFactor(0.75)
            if showsTime {
                Text(when)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .opacity(0.9)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        // An event that began before the hours on screen keeps its name in view, at the top
        // of what shows of it, rather than leaving a block of color with nothing on it.
        .visualEffect { [height] label, proxy in
            let hidden = -proxy.frame(in: .scrollView(axis: .vertical)).minY
            return label.offset(y: min(max(hidden, 0), max(height - proxy.size.height, 0)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(event.color), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .foregroundStyle(event.color.prefersDarkText ? Color.black.opacity(0.85) : Color.white)
        .opacity(isOver ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }

    /// "3:30 PM to 4:30 PM", or on a narrow block only when it starts.
    private var when: String {
        guard isNarrow, Agenda.part(of: event, on: day, timeZone: .current) == .whole else {
            return event.times(on: day, style: timeStyle)
        }
        return ClockText.time(event.start, style: timeStyle)
    }
}
