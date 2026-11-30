import Foundation
import Geo

/// A photo with a date but no place: a camera (a Sony mirrorless, say) that wasn't linked to a
/// phone records no location.
public struct UnplacedPhoto: Sendable, Equatable {
    public let id: String
    public let date: Date

    public init(id: String, date: Date) {
        self.id = id
        self.date = date
    }
}

/// A run of photos without a place (#332): days where nothing says where you were.
public struct UnplacedSpan: Sendable, Equatable, Identifiable {
    /// The first photo's id, stable between scans.
    public let id: String
    public let start: Date
    public let end: Date
    public let count: Int
    /// A few photos spread through it, to show.
    public let sampleIDs: [String]
    /// More of them, spread through it, to read for where it was.
    public var readIDs: [String] = []
    /// The nearest photos with a place just before and just after it (within `neighbourDays`),
    /// for guessing where it was.
    public var before: PhotoSighting?
    public var after: PhotoSighting?
}

/// Places for photos taken without one (#332). A camera photo takes the place of the phone photo
/// nearest it in time, within `window`, so a day with both is placed whole. What's left is grouped
/// into spans, for you to say where they were.
public enum PlaceInference {
    /// How far apart in time a camera photo and a phone photo may be to share a place.
    public static let window: TimeInterval = 3 * 3600
    /// The longest gap within one span of unplaced photos.
    public static let spanGap: TimeInterval = 36 * 3600
    /// The fewest photos worth asking about.
    public static let spanMinimum = 10
    /// How many of a span's photos are read for where it was.
    public static let readCount = 8

    /// Up to `count` of `ids`, spread evenly from the first to the last.
    static func spread(_ ids: [String], count: Int) -> [String] {
        guard ids.count > count, count > 1 else { return Array(ids.prefix(count)) }
        let step = Double(ids.count - 1) / Double(count - 1)
        return (0 ..< count).map { ids[Int((Double($0) * step).rounded())] }
    }

    /// How far either side of a span to look for a photo with a place.
    public static let neighbourDays = 7.0

    /// The unplaced photos given the place of the nearest placed one within `window`, and those
    /// left without one.
    public static func infer(
        placed: [PhotoSighting],
        unplaced: [UnplacedPhoto],
        window: TimeInterval = window,
    ) -> (sightings: [PhotoSighting], left: [UnplacedPhoto]) {
        let anchors = placed.sorted { $0.date < $1.date }
        let times = anchors.map(\.date.timeIntervalSinceReferenceDate)
        var sightings: [PhotoSighting] = []
        var left: [UnplacedPhoto] = []
        for photo in unplaced {
            let time = photo.date.timeIntervalSinceReferenceDate
            // The first anchor at or after it, and the one before.
            var low = 0
            var high = times.count
            while low < high {
                let middle = (low + high) / 2
                if times[middle] < time {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            let nearest = [low - 1, low]
                .filter { anchors.indices.contains($0) }
                .min { abs(times[$0] - time) < abs(times[$1] - time) }
            if let nearest, abs(times[nearest] - time) <= window {
                sightings.append(PhotoSighting(id: photo.id, date: photo.date, point: anchors[nearest].point))
            } else {
                left.append(photo)
            }
        }
        return (sightings, left)
    }

    /// The photos left without a place, as spans: no more than `spanGap` between one photo and
    /// the next, and at least `spanMinimum` photos. Earliest first.
    public static func spans(
        _ photos: [UnplacedPhoto],
        placed: [PhotoSighting] = [],
        gap: TimeInterval = spanGap,
        minimum: Int = spanMinimum,
    ) -> [UnplacedSpan] {
        let anchors = placed.sorted { $0.date < $1.date }
        let reach = neighbourDays * 86400
        var runs: [[UnplacedPhoto]] = []
        for photo in photos.sorted(by: { $0.date < $1.date }) {
            if let last = runs.last?.last, photo.date.timeIntervalSince(last.date) <= gap {
                runs[runs.count - 1].append(photo)
            } else {
                runs.append([photo])
            }
        }
        return runs.filter { $0.count >= minimum }.map { run in
            let samples = spread(run.map(\.id), count: VisitClusterer.sampleCount)
            let start = run[0].date
            let end = run[run.count - 1].date
            return UnplacedSpan(
                id: run[0].id, start: start, end: end, count: run.count, sampleIDs: samples,
                readIDs: spread(run.map(\.id), count: readCount),
                before: anchors.last { $0.date <= start && start.timeIntervalSince($0.date) <= reach },
                after: anchors.first { $0.date >= end && $0.date.timeIntervalSince(end) <= reach },
            )
        }
    }
}
