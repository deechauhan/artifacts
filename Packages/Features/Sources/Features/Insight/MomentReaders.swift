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
    /// the video (#299). Nothing if it's only in iCloud.
    static func pictures(id: String) async -> [CGImage] {
        #if os(iOS)
            if LibraryAssets.isVideo(id: id) {
                return await LibraryVideo.frames(id: id)
            }
        #endif
        return await image(id: id).map { [$0] } ?? []
    }

    /// The photo with this id, about `side` points on its long side, if it's on the phone (photos
    /// only in iCloud are skipped: the scan never downloads).
    static func image(id: String, side: CGFloat = 1024) async -> CGImage? {
        #if os(iOS)
            await Task.detached(priority: .utility) {
                let assets = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
                guard let asset = assets.firstObject else { return nil }
                let options = PHImageRequestOptions()
                options.isSynchronous = true
                options.deliveryMode = .highQualityFormat
                options.resizeMode = .fast
                options.isNetworkAccessAllowed = false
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
            }.value
        #else
            nil
        #endif
    }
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
