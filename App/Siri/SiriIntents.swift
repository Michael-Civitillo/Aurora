import AppIntents
import AuroraCore
import Foundation

// MARK: - Things Siri can ask about

struct RideEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Ride"
    static let defaultQuery = RideQuery()

    let id: String
    let name: String
    let parkName: String
    let destinationID: String

    init(_ entry: RideDirectoryEntry) {
        id = entry.id
        name = entry.name
        parkName = entry.parkName
        destinationID = entry.destinationID
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(SpokenAnswers.spokenName(name))", subtitle: "\(parkName)")
    }
}

struct RideQuery: EntityStringQuery {
    func entities(for identifiers: [RideEntity.ID]) async throws -> [RideEntity] {
        let rides = await SiriData.rides()
        return identifiers.compactMap { id in rides.first { $0.id == id }.map(RideEntity.init) }
    }

    func entities(matching string: String) async throws -> [RideEntity] {
        RideDirectory.search(await SiriData.rides(), matching: string).map(RideEntity.init)
    }

    /// Siri learns these names, so they can be said straight away. Favorites keep the list
    /// short enough for Siri to recognize well.
    func suggestedEntities() async throws -> [RideEntity] {
        let favorites = SiriData.settings().parks.favoriteAttractionIDs
        return await SiriData.rides().filter { favorites.contains($0.id) }.map(RideEntity.init)
    }
}

struct ParkEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Park"
    static let defaultQuery = ParkQuery()

    let id: String
    let name: String
    let destinationID: String

    init(_ park: FollowedPark) {
        id = park.id
        name = park.name
        destinationID = park.destinationID
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct ParkQuery: EntityStringQuery {
    private var parks: [FollowedPark] {
        SiriData.settings().parks.parks
    }

    func entities(for identifiers: [ParkEntity.ID]) async throws -> [ParkEntity] {
        parks.filter { identifiers.contains($0.id) }.map(ParkEntity.init)
    }

    func entities(matching string: String) async throws -> [ParkEntity] {
        let query = RideDirectory.normalize(string).replacingOccurrences(of: " ", with: "")
        guard !query.isEmpty else { return [] }
        return parks
            .filter { RideDirectory.normalize($0.name).replacingOccurrences(of: " ", with: "").contains(query) }
            .map(ParkEntity.init)
    }

    func suggestedEntities() async throws -> [ParkEntity] {
        parks.map(ParkEntity.init)
    }
}

struct CountdownEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Countdown"
    static let defaultQuery = CountdownQuery()

    let id: String
    let title: String

    init(_ countdown: Countdown) {
        id = countdown.id
        title = countdown.title
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

struct CountdownQuery: EntityStringQuery {
    func entities(for identifiers: [CountdownEntity.ID]) async throws -> [CountdownEntity] {
        SiriData.countdowns().filter { identifiers.contains($0.id) }.map(CountdownEntity.init)
    }

    func entities(matching string: String) async throws -> [CountdownEntity] {
        let query = RideDirectory.normalize(string)
        guard !query.isEmpty else { return [] }
        return SiriData.countdowns()
            .filter { RideDirectory.normalize($0.title).contains(query) }
            .map(CountdownEntity.init)
    }

    func suggestedEntities() async throws -> [CountdownEntity] {
        SiriData.countdowns().prefix(20).map(CountdownEntity.init)
    }
}

// MARK: - Questions

struct RideWaitIntent: AppIntent {
    static let title: LocalizedStringResource = "Ride Wait"

    @Parameter(title: "Ride", requestValueDialog: IntentDialog("Which ride?"))
    var ride: RideEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await SiriData.rideWaitAnswer(rideID: ride.id, name: ride.name, destinationID: ride.destinationID)
        return .result(dialog: "\(answer)")
    }
}

struct FavoriteWaitsIntent: AppIntent {
    static let title: LocalizedStringResource = "Favorite Ride Waits"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await SiriData.favoriteWaitsAnswer()
        return .result(dialog: "\(answer)")
    }
}

struct ParkHoursIntent: AppIntent {
    static let title: LocalizedStringResource = "Park Hours"

    @Parameter(title: "Park", requestValueDialog: IntentDialog("Which park?"))
    var park: ParkEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await SiriData.parkHoursAnswer(parkID: park.id, name: park.name, destinationID: park.destinationID)
        return .result(dialog: "\(answer)")
    }
}

struct ParkShowsIntent: AppIntent {
    static let title: LocalizedStringResource = "Parades and Fireworks"

    @Parameter(title: "Park", requestValueDialog: IntentDialog("Which park?"))
    var park: ParkEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await SiriData.parkShowsAnswer(parkID: park.id, name: park.name, destinationID: park.destinationID)
        return .result(dialog: "\(answer)")
    }
}

