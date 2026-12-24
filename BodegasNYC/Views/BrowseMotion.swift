import CoreGraphics
import Foundation
import SwiftUI

/// Every browse-session motion constant and pure motion decision (#23), in
/// one place so the timings DESIGN.md's Motion section records have one
/// source and are unit-tested (`BrowseMotionTests`). `AnyTransition` and
/// `Animation` are not inspectable, so each decision is a small value type
/// the views map to SwiftUI transitions.
///
/// PR 1 ("map stays put") adds `BottomSlot` and `crosshairY`; PR 2 ("zoom
/// from the pin") adds `PinToDetail` here. #213 removed the List tab's slide
/// and the list's reorder cross-fade with the List.
nonisolated enum BrowseMotion {
    // Styles sit at this level, not inside their decision, to stay within
    // SwiftLint's one level of type nesting.

    // MARK: The map's bottom slot (#23 T3)

    enum SlotStyle: Equatable, Sendable {
        /// From the bottom edge with opacity.
        case moveAndFade
        /// Opacity only, in place (Reduce Motion).
        case fade
    }

    /// The one floating object in the map's bottom slot. The placement card
    /// outranks every `MapBottomCard` content (DESIGN.md Layout: Density);
    /// the value is the slot's `.animation` key, so any change of occupant
    /// runs the slot transition.
    enum BottomSlot: Hashable, Sendable {
        case placing
        /// The Rewind card (#220): under placement, over every card.
        case rewind
        case card(MapBottomCard.Content)
        /// The milestone medal (#307): not a card, `MilestoneMedalLayer` draws it.
        case medal(MilestoneOffer)
        case empty

        /// The DD13 slot transition, 0.25s ease-in-out in both styles.
        static let transitionSeconds: TimeInterval = 0.25
        /// The placement tip waits for the card to be at rest, so the
        /// popover anchors to a button that has stopped moving.
        static let placementTipDelaySeconds: TimeInterval = 0.3

        static func select(isPlacing: Bool, isRewindOpen: Bool = false, card: MapBottomCard.Content?) -> BottomSlot {
            if isPlacing { return .placing }
            if isRewindOpen { return .rewind }
            if case .milestone(let offer) = card { return .medal(offer) }
            if let card { return .card(card) }
            return .empty
        }

        static func style(reduceMotion: Bool) -> SlotStyle {
            reduceMotion ? .fade : .moveAndFade
        }
    }

    // MARK: Placement crosshair (#23 T3)

    /// The crosshair lands like a dropped pin (DESIGN.md Pin: spring 0.5s,
    /// bounce 0.35, from 0.6 scale); under Reduce Motion it fades in over
    /// 0.2s, the pin-drop rule. It always fades out over 0.15s.
    enum Crosshair {
        static let entranceScale: CGFloat = 0.6
        static let springSeconds: TimeInterval = 0.5
        static let springBounce: Double = 0.35
        static let fadeInSeconds: TimeInterval = 0.2
        static let fadeOutSeconds: TimeInterval = 0.15
    }

    // MARK: Distances (#68)

    /// A result row's or the detail header's distance fades into its reserved
    /// slot, and out of it, with an opacity-only `easeOut` (DESIGN.md Motion:
    /// small state flips; design D2). A value that changes is not animated.
    enum Distance {
        static let appearSeconds: TimeInterval = 0.2
    }

    // MARK: Pin labels (#67)

    /// A pin label fades in and out with an opacity-only `easeOut` (DESIGN.md
    /// Motion: small state flips), whether it follows selection, the drop or
    /// block-zoom placement. Reduce Motion needs no branch.
    enum PinLabel {
        static let fadeSeconds: TimeInterval = 0.2
    }

    /// The crosshair's vertical centre, in the map's local coordinates: the
    /// middle of the band the placement card leaves uncovered, i.e. between
    /// the map's top edge and the card's top edge (`mapHeight - cardHeight -
    /// clearance`). Clamped at 0 so a card taller than the map (landscape at
    /// accessibility sizes) never pushes it off the top.
    static func crosshairY(mapHeight: CGFloat, cardHeight: CGFloat, clearance: CGFloat) -> CGFloat {
        max(0, (mapHeight - cardHeight - clearance) / 2)
    }
}

// MARK: - Pin to detail (#23 T1)

extension BrowseMotion {
    /// Declared at top level and aliased here so its `Phase`/`Event`/`Effect`
    /// stay within SwiftLint's one level of nesting.
    typealias PinToDetail = PinToDetailMotion
}

