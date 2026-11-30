import AVFoundation
import CoreVideo
import DesignSystem
import SwiftUI

/// Through time as a video (#338): the globe poster at each stop, a frame a step, written as an
/// MP4 to share. Drawn on the phone.
@MainActor
enum AtlasTimelapse {
    /// One step of the video.
    struct Frame {
        let visited: Set<String>
        let places: [AtlasPlace]
        let label: String
    }

    /// The video's frame size, in pixels (the poster card at 3x).
    static let size = CGSize(width: AtlasPosterView.size.width * 3, height: AtlasPosterView.size.height * 3)

    /// Writes `frames` as a video, each held for `beat` and the last for longer; nil if it couldn't.
    static func video(of frames: [Frame], theme: AtlasTheme, trips: Int, beat: Double) async -> URL? {
        guard !frames.isEmpty else { return nil }
        let url = FileManager.default.temporaryDirectory.appending(path: "Artifacts through time.mp4")
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
        var time = CMTime.zero
        for (index, frame) in frames.enumerated() {
            let poster = AtlasPosterView(
                visited: frame.visited, places: frame.places, routes: [], trips: trips, theme: theme, caption: frame.label,
            )
            let renderer = ImageRenderer(content: poster)
            renderer.scale = 3
            guard let image = renderer.cgImage,
                  let buffer = pixelBuffer(of: image, pool: adaptor.pixelBufferPool) else { continue }
            while !input.isReadyForMoreMediaData {
                try? await Task.sleep(for: .milliseconds(5))
            }
            adaptor.append(buffer, withPresentationTime: time)
            let hold = index == frames.count - 1 ? max(beat * 4, 2) : beat
            time = CMTimeAdd(time, CMTime(seconds: hold, preferredTimescale: 600))
        }
        // The last frame's hold: one more frame at the very end.
        if let image = ImageRenderer(content: AtlasPosterView(
            visited: frames[frames.count - 1].visited, places: frames[frames.count - 1].places, routes: [], trips: trips,
            theme: theme, caption: frames[frames.count - 1].label,
        )).cgImage, let buffer = pixelBuffer(of: image, pool: adaptor.pixelBufferPool) {
            while !input.isReadyForMoreMediaData {
                try? await Task.sleep(for: .milliseconds(5))
            }
            adaptor.append(buffer, withPresentationTime: time)
        }
        input.markAsFinished()
        await writer.finishWriting()
        return writer.status == .completed ? url : nil
    }

    private static func pixelBuffer(of image: CGImage, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        guard let pool else { return nil }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let buffer = made else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue,
        ) else { return nil }
        context.draw(image, in: CGRect(origin: .zero, size: size))
        return buffer
    }
}

/// Making the video, then sharing it.
struct AtlasTimelapseSheet: View {
    let frames: [AtlasTimelapse.Frame]
    let theme: AtlasTheme
    let trips: Int
    let beat: Double
    @State private var video: URL?
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: Spacing.large) {
                if let video {
                    Label("Your map, through time", systemImage: "film")
                        .typeToken(.title)
                        .foregroundStyle(Palette.textPrimary.color)
                    ShareLink(item: video) {
                        Label("Share the video", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.brand.color)
                    .accessibilityIdentifier("atlasTimelapseShare")
                } else if failed {
                    Text("The video couldn't be made.")
                        .foregroundStyle(Palette.textSecondary.color)
                } else {
                    ProgressView("Making the video, \(frames.count) steps…")
                }
            }
            .padding(Spacing.large)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.background.color)
            .navigationTitle("Through time")
            .navigationBarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                video = await AtlasTimelapse.video(of: frames, theme: theme, trips: trips, beat: beat)
                failed = video == nil
            }
        }
    }
}
