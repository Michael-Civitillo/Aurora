import AuroraCore
import CoreImage
import CoreLocation
import Observation
import Photos
import UIKit

/// An album the photo frame can show.
struct PhotoAlbum: Identifiable, Hashable, Sendable {
    enum Kind: Int, Comparable, Sendable {
        /// The albums Photos keeps itself, such as Favorites and Selfies.
        case library
        case shared
        case mine

        static func < (lhs: Kind, rhs: Kind) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    let id: String
    let title: String
    let photoCount: Int
    let kind: Kind

    var source: PhotoSource {
        .album(id: id, name: title)
    }
}

/// What the library holds for the photo frame to choose from.
struct PhotoCatalog: Sendable {
    /// Albums with photos in them: Photos' own, then shared albums, then the family's.
    var albums: [PhotoAlbum] = []
    /// Every album's name by identifier, empty ones included, to keep the chosen albums
    /// up to date.
    var titles: [String: String] = [:]
    /// How many photos the whole library holds.
    var photoCount = 0
}

/// Reads albums and photos from the iPad's Photos library.
///
/// Shared iCloud albums work well for a family: anyone can add photos from their
/// iPhone, and they appear on the hub.
@MainActor
@Observable
final class PhotoLibrary {
    enum Access {
        case notAsked
        case granted
        /// Only some photos were shared with Aurora, so most albums are hidden.
        case limited
        case denied
    }

    private(set) var access: Access
    /// The albums and the size of the library, once read.
    private(set) var catalog: PhotoCatalog?
    /// How many photos On this day would show today, once counted.
    private(set) var onThisDayCount: Int?
    /// How many photos were taken at the followed parks, once counted. Finding them reads
    /// where every photo was taken, which takes a while in a big library the first time.
    private(set) var parkPhotoCount: Int?
    /// Where the last slideshow in order got to, so the next one carries on from there.
    @ObservationIgnored var resumePoint: SlideshowResume?
    /// Does the reading, away from the main thread.
    let reader = PhotoReader()

    init() {
        access = Self.currentAccess()
    }

    var canRead: Bool {
        access == .granted || access == .limited
    }

    private static func currentAccess() -> Access {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized: .granted
        case .limited: .limited
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    func refreshAccess() {
        let current = Self.currentAccess()
        if current != access {
            access = current
        }
    }

    func requestAccess() async {
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        refreshAccess()
    }

    /// Reads the albums and counts the library.
    func loadCatalog() async {
        refreshAccess()
        guard canRead else {
            catalog = nil
            return
        }
        catalog = await reader.catalog()
    }

    /// Counts the photos On this day and At the parks would show.
    func countMemories(parks: [ParkLocation]) async {
        guard canRead else { return }
        onThisDayCount = await reader.onThisDayCount(today: LocalDay(Date(), in: .current), timeZone: .current)
        parkPhotoCount = await reader.parkPhotoCount(parks: parks)
    }
}

/// Where a slideshow in order got to: the photo it showed last, and which source it was from.
struct SlideshowResume: Sendable {
    let sourceID: String
    let photoID: String
    let taken: Date?
}

/// One round of the slideshow, planned from the library without loading a single photo.
/// PhotoKit's fetch results and assets don't change once made, so a plan can be read on
/// any thread.
final class SlideshowPlan: @unchecked Sendable {
    /// The photos of each chosen source, oldest first.
    let reels: [PHFetchResult<PHAsset>]
    /// The source each reel came from.
    let reelSources: [String]
    /// Photos taken on today's date in earlier years, when On this day is chosen.
    let featured: [PHAsset]
    let slides: [Slide]
    let day: LocalDay
    let madeAt = Date()

    init(reels: [PHFetchResult<PHAsset>], reelSources: [String], featured: [PHAsset], slides: [Slide], day: LocalDay) {
        self.reels = reels
        self.reelSources = reelSources
        self.featured = featured
        self.slides = slides
        self.day = day
    }

