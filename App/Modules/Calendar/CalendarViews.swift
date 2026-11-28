import AuroraCore
import SwiftUI
import UIKit

// MARK: Event row and chip

extension AgendaEvent {
    /// "3:00 PM to 5:00 PM" for a timed event listed under `day`. One that runs over several
    /// days reads "3:00 PM to Sun 5:00 PM" on its first day, "Until 5:00 PM" on its last,
    /// and "All day" in between.
    func times(on day: LocalDay, style: TimeStyle) -> String {
        let startText = ClockText.time(start, style: style)
        let endText = ClockText.time(end, style: style)
        switch Agenda.part(of: self, on: day, timeZone: .current) {
        case .whole:
            return "\(startText) to \(endText)"
        case .starts:
            return "\(startText) to \(DayText.weekday(LocalDay(end, in: .current), abbreviated: true)) \(endText)"
        case .ends:
            return "Until \(endText)"
        case .continues:
            return "All day"
        }
    }
}

/// One event on a list: color bar, title, time, and whose it is.
struct EventRow: View {
    @Environment(HubModel.self) private var hub
    let event: AgendaEvent
    /// The day the event is listed under.
    let day: LocalDay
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
        var text = event.isAllDay ? "All day" : event.times(on: day, style: hub.settings.timeStyle)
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
    /// The day the chip sits on, so a longer event's later days don't repeat its start time.
    var day: LocalDay?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(event.title)
                .font(.caption.weight(.semibold))
                .lineLimit(showsTime ? 2 : 1)
            if showsTime, !event.isAllDay {
                Text(timeText)
                    .font(.caption2)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(event.color), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .foregroundStyle(event.color.prefersDarkText ? Color.black.opacity(0.85) : Color.white)
    }

    private var timeText: String {
        guard let day else { return ClockText.time(event.start, style: timeStyle) }
        return switch Agenda.part(of: event, on: day, timeZone: .current) {
        case .whole, .starts: ClockText.time(event.start, style: timeStyle)
        case .ends: "Until \(ClockText.time(event.end, style: timeStyle))"
        case .continues: "All day"
        }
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
    }

