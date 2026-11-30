import DesignSystem
import Geo
import Photos
import PhotosUI
import Storage
import SwiftUI

/// What the app makes of one photo (#334): its date and place, a place borrowed from a phone
/// photo near it, the trip or run it's in and whether that's offered, and what the memories scan
/// found in its moment. So "why isn't this one here?" always has an answer.
struct PhotoDiagnosis: Equatable {
    struct Line: Equatable, Identifiable {
        let title: String
        let detail: String
        /// True when this is likely why it's missing.
        var isProblem = false

        var id: String {
            title
        }
    }

    var lines: [Line]
}

@MainActor
enum PhotoCheck {
    typealias Line = PhotoDiagnosis.Line

    /// Looks the photo with `id` up in the library and in what the scans found.
    static func diagnose(id: String, model: MemoriesModel, repository: Repository) async -> PhotoDiagnosis {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            return PhotoDiagnosis(lines: [Line(title: "Not found", detail: PhotoCheckText.gone, isProblem: true)])
        }
        guard let date = asset.creationDate else {
            return PhotoDiagnosis(lines: [Line(title: "No date", detail: PhotoCheckText.noDate, isProblem: true)])
        }
        var lines = [Line(title: "Taken", detail: date.formatted(date: .long, time: .shortened))]
        let recent = date > .now.addingTimeInterval(-90 * 86400)
        if recent, Calendar.current.isDate(date, inSameDayAs: asset.modificationDate ?? .distantPast) {
            lines.append(Line(title: "Date", detail: PhotoCheckText.copiedDate, isProblem: true))
        }
        let placed = await place(of: asset, on: date, model: model)
        lines += placed.lines
        if let point = placed.point {
            lines += tripLines(at: point, on: date, model: model, repository: repository)
        }
        return PhotoDiagnosis(lines: lines + memoryLines(for: id))
    }

    /// Its own place, one borrowed from a phone photo near it, or none (and the run it's in).
    private static func place(of asset: PHAsset, on date: Date, model: MemoriesModel) async -> (point: GeoPoint?, lines: [Line]) {
        if let location = asset.location {
            let point = GeoPoint(longitude: location.coordinate.longitude, latitude: location.coordinate.latitude)
            return (point, [Line(title: "Place", detail: name(of: point))])
        }
        if let borrowed = await nearestPlaced(to: date) {
            let gap = Duration.seconds(abs(borrowed.date.timeIntervalSince(date)))
                .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
            return (borrowed.point, [Line(title: "Place", detail: PhotoCheckText.borrowed(name(of: borrowed.point), gap: gap))])
        }
        var lines = [Line(title: "Place", detail: PhotoCheckText.noPlace, isProblem: true)]
        if let span = model.unplacedSpans.first(where: { $0.start <= date && date <= $0.end }) {
            lines.append(Line(title: "Without a place", detail: PhotoCheckText.inRun(span)))
        } else {
            lines.append(Line(title: "Without a place", detail: PhotoCheckText.noRun, isProblem: true))
        }
        return (nil, lines)
    }

    private static func name(of point: GeoPoint) -> String {
        guard let country = CountryCatalog.shared.country(at: point) else {
            let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2))
            return "at sea (\(point.latitude.formatted(format)), \(point.longitude.formatted(format)))"
        }
        return "\(country.flag) \(country.name)"
    }

    /// The trip the photo falls in, and why it is or isn't offered.
    private static func tripLines(at point: GeoPoint, on date: Date, model: MemoriesModel, repository: Repository) -> [Line] {
        guard let code = CountryCatalog.shared.country(at: point)?.code else {
            return [Line(title: "Trip", detail: "Not in any country, so not a trip.", isProblem: true)]
        }
        let day: TimeInterval = 86400
        let found = model.trips(repository: repository).first { row in
            row.trip.countryCode == code && row.trip.start.addingTimeInterval(-day) <= date && date <= row.trip.end
                .addingTimeInterval(day)
        }
        if let found {
            let problem: Set<VisitStanding> = [.dealtWith, .atHome, .notInterested]
            return [Line(
                title: "Trip",
                detail: PhotoCheckText.trip(found.trip, found.standing),
                isProblem: problem.contains(found.standing),
            )]
        }
        if model.tripScan.phase == .scanning {
            return [Line(title: "Trip", detail: "Still reading where your photos were taken; check again when it's done.")]
        }
        return [Line(title: "Trip", detail: PhotoCheckText.noTrip, isProblem: true)]
    }

    /// What the memories scan made of the photo's moment.
    private static func memoryLines(for id: String) -> [Line] {
        let state = MemoryScanner.shared.state
        if let finding = state.findings.first(where: { $0.moment.photoIDs.contains(id) }) {
            let what = finding.verdict.map { MemoryText.title(.moment(
                finding,
            )) + " (\($0.reasons.first ?? ""))" } ?? "Nothing to keep"
            return [Line(title: "Memories", detail: "\(what) · \(finding.status.rawValue)")]
        }
        if state.finishedAt == nil {
            return [Line(title: "Memories", detail: "Not looked at yet, or couldn't be read yet; the scan is still going.")]
        }
        return [Line(title: "Memories", detail: "Its moment was looked at and showed no café, restaurant, flight or film.")]
    }

    /// The nearest photo with a place within `PlaceInference.window` of `date`.
    private static func nearestPlaced(to date: Date) async -> PhotoSighting? {
        await Task.detached(priority: .userInitiated) {
            let window = PlaceInference.window
            let options = PHFetchOptions()
            options.predicate = NSPredicate(
                format: "creationDate >= %@ AND creationDate <= %@",
                date.addingTimeInterval(-window) as NSDate, date.addingTimeInterval(window) as NSDate,
            )
            var best: PhotoSighting?
            PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
                guard let created = asset.creationDate, let location = asset.location else { return }
                if best.map({ abs($0.date.timeIntervalSince(date)) > abs(created.timeIntervalSince(date)) }) ?? true {
                    best = PhotoSighting(
                        id: asset.localIdentifier, date: created,
                        point: GeoPoint(longitude: location.coordinate.longitude, latitude: location.coordinate.latitude),
                    )
                }
            }
            return best
        }.value
    }
}

