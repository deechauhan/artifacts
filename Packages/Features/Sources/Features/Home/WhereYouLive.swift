import DesignSystem
import Geo
import Storage
import SwiftUI

/// A searchable list of every country, for saying where you live (#275).
struct HomeCountryPicker: View {
    var title = "Where you live"
    let onPick: (Country) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var countries: [Country] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let all = trimmed.isEmpty ? CountryCatalog.shared.countries : CountryCatalog.shared.search(trimmed)
        return all.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List(countries) { country in
            Button {
                onPick(country)
                dismiss()
            } label: {
                Label {
                    Text(country.name)
                        .foregroundStyle(Palette.textPrimary.color)
                } icon: {
                    Text(country.flag)
                }
            }
            .accessibilityIdentifier("home-\(country.code)")
        }
        .searchable(text: $query, prompt: "Country")
        .navigationTitle(title)
        .navigationBarTitleDisplayModeInline()
    }
}

/// Settings → Where you live (#275): your home now, any earlier homes, and "I moved". Photo
/// suggestions never offer your home as a trip; earlier homes count for photos from then.
struct WhereYouLiveView: View {
    @State private var history = HomeStore().history
    @State private var isPicking = false
    @State private var isMoving = false

    var body: some View {
        List {
            Section {
                Text(
                    """
                    So that trips are trips: photos taken where you lived at the time are never \
                    suggested as visits. It stays on this phone.
                    """,
                )
                .typeToken(.callout)
                .foregroundStyle(Palette.textSecondary.color)
            }
            Section("Now") {
                if let home = history.current {
                    HomeRow(home: home)
                    Button("Change", systemImage: "pencil") { isPicking = true }
                        .accessibilityIdentifier("homeChange")
                    Button("I moved", systemImage: "shippingbox") { isMoving = true }
                        .accessibilityIdentifier("homeMoved")
                } else {
                    Button("Choose where you live", systemImage: "house") { isPicking = true }
                        .accessibilityIdentifier("homeChoose")
                }
            }
            if history.homes.count > 1 {
                Section("Before") {
                    ForEach(history.homes.dropLast(), id: \.self) { home in
                        HomeRow(home: home)
                            .swipeActions {
                                Button("Forget", role: .destructive) { update { $0.remove(home) } }
                            }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background.color)
        .navigationTitle("Where you live")
        .sheet(isPresented: $isPicking) {
            NavigationStack {
                HomeCountryPicker { country in
                    let city = history.current?.countryCode == country.code ? history.current?.city : nil
                    update { $0.setOnly(Home(countryCode: country.code, city: city)) }
                    isPicking = false
                }
            }
        }
        .sheet(isPresented: $isMoving) {
            NavigationStack {
                MoveSheet { home in
                    update { $0.moved(to: home) }
                    isMoving = false
                }
            }
        }
    }

    private func update(_ change: (inout HomeHistory) -> Void) {
        change(&history)
        HomeStore().history = history
    }
}

/// One home: flag, country, city, and since when.
private struct HomeRow: View {
    let home: Home

    private var country: Country? {
        CountryCatalog.shared.country(code: home.countryCode)
    }

    /// "Berlin, Germany", or just the country.
    private var place: String {
        [home.city, country?.name ?? home.countryCode].compactMap(\.self).joined(separator: ", ")
    }

    var body: some View {
        HStack {
            Text("\(country?.flag ?? "") \(place)")
                .typeToken(.body)
                .foregroundStyle(Palette.textPrimary.color)
            Spacer()
            if let since = home.since {
                Text("since \(since.formatted(.dateTime.month(.wide).year()))")
                    .typeToken(.callout)
                    .foregroundStyle(Palette.textSecondary.color)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("homeRow-\(home.countryCode)")
    }
}

/// "I moved": where to, and since when.
private struct MoveSheet: View {
    let onMove: (Home) -> Void
    @State private var country: Country?
    @State private var since = Date.now

    var body: some View {
        Form {
            Section("Where to") {
                NavigationLink {
                    HomeCountryPicker { country = $0 }
                } label: {
                    LabeledContent("Country", value: country.map { "\($0.flag) \($0.name)" } ?? "Choose")
                }
                .accessibilityIdentifier("moveCountry")
            }
            Section("Since") {
                DatePicker("Moved on", selection: $since, in: ...Date.now, displayedComponents: .date)
            }
        }
        .navigationTitle("I moved")
        .navigationBarTitleDisplayModeInline()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    if let country {
                        onMove(Home(countryCode: country.code, since: Calendar.current.startOfDay(for: since)))
                    }
                }
                .disabled(country == nil)
                .accessibilityIdentifier("moveSave")
            }
        }
    }
}
