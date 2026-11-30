import DesignSystem
import Geo
import SwiftUI

/// The Atlas's globe (#307): the whole world as one big ink ball, every country you've been to
/// inked and every place you've savoured a dot in its collection's colour. Roll it with a finger
/// (it coasts, and slows), pinch to zoom in on a corner of it, tap a dot for that place or a
/// country for what you savoured there. Pinch it smaller than itself and it starts to unroll into
/// the flat map (#339). VoiceOver reads it as one summary; the filter and the country sheets are
/// the way round it.
struct AtlasGlobe: View {
    let visited: Set<String>
    let places: [AtlasPlace]
    /// Trips to draw as dotted lines (#321).
    var routes: [AtlasRoute] = []
    let theme: AtlasTheme
    /// Through time (#338): turn to face this when it changes.
    var focus: GlobeCamera?
    /// Countries inked just now, and when: their ink floods in from the middle.
    var blooms: [String: Date] = [:]
    /// Places pinned just now, and when: their dots pop in.
    var arrivals: [UUID: Date] = [:]
    /// Bumped by the Atlas's Unroll button: answered with `onUnroll` from where the globe faces.
    var unrollRequests = 0
    let onCountry: (String) -> Void
    let onPlace: (UUID) -> Void
    /// Unroll into the flat map from here: the globe's facing, its zoom, and how far a pinch has
    /// unrolled it already.
    var onUnroll: (GlobeCamera, Double, Double) -> Void = { _, _, _ in }

    @State private var movement: GlobeMovement
    /// How far zoomed in: 1 fits the globe on screen.
    @State private var zoom: Double
    @GestureState private var pinch = 1.0
    @State private var lastDrag: CGPoint?
    @State private var isDragging = false
    /// How far a pinch has unrolled it (0 the globe, 1 flat), and the flat outlines it's using.
    @State private var unroll = 0.0
    @State private var pinchOutlines: AtlasFlatOutlines?
    /// A pinch let go before it committed: rolling back up.
    @State private var rollBack: AtlasMorph?
    /// Bumped after blooms and arrivals finish, so the timeline stops drawing.
    @State private var settledEffects = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let zoomRange = 1.0 ... 8.0
    /// How close (in points) a tap must land to a dot to open it.
    static let tapReach: CGFloat = 22
    /// How long a bloom floods in, and a dot pops.
    static let bloomDuration = 0.9
    static let arrivalDuration = 0.45

    init(
        visited: Set<String>,
        places: [AtlasPlace],
        routes: [AtlasRoute] = [],
        theme: AtlasTheme,
        camera: GlobeCamera = GlobeCamera(longitude: 10, latitude: 30),
        zoom: Double = 1,
        focus: GlobeCamera? = nil,
        blooms: [String: Date] = [:],
        arrivals: [UUID: Date] = [:],
        unrollRequests: Int = 0,
        onCountry: @escaping (String) -> Void,
        onPlace: @escaping (UUID) -> Void,
        onUnroll: @escaping (GlobeCamera, Double, Double) -> Void = { _, _, _ in },
    ) {
        self.visited = visited
        self.places = places
        self.routes = routes
        self.theme = theme
        self.focus = focus
        self.blooms = blooms
        self.arrivals = arrivals
        self.unrollRequests = unrollRequests
        self.onCountry = onCountry
        self.onPlace = onPlace
        self.onUnroll = onUnroll
        _movement = State(initialValue: .resting(camera))
        _zoom = State(initialValue: min(max(zoom, Self.zoomRange.lowerBound), Self.zoomRange.upperBound))
    }

