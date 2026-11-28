import Testing
@testable import Model

/// Values saved to the store and to backups: changing one breaks data already saved.
struct StoredValuesTests {
    /// Film search moved from TMDB to Wikidata (#269), but collections saved before keep "tmdb".
    @Test func filmSearchIsStillStoredAsTmdb() {
        #expect(ItemSource.films.rawValue == "tmdb")
        #expect(ItemSource(rawValue: "tmdb") == .films)
    }
}
