import DesignSystem
import Features
import Inbox
import Storage
import SwiftData
import SwiftUI
import TipKit

@main
struct ArtifactsApp: App {
    /// Launch arguments used by UI tests and for quick manual checks:
    /// `-resetState` clears restored UI state, `-designCatalog` opens the design catalogue,
    /// `-keepsakeGallery` opens the keepsake gallery, `-forceDarkMode` forces dark appearance,
    /// `-inMemoryStore` keeps data off disk, `-disableTips` hides TipKit tips, `-sampleData` fills
    /// the built-ins with sample keepsakes (only together with `-inMemoryStore`), `-countryPicker`
    /// opens the country picker on its own, `-skipOnboarding` keeps first-launch onboarding away,
    /// `-cabinetMidRoll` stops the turning cabinet between two drawers (for screenshots),
    /// `-stressItems N` adds N ranked cafés (with `-inMemoryStore`, for performance runs),
    /// `-stressPlaces N` scatters N places round 28 cities (with `-inMemoryStore`, for the Atlas),
    /// `-samplePlaces` searches a fixed set of London places instead of Apple Maps,
    /// `-sampleFilms` searches a few fixed films instead of Wikidata (every UI test passes it),
    /// `-fakeAuthenticator` passes the app lock without Face ID (the simulator has none).
    private let arguments = ProcessInfo.processInfo.arguments
    private let container: ModelContainer

    init() {
        MemoryScanBackground.register()
        if arguments.contains("-resetState") {
            Self.resetState()
        }
        do {
            container = try ArtifactsStore.makeContainer(arguments.contains("-inMemoryStore") ? .inMemory : .standard)
        } catch {
            // Without a store the app can't do anything useful; surface the reason clearly.
            fatalError("Could not open the Artifacts data store: \(error)")
        }
        // Tips teach gestures like "hold the ā"; UI tests turn them off so popovers don't cover controls.
        if !arguments.contains("-disableTips") {
            try? Tips.configure([.displayFrequency(.immediate)])
        }
        do {
            try BuiltInCollections.seedIfNeeded(in: container.mainContext)
        } catch {
            // Not fatal: the app works without built-ins and seeding retries on next launch.
            print("Seeding built-in collections failed: \(error)")
        }
        // A photo shared to Artifacts, as the share extension leaves it (#300), for UI tests.
        if arguments.contains("-sampleShare") {
            Self.shareSamplePhoto()
        }
        // Sample keepsakes for screenshots; never written to the real store.
        if arguments.contains("-sampleData"), arguments.contains("-inMemoryStore") {
            try? PreviewData.fillBuiltIns(Repository(context: container.mainContext))
        }
        // A trip with places on the map, for the Atlas's routes (#321); also only in memory.
        if arguments.contains("-sampleTrip"), arguments.contains("-inMemoryStore") {
            try? PreviewData.addSampleTrip(to: Repository(context: container.mainContext))
        }
        // Extra keepsakes for performance runs (ADR-0004), also only in memory.
        if arguments.contains("-inMemoryStore"),
           let flag = arguments.firstIndex(of: "-stressItems"),
           arguments.indices.contains(flag + 1),
           let count = Int(arguments[flag + 1])
        {
            try? PreviewData.addStressItems(count, to: Repository(context: container.mainContext))
        }
        // Places round the world for measuring the Atlas (#53), also only in memory.
        if arguments.contains("-inMemoryStore"),
           let flag = arguments.firstIndex(of: "-stressPlaces"),
           arguments.indices.contains(flag + 1),
           let count = Int(arguments[flag + 1])
        {
            try? PreviewData.addStressPlaces(count, to: Repository(context: container.mainContext))
        }
    }

    /// Clears what an earlier run left (UI state, choices, the photo scan), for UI tests.
    private static func resetState() {
        UserDefaults.standard.removeObject(forKey: AppTab.storageKey)
        UserDefaults.standard.removeObject(forKey: "seal.hasLearnedHold")
        UserDefaults.standard.removeObject(forKey: "onboarding.completed")
        UserDefaults.standard.removeObject(forKey: "cabinet.front")
        UserDefaults.standard.removeObject(forKey: "atlas.style")
        UserDefaults.standard.removeObject(forKey: "atlas.theme")
        UserDefaults.standard.removeObject(forKey: "atlas.satellite")
        UserDefaults.standard.removeObject(forKey: "hint.cabinet")
        UserDefaults.standard.removeObject(forKey: "hint.riffle")
        UserDefaults.standard.removeObject(forKey: AccentInk.storageKey)
        AppLockDefaults.reset()
        HomeStore().reset()
        // Trips kept or turned down in an earlier run would hide them from this one.
        VisitDecisions().reset()
        PhotoMemories.reset()
        // Anything a share left that an earlier run didn't take.
        if let inbox = SharedInbox.shared {
            inbox.take().forEach(inbox.remove)
        }
    }

    /// Leaves a plain plum photo with no time or place in the share inbox (`-sampleShare`).
    private static func shareSamplePhoto() {
        guard let inbox = SharedInbox.shared else { return }
        let image = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400)).image { context in
            UIColor(red: 0.42, green: 0.18, blue: 0.55, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("shared-sample.jpg")
        guard let data = image.jpegData(compressionQuality: 0.8), (try? data.write(to: file)) != nil else { return }
        _ = inbox.take().map(inbox.remove)
        try? inbox.add(file: file, isVideo: false)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if arguments.contains("-designCatalog") {
                    DesignCatalogView()
                } else if arguments.contains("-keepsakeGallery") {
                    KeepsakeGallery()
                } else if arguments.contains("-countryPicker") {
                    CountryPickerScreen()
                } else if arguments.contains("-samplePlaces") {
                    RootView().searchingSamplePlaces().searchingSampleFilms(arguments.contains("-sampleFilms"))
                        .findingSamplePictures(arguments.contains("-samplePictures"))
                } else {
                    RootView().searchingSampleFilms(arguments.contains("-sampleFilms"))
                        .findingSamplePictures(arguments.contains("-samplePictures"))
                }
            }
            .preferredColorScheme(arguments.contains("-forceDarkMode") ? .dark : nil)
        }
        .modelContainer(container)
    }
}
