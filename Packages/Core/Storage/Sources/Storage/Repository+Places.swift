import Foundation
import Model

/// What a found place leaves on its item: where it is and how to show it again.
public struct PlaceDetails: Sendable, Equatable {
    public let name: String
    /// How items refer to the place ("mk:<MapKit identifier>", or a name-and-coordinates key).
    public let externalRef: String
    public let latitude: Double
    public let longitude: Double
    public let countryCode: String?
    public let address: String?

    public init(name: String, externalRef: String, latitude: Double, longitude: Double, countryCode: String?, address: String?) {
        self.name = name
        self.externalRef = externalRef
        self.latitude = latitude
        self.longitude = longitude
        self.countryCode = countryCode
        self.address = address
    }
}

/// What's kept in an item's `metadataJSON`: a place's address, and the photo chosen as its cover
/// (#282). Everything is optional, so older data and backups read as they were.
struct PlaceMetadata: Codable, Equatable {
    var address: String?
    var coverPhotoID: UUID?
    /// A picture from Wikimedia Commons (#282, ADR-0006), at polaroid size, with its credit and
    /// where it came from. Kept with the thing, so it shows offline and travels in backups.
    var picture: Data?
    var pictureCredit: String?
    var pictureSource: URL?
}

public extension Repository {
    /// Inserts a found place into `collection`, or updates the item already there for the same
    /// place (by its external reference): name, coordinates, country and address.
    @discardableResult
    func upsertPlace(_ place: PlaceDetails, in collection: ExperienceCollection) -> Item {
        let item = upsertItem(named: place.name, externalRef: place.externalRef, in: collection)
        item.latitude = place.latitude
        item.longitude = place.longitude
        item.countryCode = place.countryCode ?? item.countryCode
        if let address = place.address {
            // Keep whatever else is in there (the chosen cover), not just the address.
            var metadata = item.placeMetadata
            metadata.address = address
            item.metadataJSON = try? JSONEncoder().encode(metadata)
        }
        return item
    }
}

extension Item {
    /// What's kept in `metadataJSON`, or nothing if there's none (or it isn't ours).
    var placeMetadata: PlaceMetadata {
        guard let metadataJSON else { return PlaceMetadata() }
        return (try? JSONDecoder().decode(PlaceMetadata.self, from: metadataJSON)) ?? PlaceMetadata()
    }
}

public extension Item {
    /// The address kept when the place was found, if any.
    var placeAddress: String? {
        placeMetadata.address
    }
}
