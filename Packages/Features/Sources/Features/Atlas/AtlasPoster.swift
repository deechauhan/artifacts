import DesignSystem
import Geo
import ImageIO
import simd
import SwiftUI
import UniformTypeIdentifiers

/// The globe poster (#322): your globe in its colours, turned to where you've been, with your
/// places dotted and your trips drawn, the count in the serif and the ā seal. A portrait share
/// card, drawn on the phone.
struct AtlasPosterView: View {
    let visited: Set<String>
    let places: [AtlasPlace]
    let routes: [AtlasRoute]
    let trips: Int
    let theme: AtlasTheme
    /// Through time (#338): the date it shows, large.
    var caption: String?

    /// The card, in points (1080 by 1350 at 3x).
    static let size = CGSize(width: 360, height: 450)

    private var ink: Color {
        theme.isDark ? Palette.onAubergine.color : Palette.brand.color
    }

    private var quiet: Color {
        theme.isDark ? Palette.onAubergine.color.opacity(0.7) : Palette.textSecondary.color
    }

    var body: some View {
        VStack(spacing: Spacing.medium) {
            HStack {
                Text("ā")
                    .font(.system(size: 26, weight: .heavy, design: .serif))
                    .foregroundStyle(ink)
                Spacer()
                Text("Artifacts · savoured")
                    .font(.system(.caption, design: .serif).italic())
                    .foregroundStyle(quiet)
            }
            Canvas { context, size in
                let centre = CGPoint(x: size.width / 2, y: size.height / 2)
                let projection = GlobeProjection(
                    camera: AtlasPoster.camera(facing: visited, places: places),
                    centre: centre,
                    radius: min(size.width, size.height) / 2 - 4,
                )
                GlobeRenderer(projection: projection, moving: false).draw(in: context, visited: visited, colours: theme.colours)
                AtlasPoster.draw(routes: routes, places: places, in: context, projection: projection, dark: theme.isDark)
            }
            .frame(height: 280)
            VStack(spacing: Spacing.xxs) {
                if let caption {
                    Text(caption)
                        .font(.system(size: 30, weight: .bold, design: .serif))
                        .foregroundStyle(ink)
                }
                Text(AtlasLogic.headline(visited: visited.count))
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .foregroundStyle(ink)
                Text(AtlasPoster.counts(places: places.count, trips: trips))
                    .font(.system(.callout, design: .serif).italic())
                    .foregroundStyle(quiet)
            }
            .multilineTextAlignment(.center)
        }
        .padding(Spacing.large)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(theme.backdrop)
    }
}

enum AtlasPoster {
    /// "48 places · 6 trips".
    static func counts(places: Int, trips: Int) -> String {
        let placed = places == 1 ? "1 place" : "\(places) places"
        guard trips > 0 else { return placed }
        return "\(placed) · " + (trips == 1 ? "1 trip" : "\(trips) trips")
    }

    /// Faces the middle of where you've been: the countries' middles and your places together.
    static func camera(facing visited: Set<String>, places: [AtlasPlace]) -> GlobeCamera {
        let world = InkGlobeWorld.shared
        let points = visited.compactMap { world.country(code: $0)?.anchor.point } + places.map(\.point)
        let sum = points.map(GlobeSphere.vector).reduce(SIMD3<Double>(repeating: 0), +)
        guard simd_length(sum) > 1e-6 else { return GlobeCamera() }
        return GlobeCamera(facing: GlobeSphere.point(simd_normalize(sum)))
    }

    static func draw(
        routes: [AtlasRoute],
        places: [AtlasPlace],
        in context: GraphicsContext,
        projection: GlobeProjection,
        dark: Bool,
    ) {
        for route in routes {
            var path = Path()
            var drawing = false
            for (start, end) in zip(route.stops, route.stops.dropFirst()) {
                for point in AtlasLogic.greatCircle(from: start, to: end) {
                    guard let spot = projection.screen(of: point) else {
                        drawing = false
                        continue
                    }
                    if drawing {
                        path.addLine(to: spot)
                    } else {
                        path.move(to: spot)
                    }
                    drawing = true
                }
            }
            context.stroke(path, with: .color(route.ink), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 4]))
        }
        let ring = dark ? Color.black.opacity(0.6) : Color.white
        for place in places {
            guard let point = projection.screen(of: place.point) else { continue }
            let dot = Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6))
            context.fill(dot, with: .color(place.ink))
            context.stroke(dot, with: .color(ring), lineWidth: 1)
        }
    }

    /// The poster as a PNG in a temporary folder, or nil if it couldn't be drawn.
    @MainActor
    static func png(of poster: AtlasPosterView) -> URL? {
        let renderer = ImageRenderer(content: poster)
        renderer.scale = 3
        guard let image = renderer.cgImage else { return nil }
        let url = FileManager.default.temporaryDirectory.appending(path: "Artifacts globe.png")
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? url : nil
    }
}

/// The poster, to look at and share.
struct AtlasPosterSheet: View {
    let poster: AtlasPosterView
    @State private var file: URL?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: Spacing.large) {
                poster
                    .clipShape(RoundedRectangle(cornerRadius: Radius.medium))
                    .shadow(color: Palette.textPrimary.color.opacity(0.2), radius: 12, y: 6)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("atlasPoster")
                if let file {
                    ShareLink(item: file) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.brand.color)
                    .accessibilityIdentifier("atlasPosterShare")
                } else {
                    ProgressView()
                }
            }
            .padding(Spacing.large)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.background.color)
            .navigationTitle("Your globe")
            .navigationBarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { file = AtlasPoster.png(of: poster) }
        }
    }
}
