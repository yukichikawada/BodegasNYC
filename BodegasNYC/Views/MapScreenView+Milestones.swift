import SwiftUI

// The milestone medal's place on the map (#307) and what it opens (#280 PR 3,
// design DS2, DS6). The milestone screen opens from a tap and nothing else.
extension MapScreenView {
    func milestoneHooks(_ content: some View) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { streetsWalkedViewModel?.milestoneOpenDidEnd() }
            }
            // The medal is gone when it closes, so VoiceOver goes to the
            // button the milestones are behind (DS11).
            .milestoneCover($milestoneMoment, viewModel: streetsWalkedViewModel, onDismiss: focusMapButtonOrSettings)
    }

    /// The medal, in a layer of its own over the bottom slot's cards and under
    /// the floating buttons: it stands bottom leading and never lifts them, so
    /// its height is no part of the slot's (eng E1).
    @ViewBuilder
    var milestoneMedalLayer: some View {
        if let streetsWalkedViewModel {
            let offer = Self.medalOffer(in: bottomSlot)
            MilestoneMedalLayer(
                offer: offer,
                face: offer.flatMap {
                    MilestoneMapMedal.Face(
                        $0, in: streetsWalkedViewModel.milestoneRecord.snapshot,
                        catalog: streetsWalkedViewModel.matcher.catalog, lastActive: streetsWalkedViewModel.region
                    )
                },
                isShown: streetsWalkedViewModel.milestoneOffer.isShown,
                hasLanded: streetsWalkedViewModel.milestoneOffer.hasLanded,
                isMapInFront: isMapInFront,
                railMinX: floatingRailObstacle?.minX,
                actions: MilestoneMedalLayer.Actions(
                    show: streetsWalkedViewModel.milestoneCardDidShow,
                    land: streetsWalkedViewModel.milestoneMedalDidLand,
                    open: openMilestoneOffer,
                    dismiss: streetsWalkedViewModel.milestoneCardActedOn
                )
            )
        }
    }

    /// What the medal in `slot` stands for; `nil` with anything else there.
    nonisolated static func medalOffer(in slot: BrowseMotion.BottomSlot) -> MilestoneOffer? {
        if case .medal(let offer) = slot { offer } else { nil }
    }

    /// The app is active and nothing covers the map: a new medal drops only
    /// then, and its rays turn only then (#307 DS14).
    var isMapInFront: Bool {
        isForeground && scenePhase == .active && !isOwnSheetUp && !showingStreetsWalkedIntro
            && sharedWalkInbox?.pending == nil
    }

    /// The medal's tap: a big milestone's screen, or the list, at a small
    /// one's row. Either way the medal's milestones are seen, at once; what
    /// opens waits for the medal's swell (DS9), which it would cover.
    func openMilestoneOffer(_ offer: MilestoneOffer) {
        guard let streetsWalkedViewModel else { return }
        streetsWalkedViewModel.milestoneCardActedOn(offer)
        Task {
            try? await Task.sleep(for: .seconds(MilestoneMedalMotion.openedSeconds))
            // Something else may have opened over the map meanwhile.
            if isMapInFront { present(offer, from: streetsWalkedViewModel) }
        }
    }

    private func present(_ offer: MilestoneOffer, from streetsWalkedViewModel: StreetsWalkedViewModel) {
        var row: String?
        switch offer.opens {
        case .screen(let earned):
            if let moment = streetsWalkedViewModel.openMilestone(earned) {
                milestoneMoment = moment
                return
            }
            row = MilestoneLadder(earned.milestone)?.id
        case .list(let id):
            row = id
        }
        streetsSheetOrigin = .mapButton
        streetsSheet = .milestones(row: row)
    }
}
