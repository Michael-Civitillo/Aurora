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
    public func save(_ data: Data) throws -> UUID {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = UUID()
        try data.write(to: fileURL(for: id), options: .atomic)
        return id
    }

    /// The saved photo, or nil when there is none, as on a device that took up a backup
    /// from another.
    public func data(for id: UUID) -> Data? {
        try? Data(contentsOf: fileURL(for: id))
    }

    /// Deletes the photos nobody in the family uses any more, such as one that was replaced
    /// or belonged to someone removed. Files it did not name are left alone.
    @discardableResult
    public func removeUnused(keeping family: [FamilyMember]) -> [UUID] {
        let used = Set(family.compactMap(\.photoID))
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

/// Where to cut a square for a round picture out of a photo, so a face is not cut off
/// the way a plain middle square can cut it.
public enum PhotoCrop {
    /// The square to keep, in the photo's own coordinates with the origin at the top left.
    /// With faces, the square takes in their heads and shoulders. Without, it is the middle
    /// of a wide photo, or the upper part of a tall one, where a face usually is.
    public static func square(in size: CGSize, around faces: [CGRect] = []) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let shortest = min(size.width, size.height)
        guard let first = faces.first else {
            let y = size.height > size.width ? (size.height - shortest) * 0.2 : (size.height - shortest) / 2
            return CGRect(x: (size.width - shortest) / 2, y: y, width: shortest, height: shortest)
        }
        let together = faces.dropFirst().reduce(first) { $0.union($1) }
        // A face takes up a little under half the square, leaving room for hair and shoulders.
        let side = min(shortest, max(max(together.width, together.height) * 2.2, shortest * 0.3))
        // A little above the middle of the faces, since there is more hair above than chin below.
        let centerY = together.midY - side * 0.05
        let x = min(max(together.midX - side / 2, 0), size.width - side)
        let y = min(max(centerY - side / 2, 0), size.height - side)
        return CGRect(x: x, y: y, width: side, height: side)
    }
}
