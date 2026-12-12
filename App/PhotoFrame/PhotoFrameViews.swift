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

/// A slideshow of the chosen photos with the clock, weather and the day's highlights on
/// top. With no photos chosen, or no Photos access, the clock sits on the aurora sky.
struct PhotoFrameView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.displayScale) private var displayScale
    @State private var shown: ShownPhoto?
    /// The frame's size now, so photos asked for after a rotation still fill it sharply.
    @State private var frameSize = CGSize.zero

    private struct ShownPhoto: Equatable {
        let photo: FramePhoto
        let number: Int

        static func == (lhs: ShownPhoto, rhs: ShownPhoto) -> Bool {
            lhs.number == rhs.number
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                // A photo covers the frame, so the sky holds still under it.
                AuroraBackground(theme: hub.theme, isPaused: shown != nil)
                if let shown {
                    FramedPhoto(
                        photo: shown.photo,
                        seconds: Double(hub.settings.photoFrame.secondsPerPhoto),
                        anchor: shown.number.isMultiple(of: 2) ? .topLeading : .bottomTrailing
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .id(shown.number)
                    .transition(.opacity)
                }
                PhotoFrameOverlay(hasPhoto: shown != nil, caption: shown?.photo.caption)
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

    /// Shows the chosen photos one after another until the frame closes.
    private func showPhotos(filling size: CGSize) async {
        if frameSize == .zero {
            frameSize = size
        }
        let settings = hub.settings.photoFrame
        let library = hub.photoLibrary
        library.refreshAccess()
        guard library.canRead, !settings.sources.isEmpty else {
            shown = nil
            return
        }
        // Where the parks are, for the photos taken at them. Kept on the iPad once known.
        var parks: [ParkLocation] = []
        if settings.showsCaptions || settings.contains(.atTheParks) {
            parks = await hub.parkLocations.locations(of: hub.settings.parks.parks.map(\.id))
        }
        let slideshow = FrameSlideshow(reader: library.reader, settings: settings, parks: parks, resume: library.resumePoint)
        let scale = displayScale
        var number = 0
        var upcoming = await slideshow.next(fitting: frameSize, scale: scale)
        while !Task.isCancelled {
            if let photo = upcoming {
                number += 1
                withAnimation(.easeInOut(duration: 1.5)) {
                    shown = ShownPhoto(photo: photo, number: number)
                }
                if let resume = photo.resume {
                    library.resumePoint = resume
                }
            }
            // The next photo loads while this one is on screen.
            let target = frameSize
            async let next = slideshow.next(fitting: target, scale: scale)
            try? await Task.sleep(for: .seconds(settings.secondsPerPhoto))
            upcoming = await next
        }
    }
}

/// A photo filling the frame, or one shown whole over a soft blurred copy of itself.
private struct FramedPhoto: View {
    let photo: FramePhoto
    let seconds: Double
    let anchor: UnitPoint

    var body: some View {
        ZStack {
            if let backdrop = photo.backdrop {
                Image(uiImage: backdrop)
                    .resizable()
                    .interpolation(.medium)
                    .scaledToFill()
                    .overlay(Color.black.opacity(0.25))
            }
            KenBurnsImage(image: photo.image, isWhole: photo.backdrop != nil, seconds: seconds, anchor: anchor)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(photo.caption.map { "Photo, \($0)" } ?? "Photo")
        .accessibilityIdentifier("frame-photo")
    }
}

/// A photo that drifts and zooms slowly while it is on screen. One shown whole zooms
/// less, from its middle, so it stays nearly whole.
private struct KenBurnsImage: View {
    let image: UIImage
    let isWhole: Bool
    let seconds: Double
    let anchor: UnitPoint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isZoomed = false

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .aspectRatio(contentMode: isWhole ? .fit : .fill)
            .scaleEffect(isZoomed && !reduceMotion ? (isWhole ? 1.04 : 1.08) : 1, anchor: isWhole ? .center : anchor)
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
    /// When and where the photo on screen was taken.
    let caption: String?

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
                if let caption {
                    Label(caption, systemImage: "photo")
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                        .padding(.top, 4)
                        .id(caption)
                        .transition(.opacity)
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