/// The words Check a photo uses.
enum PhotoCheckText {
    static let intro = """
    Pick a photo that should be in a trip or a memory, and see what Artifacts makes of it: when and \
    where it was taken, and why it is or isn't suggested.
    """
    static let gone = "The photo isn't in the library any more."
    static let noDate = "Photos has no date for it, so no scan can place it in time."
    static let copiedDate = """
    Its date is recent and the same as when it was last changed: it may be the day it was copied to \
    the phone, not the day it was taken.
    """
    static let noPlace = """
    None of its own, and no photo with a place within 3 hours of it. Look under Photos without a place.
    """
    static let noRun = """
    Not in a run there: runs need at least 10 photos within a day and a half of each other.
    """
    static let noTrip = """
    Not part of a trip: a trip needs at least 3 photos in one country with no more than a week between them.
    """

    static func borrowed(_ place: String, gap: String) -> String {
        "None of its own (a camera not linked to a phone). It borrows \(place) from a photo taken \(gap) away."
    }

    static func inRun(_ span: UnplacedSpan) -> String {
        "In the run of \(span.count) photos from \(BackfillText.dates(start: span.start, end: span.end))."
    }

    static func trip(_ trip: VisitCluster, _ standing: VisitStanding) -> String {
        let dates = BackfillText.dates(start: trip.start, end: trip.end)
        return "\(dates) · \(trip.photoCount) photos · \(PlacesInPhotos.words(for: standing))"
    }
}

/// Check a photo (#334): pick one, see what the app makes of it.
struct PhotoCheckView: View {
    let model: MemoriesModel
    @Environment(\.modelContext) private var context
    @State private var picked: PhotosPickerItem?
    @State private var thumbnail: Data?
    @State private var diagnosis: PhotoDiagnosis?
    @State private var checking = false

    var body: some View {
        List {
            Section {
                Text(PhotoCheckText.intro)
                    .typeToken(.callout)
                    .foregroundStyle(Palette.textSecondary.color)
                PhotosPicker(selection: $picked, matching: .any(of: [.images, .videos]), photoLibrary: .shared()) {
                    Label(diagnosis == nil ? "Choose a photo" : "Choose another", systemImage: "photo.badge.magnifyingglass")
                }
                .accessibilityIdentifier("photoCheckPick")
            }
            if checking {
                ProgressView("Looking it up…")
            }
            if let diagnosis {
                Section {
                    if let thumbnail {
                        PhotoThumbnail(id: "check", data: thumbnail).image
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 180)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                            .accessibilityHidden(true)
                    }
                    ForEach(diagnosis.lines) { line in
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Label(line.title, systemImage: line.isProblem ? "exclamationmark.circle" : "checkmark.circle")
                                .typeToken(.headline)
                                .foregroundStyle(line.isProblem ? Palette.brand.color : Palette.textPrimary.color)
                            Text(line.detail)
                                .typeToken(.callout)
                                .foregroundStyle(Palette.textSecondary.color)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("photoCheckLine")
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background.color)
        .navigationTitle("Check a photo")
        .onChange(of: picked) { _, item in
            guard let id = item?.itemIdentifier else { return }
            checking = true
            Task { @MainActor in
                thumbnail = await SystemPhotoLibrary().thumbnails(for: [id]).first
                diagnosis = await PhotoCheck.diagnose(id: id, model: model, repository: Repository(context: context))
                checking = false
            }
        }
    }
}
