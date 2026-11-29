import AVKit
import DesignSystem
import Model
import SwiftUI
#if canImport(UIKit)
    import UIKit
#else
    import AppKit
#endif

/// One photo the viewer can show (#298): its thumbnail straight away, and the full-size copy kept
/// in the app, read only when it's on screen.
struct ViewablePhoto: Identifiable {
    let id: String
    let thumbnail: Data?
    let takenAt: Date?
    /// The full-size copy; nil if there's none (or the photo has since been deleted).
    let full: @MainActor () -> Data?
    /// For a video (#299): how long it runs, and the video itself, read only when it plays.
    var duration: Double?
    var video: (@MainActor () -> Data?)?

    var isVideo: Bool {
        duration != nil
    }
}

extension ViewablePhoto {
    /// A kept photo. Reading it after it's been deleted gives nothing rather than crashing.
    @MainActor
    init(_ photo: Photo) {
        id = photo.id.uuidString
        thumbnail = photo.thumbnailData
        takenAt = photo.takenAt
        full = { [weak photo] in
            guard let photo, !photo.isDeleted, photo.modelContext != nil else { return nil }
            return photo.imageData
        }
        duration = photo.videoDuration
        if photo.isVideo {
            video = { [weak photo] in
                guard let photo, !photo.isDeleted, photo.modelContext != nil else { return nil }
                return photo.videoData
            }
        }
    }

    /// A thumbnail on a form (kept, or picked and waiting to be sealed).
    init(_ thumbnail: PhotoThumbnail) {
        id = thumbnail.id
        self.thumbnail = thumbnail.data
        takenAt = thumbnail.takenAt
        full = thumbnail.full ?? { nil }
        duration = thumbnail.videoDuration
        video = thumbnail.video
    }
}

/// Which photos to show, starting where.
struct PhotoViewerRequest: Identifiable {
    let photos: [ViewablePhoto]
    let start: String

    var id: String {
        start
    }
}

extension View {
    /// Shows photos full screen while `request` is set (#298), zooming out of the thumbnail with
    /// that id in `namespace`, when given.
    func photoViewer(_ request: Binding<PhotoViewerRequest?>, zoomingFrom namespace: Namespace.ID? = nil) -> some View {
        #if os(iOS)
            fullScreenCover(item: request) { request in
                if let namespace {
                    PhotoViewer(request: request)
                        .navigationTransition(.zoom(sourceID: request.start, in: namespace))
                } else {
                    PhotoViewer(request: request)
                }
            }
        #else
            sheet(item: request) { PhotoViewer(request: $0) }
        #endif
    }

    /// Marks a thumbnail as where the viewer zooms out of.
    @ViewBuilder
    func photoViewerSource(id: String, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }
}

/// A thing's photos, full screen (#298): swipe between them, pinch or double-tap to zoom, swipe
/// down (or the close button, or VoiceOver's escape) to go back. When each was taken, underneath.
struct PhotoViewer: View {
    let photos: [ViewablePhoto]
    @State private var selection: String
    @State private var isZoomed = false
    @State private var dragDown: CGFloat = 0
    @Environment(\.dismiss) private var dismiss

    init(request: PhotoViewerRequest) {
        photos = request.photos
        _selection = State(initialValue: request.start)
    }

    private var index: Int {
        photos.firstIndex { $0.id == selection } ?? 0
    }

    var body: some View {
        ZStack {
            Color.black
                .opacity(1 - min(dragDown / 500, 0.5))
                .ignoresSafeArea()
            pages
                .offset(y: dragDown)
                .simultaneousGesture(closeDrag, including: isZoomed ? .subviews : .all)
        }
        .overlay(alignment: .topTrailing) { closeButton }
        .overlay(alignment: .bottom) { caption }
        .accessibilityAction(.escape) { dismiss() }
    }

