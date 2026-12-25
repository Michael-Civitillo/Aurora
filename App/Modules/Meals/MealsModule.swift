import AuroraCore
import EventKit
import Observation
import SwiftUI

/// "Tonight: Taco night", plus the week's plan, from a meals calendar. Planning from a
/// phone works because the plan is just events in a calendar everyone shares.
@MainActor
final class MealsModule: HubModule {
    let id = "meals"
    let title = "Meals"
    let symbol = "fork.knife"
    let tint = PaletteColor.tangerine

    let store: MealStore

    init(hub: HubModel) {
        store = MealStore(hub: hub)
    }

    func tile() -> AnyView { AnyView(MealsTile(store: store)) }
    func detail() -> AnyView { AnyView(MealsDetailView(store: store)) }
    func settingsPane() -> AnyView? { AnyView(MealsSettingsView(store: store)) }
    func start() { store.reload() }
    func refresh() async { await store.service.refreshNow() }

    func ambient() -> AnyView? {
        guard let tonight = store.tonight else { return nil }
        let parts = EmojiTitle.split(tonight.title)
        return AnyView(
            Text("\(parts.emoji ?? "🍽️")  Tonight: \(parts.title)")
                .font(.title3.weight(.semibold))
        )
    }
}

@MainActor
@Observable
final class MealStore {
    /// Today and the two weeks after it, each with its meals.
    private(set) var days: [AgendaDay] = []

    private unowned let hub: HubModel
    @ObservationIgnored private var sources: [String: EKEvent] = [:]

    init(hub: HubModel) {
        self.hub = hub
        hub.calendarService.onChange(module: "meals") { [weak self] in self?.reload() }
    }

    var service: CalendarService {
        hub.calendarService
    }

    var calendarID: String? {
        hub.settings.meals.calendarID
    }

    /// Tonight's dinner, if one is planned.
    var tonight: AgendaEvent? {
        guard let today = days.first, today.day == LocalDay.today else { return nil }
        return MealPlan.dinner(for: today, timeZone: .current)
    }

    /// True when the chosen calendar is no longer on this device, for instance after its
    /// account was removed and added again.
    var isCalendarMissing: Bool {
        guard let calendarID, service.access == .granted, !service.isDemo else { return false }
        return !service.calendars.contains { $0.id == calendarID }
    }

    func reload() {
        let today = LocalDay.today
        guard let calendarID else {
            days = []
            sources = [:]
            return
        }
        let loaded = service.events(from: today, to: today.adding(days: 14), calendarIDs: [calendarID], family: hub.settings.family)
        sources = loaded.sources
        days = Agenda.days(events: loaded.events, from: today, count: 14, timeZone: .current)
    }

    func sourceEvent(for meal: AgendaEvent) -> EKEvent? {
        sources[meal.id]
    }
}

// MARK: Tile

struct MealsTile: View {
    let store: MealStore

    var body: some View {
        Group {
            if store.service.access != .granted {
                CalendarAccessHint(service: store.service, purpose: "meals")
            } else if store.calendarID == nil {
                TileHint(text: "Pick your meals calendar in Settings. Each event in it is a meal.")
            } else if store.isCalendarMissing {
                TileHint(text: "Your meals calendar is no longer on this \(ThisDevice.name). Choose it again in Settings.")
            } else {
                ViewThatFits(in: .vertical) {
                    summary(laterDays: 4)
                    summary(laterDays: 3)
                    summary(laterDays: 2)
                    summary(laterDays: 1)
                    summary(laterDays: 0)
                    // Tonight alone, closer together, when notices take the tile's room.
                    summary(laterDays: 0, isTight: true)
                }
            }
        }
    }

