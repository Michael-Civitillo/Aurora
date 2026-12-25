import AuroraCore
import SwiftUI

/// Choose parks, tune the wait colors, decide what counts as a ride, and manage the
/// typical waits Aurora learns.
struct ParksSettingsView: View {
    @Environment(HubModel.self) private var hub
    let store: ParksStore
    @State private var isConfirmingForget = false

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
                Text("Any park the feed covers can be followed, not only the Orlando ones. Tap Edit to reorder or remove.\(hub.deviceSync.isOn ? " Your other devices follow the same parks." : "")")
            }

            TonightSettingsSection(store: store)

            WaitAlertSettingsSection(store: store)

            Section {
                Toggle("Include character greetings", isOn: hub.binding(\.parks.includeShowsWithWaits))
            } footer: {
                Text("Lists meet-and-greets and other shows that post a wait alongside the rides.")
            }

            Section {
                Toggle("Learn typical waits", isOn: hub.binding(\.parks.recordsHistory))
                LabeledContent("Days learned so far", value: "\(store.history.dayCount)")
                Button("Forget typical waits", role: .destructive) {
                    isConfirmingForget = true
                }
                .disabled(store.history.rides.isEmpty || hub.isDemo)
            } header: {
                Text("Typical waits")
            } footer: {
                Text("While Aurora is on screen, it notes every ride's wait each quarter hour and learns the usual wait for each hour, keeping weekdays and weekends apart. Parks that don't publish predicted waits, such as Universal's, get their best times to ride from this. It stays on this \(ThisDevice.name).")
            }

            Section {
                Toggle("Show expected crowds on the calendar", isOn: hub.binding(\.parks.showsCrowdsOnCalendar))
            } header: {
                Text("Crowds")
            } footer: {
                Text("Each day on the calendar, a month ahead, says whether the parks should be very quiet, quiet, busy or very busy. The levels come from Queue-Times.com's crowd calendar, which Aurora reads twice a day. For days it hasn't covered, Aurora makes its own estimate from each park's hours and party nights, Disney's Lightning Lane prices, holidays and the day of the week. The Crowds tab on the parks screen shows each park.")
            }

            Section {
                Text("On days your calendar has a park visit, such as \"Magic Kingdom day\" or \"🎢 Epic Universe\", the home board shows the plan for that park: hours, rain, parades and fireworks, and your rides. The evening before, it shows a preview.")
                    .font(.callout)
                    .foregroundStyle(.subdued)
            } header: {
                Text("Park days")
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
        .confirmationDialog("Forget the typical waits Aurora has learned?", isPresented: $isConfirmingForget, titleVisibility: .visible) {
            Button("Forget typical waits", role: .destructive) {
                store.forgetHistory()
            }
        }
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
        let isAdding = !isFollowed(park)
        hub.update { settings in
            if let index = settings.parks.parks.firstIndex(where: { $0.id == park.id }) {
                settings.parks.parks.remove(at: index)
            } else {
                settings.parks.parks.append(FollowedPark(id: park.id, name: park.name, destinationID: destination.id))
            }
        }
        // A newly followed park is fetched through the refresh loop, so quick taps don't
        // pile up requests, and nothing is fetched while the service asks Aurora to wait
        // or the tile is off.
        if isAdding {
            Task { await store.refreshSoon() }
        }
    }
}
