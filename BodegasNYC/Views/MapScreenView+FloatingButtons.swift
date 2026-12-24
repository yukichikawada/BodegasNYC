import MapKit
import SwiftUI

// The map's floating buttons (#213 PR 2, DESIGN.md `map-floating-buttons`):
// Locate Me at the bottom-trailing corner and the Streets Walked button
// above it, placed by `MapFloatingButtonsLayout` (design DS8), hidden with
// their hit targets and accessibility elements during placement and the
// whole first-add sequence, and when a tall card leaves no room (#299).
extension MapScreenView {
    nonisolated static let mapSpace = "browseMap"

    /// Whether the bottom slot holds a card (not placement, not empty): the
    /// corner rule reads it. The Rewind card is a card here (#220 eng E2); the milestone
    /// medal is not, it stays clear of the rail's column (#307).
    var bottomSlotHasCard: Bool {
        Self.slotHasCard(bottomSlot)
    }

    nonisolated static func slotHasCard(_ slot: BrowseMotion.BottomSlot) -> Bool {
        switch slot {
        case .card, .rewind: true
        case .placing, .medal, .empty: false
        }
    }

    /// Placement and the first add's choreography own the corner.
    var hidesFloatingButtons: Bool {
        isPlacingBodega || Self.ignoresLocateMe(
            dropState: addCompletion?.dropState ?? .none,
            hasFirstAddCard: addCompletion?.firstAddCard != nil
        )
    }

    /// The whole rail is out: the above, or no room even for Locate Me, the
    /// last to go (#299).
    var hidesFloatingRail: Bool {
        hidesFloatingButtons || !floatingPlacement.showsLocateMe
    }

    var floatingPlacement: MapFloatingButtonsLayout.Placement {
        MapFloatingButtonsLayout.place(
            size: floatingAreaFrame.size,
            slotHeight: bottomSlotHasCard ? bottomSlotHeight : nil,
            attributionClearance: Self.attributionClearance,
            controlsBottom: MapFloatingButtonsLayout.mapKitControlsBottom(
                showsCompass: Self.showsCompass(heading: lastSettledCamera?.heading),
                // The same rule `browseMapLook` gives MapKit.
                showsPitchToggle: BodegaMapViewModel.showsPitchToggle(
                    settledDistance: lastSettledCamera?.distance, isPlacing: isPlacingBodega
                )
            ),
            offersRewind: streetsWalkedViewModel?.isRewindAvailable ?? false
        )
    }

    /// MapKit shows its compass only while the heading is off north (#156
    /// DS7, its automatic visibility); within half a degree reads as north.
    nonisolated static func showsCompass(heading: Double?) -> Bool {
        guard let heading else { return false }
        let off = heading.truncatingRemainder(dividingBy: 360)
        return min(abs(off), 360 - abs(off)) > 0.5
    }

    func floatingButtonsLayer(_ proxy: MapProxy) -> some View {
        let placement = floatingPlacement
        let hidden = hidesFloatingRail
        return ZStack(alignment: .bottomTrailing) {
            // Measures the map's safe area for the corner rule: this layer
            // already sits inside it, so its size is the safe size (taking
            // the insets off again measured 626 pt of a 750 pt landscape
            // width and lifted the rail over a card beside it). Hidden from
            // accessibility and touches: a full-screen element here sat over
            // the placement card for accessibility hit-testing.
            Color.clear
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { floatingAreaFrame = $0 }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            // Out of the hierarchy while hidden, so no hit target or
            // accessibility element is left behind (opacity and
            // `accessibilityHidden` alone left Locate Me in the tree).
            if !hidden {
                floatingRail(placement)
                    .padding(.trailing, MapFloatingButtonsLayout.trailingInset)
                    .padding(.bottom, placement.bottomInset)
                    .opacity(floatingRailOpacity)
                    .transition(.opacity)
                    // After the top bar, before the bottom card and the
                    // map's content. On the rail, not the full-screen layer.
                    .accessibilitySortPriority(2)
            }
        }
        // The slot's 0.25 s ease-in-out moves the rail; under Reduce Motion
        // it lands at once and fades back in (opacity only, DS8). The rail
        // keeps its identity either way, so VoiceOver focus stays on it.
        .animation(
            reduceMotion ? nil : .easeInOut(duration: BrowseMotion.BottomSlot.transitionSeconds),
            value: placement
        )
        .animation(.easeInOut(duration: BrowseMotion.BottomSlot.transitionSeconds), value: hidden)
        .onChange(of: placement.bottomInset) {
            guard reduceMotion, !hidden else { return }
            floatingRailOpacity = 0
            // The next main-actor turn, so the 0 renders before the fade-in
            // (both writes in one update would coalesce to no change).
            Task { @MainActor in
                withAnimation(.easeInOut(duration: BrowseMotion.BottomSlot.transitionSeconds)) {
                    floatingRailOpacity = 1
                }
            }
        }
        .onChange(of: floatingRailObstacle) {
            guard !isCameraMoving else { return }
            refreshPinLabels(proxy)
        }
    }