    func asset(for slide: Slide) -> PHAsset? {
        switch slide {
        case .featured(let index):
            return featured.indices.contains(index) ? featured[index] : nil
        case .photo(let source, let index):
            guard reels.indices.contains(source), index >= 0, index < reels[source].count else { return nil }
            return reels[source].object(at: index)
        }
    }
}

/// Reads the library for the photo frame on a queue of its own, one job at a time, so
/// the main thread never waits on PhotoKit.
final class PhotoReader: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Aurora.PhotoReader", qos: .utility)
    /// Touched only on the queue.
    private var parkIndex = ParkPhotoIndex()
    /// Blurs the backdrops of photos shown whole. Making one is costly, so it is kept.
    private static let imageContext = CIContext()

    private func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    // MARK: Albums and counts

    /// The albums the frame can show, and how many photos the library holds.
    func catalog() async -> PhotoCatalog {
        await run {
            var catalog = PhotoCatalog()
            var others: [PhotoAlbum] = []
            let photos = Self.photosOnly(sorted: false)
            func add(_ collections: PHFetchResult<PHAssetCollection>, as kind: PhotoAlbum.Kind) {
                collections.enumerateObjects { collection, _, _ in
                    let title = collection.localizedTitle ?? "Untitled album"
                    catalog.titles[collection.localIdentifier] = title
                    let count = PHAsset.fetchAssets(in: collection, options: photos).count
                    guard count > 0 else { return }
                    let album = PhotoAlbum(id: collection.localIdentifier, title: title, photoCount: count, kind: kind)
                    // Photos' own albums keep Photos' order; the others go by name.
                    if kind == .library {
                        catalog.albums.append(album)
                    } else {
                        others.append(album)
                    }
                }
            }
            let ownAlbums: [PHAssetCollectionSubtype] = [.smartAlbumFavorites, .smartAlbumRecentlyAdded, .smartAlbumDepthEffect, .smartAlbumSelfPortraits]
            for subtype in ownAlbums {
                add(PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: subtype, options: nil), as: .library)
            }
            add(PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumCloudShared, options: nil), as: .shared)
            add(PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil), as: .mine)
            others.sort { first, second in
                guard first.kind == second.kind else { return first.kind < second.kind }
                return first.title.localizedStandardCompare(second.title) == .orderedAscending
            }
            catalog.albums += others
            catalog.photoCount = PHAsset.fetchAssets(with: photos).count
            return catalog
        }
    }

    func onThisDayCount(today: LocalDay, timeZone: TimeZone) async -> Int {
        await run {
            Self.onThisDayYears(today: today, timeZone: timeZone).reduce(0) { $0 + OnThisDay.picks(from: $1.count).count }
        }
    }

    func parkPhotoCount(parks: [ParkLocation]) async -> Int {
        await run {
            self.parkIndex.update(parks: parks)
            return self.parkIndex.photoIDs.count
        }
    }

    // MARK: Slideshow

    /// A round of the slideshow from the chosen sources.
    ///
    /// - Parameter resume: Where the last slideshow in order got to.
    func plan(settings: PhotoFrameSettings, parks: [ParkLocation], today: LocalDay, timeZone: TimeZone, resume: SlideshowResume?) async -> SlideshowPlan {
        await run {
            var reels: [PHFetchResult<PHAsset>] = []
            var reelSources: [String] = []
            var featured: [PHAsset] = []
            for source in settings.sources {
                switch source {
                case .album(let id, _):
                    // An album deleted since it was chosen has nothing to show.
                    guard let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject else { continue }
                    reels.append(PHAsset.fetchAssets(in: album, options: Self.photosOnly()))
                case .allPhotos:
                    reels.append(PHAsset.fetchAssets(with: Self.photosOnly()))
                case .atTheParks:
                    self.parkIndex.update(parks: parks)
                    reels.append(PHAsset.fetchAssets(withLocalIdentifiers: Array(self.parkIndex.photoIDs), options: Self.photosOnly()))
                case .onThisDay:
                    featured = Self.onThisDayYears(today: today, timeZone: timeZone).flatMap { year in
                        OnThisDay.picks(from: year.count).map { year.object(at: $0) }
                    }
                    continue
                }
                reelSources.append(source.id)
            }
            let start = settings.shuffles ? nil : resume.flatMap { Self.start(after: $0, reels: reels, sources: reelSources) }
            var generator = SystemRandomNumberGenerator()
            let slides = SlideshowOrder.slides(
                sourceSizes: reels.map { $0.count },
                featured: featured.count,
                shuffles: settings.shuffles,
                start: start,
                using: &generator
            )
            return SlideshowPlan(reels: reels, reelSources: reelSources, featured: featured, slides: slides, day: today)
        }
    }

    /// The photos taken on today's date in each earlier year, oldest year first, each
    /// year oldest photo first.
    private static func onThisDayYears(today: LocalDay, timeZone: TimeZone) -> [PHFetchResult<PHAsset>] {
        // No year before the library's oldest photo needs asking about.
        let earliest = LocalDay(year: today.year - OnThisDay.mostYears, month: 1, day: 1).start(in: timeZone)
        let oldest = photosOnly(NSPredicate(format: "creationDate >= %@", earliest as NSDate))
        oldest.fetchLimit = 1
        guard let taken = PHAsset.fetchAssets(with: oldest).firstObject?.creationDate else { return [] }
        return OnThisDay.spans(before: today, backTo: LocalDay(taken, in: timeZone).year, timeZone: timeZone)
            .reversed()
            .map { span in
                PHAsset.fetchAssets(with: photosOnly(NSPredicate(
                    format: "creationDate >= %@ AND creationDate < %@",
                    span.lowerBound as NSDate,
                    span.upperBound as NSDate
                )))
            }
            .filter { $0.count > 0 }
    }

    /// Where a slideshow in order carries on: just after the photo it showed last, found
    /// by date in its source, or at the next photo after that date when it is gone.
    private static func start(after resume: SlideshowResume, reels: [PHFetchResult<PHAsset>], sources: [String]) -> (source: Int, index: Int)? {
        guard let source = sources.firstIndex(of: resume.sourceID) else { return nil }
        let reel = reels[source]
        let date = resume.taken ?? .distantPast
        func taken(_ index: Int) -> Date {
            reel.object(at: index).creationDate ?? .distantPast
        }
        var low = 0
        var high = reel.count
        while low < high {
            let middle = (low + high) / 2
            if taken(middle) < date { low = middle + 1 } else { high = middle }
        }
        // Photos taken at the same moment sit together: the one shown is among them.
        var index = low
        while index < reel.count, index < low + 50, taken(index) == date {
            if reel.object(at: index).localIdentifier == resume.photoID { return (source, index + 1) }
            index += 1
        }
        return (source, low)
    }

    /// Photos rather than videos, oldest first unless the order doesn't matter.
    fileprivate static func photosOnly(_ condition: NSPredicate? = nil, sorted: Bool = true) -> PHFetchOptions {
        let options = PHFetchOptions()
        let photos = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        if let condition {
            options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [photos, condition])
        } else {
            options.predicate = photos
        }
        if sorted {
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        }
        return options
    }

    // MARK: Images

    /// The photo sized for a screen of `size` points: cropped to fill it, or whole to fit
    /// inside it. Downloaded from iCloud when the iPad keeps only a preview. Nil when it
    /// can't be loaded, or the frame closed meanwhile.
    func image(for asset: PHAsset, size: CGSize, scale: CGFloat, whole: Bool) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let request = ImageRequest()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard request.begin(continuation) else { return }
                let id = PHImageManager.default().requestImage(for: asset, targetSize: target, contentMode: whole ? .aspectFit : .aspectFill, options: options) { image, info in
                    let isPreview = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                    if isPreview, image != nil { return }   // wait for the full-size photo
                    request.finish(with: image)
                }
                request.started(id)
            }
        } onCancel: {
            request.cancel()
        }
    }

    /// A small, soft copy of a photo to fill the screen around it. It is blurred once,
    /// here, rather than on every frame of the slow zoom, and scaling it up smooths it more.
    static func backdrop(from image: UIImage) -> UIImage? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let width: CGFloat = 64
        let size = CGSize(width: width, height: (width * image.size.height / image.size.width).rounded(.up))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let input = CIImage(image: small) else { return small }
        let blurred = input.clampedToExtent().applyingGaussianBlur(sigma: 3).cropped(to: input.extent)
        guard let cgImage = imageContext.createCGImage(blurred, from: input.extent) else { return small }
        return UIImage(cgImage: cgImage)
    }
}

