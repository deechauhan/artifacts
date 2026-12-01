import Foundation
import ImageIO
import Testing
@testable import Inbox

struct SharedInboxTests {
    private func inbox() -> SharedInbox {
        SharedInbox(folder: FileManager.default.temporaryDirectory.appendingPathComponent("inbox-\(UUID().uuidString)"))
    }

    private func file(_ name: String, contents: String = "photo") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-\(name)")
        try Data(contents.utf8).write(to: url)
        return url
    }

    @Test func whatsSharedWaitsUntilTheAppTakesIt() throws {
        let inbox = inbox()
        #expect(inbox.items().isEmpty)
        let first = try inbox.add(file: file("a.jpg"), isVideo: false, sharedAt: Date(timeIntervalSince1970: 10))
        let second = try inbox.add(file: file("b.mov"), isVideo: true, sharedAt: Date(timeIntervalSince1970: 20))
        #expect(inbox.items().map(\.id) == [first.id, second.id])
        #expect(FileManager.default.fileExists(atPath: inbox.file(of: first).path))
        #expect(inbox.file(of: second).pathExtension == "mov")

        let taken = inbox.take()
        #expect(taken.map(\.id) == [first.id, second.id])
        #expect(inbox.items().isEmpty)
        // The files stay until they've been dealt with.
        #expect(FileManager.default.fileExists(atPath: inbox.file(of: first).path))
        inbox.remove(first)
        #expect(!FileManager.default.fileExists(atPath: inbox.file(of: first).path))
    }

    @Test func whenAndWhereComeFromTheMetadata() {
        let properties: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2024:06:21 18:04:33",
                kCGImagePropertyExifOffsetTimeOriginal: "-07:00",
            ] as [CFString: Any],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 37.7749,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 122.4194,
                kCGImagePropertyGPSLongitudeRef: "W",
            ] as [CFString: Any],
        ]
        let found = PhotoFileMetadata.read(properties)
        #expect(found.takenAt == Date(timeIntervalSince1970: 1_719_018_273))
        #expect(found.latitude == 37.7749)
        #expect(found.longitude == -122.4194)
    }

    @Test func aFileWithoutMetadataHasNoTimeOrPlace() throws {
        let found = try PhotoFileMetadata.read(file("not-an-image.jpg"))
        #expect(found == PhotoFileMetadata())
    }
}
