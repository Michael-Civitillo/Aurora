import Foundation

/// Everything a family can customize, saved as one JSON file.
///
/// Every field decodes with a fallback, so a file written by an older or newer
/// version of the app still loads.
public struct HubSettings: Hashable, Codable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var family: [FamilyMember]
    /// Home-board tiles in display order.
    public var modules: [ModuleSlot]
    public var themeID: String
    public var units: UnitSystem
    public var timeStyle: TimeStyle
    public var calendar: CalendarSettings
    public var weather: WeatherSettings
    public var parks: ParksSettings
    public var hubMode: HubModeSettings
    public var countdowns: CountdownSettings
    public var meals: MealSettings
    public var photoFrame: PhotoFrameSettings
    public var briefing: BriefingSettings
    public var traffic: TrafficSettings
    /// The babysitter's page: numbers to call, allergies and doctors.
    public var emergency: EmergencyInfo
    /// Where the family put the tiles on the home board, and how big they made them.
    public var board: BoardSettings
    /// Whether a copy of all this is kept in the family's iCloud.
    public var backup: BackupSettings

    public init(
        schemaVersion: Int = HubSettings.currentSchemaVersion,
        family: [FamilyMember] = [],
        modules: [ModuleSlot] = [],
        themeID: String = "aurora",
        units: UnitSystem = .us,
        timeStyle: TimeStyle = .system,
        calendar: CalendarSettings = CalendarSettings(),
        weather: WeatherSettings = WeatherSettings(),
        parks: ParksSettings = ParksSettings(),
        hubMode: HubModeSettings = HubModeSettings(),
        countdowns: CountdownSettings = CountdownSettings(),
        meals: MealSettings = MealSettings(),
        photoFrame: PhotoFrameSettings = PhotoFrameSettings(),
        briefing: BriefingSettings = BriefingSettings(),
        traffic: TrafficSettings = TrafficSettings(),
        emergency: EmergencyInfo = EmergencyInfo(),
        board: BoardSettings = BoardSettings(),
        backup: BackupSettings = BackupSettings()
    ) {
        self.schemaVersion = schemaVersion
        self.family = family
        self.modules = modules
        self.themeID = themeID
        self.units = units
        self.timeStyle = timeStyle
        self.calendar = calendar
        self.weather = weather
        self.parks = parks
        self.hubMode = hubMode
        self.countdowns = countdowns
        self.meals = meals
        self.photoFrame = photoFrame
        self.briefing = briefing
        self.traffic = traffic
        self.emergency = emergency
        self.board = board
        self.backup = backup
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, family, modules, themeID, units, timeStyle, calendar, weather, parks, hubMode
        case countdowns, meals, photoFrame, briefing, traffic, emergency, board, backup
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = container.value(.schemaVersion, default: HubSettings.currentSchemaVersion)
        family = container.value(.family, default: [])
        modules = container.value(.modules, default: [])
        themeID = container.value(.themeID, default: "aurora")
        units = container.value(.units, default: .us)
        timeStyle = container.value(.timeStyle, default: .system)
        calendar = container.value(.calendar, default: CalendarSettings())
        weather = container.value(.weather, default: WeatherSettings())
        parks = container.value(.parks, default: ParksSettings())
        hubMode = container.value(.hubMode, default: HubModeSettings())
        countdowns = container.value(.countdowns, default: CountdownSettings())
        meals = container.value(.meals, default: MealSettings())
        photoFrame = container.value(.photoFrame, default: PhotoFrameSettings())
        briefing = container.value(.briefing, default: BriefingSettings())
        traffic = container.value(.traffic, default: TrafficSettings())
        emergency = container.value(.emergency, default: EmergencyInfo())
        board = container.value(.board, default: BoardSettings())
        backup = container.value(.backup, default: BackupSettings())
    }

    /// Lines the saved tile list up with the modules this build of the app contains:
    /// modules that no longer exist are dropped and new ones are added at the end, switched on.
    public mutating func reconcileModules(available ids: [String]) {
        var seen = Set<String>()
        var slots = modules.filter { ids.contains($0.id) && seen.insert($0.id).inserted }
        for id in ids where !seen.contains(id) {
            slots.append(ModuleSlot(id: id, isEnabled: true))
        }
        modules = slots
    }

    /// Identifiers of the tiles to show, in order.
    public var enabledModuleIDs: [String] {
        modules.filter(\.isEnabled).map(\.id)
    }

    /// Puts the tiles in `ids` first, in that order, with the rest after them as they
    /// were. The board calls this when the family arranges it, so the list a phone shows
    /// and the layouts Aurora makes itself follow the same order.
    public mutating func orderModules(first ids: [String]) {
        var remaining = modules
        var ordered: [ModuleSlot] = []
        for id in ids {
            if let index = remaining.firstIndex(where: { $0.id == id }) {
                ordered.append(remaining.remove(at: index))
            }
        }
        modules = ordered + remaining
    }

    /// Moves a tile one place earlier (`step` below zero) or later among the tiles that
    /// are switched on, stepping over any that are off.
    public mutating func moveModule(_ id: String, by step: Int) {
        guard step != 0, let from = modules.firstIndex(where: { $0.id == id }) else { return }
        let direction = step > 0 ? 1 : -1
        var to = from + direction
        while modules.indices.contains(to), !modules[to].isEnabled {
            to += direction
        }
        guard modules.indices.contains(to) else { return }
        let slot = modules.remove(at: from)
        modules.insert(slot, at: to)
    }

    /// Whether a tile can move earlier or later among the tiles that are switched on.
    public func canMoveModule(_ id: String, by step: Int) -> Bool {
        let enabled = enabledModuleIDs
        guard step != 0, let index = enabled.firstIndex(of: id) else { return false }
        return enabled.indices.contains(index + (step > 0 ? 1 : -1))
    }
}

