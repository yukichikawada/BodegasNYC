import SwiftUI

/// The map's layer for the milestone medal (#307): when it drops, how it
/// leaves and the haptic of its landing. What it stands for and what a tap or
/// a flick marks are `MilestoneOfferState`'s.
struct MilestoneMedalLayer: View {
    struct Actions {
        /// It is about to drop: from here it takes on nothing more.
        let show: (MilestoneOffer) -> Void
        let land: (MilestoneOffer) -> Void
        /// Its tap; `false` when it was refused, and the medal stays.
        let open: (MilestoneOffer) -> Bool
        /// What a taken tap opens, now that the medal has swelled.
        let present: () -> Void
        let dismiss: (MilestoneOffer) -> Void
    }

    /// `nil` while something else has the slot.
    let offer: MilestoneOffer?
    let face: MilestoneMapMedal.Face?
    let isShown: Bool
    let hasLanded: Bool
    /// A taken tap, not on screen yet.
    let opening: MilestoneOffer?
    let isMapInFront: Bool
    /// The floating buttons' leading edge, in this layer; `nil` with none.
    let railMinX: CGFloat?
    let actions: Actions

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var exit = MilestoneMedalExit()

    private var isUp: Bool { offer != nil && face != nil && isShown }

    /// The one waiting to drop (DS14).
    private var waiting: MilestoneOffer? { isShown || !isMapInFront || face == nil ? nil : offer }

    /// A tap's screen or list waits for the medal's swell, which it would
    /// cover (DS9), and for the map to be in front. `task(id:)` starts the
    /// wait again when anything comes over the map, so none is dropped.
    private var readyToOpen: MilestoneOffer? { isMapInFront ? opening : nil }

    var body: some View {
        let arrival = MilestoneMedalMotion.arrival(hasLanded: hasLanded, reduceMotion: reduceMotion)
        GeometryReader { proxy in
            ZStack(alignment: .bottomLeading) {
                if let offer, let face, isUp {
                    MilestoneMapMedal(
                        face: face, area: proxy.size, railMinX: railMinX, isMapInFront: isMapInFront,
                        arrival: arrival, exit: exit,
                        onLand: { actions.land(offer) },
                        onOpen: { open(offer) },
                        onDismiss: { dismiss(offer) }
                    )
                    .transition(MilestoneMedalTransition(
                        exit: exit, arrival: arrival, reduceMotion: reduceMotion,
                        anchor: anchor(face, in: proxy.size)
                    ))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottomLeading)
            .animation(
                isUp
                    ? MilestoneMedalMotion.animation(entering: arrival)
                    : MilestoneMedalMotion.animation(leaving: exit.reason, reduceMotion: reduceMotion),
                value: isUp
            )
        }
        .task(id: waiting) {
            guard let waiting,
                  (try? await Task.sleep(for: .seconds(MilestoneMedalMotion.dropDelay))) != nil else { return }
            exit.reason = .displaced
            actions.show(waiting)
        }
        .task(id: readyToOpen) {
            guard readyToOpen != nil,
                  (try? await Task.sleep(for: .seconds(MilestoneMedalMotion.openedSeconds))) != nil else { return }
            actions.present()
        }
        // The app's third (D3): never for a return, and only in front.
        .sensoryFeedback(.impact(weight: .light), trigger: hasLanded) { _, landed in landed && isMapInFront }
    }

    // Both are marked at once (eng O2); what is left to see is the removal.

    private func open(_ offer: MilestoneOffer) {
        exit.reason = .opened
        if !actions.open(offer) { exit.reason = .displaced }
    }

    /// The flick, VoiceOver's Dismiss and its escape.
    private func dismiss(_ offer: MilestoneOffer) {
        exit.reason = .flicked
        actions.dismiss(offer)
    }

    private func anchor(_ face: MilestoneMapMedal.Face, in size: CGSize) -> UnitPoint {
        let middle = face.diameter / 2
        return UnitPoint(
            x: (MilestoneMapMedalLayout.leadingInset + middle) / max(1, size.width),
            y: 1 - (MilestoneMapMedalLayout.baseline + middle) / max(1, size.height)
        )
    }
}

/// A milestone on the map (#307, owner direction C): its medal, or a fan of
/// them, with a short label. A tap opens it; a flick down sends it away; it
/// never leaves by itself. Not a `Button`, so the drag and the tap share it.
struct MilestoneMapMedal: View {
    let face: Face
    /// The map's safe area.
    let area: CGSize
    let railMinX: CGFloat?
    let isMapInFront: Bool
    let arrival: MilestoneMedalMotion.Arrival
    let exit: MilestoneMedalExit
    let onLand: () -> Void
    let onOpen: () -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var isDown: Bool
    @State private var isLabelOut: Bool
    @State private var dip: CGFloat = 0
    @State private var dragged = CGSize.zero
    @GestureState private var isDragging = false
    @GestureState private var isPressed = false
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private typealias Layout = MilestoneMapMedalLayout
    private typealias Motion = MilestoneMedalMotion

