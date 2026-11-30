import SwiftUI

/// One layer of the Atlas's ink (#339): a path, how it's painted, and how strongly. The globe and
/// the unroll are drawn as a handful of these a frame (all the land in one path, the visited
/// countries in one per ink, the borders in one), as shapes, so the GPU fills them. Drawn in a
/// `Canvas` they were rasterised on the CPU, hundreds of fills a frame, and stuttered.
struct InkLayer {
    enum Paint {
        /// Filled, even-odd so a ring turned inside out at the horizon fills the right way.
        case fill(Color)
        case stroke(Color, width: CGFloat, dash: [CGFloat] = [])
    }

    let path: Path
    let paint: Paint
    var opacity = 1.0
}

/// The layers as shapes, bottom first.
struct InkLayersView: View {
    let layers: [InkLayer]

    var body: some View {
        ZStack {
            ForEach(layers.indices, id: \.self) { index in
                shape(layers[index])
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func shape(_ layer: InkLayer) -> some View {
        switch layer.paint {
        case let .fill(colour):
            layer.path.fill(colour, style: FillStyle(eoFill: true)).opacity(layer.opacity)
        case let .stroke(colour, width, dash):
            layer.path
                .stroke(colour, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
                .opacity(layer.opacity)
        }
    }
}

/// Builds layers by colour: every path painted the same way is added to one.
struct InkLayerBuilder {
    private var order: [String] = []
    private var paths: [String: Path] = [:]
    private var paints: [String: InkLayer.Paint] = [:]
    private var opacities: [String: Double] = [:]

    /// Adds `path` to the layer for `key` (painted `paint`, at `opacity`), made the first time.
    mutating func add(_ path: Path, to key: String, paint: InkLayer.Paint, opacity: Double = 1) {
        if paths[key] == nil {
            order.append(key)
            paths[key] = Path()
            paints[key] = paint
            opacities[key] = opacity
        }
        paths[key]?.addPath(path)
    }

    var layers: [InkLayer] {
        order.compactMap { key in
            guard let path = paths[key], let paint = paints[key] else { return nil }
            return InkLayer(path: path, paint: paint, opacity: opacities[key] ?? 1)
        }
    }
}