/// A home-board tile and whether it is switched on.
public struct ModuleSlot: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var isEnabled: Bool

    public init(id: String, isEnabled: Bool = true) {
        self.id = id
        self.isEnabled = isEnabled
    }
}

public enum TimeStyle: String, Codable, Sendable, CaseIterable {
    /// Follow the iPad's own 12 or 24 hour setting.
    case system
    case twelveHour
    case twentyFourHour
}

/// The ways the calendar screen can show events.
public enum CalendarView: String, Codable, Sendable, CaseIterable {
    /// Today with a column per person.
    case family
    case week
    case month
    case agenda
}

public struct CalendarSettings: Hashable, Codable, Sendable {
    /// Calendars the family chose not to show.
    public var hiddenCalendarIDs: Set<String>
    /// Days of events listed on the home board, counting today.
    public var daysOnBoard: Int
    /// The view the calendar screen opens in: the one last chosen.
    public var view: CalendarView

    public init(hiddenCalendarIDs: Set<String> = [], daysOnBoard: Int = 3, view: CalendarView = .week) {
        self.hiddenCalendarIDs = hiddenCalendarIDs
        self.daysOnBoard = daysOnBoard
        self.view = view
    }

    enum CodingKeys: String, CodingKey {
        case hiddenCalendarIDs, daysOnBoard, view
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hiddenCalendarIDs = container.value(.hiddenCalendarIDs, default: [])
        daysOnBoard = min(max(container.value(.daysOnBoard, default: 3), 1), 14)
        view = container.value(.view, default: .week)
    }
}

/// Where drives to the parks start.
public struct TrafficSettings: Hashable, Codable, Sendable {
    /// Start from wherever this iPad is. The hub stays put, so it is looked up now and
    /// then and kept in `home`.
    public var usesDeviceLocation: Bool
    /// The start of every drive: the iPad's last known place, or an address the family
    /// typed. Nil until one is known.
    public var home: Place?

    public init(usesDeviceLocation: Bool = true, home: Place? = nil) {
        self.usesDeviceLocation = usesDeviceLocation
        self.home = home
    }

    enum CodingKeys: String, CodingKey {
        case usesDeviceLocation, home
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        usesDeviceLocation = container.value(.usesDeviceLocation, default: true)
        home = container.value(.home, default: nil)
    }
}

public struct WeatherSettings: Hashable, Codable, Sendable {
    /// Places to show, the first being the one on the home board.
    public var places: [Place]
    /// Show National Weather Service warnings (US places only).
    public var showsAlerts: Bool
    /// Show the rain radar map on the weather screen.
    public var showsRadar: Bool

    public init(places: [Place] = [.orlando], showsAlerts: Bool = true, showsRadar: Bool = true) {
        self.places = places
        self.showsAlerts = showsAlerts
        self.showsRadar = showsRadar
    }

