import DesignSystem
import Geo
import SwiftUI

/// The Atlas's globe (#307): the whole world as one big ink ball, every country you've been to
/// inked and every place you've savoured a dot in its collection's colour. Roll it with a finger
/// (it coasts, and slows), pinch to zoom in on a corner of it, tap a dot for that place or a
/// country for what you savoured there. VoiceOver reads it as one summary; the filter and the
/// country sheets are the way round it.
struct AtlasGlobe: View {
    let visited: Set<String>
    let places: [AtlasPlace]
    /// Trips to draw as dotted lines (#321).
    var routes: [AtlasRoute] = []
    let theme: AtlasTheme
    let onCountry: (String) -> Void
    let onPlace: (UUID) -> Void
    /// Unrolled all the way into the flat map (#339).
    var onUnrolled: () -> Void = {}

    @State private var movement = GlobeMovement.resting(GlobeCamera(longitude: 10, latitude: 30))
    /// How far zoomed in: 1 fits the globe on screen.
    @State private var zoom = 1.0
    @GestureState private var pinch = 1.0
    @State private var lastDrag: CGPoint?
    @State private var isDragging = false
    /// 0 is the globe, 1 the flat map: pinching in (at the globe's own size) unrolls it (#339).
    @State private var unroll = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let zoomRange = 1.0 ... 8.0
    /// How close (in points) a tap must land to a dot to open it.
    static let tapReach: CGFloat = 22

    private var scale: Double {
        min(max(zoom * pinch, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
    }

    var body: some View {
        GeometryReader { proxy in
            let centre = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            let radius = Self.radius(fitting: proxy.size) * scale
            TimelineView(.animation(paused: !movement.isMoving)) { timeline in
                let camera = movement.camera(at: timeline.date)
                Canvas { context, size in
                    if unroll > 0 {
                        // Unrolling into the flat map, as the stamp pad does (#339).
                        let layout = GlobeLayout(size: size)
                        let renderer = GlobeRenderer(projection: layout.projection(camera), moving: true)
                        renderer.drawUnrolling(in: context, mapRect: layout.mapRect, progress: min(unroll, 1), visited: visited)
                        return
                    }
                    let projection = GlobeProjection(camera: camera, centre: centre, radius: radius)
                    let renderer = GlobeRenderer(projection: projection, moving: isDragging || movement.isMoving || pinch != 1)
                    renderer.draw(in: context, visited: visited, colours: theme.colours)
                    drawRoutes(in: context, projection: projection)
                    drawPlaces(in: context, projection: projection)
                }
            }
            .contentShape(Rectangle())
            .gesture(drag(centre: centre, radius: radius))
            .simultaneousGesture(magnify)
            .simultaneousGesture(
                SpatialTapGesture(count: 2).onEnded { _ in zoomBy(2) }
                    .exclusively(before: SpatialTapGesture().onEnded { tap(at: $0.location, centre: centre, radius: radius) }),
            )
            .task(id: movement) { await settle() }
        }
        .background(theme.backdrop)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .accessibilityHint("Drag to roll the globe, pinch to zoom. The filter and the country list are on the toolbar.")
        .accessibilityAddTraits(.allowsDirectInteraction)
        .accessibilityAction(named: "Zoom in") { zoomBy(2) }
        .accessibilityAction(named: "Unroll into the map") { onUnrolled() }
        .accessibilityAction(named: "Zoom out") { zoomBy(0.5) }
        .accessibilityIdentifier("atlasGlobe")
        .overlay(alignment: .topTrailing) {
            if unroll == 0 {
                GlobeButton(title: "Unroll", systemImage: "arrow.down.left.and.arrow.up.right", identifier: "atlasUnroll") {
                    finishUnroll()
                }
                .accessibilityHint("Unrolls the globe into the flat map")
                // Under the headline.
                .padding(.top, 56)
                .padding(.trailing, Spacing.small)
            }
        }
    }

    /// "12 countries and 48 places on the globe."
    var summary: String {
        let countries = visited.count == 1 ? "1 country" : "\(visited.count) countries"
        let pinned = places.count == 1 ? "1 place" : "\(places.count) places"
        return "\(countries) and \(pinned) on the globe"
    }

    /// The globe at zoom 1: as big as the screen allows, with a little room.
    static func radius(fitting size: CGSize) -> Double {
        max(min(size.width, size.height) / 2 - 14, 1)
    }

    // MARK: - Drawing

    /// Each trip a dotted line in its own ink, curving with the globe; the part round the back is
    /// left out.
    private func drawRoutes(in context: GraphicsContext, projection: GlobeProjection) {
        let style = StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 5])
        for route in routes {
            var path = Path()
            var drawing = false
            for (start, end) in zip(route.stops, route.stops.dropFirst()) {
                for point in AtlasLogic.greatCircle(from: start, to: end) {
                    if let spot = projection.screen(of: point) {
                        if drawing {
                            path.addLine(to: spot)
                        } else {
                            path.move(to: spot)
                        }
                        drawing = true
                    } else {
                        drawing = false
                    }
                }
            }
            context.stroke(path, with: .color(route.ink), style: style)
        }
    }

