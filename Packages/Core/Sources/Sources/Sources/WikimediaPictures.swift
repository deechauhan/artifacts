import Foundation

/// A picture from Wikimedia Commons (#282), with what showing it needs: its author and licence,
/// and where it came from.
public struct WikiPicture: Sendable, Hashable, Identifiable {
    /// The Commons file's name, e.g. "Flag of Japan.svg".
    public let file: String
    /// What it is of the thing: its image, its logo or its flag.
    public let role: Role
    /// A copy about 800 px wide.
    public let thumbnail: URL
    /// The file's page on Commons.
    public let page: URL
    public let author: String
    /// e.g. "CC BY-SA 4.0", "Public domain".
    public let licence: String

    public enum Role: String, Sendable {
        case image
        case logo
        case flag
    }

    public var id: String {
        file
    }

    /// "Picture: Jane Doe, CC BY-SA 4.0, Wikimedia Commons".
    public var credit: String {
        let what = switch role {
        case .image: "Picture"
        case .logo: "Logo"
        case .flag: "Flag"
        }
        return "\(what): \(author), \(licence), Wikimedia Commons"
    }

    public init(file: String, role: Role, thumbnail: URL, page: URL, author: String, licence: String) {
        self.file = file
        self.role = role
        self.thumbnail = thumbnail
        self.page = page
        self.author = author
        self.licence = licence
    }
}

/// What to find pictures of.
public enum PictureQuery: Sendable, Equatable {
    /// A Wikidata item, e.g. a film's "Q117663112".
    case wikidata(String)
    /// A country by its ISO code, e.g. "JP".
    case country(String)
    /// An airline by its IATA code, e.g. "BA".
    case airline(String)
    /// A city by its name.
    case city(String)
}

/// Anything that finds pictures: Wikimedia in the app, samples in UI tests.
public protocol PictureFinding: Sendable {
    func pictures(for query: PictureQuery) async throws -> [WikiPicture]
    func download(_ picture: WikiPicture) async throws -> Data
}

/// Pictures from Wikimedia Commons, through Wikidata (#282): free to use in a paid
/// app (every Commons file allows commercial use), with no key or account, as long as each is
/// credited. Only the thing's name or code leaves the phone, and only when you ask for a picture.
public struct WikimediaPictures: PictureFinding {
    static let wikidata = URL(string: "https://www.wikidata.org/w/api.php")!
    static let commons = URL(string: "https://commons.wikimedia.org/w/api.php")!
    /// Wikimedia asks every client to name itself; nothing about the user goes in it.
    static let userAgent = "Artifacts-iOS/1.0 (pictures)"
    /// The width asked for.
    static let width = 800

    private let http: HTTPDataSource

    public init(http: HTTPDataSource = URLSessionDataSource()) {
        self.http = http
    }

    public func pictures(for query: PictureQuery) async throws -> [WikiPicture] {
        guard let entity = try await entity(for: query) else { return [] }
        let files = try await files(of: entity)
        guard !files.isEmpty else { return [] }
        return try await details(of: files)
    }

    public func download(_ picture: WikiPicture) async throws -> Data {
        try await send(request(picture.thumbnail))
    }

    // MARK: - Finding the Wikidata item

    func entity(for query: PictureQuery) async throws -> String? {
        switch query {
        case let .wikidata(id):
            return id
        case let .country(code):
            // P297: ISO 3166-1 alpha-2 code.
            return try await statementSearch("haswbstatement:P297=\(code.uppercased())")
        case let .airline(code):
            // P229: IATA airline designator.
            return try await statementSearch("haswbstatement:P229=\(code.uppercased())")
        case let .city(name):
            return try await citySearch(name)
        }
    }

    private func statementSearch(_ search: String) async throws -> String? {
        let data = try await send(request(Self.wikidata, [
            "action": "query", "list": "search", "srsearch": search, "srlimit": "1", "format": "json",
        ]))
        let page = try decode(WikidataStatementSearch.self, from: data)
        return page.query.search.first?.title
    }

    /// The first result Wikidata describes as a city, town or capital.
    private func citySearch(_ name: String) async throws -> String? {
        let data = try await send(request(Self.wikidata, [
            "action": "wbsearchentities", "search": name, "language": "en", "type": "item", "limit": "10", "format": "json",
        ]))
        let page = try decode(WikidataEntitySearch.self, from: data)
        let places = ["city", "town", "capital", "municipality", "village", "commune", "metropolis"]
        return page.search.first { result in
            let description = (result.description ?? "").lowercased()
            return places.contains { description.contains($0) }
        }?.id
    }

    // MARK: - Its pictures

    /// The item's image (P18), logo (P154) and flag (P41) files.
    func files(of entity: String) async throws -> [(file: String, role: WikiPicture.Role)] {
        let data = try await send(request(Self.wikidata, [
            "action": "wbgetentities", "ids": entity, "props": "claims", "format": "json",
        ]))
        let page = try decode(WikidataEntities.self, from: data)
        guard let claims = page.entities[entity]?.claims else { return [] }
        let roles: [(String, WikiPicture.Role)] = [("P18", .image), ("P154", .logo), ("P41", .flag)]
        return roles.flatMap { property, role in
            (claims[property] ?? []).prefix(2).compactMap { $0.mainsnak.datavalue?.value.map { (file: $0, role: role) } }
        }
    }