/// `BrowseMotion.PinToDetail`. Pin → detail: the tapped pin takes its
/// selected look and holds, the detail zooms out of it, and after the pop
/// shrinks the detail back into it the pin relaxes. `MapScreenView` owns the
/// phase and the one timer; this type only decides what each event does.
nonisolated enum PinToDetailMotion {
    /// 0.15s `easeOut` into the selected look plus 0.10s at rest, so the pin
    /// and its label are seen still before the page grows (design review 4A).
    static let holdSeconds: TimeInterval = 0.25
    /// The measured back-button zoom pop on the branch simulator plus 0.1s,
    /// rounded to 0.05s (DESIGN.md Motion), so the pin relaxes just after
    /// the page has shrunk into it.
    static let releaseSeconds: TimeInterval = 0.4
    /// The R6 fallback switch: false ships the standard push with the same
    /// hold and release; the zoom code stays in place.
    static let zoomEnabled = true

    enum Phase: Equatable {
        case idle
        case holding(Bodega)
        case presented(Bodega)
        case releasing(Bodega)
        /// Show on Map (#150 R2): the detail's bodega (the event's payload,
        /// so post-edit) is the map's one focused pin, drawn in the selected
        /// look and kept out of clusters until a pin or cluster tap,
        /// placement or an add.
        case spotlit(Bodega)

        /// The held or spotlit pin, in every phase but `idle`.
        var bodega: Bodega? {
            switch self {
            case .idle: nil
            case .holding(let bodega), .presented(let bodega), .releasing(let bodega), .spotlit(let bodega): bodega
            }
        }

        /// The spotlit pin only (`BodegaMapViewModel.spotlitBodegaID`).
        var spotlitBodega: Bodega? {
            if case .spotlit(let bodega) = self { bodega } else { nil }
        }
    }

    /// No `deselected` event: `MapScreenView` resets MapKit's selection to
    /// nil after every tap and ignores nil, so its own reset can never cancel
    /// the hold it just started.
    enum Event: Equatable {
        case pinTapped(Bodega)
        case clusterTapped
        case holdElapsed(Bodega.ID)
        /// `path` emptied: the back button or a completed swipe-back. A
        /// cancelled swipe never changes `path`, so never sends this.
        case detailDismissed
        case releaseElapsed(Bodega.ID)
        /// Placement mode entered or an add submitted.
        case interrupted
        /// The detail's Show on Map or its map preview (#150), with the
        /// bodega as the detail shows it.
        case showOnMap(Bodega)
    }

    enum Effect: Equatable {
        case scheduleHold(Bodega.ID)
        case push(Bodega)
        case scheduleRelease(Bodega.ID)
        case cancelTimer
        /// Fly the camera to the spotlit pin (#150 R2, design DS7).
        case moveCamera(Bodega)
    }

    static func reduce(_ phase: Phase, _ event: Event) -> (Phase, [Effect]) {
        switch (phase, event) {
        case (.idle, .pinTapped(let bodega)):
            return (.holding(bodega), [.scheduleHold(bodega.id)])

        case (.holding(let held), .holdElapsed(let id)) where id == held.id:
            return (.presented(held), [.push(held)])
        case (.holding(let held), .pinTapped(let other)) where other.id != held.id:
            return (.holding(other), [.cancelTimer, .scheduleHold(other.id)])
        case (.holding, .clusterTapped), (.holding, .interrupted):
            return (.idle, [.cancelTimer])

        case (.presented(let held), .detailDismissed):
            return (.releasing(held), [.scheduleRelease(held.id)])
        case (.presented, .interrupted):
            return (.idle, [.cancelTimer])

        case (.releasing(let held), .releaseElapsed(let id)) where id == held.id:
            return (.idle, [])
        case (.releasing, .pinTapped(let bodega)):
            return (.holding(bodega), [.cancelTimer, .scheduleHold(bodega.id)])
        case (.releasing, .interrupted):
            return (.idle, [.cancelTimer])

        default:
            // Show on Map's rows, then: stale `*Elapsed` ids, a re-tap of
            // the pin already being held, and anything else a phase doesn't
            // answer: unchanged.
            return reduceShowOnMap(phase, event)
        }
    }

    /// Show on Map (#150 R2/R3), reached only when no row above matched:
    /// from a pin-opened detail the pop shrinks the page into the pin where
    /// it is, and the camera flies only once the release has run; from
    /// anywhere else it flies at once.
    private static func reduceShowOnMap(_ phase: Phase, _ event: Event) -> (Phase, [Effect]) {
        switch (phase, event) {
        // A spotlight still up under a detail the add flow's duplicate
        // prompt opened (no pin tap) moves to the new bodega; a Filters
        // sheet result row (#213) flies from idle or a spotlight.
        case (.idle, .showOnMap(let bodega)), (.spotlit, .showOnMap(let bodega)):
            return (.spotlit(bodega), [.moveCamera(bodega)])
        case (.presented, .showOnMap(let bodega)):
            return (.spotlit(bodega), [.scheduleRelease(bodega.id)])
        case (.spotlit(let spotlit), .releaseElapsed(let id)) where id == spotlit.id:
            return (.spotlit(spotlit), [.moveCamera(spotlit)])
        case (.spotlit, .pinTapped(let bodega)):
            return (.holding(bodega), [.scheduleHold(bodega.id)])
        case (.spotlit, .clusterTapped), (.spotlit, .interrupted):
            return (.idle, [.cancelTimer])
        default:
            return (phase, [])
        }
    }
}

extension View {
    /// The pushed detail's transition: the zoom from the held pin's anchor
    /// (`MapScreenView`) for a push from a pin, the standard push for the add
    /// flow's duplicate prompt. Not applied unconditionally (spec R5): on iOS
    /// 26 a zoom with no live source still zooms, out of the screen's centre,
    /// instead of falling back to the push. `fromMap` cannot change while a
    /// detail is up (`BrowseView.detailOpenedFromAddFlow` is cleared only when
    /// the path empties), so the modifier is never swapped mid-push or mid-pop.
    @ViewBuilder
    func pinToDetailTransition(sourceID: Bodega.ID, in namespace: Namespace.ID, fromMap: Bool) -> some View {
        if BrowseMotion.PinToDetail.zoomEnabled, fromMap {
            navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
    }
}