    /// Each place a dot of its collection's ink, ringed so it shows on any colour; bigger as
    /// you zoom in.
    private func drawPlaces(in context: GraphicsContext, projection: GlobeProjection) {
        let size = min(5 + 1.5 * (scale - 1), 11)
        let ring = theme.isDark ? Color.black.opacity(0.6) : Color.white
        for place in places {
            guard let point = projection.screen(of: place.point) else { continue }
            let dot = Path(ellipseIn: CGRect(x: point.x - size, y: point.y - size, width: size * 2, height: size * 2))
            context.fill(dot, with: .color(place.ink))
            context.stroke(dot, with: .color(ring), lineWidth: 1.5)
        }
    }

    // MARK: - Gestures

    private func drag(centre: CGPoint, radius: Double) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                guard pinch == 1 else { return }
                let camera = movement.camera(at: .now)
                let from = lastDrag ?? value.startLocation
                isDragging = true
                movement = .resting(GlobeMotion.drag(camera, from: from, to: value.location, centre: centre, radius: radius))
                lastDrag = value.location
            }
            .onEnded { value in
                guard isDragging else { return }
                lastDrag = nil
                isDragging = false
                let camera = movement.camera(at: .now)
                // Reduce Motion: no coasting, it stops where the finger lifts.
                let spin = reduceMotion ? .zero : GlobeMotion.spin(fromVelocity: value.velocity, camera: camera, radius: radius)
                movement = GlobeMotion
                    .coastDuration(spin) > 0.05 ? .coasting(from: camera, spin: spin, start: .now) : .resting(camera)
            }
    }

    /// Pinching out zooms in; pinching in at the globe's own size unrolls it into the map (#339).
    private var magnify: some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onChanged { value in
                guard zoom <= 1.01, value.magnification < 1, !reduceMotion else { return }
                unroll = GlobeMotion.unrollProgress(magnification: value.magnification)
            }
            .onEnded { value in
                if zoom <= 1.01, value.magnification < 1 {
                    if GlobeMotion.unrollCommits(magnification: value.magnification, reduceMotion: reduceMotion) {
                        finishUnroll()
                    } else {
                        animateUnroll(to: 0)
                    }
                    return
                }
                zoom = min(max(zoom * value.magnification, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
            }
    }

    /// Unrolls the rest of the way, then hands over to the map.
    func finishUnroll() {
        guard !reduceMotion else {
            onUnrolled()
            return
        }
        zoom = 1
        animateUnroll(to: 1) { onUnrolled() }
    }

    /// The morph eased to `target` (a Canvas doesn't animate a value by itself).
    private func animateUnroll(to target: Double, then done: @escaping () -> Void = {}) {
        let start = unroll
        let duration = GlobeMotion.unrollDuration
        Task { @MainActor in
            let began = Date.now
            while true {
                let elapsed = Date.now.timeIntervalSince(began) / duration
                let eased = GlobeMovement.easeInOut(min(elapsed, 1))
                unroll = start + (target - start) * eased
                if elapsed >= 1 {
                    break
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
            done()
        }
    }

    private func zoomBy(_ factor: Double) {
        let target = min(max(zoom * factor, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        if reduceMotion {
            zoom = target
        } else {
            withAnimation(Motion.morph) { zoom = target }
        }
    }

    /// A tap opens the nearest dot within reach, else the country under the finger.
    private func tap(at location: CGPoint, centre: CGPoint, radius: Double) {
        let projection = GlobeProjection(camera: movement.camera(at: .now), centre: centre, radius: radius)
        let nearest = places
            .compactMap { place -> (id: UUID, distance: CGFloat)? in
                guard let point = projection.screen(of: place.point) else { return nil }
                return (place.id, hypot(point.x - location.x, point.y - location.y))
            }
            .min { $0.distance < $1.distance }
        if let nearest, nearest.distance <= Self.tapReach {
            onPlace(nearest.id)
            return
        }
        guard let place = projection.geoPoint(at: location),
              let country = CountryCatalog.shared.country(at: place)
        else { return }
        onCountry(country.code)
    }

    /// When a coast ends, come to rest.
    private func settle() async {
        guard let end = movement.end else { return }
        let wait = end.timeIntervalSinceNow
        if wait > 0 {
            try? await Task.sleep(for: .seconds(wait))
        }
        guard !Task.isCancelled else { return }
        movement = .resting(movement.destination)
    }
}
