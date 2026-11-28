import Foundation

/// Everything the whole-library scan has done so far (#290), saved as it goes so it survives the
/// app closing, a crash or a restart: which moments were looked at (never looked at twice), and
/// what was found in them, with what's been done with each.
struct ScanState: Codable, Equatable {
    /// Ids of the moments already looked at.
    var processed: Set<String> = []
    /// Moments worth keeping, with their status (suggested, added or dismissed).
    var findings: [InsightFinding] = []
    /// Moments with nothing to keep, and ones whose photos are only in iCloud.
    var nothing = 0
    var offPhone = 0
    /// How many moments the library had when the scan last counted.
    var total = 0
    var startedAt: Date?
    /// When the whole library had been looked through; later runs only look at new photos.
    var finishedAt: Date?

    /// Memories still waiting for a decision, newest first.
    var pending: [InsightFinding] {
        findings.filter { $0.status == .suggested && $0.verdict != nil }
            .sorted { $0.moment.start > $1.moment.start }
    }

    var looked: Int {
        min(processed.count, max(total, processed.count))
    }

    /// 0...1.
    var progress: Double {
        total > 0 ? min(Double(processed.count) / Double(total), 1) : 0
    }
}

/// Where the scan's state is kept: a file in Application Support, on this phone.
struct MemoryScanStore {
    let url: URL

    init(url: URL = Self.defaultURL) {
        self.url = url
    }

    static var defaultURL: URL {
        let base = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true,
        )) ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("memories-scan.json")
    }

    func load() -> ScanState {
        guard let data = try? Data(contentsOf: url), let state = try? JSONDecoder().decode(ScanState.self, from: data) else {
            return ScanState()
        }
        return state
    }

    func save(_ state: ScanState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Forgets everything (Delete all data, or Start over).
    func erase() {
        try? FileManager.default.removeItem(at: url)
    }
}
