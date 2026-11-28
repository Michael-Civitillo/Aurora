import Observation
import Photos
import UIKit

/// An album the photo frame can show.
struct PhotoAlbum: Identifiable, Hashable {
    enum Kind: Int, Comparable {
        case favorites, shared, mine

        static func < (lhs: Kind, rhs: Kind) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    let id: String
    let title: String
    let photoCount: Int
    let kind: Kind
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
    private(set) var albums: [PhotoAlbum] = []
    /// The photo each album's slideshow showed last, so a slideshow in order carries on
    /// from there the next time the frame opens.
    @ObservationIgnored var lastShownPhotoIDs: [String: String] = [:]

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
        access = Self.currentAccess()
    }

    func requestAccess() async {
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        refreshAccess()
        loadAlbums()
    }

    /// Favorites, then shared albums, then the family's own albums. Empty albums are left out.
    func loadAlbums() {
        refreshAccess()
        guard canRead else {
            albums = []
            return
        }
        var found: [PhotoAlbum] = []
        func add(_ collections: PHFetchResult<PHAssetCollection>, as kind: PhotoAlbum.Kind) {
            collections.enumerateObjects { collection, _, _ in
                let count = PHAsset.fetchAssets(in: collection, options: Self.photosOnly()).count
                guard count > 0 else { return }
                found.append(PhotoAlbum(
                    id: collection.localIdentifier,
                    title: collection.localizedTitle ?? "Untitled album",
                    photoCount: count,
                    kind: kind
                ))
            }
        }
        add(PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumFavorites, options: nil), as: .favorites)
        add(PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumCloudShared, options: nil), as: .shared)
        add(PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil), as: .mine)
        albums = found.sorted { ($0.kind, $0.title.lowercased()) < ($1.kind, $1.title.lowercased()) }
    }

    /// The photos in an album, oldest first.
    func photoIDs(inAlbum id: String) -> [String] {
        guard canRead,
              let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
        else { return [] }
        var ids: [String] = []
        PHAsset.fetchAssets(in: collection, options: Self.photosOnly()).enumerateObjects { asset, _, _ in
            ids.append(asset.localIdentifier)
        }
        return ids
    }

    /// A photo big enough to fill `size` points, downloaded from iCloud when the iPad only
    /// has a preview. Nil when it cannot be loaded.
    func image(for id: String, filling size: CGSize, scale: CGFloat) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let once = ResumeOnce()
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: target, contentMode: .aspectFill, options: options) { image, info in
                let isPreview = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if isPreview, image != nil { return }   // wait for the full-size photo
                guard once.claim() else { return }
                continuation.resume(returning: image)
            }
        }
    }

    private static func photosOnly() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        return options
    }
}

/// Makes sure a continuation is resumed only once, whichever thread calls first.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !claimed else { return false }
        claimed = true
        return true
    }
}
