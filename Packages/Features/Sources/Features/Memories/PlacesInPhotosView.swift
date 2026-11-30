import DesignSystem
import Geo
import Storage
import SwiftUI

/// Every country your photos were taken in (#309): how many photos and trips, and for each trip
/// whether it's waiting in the Journal and if not, why (already kept, turned down, at home…),
/// with a way to add it anyway. So "where's my trip to Jersey?" has an answer.
struct PlacesInPhotosView: View {
    let model: MemoriesModel
    @Environment(\.modelContext) private var context

    private var repository: Repository {
        Repository(context: context)
    }

    private var countries: [PlacesInPhotos.Country] {
        PlacesInPhotos.countries(from: model.trips(repository: repository))
    }

    var body: some View {
        List {
            Section {
                Text(
                    """
                    Where your photos and videos were taken, read on this phone. A trip is three or more \
                    photos in one country, with no more than a week between them.
                    """,
                )
                .typeToken(.callout)
                .foregroundStyle(Palette.textSecondary.color)
            }
            if model.tripScan.phase == .scanning {
                Section {
                    ProgressView(value: model.tripScan.progress) {
                        Text("Reading where your photos were taken")
                    } currentValueLabel: {
                        Text("\(model.tripScan.looked.formatted()) of \(model.tripScan.total.formatted())")
                    }
                    .tint(Palette.brand.color)
                }
            }
            if countries.isEmpty, model.tripScan.phase != .scanning {
                Text("No places yet. Open the Journal and let it look through your photos.")
                    .foregroundStyle(Palette.textSecondary.color)
            }
            if !model.unplacedSpans.isEmpty {
                Section {
                    ForEach(model.unplacedSpans) { span in
                        UnplacedSpanRow(span: span, model: model)
                    }
                } header: {
                    Text("Photos without a place")
                } footer: {
                    Text(
                        """
                        Taken by a camera that wasn't linked to your phone, so they don't say where. Linking a \
                        Sony camera to your phone in Sony's app adds the place to new ones.
                        """,
                    )
                }
            }
            ForEach(countries) { country in
                NavigationLink {
                    CountryTripsView(country: country, model: model)
                } label: {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text("\(country.flag) \(country.name)")
                            .typeToken(.body)
                            .foregroundStyle(Palette.textPrimary.color)
                        Text(PlacesInPhotos.countryLine(country))
                            .typeToken(.caption)
                            .foregroundStyle(Palette.textSecondary.color)
                    }
                }
                .accessibilityIdentifier("placesCountry-\(country.id)")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background.color)
        .navigationTitle("Places in your photos")
    }
}

/// One country's trips, newest first, each with what became of it.
private struct CountryTripsView: View {
    let country: PlacesInPhotos.Country
    let model: MemoriesModel
    @Environment(\.modelContext) private var context
    @State private var adding: String?
    /// Bumped after adding, so the standings are read again.
    @State private var changes = 0

    private var repository: Repository {
        Repository(context: context)
    }

    /// This country's trips, newest first, read again after one's added.
    private var trips: [(trip: VisitCluster, standing: VisitStanding)] {
        _ = changes
        return model.trips(repository: repository)
            .filter { $0.trip.countryCode == country.id }
            .sorted { $0.trip.start > $1.trip.start }
    }

    var body: some View {
        List {
            ForEach(trips, id: \.trip.id) { row in
                let visit = row.trip
                let standing = row.standing
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(BackfillText.dates(start: visit.start, end: visit.end))
                        .typeToken(.body)
                        .foregroundStyle(Palette.textPrimary.color)
                    Text("\(visit.photoCount) photos · \(PlacesInPhotos.words(for: standing))")
                        .typeToken(.caption)
                        .foregroundStyle(Palette.textSecondary.color)
                    if standing != .alreadyKept, standing != .atSea {
                        Button(adding == visit.id ? "Adding…" : "Add this trip", systemImage: "plus.circle") {
                            add(visit)
                        }
                        .disabled(adding != nil)
                        .accessibilityIdentifier("placesAddTrip")
                    }
                }
                .padding(.vertical, Spacing.xxs)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background.color)
        .navigationTitle("\(country.flag) \(country.name)")
    }

    private func add(_ visit: VisitCluster) {
        adding = visit.id
        Task { @MainActor in
            await model.addTrip(visit, repository: repository)
            adding = nil
            changes += 1
        }
    }
}

/// The words and grouping for "Places in your photos".
enum PlacesInPhotos {
    struct Country: Identifiable {
        let id: String
        let name: String
        let flag: String
        let trips: [(trip: VisitCluster, standing: VisitStanding)]

        var photos: Int {
            trips.map(\.trip.photoCount).reduce(0, +)
        }
    }

