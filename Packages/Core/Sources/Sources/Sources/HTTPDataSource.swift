import Foundation

/// Anything that can perform an HTTP request: `URLSession` in the app, a fake in tests.
public protocol HTTPDataSource: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

/// The real network, through a `URLSession`.
public struct URLSessionDataSource: HTTPDataSource {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }
}
