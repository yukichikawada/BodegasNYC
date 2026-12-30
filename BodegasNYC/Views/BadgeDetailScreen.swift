import SwiftUI

/// The screen of one badge, a neighborhood's (#297 PR 2, design DS6) or a
/// milestone's (#323 PR 2): the badge, the name and the number now, then a row
/// per tier with the day it was earned, or on the next one how much is left. An
/// earned big tier opens its medal, which is where it is celebrated and shared
/// from, and its Done returns to the row.
struct BadgeDetailScreen<Badge: View>: View {
    struct Detail {
        let name: String
        /// The number now; `nil` with no count.
        let share: AppCopy.MilestoneLine?
        let tiers: [NeighborhoodDetailContent.Tier]
        /// Lines under the last tier's; its label says them too.
        var notes: [String] = []
    }

    let viewModel: StreetsWalkedViewModel
    /// For Back and VoiceOver; the name itself is in the page.
    let title: String
    let detail: Detail?
    /// With no detail, why.
    var failure: String?
    /// What its texts' and rows' identifiers start with.
    let identifier: String
    /// Closes the whole sheet.
    let onDone: () -> Void
    /// The badge, at a side in points.
    @ViewBuilder let badge: (CGFloat) -> Badge
    @State private var height: CGFloat = 0
    @State private var moment: MilestoneMoment?
    /// The tier `moment` opened from, which VoiceOver returns to.
    @State private var openedTier: String?
    @AccessibilityFocusState private var focusedTier: String?

    var body: some View {
        List {
            if let detail {
                Section {
                    header(detail)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                }
                Section {
                    ForEach(detail.tiers) { row($0, notes: $0.id == detail.tiers.last?.id ? detail.notes : []) }
                }
            } else if let failure {
                Section {
                    Text(failure)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("\(identifier).failure")
                }
            }
        }
        .listStyle(.insetGrouped)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
            ToolbarItem(placement: .confirmationAction) {
                Button(AppCopy.doneAction.copy.text, action: onDone)
            }
        }
        .milestoneCover($moment, viewModel: viewModel) { focusedTier = openedTier }
    }

    private func header(_ detail: Detail) -> some View {
        VStack(spacing: 8) {
            badge(NeighborhoodDetailScreen.side(height: height))
            Text(AppCopy.wrappingPlaces(detail.name))
                .font(.title2.bold())
                .foregroundStyle(.primary)
                .accessibilityLabel(AppCopy.spokenPlaces(detail.name))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("\(identifier).name")
            if let share = detail.share {
                Text(share.text)
                    .font(.body)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .accessibilityLabel(share.spoken)
                    .accessibilityIdentifier("\(identifier).share")
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func row(_ tier: NeighborhoodDetailContent.Tier, notes: [String]) -> some View {
        if let earned = tier.opens {
            Button {
                openedTier = tier.id
                moment = viewModel.openMilestone(earned)
            } label: {
                HStack(spacing: 8) {
                    BadgeTierLine(tier: tier, notes: notes)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tier.accessibilityLabel)
            .accessibilityHint(AppCopy.MilestoneMoment.rowHint.copy.text)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("\(identifier).tier.\(tier.id)")
            .accessibilityFocused($focusedTier, equals: tier.id)
        } else {
            BadgeTierLine(tier: tier, notes: notes)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tier.accessibilityLabel)
                .accessibilityIdentifier("\(identifier).tier.\(tier.id)")
        }
    }
}

/// A tier with its date trailing, or under it where they do not fit, then any
/// notes.
private struct BadgeTierLine: View {
    let tier: NeighborhoodDetailContent.Tier
    let notes: [String]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if notes.isEmpty {
            line
        } else {
            VStack(alignment: .leading, spacing: 2) {
                line
                ForEach(notes, id: \.self) { data($0) }
            }
        }
    }

    @ViewBuilder
    private var line: some View {
        let title = Text(tier.title).font(.body)
        let trailing = tier.trailing.map { data($0) }
        let stacked = VStack(alignment: .leading, spacing: 2) {
            title
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title
                    Spacer(minLength: 0)
                    trailing
                }
                .lineLimit(1)
                stacked
            }
        }
    }

    private func data(_ text: String) -> some View {
        Text(text).font(.subheadline).monospacedDigit().foregroundStyle(Color.textMuted)
    }
}
