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
    /// "Now" goes under the words then.
    @Environment(\.stacksForText) private var isStacked
    let event: AgendaEvent
    /// The day the event is listed under.
    let day: LocalDay
    let member: FamilyMember?
    let now: Date
    var isCompact = false
    /// How many lines the time and place may take: one on a tile, which is short of room.
    var detailLines: Int? = 1

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Capsule()
                .fill(Color(event.color))
                .frame(width: 6, height: isCompact ? 38 : 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(isCompact ? .headline : .title3.weight(.semibold))
                    .lineLimit(isStacked ? nil : 2)
                Text(timeText)
                    .font(.subheadline)
                    .foregroundStyle(.subdued)
                    .lineLimit(detailLines)
                if isHappeningNow, isStacked {
                    nowPill
                        .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
            if isHappeningNow, !isStacked {
                nowPill
            }
            if let member {
                MemberAvatar(member, size: 38, emojiFont: .title3)
                    .accessibilityLabel(member.name)
            }
        }
        .opacity(isOver ? 0.45 : 1)
        .contentShape(Rectangle())
    }

    private var nowPill: some View {
        Pill(text: "Now", color: Color(PaletteColor.mint))
    }

    private var isHappeningNow: Bool {
        !event.isAllDay && event.start <= now && now < event.end
    }

    private var isOver: Bool {
        !event.isAllDay && event.end <= now
    }

    private var timeText: String {
        let time = event.isAllDay ? "All day" : event.times(on: day, style: hub.settings.timeStyle)
        let place = event.location.flatMap { $0.isEmpty ? nil : $0 }
        return FactLine.text([time, place].compactMap { $0 }, isStacked: isStacked)
    }
}

/// A compact event block for the week and month grids.
struct EventChip: View {
    let event: AgendaEvent
    let timeStyle: TimeStyle
    var showsTime = true
    /// The day the chip sits on, so a longer event's later days don't repeat its start time.
    var day: LocalDay?
    /// How many lines the title may take: three over a time, and one without, unless said
    /// otherwise.
    var titleLines: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(event.title)
                .font(.caption.weight(.semibold))
                .lineLimit(titleLines ?? (showsTime ? 3 : 1))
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
        return TileRows { isTight in
            VStack(alignment: .leading, spacing: isTight ? 14 : 16) {
                ForEach(days) { day in
                    daySection(day, today: today, now: now)
                }
                if hub.crowdsUseQueueTimes(on: days.map(\.day), today: today) {
                    QueueTimesCredit()
                }
            }
        }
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
    /// Whose events show: the people picked, or everyone when nobody is. Each time the
    /// screen opens it starts with everyone's, unless a person's avatar on the home board
    /// opened it.
    @State private var chosenFilter = CalendarFilter.all
    /// The person whose calendars are being linked from here.
    @State private var linking: FamilyMember?

    private var firstWeekday: Int { Calendar.current.firstWeekday }

    /// A phone, or a narrow window on an iPad.
    private var isCompact: Bool { sizeClass == .compact }

    /// The view chosen last, kept in settings so the hub opens the calendar the same way.
    private var mode: CalendarView {
        hub.settings.calendar.view
    }

    /// Whose events show. Anyone removed from the family since they were picked is let
    /// go, and so are the shared calendars once every calendar has an owner.
    private var filter: CalendarFilter {
        var kept = chosenFilter.keeping(hub.settings.family)
        if kept.includesShared, !hasSharedCalendars {
            kept.includesShared = false
        }
        return kept
    }

    /// The one person picked, when none of their calendars is on this device, so there
    /// is nothing of theirs to show until some are linked.
    private var personWithoutCalendars: FamilyMember? {
        let picked = filter
        guard picked.members.count == 1, !picked.includesShared,
              let member = hub.settings.family.first(where: { picked.members.contains($0.id) }) else { return nil }
        return member.calendarIDs.isDisjoint(with: store.service.calendars.map(\.id)) ? member : nil
    }

