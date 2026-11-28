import DesignSystem
import Geo
import Storage
import SwiftUI

/// Onboarding: where do you live? (#275) Suggests the phone's region; another country is one tap
/// away. Photos taken at home are never suggested as trips. Skip leaves it unset, to be asked
/// later (the photo scan offers the country most photos are in).
struct HomeStep: View {
    let onContinue: () -> Void
    @State private var country = Locale.current.region.flatMap { CountryCatalog.shared.country(code: $0.identifier) }
    @State private var isPicking = false

    var body: some View {
        OnboardingPage(title: "Where do you live?", onContinue: save) {
            Text("So trips are trips: photos taken at home are never suggested as visits. It stays on this phone.")
                .typeToken(.voice)
                .foregroundStyle(Palette.textSecondary.color)
            Button {
                isPicking = true
            } label: {
                HStack(spacing: Spacing.medium) {
                    Text(country?.flag ?? "🏠")
                        .font(.largeTitle)
                    Text(country?.name ?? "Choose a country")
                        .typeToken(.title)
                        .foregroundStyle(Palette.textPrimary.color)
                    Spacer()
                    Text(country == nil ? "" : "Change")
                        .typeToken(.callout)
                        .foregroundStyle(Palette.brand.color)
                }
                .padding(Spacing.large)
                .background(Palette.surface.color, in: RoundedRectangle(cornerRadius: Radius.medium))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(country.map { "Home: \($0.name). Change" } ?? "Choose where you live")
            .accessibilityIdentifier("onboardingHomeCountry")
            Spacer()
        }
        .sheet(isPresented: $isPicking) {
            NavigationStack {
                HomeCountryPicker { country = $0 }
            }
        }
    }

    private func save() {
        if let country {
            var history = HomeStore().history
            history.setOnly(Home(countryCode: country.code))
            HomeStore().history = history
        }
        onContinue()
    }
}
