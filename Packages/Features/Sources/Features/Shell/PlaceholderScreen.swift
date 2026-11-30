import DesignSystem
import SwiftUI

/// Settings placeholder with About and a link to the design catalogue.
struct SettingsScreen: View {
    @Environment(AppLockModel.self) private var lock

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        AboutView()
                    } label: {
                        LabeledContent("About Artifacts", value: AppVersion.current.version)
                    }
                    .accessibilityIdentifier("aboutLink")
                }
                Section("Ink") {
                    InkPicker()
                }
                Section("Your data") {
                    NavigationLink {
                        ExportBackupView()
                    } label: {
                        Label("Back up to Files", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("exportBackupLink")
                    NavigationLink {
                        RestoreBackupView()
                    } label: {
                        Label("Restore from a backup", systemImage: "arrow.down.doc")
                    }
                    .accessibilityIdentifier("restoreBackupLink")
                }
                Section("Photos") {
                    NavigationLink {
                        PhotoMemoriesSettings()
                    } label: {
                        Label("Photo memories", systemImage: "photo.on.rectangle.angled")
                    }
                    .accessibilityIdentifier("photoMemoriesLink")
                    StorageUseRow()
                }
                Section {
                    OnThisDayReminderToggle()
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("A note at 9 in the morning when something you savoured happened on that day in an earlier year.")
                }
                AppLockSettingsSection(model: lock)
                Section("Privacy") {
                    NavigationLink {
                        PrivacyView()
                    } label: {
                        Label("What leaves this phone", systemImage: "lock.shield")
                    }
                    .accessibilityIdentifier("privacyLink")
                    NavigationLink {
                        DeleteDataView()
                    } label: {
                        Label("Delete all data", systemImage: "trash")
                    }
                    .accessibilityIdentifier("deleteDataLink")
                }
                #if DEBUG
                    // Only in builds from Xcode: not something to show people on TestFlight.
                    Section("Developer") {
                        NavigationLink("Design catalogue") {
                            DesignCatalogView()
                        }
                    }
                #endif
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background.color)
            .navigationTitle("Settings")
        }
    }
}