    enum CodingKeys: String, CodingKey {
        case places, showsAlerts, showsRadar
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        places = container.value(.places, default: [.orlando])
        showsAlerts = container.value(.showsAlerts, default: true)
        showsRadar = container.value(.showsRadar, default: true)
    }
}

/// A park the family follows, with the destination it belongs to.
public struct FollowedPark: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    public var destinationID: String

    public init(id: String, name: String, destinationID: String) {
        self.id = id
        self.name = name
        self.destinationID = destinationID
    }
}

/// The park Aurora picks for this evening.
public struct TonightSettings: Hashable, Codable, Sendable {
    /// Show the pick across the top of the board from the middle of the afternoon.
    public var showsOnBoard: Bool
    /// Followed parks that are never picked, such as those the family has no passes for.
    public var leftOutParkIDs: Set<String>

    public init(showsOnBoard: Bool = true, leftOutParkIDs: Set<String> = []) {
        self.showsOnBoard = showsOnBoard
        self.leftOutParkIDs = leftOutParkIDs
    }

    enum CodingKeys: String, CodingKey {
        case showsOnBoard, leftOutParkIDs
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showsOnBoard = container.value(.showsOnBoard, default: true)
        leftOutParkIDs = container.value(.leftOutParkIDs, default: [])
    }
}

public struct ParksSettings: Hashable, Codable, Sendable {
    public var parks: [FollowedPark]
    public var favoriteAttractionIDs: Set<String>
    public var thresholds: WaitBandThresholds
    public var includeShowsWithWaits: Bool
    public var sort: RideSort
    /// Learn typical waits by recording the posted waits every fifteen minutes.
    public var recordsHistory: Bool
    /// Show how busy the parks are expected to be on each day of the calendar.
    public var showsCrowdsOnCalendar: Bool
    /// On the iPad, read ride alerts aloud as they go off, apart from at night.
    public var readsRideAlertsAloud: Bool
    /// Send ride alerts as notifications too, for when Aurora isn't on screen.
    public var notifiesRideAlerts: Bool
    /// The park picked for this evening.
    public var tonight: TonightSettings

    public init(
        parks: [FollowedPark] = ParksSettings.orlandoParks,
        favoriteAttractionIDs: Set<String> = [],
        thresholds: WaitBandThresholds = WaitBandThresholds(),
        includeShowsWithWaits: Bool = true,
        sort: RideSort = .longestWait,
        recordsHistory: Bool = true,
        showsCrowdsOnCalendar: Bool = true,
        readsRideAlertsAloud: Bool = true,
        notifiesRideAlerts: Bool = true,
        tonight: TonightSettings = TonightSettings()
    ) {
        self.parks = parks
        self.favoriteAttractionIDs = favoriteAttractionIDs
        self.thresholds = thresholds
        self.includeShowsWithWaits = includeShowsWithWaits
        self.sort = sort
        self.recordsHistory = recordsHistory
        self.showsCrowdsOnCalendar = showsCrowdsOnCalendar
        self.readsRideAlertsAloud = readsRideAlertsAloud
        self.notifiesRideAlerts = notifiesRideAlerts
        self.tonight = tonight
    }

    enum CodingKeys: String, CodingKey {
        case parks, favoriteAttractionIDs, thresholds, includeShowsWithWaits, sort, recordsHistory, showsCrowdsOnCalendar, readsRideAlertsAloud
        case notifiesRideAlerts, tonight
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        parks = container.value(.parks, default: ParksSettings.orlandoParks)
        favoriteAttractionIDs = container.value(.favoriteAttractionIDs, default: [])
        thresholds = container.value(.thresholds, default: WaitBandThresholds())
        includeShowsWithWaits = container.value(.includeShowsWithWaits, default: true)
        sort = container.value(.sort, default: .longestWait)
        recordsHistory = container.value(.recordsHistory, default: true)
        showsCrowdsOnCalendar = container.value(.showsCrowdsOnCalendar, default: true)
        readsRideAlertsAloud = container.value(.readsRideAlertsAloud, default: true)
        notifiesRideAlerts = container.value(.notifiesRideAlerts, default: true)
        tonight = container.value(.tonight, default: TonightSettings())
    }

    /// The followed parks the evening's pick is made from.
    public var parksForTonight: [FollowedPark] {
        parks.filter { !tonight.leftOutParkIDs.contains($0.id) }
    }

