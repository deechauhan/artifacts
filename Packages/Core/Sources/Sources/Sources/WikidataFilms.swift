import Foundation

/// A film as Wikidata knows it.
public struct Film: Sendable, Hashable, Identifiable {
    /// Wikidata's id, e.g. "Q117663112".
    public let id: String
    public let title: String
    /// The year it came out, when its description says.
    public let year: Int?
    /// Wikidata's one-line description, e.g. "2023 film by Wim Wenders".
    public let summary: String?

    public init(id: String, title: String, year: Int?, summary: String?) {
        self.id = id
        self.title = title
        self.year = year
        self.summary = summary
    }

    /// How an item refers to this film: "wikidata:Q117663112".
    public var externalRef: String {
        "wikidata:\(id)"
    }
}

/// Anything that finds films by title: Wikidata in the app, fixed samples in UI tests.
public protocol FilmSearching: Sendable {
    func search(_ query: String) async throws -> [Film]
}

/// A few well-known films instead of Wikidata, so UI tests and screenshots see the same results
/// every time and need no network (`-sampleFilms`).
public struct SampleFilmSearch: FilmSearching {
    public static let films = [
        Film(id: "Q117663112", title: "Perfect Days", year: 2023, summary: "2023 film by Wim Wenders"),
        Film(id: "Q23817035", title: "Paterson", year: 2016, summary: "2016 film by Jim Jarmusch"),
        Film(id: "Q155653", title: "Spirited Away", year: 2001, summary: "2001 Japanese animated film by Hayao Miyazaki"),
        Film(id: "Q113466580", title: "Past Lives", year: 2023, summary: "2023 film by Celine Song"),
    ]

    public init() {}

    public func search(_ query: String) async throws -> [Film] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        return Self.films.filter { $0.title.localizedStandardContains(needle) }
    }
}

/// What can go wrong searching for films, in terms the UI can explain.
public enum FilmSearchError: Error, Equatable, Sendable {
    /// The device is offline (or the request couldn't reach Wikidata).
    case offline
    case http(Int)
    /// The response wasn't the JSON expected.
    case unreadable
}

/// Searches Wikidata for films (#269): free, no key or account, and its data is public domain
/// (CC0), so a paid app may use it. Only the typed title leaves the phone. Wikidata's search
/// covers everything (people, places, plays), so results are kept only when Wikidata describes
/// them as a film, e.g. "2023 film by Wim Wenders".
public struct WikidataFilms: FilmSearching {
    public static let endpoint = URL(string: "https://www.wikidata.org/w/api.php")!
    /// Wikimedia asks every client to name itself; nothing about the user goes in it.
    static let userAgent = "Artifacts-iOS/1.0 (film search)"

    private let http: HTTPDataSource
    private let language: String

    /// - Parameters:
    ///   - http: the transport (the shared `URLSession` by default).
    ///   - language: the language for titles and descriptions, e.g. "en" (the device's by default).
    public init(
        http: HTTPDataSource = URLSessionDataSource(),
        language: String = Locale.current.language.languageCode?.identifier ?? "en",
    ) {
        self.http = http
        self.language = language
    }

    /// Films whose title matches `query`, in Wikidata's order. An empty query returns none
    /// without a request.
    public func search(_ query: String) async throws -> [Film] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let data = try await send(request(for: trimmed))
        guard let page = try? JSONDecoder().decode(SearchPage.self, from: data) else {
            throw FilmSearchError.unreadable
        }
        return page.search.compactMap(Self.film)
    }

    func request(for query: String) -> URLRequest {
        var components = URLComponents(url: Self.endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "action", value: "wbsearchentities"),
            URLQueryItem(name: "search", value: query),
            // Descriptions are matched in English ("film"), and the title shown in the device's
            // language where Wikidata has one.
            URLQueryItem(name: "language", value: language),
            URLQueryItem(name: "uselang", value: "en"),
            URLQueryItem(name: "type", value: "item"),
            // A film can sit well down a list of people and places that share its name.
            URLQueryItem(name: "limit", value: "50"),
            URLQueryItem(name: "format", value: "json"),
        ]
        var request = URLRequest(url: components?.url ?? Self.endpoint, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    /// A search result as a film, or nil when Wikidata doesn't describe it as one.
    static func film(_ result: SearchResult) -> Film? {
        guard let title = result.label, !title.isEmpty, let summary = result.description, isFilm(summary) else {
            return nil
        }
        return Film(id: result.id, title: title, year: year(in: summary), summary: summary)
    }

    /// "2023 film by Wim Wenders", "1988 Japanese animated film" and "film directed by …" are
    /// films; "film director", "film festival", "film series" and "film score" are not.
    static func isFilm(_ description: String) -> Bool {
        let text = description.lowercased()
        guard let range = text.range(of: #"\b(film|movie)\b"#, options: .regularExpression) else { return false }
        let after = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
        let notFilms = [
            "director", "producer", "series", "festival", "score", "studio", "company", "critic",
            "actor", "actress", "character", "award", "editor", "franchise", "distributor", "genre",
        ]
        return !notFilms.contains { after.hasPrefix($0) }
    }

    /// The first year (1880–2099) in a description.
    static func year(in description: String) -> Int? {
        guard let range = description.range(of: #"\b(18[89]\d|19\d\d|20\d\d)\b"#, options: .regularExpression) else {
            return nil
        }
        return Int(description[range])
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await http.data(for: request)
        } catch {
            throw FilmSearchError.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else { throw FilmSearchError.http(status) }
        return data
    }

    struct SearchResult: Decodable {
        let id: String
        let label: String?
        let description: String?
    }

    private struct SearchPage: Decodable {
        let search: [SearchResult]
    }
}