    init(
        face: Face, area: CGSize, railMinX: CGFloat?, isMapInFront: Bool, arrival: MilestoneMedalMotion.Arrival,
        exit: MilestoneMedalExit, onLand: @escaping () -> Void, onOpen: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.face = face
        self.area = area
        self.railMinX = railMinX
        self.isMapInFront = isMapInFront
        self.arrival = arrival
        self.exit = exit
        self.onLand = onLand
        self.onOpen = onOpen
        self.onDismiss = onDismiss
        _isDown = State(initialValue: arrival != .drops)
        _isLabelOut = State(initialValue: arrival != .drops)
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if face.hasRays { rays }
            object
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { exit.height = $0 }
                .offset(offset)
                .padding(.leading, Layout.leadingInset)
                .padding(.bottom, Layout.baseline)
        }
        .opacity(MilestoneMedalFlick.isPastThreshold(dragged) ? Motion.pastThresholdOpacity : 1)
        .animation(.easeOut(duration: 0.15), value: MilestoneMedalFlick.isPastThreshold(dragged))
        .task { await arrive() }
        .task {
            for await _ in NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange) {
                isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        }
    }

    private var offset: CGSize {
        let drag = MilestoneMedalFlick.offset(for: dragged)
        return CGSize(width: drag.width, height: drag.height + dip)
    }

    private func arrive() async {
        guard arrival != .returns else { return }
        isDown = true
        isLabelOut = true
        guard await pause(Motion.landing(arrival, count: face.medals.count)) else { return }
        onLand()
        guard Motion.dips(arrival), await pause(Motion.dipDelay), !isPressed, dragged == .zero else { return }
        withAnimation(.easeInOut(duration: Motion.dipSeconds / 2)) { dip = Motion.dipDistance }
        guard await pause(Motion.dipSeconds / 2) else { return }
        withAnimation(.easeInOut(duration: Motion.dipSeconds / 2)) { dip = 0 }
    }

    private func pause(_ seconds: TimeInterval) async -> Bool {
        (try? await Task.sleep(for: .seconds(seconds))) != nil
    }

    // MARK: Medal and label

    private var object: some View {
        let isAbove = labelForm.isAbove
        let fanWidth = Layout.fanWidth(count: face.medals.count, diameter: face.diameter)
        let stack = isAbove
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.stackSpacing))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: -Layout.labelTuck))
        return stack {
            if isAbove { label }
            fan.frame(width: fanWidth, height: face.diameter, alignment: .leading).zIndex(1)
            // Level with the medal's middle, and the medal on the baseline
            // even beside a taller label.
            if !isAbove { label.frame(minHeight: face.diameter) }
        }
        .contentShape(MilestoneMapMedalShape(
            isLabelAbove: isAbove, medals: CGSize(width: fanWidth, height: face.diameter)
        ))
        // The drag first: `onTapGesture` still took a finger that had moved 20 pt.
        .gesture(drag.exclusively(before: TapGesture().onEnded(onOpen)))
        .simultaneousGesture(DragGesture(minimumDistance: 0).updating($isPressed) { _, pressed, _ in pressed = true })
        .onChange(of: isDragging) { _, dragging in
            // Let go short of the threshold, or interrupted (DS11). A flick
            // keeps its place: it falls from there.
            guard !dragging, exit.reason != .flicked else { return }
            let back: Animation = reduceMotion
                ? .easeOut(duration: Motion.stillSeconds) : .spring(response: 0.3, dampingFraction: 0.8)
            withAnimation(back) { dragged = .zero }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(face.accessibilityLabel)
        .accessibilityHint(face.hint.copy.text)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("map.milestoneMedal")
        .accessibilityAction(.default, onOpen)
        .accessibilityAction(named: AppCopy.dismissAction.copy.text, onDismiss)
        .accessibilityAction(.escape, onDismiss)
        .accessibilitySortPriority(1) // where the slot's cards are
        .frame(maxWidth: maxWidth, alignment: .leading) // outside: the element is as wide as it looks
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: MilestoneMedalFlick.minimumDistance, coordinateSpace: .global)
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { dragged = $0.translation }
            .onEnded { value in
                let outcome = MilestoneMedalFlick.outcome(
                    translation: value.translation, predictedEnd: value.predictedEndTranslation
                )
                if outcome == .dismiss { onDismiss() }
            }
    }

    private var maxWidth: CGFloat { Layout.maxWidth(safeAreaWidth: area.width, railMinX: railMinX) }

    private var fan: some View {
        ZStack(alignment: .leading) {
            ForEach(Array(face.medals.enumerated()), id: \.offset) { index, medal in
                MilestoneMapDisc(medal: medal, diameter: face.diameter, colors: colors(medal))
                    .scaleEffect(Layout.fanScale(index))
                    .rotationEffect(.degrees(Layout.fanDegrees(index)))
                    .offset(x: Layout.fanOffset(index) * face.diameter)
                    .modifier(drop(index))
                    .zIndex(Double(-index))
            }
        }
        .scaleEffect(isPressed ? Motion.pressedScale : 1)
        .animation(.easeOut(duration: 0.1), value: isPressed)
    }

    private func drop(_ index: Int) -> MilestoneMedalDrop {
        MilestoneMedalDrop(isDown: isDown, delay: Motion.fanDelay(index, of: face.medals.count))
    }

    private func colors(_ medal: MilestoneMedal) -> MilestoneMetalColors {
        MilestoneMetalColors(medal.metal, isDark: colorScheme == .dark, isHighContrast: contrast == .increased)
    }

    private var rays: some View {
        let limit = Layout.trailingLimit(safeAreaWidth: area.width, railMinX: railMinX)
        let height = max(0, area.height - Layout.baseline)
        let side = face.diameter * Layout.raysScale
        return MilestoneMapRays(
            color: Color(colors(face.medals[0]).spark),
            turns: Motion.raysTurn(isMapInFront: isMapInFront, reduceMotion: reduceMotion, isLowPower: isLowPower)
        )
        .frame(width: side, height: side)
        .modifier(drop(0))
        .offset(offset)
        .position(x: Layout.leadingInset + face.diameter / 2, y: height - face.diameter / 2)
        // Never over the buttons, the Maps logo or the Legal link (DS8).
        .frame(width: limit, height: height)
        .mask { MilestoneMapRaysEdge() }
        .padding(.bottom, Layout.baseline)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: The label

    private var labelForm: MilestoneMapMedalLayout.Label {
        Layout.label(
            maxWidth: maxWidth, fanWidth: Layout.fanWidth(count: face.medals.count, diameter: face.diameter),
            widestWord: MilestoneMapLabel.widestWord(of: face.title, at: dynamicTypeSize),
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
        )
    }

    private var label: some View {
        let form = labelForm
        return MilestoneMapLabel(title: face.title, form: form, isContrastIncreased: contrast == .increased)
            .opacity(isLabelOut ? 1 : 0)
            .offset(x: isLabelOut || form.isAbove ? 0 : -40, y: isLabelOut || !form.isAbove ? 0 : 20)
            .animation(.easeOut(duration: Motion.labelSeconds).delay(Motion.labelDelay), value: isLabelOut)
    }
}

