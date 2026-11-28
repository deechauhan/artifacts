import DesignSystem
import Model
import SwiftUI

/// The turning cabinet (docs/design/INTERACTION.md §3, ADR-0004): every collection is a drawer
/// on a revolving column. One drawer sits big and centred; swipe and the column rolls to the
/// next, clicking once per drawer, then the front drawer eases ajar and its best keepsakes rise.
/// Pull the front drawer toward you (or tap it) to open it. The blank drawer at the end of the
/// ring starts a new collection.
///
/// VoiceOver never meets the 3D drum: it gets a plain ordered list of drawers with Open, Move
/// earlier, Move later, Put away and Share actions. Under Reduce Motion the drum is drawn flat
/// and drawers crossfade; haptics stay.
struct TurningCabinet: View {
    /// The drawers in cabinet order (hidden collections excluded).
    let collections: [ExperienceCollection]
    /// The drawer last brought to the front, remembered across launches.
    @Binding var frontID: String
    var actions: CabinetActions
    /// Where opened drawers zoom out of.
    let namespace: Namespace.ID
    /// Bumped to spin the cabinet for a lucky dip (#159), as the *Lucky dip* button does.
    var luckyDips = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drum = CabinetDrum(count: 0)
    @State private var dragStart: Double?
    @State private var dragAxis: Axis?
    /// Where the current drag began: a drag from anywhere else is a new one (#205).
    @State private var dragOrigin: CGPoint?
    /// True while a drag is under way. The system resets it when it cancels a drag (another
    /// gesture took the touch), which `onEnded` never hears about (#205).
    @GestureState private var isDragging = false
    /// When the finger last moved, and where to: a release after a rest flings nowhere.
    @State private var lastMove: (time: Date, translation: CGSize)?
    @State private var pull = 0.0
    @State private var ajar: Int?
    @State private var detents = 0
    @State private var clunks = 0
    /// How wide the cabinet is, for sizing the drawer in focus.
    @State private var width = 0.0
    /// The height the cabinet is given for its drum (#190).
    @State private var available = 0.0
    /// The last keepsake the lucky dip handed out, so it never comes up twice in a row.
    @State private var lastDip: UUID?
    @State private var isSpinning = false
    @AppStorage("cabinet.hintedPull") private var hintedPull = false

    /// How far the front drawer must be pulled (points) before it opens.
    static let pullThreshold = 90.0
    /// A pull released faster than this (points per second) opens the drawer however far it went.
    static let pullFlick = 800.0

    /// A face on the ring: a collection's drawer, or the blank drawer at the end.
    enum Face: Identifiable, Equatable {
        case drawer(ExperienceCollection)
        case blank

        var id: String {
            switch self {
            case let .drawer(collection): collection.id.uuidString
            case .blank: "blank"
            }
        }

        static func == (lhs: Face, rhs: Face) -> Bool {
            lhs.id == rhs.id
        }
    }

    private var faces: [Face] {
        collections.map(Face.drawer) + [.blank]
    }

    var body: some View {
        VStack(spacing: Spacing.large) {
            drumView
                // Takes the height the screen gives it, and measures it for `drawerHeight`.
                .frame(maxHeight: .infinity, alignment: .bottom)
                .onGeometryChange(for: Double.self, of: { Double($0.size.height) }, action: { available = $0 })
            KnobRail(names: faces.map(name), front: drum.frontIndex) { index in
                turn(to: index)
            }
        }
        .onAppear(perform: syncWithCollections)
        .onChange(of: faces.map(\.id)) { _, _ in syncWithCollections() }
        .onChange(of: luckyDips) { _, _ in spin() }
    }

    // MARK: - The drum

