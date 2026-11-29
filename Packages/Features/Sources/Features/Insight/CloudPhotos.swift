import Foundation
import Network

/// Photos and videos kept in iCloud rather than on the phone (Optimise iPhone Storage), the
/// ones Photos shows blurred until opened (#306). The scan reads them anyway: a medium-size copy
/// from iCloud when it may download, else the small preview Photos keeps on the phone. Nothing
/// leaves the phone: the download is from your own iCloud, by Photos.
enum CloudPhotos {
    static let downloadsKey = "memories.iCloudDownloads"

    /// Whether the scan may download from iCloud (on unless turned off in Settings).
    static var downloadsAllowed: Bool {
        UserDefaults.standard.object(forKey: downloadsKey) as? Bool ?? true
    }

    /// Whether to download now: allowed, and on a network that's neither expensive (mobile data,
    /// a hotspot) nor in Low Data Mode.
    static func mayDownload() async -> Bool {
        guard downloadsAllowed else { return false }
        return await withCheckedContinuation { continuation in
            let monitor = NWPathMonitor()
            let once = Once()
            monitor.pathUpdateHandler = { path in
                guard once.claim() else { return }
                monitor.cancel()
                continuation.resume(returning: path.status == .satisfied && !path.isExpensive && !path.isConstrained)
            }
            monitor.start(queue: .global(qos: .utility))
        }
    }

    /// True the first time only, from any thread.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var claimed = false

        func claim() -> Bool {
            lock.withLock {
                defer { claimed = true }
                return !claimed
            }
        }
    }
}
