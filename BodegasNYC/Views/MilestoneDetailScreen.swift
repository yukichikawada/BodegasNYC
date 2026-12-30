import SwiftUI

/// One place, distance or freeway (#323 PR 2), over the trophy case: its cell's
/// badge, larger, its number now and its tiers. An earned big tier opens its
/// medal, which is where it is shared from.
struct MilestoneDetailScreen: View {
    let viewModel: StreetsWalkedViewModel
    let ladder: MilestoneLadder
    /// Closes the whole sheet.
    let onDone: () -> Void
    /// The last content that was not a count in progress, which stays if a
    /// count fails under it.
    @State private var last: MilestoneDetailContent?

    var body: some View {
        let latest = viewModel.milestoneDetail(ladder)
        let content = latest ?? last
        let region = ladder.regionID.flatMap { viewModel.matcher.catalog.region(id: $0) }
        BadgeDetailScreen(
            viewModel: viewModel,
            title: region.map { MilestoneDetailContent.name(of: ladder, in: $0) } ?? "",
            detail: content.map {
                .init(name: $0.name, share: $0.share, tiers: $0.tiers, notes: $0.directions.map(\.text))
            },
            failure: region.flatMap { region in
                viewModel.countFailure(ofRegion: region.id).map { AppCopy.yourBlocksLine($0, in: region.voice).text }
            },
            identifier: "milestones.detail",
            onDone: onDone
        ) { side in
            if let content {
                TrophyBadgeView(
                    cell: content.cell, places: viewModel.milestoneRecord.places, side: side,
                    ground: Color(.systemGroupedBackground)
                )
            }
        }
        .task(id: viewModel.trophyCaseLoad) { await viewModel.loadTrophyCase() }
        .onChange(of: latest, initial: true) { _, latest in
            if let latest, latest.isKept { last = latest }
        }
    }
}
