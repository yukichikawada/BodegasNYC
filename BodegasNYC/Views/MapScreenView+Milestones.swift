import SwiftUI

// The milestone card's place on the map and the screen it opens (#280 PR 3,
// design DS2, DS6). The screen opens from a tap and nothing else.
extension MapScreenView {
    func milestoneHooks(_ content: some View) -> some View {
        content
            .onChange(of: bottomSlot, initial: true) { _, slot in
                if case .card(.milestone(let offer)) = slot { streetsWalkedViewModel?.milestoneCardDidShow(offer) }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { streetsWalkedViewModel?.milestoneOpenDidEnd() }
            }
            // The card is gone when it closes, so VoiceOver goes to the
            // button the milestones are behind (DS11).
            .fullScreenCover(item: $milestoneMoment, onDismiss: focusMapButtonOrSettings) { moment in
                if let streetsWalkedViewModel {
                    MilestoneMomentView(moment: moment, viewModel: streetsWalkedViewModel)
                }
            }
    }

    /// See It: a big milestone's screen, or the list at a small one's row.
    /// See Them: the list. Either way the card's milestones are seen.
    func openMilestoneOffer(_ offer: MilestoneOffer) {
        guard let streetsWalkedViewModel else { return }
        streetsWalkedViewModel.milestoneCardActedOn(offer)
        var row: String?
        if case .one(let earned, _) = offer.kind {
            if let moment = streetsWalkedViewModel.openMilestone(earned) {
                milestoneMoment = moment
                return
            }
            row = MilestoneLadder(earned.milestone)?.id
        }
        streetsSheetOrigin = .mapButton
        streetsSheet = .milestones(row: row)
    }
}
