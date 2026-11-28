import AuroraCore
import Observation
import SwiftUI
import UIKit

/// The hub's shared state: saved settings, the modules, which screen is open, and
/// the behavior that makes the iPad work as an always-on display.
@MainActor
@Observable
final class HubModel {
    private(set) var settings: HubSettings
    /// The module whose full screen is open, if any.
    var openModule: ModuleReference?
    var isShowingSettings = false
    /// The babysitter's emergency page. While it is open the screen stays awake and
    /// bright, and nothing closes it but a person.
    private(set) var isShowingEmergency = false
    /// True at night once nobody has touched the screen for a while.
    private(set) var isDimmed = false
    /// The photo frame or night clock, once nobody has touched the screen for longer.
    private(set) var idleScreen = IdleScreen.none
    /// Set when settings could not be written to disk.
    private(set) var saveProblem: String?

    /// True when the app was launched with the made-up demo family. See `DemoMode`.
    let isDemo: Bool
    /// True on an iPhone. A phone is picked up and put down rather than left on a wall,
    /// so the behaviors that make an iPad a wall display are left out: keeping the screen
    /// awake, night dimming, the photo frame, returning to the board, and reading the
    /// briefing aloud by itself.
    let isPhone: Bool
    /// The iPad's calendars, shared by the calendar, countdown and meal tiles.
    let calendarService: CalendarService
    /// The photo albums the photo frame can show.
    let photoLibrary: PhotoLibrary
    /// Reads the morning briefing aloud.
    let speaker = BriefingSpeaker()

    @ObservationIgnored private(set) var modules: [any HubModule] = []
    private let store: SettingsStore
    @ObservationIgnored private var lastTouch = Date()
    @ObservationIgnored private var runningModuleIDs: Set<String> = []
    @ObservationIgnored private var isActive = false

    init(store: SettingsStore? = nil) {
        let isDemo = DemoMode.isOn
        let chosenStore = store ?? (isDemo ? DemoMode.makeStore() : HubModel.defaultStore)
        self.isDemo = isDemo
        self.isPhone = UIDevice.current.userInterfaceIdiom == .phone
        self.store = chosenStore
        self.settings = chosenStore.load()
        self.calendarService = CalendarService(isDemo: isDemo)
        self.photoLibrary = PhotoLibrary()
        self.modules = ModuleRegistry.makeModules(hub: self)
        self.settings.reconcileModules(available: modules.map { $0.id })
    }

