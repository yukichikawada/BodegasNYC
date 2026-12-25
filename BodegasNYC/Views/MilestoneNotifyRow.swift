import SwiftUI

/// "Get these when they happen." with Notify Me, on the resting screen of
/// the first new milestone opened, once (#280 PR 4, design DS10). The system
/// prompt comes from this button, or from the Settings menu's item when the
/// row was passed over, and never by itself.
struct MilestoneNotifyRow: View {
    /// Notify Me came into view or left it. At the largest text sizes the row
    /// starts below the fold, and one never scrolled to was not offered.
    let onVisibilityChange: (Bool) -> Void
    let onNotify: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { parts }
            VStack(spacing: 8) { parts }
        }
    }

    @ViewBuilder
    private var parts: some View {
        Text(AppCopy.MilestoneNotifications.offer.copy.text)
            .font(.subheadline)
            .foregroundStyle(.primary)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("milestone.notify.offer")
        Button(AppCopy.MilestoneNotifications.notifyMe.copy.text, action: onNotify)
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
            .accessibilityIdentifier("milestone.notify")
            .onScrollVisibilityChange(threshold: 0.5, onVisibilityChange)
    }
}
