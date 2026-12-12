import AuroraCore
import ImageIO
import SwiftUI
import UIKit
import Vision

/// The photos picked for family members, read from `FamilyPhotoStore` and kept in memory
/// once read. A photo never changes under its id, so nothing read needs reading again.
@MainActor
final class FamilyPhotos {
    private let store: FamilyPhotoStore
    private var images: [UUID: UIImage] = [:]
    /// Ids with no file on this device, such as one in a backup taken up from another, so a
    /// missing photo is looked for once rather than at every redraw.
    private var missing: Set<UUID> = []

    init(store: FamilyPhotoStore) {
        self.store = store
    }

    /// The photo with this id, or nil when there is none on this device.
    func image(for id: UUID?) -> UIImage? {
        guard let id else { return nil }
        if let image = images[id] { return image }
        guard !missing.contains(id) else { return nil }
        guard let data = store.data(for: id), let image = UIImage(data: data) else {
            missing.insert(id)
            return nil
        }
        images[id] = image
        return image
    }

    /// True when this person's photo is on this device, so it shows in place of their emoji.
    func hasPhoto(_ member: FamilyMember) -> Bool {
        image(for: member.photoID) != nil
    }

    /// Cuts a square around the faces in a photo picked from the library, shrinks it to the
    /// size a round picture needs, and saves it. Returns the id to give the person.
    func add(_ picked: Data) async throws -> UUID {
        let store = self.store
        return try await Task.detached(priority: .userInitiated) {
            guard let square = FamilyPhotos.square(from: picked) else { throw FamilyPhotoError.unreadable }
            return try store.save(square)
        }.value
    }

    /// Deletes the photos nobody in the family uses any more.
    func removeUnused(keeping family: [FamilyMember]) {
        for id in store.removeUnused(keeping: family) {
            images[id] = nil
        }
    }

    /// A JPEG square at most `side` pixels across, around the faces in the photo, or the
    /// middle or top of it when it has none.
    nonisolated static func square(from data: Data, side maxSide: CGFloat = 400) -> Data? {
        // Read upright and no bigger than needed, which spares the memory a full-size
        // photo from a modern camera would take, and finds faces quickly.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        let size = CGSize(width: upright.width, height: upright.height)
        let crop = PhotoCrop.square(in: size, around: faces(in: upright)).integral
        guard let cropped = upright.cropping(to: crop), crop.width > 0 else { return nil }

        let side = min(maxSide, crop.width)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            // A see-through picture gets white behind it rather than black.
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            UIImage(cgImage: cropped).draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return square.jpegData(compressionQuality: 0.8)
    }

    /// The faces in a picture, in its own coordinates with the origin at the top left.
    nonisolated private static func faces(in image: CGImage) -> [CGRect] {
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        return (request.results ?? []).map { face in
            // Vision measures from 0 to 1, starting at the bottom left.
            let box = face.boundingBox
            return CGRect(x: box.minX * width, y: (1 - box.maxY) * height, width: box.width * width, height: box.height * height)
        }
    }
}

enum FamilyPhotoError: LocalizedError {
    case unreadable

    var errorDescription: String? {
        "That photo couldn't be read. Try another one."
    }
}

/// Someone's picture on their color: the photo picked for them on this device, or else
/// their emoji. A photo gets a ring in their color, so it still says whose events are whose.
struct MemberAvatar: View {
    @Environment(HubModel.self) private var hub
    let emoji: String
    let photoID: UUID?
    let color: PaletteColor
    let size: CGFloat
    /// The emoji's size, set by each place to suit its circle. Nil makes it about half the circle.
    let emojiFont: Font?

    init(_ member: FamilyMember, size: CGFloat, emojiFont: Font? = nil) {
        self.init(emoji: member.emoji, photoID: member.photoID, color: member.color, size: size, emojiFont: emojiFont)
    }

    init(emoji: String, photoID: UUID? = nil, color: PaletteColor, size: CGFloat, emojiFont: Font? = nil) {
        self.emoji = emoji
        self.photoID = photoID
        self.color = color
        self.size = size
        self.emojiFont = emojiFont
    }

    var body: some View {
        if let photo = hub.familyPhotos.image(for: photoID) {
            Image(uiImage: photo)
                .renderingMode(.original)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color(color), lineWidth: max(2, size * 0.06)))
                .accessibilityLabel("Photo")
        } else {
            Text(emoji)
                .font(emojiFont ?? .system(size: size * 0.54))
                .frame(width: size, height: size)
                .background(Color(color), in: Circle())
        }
    }
}