    private var drumView: some View {
        ZStack {
            ForEach(Array(faces.enumerated()), id: \.element.id) { index, face in
                faceView(face, index: index)
                    .modifier(DrumFace(
                        position: drum.position,
                        index: index,
                        count: faces.count,
                        reduceMotion: reduceMotion,
                        frontScale: frontScale,
                    ))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: drawerHeight * CGFloat(frontScale) + 40)
        .onGeometryChange(for: Double.self, of: { Double($0.size.width) }, action: { width = $0 })
        .contentShape(Rectangle())
        .gesture(dragGesture)
        .onChange(of: isDragging) { _, dragging in
            // After a normal end `onEnded` has already cleared the axis; only a cancel leaves it.
            if !dragging, dragAxis != nil {
                dragCancelled()
            }
        }
        .detentHaptic(trigger: detents)
        .haptic(.clunk, trigger: clunks)
        .accessibilityRepresentation {
            CabinetAccessibleList(collections: collections, actions: actions)
        }
        .accessibilityIdentifier("turningCabinet")
    }

    @ViewBuilder
    private func faceView(_ face: Face, index: Int) -> some View {
        let isFront = index == drum.frontIndex
        switch face {
        case let .drawer(collection):
            DrumDrawer(
                collection: collection,
                isAjar: ajar == index,
                pull: isFront ? pull : 0,
                onAnniversary: { actions.onThisDay(collection) },
                height: drawerHeight,
            )
            .zoomSource(id: collection.id, in: namespace)
            .offset(y: isFront ? pull * 0.5 : 0)
            .scaleEffect(isFront ? 1 + pull / 1000 : 1)
            .onTapGesture { tap(index) }
            .contextMenu {
                Button("Open", systemImage: "tray.and.arrow.down") { actions.open(collection) }
                Button("Customise", systemImage: "slider.horizontal.3") { actions.customise(collection) }
                if ShareContent(collection: collection) != nil {
                    Button("Share", systemImage: "square.and.arrow.up") { actions.share(collection) }
                }
                Button("Put away", systemImage: "archivebox") { actions.hide(collection) }
            }
        case .blank:
            BlankDrawer(height: drawerHeight)
                .onTapGesture { tap(index) }
        }
    }

    private func name(of face: Face) -> String {
        switch face {
        case let .drawer(collection): collection.name
        case .blank: "New collection"
        }
    }

    // MARK: - Gestures

    /// Horizontal drags roll the drum; vertical drags pull the front drawer. The axis locks after
    /// the first 10 points of travel.
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                // A drag that starts somewhere new never inherits the last one's axis, even if
                // that one was cancelled without an end.
                if dragOrigin != value.startLocation {
                    dragOrigin = value.startLocation
                    dragAxis = nil
                    lastMove = nil
                }
                if lastMove?.translation != value.translation {
                    lastMove = (value.time, value.translation)
                }
                if dragAxis == nil {
                    let horizontal = abs(value.translation.width) >= abs(value.translation.height)
                    dragAxis = horizontal ? .horizontal : .vertical
                    dragStart = drum.position
                    ajar = nil
                }
                switch dragAxis {
                case .horizontal: roll(by: value.translation.width)
                case .vertical: pull = Self.pullOffset(for: value.translation.height)
                case nil: break
                }
            }
            .onEnded { value in
                let rest = lastMove.map { value.time.timeIntervalSince($0.time) } ?? 0
                switch dragAxis {
                case .horizontal:
                    let velocity = CabinetDrum.releaseVelocity(value.velocity.width, restedFor: rest)
                    // A hard fling spins the cabinet for a lucky dip.
                    if abs(velocity) > LuckyDip.flingSpeed {
                        spin()
                    } else {
                        settle(to: drum.restingPosition(afterReleaseAt: velocity))
                    }
                case .vertical:
                    endPull(velocity: CabinetDrum.releaseVelocity(value.velocity.height, restedFor: rest))
                case nil: break
                }
                endDrag()
            }
    }

    /// How far the drawer follows a vertical drag: toward you it rubber-bands loosely, away from
    /// you it barely moves (a drawer doesn't go further into the cabinet).
    static func pullOffset(for translation: Double) -> Double {
        translation >= 0
            ? Motion.rubberBand(translation, dimension: 320, coefficient: 0.75)
            : -Motion.rubberBand(-translation, dimension: 40)
    }

    private func roll(by translation: Double) {
        let before = drum.frontIndex
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            drum.position = drum.position(dragging: translation, from: dragStart ?? drum.position)
        }
        if drum.frontIndex != before {
            detents += 1
        }
    }

    /// Springs the drum to `target`, clicking once per drawer it passes, then eases the new front
    /// drawer ajar.
    private func settle(to target: Double) {
        let passed = Int(abs(target.rounded() - drum.position.rounded()))
        for step in 0 ..< passed {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60 * (step + 1)))
                detents += 1
            }
        }
        withAnimation(Motion.animation(Motion.roll, reduceMotion: reduceMotion)) {
            drum.position = target
        } completion: {
            settled()
        }
    }

    private func settled() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            drum = drum.normalised()
        }
        let front = drum.frontIndex
        if faces.indices.contains(front) {
            frontID = faces[front].id
        }
        withAnimation(Motion.animation(Motion.settle, reduceMotion: reduceMotion)) {
            ajar = front
        }
        hintPullOnce()
    }

    // MARK: - Lucky dip

    /// Spins the cabinet two turns and more, clicking slower and slower, to land on the drawer
    /// of a keepsake picked by `LuckyDip`; then hands that keepsake over face down. Under Reduce
    /// Motion there's no spin: the drawer comes straight to the front.
    private func spin() {
        guard !isSpinning else { return }
        var generator = SystemRandomNumberGenerator()
        guard
            let item = LuckyDip.pick(from: collections, last: lastDip, using: &generator),
            let collection = item.collection,
            let index = faces.firstIndex(where: { $0.id == collection.id.uuidString })
        else { return }
        lastDip = item.id
        ajar = nil
        if reduceMotion {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                drum.position = drum.position(turningTo: index)
            }
            landed(on: item)
            return
        }
        let target = drum.wraps
            ? LuckyDip.spinTarget(from: drum.position, to: index, count: faces.count)
            : drum.position(turningTo: index)
        let steps = Int(abs(target - drum.position.rounded()))
        for time in LuckyDip.detentTimes(steps: steps, duration: Motion.spinDuration(distance: steps)) {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(time))
                detents += 1
            }
        }
        isSpinning = true
        withAnimation(Motion.spin(distance: steps)) {
            drum.position = target
        } completion: {
            isSpinning = false
            landed(on: item)
        }
    }

    private func landed(on item: Item) {
        clunks += 1
        settled()
        AccessibilityNotification.Announcement(LuckyDip.announcement(for: item)).post()
        actions.luckyDip(item)
    }

    private func turn(to index: Int) {
        guard faces.indices.contains(index), index != drum.frontIndex || ajar == nil else { return }
        ajar = nil
        settle(to: drum.position(turningTo: index))
    }

    private func tap(_ index: Int) {
        if index == drum.frontIndex {
            open(index)
        } else {
            turn(to: index)
        }
    }

    private func endPull(velocity: Double) {
        let opens = pull >= Self.pullThreshold || (pull > 20 && velocity >= Self.pullFlick)
        withAnimation(Motion.animation(Motion.pull, reduceMotion: reduceMotion)) {
            pull = 0
        }
        if opens {
            open(drum.frontIndex)
        }
    }

    private func open(_ index: Int) {
        guard faces.indices.contains(index) else { return }
        clunks += 1
        switch faces[index] {
        case let .drawer(collection): actions.open(collection)
        case .blank: actions.create()
        }
    }

    /// The first time a drawer settles ajar, it bobs toward you once to show it can be pulled.
    private func hintPullOnce() {
        // A tip in spirit: UI tests turn tips off, and the bob would move drawers under them.
        guard !hintedPull, !reduceMotion, !Self.arguments.contains("-disableTips") else { return }
        hintedPull = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            guard dragAxis == nil else { return }
            withAnimation(Motion.pull) { pull = 26 }
            try? await Task.sleep(for: .milliseconds(320))
            withAnimation(Motion.pull) { pull = 0 }
        }
    }

    // MARK: - Keeping up with the collections

    /// Rebuilds the ring when drawers are added, removed or reordered, keeping the remembered
    /// drawer at the front.
    private func syncWithCollections() {
        let index = faces.firstIndex { $0.id == frontID } ?? 0
        var transaction = Transaction()
        transaction.disablesAnimations = true
        // `-cabinetMidRoll` stops the drum between two drawers, for screenshots of a roll.
        let midRoll = Self.arguments.contains("-cabinetMidRoll")
        withTransaction(transaction) {
            drum = CabinetDrum(count: faces.count, position: Double(index) + (midRoll ? 0.45 : 0))
            ajar = midRoll ? nil : index
        }
    }

    private static let arguments = ProcessInfo.processInfo.arguments
}

