import AuroraCore
import SwiftUI
import UIKit

// MARK: Event row and chip

/// One event on a list: color bar, title, time, and whose it is.
struct EventRow: View {
    @Environment(HubModel.self) private var hub
    let event: AgendaEvent
    let member: FamilyMember?
    let now: Date
    var isCompact = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Capsule()
                .fill(Color(event.color))
                .frame(width: 6, height: isCompact ? 38 : 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(isCompact ? .headline : .title3.weight(.semibold))
                    .lineLimit(2)
                Text(timeText)
                    .font(.subheadline)
                    .foregroundStyle(.subdued)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if isHappeningNow {
                Pill(text: "Now", color: Color(PaletteColor.mint))
            }
            if let member {
                Text(member.emoji)
                    .font(.title3)
                    .frame(width: 38, height: 38)
                    .background(Color(member.color), in: Circle())
                    .accessibilityLabel(member.name)
            }
        }
        .opacity(isOver ? 0.45 : 1)
        .contentShape(Rectangle())
    }

    private var isHappeningNow: Bool {
        !event.isAllDay && event.start <= now && now < event.end
    }

    private var isOver: Bool {
        !event.isAllDay && event.end <= now
    }

    private var timeText: String {
        var text = event.isAllDay
            ? "All day"
            : "\(ClockText.time(event.start, style: hub.settings.timeStyle)) to \(ClockText.time(event.end, style: hub.settings.timeStyle))"
        if let location = event.location, !location.isEmpty {
            text += "  ·  \(location)"
        }
        return text
    }
}

/// A compact event block for the week and month grids.
struct EventChip: View {
    let event: AgendaEvent
    let timeStyle: TimeStyle
    var showsTime = true

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(event.title)
                .font(.caption.weight(.semibold))
                .lineLimit(showsTime ? 2 : 1)
            if showsTime, !event.isAllDay {
                Text(ClockText.time(event.start, style: timeStyle))
                    .font(.caption2)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(event.color), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .foregroundStyle(event.color.prefersDarkText ? Color.black.opacity(0.85) : Color.white)
    }
}

// MARK: Tile

/// Today and the next few days.
struct CalendarTile: View {
    @Environment(HubModel.self) private var hub
    let store: CalendarStore

    var body: some View {
        Group {
            if store.service.access == .granted {
                TimelineView(.everyMinute) { timeline in
                    agenda(now: timeline.date)
                }
            } else {
                CalendarAccessView(service: store.service, isCompact: true)
            }
        }
        .onChange(of: hub.settings.calendar) { store.reload() }
        .onChange(of: hub.settings.family) { store.reload() }
    }

    private func agenda(now: Date) -> some View {
        let today = LocalDay(now, in: .current)
        let days = store.days(from: today, count: hub.settings.calendar.daysOnBoard)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(days) { day in
                    // Tomorrow stays on the board while the parks' crowds are shown, so a
                    // glance says whether it is a good day to go.
                    if day.day == today || !day.events.isEmpty
                        || (day.day == today.adding(days: 1) && hub.parkCrowds(on: day.day, today: today) != nil) {
                        daySection(day, today: today, now: now)
                    }
                }
            }
            .padding(.bottom, 20)
        }
        .fadesBottomEdge()
        .scrollIndicators(.hidden)
    }

    private func daySection(_ day: AgendaDay, today: LocalDay, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(DayText.title(for: day.day, today: today))
                    .font(.headline)
                    .foregroundStyle(day.day == today ? AnyShapeStyle(PaletteColor.coral.ink) : AnyShapeStyle(.subdued))
                Spacer(minLength: 0)
                if let crowds = hub.parkCrowds(on: day.day, today: today) {
                    CrowdPill(crowds: crowds)
                }
            }
            if day.events.isEmpty {
                Text("Nothing planned. Enjoy the free day!")
                    .font(.subheadline)
                    .foregroundStyle(.subdued)
            }
            ForEach(day.events) { event in
                EventRow(event: event, member: store.member(for: event), now: now, isCompact: true)
            }
        }
    }
}

