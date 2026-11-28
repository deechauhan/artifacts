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
}
