import Foundation
import Model

public extension Repository {
    /// The photo that stands for `item` (#282): the one you chose, if it's still there, else the
    /// newest photo of its newest entry that has one. Nil when it has no photos.
    func coverPhoto(of item: Item) -> Photo? {
        let photos = (item.entries ?? [])
            .sorted { $0.date > $1.date }
            .flatMap { photos(of: $0).reversed() }
            .filter { $0.thumbnailData != nil }
        if let chosen = item.placeMetadata.coverPhotoID, let photo = photos.first(where: { $0.id == chosen }) {
            return photo
        }
        return photos.first
    }

    /// Chooses `photo` as `item`'s cover, or with nil goes back to the newest photo.
    func setCover(_ photo: Photo?, for item: Item) throws {
        var metadata = item.placeMetadata
        metadata.coverPhotoID = photo?.id
        item.metadataJSON = try? JSONEncoder().encode(metadata)
        try save()
    }
}

public extension Item {
    /// The id of the photo chosen as the cover, if one was (it may since have been deleted).
    var chosenCoverID: UUID? {
        placeMetadata.coverPhotoID
    }

    /// A picture kept from Wikimedia Commons (#282), shown when it has no photo of its own.
    var picture: Data? {
        placeMetadata.picture
    }

    /// Its credit, e.g. "Flag: Public domain, Wikimedia Commons", and its page.
    var pictureCredit: String? {
        placeMetadata.pictureCredit
    }

    var pictureSource: URL? {
        placeMetadata.pictureSource
    }
}

public extension Repository {
    /// Keeps a picture from Wikimedia Commons for `item`, with its credit and page (#282).
    func setPicture(_ data: Data, credit: String, source: URL, for item: Item) throws {
        var metadata = item.placeMetadata
        metadata.picture = data
        metadata.pictureCredit = credit
        metadata.pictureSource = source
        item.metadataJSON = try? JSONEncoder().encode(metadata)
        try save()
    }

    /// Takes the picture off again.
    func removePicture(from item: Item) throws {
        var metadata = item.placeMetadata
        metadata.picture = nil
        metadata.pictureCredit = nil
        metadata.pictureSource = nil
        item.metadataJSON = try? JSONEncoder().encode(metadata)
        try save()
    }
}