    /// Each file's thumbnail, page, author and licence from Commons.
    func details(of files: [(file: String, role: WikiPicture.Role)]) async throws -> [WikiPicture] {
        let titles = files.map { "File:\($0.file)" }.joined(separator: "|")
        let data = try await send(request(Self.commons, [
            "action": "query", "titles": titles, "prop": "imageinfo", "iiprop": "url|extmetadata",
            "iiurlwidth": String(Self.width), "format": "json",
        ]))
        let page = try decode(CommonsImageInfo.self, from: data)
        let infos = Dictionary(
            (page.query.pages?.values ?? [:].values).compactMap { page in
                page.imageinfo?.first.map { (page.title.replacingOccurrences(of: "File:", with: ""), $0) }
            },
            uniquingKeysWith: { first, _ in first },
        )
        return files.compactMap { file, role in
            let key = file.replacingOccurrences(of: "_", with: " ")
            guard let info = infos[key] ?? infos[file], let thumbnail = info.thumburl ?? info.url,
                  let page = info.descriptionurl
            else { return nil }
            let author = Self.plainText(info.extmetadata?.artist?.value) ?? "Unknown author"
            let licence = Self.plainText(info.extmetadata?.licence?.value) ?? "See Commons"
            return WikiPicture(file: file, role: role, thumbnail: thumbnail, page: page, author: author, licence: licence)
        }
    }

    /// Commons' credits come as HTML ("<a href=…>Jane Doe</a>"): the words alone.
    static func plainText(_ html: String?) -> String? {
        guard let html else { return nil }
        let text = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : String(text.prefix(80))
    }

    // MARK: - Requests

    private func request(_ endpoint: URL, _ items: [String: String]) -> URLRequest {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = items.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return request(components?.url ?? endpoint)
    }

    private func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await http.data(for: request)
        } catch {
            throw FilmSearchError.offline
        }
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            throw FilmSearchError.http(http.statusCode)
        }
        return data
    }

    private func decode<T: Decodable>(_: T.Type, from data: Data) throws -> T {
        guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw FilmSearchError.unreadable }
        return value
    }
}

// MARK: - What Wikidata and Commons answer

struct WikidataStatementSearch: Decodable {
    let query: WikidataSearchQuery
}

struct WikidataSearchQuery: Decodable {
    let search: [WikidataSearchHit]
}

struct WikidataSearchHit: Decodable {
    let title: String
}

struct WikidataEntitySearch: Decodable {
    let search: [WikidataEntityResult]
}

struct WikidataEntityResult: Decodable {
    let id: String
    let description: String?
}

struct WikidataEntities: Decodable {
    let entities: [String: WikidataEntity]
}

struct WikidataEntity: Decodable {
    let claims: [String: [WikidataClaim]]?
}

struct WikidataClaim: Decodable {
    let mainsnak: WikidataSnak
}

struct WikidataSnak: Decodable {
    let datavalue: WikidataValue?
}

/// A claim's value: a file's name is a string; other properties' values aren't, and read as nil.
struct WikidataValue: Decodable {
    let value: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        value = try? container.decode(String.self, forKey: .value)
    }

    enum CodingKeys: String, CodingKey {
        case value
    }
}

struct CommonsImageInfo: Decodable {
    let query: CommonsQuery
}

struct CommonsQuery: Decodable {
    let pages: [String: CommonsPage]?
}

struct CommonsPage: Decodable {
    let title: String
    let imageinfo: [CommonsInfo]?
}

struct CommonsInfo: Decodable {
    let url: URL?
    let thumburl: URL?
    let descriptionurl: URL?
    let extmetadata: CommonsMetadata?
}

struct CommonsMetadata: Decodable {
    let artist: CommonsField?
    let licence: CommonsField?

    enum CodingKeys: String, CodingKey {
        case artist = "Artist"
        case licence = "LicenseShortName"
    }
}

struct CommonsField: Decodable {
    let value: String?
}

/// A sample picture instead of Wikimedia, so UI tests need no network (`-samplePictures`).
public struct SamplePictures: PictureFinding {
    public init() {}

    public func pictures(for _: PictureQuery) async throws -> [WikiPicture] {
        guard let thumbnail = URL(string: "https://example.invalid/sample.png"),
              let page = URL(string: "https://commons.wikimedia.org/wiki/File:Sample.png")
        else { return [] }
        return [WikiPicture(
            file: "Sample.png",
            role: .image,
            thumbnail: thumbnail,
            page: page,
            author: "A sample",
            licence: "CC0",
        )]
    }

    /// A small square in plum, drawn here.
    public func download(_: WikiPicture) async throws -> Data {
        Self.png
    }

    /// A 2 by 2 plum PNG.
    static let png: Data = {
        let encoded = "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEklEQVR4nGPIVtdmYGBgYmBgAAAPEQEP"
            + "VVkC9gAAAABJRU5ErkJggg=="
        return Data(base64Encoded: encoded) ?? Data()
    }()
}
