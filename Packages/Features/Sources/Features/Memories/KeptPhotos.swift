import Foundation
import Model
import Photos
import Storage

/// The photos of a memory you keep (#290): copied onto the new entry, downscaled, the same as a
/// photo you add by hand. Photos only in iCloud are fetched, since you chose to keep this one.
enum KeptPhotos {
    /// At most this many photos go on one entry.
    static let limit = 4

    /// Copies of the photos with these ids, ready to attach. Ones that can't be loaded are left out.
    static func load(ids: [String]) async -> [ProcessedPhoto] {
        let wanted = Array(ids.prefix(limit))
        return await Task.detached(priority: .utility) {
            wanted.compactMap { id -> ProcessedPhoto? in
                guard let data = imageData(id: id) else { return nil }
                return try? PhotoProcessor.process(data)
            }
        }.value
    }

    /// Loads and attaches the photos to `entry`.
    @MainActor
    static func attach(ids: [String], to entry: Entry, repository: Repository) async {
        let processed = await load(ids: ids)
        guard !processed.isEmpty, !entry.isDeleted, entry.modelContext != nil else { return }
        for photo in processed {
            repository.attach(photo, to: entry)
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