    /// Destinations that need fetching, each listed once, in the order parks were added.
    public var destinationIDs: [String] {
        var seen = Set<String>()
        return parks.map(\.destinationID).filter { seen.insert($0).inserted }
    }

    public static let orlandoParks: [FollowedPark] = ParkCatalog.orlando.flatMap { destination in
        destination.parks.map { FollowedPark(id: $0.id, name: $0.name, destinationID: destination.id) }
    }
}

/// How the iPad behaves when it lives on a wall or a stand.
public struct HubModeSettings: Hashable, Codable, Sendable {
    /// Stop the screen from locking while Aurora is in front.
    public var keepAwake: Bool
    public var dimAtNight: Bool
    /// Minutes after midnight at which night begins. 21:00 is 1260.
    public var nightStartMinute: Int
    public var nightEndMinute: Int
    /// How dark the night overlay is, from 0 (none) to 0.9.
    public var nightDimming: Double
    /// Seconds without a touch before an open screen closes back to the home board. Zero turns this off.
    public var returnHomeAfterSeconds: Int

    public init(
        keepAwake: Bool = true,
        dimAtNight: Bool = true,
        nightStartMinute: Int = 21 * 60,
        nightEndMinute: Int = 6 * 60 + 30,
        nightDimming: Double = 0.6,
        returnHomeAfterSeconds: Int = 300
    ) {
        self.keepAwake = keepAwake
        self.dimAtNight = dimAtNight
        self.nightStartMinute = nightStartMinute
        self.nightEndMinute = nightEndMinute
        self.nightDimming = nightDimming
        self.returnHomeAfterSeconds = returnHomeAfterSeconds
    }

    enum CodingKeys: String, CodingKey {
        case keepAwake, dimAtNight, nightStartMinute, nightEndMinute, nightDimming, returnHomeAfterSeconds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        keepAwake = container.value(.keepAwake, default: true)
        dimAtNight = container.value(.dimAtNight, default: true)
        nightStartMinute = min(max(container.value(.nightStartMinute, default: 21 * 60), 0), 1439)
        nightEndMinute = min(max(container.value(.nightEndMinute, default: 6 * 60 + 30), 0), 1439)
        nightDimming = min(max(container.value(.nightDimming, default: 0.6), 0), 0.9)
        returnHomeAfterSeconds = max(container.value(.returnHomeAfterSeconds, default: 300), 0)
    }
}

/// Where countdowns come from, and how they count. Countdowns come from three places,
/// and any mix of them works: whole calendars, single events picked from any calendar,
/// and countdowns made in Aurora.
public struct CountdownSettings: Hashable, Codable, Sendable {
    /// Calendars whose events all become countdowns.
    public var calendarIDs: Set<String>
    /// Events picked one at a time from any of the device's calendars, by the calendar's
    /// identifier for the event. A repeating event counts down to each time it comes round.
    public var pickedEventIDs: Set<String>
    /// Countdowns made in Aurora, kept only on this device.
    public var localCountdowns: [LocalCountdown]
    public var unit: CountdownUnit

    public init(
        calendarIDs: Set<String> = [],
        pickedEventIDs: Set<String> = [],
        localCountdowns: [LocalCountdown] = [],
        unit: CountdownUnit = .sleeps
    ) {
        self.calendarIDs = calendarIDs
        self.pickedEventIDs = pickedEventIDs
        self.localCountdowns = localCountdowns
        self.unit = unit
    }

    enum CodingKeys: String, CodingKey {
        case calendarIDs, pickedEventIDs, localCountdowns, unit
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        calendarIDs = container.value(.calendarIDs, default: [])
        pickedEventIDs = container.value(.pickedEventIDs, default: [])
        // One countdown that cannot be read is left out, rather than losing them all.
        localCountdowns = container.value(.localCountdowns, default: [Lossy<LocalCountdown>]()).compactMap(\.value)
        unit = container.value(.unit, default: .sleeps)
    }

    /// True when countdowns have somewhere to come from.
    public var hasSources: Bool {
        !calendarIDs.isEmpty || !pickedEventIDs.isEmpty || !localCountdowns.isEmpty
    }

    /// True when some countdowns come from the calendar, so they need calendar access.
    public var usesCalendar: Bool {
        !calendarIDs.isEmpty || !pickedEventIDs.isEmpty
    }