    private func floatingRail(_ placement: MapFloatingButtonsLayout.Placement) -> some View {
        VStack(alignment: .trailing, spacing: MapFloatingButtonsLayout.spacing) {
            // Rewind (#220): above Streets Walked, first to hide for room.
            if placement.showsRewind, let streetsWalkedViewModel {
                RewindMapButton(isSelected: streetsWalkedViewModel.isRewindOpen) { rewindCommands?.toggle() }
            }
            if placement.showsStreetsWalked, let streetsWalkedViewModel {
                StreetsWalkedMapButton(face: streetsWalkedViewModel.mapButtonFace(scope: floatingButtonScope.area)) {
                    streetsButtonTapped($0)
                }
                .accessibilityFocused($isStreetsWalkedButtonFocused)
            }
            LocateMeMapButton(isLocating: isLocating) { Task { await locateMe() } }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.mapSpace)) } action: { frame in
            floatingRailFrame = frame
        }
    }

    /// The pin-label placer's obstacle: the rail as measured, none while it
    /// is hidden.
    var floatingRailObstacle: CGRect? {
        hidesFloatingRail ? nil : floatingRailFrame
    }

    func streetsButtonTapped(_ tap: StreetsWalkedButtonFace.Tap) {
        switch tap {
        case .intro: presentStreetsWalkedIntro()
        case .yourBlocks:
            streetsSheetOrigin = .mapButton
            streetsSheet = .yourBlocks
        }
    }

    /// Hands the settled centre to the active region's order (#249 eng A1).
    /// The launch camera is the fallback until a settle moves its centre the
    /// way a takeover does (`isCameraTakeover`: past 20 m, outside a
    /// resize's layout grace); from then on the map's centre counts.
    func regionDidSettle(center: Coordinate) {
        var hasLeft = hasLeftFallbackCamera
        if !hasLeft {
            hasLeft = !Self.launchCameraIsFallback || Self.isCameraTakeover(
                from: Coordinate(Self.fallbackCamera.center),
                to: center,
                secondsSinceResize: mapResizedAt.map { Date().timeIntervalSince($0) }
            )
            if hasLeft { hasLeftFallbackCamera = true }
        }
        streetsWalkedViewModel?.mapDidSettle(center: center, isFallbackCamera: !hasLeft)
    }

    /// Whether the launch camera is the fallback (always, except under the
    /// DEBUG `-UITestMapCenter`, which stands for a map the user moved).
    static var launchCameraIsFallback: Bool {
        #if DEBUG
        return UITestFixtures.mapCenter == nil
        #else
        return true
        #endif
    }

    /// The mask arrived (eng R6): the scope is recomputed for the last
    /// settle unless the camera is moving.
    func maskDidArrive() {
        guard let mask = streetsWalkedViewModel?.areaMask else { return }
        floatingButtonScope.maskDidArrive(mask, isCameraMoving: isCameraMoving)
    }
}

/// The 52 pt glass circle shared by the buttons' symbol faces (design DS1).
/// Selected (Rewind open, #220 DS2): inverted label-colour glass with the
/// symbol in the system background, the rail's one tint exception.
private struct FloatingGlass: ViewModifier {
    var isSelected = false

    func body(content: Content) -> some View {
        content
            .foregroundStyle(isSelected ? AnyShapeStyle(Color(.systemBackground)) : AnyShapeStyle(.primary))
            .frame(minWidth: MapFloatingButtonsLayout.buttonSide)
            .frame(height: MapFloatingButtonsLayout.buttonSide)
            .contentShape(.rect(cornerRadius: MapFloatingButtonsLayout.buttonSide / 2))
            // System Liquid Glass, no tint, no custom shadow. A corner radius
            // of half the height is a circle at 52 pt wide and a capsule wider.
            .glassEffect(
                isSelected ? .regular.tint(Color.primary).interactive() : .regular.interactive(),
                in: .rect(cornerRadius: MapFloatingButtonsLayout.buttonSide / 2)
            )
    }
}

