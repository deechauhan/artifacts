import Foundation
import Testing
@testable import Sources

/// A scripted network: records requests and answers from a closure.
final class FakeHTTP: HTTPDataSource, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    private let respond: @Sendable (URLRequest) throws -> (Data, Int)

    init(_ respond: @escaping @Sendable (URLRequest) throws -> (Data, Int)) {
        self.respond = respond
    }

    var requests: [URLRequest] {
        lock.withLock { recorded }
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lock.withLock { recorded.append(request) }
        let (data, status) = try respond(request)
        let url = request.url ?? WikidataFilms.endpoint
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
        return (data, response ?? URLResponse())
    }
}

/// What Wikidata answered for "Perfect Days" (trimmed).
private let searchJSON = Data("""
{"searchinfo":{"search":"Perfect Days"},"search":[
 {"id":"Q117663112","label":"Perfect Days","description":"2023 film by Wim Wenders"},
 {"id":"Q141915134","label":"Perfect Days","description":"play by Liz Lochhead"},
 {"id":"Q78585305","label":"Perfect Days - I zeny maji sve dny","description":"2011 film directed by Alice Nellis"},
 {"id":"Q142301052","label":"Perfect Days"},
 {"id":"Q117792957","label":"Perfect Days","description":"Wikimedia disambiguation page"}
],"success":1}
""".utf8)

struct WikidataFilmsTests {
    @Test func onlyFilmsComeBackWithTheirYears() async throws {
        let http = FakeHTTP { _ in (searchJSON, 200) }
        let films = try await WikidataFilms(http: http, language: "en").search("Perfect Days")
        #expect(films.map(\.id) == ["Q117663112", "Q78585305"])
        #expect(films.first?.year == 2023)
        #expect(films.first?.summary == "2023 film by Wim Wenders")
        #expect(films.first?.externalRef == "wikidata:Q117663112")
    }

    @Test func theRequestSendsOnlyTheTitleAndNamesTheApp() async throws {
        let http = FakeHTTP { _ in (searchJSON, 200) }
        _ = try await WikidataFilms(http: http, language: "en").search("  Perfect Days ")
        let request = try #require(http.requests.first)
        let items = try URLComponents(url: #require(request.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "search" }?.value == "Perfect Days")
        #expect(items.first { $0.name == "action" }?.value == "wbsearchentities")
        #expect(request.url?.host == "www.wikidata.org")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == WikidataFilms.userAgent)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func anEmptyQuerySendsNothing() async throws {
        let http = FakeHTTP { _ in (searchJSON, 200) }
        #expect(try await WikidataFilms(http: http).search("   ").isEmpty)
        #expect(http.requests.isEmpty)
    }

    @Test func failuresAreExplained() async {
        let offline = FakeHTTP { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: FilmSearchError.offline) { try await WikidataFilms(http: offline).search("Paterson") }
        let busy = FakeHTTP { _ in (Data(), 429) }
        await #expect(throws: FilmSearchError.http(429)) { try await WikidataFilms(http: busy).search("Paterson") }
        let garbled = FakeHTTP { _ in (Data("<html>".utf8), 200) }
        await #expect(throws: FilmSearchError.unreadable) { try await WikidataFilms(http: garbled).search("Paterson") }
    }

    @Test(arguments: [
        ("2016 film by Jim Jarmusch", true),
        ("1988 Japanese animated film directed by Hayao Miyazaki", true),
        ("film directed by Agnès Varda", true),
        ("2019 American documentary film", true),
        ("American film director", false),
        ("film festival in Berlin", false),
        ("British film series", false),
        ("film score by Ryuichi Sakamoto", false),
        ("play by Liz Lochhead", false),
        ("city in New Jersey", false),
        ("filmmaker", false),
    ])
    func whatCountsAsAFilm(description: String, isFilm: Bool) {
        #expect(WikidataFilms.isFilm(description) == isFilm)
    }

    @Test func theYearIsTheFirstInTheDescription() {
        #expect(WikidataFilms.year(in: "2023 film by Wim Wenders") == 2023)
        #expect(WikidataFilms.year(in: "film directed by Agnès Varda") == nil)
        #expect(WikidataFilms.year(in: "1895 short film") == 1895)
    }
}
