import DesignSystem
import Model
import SwiftData
import SwiftUI

/// How much room your keepsakes take on this phone (#299): how many photos and videos are kept,
/// and the space everything takes, photos and videos included.
struct StorageUseRow: View {
    @Environment(\.modelContext) private var context
    @State private var summary: String?

    var body: some View {
        LabeledContent("Kept on this phone", value: summary ?? "…")
            .accessibilityIdentifier("storageUse")
            .task { await measure() }
    }

    private func measure() async {
        let videos = (try? context.fetchCount(FetchDescriptor<Photo>(predicate: #Predicate { $0.videoDuration != nil }))) ?? 0
        let all = (try? context.fetchCount(FetchDescriptor<Photo>())) ?? 0
        let bytes = await Task.detached(priority: .utility) { StorageUse.bytesOnDisk() }.value
        summary = StorageUse.summary(photos: all - videos, videos: videos, bytes: bytes)
    }
}

enum StorageUse {
    /// "12 photos, 2 videos · 145 MB".
    static func summary(photos: Int, videos: Int, bytes: Int64) -> String {
        let counts = [
            photos == 1 ? "1 photo" : "\(photos) photos",
            videos == 0 ? nil : (videos == 1 ? "1 video" : "\(videos) videos"),
        ].compactMap(\.self).joined(separator: ", ")
        return "\(counts) · \(bytes.formatted(.byteCount(style: .file)))"
    }

    /// Everything the app keeps in Application Support: the store, with its photos and videos,
    /// and the scan's notes.
    static func bytesOnDisk() -> Int64 {
        guard let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
        else { return 0 }
        var total: Int64 = 0
        for case let url as URL in files {
            let size = (try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0
            total += Int64(size)
        }
        return total
    }
}