/// Rewind (#220 DS2, DS4.10): `clock.arrow.circlepath` in a glass circle,
/// inverted while Rewind is open (0.15 s ease-out, instant under Reduce
/// Motion). VoiceOver focus returns here when Rewind closes (DS4.11).
struct RewindMapButton: View {
    static let symbol = "clock.arrow.circlepath"

    let isSelected: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            Image(systemName: Self.symbol)
                .font(.title3.weight(.medium))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .modifier(FloatingGlass(isSelected: isSelected))
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isSelected)
        .accessibilityLabel(AppCopy.Rewind.button.copy.text)
        .accessibilityHint(AppCopy.Rewind.buttonHint.copy.text)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("map.rewind")
        .accessibilityFocused($isFocused)
        .accessibilityShowsLargeContentViewer {
            Label(AppCopy.Rewind.button.copy.text, systemImage: Self.symbol)
        }
        .onChange(of: isSelected) { wasSelected, selected in
            if wasSelected, !selected { isFocused = true }
        }
    }
}

/// Locate Me (#84) as a floating glass circle: same symbol, pulse, action and
/// label as the toolbar button it replaces.
struct LocateMeMapButton: View {
    let isLocating: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "location")
                .font(.title3.weight(.medium))
                .symbolEffect(.pulse, isActive: isLocating)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .modifier(FloatingGlass())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AppCopy.MapButtons.locateMe.copy.text)
        .accessibilityIdentifier("map.locateMe")
        .accessibilityShowsLargeContentViewer {
            Label(AppCopy.MapButtons.locateMe.copy.text, systemImage: "location")
        }
    }
}

/// The Streets Walked button (#213 PR 2): a glass circle with a symbol, or a
/// fixed-width glass capsule with the scope over the percentage
/// (`StreetsWalkedButtonFace`). Text caps at `.xxLarge` (DESIGN.md's second
/// cap exception); the large-content viewer shows the face past it.
struct StreetsWalkedMapButton: View {
    let face: StreetsWalkedButtonFace
    let action: (StreetsWalkedButtonFace.Tap) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let labelFont = Font.caption2.weight(.semibold)
    private static let percentFont = Font.footnote.weight(.semibold).monospacedDigit()

    var body: some View {
        Button { action(face.tap) } label: {
            faceView
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .modifier(FloatingGlass())
        }
        .buttonStyle(.plain)
        // Label and percentage changes cross-fade, instant under Reduce Motion.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: face)
        .accessibilityLabel(face.accessibilityLabel)
        .accessibilityValue(face.accessibilityValue)
        .accessibilityHint(face.accessibilityHint)
        .accessibilityIdentifier("map.streetsWalked")
        .accessibilityShowsLargeContentViewer {
            Label(face.largeContentTitle ?? face.accessibilityLabel, systemImage: Self.symbolName(face))
        }
    }

    @ViewBuilder
    private var faceView: some View {
        switch face.face {
        case .symbol(let name):
            Image(systemName: name)
                .font(.title3.weight(.medium))
                .contentTransition(.opacity)
        case .progress(let top, _):
            ZStack {
                // The widest strings, hidden, fix the capsule's width so it
                // never resizes on a settle.
                VStack(spacing: 2) {
                    Text(verbatim: "NYC").font(Self.labelFont)
                    ZStack {
                        Text(verbatim: "<0.1%")
                        Text(verbatim: "100%")
                    }
                    .font(Self.percentFont)
                }
                .hidden()
                VStack(spacing: 2) {
                    topView(top)
                    Text(face.percentText ?? "")
                        .font(Self.percentFont)
                        .contentTransition(.opacity)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
        }
    }

    @ViewBuilder
    private func topView(_ top: StreetsWalkedButtonFace.Top) -> some View {
        switch top {
        case .scope:
            Text(face.scopeLabel ?? "").font(Self.labelFont).contentTransition(.opacity)
        case .problem(let problem):
            Image(systemName: problem.symbolName).font(Self.labelFont)
        }
    }

    private static func symbolName(_ face: StreetsWalkedButtonFace) -> String {
        switch face.face {
        case .symbol(let name): name
        case .progress(.problem(let problem), _): problem.symbolName
        case .progress: StreetsWalkedButtonFace.walkSymbol
        }
    }
}
