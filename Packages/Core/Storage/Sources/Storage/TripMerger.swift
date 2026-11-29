import Foundation
import Geo

/// Turns visits into trips (#276): a week in Lisbon with a day in Sintra and a gap in the middle
/// where nobody took a photo is one trip to Portugal, not three suggestions. Visits to the same
/// country merge when no more than `maximumGapDays` lie between one's end and the next's start.
/// A visit with no country is never merged, and a different country in between ends the trip.
public enum TripMerger {
    public static let maximumGapDays = 7

    /// `visits` (any order) as trips, earliest first.
    public static func merge(
        _ visits: [VisitCluster],
        maximumGapDays: Int = maximumGapDays,
        calendar: Calendar = .current,
    ) -> [VisitCluster] {
        var trips: [VisitCluster] = []
        for visit in visits.sorted(by: { $0.start < $1.start }) {
            guard let last = trips.last, shouldJoin(last, visit, maximumGapDays: maximumGapDays, calendar: calendar) else {
                trips.append(visit)
                continue
            }
            trips[trips.count - 1] = combined(last, visit)
        }
        return trips
    }

    private static func shouldJoin(_ trip: VisitCluster, _ visit: VisitCluster, maximumGapDays: Int, calendar: Calendar) -> Bool {
        guard let code = trip.countryCode, code == visit.countryCode else { return false }
        let gap = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: trip.end), to: calendar.startOfDay(for: visit.start),
        ).day ?? .max
        return gap <= maximumGapDays
    }

    private static func combined(_ first: VisitCluster, _ second: VisitCluster) -> VisitCluster {
        let photos = first.photoCount + second.photoCount
        let weightFirst = Double(first.photoCount) / Double(max(photos, 1))
        let weightSecond = 1 - weightFirst
        // The place is the photo-weighted average; longitudes are averaged as angles.
        let latitude = first.centre.latitude * weightFirst + second.centre.latitude * weightSecond
        let x = cos(first.centre.longitude * .pi / 180) * weightFirst + cos(second.centre.longitude * .pi / 180) * weightSecond
        let y = sin(first.centre.longitude * .pi / 180) * weightFirst + sin(second.centre.longitude * .pi / 180) * weightSecond
        return VisitCluster(
            id: first.id,
            start: min(first.start, second.start),
            end: max(first.end, second.end),
            centre: GeoPoint(longitude: atan2(y, x) * 180 / .pi, latitude: latitude),
            photoCount: photos,
            sampleIDs: spread(first.sampleIDs + second.sampleIDs),
            countryCode: first.countryCode,
            countryName: first.countryName,
            memberIDs: first.memberIDs + second.memberIDs,
        )
    }

    /// Up to `VisitClusterer.sampleCount` ids spread evenly through `ids`.
    private static func spread(_ ids: [String]) -> [String] {
        let count = VisitClusterer.sampleCount
        guard ids.count > count else { return ids }
        let step = Double(ids.count - 1) / Double(count - 1)
        return (0 ..< count).map { ids[Int((Double($0) * step).rounded())] }
    }
}
