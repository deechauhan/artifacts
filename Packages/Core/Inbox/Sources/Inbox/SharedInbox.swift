import Foundation
import ImageIO

/// A photo or video shared to Artifacts from another app (#300): the file, and when and where it
/// was taken as far as the file says.
public struct SharedItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    /// The copy in the inbox, by name.
    public let fileName: String
    public let isVideo: Bool
    /// When it was taken (its metadata), else nil.
    public let takenAt: Date?
    public let latitude: Double?
    public let longitude: Double?
    /// When it was shared.
    public let sharedAt: Date

    public init(
        id: UUID = UUID(),
        fileName: String,
        isVideo: Bool,
        takenAt: Date?,
        latitude: Double?,
        longitude: Double?,
        sharedAt: Date = .now,
    ) {
        self.id = id
        self.fileName = fileName
        self.isVideo = isVideo
        self.takenAt = takenAt
        self.latitude = latitude
        self.longitude = longitude
        self.sharedAt = sharedAt
    }
}

/// Where the share extension leaves what's shared, for the app to pick up the next time it opens
/// (#300): a folder in the app group both can reach, a copy of each file and a small note of what
/// it is. The extension never touches the app's data; the app takes the items and clears them.
public struct SharedInbox: Sendable {
    /// The app group the app and its share extension share.
    public static let appGroup = "group.app.artifacts.Artifacts"

    public let folder: URL

    /// The inbox in the app group, or nil where the group isn't there (unsigned builds, tests).
    public static var shared: SharedInbox? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
            .map { SharedInbox(folder: $0.appendingPathComponent("Inbox", isDirectory: true)) }
    }

    public init(folder: URL) {
        self.folder = folder
    }

    private var notes: URL {
        folder.appendingPathComponent("items.json")
    }

    /// What's waiting, oldest first.
    public func items() -> [SharedItem] {
        guard let data = try? Data(contentsOf: notes),
              let items = try? JSONDecoder().decode([SharedItem].self, from: data)
        else { return [] }
        return items.sorted { $0.sharedAt < $1.sharedAt }
    }

    /// The file for `item`.
    public func file(of item: SharedItem) -> URL {
        folder.appendingPathComponent(item.fileName)
    }

    /// Copies `file` into the inbox and notes it, with when and where it was taken: `metadata`
    /// where the caller read it (a video's, with AVFoundation), else what a photo's own says.
    @discardableResult
    public func add(
        file: URL,
        isVideo: Bool,
        metadata: PhotoFileMetadata? = nil,
        sharedAt: Date = .now,
    ) throws -> SharedItem {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = UUID()
        let name = id.uuidString + (file.pathExtension.isEmpty ? "" : ".\(file.pathExtension)")
        try FileManager.default.copyItem(at: file, to: folder.appendingPathComponent(name))
        let found = metadata ?? (isVideo ? PhotoFileMetadata() : PhotoFileMetadata.read(file))
        let item = SharedItem(
            id: id,
            fileName: name,
            isVideo: isVideo,
            takenAt: found.takenAt,
            latitude: found.latitude,
            longitude: found.longitude,
            sharedAt: sharedAt,
        )
        try write(items() + [item])
        return item
    }

    /// Hands over everything waiting and clears the notes; the files stay until `remove(_:)`.
    public func take() -> [SharedItem] {
        let waiting = items()
        try? write([])
        return waiting
    }

    /// Deletes `item`'s file once it's been dealt with.
    public func remove(_ item: SharedItem) {
        try? FileManager.default.removeItem(at: file(of: item))
    }

    private func write(_ items: [SharedItem]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(items).write(to: notes, options: .atomic)
    }
}

/// When and where a photo was taken, from its EXIF and GPS metadata.
public struct PhotoFileMetadata: Equatable, Sendable {
    public var takenAt: Date?
    public var latitude: Double?
    public var longitude: Double?

    public init(takenAt: Date? = nil, latitude: Double? = nil, longitude: Double? = nil) {
        self.takenAt = takenAt
        self.latitude = latitude
        self.longitude = longitude
    }

    public static func read(_ file: URL) -> PhotoFileMetadata {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return PhotoFileMetadata() }
        return read(properties)
    }

    static func read(_ properties: [CFString: Any]) -> PhotoFileMetadata {
        var found = PhotoFileMetadata()
        if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let original = exif[kCGImagePropertyExifDateTimeOriginal] as? String
        {
            let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String
            found.takenAt = exifDate(original, offset: offset)
        }
        if let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           let latitude = gps[kCGImagePropertyGPSLatitude] as? Double,
           let longitude = gps[kCGImagePropertyGPSLongitude] as? Double
        {
            let south = (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S"
            let west = (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W"
            found.latitude = south ? -latitude : latitude
            found.longitude = west ? -longitude : longitude
        }
        return found
    }

    /// "2024:06:21 18:04:33", with its offset ("+01:00") when there is one; else read as local time.
    static func exifDate(_ text: String, offset: String?) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if let offset {
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ssXXXXX"
            return formatter.date(from: text + offset)
        }
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.timeZone = .current
        return formatter.date(from: text)
    }
}
