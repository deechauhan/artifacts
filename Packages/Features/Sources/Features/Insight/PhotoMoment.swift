import Foundation
import Geo
import Storage

/// A handful of photos taken close together in time and place: a coffee, a dinner, a flight,
/// a film (#267). Finer than a `VisitCluster`, which spans days and tens of kilometres.
struct PhotoMoment: Identifiable, Equatable, Codable {
    /// The first photo's id, stable between scans.
    let id: String
    let start: Date
    let end: Date
    /// The average place of its photos.
    let centre: GeoPoint
    /// Every photo in it, oldest first.
    let photoIDs: [String]

    enum CodingKeys: String, CodingKey {
        case id, start, end, photoIDs, latitude, longitude
    }

    init(id: String, start: Date, end: Date, centre: GeoPoint, photoIDs: [String]) {
        self.id = id
        self.start = start
        self.end = end
        self.centre = centre
        self.photoIDs = photoIDs
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: values.decode(String.self, forKey: .id),
            start: values.decode(Date.self, forKey: .start),
            end: values.decode(Date.self, forKey: .end),
            centre: GeoPoint(
                longitude: values.decode(Double.self, forKey: .longitude),
                latitude: values.decode(Double.self, forKey: .latitude),
            ),
            photoIDs: values.decode([String].self, forKey: .photoIDs),
        )
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(start, forKey: .start)
        try values.encode(end, forKey: .end)
        try values.encode(photoIDs, forKey: .photoIDs)
        try values.encode(centre.latitude, forKey: .latitude)
        try values.encode(centre.longitude, forKey: .longitude)
    }

    /// Up to `count` photos spread through the moment, first and last included: what gets looked
    /// at. One sample is the middle photo (spreading one would divide by zero, #284).
    func samples(_ count: Int = 3) -> [String] {
        guard count > 0, !photoIDs.isEmpty else { return [] }
        guard photoIDs.count > count else { return photoIDs }
        guard count > 1 else { return [photoIDs[photoIDs.count / 2]] }
        let step = Double(photoIDs.count - 1) / Double(count - 1)
        return (0 ..< count).map { photoIDs[Int((Double($0) * step).rounded())] }
    }
}

/// Groups photos into moments: a photo joins the moment before it unless more than
/// `maximumGap` has passed since that moment's last photo, or it's more than `maximumDistance`
/// from the moment's centre. A single photo is a moment too (one photo of a flat white is
/// enough to remember a café).
enum MomentGrouper {
    static let maximumGap: TimeInterval = 2 * 3600
    /// In kilometres.
    static let maximumDistance = 0.3

    /// The moments in `sightings` (any order), earliest first.
    static func moments(
        from sightings: [PhotoSighting],
        maximumGap: TimeInterval = maximumGap,
        maximumDistance: Double = maximumDistance,
    ) -> [PhotoMoment] {
        var moments: [PhotoMoment] = []
        var current: [PhotoSighting] = []
        for sighting in sightings.sorted(by: { $0.date < $1.date }) {
            if let last = current.last,
               sighting.date.timeIntervalSince(last.date) <= maximumGap,
               VisitClusterer.kilometres(from: centre(of: current), to: sighting.point) <= maximumDistance
            {
                current.append(sighting)
            } else {
                if let moment = moment(from: current) {
                    moments.append(moment)
                }
                current = [sighting]
            }
        }
        if let moment = moment(from: current) {
            moments.append(moment)
        }
        return moments
    }

    private static func moment(from sightings: [PhotoSighting]) -> PhotoMoment? {
        guard let first = sightings.first, let last = sightings.last else { return nil }
        return PhotoMoment(
            id: first.id,
            start: first.date,
            end: last.date,
            centre: centre(of: sightings),
            photoIDs: sightings.map(\.id),
        )
    }

    private static func centre(of sightings: [PhotoSighting]) -> GeoPoint {
        let count = Double(max(sightings.count, 1))
        return GeoPoint(
            longitude: sightings.map(\.point.longitude).reduce(0, +) / count,
            latitude: sightings.map(\.point.latitude).reduce(0, +) / count,
        )
    }
}
