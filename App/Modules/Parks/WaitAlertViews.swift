import AuroraCore
import SwiftUI

/// Ride alerts that went off lately, across the top of the board: the news, the park, and
/// when it came. Each can be put away, and all go by themselves after half an hour.
struct WaitAlertBanner: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let store: ParksStore
    let fired: FiredWaitAlert
    /// How many more went off that the board has no room for yet.
    var more = 0
    let onOpen: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onOpen) {
                HStack(spacing: 16) {
                    Image(systemName: "bell.badge.fill")
                        .font(.system(size: 26, weight: .bold))
                        .frame(width: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(WaitAlerts.headline(fired))
                            .font(.title3.weight(.bold))
                            .lineLimit(sizeClass == .compact ? 2 : 1)
                            .minimumScaleFactor(0.8)
                            // The wait comes last, so a long name gives way in its middle.
                            .truncationMode(.middle)
                        Text(detail)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(sizeClass == .compact ? 2 : 1)
                            .opacity(0.85)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ride alert: \(WaitAlerts.headline(fired)). \(detail).")
            .accessibilityHint("Opens the parks.")
            Button {
                withAnimation { store.dismissAlert(fired) }
            } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss ride alert")
        }
        // Dark words read on the bright greens.
        .foregroundStyle(Color.black.opacity(0.82))
        .padding(.leading, sizeClass == .compact ? 16 : 22)
        .padding(.trailing, 10)
        .noticeCard(
            LinearGradient(colors: [Color(PaletteColor.mint), Color(PaletteColor.lime)], startPoint: .leading, endPoint: .trailing),
            glow: Color(PaletteColor.mint)
        )
    }

    /// "Hollywood Studios · 3:42 PM": where, and when the news came, and whether there is
    /// more of it.
    private var detail: String {
        let time = ClockText.time(fired.firedAt, style: hub.settings.timeStyle)
        let park = fired.alert.parkName.map(ParkDayFinder.shortName)
        let others = more > 0 ? (more == 1 ? "1 more alert" : "\(more) more alerts") : nil
        return [park, time, others].compactMap { $0 }.joined(separator: " · ")
    }
}

/// On a ride's own screen: ask to hear when its wait drops to a time you pick, or when it
/// runs again. Shown only when there is something to wait for.
struct WaitAlertCard: View {
    @Environment(HubModel.self) private var hub
    let ride: LiveAttraction
    let store: ParksStore
    let now: Date

