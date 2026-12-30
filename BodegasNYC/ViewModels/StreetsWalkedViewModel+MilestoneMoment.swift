import Foundation
import MapKit

/// The map's milestone medal (#280 PR 3, design DS6, DS7; #307). What was seen
/// and what was celebrated live in the ledger; this is only the medal of this
/// open of the app. "Card" in the names here is from before #307.
struct MilestoneOfferState {
    var offer: MilestoneOffer?
    /// The card has been on screen this open: it takes on nothing more, so
    /// it never changes under a finger.
    var isShown = false
    /// It has dropped onto the map. One that comes back after another
    /// occupant of the slot fades in (#307 DS7).
    var hasLanded = false
    /// A card was tapped or closed: no other until the next open. One held
    /// back by placement, the first add or Rewind spends nothing.
    var isTurnSpent = false
    /// A tap was taken: what it opens, until it is on screen.
    var opening: MilestoneOffer?
    /// Off under `-UITestFixtures` unless `-UITestMilestoneCard` asks.
    var isEnabled = MilestoneOfferState.isEnabled(arguments: CommandLine.arguments)

    static func isEnabled(arguments: [String]) -> Bool {
        #if DEBUG
        if arguments.contains(UITestFixtures.launchArgument) {
            return arguments.contains(UITestFixtures.milestoneCardArgument)
        }
        #endif
        return true
    }

    /// Judged on each read of the ledger.
    mutating func update(from snapshot: MilestoneSnapshot) {
        guard isEnabled, !isTurnSpent else { return }
        guard isShown, let shown = offer else {
            // Clear History takes a shown one away: the next is new.
            (isShown, hasLanded) = (false, false)
            offer = MilestoneOffer(snapshot)
            return
        }
        if shown.isReveal {
            if snapshot.reveal != .pending { spend() }
            return
        }
        // One of them may have been opened from the trophy case meanwhile. The
        // counts under the name stay as they were, or the card would blink.
        let left = MilestoneOffer(snapshot, limitedTo: shown.ids)
        if left == nil { spend() } else if left?.ids != shown.ids { offer = left }
    }

    mutating func spend() {
        offer = nil
        isShown = false
        hasLanded = false
        isTurnSpent = true
    }
}

extension StreetsWalkedViewModel {
    /// A read of the milestones that no Clear History overtook.
    func land(_ snapshot: MilestoneSnapshot) {
        milestoneRecord.snapshot = snapshot
        var next = milestoneOffer
        next.update(from: snapshot)
        if next.offer != milestoneOffer.offer || next.isTurnSpent != milestoneOffer.isTurnSpent {
            milestoneOffer = next
        }
    }

    /// The card is on screen (design DS11): said once, while a window is
    /// active, as the recorder card is.
    func milestoneCardDidShow(_ offer: MilestoneOffer) {
        guard milestoneOffer.offer == offer, !milestoneOffer.isShown else { return }
        milestoneOffer.isShown = true
        if isSceneActive { announce(AppCopy.spokenPlaces(offer.title(in: matcher.catalog))) }
    }

    /// The medal reached the map (#307 D3).
    func milestoneMedalDidLand(_ offer: MilestoneOffer) {
        guard milestoneOffer.offer == offer, milestoneOffer.isShown, !milestoneOffer.hasLanded else { return }
        milestoneOffer.hasLanded = true
    }

    /// The app went to the background: the next open has a turn of its own.
    /// A card left on screen is still there on return, so it stays as it is.
    func milestoneOpenDidEnd() {
        milestoneOffer.isTurnSpent = false
    }

    /// The medal was tapped. Refused with something over the map: nothing is
    /// marked and the medal stays. Once taken, its milestones are seen and
    /// what it opens waits for `takeMilestoneToOpen`, so it is never lost.
    func milestoneMedalTapped(_ offer: MilestoneOffer, isMapInFront: Bool) -> Bool {
        guard isMapInFront, milestoneOffer.offer == offer else { return false }
        milestoneCardActedOn(offer)
        milestoneOffer.opening = offer
        return true
    }

    /// What a taken tap opens, once and only with the map in front.
    func takeMilestoneToOpen(isMapInFront: Bool) -> MilestoneOffer? {
        guard isMapInFront, let opening = milestoneOffer.opening else { return nil }
        milestoneOffer.opening = nil
        return opening
    }

    /// The card was tapped, or closed by a flick, VoiceOver's Dismiss or its
    /// escape: everything it stood for is seen (DS7), and nothing is
    /// celebrated by it.
    func milestoneCardActedOn(_ offer: MilestoneOffer) {
        milestoneOffer.spend()
        markMilestones { ledger in
            if offer.isReveal { await ledger.markRevealShown() } else { await ledger.markSeen(offer.ids) }
        }
    }

    /// The screen for `earned`, from the card or the trophy case; opening it is
    /// seeing it. `nil` for a small one.
    func openMilestone(_ earned: EarnedMilestone) -> MilestoneMoment? {
        guard let moment = MilestoneMoment(
            earned, in: milestoneRecord.snapshot ?? MilestoneSnapshot(), catalog: matcher.catalog
        ) else { return nil }
        if !earned.entry.seen { markMilestones { await $0.markSeen([earned.id]) } }
        return moment
    }

    /// The celebration came to rest: it never plays again (design DS2).
    func milestoneCelebrated(_ moment: MilestoneMoment) {
        markMilestones { await $0.markCelebrated(moment.id) }
    }

    /// Writes to the ledger, then reads it back for the trophy case and the card.
    private func markMilestones(_ mark: @escaping (MilestoneLedger) async -> Void) {
        guard let ledger = matcher.milestones?.ledger else { return }
        Task {
            await mark(ledger)
            await readMilestones()
        }
    }

    /// The map behind a milestone: MapKit's, muted, in the phone's
    /// appearance, or the fixtures' flat stub.
    static func milestoneSnapshotter(isDark: Bool) -> any WalkMapSnapshotting {
        let base = walkSnapshotter
        return base is MapKitWalkSnapshotter ? MapKitWalkSnapshotter(style: isDark ? .dark : .light) : base
    }
}
