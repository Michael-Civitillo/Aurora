import AuroraCore
import SwiftUI
import UIKit

/// Choose the photos, how soon the frame starts, and how long each photo stays.
struct PhotoFrameSettingsView: View {
    @Environment(HubModel.self) private var hub

    var body: some View {
        Form {
            Section {
                Toggle("Show when idle", isOn: hub.binding(\.photoFrame.isEnabled))
                Picker("Start after", selection: hub.binding(\.photoFrame.startAfterMinutes)) {
                    ForEach([2, 5, 10, 15, 30, 60], id: \.self) { minutes in
                        Text("\(minutes) minutes").tag(minutes)
                    }
                }
                .disabled(!hub.settings.photoFrame.isEnabled)
            } footer: {
                Text("When nobody has touched the iPad for a while, the board gives way to photos with the clock, the weather and the day's plans on top. At night (see Hub mode), a dim clock that moves around the screen takes their place, which also protects OLED screens.")
            }

            Section {
                sourcesRow
                Picker("Change photo every", selection: hub.binding(\.photoFrame.secondsPerPhoto)) {
                    Text("10 seconds").tag(10)
                    Text("15 seconds").tag(15)
                    Text("30 seconds").tag(30)
                    Text("1 minute").tag(60)
                    Text("2 minutes").tag(120)
                }
                Toggle("Shuffle", isOn: hub.binding(\.photoFrame.shuffles))
            } header: {
                Text("Photos")
            } footer: {
                Text("Choose as many as you like. A shared iCloud album works well: anyone in the family can add photos from their iPhone. With none chosen, the clock and weather show on the sky.")
            }

            Section {
                Toggle("Say when and where", isOn: hub.binding(\.photoFrame.showsCaptions))
                Toggle("Show whole photos", isOn: hub.binding(\.photoFrame.showsWholePhotos))
                Toggle("Skip screenshots", isOn: hub.binding(\.photoFrame.skipsScreenshots))
            } footer: {
                Text("Each photo can say when it was taken, such as \"3 years ago today\", and at which of your parks. A photo much taller or wider than the screen, as an upright photo is on a sideways iPad, shows whole over a soft blur instead of losing most of itself.")
            }

            Section {
                Button {
                    hub.previewIdleScreen()
                } label: {
                    Label("Preview the photo frame", systemImage: "play.rectangle.fill")
                }
            } footer: {
                Text("Touch the screen to close it.")
            }
        }
        .navigationTitle("Photo frame")
        .task { await hub.loadPhotoAlbums() }
    }

    @ViewBuilder
    private var sourcesRow: some View {
        switch hub.photoLibrary.access {
        case .notAsked:
            Button("Choose photos from this iPad…") {
                Task {
                    await hub.photoLibrary.requestAccess()
                    await hub.loadPhotoAlbums()
                }
            }
        case .denied:
            VStack(alignment: .leading, spacing: 6) {
                Text("Photos access is off.")
                Button("Open the iPad's Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
        case .granted, .limited:
            NavigationLink {
                PhotoSourcePickerView()
            } label: {
                LabeledContent("Photos to show", value: hub.settings.photoFrame.summary)
            }
        }
    }
}

/// Where the photo frame's photos come from, with a check beside each one chosen. Any
/// number can be chosen.
struct PhotoSourcePickerView: View {
    @Environment(HubModel.self) private var hub

    var body: some View {
        List {
            if hub.photoLibrary.access == .limited {
                Section {
                    Text("Aurora can only see the photos you picked, so most albums are hidden. Allow access to all photos in the iPad's Settings to choose any album.")
                        .font(.callout)
                        .foregroundStyle(.subdued)
                }
            }
            Section {
                row(.onThisDay, detail: onThisDayDetail)
                row(.atTheParks, detail: atTheParksDetail)
            } header: {
                Text("Memories")
            } footer: {
                Text("On this day: photos taken on today's date in earlier years, up to \(OnThisDay.mostPerYear) from each year. They start each showing, then take every third turn. At the parks: photos taken at the parks you follow, found from where each was taken. That stays on this \(ThisDevice.name).")
            }
            Section("Library") {
                row(.allPhotos, detail: count(hub.photoLibrary.catalog?.photoCount))
                ForEach(albums(.library)) { album in
                    row(album.source, detail: count(album.photoCount))
                }
            }
            if !albums(.shared).isEmpty {
                Section("Shared albums") {
                    ForEach(albums(.shared)) { album in
                        row(album.source, detail: count(album.photoCount))
                    }
                }
            }
            if !albums(.mine).isEmpty {
                Section("My albums") {
                    ForEach(albums(.mine)) { album in
                        row(album.source, detail: count(album.photoCount))
                    }
                }
            }
        }
        .navigationTitle("Photos to show")
        .task { await hub.loadPhotoAlbums() }
        .task(id: followedParkIDs) {
            let parks = await hub.parkLocations.locations(of: followedParkIDs)
            await hub.photoLibrary.countMemories(parks: parks)
        }
    }

    private var followedParkIDs: [String] {
        hub.settings.parks.parks.map(\.id)
    }

    private func albums(_ kind: PhotoAlbum.Kind) -> [PhotoAlbum] {
        hub.photoLibrary.catalog?.albums.filter { $0.kind == kind } ?? []
    }

    private var onThisDayDetail: String? {
        hub.photoLibrary.onThisDayCount.map { number in
            switch number {
            case 0: "None today"
            case 1: "1 photo today"
            default: "\(number.formatted()) photos today"
            }
        }
    }

    private var atTheParksDetail: String {
        guard !followedParkIDs.isEmpty else { return "Follow a park first, in Parks settings" }
        return count(hub.photoLibrary.parkPhotoCount) ?? "Finding photos…"
    }

    private func count(_ number: Int?) -> String? {
        number.map { $0 == 1 ? "1 photo" : "\($0.formatted()) photos" }
    }

    private func row(_ source: PhotoSource, detail: String?) -> some View {
        let isChosen = hub.settings.photoFrame.contains(source)
        return Button {
            hub.update { $0.photoFrame.toggle(source) }
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(source.title)
                        .foregroundStyle(Color.primary)
                    if let detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.subdued)
                    }
                }
                Spacer()
                if isChosen {
                    Image(systemName: "checkmark")
                        .font(.headline)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension HubModel {
    /// Reads the library's albums, and keeps the chosen ones current: a renamed album takes
    /// its new name, and one deleted from Photos leaves the list.
    func loadPhotoAlbums() async {
        await photoLibrary.loadCatalog()
        guard let catalog = photoLibrary.catalog else { return }
        // With only some photos shared, an album that seems gone may only be hidden.
        let listsEveryAlbum = photoLibrary.access == .granted
        update { $0.photoFrame.refreshAlbums(catalog.titles, listsEveryAlbum: listsEveryAlbum) }
    }
}