    @ViewBuilder
    private var pages: some View {
        let tabs = TabView(selection: $selection) {
            ForEach(photos) { photo in
                Group {
                    if photo.isVideo {
                        VideoPage(photo: photo)
                    } else {
                        ZoomablePhoto(photo: photo, isZoomed: $isZoomed)
                    }
                }
                .tag(photo.id)
            }
        }
        #if os(iOS)
            tabs.tabViewStyle(.page(indexDisplayMode: .never))
        #else
            tabs
        #endif
    }

    /// Swipe down to close, when not zoomed in.
    private var closeDrag: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { value in
                guard value.translation.height > abs(value.translation.width) else { return }
                dragDown = max(0, value.translation.height)
            }
            .onEnded { value in
                if value.translation.height > 140 || value.predictedEndTranslation.height > 400 {
                    dismiss()
                } else {
                    withAnimation(.snappy) { dragDown = 0 }
                }
            }
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.4), in: Circle())
        }
        .buttonStyle(.plain)
        .padding(Spacing.large)
        .accessibilityLabel("Close")
        .accessibilityIdentifier("photoViewerClose")
        .opacity(dragDown > 0 ? 0 : 1)
    }

    private var caption: some View {
        VStack(spacing: Spacing.xs) {
            if let taken = photos[safe: index]?.takenAt {
                Text(taken.formatted(date: .long, time: .shortened))
                    .typeToken(.callout)
            }
            if photos.count > 1 {
                Text("\(index + 1) of \(photos.count)")
                    .typeToken(.caption)
                    .monospacedDigit()
                    .opacity(0.7)
            }
        }
        .foregroundStyle(.white)
        .padding(Spacing.large)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .top, endPoint: .bottom))
        .opacity(isZoomed || dragDown > 0 ? 0 : 1)
        // VoiceOver: swipe up or down on the counter to move between photos.
        .accessibilityElement(children: .combine)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(by: 1)
            case .decrement: step(by: -1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("photoViewerCaption")
    }

    private func step(by offset: Int) {
        guard let next = photos[safe: index + offset] else { return }
        selection = next.id
    }
}

/// One photo, fitted to the screen: pinch or double-tap to zoom, drag to look around when zoomed.
/// Shows the thumbnail at once, then the full-size copy once it's decoded (off the main thread).
private struct ZoomablePhoto: View {
    let photo: ViewablePhoto
    @Binding var isZoomed: Bool
    @State private var full: Image?
    @State private var scale: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var pan: CGSize = .zero

    private static let doubleTapScale: CGFloat = 2.5
    private static let maximumScale: CGFloat = 5

