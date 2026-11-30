import CoreGraphics
import Foundation
import Geo
import MapKit
import Photos
import Vision
#if os(iOS)
    import UIKit
#endif

/// Reads what a photo shows and any text in it, with Vision, on the phone (#267).
enum PhotoReader {
    /// The labels Vision gives a picture (0...1), and the lines of text it reads.
    static func read(_ image: CGImage) async -> (labels: [String: Double], text: [String]) {
        var labels: [String: Double] = [:]
        if let observations = try? await ClassifyImageRequest().perform(on: image) {
            for observation in observations where observation.confidence >= 0.1 {
                labels[observation.identifier] = Double(observation.confidence)
            }
        }
        var recognize = RecognizeTextRequest()
        recognize.recognitionLevel = .accurate
        let text = await (try? recognize.perform(on: image))?
            .compactMap { $0.topCandidates(1).first?.string } ?? []
        return (labels, text)
    }

    /// What there is to read of the photo or video with this id: the photo, or a few frames of
    /// the video (#299). One kept only in iCloud (#306) is read from a copy downloaded from iCloud
    /// when `download`, else from the small preview Photos keeps on the phone; a video there, from
    /// its still frame.
    static func pictures(id: String, download: Bool = false, onDownload: (@Sendable () -> Void)? = nil) async -> [Picture] {
        #if os(iOS)
            if LibraryAssets.isVideo(id: id) {
                let frames = await LibraryVideo.frames(id: id)
                if !frames.isEmpty {
                    return frames.map { Picture(image: $0, source: .onPhone) }
                }
            }
        #endif
        return await image(id: id, download: download, onDownload: onDownload).map { [$0] } ?? []
    }

    /// The photo (or a video's still frame) with this id, about `side` pixels on its long side:
    /// the copy on the phone; else, if `download`, one fetched from iCloud at that size (not the
    /// original); else the small preview Photos keeps even when the photo is in iCloud.
    static func image(
        id: String,
        side: CGFloat = 1024,
        download: Bool = false,
        onDownload: (@Sendable () -> Void)? = nil,
    ) async -> Picture? {
        #if os(iOS)
            await Task.detached(priority: .utility) {
                guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
                if let image = request(asset, side: side, mode: .highQualityFormat, network: false) {
                    return Picture(image: image, source: .onPhone)
                }
                if download {
                    onDownload?()
                }
                if download, let image = request(asset, side: side, mode: .highQualityFormat, network: true) {
                    return Picture(image: image, source: .downloaded)
                }
                if let image = request(asset, side: side, mode: .fastFormat, network: false) {
                    return Picture(image: image, source: .preview)
                }
                return nil
            }.value
        #else
            nil
        #endif
    }

    #if os(iOS)
        /// One picture of `asset`, on this thread.
        private static func request(
            _ asset: PHAsset,
            side: CGFloat,
            mode: PHImageRequestOptionsDeliveryMode,
            network: Bool,
        ) -> CGImage? {
            let options = PHImageRequestOptions()
            options.isSynchronous = true
            options.deliveryMode = mode
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = network
            let box = ImageBox()
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: side, height: side),
                contentMode: .aspectFit,
                options: options,
            ) { image, _ in
                box.image = image?.cgImage
            }
            return box.image
        }
    #endif
}

/// A picture to read, and where it came from (#306).
struct Picture: @unchecked Sendable {
    enum Source: Sendable {
        /// The photo itself, on the phone.
        case onPhone
        /// A copy downloaded from iCloud.
        case downloaded
        /// The small preview Photos keeps on the phone.
        case preview
    }

    let image: CGImage
    let source: Source
}

/// A holder for what the photo library hands back inside its callback.
private final class ImageBox: @unchecked Sendable {
    var image: CGImage?
}

/// Looks up points of interest near a moment with MapKit (#267): only what's within a short walk,
/// and only the kinds keepsakes care about. What's sent is the point, never a photo.
enum NearbyPlaces {
    static let radius = 120.0

    static func around(_ point: GeoPoint) async -> [NearbyPlace] {
        let centre = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        let request = MKLocalPointsOfInterestRequest(center: centre, radius: radius)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [
            .cafe, .bakery, .restaurant, .brewery, .winery, .nightlife, .airport, .movieTheater,
        ])
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
        let here = CLLocation(latitude: point.latitude, longitude: point.longitude)
        return response.mapItems
            .compactMap { item -> NearbyPlace? in
                guard let name = item.name, !name.isEmpty else { return nil }
                return NearbyPlace(
                    name: name,
                    kind: kind(of: item.pointOfInterestCategory),
                    metres: item.location.distance(from: here),
                )
            }
            .sorted { $0.metres < $1.metres }
    }

    static func kind(of category: MKPointOfInterestCategory?) -> NearbyKind {
        switch category {
        case .cafe?: .cafe
        case .bakery?: .bakery
        case .restaurant?: .restaurant
        case .brewery?, .winery?, .nightlife?: .bar
        case .airport?: .airport
        case .movieTheater?: .cinema
        default: .other
        }
    }
}
