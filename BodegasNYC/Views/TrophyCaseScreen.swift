import SwiftUI

/// The trophy case (#323 PR 1), pushed from See All in Your Blocks, or opened
/// by the map's medal or a notification at its milestone's cell. A panel per
/// region, its badges under a subhead per family, then the firsts, laid out
/// as the Neighborhoods screen is (DS13). A cell with a big milestone earned
/// opens that milestone's screen (#280 DS2, DS7), which is where it is shared
/// from. Showing it marks nothing seen.
struct TrophyCaseScreen: View {
    let viewModel: StreetsWalkedViewModel
    /// The cell the map's milestone medal stood for: shown in the middle.
    var openingRow: String?
    let onOpenNeighborhoods: () -> Void
    /// Closes the whole sheet.
    let onDone: () -> Void
    @State private var moment: MilestoneMoment?
    /// The last content with numbers, which stays if a count fails under it.
    @State private var last: TrophyCaseContent?
    @State private var width: CGFloat = 0
    /// The cell something opened from, which VoiceOver returns to.
    @State private var opened: String?
    @AccessibilityFocusState private var focused: String?

    var body: some View {
        let latest = viewModel.trophyCase
        let content = latest.shown(over: last)
        ScrollViewReader { reader in
            ScrollView { panels(content) }
                // Once it is laid out: nothing is there to scroll to before.
                .task(id: width > 0) {
                    if width > 0 { await showCell(reader, in: content) }
                }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(AppCopy.Milestones.title.copy.text)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(AppCopy.doneAction.copy.text, action: onDone)
            }
        }
        .task(id: viewModel.trophyCaseLoad) { await viewModel.loadTrophyCase() }
        .onChange(of: latest, initial: true) { _, latest in
            if latest.hasCounts { last = latest }
        }
        .milestoneCover($moment, viewModel: viewModel) { focused = opened }
    }

    /// Back from Neighborhoods to its tile, or first to the cell it opened at.
    private func showCell(_ reader: ScrollViewProxy, in content: TrophyCaseContent) async {
        guard let cell = opened ?? openingRow else { return }
        if opened == nil, let panel = content.panel(ofCell: cell) {
            // Its panel first: a cell is not there to scroll to before.
            reader.scrollTo(panel, anchor: .top)
            try? await Task.sleep(for: .milliseconds(50))
            reader.scrollTo(cell, anchor: .center)
        }
        focused = cell
    }

    private func panels(_ content: TrophyCaseContent) -> some View {
        // Not lazy, or a panel far down is not there to scroll to: they are
        // four at most, and the grids in them are lazy.
        VStack(alignment: .leading, spacing: BadgePanel.spacing) {
            switch content.state {
            case .listed:
                EmptyView()
            case .empty(let line):
                message(line, id: "milestones.empty")
            case .failed(let phase):
                if let line = YourBlocksSheet.failureLine(phase) {
                    message(AppCopy.yourBlocksLine(line, in: viewModel.region.voice).text, id: "milestones.failure")
                }
            }
            ForEach(content.panels) { panel($0).id($0.id) }
        }
        .padding(BadgePanel.margin)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func message(_ text: String, id: String) -> some View {
        Text(text)
            .font(.body)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(BadgePanel())
            .accessibilityIdentifier(id)
    }

    private func panel(_ panel: TrophyCaseContent.Panel) -> some View {
        VStack(alignment: .leading, spacing: BadgePanel.margin) {
            Text(panel.title)
                .font(.title2.bold())
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
            ForEach(panel.sections) { section in
                VStack(alignment: .leading, spacing: 8) {
                    if let title = section.family.title {
                        Text(title.copy.text)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.textMuted)
                            .accessibilityAddTraits(.isHeader)
                    }
                    BadgeGrid(items: section.cells, names: section.cells.map(\.name), container: width) { cell($0) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(BadgePanel())
    }

    @ViewBuilder
    private func cell(_ cell: TrophyCaseContent.Cell) -> some View {
        let label = BadgeCell(name: cell.name, caption: cell.caption) {
            TrophyBadgeView(cell: cell, places: viewModel.milestoneRecord.places)
        }
        Group {
            if let open = action(of: cell) {
                Button {
                    opened = cell.id
                    open()
                } label: { label }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(hint(of: cell))
            } else {
                label.accessibilityElement(children: .ignore)
            }
        }
        .accessibilityLabel(cell.accessibilityLabel)
        .accessibilityIdentifier(cell.accessibilityIdentifier)
        .accessibilityFocused($focused, equals: cell.id)
    }

    /// `nil` for a cell that opens nothing, which is not a button.
    private func action(of cell: TrophyCaseContent.Cell) -> (() -> Void)? {
        if cell.badge == .neighborhoods { return onOpenNeighborhoods }
        return cell.opens.map { earned in { moment = viewModel.openMilestone(earned) } }
    }

    private func hint(of cell: TrophyCaseContent.Cell) -> String {
        let hint: AppCopy.MilestoneMoment = cell.badge == .neighborhoods ? .neighborhoodsHint : .rowHint
        return hint.copy.text
    }
}
