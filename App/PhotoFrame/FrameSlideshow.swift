import AuroraCore
import CoreLocation
import Photos
import UIKit

/// A photo ready for the frame.
struct FramePhoto {
    let id: String
    let image: UIImage
    /// A soft, blurred copy that fills the screen around a photo shown whole.
    let backdrop: UIImage?
    /// When the photo was taken, and at which park, when the frame says so.
    let caption: String?
    /// Where a slideshow in order would carry on after this photo.
    let resume: SlideshowResume?
}

/// One showing of the photo frame. It goes through round after round of the chosen
/// photos, passes over the ones not to show, and loads each as its turn comes, all away
/// from the main thread. One task uses it at a time.
final class FrameSlideshow: @unchecked Sendable {
    /// The most turns one look for a photo goes through before giving up for now, so a
    /// slideshow with little it will show, such as an album of screenshots, doesn't spin.
    private static let mostTries = 200

    private let reader: PhotoReader
    private let settings: PhotoFrameSettings
    private let parks: [ParkLocation]
    private let parkFinder: ParkFinder
    private var resume: SlideshowResume?
    private var plan: SlideshowPlan?
    private var position = 0
    private var recent = RecentPhotos(photoCount: 0)
    private var round = SlideshowRound()

    /// - Parameters:
    ///   - parks: The followed parks, for finding the photos taken at them.
    ///   - resume: Where the last slideshow in order got to.
    init(reader: PhotoReader, settings: PhotoFrameSettings, parks: [ParkLocation], resume: SlideshowResume?) {
        self.reader = reader
        self.settings = settings
        self.parks = parks
        parkFinder = ParkFinder(parks: parks)
        self.resume = resume
    }

    /// The next photo to show, sized for a screen of `size` points. Nil when there is
    /// nothing to show for now.
    func next(fitting size: CGSize, scale: CGFloat) async -> FramePhoto? {
        let timeZone = TimeZone.current
        let today = LocalDay(Date(), in: timeZone)
        for _ in 0..<Self.mostTries {
            guard !Task.isCancelled, let plan = await currentPlan(today: today, timeZone: timeZone) else { return nil }
            let slide = plan.slides[position]
            position += 1
            guard let asset = plan.asset(for: slide), shows(asset, slide: slide, in: plan, timeZone: timeZone) else { continue }
            let isWhole = settings.showsWholePhotos && PhotoFit.showsWhole(
                photoWidth: Double(asset.pixelWidth),
                photoHeight: Double(asset.pixelHeight),
                screenWidth: Double(size.width),
                screenHeight: Double(size.height)
            )
            // One that can't be loaded, as when iCloud can't be reached, gives its turn up.
            guard let image = await reader.image(for: asset, size: size, scale: scale, whole: isWhole) else {
                round.missed()
                continue
            }
            round.showed()
            recent.insert(asset.localIdentifier)
            if case .photo(let source, _) = slide, !settings.shuffles {
                resume = SlideshowResume(sourceID: plan.reelSources[source], photoID: asset.localIdentifier, taken: asset.creationDate)
            }
            return FramePhoto(
                id: asset.localIdentifier,
                image: image,
                backdrop: isWhole ? PhotoReader.backdrop(from: image) : nil,
                caption: settings.showsCaptions ? caption(for: asset, today: plan.day, timeZone: timeZone) : nil,
                resume: resume
            )
        }
        return nil
    }

    /// The round under way, or a new one once it is over or the day has changed. Nil when
    /// there is nothing to show.
    private func currentPlan(today: LocalDay, timeZone: TimeZone) async -> SlideshowPlan? {
        if let plan, plan.day == today {
            if position < plan.slides.count { return plan }
            // With nothing to show, the library is left alone for a while, rather than searched
            // at every turn.
            guard round.isFollowed(plannedAt: plan.madeAt, now: Date(), recent: &recent) else { return nil }
        }
        let next = await reader.plan(settings: settings, parks: parks, today: today, timeZone: timeZone, resume: resume)
        // The photos shown lately are remembered from one round into the next, so a round
        // doesn't open with the photo that ended the last.
        if next.slides.count != plan?.slides.count {
            recent = RecentPhotos(photoCount: next.slides.count)
        }
        plan = next
        position = 0
        round = SlideshowRound()
        return next.slides.isEmpty ? nil : next
    }

    /// Whether a photo whose turn has come is one to show.
    private func shows(_ asset: PHAsset, slide: Slide, in plan: SlideshowPlan, timeZone: TimeZone) -> Bool {
        if settings.skipsScreenshots, asset.mediaSubtypes.contains(.photoScreenshot) { return false }
        // A photo from this day in an earlier year shows in the day's own turns.
        if case .photo = slide, !plan.featured.isEmpty, let taken = asset.creationDate,
           OnThisDay.yearsAgo(taken, today: plan.day, timeZone: timeZone) != nil {
            return false
        }
        // A photo in two of the chosen albums isn't shown twice close together.
        return !recent.contains(asset.localIdentifier)
    }

    /// "Magic Kingdom · 3 years ago today", from when and where the photo was taken.
    private func caption(for asset: PHAsset, today: LocalDay, timeZone: TimeZone) -> String? {
        let park = parkFinder.isEmpty ? nil : asset.location.flatMap { place in
            parkFinder.park(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude)
        }
        return PhotoCaption.text(
            taken: asset.creationDate,
            park: park.map { ParkDayFinder.shortName($0.name) },
            today: today,
            timeZone: timeZone
        )
    }
}
