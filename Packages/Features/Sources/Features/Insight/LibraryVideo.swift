import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Photos
import UniformTypeIdentifiers

/// What the scans look through: photos and, since #299, videos. A video has a place and a time
/// like a photo, so it counts for trips the same way.
enum LibraryAssets {
    /// Every photo and video taken since `date` (all of them when nil), oldest first.
    static func fetch(since date: Date? = nil) -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        var predicates = [
            NSPredicate(
                format: "mediaType == %d || mediaType == %d",
                PHAssetMediaType.image.rawValue,
                PHAssetMediaType.video.rawValue,
            ),
        ]
        if let date {
            predicates.append(NSPredicate(format: "creationDate >= %@", date as NSDate))
        }
        options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        return PHAsset.fetchAssets(with: options)
    }

    /// Whether the asset with this id is a video.
    static func isVideo(id: String) -> Bool {
        PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject?.mediaType == .video
    }
}

/// Videos from the photo library (#299). The scan reads a few frames to tell what a video shows;
/// the frames are only looked at, never kept. Keeping a memory keeps the whole video, re-encoded
/// at a sensible size.
enum LibraryVideo {
    /// Where in a video the scan looks: near the start, the middle and near the end.
    static let framePositions = [0.1, 0.5, 0.9]

    /// The video with this id as an `AVAsset`: only if it's on the phone, unless `download`.
    static func avAsset(id: String, download: Bool) async -> AVAsset? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
              asset.mediaType == .video
        else { return nil }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = download
        options.version = .current
        options.deliveryMode = .highQualityFormat
        let box = await withCheckedContinuation { (continuation: CheckedContinuation<AssetBox, Never>) in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
                continuation.resume(returning: AssetBox(asset: video))
            }
        }
        return box.asset
    }

    /// Carries the library's `AVAsset` out of its callback; it's only read once handed over.
    private final class AssetBox: @unchecked Sendable {
        let asset: AVAsset?

        init(asset: AVAsset?) {
            self.asset = asset
        }
    }

    /// A few frames of the video, about `side` pixels on the long edge, for Vision to read. None
    /// if it's only in iCloud: the scan never downloads.
    static func frames(id: String, side: CGFloat = 1024) async -> [CGImage] {
        guard let video = await avAsset(id: id, download: false),
              let duration = try? await video.load(.duration), duration.seconds > 0
        else { return [] }
        let generator = AVAssetImageGenerator(asset: video)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: side, height: side)
        var frames: [CGImage] = []
        for position in framePositions {
            let time = CMTime(seconds: duration.seconds * position, preferredTimescale: 600)
            if let frame = try? await generator.image(at: time) {
                frames.append(frame.image)
            }
        }
        return frames
    }

    /// A video made ready to keep: the whole video and a poster frame (JPEG) for its picture.
    struct Kept: Sendable {
        let video: Data
        let duration: Double
        let poster: Data
    }

    /// Copies the video with this id, re-encoded as HEVC at most 1080p so a long 4K clip doesn't
    /// take gigabytes, and takes a poster frame. Fetched from iCloud if need be, since you chose
    /// to keep it.
    static func keep(id: String) async -> Kept? {
        guard let video = await avAsset(id: id, download: true) else { return nil }
        let preset = AVAssetExportSession.allExportPresets().contains(AVAssetExportPresetHEVC1920x1080)
            ? AVAssetExportPresetHEVC1920x1080
            : AVAssetExportPreset1920x1080
        guard let session = AVAssetExportSession(asset: video, presetName: preset) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            try await session.export(to: url, as: .mov)
        } catch {
            return nil
        }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let duration = await (try? video.load(.duration).seconds) ?? 0
        guard let poster = await poster(of: video, at: duration * framePositions[0]) else { return nil }
        return Kept(video: data, duration: duration, poster: poster)
    }

    /// One frame of the video as a JPEG, upright, at most the size a kept photo is.
    private static func poster(of video: AVAsset, at seconds: Double) async -> Data? {
        let generator = AVAssetImageGenerator(asset: video)
        generator.appliesPreferredTrackTransform = true
        let side = CGFloat(2048)
        generator.maximumSize = CGSize(width: side, height: side)
        guard let frame = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, frame.image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
