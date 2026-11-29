import Foundation
import Model
import Photos
import Storage

/// The photos of a memory you keep (#290): copied onto the new entry, downscaled, the same as a
/// photo you add by hand. Its videos are kept whole (#299), re-encoded at a sensible size, with
/// a poster frame for their picture. Ones only in iCloud are fetched, since you chose to keep
/// this one.
enum KeptPhotos {
    /// At most this many photos and videos go on one entry.
    static let limit = 4

    /// A photo or video ready to attach.
    struct Media: Sendable {
        /// The photo, or the video's poster frame.
        let picture: ProcessedPhoto
        var video: LibraryVideo.Kept?
        /// When and where, from the library (a poster frame carries neither).
        var takenAt: Date?
        var latitude: Double?
        var longitude: Double?
    }

    /// Copies of the photos and videos with these ids, ready to attach. Ones that can't be
    /// loaded are left out.
    static func load(ids: [String]) async -> [Media] {
        let wanted = Array(ids.prefix(limit))
        return await Task.detached(priority: .utility) {
            var loaded: [Media] = []
            for id in wanted {
                if let media = await media(id: id) {
                    loaded.append(media)
                }
            }
            return loaded
        }.value
    }

    private static func media(id: String) async -> Media? {
        #if os(iOS)
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
            let place = asset.location?.coordinate
            if asset.mediaType == .video {
                guard let kept = await LibraryVideo.keep(id: id),
                      let poster = try? PhotoProcessor.process(kept.poster)
                else { return nil }
                return Media(
                    picture: poster, video: kept, takenAt: asset.creationDate,
                    latitude: place?.latitude, longitude: place?.longitude,
                )
            }
            guard let data = imageData(id: id), let picture = try? PhotoProcessor.process(data) else { return nil }
            return Media(picture: picture, takenAt: asset.creationDate, latitude: place?.latitude, longitude: place?.longitude)
        #else
            return nil
        #endif
    }

    /// Loads and attaches the photos and videos to `entry`.
    @MainActor
    static func attach(ids: [String], to entry: Entry, repository: Repository) async {
        let loaded = await load(ids: ids)
        guard !loaded.isEmpty, !entry.isDeleted, entry.modelContext != nil else { return }
        for media in loaded {
            let photo = repository.attach(media.picture, to: entry)
            photo.takenAt = photo.takenAt ?? media.takenAt
            photo.latitude = photo.latitude ?? media.latitude
            photo.longitude = photo.longitude ?? media.longitude
            if let video = media.video {
                photo.videoData = video.video
                photo.videoDuration = video.duration
            }
        }
        try? repository.save()
    }

    private static func imageData(id: String) -> Data? {
        #if os(iOS)
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
            let options = PHImageRequestOptions()
            options.isSynchronous = true
            options.isNetworkAccessAllowed = true
            options.version = .current
            let box = DataBox()
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                box.data = data
            }
            return box.data
        #else
            return nil
        #endif
    }

    /// Gathers what the photo library hands back inside its callback.
    private final class DataBox: @unchecked Sendable {
        var data: Data?
    }
}
