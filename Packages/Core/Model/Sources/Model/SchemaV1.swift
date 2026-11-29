import Foundation
import SwiftData

/// Version 1 of the store schema, frozen exactly as the first TestFlight builds wrote it, so
/// SwiftData can recognise a V1 store and migrate it (#299). Never change these types; the live
/// models are the top-level ones in `Models.swift`.
public enum SchemaV1: VersionedSchema {
    public static var versionIdentifier: Schema.Version {
        Schema.Version(1, 0, 0)
    }

    public static var models: [any PersistentModel.Type] {
        [ExperienceCollection.self, Item.self, Entry.self, Photo.self, Trip.self, Tag.self, Person.self]
    }

    @Model
    public final class ExperienceCollection {
        public var id: UUID = UUID()
        public var name: String = ""
        public var icon: String = "star"
        public var accentName: String = ""
        public var kind: CollectionKind = CollectionKind.custom
        public var ratingMode: RatingMode = RatingMode.stars
        public var defaultView: ViewMode = ViewMode.list
        public var itemSource: ItemSource = ItemSource.manual
        public var fieldSchemaJSON: Data?
        public var sortIndex: Int = 0
        public var isHidden: Bool = false
        public var createdAt: Date = Date.now

        @Relationship(deleteRule: .cascade, inverse: \Item.collection)
        public var items: [Item]? = []

        public init(
            name: String = "",
            icon: String = "star",
            kind: CollectionKind = .custom,
            ratingMode: RatingMode = .stars,
            defaultView: ViewMode = .list,
            itemSource: ItemSource = .manual,
            sortIndex: Int = 0,
        ) {
            self.name = name
            self.icon = icon
            self.kind = kind
            self.ratingMode = ratingMode
            self.defaultView = defaultView
            self.itemSource = itemSource
            self.sortIndex = sortIndex
        }
    }

    @Model
    public final class Item {
        public var id: UUID = UUID()
        public var name: String = ""
        public var externalRef: String?
        public var latitude: Double?
        public var longitude: Double?
        public var countryCode: String?
        public var metadataJSON: Data?
        public var rankScore: Double?
        public var createdAt: Date = Date.now
        public var collection: ExperienceCollection?

        @Relationship(deleteRule: .cascade, inverse: \Entry.item)
        public var entries: [Entry]? = []

        public init(name: String = "", externalRef: String? = nil) {
            self.name = name
            self.externalRef = externalRef
        }
    }

    @Model
    public final class Entry {
        public var id: UUID = UUID()
        public var date: Date = Date.now
        public var rating: Double?
        public var notes: String = ""
        public var extraJSON: Data?
        public var item: Item?
        public var trip: Trip?

        @Relationship(deleteRule: .cascade, inverse: \Photo.entry)
        public var photos: [Photo]? = []

        @Relationship(inverse: \Tag.entries)
        public var tags: [Tag]? = []

        @Relationship(inverse: \Person.entries)
        public var people: [Person]? = []

        public init(date: Date = .now, rating: Double? = nil, notes: String = "") {
            self.date = date
            self.rating = rating
            self.notes = notes
        }
    }

    @Model
    public final class Photo {
        public var id: UUID = UUID()
        @Attribute(.externalStorage)
        public var imageData: Data?
        @Attribute(.externalStorage)
        public var thumbnailData: Data?
        public var takenAt: Date?
        public var latitude: Double?
        public var longitude: Double?
        public var entry: Entry?

        public init(imageData: Data? = nil, thumbnailData: Data? = nil, takenAt: Date? = nil) {
            self.imageData = imageData
            self.thumbnailData = thumbnailData
            self.takenAt = takenAt
        }
    }

    @Model
    public final class Trip {
        public var id: UUID = UUID()
        public var name: String = ""
        public var start: Date?
        public var end: Date?

        @Relationship(inverse: \Entry.trip)
        public var entries: [Entry]? = []

        public init(name: String = "", start: Date? = nil, end: Date? = nil) {
            self.name = name
            self.start = start
            self.end = end
        }
    }

    @Model
    public final class Tag {
        public var id: UUID = UUID()
        public var name: String = ""
        public var entries: [Entry]? = []

        public init(name: String = "") {
            self.name = name
        }
    }

    @Model
    public final class Person {
        public var id: UUID = UUID()
        public var name: String = ""
        public var entries: [Entry]? = []

        public init(name: String = "") {
            self.name = name
        }
    }
}
