import DesignSystem
import Geo
import MapKit
import SwiftUI

/// The flat map the globe unrolls into (#339): Apple's own Mercator projection, framed exactly as
/// the map will be shown when it takes over, so the hand-over is a fade between two pictures of
/// the same place. Its middle keeps the globe's scale, so unrolling flattens the edges out from a
/// centre that stays put.
struct AtlasFlatFrame: Equatable {
    let size: CGSize
    /// The longitude at the middle.
    let longitude: Double
    /// The middle's Mercator height, in degrees (see `mercator`).
    let middle: Double
    /// Degrees of longitude across the width.
    let span: Double

    /// Mercator's edge: the map stops at ±85.05°, where its height is ±180 in these units.
    static let edge = 180.0

    /// Mercator height of `latitude`, in degrees: the map's y, with the equator at 0.
    static func mercator(_ latitude: Double) -> Double {
        let radians = min(max(latitude, -85.0511), 85.0511) * .pi / 180
        return log(tan(.pi / 4 + radians / 2)) * 180 / .pi
    }

    /// The latitude at Mercator height `height`.
    static func latitude(mercator height: Double) -> Double {
        (2 * atan(exp(height * .pi / 180)) - .pi / 2) * 180 / .pi
    }

    /// A frame about `centre`, `span` degrees wide, kept inside the map's top and bottom.
    init(centre: GeoPoint, span: Double, size: CGSize) {
        self.size = size
        let span = min(max(span, 2), 300)
        self.span = span
        longitude = GlobeCamera.wrap(centre.longitude)
        let scale = Double(size.width) / span
        let half = Double(size.height) / 2 / max(scale, 1e-9)
        let wanted = Self.mercator(centre.latitude)
        middle = half >= Self.edge ? 0 : min(max(wanted, -Self.edge + half), Self.edge - half)
    }

    /// The frame showing what Apple's map shows in `rect` (its visible map rect).
    init(mapRect rect: MKMapRect, size: CGSize) {
        let world = MKMapSize.world.width
        let centre = MKMapPoint(x: rect.midX, y: rect.midY).coordinate
        self.init(
            centre: GeoPoint(longitude: centre.longitude, latitude: centre.latitude),
            span: rect.width / world * 360,
            size: size,
        )
    }

    /// Points per degree of longitude.
    var scale: Double {
        Double(size.width) / span
    }

    var centre: GeoPoint {
        GeoPoint(longitude: longitude, latitude: Self.latitude(mercator: middle))
    }

    /// Where a point `relative` degrees east of the middle, at `latitude`, lands.
    func point(relative: Double, latitude: Double) -> CGPoint {
        CGPoint(
            x: Double(size.width) / 2 + relative * scale,
            y: Double(size.height) / 2 - (Self.mercator(latitude) - middle) * scale,
        )
    }

    /// Where `point` lands, the short way round from the middle.
    func point(_ point: GeoPoint) -> CGPoint {
        self.point(relative: GlobeCamera.wrap(point.longitude - longitude), latitude: point.latitude)
    }

    /// The geographic point under a screen point.
    func geoPoint(at point: CGPoint) -> GeoPoint {
        let relative = Double(point.x - size.width / 2) / scale
        let height = middle - Double(point.y - size.height / 2) / scale
        return GeoPoint(longitude: GlobeCamera.wrap(longitude + relative), latitude: Self.latitude(mercator: height))
    }

    /// The same view as one of Apple's map rects, to hand to the map.
    var mapRect: MKMapRect {
        let unit = MKMapSize.world.width / 360
        let width = span * unit
        let height = width * Double(size.height) / Double(max(size.width, 1))
        let x = (longitude + 180) * unit - width / 2
        let y = (Self.edge - middle) * unit - height / 2
        return MKMapRect(x: x, y: y, width: width, height: height)
    }

    /// How wide (in degrees) the flat map is when its middle matches a globe of `radius` points.
    static func span(width: CGFloat, globeRadius radius: Double) -> Double {
        Double(width) / max(radius * .pi / 180, 1e-9)
    }
}

/// The unroll or roll-up in flight: a pure function of the time, so a `TimelineView` draws each
/// frame in step with the screen (no timers).
struct AtlasMorph: Equatable, Identifiable {
    enum Direction {
        /// From the globe to the flat map.
        case unroll
        /// From the flat map to the globe.
        case rollUp
    }

    let id = UUID()
    let direction: Direction
    /// Where it starts (0 the globe, 1 flat): a pinch may have unrolled some of it already.
    let from: Double
    let start: Date
    let duration: Double

    /// A whole unroll or roll-up.
    static let duration = 0.8

    var target: Double {
        direction == .unroll ? 1 : 0
    }

    var end: Date {
        start.addingTimeInterval(duration)
    }

    /// How unrolled it is at `date`: eased, held at `from` until it starts.
    func progress(at date: Date) -> Double {
        let elapsed = duration > 0 ? min(max(date.timeIntervalSince(start) / duration, 0), 1) : 1
        return from + (target - from) * GlobeMovement.easeInOut(elapsed)
    }