    /// Adds a countdown made in Aurora, or replaces the one with the same id. One-off
    /// countdowns that have finished are cleared out at the same time, as nothing shows them.
    public mutating func save(_ countdown: LocalCountdown, today: LocalDay) {
        if let index = localCountdowns.firstIndex(where: { $0.id == countdown.id }) {
            localCountdowns[index] = countdown
        } else {
            localCountdowns.append(countdown)
        }
        removeFinished(on: today)
    }

    /// Deletes a countdown made in Aurora, clearing out finished ones as `save` does.
    public mutating func deleteLocalCountdown(id: UUID, today: LocalDay) {
        localCountdowns.removeAll { $0.id == id }
        removeFinished(on: today)
    }

    /// Drops one-off countdowns made in Aurora whose last day has passed.
    public mutating func removeFinished(on today: LocalDay) {
        localCountdowns.removeAll { $0.isFinished(on: today) }
    }
}

public struct MealSettings: Hashable, Codable, Sendable {
    /// The calendar that holds the meal plan, one event per meal.
    public var calendarID: String?

    public init(calendarID: String? = nil) {
        self.calendarID = calendarID
    }

    enum CodingKeys: String, CodingKey {
        case calendarID
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        calendarID = container.value(.calendarID, default: nil)
    }
}

/// When the hub reads the morning briefing aloud.
public struct BriefingSettings: Hashable, Codable, Sendable {
    public var speaksAloud: Bool
    /// Minutes after midnight. 7:15 AM is 435.
    public var minuteOfDay: Int
    public var weekdaysOnly: Bool

    public init(speaksAloud: Bool = false, minuteOfDay: Int = 7 * 60 + 15, weekdaysOnly: Bool = false) {
        self.speaksAloud = speaksAloud
        self.minuteOfDay = minuteOfDay
        self.weekdaysOnly = weekdaysOnly
    }

    enum CodingKeys: String, CodingKey {
        case speaksAloud, minuteOfDay, weekdaysOnly
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        speaksAloud = container.value(.speaksAloud, default: false)
        minuteOfDay = min(max(container.value(.minuteOfDay, default: 7 * 60 + 15), 0), 1439)
        weekdaysOnly = container.value(.weekdaysOnly, default: false)
    }
}

/// Loads and saves `HubSettings` as a JSON file.
public struct SettingsStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// The settings to start from, and how they were found.
    public struct Reading: Equatable, Sendable {
        /// The saved settings, or defaults when nothing is saved yet or it was damaged.
        public var settings: HubSettings
        /// True when a damaged file was moved aside just now, so a backup is worth looking for.
        public var wasDamaged: Bool

        public init(settings: HubSettings, wasDamaged: Bool = false) {
            self.settings = settings
            self.wasDamaged = wasDamaged
        }
    }

    /// The saved settings, or defaults when there are none that can be read. Only for looking
    /// at them, as Siri does. What saves them again starts from `read()`.
    public func load() -> HubSettings {
        guard let data = try? savedData() else { return HubSettings() }
        return (try? JSONDecoder().decode(HubSettings.self, from: data)) ?? HubSettings()
    }

    /// The saved settings, or defaults when nothing is saved yet.
    ///
    /// A file that cannot be read as JSON is moved aside (same name plus `.unreadable`)
    /// instead of being overwritten, so nothing a family set up is silently lost.
    ///
    /// - Throws: When there are saved settings that can't be read for now, as before an iPad
    ///   that restarted is first unlocked. Saving others then would lose the family's own.
    public func read() throws -> Reading {
        guard let data = try savedData() else { return Reading(settings: HubSettings()) }
        do {
            return Reading(settings: try JSONDecoder().decode(HubSettings.self, from: data))
        } catch {
            let aside = fileURL.appendingPathExtension("unreadable")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            return Reading(settings: HubSettings(), wasDamaged: true)
        }
    }

    /// Whether what is saved can be read now, whatever it says. True when nothing is.
    public var isReadable: Bool {
        do {
            _ = try savedData()
            return true
        } catch {
            return false
        }
    }

    /// The file as it is, or nil when there is none.
    private func savedData() throws -> Data? {
        do {
            return try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }

    public func save(_ settings: HubSettings) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(settings)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}
