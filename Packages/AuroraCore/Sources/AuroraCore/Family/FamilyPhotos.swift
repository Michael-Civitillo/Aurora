import Foundation
#if canImport(CoreGraphics)
// On Apple platforms CGRect's members come from CoreGraphics; on Linux, from Foundation.
import CoreGraphics
#endif

/// Keeps the photos picked for family members, each a small square JPEG named by the id in
/// `FamilyMember.photoID`. They sit in a folder beside the settings file rather than in the
/// settings, so the settings and their iCloud backup stay small.
public struct FamilyPhotoStore: Sendable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// The folder beside a settings file, so the demo family's photos stay with the demo's settings.
    public init(besideSettingsFile file: URL) {
        self.init(folder: file.deletingLastPathComponent().appendingPathComponent("Family photos", isDirectory: true))
    }

    public func fileURL(for id: UUID) -> URL {
        folder.appendingPathComponent(id.uuidString + ".jpg")
    }

    /// Saves a photo under a new id. A changed photo always gets a new id, so nothing that
    /// showed the old one can mistake it for the new.
    @discardableResult
    public func save(_ data: Data, as id: UUID = UUID()) throws -> UUID {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: fileURL(for: id), options: .atomic)
        return id
    }

    /// True when the photo is on this device.
    public func contains(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(for: id).path)
    }

    /// The saved photo, or nil when there is none, as on a device that took up a backup
    /// from another.
    public func data(for id: UUID) -> Data? {
        try? Data(contentsOf: fileURL(for: id))
    }

    /// Deletes the photos nobody in the family uses any more, such as one that was replaced
    /// or belonged to someone removed. `others` are kept too, such as a photo saved a moment
    /// ago and not yet given to its person. Files it did not name are left alone.
    @discardableResult
    public func removeUnused(keeping family: [FamilyMember], andAlso others: Set<UUID> = []) -> [UUID] {
        let used = Set(family.compactMap(\.photoID)).union(others)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        var removed: [UUID] = []
        for name in names where name.hasSuffix(".jpg") {
            guard let id = UUID(uuidString: String(name.dropLast(4))), !used.contains(id) else { continue }
            try? FileManager.default.removeItem(at: fileURL(for: id))
            removed.append(id)
        }
        return removed
    }
}

extension Array where Element == FamilyMember {
    /// A family taken up from a backup, with the photos this device has for its people.
    /// Photos stay on the device they were picked on and are not part of a backup, so
    /// where the backup's photo for someone is not on this device, they keep the photo
    /// they had here. Taking up a backup never loses a photo.
    public func keepingPhotos(from current: [FamilyMember], isOnDevice: (UUID) -> Bool) -> [FamilyMember] {
        var here: [UUID: UUID] = [:]
        for member in current {
            if let photo = member.photoID, isOnDevice(photo) {
                here[member.id] = photo
            }
        }
        return map { member in
            guard let photo = here[member.id], !(member.photoID.map(isOnDevice) ?? false) else { return member }
            var kept = member
            kept.photoID = photo
            return kept
        }
    }
}

/// Where to cut a square for a round picture out of a photo, so a face is not cut off
/// the way a plain middle square can cut it.
public enum PhotoCrop {
    /// The square to keep, in whole pixels of the photo with the origin at the top left.
    /// With faces, the square takes in their heads and shoulders. Without, it is the middle
    /// of a wide photo, or the upper part of a tall one, where a face usually is.
    public static func square(in size: CGSize, around faces: [CGRect] = []) -> CGRect {
        let width = size.width.rounded(.down)
        let height = size.height.rounded(.down)
        guard width > 0, height > 0 else { return .zero }
        let shortest = min(width, height)
        guard let first = faces.first else {
            let spare = height - shortest
            let y = height > width ? spare * 0.2 : spare / 2
            return CGRect(x: ((width - shortest) / 2).rounded(.down), y: y.rounded(.down), width: shortest, height: shortest)
        }
        let together = faces.dropFirst().reduce(first) { $0.union($1) }
        // A face takes up a little under half the square, leaving room for hair and shoulders.
        let side = min(shortest, max(max(together.width, together.height) * 2.2, shortest * 0.3)).rounded(.down)
        // A little above the middle of the faces, since there is more hair above than chin below.
        let centerY = together.midY - side * 0.05
        let x = min(max((together.midX - side / 2).rounded(), 0), width - side)
        let y = min(max((centerY - side / 2).rounded(), 0), height - side)
        return CGRect(x: x, y: y, width: side, height: side)
    }
}
