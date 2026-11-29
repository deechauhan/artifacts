import DesignSystem
import Observation
import Storage
import SwiftData
import SwiftUI

/// Deletes all data without any screen still showing it (#286). Views hold on to collections and
/// items, and reading one SwiftData has just deleted crashes, wherever it is (the cabinet, a
/// drawer, the Atlas…). So the whole app gives way to a plain "Deleting…" page, the data goes,
/// and the app comes back fresh, saying what was deleted.
@MainActor
@Observable
final class DataEraser {
    /// While true, nothing but the deleting page is on screen.
    private(set) var isErasing = false
    /// What happened, once it has: shown at the root until dismissed.
    var outcome: Outcome?

    struct Outcome: Equatable {
        let message: String
        let succeeded: Bool
    }

    /// Takes the app down, deletes everything in `container`, and brings it back.
    func eraseEverything(in container: ModelContainer) {
        guard !isErasing else { return }
        isErasing = true
        Task { @MainActor in
            // Let the app's screens go before their data does.
            try? await Task.sleep(for: .milliseconds(250))
            outcome = Self.erase(Repository(context: container.mainContext))
            isErasing = false
        }
    }

    private static func erase(_ repository: Repository) -> Outcome {
        do {
            let deleted = try repository.eraseEverything()
            UserDefaults.standard.removeObject(forKey: "cabinet.front")
            // Where you live goes too, and with it, which photo visits were dealt with (#275).
            HomeStore().reset()
            VisitDecisions().reset()
            MemoriesModel.reset()
            TripStories().reset()
            AtlasThumbnails.forget()
            let summary = RestoreText.summary(deleted)
            return Outcome(message: summary.isEmpty ? "There was nothing to delete." : "Deleted \(summary).", succeeded: true)
        } catch {
            return Outcome(message: "Nothing was deleted: \(error.localizedDescription)", succeeded: false)
        }
    }
}

/// The plain page shown while everything is deleted.
struct ErasingView: View {
    var body: some View {
        ProgressView("Deleting everything…")
            .typeToken(.callout)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.background.color.ignoresSafeArea())
            .accessibilityIdentifier("erasing")
    }
}

/// What Delete all data did, over the fresh app until it's dismissed.
struct ErasedNotice: View {
    let outcome: DataEraser.Outcome
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Label(
                outcome.succeeded ? "Deleted" : "Not deleted",
                systemImage: outcome.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle",
            )
            .typeToken(.headline)
            .foregroundStyle(Palette.brand.color)
            Text(outcome.message)
                .typeToken(.body)
                .foregroundStyle(Palette.textPrimary.color)
                .accessibilityIdentifier(outcome.succeeded ? "deleteDone" : "deleteError")
            Button("OK", action: dismiss)
                .buttonStyle(.borderedProminent)
                .tint(Palette.brand.color)
                .accessibilityIdentifier("deleteDoneOK")
        }
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface.color, in: RoundedRectangle(cornerRadius: Radius.medium))
        .shadow(color: Palette.textPrimary.color.opacity(0.15), radius: 12, y: 4)
        .padding(Spacing.large)
    }
}