/// An image request that a closing photo frame can call off, from whichever thread. The
/// waiting caller is answered exactly once: with the image, or with nothing when called off.
private final class ImageRequest: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<UIImage?, Never>?
    private var requestID: PHImageRequestID?
    private var isCancelled = false

    /// Keeps the caller to answer. False, having answered already, when called off first.
    func begin(_ continuation: CheckedContinuation<UIImage?, Never>) -> Bool {
        lock.lock()
        let cancelled = isCancelled
        if !cancelled { self.continuation = continuation }
        lock.unlock()
        if cancelled { continuation.resume(returning: nil) }
        return !cancelled
    }

    func started(_ id: PHImageRequestID) {
        lock.lock()
        requestID = id
        let cancelled = isCancelled
        lock.unlock()
        if cancelled { PHImageManager.default().cancelImageRequest(id) }
    }

    func finish(with image: UIImage?) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: image)
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let continuation = self.continuation
        self.continuation = nil
        let id = requestID
        lock.unlock()
        continuation?.resume(returning: nil)
        if let id { PHImageManager.default().cancelImageRequest(id) }
    }
}

/// Which photos in the library were taken at the family's parks, found from where each
/// was taken. Reading where every photo was taken takes a while in a big library, so it is
/// done once; after that, only the photos added or changed since are read again, from the
/// library's own record of its changes. Used only on the reader's queue.
private struct ParkPhotoIndex {
    /// The photos taken at the parks.
    private(set) var photoIDs: Set<String> = []
    /// The parks the index was made for.
    private var parks: [ParkLocation] = []
    /// How far through the library's changes the index is.
    private var token: PHPersistentChangeToken?

