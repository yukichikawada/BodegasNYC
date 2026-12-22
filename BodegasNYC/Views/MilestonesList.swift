import SwiftUI

/// Every milestone (#280 design DS4), pushed from Your Blocks' See All: one
/// row per place under its region, then the firsts. It opens with the empty
/// line when nothing is earned (DS9). Showing it marks nothing seen (DS7).
struct MilestonesList: View {
    let viewModel: StreetsWalkedViewModel
    /// Closes the whole sheet.
    let onDone: () -> Void

    var body: some View {
        let content = viewModel.milestones
        List {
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
                    ForEach(group.rows) { MilestoneRowView(row: $0, identifierPrefix: "milestones.row") }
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
}
