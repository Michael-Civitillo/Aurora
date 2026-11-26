import AuroraCore
import SwiftUI
import UIKit

/// Choose the album, how soon the frame starts, and how long each photo stays.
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
                albumRow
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
                Text("A shared iCloud album works well: anyone in the family can add photos from their iPhone. Without an album, the clock and weather show on the sky.")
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
        .onAppear { hub.photoLibrary.loadAlbums() }
    }

    @ViewBuilder
    private var albumRow: some View {
        switch hub.photoLibrary.access {
        case .notAsked:
            Button("Choose photos from this iPad…") {
                Task { await hub.photoLibrary.requestAccess() }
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
                AlbumPickerView()
            } label: {
                LabeledContent("Album", value: hub.settings.photoFrame.albumName ?? "None")
            }
        }
    }
}

/// Every album with photos in it, with a check beside the chosen one.
struct AlbumPickerView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                row(id: nil, title: "None", detail: "Clock and weather on the sky")
            }
            if hub.photoLibrary.access == .limited {
                Section {
                    Text("Aurora can only see the photos you picked, so most albums are hidden. Allow access to all photos in the iPad's Settings to choose any album.")
                        .font(.callout)
                        .foregroundStyle(.subdued)
                }
            }
            ForEach(groups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.albums) { album in
                        row(id: album.id, title: album.title, detail: album.photoCount == 1 ? "1 photo" : "\(album.photoCount) photos")
                    }
                }
            }
        }
        .navigationTitle("Album")
        .onAppear { hub.photoLibrary.loadAlbums() }
    }

    private var groups: [(title: String, albums: [PhotoAlbum])] {
        let albums = hub.photoLibrary.albums
        return [
            ("Favorites", albums.filter { $0.kind == .favorites }),
            ("Shared albums", albums.filter { $0.kind == .shared }),
            ("My albums", albums.filter { $0.kind == .mine }),
        ].filter { !$0.albums.isEmpty }
    }

    private func row(id: String?, title: String, detail: String) -> some View {
        Button {
            hub.update { settings in
                settings.photoFrame.albumID = id
                settings.photoFrame.albumName = id == nil ? nil : title
            }
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(title)
                        .foregroundStyle(Color.primary)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.subdued)
                }
                Spacer()
                if hub.settings.photoFrame.albumID == id {
                    Image(systemName: "checkmark")
                        .font(.headline)
                }
            }
        }
    }
}