// MARK: Full screen

extension CalendarView {
    var title: String {
        switch self {
        case .family: "Family"
        case .week: "Week"
        case .month: "Month"
        case .agenda: "Agenda"
        }
    }
}

struct CalendarDetailView: View {
    @Environment(HubModel.self) private var hub
    let store: CalendarStore
    /// A day inside the week or month on display.
    @State private var visibleDay = LocalDay.today
    /// The day picked on the month grid.
    @State private var selectedDay = LocalDay.today
    @State private var editor: EditorRequest?

    private var firstWeekday: Int { Calendar.current.firstWeekday }

    /// The view chosen last, kept in settings so the hub opens the calendar the same way.
    private var mode: CalendarView {
        hub.settings.calendar.view
    }

    var body: some View {
        Group {
            if store.service.access == .granted {
                TimelineView(.everyMinute) { timeline in
                    VStack(spacing: 16) {
                        pager
                        switch mode {
                        case .family: familyView(now: timeline.date)
                        case .week: weekView(now: timeline.date)
                        case .month: monthView(now: timeline.date)
                        case .agenda: agendaView(now: timeline.date)
                        }
                    }
                    .padding(24)
                }
            } else {
                CalendarAccessView(service: store.service)
                    .padding(28)
                    .hubCard()
                    .padding(24)
                    .frame(maxWidth: 640, maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: hub.binding(\.calendar.view)) {
                    ForEach(CalendarView.allCases, id: \.self) { view in
                        Text(view.title).tag(view)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 420)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Today") {
                    visibleDay = .today
                    selectedDay = .today
                }
                Button {
                    editor = .new(on: mode == .month ? selectedDay : mode == .family ? visibleDay : .today)
                } label: {
                    Label("Add event", systemImage: "plus")
                }
                .disabled(store.service.access != .granted || hub.isDemo)
            }
        }
        .eventEditor($editor, service: store.service)
        .onChange(of: visibleDay) { store.focus(on: visibleDay) }
        .onAppear { store.reload() }
    }

    // MARK: Paging

    private var pager: some View {
        HStack(spacing: 14) {
            Button {
                step(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.title3.weight(.bold))
                    .frame(width: 48, height: 48)
                    .background(.regularMaterial, in: Circle())
            }
            .accessibilityLabel("Earlier")
            Text(pagerTitle)
                .font(.title.weight(.bold))
                .frame(minWidth: 280)
            Button {
                step(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.title3.weight(.bold))
                    .frame(width: 48, height: 48)
                    .background(.regularMaterial, in: Circle())
            }
            .accessibilityLabel("Later")
            Spacer()
        }
        .buttonStyle(.plain)
    }

    private var pagerTitle: String {
        switch mode {
        case .family:
            return "\(DayText.title(for: visibleDay, today: .today)), \(DayText.monthDay(visibleDay))"
        case .month:
            return DayText.monthYear(visibleDay)
        case .week, .agenda:
            let start = mode == .week ? MonthGrid.startOfWeek(containing: visibleDay, firstWeekday: firstWeekday) : visibleDay
            let end = start.adding(days: mode == .week ? 6 : 29)
            return "\(DayText.monthDay(start)) to \(DayText.monthDay(end))"
        }
    }

    private func step(_ direction: Int) {
        switch mode {
        case .family: visibleDay = visibleDay.adding(days: direction)
        case .week: visibleDay = visibleDay.adding(days: 7 * direction)
        case .month:
            visibleDay = visibleDay.firstOfMonth(adding: direction)
            selectedDay = visibleDay
        case .agenda: visibleDay = visibleDay.adding(days: 30 * direction)
        }
    }

    // MARK: Family

