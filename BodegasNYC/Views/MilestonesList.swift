import SwiftUI

/// Every milestone (#280 design DS4), pushed from Your Blocks' See All: one
/// row per place under its region, then the firsts. It opens with the empty
/// line when nothing is earned (DS9). Showing it marks nothing seen (DS7).
/// A row with a big milestone earned opens that milestone's screen (#280 PR 3,
/// DS2, DS7), which is where it is shared from.
struct MilestonesList: View {
    let viewModel: StreetsWalkedViewModel
    /// The row the milestone card named: shown in the middle.
    var openingRow: String?
    /// Closes the whole sheet.
    let onDone: () -> Void
    @State private var moment: MilestoneMoment?
    /// The row `moment` opened from, which VoiceOver returns to (DS11).
    @State private var openedRow: String?
    @AccessibilityFocusState private var focusedRow: String?

    var body: some View {
        ScrollViewReader { reader in
            list
                .onAppear {
                    guard let openingRow else { return }
                    reader.scrollTo(openingRow, anchor: .center)
                    focusedRow = openingRow
                }
        }
        .fullScreenCover(item: $moment, onDismiss: { focusedRow = openedRow }, content: { moment in
            MilestoneMomentView(moment: moment, viewModel: viewModel)
        })
    }

    private var list: some View {
        let content = viewModel.milestones
        return List {
            if case .empty(let line) = content.state {
                Section {
                    Text(line)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("milestones.empty")
                }
            }
            ForEach(content.groups) { group in
                Section {
                    ForEach(group.rows) { row($0) }
                } header: {
                    Text(group.title)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(AppCopy.Milestones.title.copy.text)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(AppCopy.doneAction.copy.text, action: onDone)
            }
        }
    }

    @ViewBuilder
    private func row(_ row: MilestoneRow) -> some View {
        let view = MilestoneRowView(row: row, identifierPrefix: "milestones.row")
        if let earned = row.opens {
            Button {
                openedRow = row.id
                moment = viewModel.openMilestone(earned)
            } label: {
                HStack(spacing: 8) {
                    view
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.primary)
            .accessibilityHint(AppCopy.MilestoneMoment.rowHint.copy.text)
            .accessibilityFocused($focusedRow, equals: row.id)
        } else {
            view.accessibilityFocused($focusedRow, equals: row.id)
        }
    }
}
