import Foundation

/// Where Artifacts's data comes from and what, if anything, it sends there. Shown in About, and the
/// privacy seal is written to match it: keep the two in step.
struct DataSource: Identifiable, Equatable {
    let id: String
    let name: String
    /// What it gives Artifacts.
    let provides: String
    /// What leaves the phone to reach it, or that nothing does.
    let sends: String
    /// The licence or terms it's used under.
    let licence: String
    let link: URL

    /// Whether anything leaves the phone for it.
    var isOnline: Bool {
        sends != Self.nothingSent
    }

    static let nothingSent = "Nothing. It's bundled in the app."

    static let all: [DataSource] = [
        DataSource(
            id: "apple-maps",
            name: "Apple Maps",
            provides: """
            Place search for cafés, restaurants and cities, “near you” guesses, the names of the \
            places and cities in your photos, and map tiles.
            """,
            sends: """
            What you type in a place search. Where you are, roughly, only if you allow location \
            and ask for guesses from it. Where a photo moment or a trip was taken, to name the \
            place or city, if you let Artifacts look through your photos (never the photos). Map \
            tiles for the area on screen.
            """,
            licence: "Apple Maps terms. Map data © Apple and its data providers.",
            link: URL(string: "https://www.apple.com/legal/internet-services/maps/")!,
        ),
        DataSource(
            id: "wikidata",
            name: "Wikidata",
            provides: "Film search: titles, years and who made them.",
            sends: "The film title you type.",
            licence: "Public domain (CC0), from the Wikimedia Foundation's free knowledge base.",
            link: URL(string: "https://www.wikidata.org")!,
        ),
        DataSource(
            id: "wikimedia-commons",
            name: "Wikimedia Commons",
            provides: "Pictures for countries, cities, airlines and films that have no photo of yours.",
            sends: "The country's or airline's code, the city's name or the film's id, only when you tap Find a picture.",
            licence: "Each picture's own free licence (public domain or Creative Commons), credited beside it.",
            link: URL(string: "https://commons.wikimedia.org")!,
        ),
        DataSource(
            id: "natural-earth",
            name: "Natural Earth",
            provides: "Country shapes for the ink map and stamping countries.",
            sends: nothingSent,
            licence: "Public domain.",
            link: URL(string: "https://www.naturalearthdata.com")!,
        ),
        DataSource(
            id: "openflights",
            name: "OpenFlights",
            provides: "Airline names and codes.",
            sends: nothingSent,
            licence: "© OpenFlights contributors, under the Open Database License (ODbL).",
            link: URL(string: "https://openflights.org/data")!,
        ),
        DataSource(
            id: "icloud",
            name: "Your iCloud",
            provides: "Backups of your keepsakes, once backup arrives.",
            sends: "Nothing yet. Backups will go to your own iCloud Drive, only if you turn them on.",
            licence: "Your Apple Account. Artifacts has no server of its own.",
            link: URL(string: "https://www.apple.com/icloud/")!,
        ),
    ]
}