    private func summary(laterDays: Int, isTight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: isTight ? 2 : 12) {
            Text("Tonight")
                .font(isTight ? .subheadline.weight(.semibold) : .headline)
                .foregroundStyle(PaletteColor.tangerine.ink)
            if let tonight = store.tonight {
                MealTitle(meal: tonight, size: isTight ? .medium : .large)
            } else {
                Text("Nothing planned yet")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.subdued)
            }
            if laterDays > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.days.dropFirst().prefix(laterDays)) { day in
                        HStack(spacing: 12) {
                            Text(DayText.weekday(day.day, abbreviated: true))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.subdued)
                                .frame(width: 44, alignment: .leading)
                            if let meal = MealPlan.headline(for: day, timeZone: .current) {
                                MealTitle(meal: meal, size: .small)
                            } else {
                                Text("Not planned")
                                    .font(.subheadline)
                                    .foregroundStyle(.subdued)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A meal's emoji and name.
private struct MealTitle: View {
    enum Size {
        case large, medium, small
    }

    let meal: AgendaEvent
    let size: Size
    /// How many lines the name may take. On a tile the big one takes two, and the others one.
    var lines: Int?

    var body: some View {
        let parts = EmojiTitle.split(meal.title)
        HStack(spacing: size == .small ? 8 : 12) {
            Text(parts.emoji ?? "🍽️")
                .font(emojiFont)
            Text(parts.title)
                .font(titleFont)
                .lineLimit(lines ?? (size == .large ? 2 : 1))
        }
    }

    private var emojiFont: Font {
        switch size {
        case .large: .system(size: 40)
        case .medium: .system(size: 28)
        case .small: .body
        }
    }

    private var titleFont: Font {
        switch size {
        case .large: .title2.weight(.bold)
        case .medium: .title3.weight(.bold)
        case .small: .body.weight(.semibold)
        }
    }
}

// MARK: Full screen

struct MealsDetailView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    let store: MealStore
    @State private var editor: EditorRequest?

    var body: some View {
        Group {
            if store.service.access != .granted {
                CalendarAccessView(service: store.service)
                    .adaptivePadding(28)
                    .hubCard()
                    .adaptivePadding(24)
                    .frame(maxWidth: 640, maxHeight: .infinity)
            } else if store.calendarID == nil {
                ContentUnavailableView {
                    Label("No meals calendar yet", systemImage: "fork.knife")
                } description: {
                    Text("Make a calendar called Meals in Google Calendar or iCloud, add it to this \(ThisDevice.name), then choose it in Settings. Add one event per meal: all-day for dinner, or at a time for breakfast and lunch.")
                } actions: {
                    Button("Open Settings") { hub.openSettings() }
                        .prominentButtonStyle()
                }
                .hubCard()
                .adaptivePadding(24)
            } else if store.isCalendarMissing {
                ContentUnavailableView {
                    Label("Meals calendar not found", systemImage: "fork.knife")
                } description: {
                    Text("Your meals calendar is no longer on this \(ThisDevice.name). Choose it again in Settings.")
                } actions: {
                    Button("Open Settings") { hub.openSettings() }
                        .prominentButtonStyle()
                }
                .hubCard()
                .adaptivePadding(24)
            } else {
                TimelineView(.everyMinute) { timeline in
                    plan(today: LocalDay(timeline.date, in: .current))
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editor = .allDay(on: .today, calendarID: store.calendarID)
                } label: {
                    Label("Add meal", systemImage: "plus")
                }
                .disabled(store.calendarID == nil || store.isCalendarMissing || store.service.access != .granted || hub.isDemo)
                .skyBarButton()
            }
        }
        .eventEditor($editor, service: store.service)
        .onAppear { store.reload() }
    }

    private func plan(today: LocalDay) -> some View {
        ScrollView {
            // Fewer to a row at the accessibility text sizes, so a meal's name has room.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 480 : 300), spacing: 20)], spacing: 20) {
                ForEach(store.days) { day in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            // The largest type shrinks to fit rather than breaking a day's name in two.
                            Group {
                                Text(DayText.title(for: day.day, today: today))
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(day.day == today ? AnyShapeStyle(PaletteColor.tangerine.ink) : AnyShapeStyle(.primary))
                                Text(DayText.monthDay(day.day))
                                    .font(.subheadline)
                                    .foregroundStyle(.subdued)
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            Spacer()
                            Button {
                                editor = .allDay(on: day.day, calendarID: store.calendarID)
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title2)
                            }
                            .buttonStyle(.plain)
                            .disabled(hub.isDemo)
                            .accessibilityLabel("Add a meal on \(DayText.long(day.day))")
                        }
                        if day.events.isEmpty {
                            Text("Not planned yet")
                                .foregroundStyle(.subdued)
                        }
                        ForEach(day.events) { meal in
                            Button {
                                if let source = store.sourceEvent(for: meal) {
                                    editor = .edit(source)
                                }
                            } label: {
                                let kind = MealPlan.kind(of: meal, timeZone: .current)
                                // Which meal it is goes at the end of the line, or beneath a
                                // long name.
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 10) {
                                        MealTitle(meal: meal, size: .small)
                                        Spacer(minLength: 0)
                                        if let kind { Pill(text: kind.label) }
                                    }
                                    VStack(alignment: .leading, spacing: 8) {
                                        MealTitle(meal: meal, size: .small, lines: 4)
                                        if let kind { Pill(text: kind.label) }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(20)
                    // Side by side on an iPad, the cards of a row are as tall as the tallest of
                    // them. In a phone's single column, each is as tall as its meals.
                    .frame(maxWidth: .infinity, minHeight: sizeClass == .compact ? nil : 140, maxHeight: .infinity, alignment: .topLeading)
                    .hubCard(cornerRadius: 24)
                }
            }
            .adaptivePadding(24)
        }
    }
}

// MARK: Settings

struct MealsSettingsView: View {
    @Environment(HubModel.self) private var hub
    let store: MealStore

    var body: some View {
        Form {
            if store.service.access == .granted {
                Section {
                    Picker("Meals calendar", selection: mealsCalendar) {
                        Text("None").tag(String?.none)
                        if store.isCalendarMissing, let missingID = store.calendarID {
                            Text("Missing calendar").tag(String?.some(missingID))
                        }
                        ForEach(store.service.calendars) { calendar in
                            Text("\(calendar.title) (\(calendar.account))").tag(String?.some(calendar.id))
                        }
                    }
                } footer: {
                    if store.isCalendarMissing {
                        Text("The meals calendar chosen before is no longer on this \(ThisDevice.name), perhaps because its account was removed and added again. Choose it again here.")
                    } else {
                        Text("Each event in this calendar is a meal: all-day for the night's dinner, or at a time for breakfast and lunch. It stays off the Calendar tile. Start a meal's name with an emoji, such as 🌮 Taco night, to give it a picture.")
                    }
                }
            } else {
                Section {
                    CalendarAccessView(service: store.service, isCompact: true)
                        .padding(.vertical, 6)
                }
            }
        }
        .navigationTitle("Meals")
    }

    private var mealsCalendar: Binding<String?> {
        Binding(
            get: { hub.settings.meals.calendarID },
            set: { newValue in
                hub.update { settings in
                    settings.meals.calendarID = newValue
                    if let newValue {
                        settings.countdowns.calendarIDs.remove(newValue)
                    }
                }
                store.service.changed()
            }
        )
    }
}
