import SwiftUI

extension YourBlocksSheet {
    /// What Your Blocks pushes.
    nonisolated enum Page: Hashable {
        /// At `row` (`MilestoneRow.id`), or from the top.
        case milestones(row: String?)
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
                    ForEach(content.latest) { MilestoneRowView(row: $0, identifierPrefix: "yourBlocks.milestone") }
                }
                ForEach(content.next) { MilestoneRowView(row: $0, identifierPrefix: "yourBlocks.milestone") }
                if content.state != .loading {
                    NavigationLink(AppCopy.Milestones.seeAll.copy.text, value: Page.milestones(row: nil))
                        .accessibilityIdentifier("yourBlocks.milestones.seeAll")
                        .accessibilityFocused($isSeeAllFocused)
                }
            } header: {
                Text(AppCopy.Milestones.title.copy.text)
            }
        }
    }
}