    private var scale: Double {
        min(max(zoom * pinch, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
    }

    /// Dots grow as you zoom in.
    static func placeSize(zoom: Double) -> Double {
        min(5 + 1.5 * (zoom - 1), 11)
    }

    /// Whether anything is still blooming or popping at `date`.
    private func hasEffects(at date: Date) -> Bool {
        blooms.values.contains { date.timeIntervalSince($0) < Self.bloomDuration }
            || arrivals.values.contains { date.timeIntervalSince($0) < Self.arrivalDuration }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = Self.radius(fitting: size) * scale
            let animating = movement.isMoving || rollBack != nil || hasEffects(at: .now)
            TimelineView(.animation(paused: !animating)) { timeline in
                let camera = movement.camera(at: timeline.date)
                let shownUnroll = rollBack?.progress(at: timeline.date) ?? unroll
                if shownUnroll > 0, let outlines = pinchOutlines {
                    AtlasMorphFrame(
                        scene: morphScene(camera: camera, radius: radius, size: size),
                        outlines: outlines,
                        progress: shownUnroll,
                    )
                } else {
                    globe(projection: GlobeProjection(camera: camera, centre: centre, radius: radius), at: timeline.date)
                }
            }
            .contentShape(Rectangle())
            .gesture(drag(centre: centre, radius: radius))
            .simultaneousGesture(magnify(size: size))
            .simultaneousGesture(
                SpatialTapGesture(count: 2).onEnded { _ in zoomBy(2) }
                    .exclusively(before: SpatialTapGesture().onEnded { tap(at: $0.location, centre: centre, radius: radius) }),
            )
            .task(id: movement) { await settle() }
            .task(id: rollBack?.id) { await finishRollBack() }
            .task(id: effectsKey) { await settleEffects() }
            .onChange(of: unrollRequests) {
                let camera = movement.camera(at: .now)
                movement = .resting(camera)
                onUnroll(camera, zoom, 0)
            }
            .onChange(of: focus) { _, target in
                guard let target else { return }
                movement = GlobeMovement.flight(
                    from: movement, to: target, at: .now, duration: 0.9, reduceMotion: reduceMotion,
                )
            }
        }
        .background(theme.backdrop)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .accessibilityHint("Drag to roll the globe, pinch to zoom. The filter and the country list are on the toolbar.")
        .accessibilityAddTraits(.allowsDirectInteraction)
        .accessibilityAction(named: "Zoom in") { zoomBy(2) }
        .accessibilityAction(named: "Unroll into the map") { onUnroll(movement.camera(at: .now), zoom, 0) }
        .accessibilityAction(named: "Zoom out") { zoomBy(0.5) }
        .accessibilityIdentifier("atlasGlobe")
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

    /// What the morph draws for this globe, unrolling into the flat map framed on its middle.
    private func morphScene(camera: GlobeCamera, radius: Double, size: CGSize) -> AtlasMorphScene {
        AtlasMorphScene(
            camera: camera,
            radius: radius,
            flat: pinchOutlines?.frame ?? AtlasFlatFrame(
                centre: camera.centre,
                span: AtlasFlatFrame.span(width: size.width, globeRadius: radius),
                size: size,
            ),
            colours: theme.colours,
            visited: visited,
            places: places,
            routes: routes,
            placeSize: Self.placeSize(zoom: scale),
            ringColour: theme.isDark ? Color.black.opacity(0.6) : Color.white,
        )
    }

    // MARK: - Gestures

    private func drag(centre: CGPoint, radius: Double) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                guard pinch == 1, unroll == 0 else { return }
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

    /// Pinching out zooms in; pinching in at the globe's own size unrolls it into the map (#339),
    /// following the fingers: let go past a third of the way and it carries on into the map.
    private func magnify(size: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in
                // While it's unrolling, the globe keeps its size: the morph is the feedback.
                state = zoom <= 1.01 && value.magnification < 1 && !reduceMotion ? 1 : value.magnification
            }
            .onChanged { value in
                guard zoom <= 1.01, value.magnification < 1, !reduceMotion else { return }
                if pinchOutlines == nil {
                    // Stop any coasting, so the morph unrolls from where it rests.
                    let camera = movement.camera(at: .now)
                    movement = .resting(camera)
                    let radius = Self.radius(fitting: size)
                    pinchOutlines = AtlasFlatOutlines(frame: AtlasFlatFrame(
                        centre: camera.centre,
                        span: AtlasFlatFrame.span(width: size.width, globeRadius: radius),
                        size: size,
                    ))
                }
                rollBack = nil
                unroll = GlobeMotion.unrollProgress(magnification: value.magnification)
            }
            .onEnded { value in
                if zoom <= 1.01, value.magnification < 1 {
                    if GlobeMotion.unrollCommits(magnification: value.magnification, reduceMotion: reduceMotion) {
                        onUnroll(movement.camera(at: .now), zoom, reduceMotion ? 0 : unroll)
                    } else if unroll > 0 {
                        rollBack = AtlasMorph(direction: .rollUp, from: unroll, start: .now, duration: 0.3)
                    }
                    return
                }
                zoom = min(max(zoom * value.magnification, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
            }
    }

    private func finishRollBack() async {
        guard let rollBack else { return }
        let wait = rollBack.end.timeIntervalSinceNow
        if wait > 0 {
            try? await Task.sleep(for: .seconds(wait))
        }
        guard !Task.isCancelled else { return }
        unroll = 0
        pinchOutlines = nil
        self.rollBack = nil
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

    /// Changes whenever a new bloom or arrival starts.
    private var effectsKey: Int {
        blooms.count &* 31 &+ arrivals.count &+ settledEffects &* 7
    }

    /// Once the last bloom and pop have finished, one more render, so the timeline pauses.
    private func settleEffects() async {
        let latest = (Array(blooms.values) + Array(arrivals.values)).max()
        guard let latest else { return }
        let wait = latest.addingTimeInterval(Self.bloomDuration).timeIntervalSinceNow
        guard wait > 0 else { return }
        try? await Task.sleep(for: .seconds(wait + 0.05))
        guard !Task.isCancelled else { return }
        settledEffects += 1
    }
}

extension AtlasGlobe {
    // MARK: - Drawing

    /// One frame of the globe: the sea, the land and its ink, the ball's shade, then the trips
    /// and the places on top.
    private func globe(projection: GlobeProjection, at date: Date) -> some View {
        let colours = theme.colours
        let radius = projection.radius
        let moving = isDragging || movement.isMoving || pinch != 1
        return ZStack {
            Circle()
                .fill(colours.sea)
                .frame(width: radius * 2, height: radius * 2)
                .position(projection.centre)
            InkLayersView(layers: landLayers(projection: projection, moving: moving, at: date))
            GlobeShade(colours: colours, radius: radius)
                .position(projection.centre)
            InkLayersView(layers: routeLayers(projection: projection) + placeLayers(projection: projection, at: date))
        }
    }

    /// The land, the countries in their ink (one path for each ink), what's blooming, and the
    /// borders. A ring holding the point straight through the back is filled on its own: it's
    /// turned inside out at the horizon, and would turn the others inside out with it.
    private func landLayers(projection: GlobeProjection, moving: Bool, at date: Date) -> [InkLayer] {
        let world = InkGlobeWorld.shared
        let renderer = GlobeRenderer(world: world, projection: projection, moving: moving)
        let colours = theme.colours
        let farSide = projection.farSide
        let blooming = blooms.filter { date.timeIntervalSince($0.value) < Self.bloomDuration }
        var builder = InkLayerBuilder()
        for (index, ring) in world.land.enumerated() {
            guard let path = renderer.outline(ring) else { continue }
            builder.add(path, to: ring.contains(farSide) ? "land-\(index)" : "land", paint: .fill(colours.land))
        }
        var edges = Path()
        for country in world.countries {
            guard let path = renderer.outline(country) else { continue }
            let inked = visited.contains(country.code) && blooming[country.code] == nil
            let ink = inked ? colours.visited(country.code) : colours.land
            let inside = country.rings.contains { $0.contains(farSide) }
            builder.add(path, to: inside ? "country-\(country.code)" : "ink-\(ink)", paint: .fill(ink))
            edges.addPath(path)
        }
        var layers = builder.layers
        for (code, start) in blooming {
            let progress = min(max(date.timeIntervalSince(start) / Self.bloomDuration, 0), 1)
            layers += Self.bloom(
                code: code, progress: progress, renderer: renderer, ink: colours.visited(code), reduceMotion: reduceMotion,
            )
        }
        layers.append(InkLayer(path: edges, paint: .stroke(colours.edge, width: 0.5)))
        return layers
    }

    /// A stamp landing (#338): the country floods with ink from its middle, a ring spreading and
    /// fading as it goes. A plain fade under Reduce Motion.
    static func bloom(
        code: String, progress: Double, renderer: GlobeRenderer, ink: Color, reduceMotion: Bool,
    ) -> [InkLayer] {
        guard let country = renderer.world.country(code: code), let path = renderer.outline(country) else { return [] }
        guard !reduceMotion else { return [InkLayer(path: path, paint: .fill(ink), opacity: progress)] }
        let projection = renderer.projection
        let origin = projection.screen(of: country.anchor.point) ?? projection.centre
        let box = path.boundingRect
        let reach = [
            CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
            CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY),
        ]
        .map { hypot($0.x - origin.x, $0.y - origin.y) }
        .max() ?? 0
        let flood = reach * min(progress / 0.55, 1)
        let disc = Path(ellipseIn: CGRect(x: origin.x - flood, y: origin.y - flood, width: flood * 2, height: flood * 2))
        let spread = max(reach, 20) * 1.5 * progress
        let ring = Path(ellipseIn: CGRect(x: origin.x - spread, y: origin.y - spread, width: spread * 2, height: spread * 2))
        return [
            InkLayer(path: path.intersection(disc, eoFill: true), paint: .fill(ink)),
            InkLayer(path: ring, paint: .stroke(ink, width: 2), opacity: 0.5 * (1 - progress)),
        ]
    }

    /// Each trip a dotted line in its own ink, curving with the globe; the part round the back is
    /// left out.
    private func routeLayers(projection: GlobeProjection) -> [InkLayer] {
        routes.map { route in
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
            return InkLayer(path: path, paint: .stroke(route.ink, width: 2, dash: [1, 5]))
        }
    }

    /// Each place a dot of its collection's ink, ringed so it shows on any colour; bigger as
    /// you zoom in. A place pinned just now pops in.
    private func placeLayers(projection: GlobeProjection, at date: Date) -> [InkLayer] {
        let full = Self.placeSize(zoom: scale)
        var builder = InkLayerBuilder()
        var rings = Path()
        for place in places {
            guard let point = projection.screen(of: place.point) else { continue }
            var size = full
            if let arrived = arrivals[place.id], !reduceMotion {
                size *= Self.pop(date.timeIntervalSince(arrived) / Self.arrivalDuration)
            }
            guard size > 0.3 else { continue }
            let dot = Path(ellipseIn: CGRect(x: point.x - size, y: point.y - size, width: size * 2, height: size * 2))
            builder.add(dot, to: "dot-\(place.ink)", paint: .fill(place.ink))
            rings.addPath(dot)
        }
        let ring = theme.isDark ? Color.black.opacity(0.6) : Color.white
        return builder.layers + [InkLayer(path: rings, paint: .stroke(ring, width: 1.5))]
    }

    /// A pop: from nothing past full size and back, over `time` 0 to 1.
    static func pop(_ time: Double) -> Double {
        guard time < 1 else { return 1 }
        guard time > 0 else { return 0 }
        return time < 0.6 ? 1.35 * (time / 0.6) : 1.35 - 0.35 * ((time - 0.6) / 0.4)
    }
}
