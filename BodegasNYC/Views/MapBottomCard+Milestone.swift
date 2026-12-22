import SwiftUI

/// The milestone card (#280 PR 3, design DS6): the standard bottom card on
/// the DD13 grid. `medal` in `.secondary`; the milestone's name, or how many
/// there are; a place's count under it; a `.bordered` See It or See Them; the
/// close. It stays until one of the two is tapped.
struct MilestoneCard: View {
    let offer: MilestoneOffer
    let onSee: () -> Void
    let onClose: () -> Void

    var body: some View {
        TextSlotCard(
            title: offer.title(),
            message: offer.message,
            action: offer.action.copy.text,
            isDismissible: true,
            onAction: onSee,
            onDismiss: onClose
        ) {
            Image(systemName: "medal").foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("map.milestoneCard")
    }
}
