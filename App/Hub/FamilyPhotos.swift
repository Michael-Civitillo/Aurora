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
    /// Photos being saved, or saved and not yet given to their person. Clearing out leaves
    /// them alone, so a photo is never deleted on its way to the person it is for.
    private var pending: Set<UUID> = []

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

    /// True when the photo is on this device.
    func isOnDevice(_ id: UUID) -> Bool {
        store.contains(id)
    }

    /// Cuts a square around the faces in a photo picked from the library, shrinks it to the
    /// size a round picture needs, saves it, and hands its id to `use`, which gives it to
    /// the person. Until then, clearing out leaves it alone.
    func add(_ picked: Data, then use: (UUID) -> Void) async throws {
        let id = UUID()
        pending.insert(id)
        defer { pending.remove(id) }
        let store = self.store
        try await Task.detached(priority: .userInitiated) {
            guard let square = FamilyPhotos.square(from: picked) else { throw FamilyPhotoError.unreadable }
            do {
                try store.save(square, as: id)
            } catch {
                throw FamilyPhotoError.notSaved(error.localizedDescription)
            }
        }.value
        use(id)
    }

    /// Deletes the photos nobody in the family uses any more.
    func removeUnused(keeping family: [FamilyMember]) {
        for id in store.removeUnused(keeping: family, andAlso: pending) {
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
        // Whole pixels, as wide as it is tall, so nothing is stretched below.
        let crop = PhotoCrop.square(in: size, around: faces(in: upright))
        guard crop.width > 0, let cropped = upright.cropping(to: crop) else { return nil }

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
    /// The photo was read, but this device could not save it, as when it is out of space.
    case notSaved(String)

    var errorDescription: String? {
        switch self {
        case .unreadable: "That photo couldn't be read. Try another one."
        case .notSaved(let reason): "That photo couldn't be saved. \(reason)"
        }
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
    /// Whose picture it is, which VoiceOver reads for a photo.
    let name: String?
    /// The width of a white ring around the outside, which sets the picture apart from what
    /// is behind it, as on the home board. A photo's ring in their color sits inside it.
    let outline: CGFloat

    init(_ member: FamilyMember, size: CGFloat, emojiFont: Font? = nil, outline: CGFloat = 0) {
        self.init(emoji: member.emoji, photoID: member.photoID, color: member.color, size: size, emojiFont: emojiFont, name: member.name, outline: outline)
    }

    init(emoji: String, photoID: UUID? = nil, color: PaletteColor, size: CGFloat, emojiFont: Font? = nil, name: String? = nil, outline: CGFloat = 0) {
        self.emoji = emoji
        self.photoID = photoID
        self.color = color
        self.size = size
        self.emojiFont = emojiFont
        self.name = name
        self.outline = outline
    }

    var body: some View {
        picture
            .overlay {
                if outline > 0 {
                    Circle().strokeBorder(.white.opacity(0.7), lineWidth: outline)
                }
            }
    }

    @ViewBuilder
    private var picture: some View {
        if let photo = hub.familyPhotos.image(for: photoID) {
            Image(uiImage: photo)
                .renderingMode(.original)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                // Thick enough to read as their color even on the smallest pictures.
                .overlay(Circle().inset(by: outline).strokeBorder(Color(color), lineWidth: min(4, max(2, size * 0.07))))
                .accessibilityLabel(name.map { $0.isEmpty ? "Photo" : "Photo of \($0)" } ?? "Photo")
        } else {
            Text(emoji)
                .font(emojiFont ?? .system(size: size * 0.54))
                // The circle stays the size it is, so its emoji can only grow so far.
                .capsTextSize()
                .frame(width: size, height: size)
                .background(Color(color), in: Circle())
        }
    }
}
