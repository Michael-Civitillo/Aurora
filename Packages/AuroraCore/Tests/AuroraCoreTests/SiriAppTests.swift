import Foundation
import Testing
@testable import AuroraCore

/// The tiles Siri finds switched on, read from the settings file the way Siri reads it
/// while Aurora is closed: loaded, then lined up with the app's tiles.
@Suite struct SiriSettingsTests {
    private let tiles = ["calendar", "weather", "meals", "parks", "traffic", "countdowns"]

    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("aurora-tests-\(UUID().uuidString)")
            .appendingPathComponent("settings.json")
    }

    private func siriSettings(from store: SettingsStore) -> HubSettings {
        var settings = store.load()
        settings.reconcileModules(available: tiles)
        return settings
    }

    @Test func everyTileIsOnBeforeAnythingIsSaved() {
        let store = SettingsStore(fileURL: temporaryFile())
        #expect(store.load().enabledModuleIDs.isEmpty)
        #expect(siriSettings(from: store).enabledModuleIDs == tiles)
    }

    @Test func aFileWithoutTilesCountsThemAllOn() throws {
        let store = SettingsStore(fileURL: temporaryFile())
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"themeID": "aurora"}"#.utf8).write(to: store.fileURL)
        #expect(siriSettings(from: store).enabledModuleIDs == tiles)
    }

    @Test func tilesSwitchedOffStayOffAndNewOnesAreOn() throws {
        let store = SettingsStore(fileURL: temporaryFile())
        var saved = HubSettings()
        // Saved by an older build, before meals and countdowns, with the parks tile off.
        saved.modules = [ModuleSlot(id: "parks", isEnabled: false), ModuleSlot(id: "calendar"), ModuleSlot(id: "weather"), ModuleSlot(id: "traffic")]
        try store.save(saved)
        #expect(siriSettings(from: store).enabledModuleIDs == ["calendar", "weather", "traffic", "meals", "countdowns"])
    }
}
