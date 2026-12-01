import AVFoundation
import CoreLocation
import DesignSystem
import Inbox
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Share → Artifacts (#300): takes the shared photos and videos into the app group's inbox and
/// says so. The app reads them the next time it opens and offers each as a keepsake, with the
/// rest of that moment. Nothing leaves the phone.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareView(model: model) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        Task { await model.receive(providers) }
    }
}

/// What the extension is doing with what's shared.
@MainActor
@Observable
final class ShareModel {
    enum State: Equatable {
        case saving
        case saved(photos: Int, videos: Int)
        case failed
    }

    private(set) var state = State.saving

    func receive(_ providers: [NSItemProvider]) async {
        guard let inbox = SharedInbox.shared else {
            state = .failed
            return
        }
        var photos = 0
        var videos = 0
        for provider in providers {
            let isVideo = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
            let type = isVideo ? UTType.movie : UTType.image
            guard provider.hasItemConformingToTypeIdentifier(type.identifier),
                  let file = await Self.copy(from: provider, type: type),
                  await (try? inbox.add(file: file, isVideo: isVideo, metadata: isVideo ? Self.videoMetadata(file) : nil)) != nil
            else { continue }
            try? FileManager.default.removeItem(at: file)
            if isVideo {
                videos += 1
            } else {
                photos += 1
            }
        }
        state = photos + videos > 0 ? .saved(photos: photos, videos: videos) : .failed
    }

    /// When and where a video was taken, from its own metadata.
    private static func videoMetadata(_ file: URL) async -> PhotoFileMetadata {
        let asset = AVURLAsset(url: file)
        var found = PhotoFileMetadata()
        found.takenAt = try? await asset.load(.creationDate)?.load(.dateValue)
        let common = await (try? asset.load(.commonMetadata)) ?? []
        if let item = AVMetadataItem.metadataItems(from: common, filteredByIdentifier: .commonIdentifierLocation).first,
           let text = try? await item.load(.stringValue),
           let point = ISO6709.point(text)
        {
            found.latitude = point.latitude
            found.longitude = point.longitude
        }
        return found
    }

    /// The shared file, copied out of the provider (its own copy only lasts while it's read).
    private static func copy(from provider: NSItemProvider, type: UTType) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(for: type, openInPlace: false) { url, _, _ in
                guard let url else {
                    continuation.resume(returning: nil)
                    return
                }
                let copy = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(url.pathExtension)
                continuation.resume(returning: (try? FileManager.default.copyItem(at: url, to: copy)) != nil ? copy : nil)
            }
        }
    }
}

/// The sheet the share opens: the ā, what was added, and Done.
struct ShareView: View {
    let model: ShareModel
    let done: () -> Void

    var body: some View {
        VStack(spacing: Spacing.large) {
            Text("ā")
                .font(.system(size: 34, weight: .heavy, design: .serif))
                .foregroundStyle(Palette.onBrand.color)
                .frame(width: 68, height: 68)
                .background(Palette.brand.color, in: Circle())
                .accessibilityHidden(true)
            switch model.state {
            case .saving:
                ProgressView("Adding to Artifacts…")
            case let .saved(photos, videos):
                Text(Self.title(photos: photos, videos: videos))
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .foregroundStyle(Palette.textPrimary.color)
                    .multilineTextAlignment(.center)
                Text("Open Artifacts to keep it as a keepsake. What else you took then and there is offered too.")
                    .font(.system(.body, design: .serif).italic())
                    .foregroundStyle(Palette.textSecondary.color)
                    .multilineTextAlignment(.center)
            case .failed:
                Text("Artifacts couldn't take that")
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .foregroundStyle(Palette.textPrimary.color)
                Text("Share a photo or a video from Photos.")
                    .foregroundStyle(Palette.textSecondary.color)
            }
            Button("Done", action: done)
                .buttonStyle(.borderedProminent)
                .tint(Palette.brand.color)
                .disabled(model.state == .saving)
                .accessibilityIdentifier("shareDone")
        }
        .padding(Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.color.ignoresSafeArea())
    }

    static func title(photos: Int, videos: Int) -> String {
        switch (photos, videos) {
        case (1, 0): "Added to Artifacts"
        case (0, 1): "Video added to Artifacts"
        default: "\(photos + videos) added to Artifacts"
        }
    }
}

/// A place written the way videos store it, "+51.5074-000.1278+011.000/".
enum ISO6709 {
    static func point(_ text: String) -> (latitude: Double, longitude: Double)? {
        let scanner = Scanner(string: text)
        guard let latitude = scanner.scanDouble(), let longitude = scanner.scanDouble() else { return nil }
        return (latitude, longitude)
    }
}