    private func agenda(now: Date) -> some View {
        let today = LocalDay(now, in: .current)
        // Tomorrow stays on the board while the parks' crowds are shown, so a glance says
        // whether it is a good day to go.
        let days = store.days(from: today, count: hub.settings.calendar.daysOnBoard).filter { day in
            day.day == today || !day.events.isEmpty
                || (day.day == today.adding(days: 1) && hub.parkCrowds(on: day.day, today: today) != nil)
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(days) { day in
                    daySection(day, today: today, now: now)
                }
                if hub.crowdsUseQueueTimes(on: days.map(\.day), today: today) {
                    QueueTimesCredit()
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
                EventRow(event: event, day: day.day, member: store.member(for: event), now: now, isCompact: true)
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
    @Environment(\.horizontalSizeClass) private var sizeClass
    let store: CalendarStore
    /// A day inside the week or month on display.
    @State private var visibleDay = LocalDay.today
    /// The day picked on the month grid.
    @State private var selectedDay = LocalDay.today
    @State private var editor: EditorRequest?

    private var firstWeekday: Int { Calendar.current.firstWeekday }

    /// A phone, or a narrow window on an iPad.
    private var isCompact: Bool { sizeClass == .compact }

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
                        case .week:
                            if isCompact {
                                compactWeekView(now: timeline.date)
                            } else {
                                weekView(now: timeline.date)
                            }
                        case .month: monthView(now: timeline.date)
                        case .agenda: agendaView(now: timeline.date)
                        }
                    }
                    .adaptivePadding(24)
                }
            } else {
                CalendarAccessView(service: store.service)
                    .adaptivePadding(28)
                    .hubCard()
                    .adaptivePadding(24)
                    .frame(maxWidth: 640, maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                // Four segments don't fit a phone's title bar, so there it is a menu.
                if isCompact {
                    viewPicker
                        .pickerStyle(.menu)
                } else {
                    viewPicker
                        .pickerStyle(.segmented)
                        .frame(width: 420)
                }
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
        .onChange(of: mode) {
            if mode == .month { keepSelectionInMonth() }
        }
        .onAppear {
            // The screen opens on today, so the months around it are read afresh.
            store.clearFocus()
            store.focus(on: visibleDay)
        }
        .onDisappear { store.clearFocus() }
    }

    /// Moves the day picked on the month grid into the month on display, after paging in
    /// another view, so the panel and the Add button use a day that can be seen.
    private func keepSelectionInMonth() {
        let grid = MonthGrid(containing: visibleDay, firstWeekday: firstWeekday)
        guard !grid.weeks.joined().contains(selectedDay) else { return }
        selectedDay = grid.isInMonth(.today) ? .today : visibleDay
    }

    private var viewPicker: some View {
        Picker("View", selection: hub.binding(\.calendar.view)) {
            ForEach(CalendarView.allCases, id: \.self) { view in
                Text(view.title).tag(view)
            }
        }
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
                .font(isCompact ? Font.title3.weight(.bold) : Font.title.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(minWidth: isCompact ? 0 : 280)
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
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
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
                                        EventChip(event: event, timeStyle: hub.settings.timeStyle, day: day.day)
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
            if hub.crowdsUseQueueTimes(on: days.map(\.day), today: today) {
                QueueTimesCredit()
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
        return Group {
            if isCompact {
                // On a phone, the month sits above the chosen day, and the two scroll together.
                ScrollView {
                    VStack(spacing: 16) {
                        monthGrid(grid, eventsByDay: eventsByDay, today: today)
                        dayPanel(eventsByDay: eventsByDay, today: today, now: now)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .scrollIndicators(.hidden)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    monthGrid(grid, eventsByDay: eventsByDay, today: today)
                    dayPanel(eventsByDay: eventsByDay, today: today, now: now)
                        .frame(width: 330)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            }
        }
    }

    private func monthGrid(_ grid: MonthGrid, eventsByDay: [LocalDay: [AgendaEvent]], today: LocalDay) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: isCompact ? 2 : 6) {
                ForEach(grid.weeks.first ?? [], id: \.self) { day in
                    Text(DayText.weekday(day, abbreviated: true).uppercased())
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.subdued)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(grid.weeks, id: \.self) { week in
                HStack(spacing: isCompact ? 2 : 6) {
                    ForEach(week, id: \.self) { day in
                        MonthCell(
                            day: day,
                            events: eventsByDay[day] ?? [],
                            isInMonth: grid.isInMonth(day),
                            isToday: day == today,
                            isSelected: day == selectedDay,
                            timeStyle: hub.settings.timeStyle,
                            crowd: hub.parkCrowds(on: day, today: today)?.overall,
                            isCompact: isCompact
                        )
                        .onTapGesture { selectedDay = day }
                    }
                }
            }
            // Covers the day panel too, since the day picked is always on the grid.
            if hub.crowdsUseQueueTimes(on: Array(grid.weeks.joined()), today: today) {
                QueueTimesCredit()
                    .padding(.top, 4)
            }
        }
        .padding(isCompact ? 8 : 14)
        .hubCard(cornerRadius: 24)
    }

    private func dayPanel(eventsByDay: [LocalDay: [AgendaEvent]], today: LocalDay, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(DayText.long(selectedDay))
                .font(.title3.weight(.bold))
            let events = eventsByDay[selectedDay] ?? []
            if events.isEmpty {
                Text("Nothing planned.")
                    .foregroundStyle(.subdued)
            }
            // On a phone the whole screen scrolls; on an iPad, the panel scrolls by itself.
            let list = VStack(alignment: .leading, spacing: 12) {
                ForEach(events) { event in
                    Button {
                        edit(event)
                    } label: {
                        EventRow(event: event, day: selectedDay, member: store.member(for: event), now: now, isCompact: true)
                    }
                    .buttonStyle(.plain)
                }
                if let crowds = hub.parkCrowds(on: selectedDay, today: today) {
                    CrowdDayList(crowds: crowds)
                        .padding(.top, events.isEmpty ? 0 : 8)
                }
            }
            if isCompact {
                list
            } else {
                ScrollView {
                    list
                }
                .scrollIndicators(.hidden)
            }
        }
        .adaptivePadding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard(cornerRadius: 24)
    }

    // MARK: Week on a phone

    /// The week as a list of days, for a screen too narrow for seven columns.
    private func compactWeekView(now: Date) -> some View {
        let today = LocalDay(now, in: .current)
        let start = MonthGrid.startOfWeek(containing: visibleDay, firstWeekday: firstWeekday)
        let days = store.days(from: start, count: 7)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(days) { day in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Text("\(DayText.title(for: day.day, today: today)), \(DayText.monthDay(day.day))")
                                .font(.headline)
                                .foregroundStyle(day.day == today ? AnyShapeStyle(PaletteColor.coral.ink) : AnyShapeStyle(.primary))
                            Spacer(minLength: 0)
                            if let crowds = hub.parkCrowds(on: day.day, today: today) {
                                CrowdBadge(level: crowds.overall)
                            }
                        }
                        if day.events.isEmpty {
                            Text("Nothing planned.")
                                .font(.subheadline)
                                .foregroundStyle(.subdued)
                        }
                        ForEach(day.events) { event in
                            Button {
                                edit(event)
                            } label: {
                                EventRow(event: event, day: day.day, member: store.member(for: event), now: now, isCompact: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hubCard(cornerRadius: 20)
                }
                if hub.crowdsUseQueueTimes(on: days.map(\.day), today: today) {
                    QueueTimesCredit()
                }
            }
        }
        .scrollIndicators(.hidden)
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
                                EventRow(event: event, day: day.day, member: store.member(for: event), now: now)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if hub.crowdsUseQueueTimes(on: days.map(\.day), today: today) {
                    QueueTimesCredit()
                }
            }
            .adaptivePadding(24)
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
    /// On a phone, events show as dots, since a cell is too narrow for their names.
    var isCompact = false

    var body: some View {
        VStack(alignment: isCompact ? .center : .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text("\(day.day)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isToday ? Color.white : Color.primary)
                    .frame(width: 28, height: 28)
                    .background(isToday ? Color(PaletteColor.coral) : Color.clear, in: Circle())
                if !isCompact {
                    Spacer(minLength: 0)
                }
                if let crowd, !isCompact {
                    CrowdDot(level: crowd)
                }
            }
            if isCompact {
                // A dot per event, up to three, and the parks' crowd as a bar beneath.
                HStack(spacing: 3) {
                    ForEach(events.prefix(3)) { event in
                        Circle()
                            .fill(Color(event.color))
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(height: 6)
                if let crowd {
                    Capsule()
                        .fill(crowd.color)
                        .frame(width: 18, height: 4)
                        .accessibilityLabel("Expected crowds at the parks: \(crowd.label)")
                }
            } else {
                ForEach(events.prefix(2)) { event in
                    EventChip(event: event, timeStyle: timeStyle, showsTime: false)
                }
                if events.count > 2 {
                    Text("+\(events.count - 2) more")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.subdued)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(isCompact ? 3 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isCompact ? .top : .topLeading)
        .frame(height: isCompact ? 56 : nil)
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
                    Text("Missing a calendar? Add its account in the \(ThisDevice.name)'s Settings under Calendar. For shared Google calendars, also tick them at calendar.google.com/calendar/syncselect. Calendars used for Meals or Countdowns show on those tiles instead.")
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
                // HubModel.update reloads every tile that shows these events.
            }
        )
    }
}