/// The fall and its quick fade, each with its own curve. `animation(_:body:)`
/// reads better but leaves the offset out: it jumped to its end.
private struct MilestoneMedalDrop: ViewModifier {
    let isDown: Bool
    let delay: TimeInterval

    func body(content: Content) -> some View {
        content
            .opacity(isDown ? 1 : 0)
            .animation(.linear(duration: MilestoneMedalMotion.fadeInSeconds).delay(delay), value: isDown)
            .offset(y: isDown ? 0 : -MilestoneMedalMotion.dropHeight)
            .animation(.spring(MilestoneMedalMotion.spring).delay(delay), value: isDown)
    }
}

/// One medal on the map: no rim words, a white outer rim and a shadow, so it
/// stands off streets of its own colour (#307 D2).
private struct MilestoneMapDisc: View {
    let medal: MilestoneMedal
    let diameter: CGFloat
    let colors: MilestoneMetalColors
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        MilestoneMedalView(
            medal: medal, diameter: diameter - 2 * (contrast == .increased ? 3 : 2), colors: colors, showsWords: false
        )
        .frame(width: diameter, height: diameter)
        .background(Circle().fill(.white).shadow(color: .black.opacity(0.35), radius: 10, y: 4))
    }
}

/// Cuts the rays at their edges and fades them out just before: at the cards'
/// baseline, the buttons and, in landscape, the safe area.
private struct MilestoneMapRaysEdge: View {
    var body: some View {
        let fade = MilestoneMapMedalLayout.raysFade
        VStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: fade)
        }
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: fade)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: fade)
            }
        }
    }
}

/// The rays, turned by one repeating animation: the drawing is made once.
private struct MilestoneMapRays: View {
    let color: Color
    let turns: Bool

    var body: some View {
        // Two identities: leaving the turning one is what ends its animation.
        if turns { Turning(color: color) } else { MilestoneRays(color: color) }
    }

    private struct Turning: View {
        let color: Color
        @State private var degrees = 0.0

        var body: some View {
            MilestoneRays(color: color)
                .rotationEffect(.degrees(degrees))
                .onAppear {
                    let turn = Animation.linear(duration: MilestoneMedalMotion.raysSeconds)
                    withAnimation(turn.repeatForever(autoreverses: false)) { degrees = 360 }
                }
        }
    }
}