// MARK: - Ending a drag

extension TurningCabinet {
    /// How much bigger the drawer in focus is drawn (#190). Under Reduce Motion the flat row
    /// keeps every drawer the same size.
    private var frontScale: Double {
        reduceMotion ? 1 : DrawerGeometry.frontScale(forWidth: width, drawerWidth: DrumDrawer.size.width)
    }

    /// How tall each drawer is drawn (before the front's scale): it grows into the height the
    /// screen gives the cabinet, so the drawer in front fills the space, not a band of nothing
    /// above and below it (#190).
    private var drawerHeight: CGFloat {
        DrawerGeometry.drawerHeight(available: available, frontScale: frontScale)
    }
}

extension TurningCabinet {
    private func endDrag() {
        dragAxis = nil
        dragStart = nil
        dragOrigin = nil
        lastMove = nil
    }

    /// The system cancelled the drag (a hold menu or the pinch took the touch): put the drawer
    /// back and let the drum come to rest, as if the finger had lifted without a fling.
    private func dragCancelled() {
        switch dragAxis {
        case .horizontal: settle(to: drum.restingPosition(afterReleaseAt: 0))
        case .vertical:
            withAnimation(Motion.animation(Motion.pull, reduceMotion: reduceMotion)) {
                pull = 0
            }
        case nil: break
        }
        endDrag()
    }
}

