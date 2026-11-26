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
        hubMode: HubModeSettings = HubModeSettings()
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
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, family, modules, themeID, units, timeStyle, calendar, weather, parks, hubMode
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

public struct CalendarSettings: Hashable, Codable, Sendable {
    /// Calendars the family chose not to show.
    public var hiddenCalendarIDs: Set<String>
    /// Days of events listed on the home board, counting today.
    public var daysOnBoard: Int

    public init(hiddenCalendarIDs: Set<String> = [], daysOnBoard: Int = 3) {
        self.hiddenCalendarIDs = hiddenCalendarIDs
        self.daysOnBoard = daysOnBoard
    }

    enum CodingKeys: String, CodingKey {
        case hiddenCalendarIDs, daysOnBoard
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hiddenCalendarIDs = container.value(.hiddenCalendarIDs, default: [])
        daysOnBoard = min(max(container.value(.daysOnBoard, default: 3), 1), 14)
    }
}

public struct WeatherSettings: Hashable, Codable, Sendable {
    /// Places to show, the first being the one on the home board.
    public var places: [Place]

    public init(places: [Place] = [.orlando]) {
        self.places = places
    }

    enum CodingKeys: String, CodingKey {
        case places
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        places = container.value(.places, default: [.orlando])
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

public struct ParksSettings: Hashable, Codable, Sendable {
    public var parks: [FollowedPark]
    public var favoriteAttractionIDs: Set<String>
    public var thresholds: WaitBandThresholds
    public var includeShowsWithWaits: Bool
    public var sort: RideSort

    public init(
        parks: [FollowedPark] = ParksSettings.orlandoParks,
        favoriteAttractionIDs: Set<String> = [],
        thresholds: WaitBandThresholds = WaitBandThresholds(),
        includeShowsWithWaits: Bool = true,
        sort: RideSort = .longestWait
    ) {
        self.parks = parks
        self.favoriteAttractionIDs = favoriteAttractionIDs
        self.thresholds = thresholds
        self.includeShowsWithWaits = includeShowsWithWaits
        self.sort = sort
    }

    enum CodingKeys: String, CodingKey {
        case parks, favoriteAttractionIDs, thresholds, includeShowsWithWaits, sort
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        parks = container.value(.parks, default: ParksSettings.orlandoParks)
        favoriteAttractionIDs = container.value(.favoriteAttractionIDs, default: [])
        thresholds = container.value(.thresholds, default: WaitBandThresholds())
        includeShowsWithWaits = container.value(.includeShowsWithWaits, default: true)
        sort = container.value(.sort, default: .longestWait)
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

/// Loads and saves `HubSettings` as a JSON file.
public struct SettingsStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// The saved settings, or defaults when nothing is saved yet.
    ///
    /// A file that cannot be read as JSON is moved aside (same name plus `.unreadable`)
    /// instead of being overwritten, so nothing a family set up is silently lost.
    public func load() -> HubSettings {
        guard let data = try? Data(contentsOf: fileURL) else { return HubSettings() }
        do {
            return try JSONDecoder().decode(HubSettings.self, from: data)
        } catch {
            let aside = fileURL.appendingPathExtension("unreadable")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            return HubSettings()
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