    func isFinished(at date: Date) -> Bool {
        date >= end
    }

    static func == (lhs: AtlasMorph, rhs: AtlasMorph) -> Bool {
        lhs.id == rhs.id
    }
}

/// Everything the morph needs to draw one frame.
struct AtlasMorphScene {
    let camera: GlobeCamera
    /// The globe's radius, zoom included.
    let radius: Double
    let flat: AtlasFlatFrame
    let colours: GlobeColours
    let visited: Set<String>
    let places: [AtlasPlace]
    let routes: [AtlasRoute]
    let placeSize: Double
    let ringColour: Color
}

/// Where each outline lands on the flat map, worked out once per frame (not per animation
/// frame): every ring unwrapped from the flat map's middle, so one that straddles the far edge
/// runs on off the side instead of streaking across.
final class AtlasFlatOutlines {
    let frame: AtlasFlatFrame
    let land: [[CGPoint]]
    let countries: [[[CGPoint]]]

    init(frame: AtlasFlatFrame, world: InkGlobeWorld = .shared) {
        self.frame = frame
        land = world.land.map { Self.flat($0, frame: frame) }
        countries = world.countries.map { country in country.rings.map { Self.flat($0, frame: frame) } }
    }

    private static func flat(_ ring: GlobeRing, frame: AtlasFlatFrame) -> [CGPoint] {
        var points: [CGPoint] = []
        points.reserveCapacity(ring.coarse.count)
        var relative = 0.0
        var previous: Double?
        for vector in ring.coarse {
            let geo = GlobeSphere.point(vector)
            if let last = previous {
                relative += GlobeCamera.wrap(geo.longitude - last)
            } else {
                relative = GlobeCamera.wrap(geo.longitude - frame.longitude)
            }
            previous = geo.longitude
            points.append(frame.point(relative: relative, latitude: geo.latitude))
        }
        return points
    }
}

/// The globe `progress` of the way to the flat map: every point slides from where the globe
/// shows it to where the map does, the sea opens out from a ball to the whole screen, and what was
/// round the back fades in as it comes round. Pins and routes travel with the land, in the
/// globe's own colours, so nothing pops in or out.
struct AtlasMorphRenderer {
    let scene: AtlasMorphScene
    let outlines: AtlasFlatOutlines
    let projection: GlobeProjection

    init(scene: AtlasMorphScene, outlines: AtlasFlatOutlines) {
        self.scene = scene
        self.outlines = outlines
        let size = scene.flat.size
        projection = GlobeProjection(
            camera: scene.camera,
            centre: CGPoint(x: size.width / 2, y: size.height / 2),
            radius: scene.radius,
        )
    }

    /// The sea: the ball opening out into the whole screen.
    func sea(progress: Double) -> Path {
        let disc = CGRect(
            x: projection.centre.x - projection.radius,
            y: projection.centre.y - projection.radius,
            width: projection.radius * 2,
            height: projection.radius * 2,
        )
        let full = CGRect(origin: .zero, size: scene.flat.size)
        return Path(roundedRect: Self.mix(disc, full, progress), cornerRadius: projection.radius * (1 - progress))
    }

    /// The land and its ink, one path for each colour, what faces you at full strength and what
    /// was round the back coming in as it unrolls; then the borders.
    func landLayers(progress: Double) -> [InkLayer] {
        let colours = scene.colours
        let world = InkGlobeWorld.shared
        var builder = InkLayerBuilder()
        var edges = Path()
        var farEdges = Path()
        for (ring, flat) in zip(world.land, outlines.land) {
            let (path, facing) = morphed(ring, flat: flat, progress: progress)
            builder.add(path, to: facing ? "land" : "land-far", paint: .fill(colours.land), opacity: facing ? 1 : progress)
        }
        for (country, flats) in zip(world.countries, outlines.countries) {
            let ink = scene.visited.contains(country.code) ? colours.visited(country.code) : colours.land
            for (ring, flat) in zip(country.rings, flats) {
                let (path, facing) = morphed(ring, flat: flat, progress: progress)
                let key = facing ? "ink-\(ink)" : "far-\(ink)"
                builder.add(path, to: key, paint: .fill(ink), opacity: facing ? 1 : progress)
                if facing {
                    edges.addPath(path)
                } else {
                    farEdges.addPath(path)
                }
            }
        }
        return builder.layers + [
            InkLayer(path: edges, paint: .stroke(colours.edge, width: 0.5)),
            InkLayer(path: farEdges, paint: .stroke(colours.edge, width: 0.5), opacity: progress),
        ]
    }

    /// The trips and the places, travelling with the land.
    func topLayers(progress: Double) -> [InkLayer] {
        routeLayers(progress: progress) + placeLayers(progress: progress)
    }

    /// One ring between the globe and the flat map, and whether it faces you on the globe.
    private func morphed(_ ring: GlobeRing, flat: [CGPoint], progress: Double) -> (Path, Bool) {
        var points: [CGPoint] = []
        points.reserveCapacity(flat.count)
        for (vector, map) in zip(ring.coarse, flat) {
            points.append(position(of: vector, flat: map, progress: progress))
        }
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return (path, projection.view(ring.middle).z > -0.05)
    }

