import Foundation
import Testing
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import AuroraCore

/// Photos picked for family members, in place of their emoji.
@Suite struct FamilyPhotoTests {
    private func makeStore() -> FamilyPhotoStore {
        let settingsFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("FamilyPhotoTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("settings.json")
        return FamilyPhotoStore(besideSettingsFile: settingsFile)
    }

    @Test func aSavedPhotoComesBack() throws {
        let store = makeStore()
        defer { try? FileManager.default.removeItem(at: store.folder.deletingLastPathComponent()) }
        let first = try store.save(Data("first".utf8))
        let second = try store.save(Data("second".utf8))
        #expect(first != second)
        #expect(store.data(for: first) == Data("first".utf8))
        #expect(store.data(for: second) == Data("second".utf8))
        #expect(store.data(for: UUID()) == nil)
        #expect(store.folder.lastPathComponent == "Family photos")
    }

    @Test func photosNobodyUsesAreDeleted() throws {
        let store = makeStore()
        defer { try? FileManager.default.removeItem(at: store.folder.deletingLastPathComponent()) }
        let kept = try store.save(Data("Mia".utf8))
        let replaced = try store.save(Data("Mia before".utf8))
        let removedPerson = try store.save(Data("Sam".utf8))
        let other = store.folder.appendingPathComponent("notes.txt")
        try Data("not a photo".utf8).write(to: other)

        let family = [
            FamilyMember(name: "Mia", emoji: "🦄", photoID: kept, color: .orchid),
            FamilyMember(name: "Mom", emoji: "🌟", color: .coral),
        ]
        // A photo saved a moment ago, not yet given to anyone, is kept as well.
        let justSaved = try store.save(Data("Dad".utf8), as: UUID())
        #expect(store.contains(justSaved))
        let removed = store.removeUnused(keeping: family, andAlso: [justSaved])
        #expect(Set(removed) == [replaced, removedPerson])
        #expect(store.contains(justSaved))
        #expect(!store.contains(replaced))
        #expect(store.data(for: kept) != nil)
        #expect(store.data(for: replaced) == nil)
        #expect(store.data(for: removedPerson) == nil)
        #expect(FileManager.default.fileExists(atPath: other.path))
        // With no folder yet, there is nothing to do.
        #expect(makeStore().removeUnused(keeping: []).isEmpty)
    }

    /// Photos are not in a backup, so taking one up keeps the photos this device has.
    @Test func aBackupKeepsThePhotosOnThisDevice() {
        let onDevice = UUID(), elsewhere = UUID(), alsoOnDevice = UUID()
        let isOnDevice: (UUID) -> Bool = { $0 == onDevice || $0 == alsoOnDevice }
        let mia = FamilyMember(name: "Mia", emoji: "🦄", photoID: onDevice, color: .orchid)
        let sam = FamilyMember(name: "Sam", emoji: "🚀", photoID: alsoOnDevice, color: .ocean)
        let mom = FamilyMember(name: "Mom", emoji: "🌟", color: .coral)
        let current = [mia, sam, mom]

        var backupMia = mia
        backupMia.photoID = elsewhere      // picked on the other device
        backupMia.emoji = "🦊"
        var backupSam = sam
        backupSam.photoID = nil            // an emoji on the other device
        var backupMom = mom
        backupMom.photoID = alsoOnDevice   // a photo this device has too
        let newcomer = FamilyMember(name: "Gran", emoji: "👵", photoID: elsewhere, color: .mint)

        let restored = [backupMia, backupSam, backupMom, newcomer].keepingPhotos(from: current, isOnDevice: isOnDevice)
        #expect(restored.map(\.photoID) == [onDevice, alsoOnDevice, alsoOnDevice, elsewhere])
        // Everything else comes from the backup.
        #expect(restored[0].emoji == "🦊")
        #expect(restored.map(\.name) == ["Mia", "Sam", "Mom", "Gran"])
        // Someone left out of the backup is not brought back.
        #expect([backupMom].keepingPhotos(from: current, isOnDevice: isOnDevice).map(\.name) == ["Mom"])
    }

    @Test func aPhotoIsSavedWithTheSettingsAndOlderFilesStillLoad() throws {
        let id = UUID()
        var settings = HubSettings()
        settings.family = [FamilyMember(name: "Mia", emoji: "🦄", photoID: id, color: .orchid)]
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(HubSettings.self, from: data).family[0].photoID == id)

        let older = Data(#"{"family":[{"name":"Mia","emoji":"🦄","color":"orchid"}]}"#.utf8)
        let loaded = try JSONDecoder().decode(HubSettings.self, from: older)
        #expect(loaded.family[0].photoID == nil)
        // Someone without a photo is saved just as before.
        let plain = try JSONEncoder().encode(FamilyMember(name: "Sam", emoji: "🚀", color: .ocean))
        #expect(!String(decoding: plain, as: UTF8.self).contains("photoID"))
    }

    @Test func withoutFacesTheCropIsTheMiddleOrTheTop() {
        // A wide photo keeps its middle.
        #expect(PhotoCrop.square(in: CGSize(width: 400, height: 300)) == CGRect(x: 50, y: 0, width: 300, height: 300))
        // A tall one keeps nearer the top, where a face usually is.
        #expect(PhotoCrop.square(in: CGSize(width: 300, height: 500)) == CGRect(x: 0, y: 40, width: 300, height: 300))
        #expect(PhotoCrop.square(in: CGSize(width: 200, height: 200)) == CGRect(x: 0, y: 0, width: 200, height: 200))
        #expect(PhotoCrop.square(in: .zero) == .zero)
    }

    @Test func theCropTakesInTheFaces() {
        let size = CGSize(width: 1000, height: 800)
        // A small face off to one side gets a square around it, with room for hair and shoulders.
        let face = CGRect(x: 700, y: 200, width: 100, height: 100)
        let crop = PhotoCrop.square(in: size, around: [face])
        #expect(crop.width == crop.height)
        #expect(crop.width == 240)
        #expect(crop.contains(face))
        #expect(abs(crop.midX - face.midX) < 1)
        #expect(crop.midY < face.midY)

        // A face at the edge moves the square inside the photo rather than past it.
        let edge = PhotoCrop.square(in: size, around: [CGRect(x: 950, y: 0, width: 50, height: 60)])
        #expect(edge.maxX == 1000)
        #expect(edge.minY == 0)

        // Faces far apart, or one that fills the photo, take the largest square there is.
        let group = PhotoCrop.square(in: size, around: [CGRect(x: 50, y: 300, width: 80, height: 80), CGRect(x: 850, y: 320, width: 80, height: 80)])
        #expect(group.width == 800)
        #expect(group.minX >= 0 && group.maxX <= 1000)

        // A tiny face in a big photo still gets a square big enough to look sharp.
        let tiny = PhotoCrop.square(in: size, around: [CGRect(x: 500, y: 400, width: 10, height: 10)])
        #expect(tiny.width == 240)
    }

    /// The square is cut in whole pixels, as wide as it is tall, so it is never stretched.
    @Test func theCropIsWholePixels() {
        let crops = [
            PhotoCrop.square(in: CGSize(width: 1200, height: 1600), around: [CGRect(x: 636.8, y: 10.4, width: 256, height: 255.7)]),
            PhotoCrop.square(in: CGSize(width: 1199, height: 801), around: [CGRect(x: 300.3, y: 333.3, width: 77.7, height: 91.1)]),
            PhotoCrop.square(in: CGSize(width: 333, height: 777)),
            PhotoCrop.square(in: CGSize(width: 1001, height: 999)),
        ]
        for crop in crops {
            #expect(crop.width == crop.height)
            for value in [crop.minX, crop.minY, crop.width] {
                #expect(value == value.rounded(), "\(crop) is not in whole pixels")
            }
        }
        #expect(crops[0].maxX <= 1200 && crops[0].minY >= 0)
        #expect(crops[0] == CGRect(x: 483, y: 0, width: 563, height: 563))
    }
}
