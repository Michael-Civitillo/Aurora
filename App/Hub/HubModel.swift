import AppIntents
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
    /// True while the family is moving and resizing the tiles on the home board.
    private(set) var isArranging = false
    /// The family member whose avatar was tapped on the home board. The calendar screen
    /// opens showing their events, then clears this.
    var calendarFocus: UUID?
    /// Set when settings could not be written to disk.
    private(set) var saveProblem: String?
    /// True when there are saved settings that couldn't be read as this hub was made. iOS can
    /// start Aurora before an iPad that restarted is first unlocked, for one, when nothing it
    /// keeps on disk can be. `settings` only stands in then, and is never saved over the
    /// family's own. `AuroraApp` makes a new hub as soon as Aurora is on screen.
    let hasUnreadSettings: Bool
    /// True when the saved settings turned out to be damaged and Aurora began with new ones,
    /// until the family has been told or has its backup back.
    private(set) var hasStartedOver = false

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
    /// Where each park is, for its weather on a park day and for the photos taken there.
    /// Looked up once per park and kept on disk.
    let parkLocations = ParkLocationCache(provider: ThemeParksWikiClient(), file: SiriData.parkLocationsFile)
    /// Reads the morning briefing aloud.
    let speaker = BriefingSpeaker()
    /// Keeps a copy of the settings in the family's iCloud, in a copy of Aurora built with it.
    let cloudBackup: CloudBackup
    /// Shares the family, parks, stars and ride alerts with the family's other devices, in a
    /// copy of Aurora built with iCloud.
    let deviceSync: DeviceSync
    /// The photos picked for family members, kept beside the settings.
    let familyPhotos: FamilyPhotos
    /// Whether ride alerts may go out as notifications.
    let notifier = RideAlertNotifier()

    @ObservationIgnored private(set) var modules: [any HubModule] = []
    private let store: SettingsStore
    @ObservationIgnored private var lastTouch = Date()
    /// True while the keyboard is up. Someone may be typing, even when no touch reaches the app.
    @ObservationIgnored private var isKeyboardVisible = false
    @ObservationIgnored private var inputObservers: [any NSObjectProtocol] = []
    /// When the briefing's settings were last changed, so a time picked after it has
    /// passed waits for the next day instead of playing at once.
    @ObservationIgnored private var briefingChangedAt: Date?
    @ObservationIgnored private var runningModuleIDs: Set<String> = []
    /// Set when a family photo stops being used, until settings that no longer use it are
    /// saved. Deleting it any sooner could leave the saved settings pointing at nothing.
    @ObservationIgnored private var hasUnusedPhotos = false
    @ObservationIgnored private var isActive = false

    init(store: SettingsStore? = nil) {
        let isDemo = DemoMode.isOn
        let chosenStore = store ?? (isDemo ? DemoMode.makeStore() : HubModel.defaultStore)
        self.isDemo = isDemo
        self.isPhone = UIDevice.current.userInterfaceIdiom == .phone
        self.store = chosenStore
        let found = try? chosenStore.read()
        self.hasUnreadSettings = found == nil
        self.settings = found?.settings ?? HubSettings()
        self.hasStartedOver = found?.wasDamaged == true
        self.calendarService = CalendarService(isDemo: isDemo)
        self.photoLibrary = PhotoLibrary()
        self.cloudBackup = CloudBackup(
            settingsFile: chosenStore.fileURL,
            isDemo: isDemo,
            canRead: found != nil,
            lostSettings: found?.wasDamaged == true
        )
        self.deviceSync = DeviceSync(isDemo: isDemo)
        self.familyPhotos = FamilyPhotos(store: FamilyPhotoStore(besideSettingsFile: chosenStore.fileURL))
        self.modules = ModuleRegistry.makeModules(hub: self)
        assert(modules.map { $0.id } == ModuleRegistry.ids, "ModuleRegistry.ids is out of step with makeModules(hub:)")
        self.settings.reconcileModules(available: modules.map { $0.id })
        cloudBackup.attach(to: self)
        deviceSync.attach(to: self)
        observeInput()
        // The demo sends no notifications, and asks for no permission to.
        if !isDemo {
            notifier.onOpen = { [weak self] rideID in self?.openRide(rideID) }
            notifier.start()
        }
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
        let old = settings
        commit(copy)
        if settings != old { deviceSync.settingsChanged(from: old, to: settings) }
    }

    /// Takes up what the family changed on another device. It isn't a change made here, so
    /// it isn't shared back.
    func takeUpShared(_ shared: HubSettings) {
        let old = settings.parks
        commit(shared)
        guard settings.parks != old else { return }
        // Siri learns the starred rides, and a park newly followed has its waits to fetch.
        AuroraShortcuts.updateAppShortcutParameters()
        if settings.parks.parks != old.parks, let parks = module(of: ParksModule.self)?.store {
            Task { await parks.refreshSoon() }
        }
    }

    /// Puts new settings in place and saves them, and lets everything that depends on them
    /// know.
    private func commit(_ copy: HubSettings) {
        guard copy != settings else { return }
        if copy.briefing != settings.briefing { briefingChangedAt = Date() }
        // Loaded events leave out hidden calendars and carry their owner's color, so every
        // tile that shows them reads them again.
        let changesEvents = copy.calendar.hiddenCalendarIDs != settings.calendar.hiddenCalendarIDs
            || copy.family.map(\.color) != settings.family.map(\.color)
            || copy.family.map(\.calendarIDs) != settings.family.map(\.calendarIDs)
        // A photo replaced, or the person it was of removed, is not needed any more.
        if copy.family.map(\.photoID) != settings.family.map(\.photoID) { hasUnusedPhotos = true }
        settings = copy
        persist()
        if isActive {
            applyKeepAwake()
            syncModules()
            if changesEvents { calendarService.changed() }
        }
        cloudBackup.settingsChanged()
    }

    /// Replaces every setting at once, as when a backup is restored from iCloud.
    ///
    /// - Parameter isChosen: True when the family picked the backup. What it changes is then
    ///   a change like any other, and shared. The one a new install finds may be old, so what
    ///   the other devices share counts for more.
    func restore(_ restored: HubSettings, isChosen: Bool) {
        let old = settings
        var copy = restored
        copy.reconcileModules(available: modules.map { $0.id })
        // Photos are not part of a backup, so its people keep the photos they have here.
        copy.family = copy.family.keepingPhotos(from: settings.family) { familyPhotos.isOnDevice($0) }
        isArranging = false
        hasStartedOver = false
        // A briefing time that has passed today waits for tomorrow.
        briefingChangedAt = Date()
        // Photos of anyone the backup leaves out go, once the backup's settings are saved.
        hasUnusedPhotos = true
        settings = copy
        persist()
        if isChosen { deviceSync.settingsChanged(from: old, to: copy) }
        guard isActive else { return }
        applyKeepAwake()
        // Any setting may have changed, so every tile starts over with the new ones.
        for module in modules where runningModuleIDs.contains(module.id) {
            module.stop()
        }
        runningModuleIDs = []
        syncModules()
        calendarService.changed()
    }

    /// The family knows that the settings were damaged.
    func dismissStartedOver() {
        hasStartedOver = false
    }

    private func persist() {
        guard !hasUnreadSettings else {
            saveProblem = "Aurora couldn't read the ones it has, and won't save over them. Close Aurora and open it again."
            return
        }
        do {
            try store.save(settings)
            saveProblem = nil
        } catch {
            saveProblem = error.localizedDescription
            return
        }
        if hasUnusedPhotos {
            hasUnusedPhotos = false
            familyPhotos.removeUnused(keeping: settings.family)
        }
    }

    /// A binding to one setting, for toggles, pickers and steppers. A change counts as a
    /// touch, since typing on a keyboard sends none.
    func binding<Value>(_ keyPath: WritableKeyPath<HubSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.settings[keyPath: keyPath] },
            set: { newValue in
                self.noteTouch()
                self.update { $0[keyPath: keyPath] = newValue }
            }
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
                self.noteTouch()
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

    /// The drive to a park right now, in seconds, when the traffic tile is on and has one
    /// newer than `age`, or than three of its refreshes. An old drive says nothing about the
    /// roads right now.
    func liveDrive(to parkID: String, within age: TimeInterval? = nil) -> TimeInterval? {
        guard settings.enabledModuleIDs.contains("traffic"),
              let estimate = module(of: TrafficModule.self)?.store.estimates[parkID],
              Date().timeIntervalSince(estimate.fetchedAt) < age ?? TrafficStore.refreshInterval * 3
        else { return nil }
        return estimate.seconds
    }

    /// A park day's plan with the live drive there, when there is one.
    func planWithDrive(_ plan: Briefing.ParkPlan, to parkID: String) -> Briefing.ParkPlan {
        guard let drive = liveDrive(to: parkID) else { return plan }
        var plan = plan
        plan.drive = drive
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

    /// Opens the calendar showing one person's events, as when their avatar is tapped on
    /// the home board. Does nothing while the calendar tile is switched off.
    func openCalendar(for member: FamilyMember) {
        guard !isArranging, let calendar = module(of: CalendarModule.self), settings.enabledModuleIDs.contains(calendar.id) else { return }
        calendarFocus = member.id
        open(calendar)
    }

    /// Opens the parks, on one ride's screen if there is one to open, as when a ride alert's
    /// notification or the widget is tapped. Does nothing over the emergency page, or while
    /// the parks tile is switched off.
    func openRide(_ rideID: String?) {
        guard !isShowingEmergency, let parks = module(of: ParksModule.self), settings.enabledModuleIDs.contains(parks.id) else { return }
        noteTouch()
        isArranging = false
        parks.store.rideToOpen = rideID
        guard openModule?.id != parks.id else { return }
        guard openModule != nil || isShowingSettings else {
            open(parks)
            return
        }
        openModule = nil
        isShowingSettings = false
        Task { @MainActor in
            // Let the screen finish closing before the parks appear.
            try? await Task.sleep(for: .milliseconds(650))
            guard !self.isShowingEmergency else { return }
            self.open(parks)
        }
    }

    // MARK: Arranging the board

    /// The tiles' places on a board of this shape and size: the family's own arrangement,
    /// kept in step with the tiles that are switched on, or else the one Aurora makes.
    /// Nil when every tile is off.
    func arrangement(for shape: BoardShape, in size: BoardSize) -> BoardNode? {
        let modules = enabledModules
        let ids = modules.map { $0.id }
        if let own = settings.board[shape]?.reconciled(with: ids, in: size) { return own }
        return BoardNode.automatic(ids: ids, weights: modules.map { $0.boardWeight }, columnCount: shape.automaticColumns)
    }

    /// Saves the family's arrangement of a board of this shape. The list a phone shows,
    /// and the layout Aurora makes for the other shape, take the same order.
    func setArrangement(_ arrangement: BoardNode, for shape: BoardShape) {
        update { settings in
            settings.board[shape] = arrangement
            settings.orderModules(first: arrangement.tileIDs)
        }
    }

    /// How tall a tile is in the list a phone shows: the height the family chose, or
    /// else one that suits the tile.
    func listHeight(for module: any HubModule) -> TileHeight {
        settings.board.listHeights[module.id] ?? TileHeight(weight: module.boardWeight)
    }

    /// Whether the family has changed the layout of a board of this shape, or of the
    /// list when `shape` is nil.
    func isArranged(_ shape: BoardShape?) -> Bool {
        let isReordered = settings.modules.map(\.id) != ModuleRegistry.ids
        if let shape { return settings.board[shape] != nil || isReordered }
        return !settings.board.listHeights.isEmpty || isReordered
    }

    /// Hands the layout back to Aurora, with the tiles in their first order: for a board
    /// of this shape, or for the list when `shape` is nil.
    func resetArrangement(_ shape: BoardShape?) {
        update { settings in
            if let shape {
                settings.board[shape] = nil
            } else {
                settings.board.listHeights = [:]
            }
            settings.orderModules(first: ModuleRegistry.ids)
        }
    }

    /// Lets the family move and resize tiles on the home board, closing anything open over it.
    func startArranging() {
        openModule = nil
        isShowingSettings = false
        noteTouch()
        isArranging = true
    }

    func stopArranging() {
        isArranging = false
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
        isArranging = false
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
        // Nothing talks over the page.
        speaker.stop()
        isShowingEmergency = true
        applyKeepAwake()
    }

    // MARK: Morning briefing

    /// Reads today's briefing aloud over the home board, closing any screen on top of it.
    func playBriefing() {
        isArranging = false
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
            // The emergency page may have opened meanwhile.
            guard !self.isShowingEmergency else { return }
            self.speaker.speak(BriefingComposer.text(for: self))
        }
    }

    func stopBriefing() {
        speaker.stop()
    }

    // MARK: Ride alerts

    /// Reads ride alerts aloud as they go off: on an iPad, by day, while the emergency page
    /// is closed, and never over the briefing or another alert. A phone gets a notification
    /// instead, as a tile's screen can cover the board. The board shows them anyway.
    func announce(_ fired: [FiredWaitAlert], now: Date = Date()) {
        guard !fired.isEmpty else { return }
        if isPhone, !isDemo, settings.parks.notifiesRideAlerts {
            let style = settings.timeStyle
            Task {
                for alert in fired {
                    _ = await RideAlertNotice.send(alert, style: style)
                }
            }
        }
        guard !isPhone, settings.parks.readsRideAlertsAloud, !isShowingEmergency, !speaker.isSpeaking,
              !NightSchedule.isNight(at: now, in: .current, settings: settings.hubMode)
        else { return }
        speaker.speak(SpokenAnswers.waitAlerts(fired), as: .rideAlert)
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
        let wasActive = isActive
        isActive = true
        lastTouch = Date()
        idleScreen = .none
        applyKeepAwake()
        // After a brief interruption, such as Control Center, the calendar is still being
        // kept current, and restarting it would reload every tile again.
        if !wasActive { calendarService.start() }
        syncModules()
        // Last, so a backup restored onto a new install finds the tiles running.
        // Then whatever the family changed on their other devices, on top of that.
        if !wasActive, !hasUnreadSettings {
            cloudBackup.start()
            deviceSync.look()
        }
        // The family may have been to the Settings app to change their answer.
        if !isDemo { Task { await notifier.refresh() } }
    }

    /// Call when the app leaves the screen.
    func deactivate() {
        isActive = false
        isArranging = false
        calendarService.stop()
        syncModules()
        if settings.enabledModuleIDs.contains("parks") {
            module(of: ParksModule.self)?.store.leaveScreen()
        }
        deviceSync.flush()
        cloudBackup.flush()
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
        isArranging = false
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
        // A board left half arranged goes back to normal, so the next person can use it.
        if isArranging, now.timeIntervalSince(lastTouch) > 180 {
            isArranging = false
        }
        // A phone is not a wall display.
        guard !isPhone else { return }

        // The briefing closes whatever is open, so it waits for someone who is in the
        // middle of something. It stays due for an hour.
        let isInUse = (openModule != nil || isShowingSettings || isArranging) && idleSeconds(at: now) < 60
        if !isDemo, !isInUse, BriefingSchedule.isDue(now: now, timeZone: .current, settings: settings.briefing, lastPlayed: briefingLastPlayed, changedAt: briefingChangedAt) {
            briefingLastPlayed = LocalDay(now, in: .current)
            playBriefing()
        }

        // Worked out after the briefing, which counts as a touch as it starts.
        let idle = idleSeconds(at: now)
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
            isArranging = false
            idleScreen = scheduled
        } else if scheduled == .none, idleScreen != .none, idle >= TimeInterval(settings.photoFrame.startAfterMinutes * 60) {
            idleScreen = .none
        }
    }

    /// How long nobody has been at the screen. A keyboard left up by someone who walked away
    /// doesn't hold everything off for long.
    private func idleSeconds(at now: Date) -> TimeInterval {
        IdleSchedule.idleSeconds(since: lastTouch, isKeyboardVisible: isKeyboardVisible, now: now)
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
        calendarService.runningModuleIDs = runningModuleIDs
    }

    /// Typing and VoiceOver send no touches to the app's window, so they are watched
    /// here and count as someone at the screen.
    private func observeInput() {
        let center = NotificationCenter.default
        for name in [UITextField.textDidChangeNotification, UITextView.textDidChangeNotification] {
            inputObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.noteTouch() }
            })
        }
        // VoiceOver or Switch Control moving to another item. The app moves the focus too,
        // as when the photo frame appears, so this only restarts the idle countdown.
        inputObservers.append(center.addObserver(forName: UIAccessibility.elementFocusedNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.lastTouch = Date() }
        })
        inputObservers.append(center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isKeyboardVisible = true }
        })
        inputObservers.append(center.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isKeyboardVisible = false }
        })
    }
}
