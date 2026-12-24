import SwiftUI
import TipKit
import UIKit

// MARK: - Card actions (#57, #213)

extension MapScreenView {
    /// What the bottom cards ask of `BrowseView`, which owns the filter and
    /// the search view model.
    struct CardActions {
        var clearFilters: () -> Void = {}
        var clearSearch: () -> Void = {}
        var retryLoad: () -> Void = {}
    }

    func performBottomCardAction(for content: MapBottomCard.Content) {
        switch content {
        case .emptyState(.noneNearby), .emptyState(.noneOnBlock), .emptyState(.noBodegas), .addTip:
            isPlacingBodega = true
        case .emptyState(.noFilterMatches):
            cardActions.clearFilters()
        case .emptyState(.noSearchMatches):
            cardActions.clearSearch()
        case .emptyState(.loadFailed):
            cardActions.retryLoad()
        case .firstAdd:
            addCompletion?.dismissFirstAddCard()
        case .recorder(let problem):
            if problem.opensSettings { openSettings() }
        case .recapOffer(let offer):
            // Play Recap (#221 DS6): the month is stored first, then Your
            // Walks opens on Recap at it and plays; closing that sheet
            // returns VoiceOver focus to the top bar's Your Walks button.
            streetsWalkedViewModel?.playRecapOffer(offer) { month in
                streetsSheetOrigin = .yourWalksButton
                streetsSheet = .yourWalksRecap(month)
            }
        case .emptyState(.noStreets), .emptyState(.zoomInForBlocks), .milestone: // a medal, not a card (#307)
            break
        }
    }

    /// The card was sent away (#313): the recorder card hides for its problem
    /// (DS5); the recap card for good (#221 D4); the add tip is closed; the
    /// streets banner hides for this launch.
    func dismissBottomCard(_ content: MapBottomCard.Content) {
        returnsFocusFromCard = UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
        switch content {
        case .recorder:
            streetsWalkedViewModel?.dismissRecorderCard()
        case .recapOffer(let offer):
            streetsWalkedViewModel?.closeRecapOffer(offer)
        case .addTip:
            AddBodegaTip().invalidate(reason: .tipClosed)
        default:
            streetsWalkedViewModel?.isEmptyBannerDismissed = true
        }
    }
    /// After VoiceOver or Switch Control sent a card away, focus has nothing
    /// to stay on: with the slot empty it goes to the map's button, and with
    /// another card there it is left to land on that (#313 DS5). Judged when
    /// the slot changes, since TipKit takes the add tip down a moment later.
    func returnFocusFromCard(to slot: BrowseMotion.BottomSlot) {
        guard returnsFocusFromCard else { return }
        returnsFocusFromCard = false
        if slot == .empty { focusMapButtonOrSettings() }
    }
}
