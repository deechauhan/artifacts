import AVFoundation
import Foundation
import Geo
import Inbox
import Photos
import Storage

/// What photos shared to Artifacts became when they couldn't be matched to a moment it
/// recognises (#300): a draft for quick-log, with the photos and when they were taken.
struct SharedDraft: Identifiable, Equatable {
    let id = UUID()
    let photos: [ProcessedPhoto]
    let date: Date?
}

/// Takes what was shared to Artifacts (#300). Each photo is found in the photo library by when and
/// where it was taken, the moment round it (the same place, within a couple of hours) is read as
/// the photo scan reads moments, and what it finds is offered first in the Journal's memories,
/// with the rest of that moment's photos. Whatever can't be matched or recognised (no access to
/// the library, a photo saved from elsewhere, a moment with nothing to keep) becomes one draft
/// for quick-log, with its photos.
@MainActor
enum SharedPhotoIntake {
    struct Outcome: Equatable {
        /// Moments offered in the memories.
        var offered = 0
        var draft: SharedDraft?
    }

    /// How moments are found, read and photos kept: PhotoKit in the app, stand-ins in tests.
    struct Reader {
        var moment: @MainActor (SharedItem) async -> PhotoMoment?
        var analyze: @MainActor (PhotoMoment) async -> InsightFinding?
        var keep: @MainActor (SharedItem, URL) async -> ProcessedPhoto?
    }

    /// Takes everything waiting in `inbox`, offers what it can to `scanner` and drafts the rest.
    static func take(from inbox: SharedInbox, scanner: MemoryScanner, reader: Reader = .photoKit) async -> Outcome {
        var outcome = Outcome()
        var photos: [ProcessedPhoto] = []
        var dates: [Date] = []
        for item in inbox.take() {
            if let moment = await reader.moment(item), let finding = await reader.analyze(moment) {
                scanner.offer(finding)
                outcome.offered += 1
            } else if let photo = await reader.keep(item, inbox.file(of: item)) {
                photos.append(photo)
                if let date = item.takenAt ?? photo.takenAt {
                    dates.append(date)
                }
            }
            inbox.remove(item)
        }
        if !photos.isEmpty {
            outcome.draft = SharedDraft(photos: photos, date: dates.min())
        }
        return outcome
    }
}

extension SharedPhotoIntake.Reader {
    static let photoKit = SharedPhotoIntake.Reader(
        moment: { item in await SharedMoments.moment(of: item) },
        analyze: { moment in
            var analyzer = MomentAnalyzer()
            analyzer.downloads = await CloudPhotos.mayDownload()
            if case let .finding(finding) = await analyzer.analyze(moment).outcome {
                return finding
            }
            return nil
        },
        keep: { item, file in await SharedMoments.keep(file, isVideo: item.isVideo) },
    )
}

/// Finding a shared photo's moment in the library, and keeping a copy of one that has none.
enum SharedMoments {
    /// A photo taken within this of the shared one's time is taken to be it.
    static let sameMoment: TimeInterval = 2
    /// How far either side of it the moment's other photos are looked for.
    static let around: TimeInterval = 3 * 3600

    /// The moment the shared photo belongs to, or nil without access to the library, or when it
    /// isn't in it with a time and place.
    static func moment(of item: SharedItem) async -> PhotoMoment? {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited, let taken = item.takenAt else { return nil }
        let sighting = SharedSighting(item: item)
        return await Task.detached(priority: .userInitiated) {
            guard let asset = Self.asset(for: sighting, taken: taken), asset.location != nil else { return nil }
            let sightings = Self.sightings(from: taken.addingTimeInterval(-around), to: taken.addingTimeInterval(around))
            return MomentGrouper.moments(from: sightings).first { $0.photoIDs.contains(asset.localIdentifier) }
        }.value
    }

    /// What's needed of a shared item off the main actor.
    struct SharedSighting {
        let isVideo: Bool
        let point: GeoPoint?

        init(item: SharedItem) {
            isVideo = item.isVideo
            point = item.latitude.flatMap { latitude in
                item.longitude.map { GeoPoint(longitude: $0, latitude: latitude) }
            }
        }
    }

    /// The library's photo taken at `taken`, the nearest to where the shared one was if more than one.
    private static func asset(for sighting: SharedSighting, taken: Date) -> PHAsset? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "creationDate >= %@ AND creationDate <= %@",
            taken.addingTimeInterval(-sameMoment) as NSDate,
            taken.addingTimeInterval(sameMoment) as NSDate,
        )
        let found = PHAsset.fetchAssets(with: sighting.isVideo ? .video : .image, options: options)
        var candidates: [PHAsset] = []
        found.enumerateObjects { asset, _, _ in candidates.append(asset) }
        guard let point = sighting.point else { return candidates.first }
        return candidates.min { first, second in
            distance(first, to: point) < distance(second, to: point)
        }
    }

    private static func distance(_ asset: PHAsset, to point: GeoPoint) -> Double {
        guard let location = asset.location else { return .infinity }
        return VisitClusterer.kilometres(
            from: GeoPoint(longitude: location.coordinate.longitude, latitude: location.coordinate.latitude),
            to: point,
        )
    }

    /// Every photo and video with a place taken between `start` and `end`.
    private static func sightings(from start: Date, to end: Date) -> [PhotoSighting] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@", start as NSDate, end as NSDate)
        var sightings: [PhotoSighting] = []
        for type in [PHAssetMediaType.image, .video] {
            PHAsset.fetchAssets(with: type, options: options).enumerateObjects { asset, _, _ in
                guard let created = asset.creationDate, let location = asset.location else { return }
                sightings.append(PhotoSighting(
                    id: asset.localIdentifier,
                    date: created,
                    point: GeoPoint(longitude: location.coordinate.longitude, latitude: location.coordinate.latitude),
                ))
            }
        }
        return sightings
    }

    /// A kept copy of the shared file: the photo downscaled, or a video's opening frame.
    static func keep(_ file: URL, isVideo: Bool) async -> ProcessedPhoto? {
        let data: Data? = if isVideo {
            await poster(of: file)
        } else {
            try? Data(contentsOf: file)
        }
        guard let data else { return nil }
        return await Task.detached(priority: .userInitiated) { try? PhotoProcessor.process(data) }.value
    }

    private static func poster(of file: URL) async -> Data? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        generator.appliesPreferredTrackTransform = true
        guard let image = try? await generator.image(at: .zero).image else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