    /// The trips by country, the most photographed first.
    static func countries(from trips: [(trip: VisitCluster, standing: VisitStanding)]) -> [Country] {
        Dictionary(grouping: trips.filter { $0.trip.countryCode != nil }) { $0.trip.countryCode ?? "" }
            .map { code, trips in
                let country = CountryCatalog.shared.country(code: code)
                return Country(
                    id: code,
                    name: country?.name ?? trips.first?.trip.countryName ?? code,
                    flag: country?.flag ?? "",
                    trips: trips,
                )
            }
            .sorted { $0.photos > $1.photos || ($0.photos == $1.photos && $0.name < $1.name) }
    }

    /// "412 photos · 3 trips · 1 waiting in the Journal, 2 already kept".
    static func countryLine(_ country: Country) -> String {
        let trips = country.trips.count == 1 ? "1 trip" : "\(country.trips.count) trips"
        let counts = Dictionary(grouping: country.trips.map(\.standing), by: \.self).mapValues(\.count)
        let order: [VisitStanding] = [.waiting, .alreadyKept, .dealtWith, .atHome, .notInterested]
        let parts = order.compactMap { standing in counts[standing].map { "\($0) \(words(for: standing))" } }
        return (["\(country.photos.formatted()) photos", trips] + [parts.joined(separator: ", ")].filter { !$0.isEmpty })
            .joined(separator: " · ")
    }

    /// "Looks like 🇺🇸 San Francisco, United States", or "Perhaps…" for a hunch.
    static func guessLine(_ guess: PlaceGuess, country: Geo.Country) -> String {
        let place = [guess.city, country.name].compactMap(\.self).joined(separator: ", ")
        return "\(guess.isGrounded ? "Looks like" : "Perhaps") \(country.flag) \(place)"
    }

    static func words(for standing: VisitStanding) -> String {
        switch standing {
        case .waiting: "waiting in the Journal"
        case .alreadyKept: "already kept"
        case .dealtWith: "turned down"
        case .notInterested: "never suggested (you asked)"
        case .atHome: "at home"
        case .atSea: "at sea"
        }
    }
}

/// A run of photos without a place (#332): when, how many, a guess at where (from your photos
/// either side, and what these show), to confirm or change.
private struct UnplacedSpanRow: View {
    let span: UnplacedSpan
    let model: MemoriesModel
    @Environment(\.modelContext) private var context
    @State private var thumbnails: [Data] = []
    @State private var guess: PlaceGuess?
    @State private var guessing = true
    @State private var isPicking = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(BackfillText.dates(start: span.start, end: span.end))
                .typeToken(.body)
                .foregroundStyle(Palette.textPrimary.color)
            Text("\(span.count.formatted()) photos without a place")
                .typeToken(.caption)
                .foregroundStyle(Palette.textSecondary.color)
            if !thumbnails.isEmpty {
                HStack(spacing: Spacing.xs) {
                    ForEach(Array(thumbnails.enumerated()), id: \.offset) { index, data in
                        PhotoThumbnail(id: "\(span.id)-\(index)", data: data).image
                            .resizable()
                            .scaledToFill()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                    }
                }
                .accessibilityHidden(true)
            }
            if guessing {
                ProgressView("Guessing where…")
                    .typeToken(.caption)
            } else if let guess, let country = CountryCatalog.shared.country(code: guess.countryCode) {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(PlacesInPhotos.guessLine(guess, country: country))
                        .typeToken(.headline)
                        .foregroundStyle(Palette.textPrimary.color)
                        .accessibilityIdentifier("placeGuess")
                    Text(guess.reason)
                        .typeToken(.caption)
                        .foregroundStyle(Palette.textSecondary.color)
                }
                HStack {
                    Button("Yes, keep the trip", systemImage: "checkmark") {
                        model.addTrip(span, in: guess.countryCode, city: guess.city, repository: Repository(context: context))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.brand.color)
                    .accessibilityIdentifier("placeGuessYes")
                    Button("Somewhere else") { isPicking = true }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("placeGuessElsewhere")
                }
            } else {
                Button("Where was this?", systemImage: "mappin.and.ellipse") { isPicking = true }
                    .buttonStyle(.borderless)
                    .tint(Palette.brand.color)
                    .accessibilityIdentifier("placeWhere")
            }
        }
        .padding(.vertical, Spacing.xxs)
        .task(id: span.id) {
            thumbnails = await SystemPhotoLibrary().thumbnails(for: span.sampleIDs)
            guess = await PlaceGuesser.guess(span)
            guessing = false
        }
        .sheet(isPresented: $isPicking) {
            NavigationStack {
                HomeCountryPicker(title: "Where was this?") { country in
                    model.addTrip(span, in: country.code, city: nil, repository: Repository(context: context))
                }
            }
        }
    }
}
