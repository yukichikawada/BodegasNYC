import SwiftUI

/// One neighborhood (#297 PR 2, design DS6): its badge, name and number now,
/// then its four tiers with the day each was earned, or on the next one how
/// many blocks are left. The dates and the finished look are what was earned
/// and stay; the number is always the one now (DS11).
struct NeighborhoodDetailScreen: View {
    let viewModel: StreetsWalkedViewModel
    let code: String
    /// Closes the whole sheet.
    let onDone: () -> Void

    static let largestBadge: CGFloat = 200

    var body: some View {
        let input = viewModel.neighborhoodsInput
        let content = input.flatMap { NeighborhoodDetailContent(code: code, input: $0) }
        BadgeDetailScreen(
            viewModel: viewModel,
            title: content?.badge.name ?? AppCopy.Neighborhoods.title.copy.text,
            detail: content.map { .init(name: $0.badge.name, share: $0.share, tiers: $0.tiers) },
            identifier: "neighborhood",
            onDone: onDone
        ) { side in
            if let content, let input {
                let record = viewModel.milestoneRecord.neighborhoods
                NeighborhoodBadgeView(
                    badge: content.badge, outline: record.outlines?[badge: code] ?? NeighborhoodBadgeOutline([]),
                    streets: record.streets, side: side, color: input.region.palette.walkedColor,
                    ground: Color(.systemGroupedBackground)
                )
            }
        }
        .task(id: viewModel.neighborhoodsLoad) { await viewModel.loadNeighborhoods() }
    }

    /// Never under the size that shows the streets not walked: at the medium
    /// detent 30% of the height is.
    static func side(height: CGFloat) -> CGFloat {
        min(largestBadge, max(NeighborhoodBadgeView.hairlineSide, (height * 0.3).rounded()))
    }
}
