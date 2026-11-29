import DesignSystem
import Model
import Storage
import SwiftData
import SwiftUI

/// The cover photo of a thing, stuck on its keepsake (#282): the one you chose, else its newest
/// photo. Nothing at all for a thing with no photos.
struct CoverPolaroid: View {
    let item: Item
    var side: CGFloat = 64
    @Environment(\.modelContext) private var context

    var body: some View {
        if item.isDeleted || item.modelContext == nil {
            EmptyView()
        } else if let photo = Repository(context: context).coverPhoto(of: item), let data = photo.thumbnailData {
            PolaroidPhoto(PhotoThumbnail(id: photo.id.uuidString, data: data).image, side: side)
        }
    }
}
