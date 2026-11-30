import Geo
import MapKit
import SwiftUI

/// What the Atlas is showing, the globe or Apple's map, and the morph between them (#339). The
/// globe unrolls into a flat map framed exactly as Apple's map then shows it, with the map already
/// loading underneath, so it ends in a fade between two pictures of the same place. Rolling up
/// runs the same morph backwards from wherever the map was, after easing the map out to the
/// globe's scale if you'd zoomed in.
@MainActor @Observable
final class AtlasStage {
    enum Showing {
        case globe
        case map
    }

    private(set) var showing: Showing
    /// The morph in flight, and what it draws.
    private(set) var morph: AtlasMorph?
    private(set) var scene: AtlasMorphScene?
    private(set) var outlines: AtlasFlatOutlines?
    /// The morph's layer fades in over the map before rolling up, and out once unrolled.
    var morphOpacity = 1.0
    /// Where the globe starts when it's (re)made: after a roll-up, where the map was.
    private(set) var globeCamera = GlobeCamera(longitude: 10, latitude: 30)
    private(set) var globeZoom = 1.0
    /// Changes when the globe must start afresh from `globeCamera`.
    private(set) var globeID = 0
    /// Apple's map's camera, and the part of the world it shows.
    var position = MapCameraPosition.automatic
    var visibleRect: MKMapRect?
    /// Reduce Motion: a fade between the globe and the map instead of the morph.
    var reduceMotion = false
    private var work: Task<Void, Never>?

    /// Unrolling ends in this fade from the ink map to Apple's.
    static let handOver = 0.4
    /// Rolling up starts with the ink map fading in over Apple's.
    static let takeOver = 0.25
    /// A moment for Apple's map to start up (the wait runs on after it, however long it takes,
    /// since the main thread is busy making it) before the unroll's clock starts.
    static let mapStartUp = 0.05

    init(showsMap: Bool) {
        showing = showsMap ? .map : .globe
    }

    var showsGlobe: Bool {
        showing == .globe && morph == nil
    }

    /// Apple's map is there while it shows and all through a morph, so its tiles are loaded by
    /// the time it's seen.
    var mountsMap: Bool {
        showing == .map || morph != nil
    }

    var isMorphing: Bool {
        morph != nil
    }

    /// The map framed as a globe of `size` at zoom 1 would unroll, before it's first shown.
    func frameMapIfNeeded(size: CGSize) {
        guard visibleRect == nil, position == .automatic, size.width > 0 else { return }
        let widest = AtlasFlatFrame.span(width: size.width, globeRadius: AtlasGlobe.radius(fitting: size))
        let rect = AtlasFlatFrame(centre: globeCamera.centre, span: widest, size: size).mapRect
        position = .rect(rect)
        visibleRect = rect
    }