    /// Where a world vector is drawn `progress` of the way from the globe (pushed to the rim when
    /// it's round the back) to `flat`.
    private func position(of vector: SIMD3<Double>, flat: CGPoint, progress: Double) -> CGPoint {
        let view = projection.view(vector)
        let globe = view.z > 0 ? projection.screen(view) : projection.limb(view)
        return Self.mix(globe, flat, progress)
    }

    private func placeLayers(progress: Double) -> [InkLayer] {
        let size = scene.placeSize
        var builder = InkLayerBuilder()
        var rings = Path()
        var farRings = Path()
        for place in scene.places {
            let vector = GlobeSphere.vector(place.point)
            let facing = projection.view(vector).z > 0
            guard facing || progress > 0.02 else { continue }
            let point = position(of: vector, flat: scene.flat.point(place.point), progress: progress)
            let dot = Path(ellipseIn: CGRect(x: point.x - size, y: point.y - size, width: size * 2, height: size * 2))
            builder.add(
                dot,
                to: facing ? "dot-\(place.ink)" : "far-dot-\(place.ink)",
                paint: .fill(place.ink),
                opacity: facing ? 1 : progress,
            )
            if facing {
                rings.addPath(dot)
            } else {
                farRings.addPath(dot)
            }
        }
        return builder.layers + [
            InkLayer(path: rings, paint: .stroke(scene.ringColour, width: 1.5)),
            InkLayer(path: farRings, paint: .stroke(scene.ringColour, width: 1.5), opacity: progress),
        ]
    }

    private func routeLayers(progress: Double) -> [InkLayer] {
        scene.routes.map { route in
            var path = Path()
            var allFacing = true
            var first = true
            for (start, end) in zip(route.stops, route.stops.dropFirst()) {
                for point in AtlasLogic.greatCircle(from: start, to: end) {
                    let vector = GlobeSphere.vector(point)
                    allFacing = allFacing && projection.view(vector).z > 0
                    let spot = position(of: vector, flat: scene.flat.point(point), progress: progress)
                    if first {
                        path.move(to: spot)
                        first = false
                    } else {
                        path.addLine(to: spot)
                    }
                }
            }
            return InkLayer(path: path, paint: .stroke(route.ink, width: 2, dash: [1, 5]), opacity: allFacing ? 1 : progress)
        }
    }

    static func mix(_ start: CGPoint, _ end: CGPoint, _ fraction: Double) -> CGPoint {
        CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
    }

    static func mix(_ start: CGRect, _ end: CGRect, _ fraction: Double) -> CGRect {
        CGRect(
            x: start.minX + (end.minX - start.minX) * fraction,
            y: start.minY + (end.minY - start.minY) * fraction,
            width: start.width + (end.width - start.width) * fraction,
            height: start.height + (end.height - start.height) * fraction,
        )
    }
}

/// One frame of the morph, at `progress` (0 the globe, 1 the flat map).
struct AtlasMorphFrame: View {
    let scene: AtlasMorphScene
    let outlines: AtlasFlatOutlines
    let progress: Double

    var body: some View {
        let renderer = AtlasMorphRenderer(scene: scene, outlines: outlines)
        let progress = min(max(progress, 0), 1)
        let sea = renderer.sea(progress: progress)
        let size = scene.flat.size
        let centre = renderer.projection.centre
        let radius = renderer.projection.radius
        ZStack {
            sea.fill(scene.colours.sea)
            InkLayersView(layers: renderer.landLayers(progress: progress))
            // The ball's shade and rim go as it flattens.
            sea.fill(RadialGradient(
                colors: [.clear, scene.colours.shade],
                center: UnitPoint(x: centre.x / max(size.width, 1), y: centre.y / max(size.height, 1)),
                startRadius: radius * 0.55,
                endRadius: radius,
            ))
            .opacity(1 - progress)
            sea.stroke(scene.colours.rim, lineWidth: 1).opacity(1 - progress)
            InkLayersView(layers: renderer.topLayers(progress: progress))
        }
        .allowsHitTesting(false)
    }
}

/// The ball's shade towards its rim, so it reads as a ball rather than a disc, and the rim.
struct GlobeShade: View {
    let colours: GlobeColours
    let radius: Double

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(
                colors: [.clear, colours.shade],
                center: .center,
                startRadius: radius * 0.55,
                endRadius: radius,
            ))
            Circle().stroke(colours.rim, lineWidth: 1)
        }
        .frame(width: radius * 2, height: radius * 2)
        .allowsHitTesting(false)
    }
}

/// The morph as a view: the theme's backdrop and every frame of `morph` in step with the screen.
struct AtlasMorphLayer: View {
    let scene: AtlasMorphScene
    let outlines: AtlasFlatOutlines
    let backdrop: AnyShapeStyle
    let morph: AtlasMorph

    var body: some View {
        TimelineView(.animation) { timeline in
            AtlasMorphFrame(scene: scene, outlines: outlines, progress: morph.progress(at: timeline.date))
        }
        .background(backdrop)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