    /// Settings live in the app's Application Support folder.
    nonisolated static var defaultStore: SettingsStore {
        let folder = (try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? FileManager.default.temporaryDirectory
        return SettingsStore(fileURL: folder.appendingPathComponent("Aurora", isDirectory: true).appendingPathComponent("settings.json"))
    }

    // MARK: Settings

    /// Changes settings and saves them. Every edit to settings goes through here.
    func update(_ change: (inout HubSettings) -> Void) {
        var copy = settings
        change(&copy)
        guard copy != settings else { return }
        settings = copy
        do {
            try store.save(copy)
            saveProblem = nil
        } catch {
            saveProblem = error.localizedDescription
        }
        if isActive {
            applyKeepAwake()
            syncModules()
        }
    }

    /// A binding to one setting, for toggles, pickers and steppers.
    func binding<Value>(_ keyPath: WritableKeyPath<HubSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.settings[keyPath: keyPath] },
            set: { newValue in self.update { $0[keyPath: keyPath] = newValue } }
        )
    }

    /// A minutes-after-midnight setting as a time of day, for a date picker.
    func timeOfDay(_ keyPath: WritableKeyPath<HubSettings, Int>) -> Binding<Date> {
        let calendar = Calendar.current
        return Binding(
            get: {
                let minutes = self.settings[keyPath: keyPath]
                return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = calendar.dateComponents([.hour, .minute], from: date)
                self.update { $0[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0) }
            }
        )
    }

    var theme: AuroraTheme {
        AuroraTheme.named(settings.themeID)
    }

    // MARK: Modules

    func module(_ id: String) -> (any HubModule)? {
        modules.first { $0.id == id }
    }

    /// The module of a given kind, for features that draw on several tiles.
    func module<Module: HubModule>(of type: Module.Type) -> Module? {
        modules.lazy.compactMap { $0 as? Module }.first
    }

    /// A park day's plan with the live drive there, when the traffic tile is on and has one.
    func planWithDrive(_ plan: Briefing.ParkPlan, to parkID: String) -> Briefing.ParkPlan {
        guard settings.enabledModuleIDs.contains("traffic"),
              let estimate = module(of: TrafficModule.self)?.store.estimates[parkID]
        else { return plan }
        var plan = plan
        plan.drive = estimate.seconds
        return plan
    }

    /// Expected crowds at the family's parks on `day`, for the calendar: only when the parks
    /// tile is on, crowds are wanted on the calendar, and the day is from today to a month out.
    func parkCrowds(on day: LocalDay, today: LocalDay = LocalDay(Date(), in: .current)) -> ParkCrowds? {
        guard settings.enabledModuleIDs.contains("parks"),
              settings.parks.showsCrowdsOnCalendar,
              day >= today,
              day <= today.adding(days: ParksStore.crowdDays),
              let store = module(of: ParksModule.self)?.store
        else { return nil }
        let crowds = store.crowds(on: day)
        return crowds.entries.isEmpty ? nil : crowds
    }

    /// Fetches every tile's data again at once, for pull to refresh.
    func refreshAll() async {
        await withTaskGroup(of: Void.self) { group in
            for module in enabledModules {
                group.addTask { @MainActor in
                    await module.refresh()
                }
            }
        }
    }

    /// Modules switched on in Settings, in the family's order.
    var enabledModules: [any HubModule] {
        settings.enabledModuleIDs.compactMap { module($0) }
    }

    func open(_ module: any HubModule) {
        openModule = ModuleReference(id: module.id)
    }

    /// Opens Settings, first closing a tile's screen if one is open.
    func openSettings() {
        guard openModule != nil else {
            isShowingSettings = true
            return
        }
        openModule = nil
        Task { @MainActor in
            // Let the screen finish closing before the settings sheet appears.
            try? await Task.sleep(for: .milliseconds(650))
            self.isShowingSettings = true
        }
    }

    // MARK: Emergency page

    /// Opens the emergency page, first closing a tile's screen or Settings.
    func showEmergency() {
        noteTouch()
        guard openModule != nil || isShowingSettings else {
            presentEmergency()
            return
        }
        openModule = nil
        isShowingSettings = false
        Task { @MainActor in
            // Let the screen finish closing before the page appears.
            try? await Task.sleep(for: .milliseconds(650))
            self.presentEmergency()
        }
    }

    func closeEmergency() {
        isShowingEmergency = false
        noteTouch()
        applyKeepAwake()
    }

    private func presentEmergency() {
        isShowingEmergency = true
        applyKeepAwake()
    }

    // MARK: Morning briefing

    /// Reads today's briefing aloud over the home board, closing any screen on top of it.
    func playBriefing() {
        let wasCovered = openModule != nil || isShowingSettings
        openModule = nil
        isShowingSettings = false
        // Someone is about to listen, so wake the screen.
        noteTouch()
        guard wasCovered else {
            speaker.speak(BriefingComposer.text(for: self))
            return
        }
        Task { @MainActor in
            // Let the screen finish closing before the words appear.
            try? await Task.sleep(for: .milliseconds(650))
            self.speaker.speak(BriefingComposer.text(for: self))
        }
    }

    func stopBriefing() {
        speaker.stop()
    }

    /// The day the briefing last played by itself, so it plays once a day even if the app restarts.
    private var briefingLastPlayed: LocalDay? {
        get {
            let value = UserDefaults.standard.integer(forKey: "AuroraBriefingLastPlayed")
            guard value > 0 else { return nil }
            return LocalDay(year: value / 10000, month: value / 100 % 100, day: value % 100)
        }
        set {
            let value = newValue.map { $0.year * 10000 + $0.month * 100 + $0.day } ?? 0
            UserDefaults.standard.set(value, forKey: "AuroraBriefingLastPlayed")
        }
    }

    // MARK: Hub behavior

    /// Call when the app comes to the front.
    func activate() {
        isActive = true
        lastTouch = Date()
        idleScreen = .none
        applyKeepAwake()
        calendarService.start()
        syncModules()
    }

    /// Call when the app leaves the screen.
    func deactivate() {
        isActive = false
        calendarService.stop()
        syncModules()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Any touch wakes a dimmed screen, closes the photo frame, and restarts the idle countdown.
    func noteTouch() {
        lastTouch = Date()
        if isDimmed { isDimmed = false }
        if idleScreen != .none { idleScreen = .none }
    }

    /// Shows the photo frame (or the night clock, at night) right away, until the next touch.
    func previewIdleScreen() {
        openModule = nil
        isShowingSettings = false
        let isNight = NightSchedule.isNight(at: Date(), in: .current, settings: settings.hubMode)
        idleScreen = isNight ? .nightClock : .photos
    }

    /// Called a few times a minute to apply night dimming, the photo frame, and the
    /// return to the home board.
    func tick(now: Date = Date()) {
        // Someone may be on the phone with the page in front of them: no dimming, no
        // photo frame, no briefing, and no going back to the board.
        if isShowingEmergency {
            if isDimmed { isDimmed = false }
            return
        }
        // A phone is not a wall display.
        guard !isPhone else { return }

        if !isDemo, BriefingSchedule.isDue(now: now, timeZone: .current, settings: settings.briefing, lastPlayed: briefingLastPlayed) {
            briefingLastPlayed = LocalDay(now, in: .current)
            playBriefing()
        }

        let idle = now.timeIntervalSince(lastTouch)
        let isNight = NightSchedule.isNight(at: now, in: .current, settings: settings.hubMode)
        let shouldDim = idle > 45 && isNight
        if shouldDim != isDimmed { isDimmed = shouldDim }

        let limit = TimeInterval(settings.hubMode.returnHomeAfterSeconds)
        if limit > 0, idle > limit, openModule != nil || isShowingSettings {
            openModule = nil
            isShowingSettings = false
        }

        // A preview stays until the next touch; otherwise follow the schedule.
        let scheduled = IdleSchedule.screen(idleSeconds: idle, isNight: isNight, settings: settings.photoFrame)
        if scheduled != .none, scheduled != idleScreen {
            // The frame sits over the board, so close anything open on top of it first.
            openModule = nil
            isShowingSettings = false
            idleScreen = scheduled
        } else if scheduled == .none, idleScreen != .none, idle >= TimeInterval(settings.photoFrame.startAfterMinutes * 60) {
            idleScreen = .none
        }
    }

    private func applyKeepAwake() {
        UIApplication.shared.isIdleTimerDisabled = (settings.hubMode.keepAwake && !isPhone) || isShowingEmergency
    }

    /// Starts the modules that should be refreshing and stops the rest.
    private func syncModules() {
        let wanted = isActive ? Set(settings.enabledModuleIDs) : []
        for module in modules {
            let isRunning = runningModuleIDs.contains(module.id)
            if wanted.contains(module.id), !isRunning {
                module.start()
                runningModuleIDs.insert(module.id)
            } else if !wanted.contains(module.id), isRunning {
                module.stop()
                runningModuleIDs.remove(module.id)
            }
        }
    }
}
