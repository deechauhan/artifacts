import Foundation
import Geo
import Model
import Storage

/// Where a memory kept from your photos happened (#309). A café or restaurant is a place: it
/// takes the spot the photos were taken, so its country is stamped (as logging by hand does) and
/// it's pinned on the Atlas. A film or a flight isn't anywhere itself, but the country you saw or
/// took it in is stamped all the same. Either way the city goes in Cities, named by Apple Maps.
@MainActor
enum MemoryPlaces {
    /// Places `item`, kept from `moment`, and adds the city and the country of its `entry`.
    static func place(_ item: Item, entry: Entry, moment: PhotoMoment, repository: Repository) async {
        guard !item.isDeleted, item.modelContext != nil else { return }
        let point = moment.centre
        let countryCode = CountryCatalog.shared.country(at: point)?.code
        if item.collection?.itemSource == .mapkit {
            if item.latitude == nil {
                item.latitude = point.latitude
                item.longitude = point.longitude
            }
            item.countryCode = item.countryCode ?? countryCode
            repository.stampCountry(of: item, on: entry.date)
        } else {
            repository.stampCountry(at: point, on: entry.date)
        }
        try? repository.save()
        if let city = await CityNamer.city(at: point), !item.isDeleted, item.modelContext != nil {
            _ = try? repository.addCity(city, at: point, countryCode: countryCode, on: entry.date)
        }
    }

    /// The thing and entry a memory was kept as: by the name it was kept under, in its kind's
    /// collection, on the day it happened.
    static func kept(_ finding: InsightFinding, repository: Repository) -> (item: Item, entry: Entry)? {
        guard let guess = finding.verdict ?? finding.rules,
              let name = finding.keptAs ?? guess.name,
              let collection = try? repository.collections(includeHidden: true).first(where: { $0.kind == guess.kind }),
              let item = (collection.items ?? []).first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }),
              let entry = (item.entries ?? [])
                  .first(where: { Calendar.current.isDate($0.date, inSameDayAs: finding.moment.start) })
        else { return nil }
        return (item, entry)
    }
}
