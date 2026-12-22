import SwiftUI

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
        case .milestone(let offer):
            openMilestoneOffer(offer)
        case .recapOffer(let offer):
            // Play Recap (#221 DS6): the month is stored first, then Your
            // Walks opens on Recap at it and plays; closing that sheet
            // returns VoiceOver focus to the top bar's Your Walks button.
            streetsWalkedViewModel?.playRecapOffer(offer) { month in
                streetsSheetOrigin = .yourWalksButton
                streetsSheet = .yourWalksRecap(month)
            }
        case .emptyState(.noStreets), .emptyState(.zoomInForBlocks):
            break
        }
    }

    /// The close: the recorder card hides for its problem (DS5); the milestone
    /// card marks what it stood for seen (#280 DS7); the recap card for good
    /// (#221 D4); the streets banner for this launch.
    func dismissBottomCard(_ content: MapBottomCard.Content) {
        switch content {
        case .recorder:
            streetsWalkedViewModel?.dismissRecorderCard()
        case .milestone(let offer):
            streetsWalkedViewModel?.milestoneCardActedOn(offer)
        case .recapOffer(let offer):
            streetsWalkedViewModel?.closeRecapOffer(offer)
        default:
            streetsWalkedViewModel?.isEmptyBannerDismissed = true
        }
    }
}
