import AuroraCore
import EventKit
import Foundation

/// What Siri's questions need. Siri can ask while Aurora is closed, so everything is
/// read fresh from the saved settings, the feeds, and the iPad's calendars.
enum SiriData {
    /// Where Aurora keeps its files: Application Support/Aurora.
    static var folder: URL {
        HubModel.defaultStore.fileURL.deletingLastPathComponent()
    }

    /// The names of rides in followed parks, saved by the parks tile after each refresh.
    static var rideDirectoryFile: JSONFile<[RideDirectoryEntry]> {
        JSONFile(url: folder.appendingPathComponent("rides.json"))
    }

    static func settings() -> HubSettings {
        HubModel.defaultStore.load()
    }

    static let offline = "I couldn't reach the wait times right now. Try again in a minute."

    // MARK: Rides and parks

    /// Rides Siri can be asked about. Saved names are used when there are any;
    /// otherwise they are fetched once and saved.
    static func rides() async -> [RideDirectoryEntry] {
        if let saved = rideDirectoryFile.load(), !saved.isEmpty {
            return saved
        }
        let settings = settings()
        let client = ThemeParksWikiClient()
        var live: [DestinationLive] = []
        for id in settings.parks.destinationIDs {
            if let destination = try? await client.live(destinationID: id) {
                live.append(destination)
            }
        }
        let entries = RideDirectory.entries(from: live, parks: settings.parks.parks)
        if !entries.isEmpty {
            try? rideDirectoryFile.save(entries)
        }
        return entries
    }

    static func rideWaitAnswer(rideID: String, name: String, destinationID: String) async -> String {
        let client = ThemeParksWikiClient()
        do {
            let live = try await client.live(destinationID: destinationID)
            guard let ride = live.attractions.first(where: { $0.id == rideID }) else {
                return "I couldn't find \(SpokenAnswers.spokenName(name)) in today's waits."
            }
            let now = Date()
            let schedules = (try? await client.schedules(destinationID: destinationID)) ?? []
            let schedule = schedules.first { $0.id == ride.parkID }
            let closing = schedule.flatMap { $0.operatingHours(on: $0.parkDay(at: now))?.closes }
            let suggestion = RideForecast.suggestion(for: ride, now: now, closing: closing)
            return SpokenAnswers.rideWait(ride, suggestion: suggestion, timeZone: schedule?.timeZone ?? live.timeZone)
        } catch {
            return offline
        }
    }

    static func favoriteWaitsAnswer() async -> String {
        let settings = settings()
        let ids = settings.parks.favoriteAttractionIDs
        guard !ids.isEmpty else { return SpokenAnswers.favoriteWaits([]) }
        let client = ThemeParksWikiClient()
        var attractions: [LiveAttraction] = []
        var reachedAny = false
        for id in settings.parks.destinationIDs {
            if let live = try? await client.live(destinationID: id) {
                reachedAny = true
                attractions += live.attractions
            }
        }
        guard reachedAny else { return offline }
        return SpokenAnswers.favoriteWaits(ParkBoard.favorites(from: attractions, ids: ids, sort: settings.parks.sort))
    }

    static func parkHoursAnswer(parkID: String, name: String, destinationID: String) async -> String {
        do {
            let schedules = try await ThemeParksWikiClient().schedules(destinationID: destinationID)
            return SpokenAnswers.parkHours(parkName: name, schedule: schedules.first { $0.id == parkID }, now: Date())
        } catch {
            return "I couldn't reach the park hours right now. Try again in a minute."
        }
    }

    // MARK: Calendar

    static var hasCalendarAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    static func countdowns() -> [Countdown] {
        let settings = settings()
        guard hasCalendarAccess, !settings.countdowns.calendarIDs.isEmpty else { return [] }
        let today = LocalDay(Date(), in: .current)
        let events = calendarEvents(in: settings.countdowns.calendarIDs, from: today, days: 367)
        return Countdowns.upcoming(Countdowns.make(from: events, timeZone: .current), on: today)
    }

    static func countdownAnswer(id: String?) -> String {
        let settings = settings()
        guard !settings.countdowns.calendarIDs.isEmpty else {
            return "Choose a countdowns calendar in Aurora's settings first."
        }
        guard hasCalendarAccess else {
            return "Aurora needs calendar access for that. Open Aurora and connect the calendar."
        }
        let all = countdowns()
        let chosen = id.flatMap { id in all.first { $0.id == id } } ?? all.first
        return SpokenAnswers.countdown(chosen, today: LocalDay(Date(), in: .current), unit: settings.countdowns.unit)
    }

    static func dinnerAnswer() -> String {
        let settings = settings()
        guard let calendarID = settings.meals.calendarID else {
            return "Choose a meals calendar in Aurora's settings first."
        }
        guard hasCalendarAccess else {
            return "Aurora needs calendar access for that. Open Aurora and connect the calendar."
        }
        let today = LocalDay(Date(), in: .current)
        let events = calendarEvents(in: [calendarID], from: today, days: 1)
        let day = Agenda.days(events: events, from: today, count: 1, timeZone: .current).first
        return SpokenAnswers.dinner(day.flatMap { MealPlan.headline(for: $0, timeZone: .current) })
    }

    private static func calendarEvents(in calendarIDs: Set<String>, from first: LocalDay, days: Int) -> [AgendaEvent] {
        let store = EKEventStore()
        let calendars = store.calendars(for: .event).filter { calendarIDs.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(
            withStart: first.start(in: .current),
            end: first.adding(days: days).start(in: .current),
            calendars: calendars
        )
        return store.events(matching: predicate).compactMap { event in
            guard let start = event.startDate, let end = event.endDate else { return nil }
            return AgendaEvent(
                id: "\(event.calendarItemIdentifier)|\(Int(start.timeIntervalSince1970))",
                title: event.title ?? "Untitled",
                start: start,
                end: end,
                isAllDay: event.isAllDay,
                calendarID: event.calendar?.calendarIdentifier ?? ""
            )
        }
    }
}