    var body: some View {
        GeometryReader { proxy in
            shown
                .resizable()
                .scaledToFit()
                .frame(width: proxy.size.width, height: proxy.size.height)
                .scaleEffect(scale * pinch)
                .offset(x: offset.width + pan.width, y: offset.height + pan.height)
                .gesture(magnify(in: proxy.size))
                .gesture(panGesture(in: proxy.size), including: scale > 1 ? .all : .subviews)
                .onTapGesture(count: 2) { toggleZoom() }
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isImage)
                .accessibilityZoomAction { action in
                    withAnimation(.snappy) {
                        setScale(action.direction == .zoomIn ? min(scale * 2, Self.maximumScale) : max(scale / 2, 1))
                    }
                }
                .accessibilityIdentifier("photoViewerImage")
        }
        .task(id: photo.id) { full = await Self.decode(photo.full() ?? photo.thumbnail) }
        .onDisappear {
            // Swiped away: back to fitted.
            setScale(1)
        }
    }

    private var shown: Image {
        if let full {
            return full
        }
        if let thumbnail = photo.thumbnail {
            return PhotoThumbnail(id: photo.id, data: thumbnail).image
        }
        return Image(systemName: "photo")
    }

    private var label: String {
        guard let taken = photo.takenAt else { return "Photo" }
        return "Photo, \(taken.formatted(date: .long, time: .shortened))"
    }

    private func magnify(in size: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { value in
                withAnimation(.snappy) {
                    setScale(min(max(scale * value.magnification, 1), Self.maximumScale))
                    offset = clamped(offset, in: size)
                }
            }
    }

    private func panGesture(in size: CGSize) -> some Gesture {
        DragGesture()
            .updating($pan) { value, state, _ in state = value.translation }
            .onEnded { value in
                let moved = CGSize(
                    width: offset.width + value.translation.width,
                    height: offset.height + value.translation.height,
                )
                withAnimation(.snappy) { offset = clamped(moved, in: size) }
            }
    }

    private func toggleZoom() {
        withAnimation(.snappy) { setScale(scale > 1 ? 1 : Self.doubleTapScale) }
    }

    private func setScale(_ value: CGFloat) {
        scale = value
        if value <= 1 {
            offset = .zero
        }
        isZoomed = value > 1
    }

    /// Keeps a zoomed photo from being dragged off the screen.
    private func clamped(_ proposed: CGSize, in size: CGSize) -> CGSize {
        let maxX = size.width * (scale - 1) / 2
        let maxY = size.height * (scale - 1) / 2
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY),
        )
    }

    /// Decodes the image away from the main thread, ready to draw.
    private static func decode(_ data: Data?) async -> Image? {
        guard let data else { return nil }
        #if canImport(UIKit)
            let decoded = await Task.detached(priority: .userInitiated) {
                UIImage(data: data)?.preparingForDisplay()
            }.value
            return decoded.map(Image.init(uiImage:))
        #else
            return NSImage(data: data).map(Image.init(nsImage:))
        #endif
    }
}

/// A kept video, playing (#299): sound off until you turn it on, with the system's controls. The
/// video is written to a temporary file to play (AVPlayer plays files, not data); iOS clears it.
private struct VideoPage: View {
    let photo: ViewablePhoto
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            if let player {
                VideoPlayer(player: player)
            } else {
                poster
                ProgressView()
                    .tint(.white)
            }
        }
        .accessibilityLabel(VideoText.label(duration: photo.duration, takenAt: photo.takenAt))
        .accessibilityIdentifier("photoViewerVideo")
        .task(id: photo.id) { await start() }
        .onDisappear { player?.pause() }
    }

    @ViewBuilder
    private var poster: some View {
        if let thumbnail = photo.thumbnail {
            PhotoThumbnail(id: photo.id, data: thumbnail).image
                .resizable()
                .scaledToFit()
        }
    }

    private func start() async {
        guard player == nil, let data = photo.video?() else { return }
        let name = "\(photo.id).mov"
        let url = await Task.detached(priority: .userInitiated) { () -> URL? in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("videos", isDirectory: true)
            let url = folder.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
            }
            return url
        }.value
        guard let url else { return }
        let player = AVPlayer(url: url)
        player.isMuted = true
        self.player = player
        player.play()
    }
}

/// The words for a video.
enum VideoText {
    /// "0:12", "1:05:03".
    static func duration(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded()).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    /// "1 photo", "3 photos, 1 video", "1 video".
    static func count(photos: Int, videos: Int) -> String {
        [
            photos == 0 ? nil : (photos == 1 ? "1 photo" : "\(photos) photos"),
            videos == 0 ? nil : (videos == 1 ? "1 video" : "\(videos) videos"),
        ].compactMap(\.self).joined(separator: ", ")
    }

    static func label(duration: Double?, takenAt: Date?) -> String {
        var parts = ["Video"]
        if let duration {
            parts.append(Self.duration(duration))
        }
        if let takenAt {
            parts.append(takenAt.formatted(date: .long, time: .shortened))
        }
        return parts.joined(separator: ", ")
    }
}

/// The play mark and length on a video's thumbnail (#299).
struct VideoBadge: View {
    let duration: Double

    var body: some View {
        Label(VideoText.duration(duration), systemImage: "play.fill")
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(.black.opacity(0.5), in: Capsule())
            .padding(3)
            .accessibilityHidden(true)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