/// What the cabinet asks its screen to do.
struct CabinetActions {
    var open: (ExperienceCollection) -> Void
    var create: () -> Void
    var customise: (ExperienceCollection) -> Void
    var share: (ExperienceCollection) -> Void
    var hide: (ExperienceCollection) -> Void
    var move: (ExperienceCollection, Int) -> Void
    /// Pulls out what a drawer holds from this day in earlier years (#69).
    var onThisDay: (ExperienceCollection) -> Void = { _ in }
    /// Hands over the keepsake a lucky dip landed on, face down (#159).
    var luckyDip: (Item) -> Void = { _ in }
}

/// Places one face on the drum. Animatable in the drum's position, so a spring carries every
/// drawer round the arc rather than sliding it in a straight line.
private struct DrumFace: ViewModifier, Animatable {
    var position: Double
    let index: Int
    let count: Int
    let reduceMotion: Bool
    /// The extra size of the drawer in focus.
    let frontScale: Double

    nonisolated var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    func body(content: Content) -> some View {
        let offset = CabinetDrum(count: count, position: position).offset(of: index)
        let geometry = DrawerGeometry(
            offset: offset,
            count: count,
            drawerWidth: DrumDrawer.size.width,
            reduceMotion: reduceMotion,
        )
        content
            .brightness(-geometry.shade * 0.45)
            .rotation3DEffect(.degrees(geometry.rotation), axis: (x: 0, y: 1, z: 0), perspective: DrawerGeometry.perspective)
            .scaleEffect(geometry.scale * DrawerGeometry.focusScale(offset: offset, frontScale: frontScale))
            .offset(x: geometry.x)
            .opacity(geometry.opacity)
            .zIndex(geometry.zIndex)
            .allowsHitTesting(geometry.isVisible && abs(offset) < 1.5)
    }
}

/// The row of knobs under the drum: one per drawer, the front one lit. Each is a real button
/// ("Turn to Films"), so Switch Control and Voice Control can turn the cabinet too.
private struct KnobRail: View {
    let names: [String]
    let front: Int
    let turn: (Int) -> Void

    var body: some View {
        HStack(spacing: Spacing.small) {
            ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                Button {
                    turn(index)
                } label: {
                    Capsule()
                        .fill(index == front ? Palette.brand.color : Palette.textSecondary.color.opacity(0.3))
                        .frame(width: index == front ? 18 : 7, height: 7)
                        .frame(minWidth: 20, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Turn to \(name)")
                .accessibilityAddTraits(index == front ? .isSelected : [])
            }
        }
        .animation(.snappy, value: front)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("knobRail")
    }
}
