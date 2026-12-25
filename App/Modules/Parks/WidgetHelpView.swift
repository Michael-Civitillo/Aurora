import AuroraCore
import SwiftUI

/// What the starred waits widget looks like, and how to add it.
struct WidgetHelpView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let store: ParksStore

    var body: some View {
        Form {
            Section {
                // Side by side where there is room, and one above the other on a phone.
                let isCompact = sizeClass == .compact
                let layout = isCompact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18)) : AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                layout {
                    preview("On the Lock Screen") {
                        content(.lockScreen)
                            .foregroundStyle(.white)
                            .frame(width: 172, height: 62)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(StarredWaitsBackground.sky, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    preview("On the Home Screen") {
                        content(.medium)
                            .padding(16)
                            // As wide as the widget, or as wide as a phone's page allows.
                            .frame(maxWidth: 338)
                            .frame(height: 158)
                            .background(StarredWaitsBackground.sky, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                }
                .environment(\.colorScheme, .dark)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            } footer: {
                Text(SharedFolder.url == nil
                    ? "This copy of Aurora was built without its app group, so the widget can't see your starred rides. The README has the steps to build it with one."
                    : "The widget shows your starred rides, the longest wait first or however you sort them. On a park day, that park's rides come first.")
            }

            Section("Add it to the Lock Screen") {
                step(1, "Touch and hold the Lock Screen, then tap Customize.")
                step(2, "Tap the space under the clock.")
                step(3, "Choose Aurora, then the starred waits.")
            }

            Section("Add it to the Home Screen") {
                step(1, "Touch and hold an empty spot on the Home Screen.")
                step(2, "Tap Edit, then Add Widget.")
                step(3, "Search for Aurora and choose a size.")
            }

            Section("Good to know") {
                Text("The widget asks for new waits about every quarter of an hour while the parks are open, as often as iOS lets it, and says when they are from. Tap its arrow for the waits right now. Each time it looks, it checks your ride alerts too.")
                    .font(.callout)
                    .foregroundStyle(.subdued)
            }
        }
        .navigationTitle("Waits widget")
    }

    /// The family's own rides, or made-up ones before any are starred.
    private var state: StarredWaitsState {
        let rides = store.favorites.map { ride in
            StarredWaits.Ride(id: ride.id, name: ride.name, parkName: store.parkName(for: ride) ?? "", status: ride.status, wait: ride.currentWait)
        }
        let waits = rides.isEmpty ? StarredWaits.sample() : StarredWaits(rides: rides, updatedAt: store.updatedAt ?? Date())
        return .waits(waits, isOld: false)
    }

    private func content(_ size: StarredWaitsSize) -> some View {
        StarredWaitsContent(state: state, size: size, thresholds: hub.settings.parks.thresholds, timeStyle: hub.settings.timeStyle) {
            Image(systemName: "arrow.clockwise")
                .font(.caption.weight(.bold))
                .accessibilityHidden(true)
        }
    }

    private func preview(_ title: String, @ViewBuilder widget: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.subdued)
            widget()
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "\(number).circle.fill")
                .foregroundStyle(PaletteColor.grape.ink)
        }
    }
}
