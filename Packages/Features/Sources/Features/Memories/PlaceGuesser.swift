import Foundation
import FoundationModels
import Geo
import Storage

/// Where a run of photos without a place was probably taken (#332).
struct PlaceGuess: Equatable {
    let countryCode: String
    let city: String?
    /// Why, in a few words: "your photos just before and after are in the United States".
    let reason: String
    /// Backed by what the photos say or by your photos either side; else only the model's hunch.
    let isGrounded: Bool
}

/// Guesses where photos without a place were taken (#332), on the phone: from your placed photos
/// just before and after, and from what a few of them show (signs, menus, scenery) read by Vision
/// and weighed by Apple's on-device model. Always a guess, for you to confirm.
@MainActor
enum PlaceGuesser {
    @Generable
    struct Reading {
        @Guide(description: "The country they were most likely in, in English, or empty if there's nothing to go on")
        var country: String
        @Guide(description: "The city or area, only if the text or the nearby photos name it, else empty")
        var city: String
        @Guide(description: "A few words saying why, quoting the text if it helped")
        var reason: String
    }

    static let instructions = """
    You guess where some photos were taken, for someone's private journal. You get the places of their \
    photos taken just before and after, and the text and scenery in a few of these photos. Prefer what \
    the text names. If nothing points anywhere, answer an empty country. Never invent a place.
    """

    private static var guesses: [String: PlaceGuess?] = [:]

    static func guess(_ span: UnplacedSpan) async -> PlaceGuess? {
        if let known = guesses[span.id] {
            return known
        }
        let guess = await make(span)
        guesses[span.id] = guess
        return guess
    }

    private static func make(_ span: UnplacedSpan) async -> PlaceGuess? {
        let catalog = CountryCatalog.shared
        let before = span.before.flatMap { catalog.country(at: $0.point) }
        let after = span.after.flatMap { catalog.country(at: $0.point) }
        let neighbours = neighbourGuess(before: before, after: after)

        // What a few of them show: Vision reads them whether or not the model is here.
        var text: [String] = []
        var labels: [String: Double] = [:]
        for id in span.readIDs.isEmpty ? span.sampleIDs : span.readIDs {
            for picture in await PhotoReader.pictures(id: id) {
                let read = await PhotoReader.read(picture.image)
                text += read.text
                labels.merge(read.labels) { max($0, $1) }
            }
        }
        // A sign that names the country (or a US state) settles it.
        if let named = textGuess(text) {
            return named
        }
        guard ModelJudge.isAvailable else { return neighbours }
        let scenery = labels.sorted { $0.value > $1.value }.prefix(10).map(\.key)
        let prompt = """
        Photos just before were in: \(before?.name ?? "unknown")
        Photos just after were in: \(after?.name ?? "unknown")
        Text in the photos: \(text.isEmpty ? "none" : text.prefix(30).joined(separator: " | "))
        The photos show: \(scenery.isEmpty ? "nothing clear" : scenery.joined(separator: ", "))
        """
        let session = LanguageModelSession(instructions: instructions)
        guard let reading = try? await session.respond(to: prompt, generating: Reading.self).content,
              let country = country(named: reading.country)
        else { return neighbours }
        let written = text.joined(separator: " ").lowercased()
        let city = reading.city.trimmingCharacters(in: .whitespaces)
        let cityInText = !city.isEmpty && written.contains(city.lowercased())
        let grounded = written.contains(country.name.lowercased()) || cityInText
            || country.code == before?.code || country.code == after?.code
        // A hunch that disagrees with your photos either side loses to them.
        if !grounded, let neighbours {
            return neighbours
        }
        return PlaceGuess(
            countryCode: country.code,
            city: cityInText ? city : nil,
            reason: reading.reason.trimmingCharacters(in: .whitespacesAndNewlines),
            isGrounded: grounded,
        )
    }

    /// US states, which signs name more often than the country.
    static let usStates: Set<String> = [
        "alabama", "alaska", "arizona", "arkansas", "california", "colorado", "connecticut", "delaware", "florida",
        "georgia", "hawaii", "idaho", "illinois", "indiana", "iowa", "kansas", "kentucky", "louisiana", "maine",
        "maryland", "massachusetts", "michigan", "minnesota", "mississippi", "missouri", "montana", "nebraska",
        "nevada", "new hampshire", "new jersey", "new mexico", "new york", "north carolina", "north dakota", "ohio",
        "oklahoma", "oregon", "pennsylvania", "rhode island", "south carolina", "south dakota", "tennessee", "texas",
        "utah", "vermont", "virginia", "washington", "west virginia", "wisconsin", "wyoming",
    ]

    /// A country the photos' own text names, or a US state's: quoted as the reason.
    static func textGuess(_ text: [String]) -> PlaceGuess? {
        for line in text {
            let lower = " \(line.lowercased()) "
            if usStates.contains(where: { lower.contains(" \($0) ") }) {
                return PlaceGuess(
                    countryCode: "US",
                    city: nil,
                    reason: "A sign in them says \u{201C}\(line)\u{201D}",
                    isGrounded: true,
                )
            }
            if let country = CountryCatalog.shared.countries
                .first(where: { $0.name.count > 3 && lower.contains(" \($0.name.lowercased()) ") })
            {
                return PlaceGuess(
                    countryCode: country.code,
                    city: nil,
                    reason: "A sign in them says \u{201C}\(line)\u{201D}",
                    isGrounded: true,
                )
            }
        }
        return nil
    }

    /// The country a name means: its name or a common other one ("USA", "UK", "Holland"); never a
    /// near miss, and nothing for an empty name.
    static func country(named name: String) -> Country? {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "the ", with: "")
        guard !wanted.isEmpty else { return nil }
        let aliases = [
            "usa": "US", "us": "US", "u.s.": "US", "u.s.a.": "US", "america": "US", "united states of america": "US",
            "uk": "GB", "u.k.": "GB", "britain": "GB", "great britain": "GB", "england": "GB", "scotland": "GB",
            "wales": "GB", "northern ireland": "GB", "holland": "NL", "czechia": "CZ", "south korea": "KR",
        ]
        let catalog = CountryCatalog.shared
        if let code = aliases[wanted] ?? (usStates.contains(wanted) ? "US" : nil) {
            return catalog.country(code: code)
        }
        return catalog.countries.first { $0.name.lowercased() == wanted }
            ?? catalog.search(wanted).first { $0.name.lowercased().hasPrefix(wanted) }
    }

    /// Your photos either side in one country: that's where you were.
    static func neighbourGuess(before: Country?, after: Country?) -> PlaceGuess? {
        switch (before, after) {
        case let (before?, after?) where before.code == after.code:
            PlaceGuess(
                countryCode: before.code, city: nil,
                reason: "Your photos just before and after are in \(before.name)", isGrounded: true,
            )
        case let (only?, nil), let (nil, only?):
            PlaceGuess(
                countryCode: only.code,
                city: nil,
                reason: "Your nearest photos with a place are in \(only.name)",
                isGrounded: false,
            )
        default:
            nil
        }
    }
}

/// Which country each run of photos without a place was said to be in (#332), so it's counted
/// among the places in your photos.
struct KeptSpans {
    private let defaults: UserDefaults
    private let key = "memories.keptSpans"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func country(for span: String) -> String? {
        (defaults.dictionary(forKey: key) as? [String: String])?[span]
    }

    func set(_ code: String, for span: String) {
        var all = (defaults.dictionary(forKey: key) as? [String: String]) ?? [:]
        all[span] = code
        defaults.set(all, forKey: key)
    }

    func reset() {
        defaults.removeObject(forKey: key)
    }
}