    var body: some View {
        let alert = store.waitAlert(for: ride)
        let options = store.alertOptions(for: ride, at: now)
        if alert != nil || !options.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Ride alert")
                    .font(.title3.weight(.bold))
                if let alert {
                    HStack(spacing: 12) {
                        Label(promise(alert.trigger), systemImage: "bell.fill")
                            .font(.headline)
                            .foregroundStyle(PaletteColor.mint.ink)
                        Spacer(minLength: 8)
                        Button("Stop", role: .destructive) {
                            store.removeWaitAlert(rideID: ride.id)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Stop the ride alert")
                    }
                } else if options == [.backUp] {
                    Button {
                        store.setWaitAlert(.backUp, for: ride, at: now)
                    } label: {
                        Label(ride.status == .closed ? "Tell me when it opens" : "Tell me when it's back up", systemImage: "bell")
                            .font(.headline)
                    }
                    .prominentButtonStyle()
                } else {
                    Text("Tell me when the wait is down to")
                        .font(.headline)
                    FlowLayout(spacing: 10) {
                        ForEach(minutes(options), id: \.self) { minutes in
                            Button("\(minutes) min") {
                                store.setWaitAlert(.waitAtMost(minutes), for: ride, at: now)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Tell me when the wait is \(minutes) minutes or less")
                        }
                    }
                }
                if isSilenced {
                    HStack(spacing: 12) {
                        Label("Notifications are off for Aurora, so you'll only hear while it's open.", systemImage: "bell.slash.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(PaletteColor.coral.ink)
                        Spacer(minLength: 0)
                        Button("Settings") { hub.notifier.openSystemSettings() }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Open Settings to allow notifications")
                    }
                }
                Text(footnote)
                    .font(.footnote)
                    .foregroundStyle(.subdued)
            }
            .adaptivePadding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hubCard()
        }
    }

    private func minutes(_ options: [WaitAlert.Trigger]) -> [Int] {
        options.compactMap { option in
            if case .waitAtMost(let minutes) = option { return minutes }
            return nil
        }
    }

    private func promise(_ trigger: WaitAlert.Trigger) -> String {
        switch trigger {
        case .waitAtMost(let minutes): "When the wait is \(minutes) min or less"
        case .backUp: "When it's running again"
        }
    }

    /// True on a phone that can't get the news to a pocket, because the family said no to
    /// notifications.
    private var isSilenced: Bool {
        hub.isPhone && hub.settings.parks.notifiesRideAlerts && hub.notifier.isDenied
    }

    private var footnote: String {
        let once = "An alert goes off once, and ends with the park's day."
        guard hub.isPhone else {
            let aloud = hub.settings.parks.readsRideAlertsAloud ? " and reads it aloud" : ""
            return "While Aurora is open, it checks every two minutes and puts the news at the top of the board\(aloud). \(once)"
        }
        guard hub.settings.parks.notifiesRideAlerts, !isSilenced else {
            return "While Aurora is open, it checks every two minutes. \(once)"
        }
        // iOS makes no promises, so neither does Aurora.
        return "While Aurora is open, it checks every two minutes. When it isn't, iOS decides when Aurora may look, so a notification can come late, by an hour or more at times. Aurora's widget looks too, so adding it helps. \(once)"
    }
}

/// The alerts waiting in Parks settings, with whether they are read aloud.
struct WaitAlertSettingsSection: View {
    @Environment(HubModel.self) private var hub
    let store: ParksStore

    var body: some View {
        Section {
            if store.waitAlerts.isEmpty {
                Text("No ride alerts set")
                    .foregroundStyle(.subdued)
            }
            ForEach(store.waitAlerts) { alert in
                VStack(alignment: .leading, spacing: 2) {
                    Text(alert.rideName)
                    Text(WaitAlerts.describe(alert.trigger))
                        .font(.footnote)
                        .foregroundStyle(.subdued)
                }
            }
            .onDelete { offsets in
                let rideIDs = offsets.map { store.waitAlerts[$0].rideID }
                for rideID in rideIDs {
                    store.removeWaitAlert(rideID: rideID)
                }
            }
            // A phone in a pocket shouldn't start talking.
            if !hub.isPhone {
                Toggle("Read alerts aloud", isOn: hub.binding(\.parks.readsRideAlertsAloud))
            }
            Toggle("Notify when Aurora isn't open", isOn: notifies)
            if hub.settings.parks.notifiesRideAlerts, hub.notifier.isDenied {
                Button("Notifications are off. Open Settings") { hub.notifier.openSystemSettings() }
            }
            NavigationLink {
                WidgetHelpView(store: store)
            } label: {
                Label("Waits widget", systemImage: "rectangle.on.rectangle.angled")
            }
        } header: {
            Text("Ride alerts")
        } footer: {
            Text("Open a ride to ask Aurora to tell you when its wait drops to a time you pick, or when a ride that is down is running again. Each alert goes off once, and ends with the park's day.\(hub.isPhone ? "" : " Alerts are read aloud by day only, and never while the emergency page is open.") While Aurora isn't open, iOS decides when it may look, so a notification can come late. The widget looks too each time it refreshes.")
        }
    }

    /// On only when iOS lets Aurora notify as well. Switching it on asks, the first time.
    private var notifies: Binding<Bool> {
        Binding(
            get: { hub.settings.parks.notifiesRideAlerts && (hub.isDemo || hub.notifier.isAllowed) },
            set: { isOn in
                hub.noteTouch()
                hub.update { $0.parks.notifiesRideAlerts = isOn }
                if isOn, !hub.isDemo {
                    Task { await hub.notifier.askIfNeeded() }
                }
            }
        )
    }
}
