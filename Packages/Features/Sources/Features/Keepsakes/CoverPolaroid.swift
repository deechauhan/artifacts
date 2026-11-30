import DesignSystem
import Model
import Storage
import SwiftData
import SwiftUI

/// The cover photo of a thing, stuck on its keepsake (#282): the one you chose, else its newest
/// photo, else a picture kept from Wikimedia Commons. Nothing at all for a thing with none.
struct CoverPolaroid: View {
    let item: Item
    var side: CGFloat = 64
    @Environment(\.modelContext) private var context

    var body: some View {
        if item.isDeleted || item.modelContext == nil {
            EmptyView()
        } else if let photo = Repository(context: context).coverPhoto(of: item), let data = photo.thumbnailData {
            PolaroidPhoto(PhotoThumbnail(id: photo.id.uuidString, data: data).image, side: side)
        } else if let picture = item.picture {
            PolaroidPhoto(PhotoThumbnail(id: "picture-\(item.id.uuidString)", data: picture).image, side: side)
        }
    }
}
