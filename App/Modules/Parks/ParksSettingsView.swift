import AuroraCore
import SwiftUI

/// Choose parks, tune the wait colors, and decide what counts as a ride.
struct ParksSettingsView: View {
    @Environment(HubModel.self) private var hub
    let store: ParksStore

    var body: some View {
        Form {
            Section {
                ForEach(hub.settings.parks.parks) { park in
                    Text(park.name)
                }
                .onDelete { offsets in
                    hub.update { $0.parks.parks.remove(atOffsets: offsets) }
                }
                .onMove { source, destination in
                    hub.update { $0.parks.parks.move(fromOffsets: source, toOffset: destination) }
                }
                NavigationLink {
                    ParkPickerView(store: store)
                } label: {
                    Label("Add parks", systemImage: "plus.circle.fill")
                }
            } header: {
                Text("Parks you follow")
            } footer: {
                Text("Any park the feed covers can be followed, not only the Orlando ones. Tap Edit to reorder or remove.")
            }

            Section {
                Toggle("Include character greetings", isOn: hub.binding(\.parks.includeShowsWithWaits))
            } footer: {
                Text("Lists meet-and-greets and other shows that post a wait alongside the rides.")
            }

            Section {
                HStack(spacing: 6) {
                    ForEach(WaitBand.allCases, id: \.self) { band in
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(band.color)
                            .frame(height: 16)
                    }
                }
                .padding(.vertical, 4)
                Stepper("Walk-on up to \(thresholds.walkOn) min", value: hub.binding(\.parks.thresholds.walkOn), in: 0...(thresholds.short - 5), step: 5)
                Stepper("Short up to \(thresholds.short) min", value: hub.binding(\.parks.thresholds.short), in: (thresholds.walkOn + 5)...(thresholds.moderate - 5), step: 5)
                Stepper("Moderate up to \(thresholds.moderate) min", value: hub.binding(\.parks.thresholds.moderate), in: (thresholds.short + 5)...(thresholds.long - 5), step: 5)
                Stepper("Long up to \(thresholds.long) min", value: hub.binding(\.parks.thresholds.long), in: (thresholds.moderate + 5)...240, step: 5)
            } header: {
                Text("Wait colors")
            } footer: {
                Text("Anything longer than the last number shows in the final color.")
            }

            Section {
                Text("Waits and hours come from ThemeParks.wiki, a community project. They are unofficial, can lag behind the parks' own apps, and are not affiliated with any park operator.")
                    .font(.callout)
                    .foregroundStyle(.subdued)
            }
        }
        .navigationTitle("Parks")
        .toolbar { EditButton() }
    }

    private var thresholds: WaitBandThresholds {
        hub.settings.parks.thresholds
    }
}

/// Every resort the feed covers, searchable, with a check beside followed parks.
struct ParkPickerView: View {
    @Environment(HubModel.self) private var hub
    let store: ParksStore
    @State private var query = ""

    var body: some View {
        List {
            if store.destinations.isEmpty {
                if let problem = store.destinationsProblem {
                    Text(problem)
                        .foregroundStyle(.subdued)
                    Button("Try again") {
                        Task { await store.loadDestinations() }
                    }
                } else {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading parks…")
                            .foregroundStyle(.subdued)
                    }
                }
            }
            ForEach(matches) { destination in
                Section(destination.name) {
                    ForEach(destination.parks) { park in
                        Button {
                            toggle(park, in: destination)
                        } label: {
                            HStack {
                                Text(park.name)
                                    .foregroundStyle(Color.primary)
                                Spacer()
                                Image(systemName: isFollowed(park) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isFollowed(park) ? AnyShapeStyle(Color(PaletteColor.mint)) : AnyShapeStyle(.subdued))
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Resort or park")
        .navigationTitle("Add parks")
        .task { await store.loadDestinations() }
    }

    /// Resorts whose name, or one of whose parks, contains the search text.
    private var matches: [ParkDestination] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return store.destinations }
        return store.destinations.filter { destination in
            destination.name.localizedCaseInsensitiveContains(text)
                || destination.parks.contains { $0.name.localizedCaseInsensitiveContains(text) }
        }
    }

    private func isFollowed(_ park: ParkReference) -> Bool {
        hub.settings.parks.parks.contains { $0.id == park.id }
    }

    private func toggle(_ park: ParkReference, in destination: ParkDestination) {
        hub.update { settings in
            if let index = settings.parks.parks.firstIndex(where: { $0.id == park.id }) {
                settings.parks.parks.remove(at: index)
            } else {
                settings.parks.parks.append(FollowedPark(id: park.id, name: park.name, destinationID: destination.id))
            }
        }
        Task { await store.refresh() }
    }
}
