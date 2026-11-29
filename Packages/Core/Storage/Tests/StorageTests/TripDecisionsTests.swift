import Foundation
import Model
import SwiftData
import Testing
@testable import Storage

@MainActor
struct TripDecisionsTests {
    @Test func aCountryYouAreNotInterestedInIsRememberedAndForgottenOnReset() throws {
        let defaults = try #require(UserDefaults(suiteName: "TripDecisionsTests"))
        defaults.removePersistentDomain(forName: "TripDecisionsTests")
        let decisions = VisitDecisions(defaults: defaults)
        #expect(decisions.ignoredCountries.isEmpty)
        decisions.ignoreCountry("pt")
        decisions.ignoreCountry("ES")
        #expect(VisitDecisions(defaults: defaults).ignoredCountries == ["PT", "ES"])
        decisions.reset()
        #expect(VisitDecisions(defaults: defaults).ignoredCountries.isEmpty)
    }

    @Test func aCountryIsStampedOnceItHasAnEntry() throws {
        let container = try ArtifactsStore.makeContainer(.inMemory)
        defer { withExtendedLifetime(container) {} }
        let repository = Repository(context: container.mainContext)
        let countries = ExperienceCollection(name: "Countries", kind: .countries, ratingMode: .checklist)
        repository.context.insert(countries)
        #expect(!repository.isStamped(countryCode: "PT"))

        let portugal = repository.upsertItem(named: "Portugal", externalRef: "iso:PT", in: countries)
        portugal.countryCode = "PT"
        #expect(!repository.isStamped(countryCode: "PT"))
        _ = repository.addEntry(to: portugal)
        try repository.save()
        #expect(repository.isStamped(countryCode: "pt"))
        #expect(!repository.isStamped(countryCode: "ES"))
    }
}