struct TonightsPickIntent: AppIntent {
    static let title: LocalizedStringResource = "Tonight's Pick"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await SiriData.tonightAnswer()
        return .result(dialog: "\(answer)")
    }
}

struct DriveTimeIntent: AppIntent {
    static let title: LocalizedStringResource = "Drive Time"

    @Parameter(title: "Park", requestValueDialog: IntentDialog("Which park?"))
    var park: ParkEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await SiriData.driveAnswer(parkID: park.id, name: park.name)
        return .result(dialog: "\(answer)")
    }
}

struct DinnerTonightIntent: AppIntent {
    static let title: LocalizedStringResource = "Dinner Tonight"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = SiriData.dinnerAnswer()
        return .result(dialog: "\(answer)")
    }
}

struct CountdownIntent: AppIntent {
    static let title: LocalizedStringResource = "Countdown"

    @Parameter(title: "Countdown", requestValueDialog: IntentDialog("Which countdown?"))
    var countdown: CountdownEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = SiriData.countdownAnswer(id: countdown.id)
        return .result(dialog: "\(answer)")
    }
}

struct DailyBriefingIntent: AppIntent {
    static let title: LocalizedStringResource = "Today's Briefing"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await SiriData.briefingAnswer()
        return .result(dialog: "\(answer)")
    }
}

struct NextCountdownIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Countdown"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = SiriData.countdownAnswer(id: nil)
        return .result(dialog: "\(answer)")
    }
}

// MARK: - Phrases

/// The questions Siri understands. Every phrase names the app, as Siri requires. An app
/// can have ten of these at most, and this is all ten.
struct AuroraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: DailyBriefingIntent(),
            phrases: [
                "What's happening today in \(.applicationName)",
                "What's the plan for today in \(.applicationName)",
                "Good morning \(.applicationName)",
            ],
            shortTitle: "Today's Briefing",
            systemImageName: "sunrise"
        )
        AppShortcut(
            intent: RideWaitIntent(),
            phrases: [
                "What's the wait for \(\.$ride) in \(.applicationName)",
                "How long is the line for \(\.$ride) in \(.applicationName)",
                "Check a ride wait in \(.applicationName)",
            ],
            shortTitle: "Ride Wait",
            systemImageName: "clock"
        )
        AppShortcut(
            intent: FavoriteWaitsIntent(),
            phrases: [
                "What are the waits in \(.applicationName)",
                "Check my favorite rides in \(.applicationName)",
            ],
            shortTitle: "Favorite Waits",
            systemImageName: "star"
        )
        AppShortcut(
            intent: ParkHoursIntent(),
            phrases: [
                "When does \(\.$park) close in \(.applicationName)",
                "What are the hours for \(\.$park) in \(.applicationName)",
                "Check park hours in \(.applicationName)",
            ],
            shortTitle: "Park Hours",
            systemImageName: "ticket"
        )
        AppShortcut(
            intent: ParkShowsIntent(),
            phrases: [
                "When are the fireworks at \(\.$park) in \(.applicationName)",
                "When is the parade at \(\.$park) in \(.applicationName)",
                "Check parade times in \(.applicationName)",
            ],
            shortTitle: "Parades and Fireworks",
            systemImageName: "sparkles"
        )
        AppShortcut(
            intent: TonightsPickIntent(),
            phrases: [
                "Which park should we go to tonight in \(.applicationName)",
                "Should we go to a park tonight in \(.applicationName)",
                "What's tonight's pick in \(.applicationName)",
            ],
            shortTitle: "Tonight's Pick",
            systemImageName: "moon.stars"
        )
        AppShortcut(
            intent: DriveTimeIntent(),
            phrases: [
                "How long is the drive to \(\.$park) in \(.applicationName)",
                "How's traffic to \(\.$park) in \(.applicationName)",
                "Check the drive time in \(.applicationName)",
            ],
            shortTitle: "Drive Time",
            systemImageName: "car"
        )
        AppShortcut(
            intent: DinnerTonightIntent(),
            phrases: [
                "What's for dinner in \(.applicationName)",
                "What's for dinner tonight in \(.applicationName)",
            ],
            shortTitle: "Dinner Tonight",
            systemImageName: "fork.knife"
        )
        AppShortcut(
            intent: CountdownIntent(),
            phrases: [
                "How many sleeps until \(\.$countdown) in \(.applicationName)",
                "How long until \(\.$countdown) in \(.applicationName)",
            ],
            shortTitle: "Countdown",
            systemImageName: "party.popper"
        )
        AppShortcut(
            intent: NextCountdownIntent(),
            phrases: [
                "What's the next countdown in \(.applicationName)",
                "What are we counting down to in \(.applicationName)",
            ],
            shortTitle: "Next Countdown",
            systemImageName: "hourglass"
        )
    }
}
