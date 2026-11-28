import Foundation
import Geo

/// Where you actually live, as a place (#277): the centre of the most-photographed home ground.
/// Trips inside your home country count when they're far from it (a weekend in Edinburgh when you
/// live in London), and visits near it never do.
public enum HomeBase {
    /// How far from the base a visit has to be to be a trip rather than home life.
    public static let awayKilometres = 100.0
    /// Visits this close count as the same home ground.
    static let groundKilometres = 50.0

    /// The centre of the visit with the most photos of the home country's visits within
    /// `groundKilometres` of it, or nil when there are none.
    public static func centre(of visits: [VisitCluster], in countryCode: String) -> GeoPoint? {
        let local = visits.filter { $0.countryCode == countryCode }
        var best: (centre: GeoPoint, photos: Int)?
        for candidate in local {
            let photos = local
                .filter { VisitClusterer.kilometres(from: candidate.centre, to: $0.centre) <= groundKilometres }
                .reduce(0) { $0 + $1.photoCount }
            if photos > (best?.photos ?? 0) {
                best = (candidate.centre, photos)
            }
        }
        return best?.centre
    }
}
