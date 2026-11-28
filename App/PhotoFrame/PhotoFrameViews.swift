import AuroraCore
import SwiftUI
import UIKit

/// What covers the board once it has been idle: photos by day, a dim clock at night.
struct IdleScreenView: View {
    let screen: IdleScreen

    var body: some View {
        switch screen {
        case .photos:
            PhotoFrameView()
        case .nightClock:
            NightClockView()
        case .none:
            EmptyView()
        }
    }
}

/// A slideshow from the chosen album with the clock, weather and the day's highlights
/// on top. Without an album or Photos access, the clock sits on the aurora sky instead.
struct PhotoFrameView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.displayScale) private var displayScale
    @State private var photo: ShownPhoto?
    /// The frame's size now, so photos asked for after a rotation still fill it sharply.
    @State private var frameSize = CGSize.zero

    private struct ShownPhoto: Equatable {
        let image: UIImage
        let number: Int
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                // A photo fills the frame, so the sky holds still under it.
                AuroraBackground(theme: hub.theme, isPaused: photo != nil)
                if let photo {
                    KenBurnsImage(
                        image: photo.image,
                        seconds: Double(hub.settings.photoFrame.secondsPerPhoto),
                        anchor: photo.number.isMultiple(of: 2) ? .topLeading : .bottomTrailing
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .id(photo.number)
                    .transition(.opacity)
                }
                PhotoFrameOverlay(hasPhoto: photo != nil)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .task(id: hub.settings.photoFrame) {
                await showPhotos(filling: proxy.size)
            }
            .onChange(of: proxy.size, initial: true) { _, newSize in
                frameSize = newSize
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { hub.noteTouch() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("photo-frame")
        .accessibilityAction(named: "Close photo frame") { hub.noteTouch() }
    }

    /// Shows the album's photos one after another until the frame closes.
    private func showPhotos(filling size: CGSize) async {
        if frameSize == .zero {
            frameSize = size
        }
        let settings = hub.settings.photoFrame
        hub.photoLibrary.refreshAccess()
        guard let albumID = settings.albumID else {
            photo = nil
            return
        }
        var ids = hub.photoLibrary.photoIDs(inAlbum: albumID)
        guard !ids.isEmpty else {
            photo = nil
            return
        }
        var position = 0
        if settings.shuffles {
            ids.shuffle()
        } else if let last = hub.photoLibrary.lastShownPhotoIDs[albumID], let index = ids.firstIndex(of: last) {
            // In order, the slideshow carries on after the photo it showed last time.
            position = (index + 1) % ids.count
        }
        var number = 0
        var next = await hub.photoLibrary.image(for: ids[position], filling: frameSize, scale: displayScale)
        while !Task.isCancelled {
            if let image = next {
                number += 1
                withAnimation(.easeInOut(duration: 1.5)) {
                    photo = ShownPhoto(image: image, number: number)
                }
                hub.photoLibrary.lastShownPhotoIDs[albumID] = ids[position]
            }
            position = (position + 1) % ids.count
            let nextID = ids[position]
            let target = frameSize
            async let upcoming = hub.photoLibrary.image(for: nextID, filling: target, scale: displayScale)
            try? await Task.sleep(for: .seconds(settings.secondsPerPhoto))
            next = await upcoming
        }
    }
}

/// A photo that drifts and zooms slowly while it is on screen.
private struct KenBurnsImage: View {
    let image: UIImage
    let seconds: Double
    let anchor: UnitPoint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isZoomed = false

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .scaleEffect(isZoomed && !reduceMotion ? 1.08 : 1, anchor: anchor)
            .onAppear {
                withAnimation(.linear(duration: seconds + 2)) {
                    isZoomed = true
                }
            }
    }
}

/// The clock, date, weather and the day's highlights, in a corner that changes every
/// ten minutes so nothing stays in one place on the screen for hours.
private struct PhotoFrameOverlay: View {
    @Environment(HubModel.self) private var hub
    let hasPhoto: Bool

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let corner = Drift.position(at: timeline.date, every: 600)
            let alignment = Alignment(
                horizontal: corner.x < 0.5 ? .leading : .trailing,
                vertical: corner.y < 0.5 ? .top : .bottom
            )
            VStack(alignment: corner.x < 0.5 ? .leading : .trailing, spacing: 10) {
                Text(ClockText.time(timeline.date, style: hub.settings.timeStyle))
                    .font(.system(size: 96, weight: .heavy))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                Text(timeline.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.title2.weight(.semibold))
                ForEach(Array(ambientLines.enumerated()), id: \.offset) { _, line in
                    line
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
            .padding(28)
            .background {
                if hasPhoto {
                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .fill(.black.opacity(0.32))
                }
            }
            .padding(36)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .animation(.easeInOut(duration: 1.5), value: alignment)
        }
        .environment(\.colorScheme, .dark)
    }

    private var ambientLines: [AnyView] {
        hub.enabledModules.compactMap { $0.ambient() }
    }
}

/// A dim clock that moves to a new spot every minute, for the hours when the house is asleep.
struct NightClockView: View {
    @Environment(HubModel.self) private var hub

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.everyMinute) { timeline in
                let spot = Drift.position(at: timeline.date, every: 60)
                VStack(spacing: 6) {
                    Text(ClockText.time(timeline.date, style: hub.settings.timeStyle))
                        .font(.system(size: 110, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(timeline.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.title3.weight(.medium))
                }
                .foregroundStyle(Color(white: 0.42))
                .padding(40)
                // The spot picks a place in the room the clock leaves free, so all of it
                // stays on screen, however wide the time is.
                .alignmentGuide(.leading) { clock in -CGFloat(spot.x) * max(0, proxy.size.width - clock.width) }
                .alignmentGuide(.top) { clock in -CGFloat(spot.y) * max(0, proxy.size.height - clock.height) }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .animation(.easeInOut(duration: 2), value: spot.x)
            }
        }
        .background(.black)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { hub.noteTouch() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("night-clock")
        .accessibilityAction(named: "Close night clock") { hub.noteTouch() }
    }
}