    /// Brings the index up to date with the library and with the parks.
    mutating func update(parks: [ParkLocation]) {
        let finder = ParkFinder(parks: parks)
        if parks == self.parks, let token, catchUp(since: token, finder: finder) { return }
        // Taken first, so changes made during the reading are read again next time.
        let latest = PHPhotoLibrary.shared().currentChangeToken
        photoIDs = []
        if !finder.isEmpty {
            read(PHAsset.fetchAssets(with: PhotoReader.photosOnly(sorted: false)), finder: finder)
        }
        self.parks = parks
        token = latest
    }

    /// Reads again only the photos added or changed since `token`. False when the library
    /// can't say what changed, as when its record no longer reaches back that far.
    private mutating func catchUp(since token: PHPersistentChangeToken, finder: ParkFinder) -> Bool {
        guard let changes = try? PHPhotoLibrary.shared().fetchPersistentChanges(since: token) else { return false }
        var changed = Set<String>()
        var latest = token
        for change in changes {
            guard let details = try? change.changeDetails(for: .asset) else { return false }
            changed.formUnion(details.insertedLocalIdentifiers)
            changed.formUnion(details.updatedLocalIdentifiers)
            changed.subtract(details.deletedLocalIdentifiers)
            photoIDs.subtract(details.deletedLocalIdentifiers)
            latest = change.changeToken
        }
        if !changed.isEmpty {
            // A photo whose place was changed or removed may not be at a park any more.
            photoIDs.subtract(changed)
            read(PHAsset.fetchAssets(withLocalIdentifiers: Array(changed), options: PhotoReader.photosOnly(sorted: false)), finder: finder)
        }
        self.token = latest
        return true
    }

    /// Notes which of `assets` were taken at a park.
    private mutating func read(_ assets: PHFetchResult<PHAsset>, finder: ParkFinder) {
        let count = assets.count
        var start = 0
        while start < count {
            let end = min(start + 500, count)
            // A batch at a time, letting go of each batch's places before the next.
            autoreleasepool {
                for index in start..<end {
                    let asset = assets.object(at: index)
                    if let place = asset.location?.coordinate, finder.park(latitude: place.latitude, longitude: place.longitude) != nil {
                        photoIDs.insert(asset.localIdentifier)
                    }
                }
            }
            start = end
        }
    }
}
