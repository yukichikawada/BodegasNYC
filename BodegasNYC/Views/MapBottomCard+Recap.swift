import SwiftUI

/// The month-end card (#221 PR 3, design DS6, D6): the standard bottom card
/// on the DD13 grid. `play.rectangle` in `.secondary` in the 28pt symbol
/// column (never cyan or the tint); "October is in." in `.headline`; the
/// month's real numbers in `.subheadline` `.primary` ("22 days walked, 312
/// new blocks. Watch the month fill in."); a `.bordered` Play Recap. A flick
/// down sends it away and retires the month (#313 D7, DS3), as its close did.
/// `TextSlotCard` reads title, body, action, in that order. It enters and
/// leaves with the slot's own 0.25 s motion (opacity only under Reduce Motion)
/// and posts no announcement when it appears.
struct RecapOfferCard: View {
    let offer: RecapOffer
    let onPlay: () -> Void
    let onDismiss: (() -> Void)?

    var body: some View {
        TextSlotCard(
            title: AppCopy.recapCardTitle(offer.month).text,
            message: AppCopy.recapCardBody(daysWalked: offer.daysWalked, newBlocks: offer.newBlocks).text,
            action: AppCopy.RecapCard.playRecap.copy.text,
            onAction: onPlay,
            onDismiss: onDismiss
        ) {
            Image(systemName: "play.rectangle").foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("map.recapCard")
    }
}
