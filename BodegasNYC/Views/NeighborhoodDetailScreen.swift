import SwiftUI

/// One neighborhood (#297 PR 2, design DS6): its badge, name and number now,
/// then its four tiers with the day each was earned, or on the next one how
/// many blocks are left. An earned half or finish opens its medal, which is
/// where it is celebrated and shared from. The dates and the finished look
/// are what was earned and stay; the number is always the one now (DS11).
struct NeighborhoodDetailScreen: View {
    let viewModel: StreetsWalkedViewModel
    let code: String
    /// Closes the whole sheet.
    let onDone: () -> Void
    @State private var height: CGFloat = 0
    @State private var moment: MilestoneMoment?
    /// The tier `moment` opened from, which VoiceOver returns to.
    @State private var openedTier: String?
    @AccessibilityFocusState private var focusedTier: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static let largestBadge: CGFloat = 200

    var body: some View {
        let input = viewModel.neighborhoodsInput
        let content = input.flatMap { NeighborhoodDetailContent(code: code, input: $0) }
        List {
            if let content, let input {
                Section {
                    header(content, color: input.region.palette.walkedColor)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                }
                Section {
                    ForEach(content.tiers) { row($0) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        // Named for Back and VoiceOver; the name itself is in the page.
        .navigationTitle(content?.badge.name ?? AppCopy.Neighborhoods.title.copy.text)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
            ToolbarItem(placement: .confirmationAction) {
                Button(AppCopy.doneAction.copy.text, action: onDone)
            }
        }
        .task(id: viewModel.neighborhoodsLoad) { await viewModel.loadNeighborhoods() }
        .milestoneCover($moment, viewModel: viewModel) { focusedTier = openedTier }
    }

    private func header(_ content: NeighborhoodDetailContent, color: Color) -> some View {
        let record = viewModel.milestoneRecord.neighborhoods
        return VStack(spacing: 8) {
            NeighborhoodBadgeView(
                badge: content.badge, outline: record.outlines?[badge: code] ?? NeighborhoodBadgeOutline([]),
                streets: record.streets, side: Self.side(height: height), color: color,
                ground: Color(.systemGroupedBackground)
            )
            Text(AppCopy.wrappingPlaces(content.badge.name))
                .font(.title2.bold())
                .foregroundStyle(.primary)
                .accessibilityLabel(AppCopy.spokenPlaces(content.badge.name))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("neighborhood.name")
            Text(content.share.text)
                .font(.body)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .accessibilityLabel(content.share.spoken)
                .accessibilityIdentifier("neighborhood.share")
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    /// Never under the size that shows the streets not walked: at the medium
    /// detent 30% of the height is.
    static func side(height: CGFloat) -> CGFloat {
        min(largestBadge, max(NeighborhoodBadgeView.hairlineSide, (height * 0.3).rounded()))
    }

    @ViewBuilder
    private func row(_ tier: NeighborhoodDetailContent.Tier) -> some View {
        if let earned = tier.opens {
            Button {
                openedTier = tier.id
                moment = viewModel.openMilestone(earned)
            } label: {
                HStack(spacing: 8) {
                    line(tier)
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
            .accessibilityIdentifier("neighborhood.tier.\(tier.id)")
            .accessibilityFocused($focusedTier, equals: tier.id)
        } else {
            line(tier)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tier.accessibilityLabel)
                .accessibilityIdentifier("neighborhood.tier.\(tier.id)")
        }
    }

    /// The tier with its date trailing, or under it where they do not fit.
    @ViewBuilder
    private func line(_ tier: NeighborhoodDetailContent.Tier) -> some View {
        let title = Text(tier.title).font(.body)
        let trailing = tier.trailing.map {
            Text($0).font(.subheadline).monospacedDigit().foregroundStyle(Color.textMuted)
        }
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
}
