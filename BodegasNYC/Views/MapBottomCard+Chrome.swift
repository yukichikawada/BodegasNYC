import SwiftUI
import UIKit

/// The DD13 card chrome every slot content shares: 16pt padding, material
/// rounded rectangle, 480pt max width centered, 16pt side inset, 8pt above
/// the bottom safe area.
///
/// A card whose content cannot all be on screen (accessibility sizes, mostly
/// in landscape, #291) first leaves out a decorative symbol that has a row to
/// itself (`SpareCardSymbol`), then scrolls inside its own shape from the
/// top, title and close first, its action at the end of the scroll as on the
/// intro sheet, instead of growing past the top of the screen.
/// `BottomCardRoom` says how high a card may reach first,
/// `BottomCardFitLayout` what it needs; until then it is laid out as if
/// there were no other form.
///
/// With `onSwipeAway` the card is a message that can be sent away (#313): the
/// two fixed forms show a grabber and go with the medal's flick
/// (`BottomSlotFlick`); the scrolling form, where a drag scrolls, has a close
/// instead (`\.showsCardClose`).
struct MapBottomCardChrome: ViewModifier {
    /// Clips the content to the card's shape, so something entering from
    /// outside (the first-add cat) is cut at the card's edge (DD11).
    var clips = false
    /// 16pt on every side but the Rewind card's (#220 DS4.5: 16 top, 12
    /// bottom, its ruler edge to edge).
    var insets = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
    /// Runs at the moment of release, while the card falls. `nil`: the card
    /// stays, with no grabber and no drag.
    var onSwipeAway: (() -> Void)?

    @Environment(\.bottomCardRoom) private var room
    @Environment(\.isMapInFront) private var isMapInFront
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var dragged = CGSize.zero
    @State private var dip: CGFloat = 0
    /// Sent away: from here it only falls and takes nothing more (#313 E7).
    @State private var isLeaving = false
    @State private var size = CGSize.zero
    @GestureState private var isDragging = false
    @GestureState private var isTouched = false

    private typealias Motion = MilestoneMedalMotion

    func body(content: Content) -> some View {
        let isPastThreshold = BottomSlotFlick.isPastThreshold(dragged)
        escapable(
            ViewThatFits(in: .vertical) {
                fixed(content)
                fixed(content).environment(\.omitsCardSymbol, true)
                ScrollView {
                    content.padding(insets)
                }
                .scrollBounceBehavior(.basedOnSize)
                // The cut can fall between lines, with an action hidden below it.
                .scrollIndicatorsFlash(onAppear: true)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .environment(\.omitsCardSymbol, true)
                .environment(\.showsCardClose, true)
            }
            // TipKit empties the add tip as it is dismissed: without this,
            // and the group below, the card shrank away from its words and
            // they trailed it down.
            .frame(minWidth: held?.width, minHeight: held?.height, alignment: .top)
            // The material and the small card shadow (DESIGN.md Elevation,
            // radius 2 y 1) sit behind the content, so the text casts none
            // and a clipped card still keeps its shadow.
            .background {
                RoundedRectangle(cornerRadius: 16)
                    .fill(.regularMaterial)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            }
            .accessibilityElement(children: .contain)
        )
        .onGeometryChange(for: CGSize.self) { $0.size } action: { if !isLeaving { size = $0 } }
        .opacity(isPastThreshold ? Motion.pastThresholdOpacity : 1)
        .animation(.easeOut(duration: 0.15), value: isPastThreshold)
        .opacity(isLeaving && reduceMotion ? 0 : 1)
        .geometryGroup()
        .offset(offset)
        .allowsHitTesting(!isLeaving)
        .onChange(of: isDragging) { _, dragging in
            // Let go short of the threshold, or interrupted. A card that is
            // leaving falls from where it is.
            guard !dragging, !isLeaving else { return }
            let back: Animation = reduceMotion
                ? .easeOut(duration: Motion.stillSeconds) : .spring(response: 0.3, dampingFraction: 0.8)
            withAnimation(back) { dragged = .zero }
        }
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func fixed(_ content: Content) -> some View {
        let allowance = room.allowance(topPadding: insets.top, showsGrabber: onSwipeAway != nil)
        let card = BottomCardFitLayout(room: room.height, allowance: allowance) {
            clipped(content.padding(insets))
        }
        if onSwipeAway != nil {
            card
                .overlay(alignment: .top) { MapBottomCardGrabber() }
                .contentShape(RoundedRectangle(cornerRadius: 16))
                // Over the card's buttons, so a drag that starts on one never
                // performs it; a tap still does (#313 E2).
                .highPriorityGesture(drag)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0).updating($isTouched) { _, touched, _ in touched = true }
                )
                .accessibilityAction(named: AppCopy.dismissAction.copy.text, leave)
                .task(id: isMapInFront) { await hint() }
        } else {
            card
        }
    }

    @ViewBuilder
    private func clipped(_ card: some View) -> some View {
        if clips {
            card.clipShape(RoundedRectangle(cornerRadius: 16))
        } else {
            card
        }
    }

    // MARK: The flick (#313)

    /// The size it leaves at.
    private var held: CGSize? { isLeaving ? size : nil }

    private var offset: CGSize {
        let drag = BottomSlotFlick.offset(for: dragged)
        guard isLeaving, !reduceMotion else { return CGSize(width: drag.width, height: drag.height + dip) }
        // Past the attribution row and the home indicator, as the medal.
        let below = size.height + MilestoneMapMedalLayout.baseline + 60
        return CGSize(width: drag.width, height: max(below, drag.height))
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: BottomSlotFlick.minimumDistance, coordinateSpace: .global)
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { if !isLeaving { dragged = $0.translation } }
            .onEnded { value in
                let outcome = BottomSlotFlick.outcome(
                    translation: value.translation, predictedEnd: value.predictedEndTranslation
                )
                if outcome == .dismiss { leave() }
            }
    }

    /// The flick, VoiceOver's Dismiss and its escape. The card starts its own
    /// fall and is dismissed at once (#313 E1): the slot's removal runs with
    /// it, and TipKit, which takes the add tip down a moment later, leaves no
    /// card standing under the finger.
    private func leave() {
        guard !isLeaving, let onSwipeAway else { return }
        withAnimation(Motion.animation(leaving: .flicked, reduceMotion: reduceMotion)) { isLeaving = true }
        onSwipeAway()
    }

    /// The scrolling form has its close; escape works in every form.
    @ViewBuilder
    private func escapable(_ card: some View) -> some View {
        if onSwipeAway != nil {
            card.accessibilityAction(.escape, leave)
        } else {
            card
        }
    }

    /// The medal's dip, once per launch, on the first of these cards to come
    /// to rest with nothing over the map (#313 DS2).
    private func hint() async {
        guard mayHint, await pause(BrowseMotion.BottomSlot.transitionSeconds + Motion.dipDelay), mayHint else { return }
        MapBottomCardHint.hasPlayed = true
        withAnimation(.easeInOut(duration: Motion.dipSeconds / 2)) { dip = Motion.dipDistance }
        _ = await pause(Motion.dipSeconds / 2)
        withAnimation(.easeInOut(duration: Motion.dipSeconds / 2)) { dip = 0 }
    }

    private var mayHint: Bool {
        MapBottomCardHint.plays(
            hasPlayed: MapBottomCardHint.hasPlayed, isMapInFront: isMapInFront, reduceMotion: reduceMotion,
            animationsEnabled: UIView.areAnimationsEnabled, isTouched: isTouched || dragged != .zero || isLeaving
        )
    }

    private func pause(_ seconds: TimeInterval) async -> Bool {
        (try? await Task.sleep(for: .seconds(seconds))) != nil
    }
}

