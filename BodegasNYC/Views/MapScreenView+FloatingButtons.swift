import MapKit
import SwiftUI

// The map's floating buttons (#213 PR 2, DESIGN.md `map-floating-buttons`):
// Locate Me at the bottom-trailing corner and the Streets Walked button
// above it, placed by `MapFloatingButtonsLayout` (design DS8), hidden with
// their hit targets and accessibility elements during placement and the
// whole first-add sequence.
extension MapScreenView {
    nonisolated static let mapSpace = "browseMap"

    /// Whether the bottom slot holds a card (not placement, not empty): the
    /// corner rule reads it.
    var bottomSlotHasCard: Bool {
        if case .card = bottomSlot { return true }
        return false
    }

    /// Placement and the first add's choreography own the corner.
    var hidesFloatingButtons: Bool {
        isPlacingBodega || Self.ignoresLocateMe(
            dropState: addCompletion?.dropState ?? .none,
            hasFirstAddCard: addCompletion?.firstAddCard != nil
        )
    }

    var floatingPlacement: MapFloatingButtonsLayout.Placement {
        MapFloatingButtonsLayout.place(
            size: floatingAreaSize,
            slotHeight: bottomSlotHasCard ? bottomSlotHeight : nil,
            attributionClearance: Self.attributionClearance
        )
    }

    func floatingButtonsLayer(_ proxy: MapProxy) -> some View {
        let placement = floatingPlacement
        let hidden = hidesFloatingButtons
        return ZStack(alignment: .bottomTrailing) {
            // Measures the map's safe area for the corner rule. Hidden from
            // accessibility and touches: a full-screen element here sat over
            // the placement card, so its buttons were not hittable by
            // accessibility (VoiceOver touch exploration) even though taps
            // passed through.
            Color.clear
                .onGeometryChange(for: CGSize.self) { geometry in
                    CGSize(
                        width: geometry.size.width - geometry.safeAreaInsets.leading
                            - geometry.safeAreaInsets.trailing,
                        height: geometry.size.height - geometry.safeAreaInsets.top
                            - geometry.safeAreaInsets.bottom
                    )
                } action: { floatingAreaSize = $0 }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            // Out of the hierarchy while hidden, so no hit target or
            // accessibility element is left behind (opacity and
            // `accessibilityHidden` alone left Locate Me in the tree).
            if !hidden {
                floatingRail(showsStreetsWalked: placement.showsStreetsWalked)
                    .padding(.trailing, MapFloatingButtonsLayout.trailingInset)
                    .padding(.bottom, placement.bottomInset)
                    // Under Reduce Motion the rail fades to its new place
                    // instead of sliding (DS8).
                    .id(reduceMotion ? placement.bottomInset : 0)
                    .transition(.opacity)
                    // After the top bar, before the bottom card and the
                    // map's content. On the rail, not the full-screen layer.
                    .accessibilitySortPriority(2)
            }
        }
        .animation(.easeInOut(duration: BrowseMotion.BottomSlot.transitionSeconds), value: placement)
        .animation(.easeInOut(duration: BrowseMotion.BottomSlot.transitionSeconds), value: hidden)
        .onChange(of: floatingRailObstacle) {
            guard !isCameraMoving else { return }
            refreshPinLabels(proxy)
        }
    }

    private func floatingRail(showsStreetsWalked: Bool) -> some View {
        VStack(alignment: .trailing, spacing: MapFloatingButtonsLayout.spacing) {
            if showsStreetsWalked, let streetsWalkedViewModel {
                StreetsWalkedMapButton(face: streetsWalkedViewModel.mapButtonFace(scope: floatingButtonScope.borough)) {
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
        hidesFloatingButtons ? nil : floatingRailFrame
    }

    func streetsButtonTapped(_ tap: StreetsWalkedButtonFace.Tap) {
        switch tap {
        case .intro: presentStreetsWalkedIntro()
        case .yourBlocks: streetsSheet = .yourBlocks
        }
    }

    /// The mask arrived (eng R6): the scope is recomputed for the last
    /// settle unless the camera is moving.
    func maskDidArrive() {
        guard let mask = streetsWalkedViewModel?.boroughMask else { return }
        floatingButtonScope.maskDidArrive(mask, isCameraMoving: isCameraMoving)
    }
}

/// The 52 pt glass circle shared by both buttons' symbol faces (design DS1).
private struct FloatingGlass: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(.primary)
            .frame(minWidth: MapFloatingButtonsLayout.buttonSide)
            .frame(height: MapFloatingButtonsLayout.buttonSide)
            .contentShape(.rect(cornerRadius: MapFloatingButtonsLayout.buttonSide / 2))
            // System Liquid Glass, no tint, no custom shadow. A corner radius
            // of half the height is a circle at 52 pt wide and a capsule wider.
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: MapFloatingButtonsLayout.buttonSide / 2))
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
        .accessibilityLabel("Locate Me")
        .accessibilityIdentifier("map.locateMe")
        .accessibilityShowsLargeContentViewer {
            Label("Locate Me", systemImage: "location")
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
            Label(largeContentTitle, systemImage: Self.symbolName(face))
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

    private var largeContentTitle: String {
        [face.scopeLabel, face.percentText].compactMap { $0 }.joined(separator: " ")
            .nonEmpty ?? face.accessibilityLabel
    }

    private static func symbolName(_ face: StreetsWalkedButtonFace) -> String {
        switch face.face {
        case .symbol(let name): name
        case .progress(.problem(let problem), _): problem.symbolName
        case .progress: StreetsWalkedButtonFace.walkSymbol
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
