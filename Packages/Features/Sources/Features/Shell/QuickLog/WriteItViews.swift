import DesignSystem
import Model
import Storage
import SwiftData
import SwiftUI

/// "Or write it": the sentence field at the top of quick-log (#316), shown only where Apple's
/// on-device model is. Reading it shows the draft to confirm.
struct WriteItField: View {
    let collections: [ExperienceCollection]
    let onDraft: (WrittenDraft) -> Void
    @State private var sentence = ""
    @State private var reading = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.small) {
                Image(systemName: "pencil.line")
                    .foregroundStyle(Palette.brand.color)
                    .accessibilityHidden(true)
                TextField("Or write it: flat white at Prufrock with Asha yesterday", text: $sentence, axis: .vertical)
                    .font(.system(.body, design: .serif))
                    .lineLimit(1 ... 3)
                    .submitLabel(.done)
                    .onSubmit(read)
                    .accessibilityLabel("Write what you savoured")
                    .accessibilityIdentifier("writeItField")
                if reading {
                    ProgressView()
                } else if !sentence.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button("Read", systemImage: "arrow.up.circle.fill", action: read)
                        .labelStyle(.iconOnly)
                        .font(.title2)
                        .tint(Palette.brand.color)
                        .accessibilityIdentifier("writeItRead")
                }
            }
            .padding(Spacing.medium)
            .background(Palette.surface.color, in: RoundedRectangle(cornerRadius: Radius.medium))
            if failed {
                Text("Couldn't make that out. Try saying what it was and where, or pick a blank below.")
                    .typeToken(.caption)
                    .foregroundStyle(Palette.textSecondary.color)
            }
        }
    }

    private func read() {
        let text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !reading else { return }
        reading = true
        failed = false
        Task { @MainActor in
            let draft = await SentenceReader.read(text, collections: collections)
            reading = false
            if let draft, draft.collectionID != nil, !draft.name.isEmpty {
                onDraft(draft)
            } else {
                failed = true
            }
        }
    }
}

/// The draft a sentence was read into (#316): everything it made out, to check or change, then
/// Seal. Nothing is saved before that.
struct WrittenDraftView: View {
    @State var draft: WrittenDraft
    let collections: [ExperienceCollection]
    let startedAt: Date
    let onSealed: (String, UUID) -> Void
    let onCancel: () -> Void
    @Environment(\.modelContext) private var context

    private var collection: ExperienceCollection? {
        collections.first { $0.id == draft.collectionID }
    }

    var body: some View {
        Form {
            Section {
                Picker("Drawer", selection: $draft.collectionID) {
                    ForEach(collections) { collection in
                        Text(collection.name).tag(Optional(collection.id))
                    }
                }
                .accessibilityIdentifier("writtenDrawer")
                TextField("Name", text: $draft.name)
                    .font(.system(.title3, design: .serif, weight: .semibold))
                    .accessibilityIdentifier("writtenName")
                DatePicker("When", selection: $draft.date, in: ...Date.now, displayedComponents: .date)
            } header: {
                Text("Read from what you wrote")
            }
            Section {
                TextField("With", text: list($draft.people))
                    .accessibilityIdentifier("writtenPeople")
                TextField("Tags", text: list($draft.tags))
                    .accessibilityIdentifier("writtenTags")
                if collection?.ratingMode == .stars {
                    Stepper(value: Binding(get: { draft.rating ?? 0 }, set: { draft.rating = $0 == 0 ? nil : $0 }), in: 0 ... 5) {
                        Text(draft.rating.map { String(repeating: "ā ", count: $0) } ?? "No rating")
                            .font(.system(.body, design: .serif))
                    }
                }
                TextField("A note to your future self", text: $draft.note, axis: .vertical)
                    .font(.system(.body, design: .serif).italic())
                    .lineLimit(1 ... 4)
            }
            if collection?.ratingMode == .ranked {
                Section {
                    Text("It goes in unranked; it's placed the next time you savour something there.")
                        .typeToken(.caption)
                        .foregroundStyle(Palette.textSecondary.color)
                }
            }
            Section {
                Button("Seal it", systemImage: "seal.fill", action: seal)
                    .disabled(collection == nil || draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("writtenSeal")
                Button("Start again", role: .cancel, action: onCancel)
            }
        }
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("writtenDraft")
    }

    /// A list as "Asha, Sam" in a text field.
    private func list(_ values: Binding<[String]>) -> Binding<String> {
        Binding(
            get: { values.wrappedValue.joined(separator: ", ") },
            set: { text in
                values.wrappedValue = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            },
        )
    }

    private func seal() {
        guard let collection else { return }
        let repository = Repository(context: context)
        guard let entry = try? repository.seal(draft, in: collection) else { return }
        onSealed(QuickLogFlow.toast(seconds: Date.now.timeIntervalSince(startedAt), collection: collection.name), entry.id)
    }
}