    /// The day in focus, with a column per person.
    private func familyView(now: Date) -> some View {
        let day = store.days(from: visibleDay, count: 1).first ?? AgendaDay(day: visibleDay, events: [])
        return VStack(alignment: .leading, spacing: 12) {
            if hub.settings.family.isEmpty {
                Text("Add your family in Settings, under Family, and link their calendars to give each person a column.")
                    .font(.subheadline)
                    .foregroundStyle(.subdued)
            }
            FamilyDayView(day: day.day, columns: FamilyDay.columns(for: day, family: hub.settings.family), now: now) { event in
                edit(event)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .hubCard()
    }

    // MARK: Week

    private func weekView(now: Date) -> some View {
        let today = LocalDay(now, in: .current)
        let start = MonthGrid.startOfWeek(containing: visibleDay, firstWeekday: firstWeekday)
        let days = store.days(from: start, count: 7)
        return HStack(alignment: .top, spacing: 10) {
            ForEach(days) { day in
                VStack(spacing: 10) {
                    dayHeading(day.day, isToday: day.day == today)
                    if let crowds = hub.parkCrowds(on: day.day, today: today) {
                        CrowdBadge(level: crowds.overall)
                    }
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(day.events) { event in
                                Button {
                                    edit(event)
                                } label: {
                                    EventChip(event: event, timeStyle: hub.settings.timeStyle)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .hubCard(cornerRadius: 20)
            }
        }
    }

    private func dayHeading(_ day: LocalDay, isToday: Bool) -> some View {
        VStack(spacing: 4) {
            Text(DayText.weekday(day, abbreviated: true).uppercased())
                .font(.caption.weight(.bold))
                .foregroundStyle(.subdued)
            Text("\(day.day)")
                .font(.title2.weight(.heavy))
                .foregroundStyle(isToday ? Color.white : Color.primary)
                .frame(width: 44, height: 44)
                .background(isToday ? Color(PaletteColor.coral) : Color.clear, in: Circle())
        }
    }

    // MARK: Month

    private func monthView(now: Date) -> some View {
        let today = LocalDay(now, in: .current)
        let grid = MonthGrid(containing: visibleDay, firstWeekday: firstWeekday)
        let days = store.days(from: grid.firstDay, count: grid.dayCount)
        let eventsByDay = Dictionary(uniqueKeysWithValues: days.map { ($0.day, $0.events) })
        return HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(grid.weeks.first ?? [], id: \.self) { day in
                        Text(DayText.weekday(day, abbreviated: true).uppercased())
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.subdued)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(grid.weeks, id: \.self) { week in
                    HStack(spacing: 6) {
                        ForEach(week, id: \.self) { day in
                            MonthCell(
                                day: day,
                                events: eventsByDay[day] ?? [],
                                isInMonth: grid.isInMonth(day),
                                isToday: day == today,
                                isSelected: day == selectedDay,
                                timeStyle: hub.settings.timeStyle,
                                crowd: hub.parkCrowds(on: day, today: today)?.overall
                            )
                            .onTapGesture { selectedDay = day }
                        }
                    }
                }
            }
            .padding(14)
            .hubCard(cornerRadius: 24)

            VStack(alignment: .leading, spacing: 12) {
                Text(DayText.long(selectedDay))
                    .font(.title3.weight(.bold))
                let events = eventsByDay[selectedDay] ?? []
                if events.isEmpty {
                    Text("Nothing planned.")
                        .foregroundStyle(.subdued)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(events) { event in
                            Button {
                                edit(event)
                            } label: {
                                EventRow(event: event, member: store.member(for: event), now: now, isCompact: true)
                            }
                            .buttonStyle(.plain)
                        }
                        if let crowds = hub.parkCrowds(on: selectedDay, today: today) {
                            CrowdDayList(crowds: crowds)
                                .padding(.top, events.isEmpty ? 0 : 8)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            .padding(20)
            .frame(width: 330)
            .frame(maxHeight: .infinity, alignment: .top)
            .hubCard(cornerRadius: 24)
        }
    }

    // MARK: Agenda

    private func agendaView(now: Date) -> some View {
        let today = LocalDay(now, in: .current)
        let days = store.days(from: visibleDay, count: 30).filter { !$0.events.isEmpty }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if days.isEmpty {
                    ContentUnavailableView(
                        "Nothing planned",
                        systemImage: "calendar",
                        description: Text("No events in these 30 days.")
                    )
                }
                ForEach(days) { day in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Text("\(DayText.title(for: day.day, today: today)), \(DayText.monthDay(day.day))")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(day.day == today ? PaletteColor.coral.ink : Color.primary)
                            if let crowds = hub.parkCrowds(on: day.day, today: today) {
                                CrowdPill(crowds: crowds)
                            }
                        }
                        ForEach(day.events) { event in
                            Button {
                                edit(event)
                            } label: {
                                EventRow(event: event, member: store.member(for: event), now: now)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hubCard()
        }
    }

    private func edit(_ event: AgendaEvent) {
        guard let source = store.sourceEvent(for: event) else { return }
        editor = .edit(source)
    }
}

/// One day on the month grid.
struct MonthCell: View {
    let day: LocalDay
    let events: [AgendaEvent]
    let isInMonth: Bool
    let isToday: Bool
    let isSelected: Bool
    let timeStyle: TimeStyle
    /// The parks' expected crowds, when they are shown on the calendar.
    var crowd: CrowdLevel?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text("\(day.day)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isToday ? Color.white : Color.primary)
                    .frame(width: 28, height: 28)
                    .background(isToday ? Color(PaletteColor.coral) : Color.clear, in: Circle())
                Spacer(minLength: 0)
                if let crowd {
                    CrowdDot(level: crowd)
                }
            }
            ForEach(events.prefix(2)) { event in
                EventChip(event: event, timeStyle: timeStyle, showsTime: false)
            }
            if events.count > 2 {
                Text("+\(events.count - 2) more")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.subdued)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            isSelected ? Color(PaletteColor.grape).opacity(0.22) : Color.primary.opacity(0.05),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .opacity(isInMonth ? 1 : 0.4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: Settings

/// Choose which calendars appear and how many days the tile lists.
struct CalendarSettingsView: View {
    @Environment(HubModel.self) private var hub
    let store: CalendarStore

    var body: some View {
        Form {
            if store.service.access == .granted {
                Section {
                    CalendarToggleList(
                        calendars: store.service.calendars,
                        isOn: isShown,
                        note: { store.dedicatedCalendarIDs[$0.id] }
                    )
                } header: {
                    Text("Calendars to show")
                } footer: {
                    Text("Missing a calendar? Add its account in the iPad's Settings under Calendar. For shared Google calendars, also tick them at calendar.google.com/calendar/syncselect. Calendars used for Meals or Countdowns show on those tiles instead.")
                }

                Section("Home board") {
                    Stepper(
                        "Show \(hub.settings.calendar.daysOnBoard) days",
                        value: hub.binding(\.calendar.daysOnBoard),
                        in: 1...7
                    )
                }
            } else {
                Section {
                    CalendarAccessView(service: store.service, isCompact: true)
                        .padding(.vertical, 6)
                }
            }
        }
        .navigationTitle("Calendar")
        .onAppear {
            store.service.refreshAccess()
            store.service.changed()
        }
    }

    private func isShown(_ calendar: CalendarInfo) -> Binding<Bool> {
        Binding(
            get: { !hub.settings.calendar.hiddenCalendarIDs.contains(calendar.id) },
            set: { isShown in
                hub.update { settings in
                    if isShown {
                        settings.calendar.hiddenCalendarIDs.remove(calendar.id)
                    } else {
                        settings.calendar.hiddenCalendarIDs.insert(calendar.id)
                    }
                }
                store.reload()
            }
        )
    }
}
