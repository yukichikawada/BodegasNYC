import SwiftUI

extension YourBlocksSheet {
    /// What Your Blocks pushes.
    nonisolated enum Page: Hashable {
        /// The trophy case (#323), at the cell of `row` (`MilestoneRow.id`)
        /// or from the top.
        case milestones(row: String?)
        /// #323 PR 2: a place's, a distance's or a freeway's own screen.
        case milestone(MilestoneLadder)
        /// #297 PR 2: every neighborhood with progress, and one's own.
        case neighborhoods
        case neighborhood(code: String)

        /// The row that opens it.
        var row: Page {
            if case .milestones = self { .milestones(row: nil) } else { self }
        }
    }

    /// What a trophy case cell opens. A medal's Done lands on its milestone's
    /// screen (#323 DS12): the cover is the whole sheet's and not the trophy
    /// case's, which that screen covers.
    func open(_ opens: TrophyCaseContent.Opens) {
        switch opens {
        case .neighborhoods: path.append(.neighborhoods)
        case .detail(let ladder): path.append(.milestone(ladder))
        case .medal(let earned, let ladder):
            guard let opened = viewModel.openMilestone(earned) else { return path.append(.milestone(ladder)) }
            landing = ladder
            moment = opened
        }
    }

    /// `moment`, whose closing puts that screen under the cover before it
    /// leaves, so the trophy case never shows in between.
    var medal: Binding<MilestoneMoment?> {
        Binding { moment } set: { next in
            if next == nil, let ladder = landing {
                landing = nil
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { path.append(.milestone(ladder)) }
            }
            moment = next
        }
    }

    /// The Milestones section (#280 design DS4), after every region's counts
    /// and before Motion and status: the latest three earned, up to three
    /// nearest next, then See All. Hidden when the counts are (DS9).
    @ViewBuilder
    func milestonesSection(_ content: MilestonesContent) -> some View {
        if content.state != .hidden {
            Section {
                switch content.state {
                case .hidden:
                    EmptyView()
                case .loading:
                    Text(AppCopy.countingPlaceholder)
                        .font(.body)
                        .foregroundStyle(Color.textMuted)
                        .accessibilityLabel(AppCopy.milestonesCountingLabel.text)
                        .accessibilityIdentifier("yourBlocks.milestones.counting")
                case .empty(let line):
                    Text(line)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("yourBlocks.milestones.empty")
                case .earned:
                    ForEach(content.latest) { milestoneRow($0) }
                }
                ForEach(content.next) { milestoneRow($0) }
                if let row = viewModel.neighborhoodsRow { neighborhoodsRow(row) }
                if content.state != .loading {
                    NavigationLink(AppCopy.Milestones.seeAll.copy.text, value: Page.milestones(row: nil))
                        .accessibilityIdentifier("yourBlocks.milestones.seeAll")
                        .accessibilityFocused($focusedRow, equals: .milestones(row: nil))
                        .task(id: viewModel.trophyCaseLoad) { await viewModel.loadTrophyCase() }
                }
            } header: {
                Text(AppCopy.Milestones.title.copy.text)
            }
        }
    }

    /// A neighborhood's row opens its own screen (#297 DS9); the others' are
    /// opened from the trophy case.
    @ViewBuilder
    private func milestoneRow(_ row: MilestoneRow) -> some View {
        if case .place(.neighborhood(_, let code)) = row.ladder {
            NavigationLink(value: Page.neighborhood(code: code)) { MilestoneRowView(row: row, identifierPrefix: nil) }
                .accessibilityIdentifier("yourBlocks.milestone.\(row.id)")
                .accessibilityHint(AppCopy.MilestoneMoment.neighborhoodHint.copy.text)
                .accessibilityFocused($focusedRow, equals: .neighborhood(code: code))
        } else {
            MilestoneRowView(row: row, identifierPrefix: "yourBlocks.milestone")
        }
    }

    /// "Neighborhoods" with "9 of 197 started" trailing, or under it where
    /// they do not fit (DS5).
    private func neighborhoodsRow(_ row: NeighborhoodsContent.Row) -> some View {
        NavigationLink(value: Page.neighborhoods) {
            NeighborhoodsRowLabel(value: row.value)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.accessibilityLabel)
        }
        .accessibilityIdentifier("yourBlocks.neighborhoods")
        .accessibilityFocused($focusedRow, equals: .neighborhoods)
        .task(id: viewModel.neighborhoodsLoad) { await viewModel.loadNeighborhoods() }
    }
}

private struct NeighborhoodsRowLabel: View {
    let value: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let title = Text(AppCopy.Neighborhoods.title.copy.text).font(.body)
        let value = Text(value).font(.subheadline).monospacedDigit().foregroundStyle(Color.textMuted)
        let stacked = VStack(alignment: .leading, spacing: 2) {
            title
            value
        }
        if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title
                    Spacer(minLength: 0)
                    value
                }
                .lineLimit(1)
                stacked
            }
        }
    }
}
