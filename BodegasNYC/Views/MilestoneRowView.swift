import SwiftUI

/// One milestone row (#280 design DS4), in Your Blocks and in the full list:
/// the place (`.body`), its tiers as the trail's dots, then the number now
/// and the next tier with the latest date trailing (`.subheadline`
/// `textMuted`); a first has its date on the title's line. One VoiceOver element (DS11). Text wraps at every size, and
/// a line with a date stacks when it does not fit and at the accessibility sizes.
struct MilestoneRowView: View {
    let row: MilestoneRow
    /// "yourBlocks.milestone" or "milestones.row"; `nil` in a link that has
    /// the identifier itself, since it would be on two elements.
    let identifierPrefix: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if row.numbers == nil, row.tiers.isEmpty {
                line(title, date)
            } else {
                title
                if !row.tiers.isEmpty {
                    MilestoneTierDots(tiers: row.tiers, color: row.palette.walkedColor)
                }
                line(numbers, date)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
        .modifier(RowIdentifier(identifier: identifierPrefix.map { "\($0).\(row.id)" }))
    }

    /// `leading` with `trailing` at the row's end, or under it.
    @ViewBuilder
    private func line(_ leading: some View, _ trailing: some View) -> some View {
        let stacked = VStack(alignment: .leading, spacing: 2) {
            leading
            trailing
        }
        if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    leading
                    Spacer(minLength: 0)
                    trailing
                }
                .lineLimit(1)
                stacked
            }
        }
    }

    private var title: some View {
        Text(row.title).font(.body)
    }

    @ViewBuilder
    private var numbers: some View {
        if let numbers = row.numbers { data(numbers) }
    }

    @ViewBuilder
    private var date: some View {
        if let date = row.date { data(date) }
    }

    private func data(_ line: AppCopy.MilestoneLine) -> some View {
        Text(line.text)
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(Color.textMuted)
    }
}

private struct RowIdentifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier { content.accessibilityIdentifier(identifier) } else { content }
    }
}

/// A place's tiers as breadcrumbs: a filled dot when earned, a ring when
/// not, so the difference is a shape and not a tint. 9pt at every text size
/// (design DS12); the count is in the row's label.
struct MilestoneTierDots: View {
    let tiers: [Bool]
    let color: Color

    static let size: CGFloat = 9

    var body: some View {
        HStack(spacing: 8) {
            ForEach(tiers.indices, id: \.self) { index in
                if tiers[index] {
                    Circle().fill(color).frame(width: Self.size, height: Self.size)
                } else {
                    Circle().strokeBorder(color, lineWidth: 1.5).frame(width: Self.size, height: Self.size)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityHidden(true)
    }
}