    var body: some View {
        Group {
            if store.service.access == .granted {
                TimelineView(.everyMinute) { timeline in
                    VStack(spacing: 16) {
                        pager
                            .capsTextSize()
                        if isCompact, showsPeople {
                            // A phone has no room for the family beside the date.
                            ScrollView(.horizontal) {
                                peopleChips
                            }
                            .scrollIndicators(.hidden)
                            .capsTextSize()
                        }
                        if let member = personWithoutCalendars {
                            linkPrompt(member)
                        } else {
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
                    Menu {
                        viewPicker
                    } label: {
                        HStack(spacing: 5) {
                            Text(mode.title)
                                .font(.subheadline.weight(.semibold))
                            // The title bar leaves out the mark a menu usually has.
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(Color.primary)
                        // Small enough that every view's name fits in the middle of the bar.
                        // One that doesn't is moved to the side.
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(.regularMaterial, in: Capsule())
                    }
                    .accessibilityLabel("View, \(mode.title)")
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
                .skyBarButton()
                Button {
                    editor = .new(on: mode == .month ? selectedDay : mode == .family ? visibleDay : .today)
                } label: {
                    Label("Add event", systemImage: "plus")
                }
                .disabled(store.service.access != .granted || hub.isDemo)
                .skyBarButton()
            }
        }
        .eventEditor($editor, service: store.service)
        .sheet(item: $linking) { member in
            FamilyMemberEditor(memberID: member.id)
                .environment(hub)
                .hubAppearance(hub.theme)
        }
        .onChange(of: visibleDay) { store.focus(on: visibleDay) }
        .onChange(of: mode) {
            if mode == .month { keepSelectionInMonth() }
        }
        .onAppear {
            // Opened from a person's avatar on the home board, the calendar shows only their events.
            if let id = hub.calendarFocus {
                chosenFilter = .member(id)
                hub.calendarFocus = nil
            }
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
            Spacer(minLength: 0)
            if !isCompact, showsPeople {
                // The family sits at the end of the row, and scrolls when the row is too short for it.
                ViewThatFits(in: .horizontal) {
                    peopleChips
                    ScrollView(.horizontal) {
                        peopleChips
                    }
                    .scrollIndicators(.hidden)
                }
                .layoutPriority(1)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: People

    /// The choice of person needs a family to choose from.
    private var showsPeople: Bool {
        !hub.settings.family.isEmpty
    }

    /// True when some calendars belong to people and others to nobody, such as a shared
    /// family calendar. Those get a chip of their own.
    private var hasSharedCalendars: Bool {
        let family = hub.settings.family
        let hidden = hub.settings.calendar.hiddenCalendarIDs.union(store.dedicatedCalendarIDs.keys)
        let shown = store.service.calendars.filter { !hidden.contains($0.id) }
        let owned = shown.filter { family.owner(ofCalendar: $0.id) != nil }
        return !owned.isEmpty && owned.count < shown.count
    }

    /// Everyone, then each person, then the calendars nobody owns. A tap picks a person
    /// and another lets them go, so the calendar can show one person or a few, such as
    /// both children. With nobody picked, everyone shows.
    private var peopleChips: some View {
        let picked = filter
        return HStack(spacing: 8) {
            PersonChip(title: "All", symbol: "person.3.fill", color: .grape, isSelected: picked.isAll) {
                chosenFilter = .all
            }
            ForEach(hub.settings.family) { member in
                PersonChip(title: member.name.isEmpty ? "Someone" : member.name, emoji: member.emoji, photoID: member.photoID, color: member.color, isSelected: picked.members.contains(member.id)) {
                    var next = picked
                    next.toggle(member.id)
                    chosenFilter = next
                }
            }
            if hasSharedCalendars {
                PersonChip(title: "Shared", emoji: "🏠", color: .sunshine, isSelected: picked.includesShared) {
                    var next = picked
                    next.includesShared.toggle()
                    chosenFilter = next
                }
            }
        }
    }

    /// Shown in place of the calendar when the person picked has no calendars linked.
    private func linkPrompt(_ member: FamilyMember) -> some View {
        let name = member.name.isEmpty ? "this person" : member.name
        return VStack(spacing: 14) {
            MemberAvatar(member, size: 84, emojiFont: .system(size: 44))
                .accessibilityHidden(true)
            Text("No calendars linked to \(name) yet")
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
            Text("Link the calendars that hold \(name)'s events, and they show here in \(name)'s color.")
                .foregroundStyle(.subdued)
                .multilineTextAlignment(.center)
            Button("Link calendars") {
                linking = member
            }
            .prominentButtonStyle()
            .controlSize(.large)
        }
        .adaptivePadding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .hubCard()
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
            FamilyDayView(day: day.day, columns: FamilyDay.columns(for: day, family: hub.settings.family, showing: filter), now: now) { event in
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
        let days = store.days(from: start, count: 7, showing: filter)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(days) { day in
                    VStack(spacing: 10) {
                        dayHeading(day.day, isToday: day.day == today)
                        if let crowds = hub.parkCrowds(on: day.day, today: today) {
                            CrowdBadge(level: crowds.overall)
                                .capsTextSize()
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
        .capsTextSize()
    }

    // MARK: Month

    private func monthView(now: Date) -> some View {
        let today = LocalDay(now, in: .current)
        let grid = MonthGrid(containing: visibleDay, firstWeekday: firstWeekday)
        let days = store.days(from: grid.firstDay, count: grid.dayCount, showing: filter)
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
                    .listEnds(margin: listMargin)
                }
                .scrollIndicators(.hidden)
                .listRunsToEdges(margin: listMargin)
            } else {
                GeometryReader { proxy in
                    if proxy.size.width < max(900, proxy.size.height) {
                        // On an upright iPad a panel at the side would leave the days too
                        // narrow for the names of their events, so it goes beneath.
                        VStack(spacing: 16) {
                            monthGrid(grid, eventsByDay: eventsByDay, today: today)
                            dayPanel(eventsByDay: eventsByDay, today: today, now: now, isWide: true)
                                .frame(height: proxy.size.height * 0.36, alignment: .top)
                        }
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
        .capsTextSize()
        .padding(isCompact ? 8 : 14)
        .hubCard(cornerRadius: 24)
    }

    /// The chosen day's events and the parks' crowds: one above the other, or side by side
    /// in a panel wide enough for both.
    private func dayPanel(eventsByDay: [LocalDay: [AgendaEvent]], today: LocalDay, now: Date, isWide: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(DayText.long(selectedDay))
                .font(.title3.weight(.bold))
            let events = eventsByDay[selectedDay] ?? []
            let layout = isWide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 36))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: events.isEmpty ? 12 : 20))
            // On a phone the whole screen scrolls; on an iPad, the panel scrolls by itself.
            let list = layout {
                VStack(alignment: .leading, spacing: 12) {
                    if events.isEmpty {
                        Text("Nothing planned.")
                            .foregroundStyle(.subdued)
                    }
                    ForEach(events) { event in
                        Button {
                            edit(event)
                        } label: {
                            EventRow(event: event, day: selectedDay, member: store.member(for: event), now: now, isCompact: true, detailLines: nil)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let crowds = hub.parkCrowds(on: selectedDay, today: today) {
                    CrowdDayList(crowds: crowds)
                        .frame(maxWidth: .infinity, alignment: .leading)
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
        let days = store.days(from: start, count: 7, showing: filter)
        return ScrollViewReader { proxy in
            // Near the top, clear of the fade under the controls.
            let top = UnitPoint(x: 0.5, y: 0.03)
            ScrollView {
                compactWeekDays(days, today: today, now: now)
                    .listEnds(margin: listMargin)
            }
            .scrollIndicators(.hidden)
            .listRunsToEdges(margin: listMargin)
            // This week opens on today. The days before it are a scroll away.
            .onAppear { proxy.scrollTo(today, anchor: top) }
            .onChange(of: visibleDay) {
                proxy.scrollTo(days.contains { $0.day == today } ? today : start, anchor: top)
            }
        }
    }

    /// The screen's own margin, which its lists run through to the bottom edge.
    private var listMargin: CGFloat { isCompact ? 16 : 24 }

    private func compactWeekDays(_ days: [AgendaDay], today: LocalDay, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(days) { day in
                VStack(alignment: .leading, spacing: 10) {
                    let title = listTitle(day.day, today: today)
                    let crowds = hub.parkCrowds(on: day.day, today: today)
                    // With the parks' crowds at the end of the line, or beneath when larger
                    // text leaves no room there.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            title.font(.headline).lineLimit(1)
                            Spacer(minLength: 0)
                            if let crowds { CrowdBadge(level: crowds.overall) }
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            title.font(.headline)
                            if let crowds { CrowdBadge(level: crowds.overall) }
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
                            EventRow(event: event, day: day.day, member: store.member(for: event), now: now, isCompact: true, detailLines: nil)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .hubCard(cornerRadius: 20)
                .id(day.day)
            }
            if hub.crowdsUseQueueTimes(on: days.map(\.day), today: today) {
                QueueTimesCredit()
            }
        }
    }

    // MARK: Agenda

    private func agendaView(now: Date) -> some View {
        let today = LocalDay(now, in: .current)
        let days = store.days(from: visibleDay, count: 30, showing: filter).filter { !$0.events.isEmpty }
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
                        let title = listTitle(day.day, today: today)
                        let crowds = hub.parkCrowds(on: day.day, today: today)
                        // A phone is a few points short of the longest names beside the
                        // crowds, so those are a little smaller. With larger text the crowds
                        // go beneath.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                title.font(.title3.weight(.bold)).lineLimit(1)
                                if let crowds { CrowdPill(crowds: crowds) }
                            }
                            HStack(spacing: 12) {
                                title.font(.headline.weight(.bold)).lineLimit(1)
                                if let crowds { CrowdPill(crowds: crowds) }
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                title.font(.title3.weight(.bold))
                                if let crowds { CrowdPill(crowds: crowds) }
                            }
                        }
                        ForEach(day.events) { event in
                            Button {
                                edit(event)
                            } label: {
                                EventRow(event: event, day: day.day, member: store.member(for: event), now: now, detailLines: nil)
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
            .listEnds(margin: listMargin)
        }
        .listRunsToEdges(margin: listMargin)
    }

    /// "Tomorrow, Dec 26", over a day's events in a list.
    private func listTitle(_ day: LocalDay, today: LocalDay) -> some View {
        Text("\(DayText.title(for: day, today: today)), \(DayText.monthDay(day))")
            .foregroundStyle(day == today ? PaletteColor.coral.ink : Color.primary)
    }

    private func edit(_ event: AgendaEvent) {
        guard let source = store.sourceEvent(for: event) else { return }
        editor = .edit(source)
    }
}

private extension View {
    /// For the content of a list that `listRunsToEdges` is on: room for the fade, so the
    /// first card is whole until it is scrolled, and the screen's margin after the last.
    func listEnds(margin: CGFloat) -> some View {
        padding(.top, 12)
            .padding(.bottom, margin)
    }

    /// Lets a list scroll out of sight softly under the controls above it, and on to the
    /// bottom edge of the screen, where its margins would cut the cards in a line.
    func listRunsToEdges(margin: CGFloat) -> some View {
        fadesTopEdge()
            .padding(.top, -12)
            .padding(.bottom, -margin)
    }
}

/// A choice of whose events the calendar shows: a person's emoji on their color, and
/// their name. The one picked is filled with its color.
private struct PersonChip: View {
    let title: String
    var emoji: String?
    /// A family member's photo, shown in place of the emoji where this device has it.
    var photoID: UUID?
    var symbol: String?
    let color: PaletteColor
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let emoji {
                    MemberAvatar(emoji: emoji, photoID: photoID, color: color, size: 30, emojiFont: .system(size: 17), outline: 1.5)
                        .accessibilityHidden(true)
                } else if let symbol {
                    Image(systemName: symbol)
                        .font(.footnote.weight(.bold))
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.leading, emoji == nil ? 14 : 7)
            .padding(.trailing, 14)
            .frame(height: 44)
            .foregroundStyle(textColor)
            .choiceCapsule(isPicked: isSelected, color: color)
            .overlay {
                Capsule().strokeBorder(isSelected ? Color.white.opacity(0.6) : Color(color).opacity(0.7), lineWidth: 1.5)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Dark on a light color such as sunshine, white on a deep one, and plain when not picked.
    private var textColor: Color {
        guard isSelected else { return Color.primary }
        return color.rgb.prefersDarkText ? Color.black.opacity(0.85) : Color.white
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
        VStack(alignment: isCompact ? .center : .leading, spacing: isCompact ? 3 : 2) {
            HStack(spacing: 4) {
                Text("\(day.day)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isToday ? Color.white : Color.primary)
                    .frame(width: 28, height: isCompact ? 28 : 26)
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
            } else if !events.isEmpty {
                // As many events as the cell has room for. One that asked for more room than
                // its row has would stand taller than the cells beside it.
                ViewThatFits(in: .vertical) {
                    eventList(showing: 2)
                    eventList(showing: 1)
                    eventList(showing: 0)
                }
            }
        }
        .padding(isCompact ? 3 : 5)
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

    /// The day's first events by name, and how many more there are.
    private func eventList(showing count: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(events.prefix(count)) { event in
                EventChip(event: event, timeStyle: timeStyle, showsTime: false)
            }
            if events.count > count {
                Text(count == 0 ? (events.count == 1 ? "1 event" : "\(events.count) events") : "+\(events.count - count) more")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.subdued)
                    .lineLimit(1)
            }
        }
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