    /// Unrolls the globe, facing `camera` at `zoom`, into the map; `progress` of it may be
    /// unrolled already by a pinch.
    func unroll(
        camera: GlobeCamera,
        zoom: Double,
        from progress: Double,
        size: CGSize,
        scene make: (GlobeCamera, Double, AtlasFlatFrame) -> AtlasMorphScene,
    ) {
        guard morph == nil, showing == .globe, size.width > 0 else { return }
        let radius = AtlasGlobe.radius(fitting: size) * zoom
        let frame = AtlasFlatFrame(
            centre: camera.centre,
            span: AtlasFlatFrame.span(width: size.width, globeRadius: radius),
            size: size,
        )
        position = .rect(frame.mapRect)
        visibleRect = frame.mapRect
        guard !reduceMotion else {
            withAnimation(.easeInOut(duration: 0.3)) { showing = .map }
            return
        }
        outlines = AtlasFlatOutlines(frame: frame)
        scene = make(camera, radius, frame)
        morphOpacity = 1
        // Apple's map is made now, under the morph's first frame (the globe as it is). Making it
        // holds up the main thread for a moment, so the morph's clock only starts once it's made:
        // a clock started before would jump ahead by however long that took. Kept around under
        // the globe instead, the map never let the app go idle.
        let duration = AtlasMorph.duration * max(1 - progress, 0.25)
        morph = AtlasMorph(direction: .unroll, from: progress, start: .distantFuture, duration: duration)
        work?.cancel()
        work = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.mapStartUp))
            guard let self, !Task.isCancelled else { return }
            let started = AtlasMorph(direction: .unroll, from: progress, start: .now, duration: duration)
            morph = started
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            showing = .map
            withAnimation(.easeInOut(duration: Self.handOver)) { self.morphOpacity = 0 }
            try? await Task.sleep(for: .seconds(Self.handOver + 0.05))
            guard !Task.isCancelled else { return }
            finishMorph()
        }
    }

    /// Rolls the map back up into the globe, from wherever it is.
    func rollUp(size: CGSize, scene make: @escaping (GlobeCamera, Double, AtlasFlatFrame) -> AtlasMorphScene) {
        guard morph == nil, showing == .map, size.width > 0 else { return }
        let widest = AtlasFlatFrame.span(width: size.width, globeRadius: AtlasGlobe.radius(fitting: size))
        let current = visibleRect.map { AtlasFlatFrame(mapRect: $0, size: size) }
            ?? AtlasFlatFrame(centre: globeCamera.centre, span: widest, size: size)
        // The globe zooms from 1 to 8: the map comes out (or in) to a scale it can roll up from.
        // Near the whole globe's scale it rolls up to the whole globe.
        let span = current.span > widest * 0.7 ? widest : max(current.span, widest / AtlasGlobe.zoomRange.upperBound)
        let target = AtlasFlatFrame(centre: current.centre, span: span, size: size)
        let zoom = widest / span
        let camera = GlobeCamera(facing: target.centre)
        globeCamera = camera
        globeZoom = zoom
        guard !reduceMotion else {
            globeID += 1
            withAnimation(.easeInOut(duration: 0.3)) { showing = .globe }
            return
        }
        let moves = Self.differs(current.mapRect, target.mapRect)
        work?.cancel()
        work = Task { [weak self] in
            guard let self else { return }
            if moves {
                withAnimation(.easeInOut(duration: 0.55)) { self.position = .rect(target.mapRect) }
                try? await Task.sleep(for: .seconds(0.6))
                guard !Task.isCancelled else { return }
            }
            outlines = AtlasFlatOutlines(frame: target)
            scene = make(camera, AtlasGlobe.radius(fitting: size) * zoom, target)
            morphOpacity = 0
            let morph = AtlasMorph(
                direction: .rollUp, from: 1, start: .now.addingTimeInterval(Self.takeOver), duration: AtlasMorph.duration,
            )
            self.morph = morph
            withAnimation(.easeInOut(duration: Self.takeOver)) { self.morphOpacity = 1 }
            try? await Task.sleep(for: .seconds(Self.takeOver + morph.duration))
            guard !Task.isCancelled else { return }
            globeID += 1
            showing = .globe
            finishMorph()
        }
    }

    /// Shows `point` on Apple's map at street level (asked from a thing's page or a drawer's map):
    /// a quick fade rather than an unroll, since it's somewhere else entirely. Rolling up from
    /// there works as ever.
    func show(_ point: GeoPoint) {
        work?.cancel()
        finishMorph()
        // The place a little above the middle, so it shows above its card.
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: point.latitude - 0.003, longitude: point.longitude),
            latitudinalMeters: 1400,
            longitudinalMeters: 1400,
        )
        if showing == .map {
            withAnimation(.easeInOut(duration: 0.6)) { position = .region(region) }
        } else {
            position = .region(region)
            withAnimation(.easeInOut(duration: 0.3)) { showing = .map }
        }
    }

    private func finishMorph() {
        morph = nil
        scene = nil
        outlines = nil
        morphOpacity = 1
    }

    /// Whether two map rects are far enough apart to be worth moving the map first.
    static func differs(_ first: MKMapRect, _ second: MKMapRect) -> Bool {
        let width = max(first.width, second.width, 1)
        return abs(first.width - second.width) / width > 0.08
            || abs(first.midX - second.midX) / width > 0.05
            || abs(first.midY - second.midY) / width > 0.05
    }
}
