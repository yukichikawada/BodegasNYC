import SwiftUI

// The milestone medal's place on the map (#307) and what it opens (#280 PR 3,
// design DS2, DS6). The milestone screen opens from a tap and nothing else.
extension MapScreenView {
    func milestoneHooks(_ content: some View) -> some View {
        milestoneTapHooks(content)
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
                opening: streetsWalkedViewModel.milestoneOffer.opening,
                isMapInFront: isMapInFront,
                railMinX: floatingRailObstacle?.minX,
                actions: MilestoneMedalLayer.Actions(
                    show: streetsWalkedViewModel.milestoneCardDidShow,
                    land: streetsWalkedViewModel.milestoneMedalDidLand,
                    open: { streetsWalkedViewModel.milestoneMedalTapped($0, isMapInFront: isMapInFront) },
                    present: presentOpenedMilestone,
                    dismiss: streetsWalkedViewModel.milestoneCardActedOn
                )
            )
        }
    }

    /// What the medal in `slot` stands for; `nil` with anything else there.
    nonisolated static func medalOffer(in slot: BrowseMotion.BottomSlot) -> MilestoneOffer? {
        if case .medal(let offer) = slot { offer } else { nil }
    }

    /// The map is uncovered and stays so: a new medal drops, its rays turn
    /// and its tap counts only then (#307 DS14). A tapped notification is
    /// about to cover it (#280 PR 4).
    var isMapInFront: Bool { isMapUncovered && milestoneNotifications?.tapped == nil }

    /// The app is active and nothing covers the map.
    var isMapUncovered: Bool {
        isForeground && scenePhase == .active && !isOwnSheetUp && !showingStreetsWalkedIntro
            && !historyImportUI.isShowingUnavailable && sharedWalkInbox?.pending == nil
    }

    /// What the medal's tap opens: a big milestone's screen, or the list, at
    /// a small one's row.
    private func presentOpenedMilestone() {
        guard let offer = streetsWalkedViewModel?.takeMilestoneToOpen(isMapInFront: isMapInFront) else { return }
        open(offer.opens)
    }

    /// A small neighborhood milestone was tapped, on its medal or its
    /// notification: its detail screen (#297 DS9), which PR 2 adds and opens
    /// here. Until then nothing opens; the tap has already marked it seen.
    private func openNeighborhood(region: Int, code: String) {}

    /// The medal's or a tapped notification's (#280 PR 4).
    func open(_ destination: MilestoneOffer.Destination) {
        guard let streetsWalkedViewModel else { return }
        var row: String?
        switch destination {
        case .screen(let earned):
            if let moment = streetsWalkedViewModel.openMilestone(earned) {
                milestoneMoment = moment
                return
            }
            row = MilestoneLadder(earned.milestone)?.id
        case .list(let id):
            row = id
        case .neighborhood(let region, let code):
            openNeighborhood(region: region, code: code)
            return
        }
        streetsSheetOrigin = .mapButton
        streetsSheet = .milestones(row: row)
    }
}
