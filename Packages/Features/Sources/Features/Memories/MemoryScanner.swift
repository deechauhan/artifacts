import Foundation
import Observation
import Photos
import Storage

/// Looks through the whole photo library for memories, newest first, a moment at a time (#290).
/// It saves its progress every few moments, so closing the app, a crash or a restart carries on
/// where it stopped, and it never looks at a moment twice. A background task (while charging)
/// carries on when the app isn't open. Later runs only look at photos taken since.
@MainActor
@Observable
final class MemoryScanner {
    /// The one scanner, shared by the Journal and the background task.
    static let shared = MemoryScanner()

    enum Phase: Equatable {
        /// Not started: waiting to be allowed to look.
        case idle
        case denied
        /// Counting the library's moments.
        case reading
        case scanning
        /// Stopped by the user or by iOS; carries on from here.
        case paused
        case finished
    }

    private(set) var phase = Phase.idle
    /// What it's doing right now, while it looks (#337).
    private(set) var activity: ScanActivity?
    private(set) var state: ScanState
    private let store: MemoryScanStore
    /// How many moments between saves.
    private let checkpointEvery: Int
    private var stopRequested = false

    init(store: MemoryScanStore = MemoryScanStore(), checkpointEvery: Int = 10) {
        self.store = store
        self.checkpointEvery = checkpointEvery
        state = store.load()
        if state.finishedAt != nil {
            phase = .finished
        } else if state.startedAt != nil {
            phase = .paused
        }
    }

    var isRunning: Bool {
        phase == .reading || phase == .scanning
    }

    /// Whether more of the library is still to be looked at (so the background task is wanted).
    var hasWork: Bool {
        phase == .paused || phase == .scanning || phase == .reading || (phase == .idle && state.startedAt != nil)
    }

    /// Memories waiting for a decision.
    var pending: [InsightFinding] {
        state.pending
    }

    /// Moments from photos shared to Artifacts (#300), offered first.
    var shared: [String] {
        state.shared ?? []
    }

    /// Offers a moment found from a shared photo (#300), first in the queue. One already kept stays
    /// kept; one turned down before is offered again, since it was shared on purpose.
    func offer(_ finding: InsightFinding) {
        if let index = state.findings.firstIndex(where: { $0.id == finding.id }) {
            guard state.findings[index].status != .added else { return }
            state.findings[index].status = .suggested
        } else {
            state.findings.append(finding)
        }
        state.processed.insert(finding.moment.id)
        state.shared = (state.shared ?? []).filter { $0 != finding.id } + [finding.id]
        save()
    }

    /// Asks the scan to stop at the next moment: it saves and goes to `.paused`.
    func pause() {
        stopRequested = true
    }

    /// Looks through whatever hasn't been looked at, until it's all done or `pause()`. Asks for
    /// access first. Safe to call whenever: it does nothing while already running.
    func run() async {
        guard !isRunning else { return }
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        guard status == .authorized || status == .limited else {
            phase = .denied
            return
        }
        stopRequested = false
        phase = .reading
        if state.startedAt == nil {
            state.startedAt = .now
        }
        let sightings = await PhotoInsight.sightings(since: nil)
        // Newest first: what you did last week is the most likely to be kept.
        let moments = MomentGrouper.moments(from: sightings).reversed()
        state.total = moments.count
        state.finishedAt = nil
        phase = .scanning
        save()
        var analyzer = MomentAnalyzer()
        // Photos kept only in iCloud: downloaded to read when on Wi-Fi, else their previews (#306).
        analyzer.downloads = await CloudPhotos.mayDownload()
        analyzer.report = { [weak self] activity in self?.activity = activity }
        defer { activity = nil }
        var sinceSave = 0
        for moment in moments where !state.processed.contains(moment.id) {
            if stopRequested || Task.isCancelled {
                phase = .paused
                save()
                return
            }
            await record(analyzer.analyze(moment), of: moment)
            sinceSave += 1
            if sinceSave >= checkpointEvery {
                save()
                sinceSave = 0
            }
        }
        state.finishedAt = .now
        phase = .finished
        save()
    }

    private func record(_ analysis: MomentAnalyzer.Analysis, of moment: PhotoMoment) {
        if case .offPhone = analysis.outcome {
            // Not read at all: tried again next time, maybe on Wi-Fi (#306).
            state.unreadable = (state.unreadable ?? []).union([moment.id])
            return
        }
        state.processed.insert(moment.id)
        state.unreadable?.remove(moment.id)
        if analysis.fromICloud {
            state.fromICloud = (state.fromICloud ?? 0) + 1
        }
        switch analysis.outcome {
        case .offPhone: break
        case .nothing: state.nothing += 1
        case let .finding(finding): state.findings.append(finding)
        }
    }

    /// Adds a memory as an entry on the day it happened, in the first collection of its kind, and
    /// copies its photos onto it.
    func keep(_ finding: InsightFinding, named name: String, home: MemoryPlaces.HomeGround, repository: Repository) {
        guard let guess = finding.verdict ?? finding.rules,
              let collection = try? repository.collections().first(where: { $0.kind == guess.kind })
        else { return }
        let item = repository.upsertItem(named: name, externalRef: nil, in: collection)
        let entry = repository.addEntry(to: item, date: finding.moment.start)
        try? repository.save()
        if let index = state.findings.firstIndex(where: { $0.id == finding.id }) {
            state.findings[index].keptAs = item.name
        }
        setStatus(.added, of: finding)
        let ids = finding.moment.samples(KeptPhotos.limit)
        let moment = finding.moment
        Task { @MainActor in
            // Where it happened: its country and city, and its pin (#309).
            await MemoryPlaces.place(item, entry: entry, moment: moment, home: home, repository: repository)
            await KeptPhotos.attach(ids: ids, to: entry, repository: repository)
        }
    }

    /// Memories kept before #309 were never given a place: place each once.
    func placeKeptMemories(home: MemoryPlaces.HomeGround, repository: Repository) async {
        for index in state.findings.indices where state.findings[index].status == .added && state.findings[index].keptAs == nil {
            let finding = state.findings[index]
            let kept = MemoryPlaces.kept(finding, repository: repository)
            if let kept {
                await MemoryPlaces.place(kept.item, entry: kept.entry, moment: finding.moment, home: home, repository: repository)
            }
            // Done either way: one that can't be found (renamed, deleted) isn't looked for again.
            if state.findings.indices.contains(index), state.findings[index].id == finding.id {
                state.findings[index].keptAs = kept?.item.name ?? ""
            }
        }
        save()
    }

    /// Turns a memory down: it isn't offered again.
    func dismiss(_ finding: InsightFinding) {
        setStatus(.dismissed, of: finding)
    }

    private func setStatus(_ status: InsightFinding.Status, of finding: InsightFinding) {
        guard let index = state.findings.firstIndex(where: { $0.id == finding.id }) else { return }
        state.findings[index].status = status
        save()
    }

    /// Forgets everything and starts again from the newest photo.
    func startOver() {
        pause()
        store.erase()
        state = ScanState()
        phase = .idle
    }

    /// Delete all data: forgets the scan, however far along, without waiting for anything.
    func forgetEverything() {
        stopRequested = true
        state = ScanState()
        phase = .idle
    }

    private func save() {
        store.save(state)
    }
}
