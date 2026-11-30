import Foundation
import Geo
import Model
import Observation

/// "Show this on the Atlas" from anywhere in the app: a thing's page or a drawer's map asks, the
/// shell switches to the Atlas, and the Atlas opens Apple's map at street level on the place with
/// its card up.
@MainActor @Observable
public final class AtlasRequest {
    /// A place waiting to be shown.
    struct Place: Equatable {
        let id = UUID()
        let itemID: UUID
        let point: GeoPoint
    }

    private(set) var pending: Place?

    public init() {}

    /// Asks for `item` to be shown, if it has a position.
    func show(_ item: Item) {
        guard let latitude = item.latitude, let longitude = item.longitude else { return }
        pending = Place(itemID: item.id, point: GeoPoint(longitude: longitude, latitude: latitude))
    }

    /// The Atlas takes the request.
    func take() -> Place? {
        defer { pending = nil }
        return pending
    }
}