/// Whether a card dips to show which way it goes (#313 DS2).
enum MapBottomCardHint {
    /// In memory: once per launch, whichever card it was.
    static var hasPlayed = false

    nonisolated static func plays(
        hasPlayed: Bool, isMapInFront: Bool, reduceMotion: Bool, animationsEnabled: Bool, isTouched: Bool
    ) -> Bool {
        !hasPlayed && isMapInFront && !reduceMotion && animationsEnabled && !isTouched
    }
}

/// "This moves": the one mark on a card that can be flicked away (#313 DS1,
/// DS10). `.secondary`, as the card's symbols, since `.tertiary` is for
/// decoration; inside the 16pt padding, so no card grows; the same size at
/// every text size.
private struct MapBottomCardGrabber: View {
    var body: some View {
        Capsule()
            .fill(.secondary)
            .frame(width: 36, height: 5)
            .padding(.top, 6)
            .accessibilityHidden(true)
    }
}

extension EnvironmentValues {
    /// The card is in its scrolling form, the only one with a close (#313 D5).
    @Entry var showsCardClose = false
    /// Nothing covers the map; the slot's hint waits for it.
    @Entry var isMapInFront = true
}

/// The close of a card that can be sent away, drawn only where it scrolls.
struct ScrollingCardClose: View {
    let action: () -> Void
    @Environment(\.showsCardClose) private var showsClose

    var body: some View {
        if showsClose {
            CardCloseButton(action: action)
        }
    }
}

/// The one close button for map bottom cards and tutorial tips: an
/// `xmark.circle.fill` in `.secondary` with at least a 44pt target.
///
/// Below accessibility sizes the target is pulled 12pt back into the card's
/// 16pt padding so the glyph lines up with the first line of text. From
/// `.accessibility1` up the glyph outgrows the 44pt frame, so the pull would
/// push it past the card edge (and TipView clips there); it sits in place.
struct CardCloseButton: View {
    var label = AppCopy.dismissAction.copy.text
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var inset: CGFloat {
        MapBottomCard.usesStackedLayout(for: dynamicTypeSize) ? 0 : -12
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, inset)
        .padding(.trailing, inset)
        .accessibilityLabel(label)
    }
}
