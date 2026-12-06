import SwiftUI

/// One place's row: name over count, percent trailing; stacked at the
/// accessibility sizes. One VoiceOver element (design D11).
///
/// In a region with driving (#251 design DS3.2) the count is blocks walked
/// or driven, counted once, and a second line under it in `textMuted`
/// reads "212 walked · 1,904 driven"; at the accessibility sizes it stacks
/// under the count like the rest (DS3.9).
struct YourBlocksRow: View {
    let row: YourBlocksContent.Row
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        layout
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.accessibilityLabel)
            .accessibilityIdentifier(row.accessibilityIdentifier)
    }

    @ViewBuilder
    private var layout: some View {
        if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                sideBySide
                stacked
            }
        }
    }

    private var sideBySide: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                name
                count
                modes
            }
            Spacer(minLength: 0)
            percent
                .lineLimit(1)
                .fixedSize()
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 2) {
            name
            count
            modes
            percent
        }
    }

    private var name: some View {
        Text(row.name)
            .font(.body)
    }

    /// "412 of 9,300 blocks"; the city's "412 blocks" with "of 99,360" in
    /// `textMuted`; "—" while counting.
    private var count: some View {
        countText
            .font(.subheadline)
            .monospacedDigit()
    }

    private var countText: Text {
        guard let walked = row.walked, let total = row.total else {
            return Text(AppCopy.countingPlaceholder).foregroundStyle(Color.textMuted)
        }
        guard row.area == nil else {
            return Text(AppCopy.boroughBlockCount(walked: walked, total: total).text).foregroundStyle(Color.textMuted)
        }
        let parts = AppCopy.citywideBlockCountParts(walked: walked, total: total)
        let walkedText = Text(parts.walked).foregroundStyle(.primary)
        return Text("\(walkedText) \(Text(parts.total).foregroundStyle(Color.textMuted))")
    }

    /// "212 walked · 1,904 driven" (#251 DS3.2), only with driving. When it
    /// does not fit on one line (the accessibility sizes) it stacks as
    /// "212 walked" over "1,904 driven", with no separator, so the dot never
    /// dangles at a line's end.
    @ViewBuilder
    private var modes: some View {
        if let modes = row.modes {
            let parts = AppCopy.modeCountParts(walked: modes.walked, driven: modes.driven)
            ViewThatFits(in: .horizontal) {
                Text(AppCopy.modeCountLine(walked: modes.walked, driven: modes.driven))
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(parts.walked.text)
                    Text(parts.driven.text)
                }
            }
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(Color.textMuted)
        }
    }

    private var percent: some View {
        Text(row.percentText)
            .font(.body)
            .monospacedDigit()
    }
}

/// One Freeways row (#251 design DS3.1): "the 405" (`.body`) over "31 of 96
/// miles" (`.subheadline` `textMuted`), the percent trailing; the same
/// shape, stacking and one VoiceOver element as an area row ("the 405, 31
/// of 96 miles, 32 percent", DS3.9).
struct YourBlocksFreewayRow: View {
    let freeway: YourBlocksFreeway
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        layout
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(freeway.accessibilityLabel)
            .accessibilityIdentifier(freeway.accessibilityIdentifier)
    }

    @ViewBuilder
    private var layout: some View {
        if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        name
                        miles
                    }
                    Spacer(minLength: 0)
                    percent
                        .lineLimit(1)
                        .fixedSize()
                }
                stacked
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 2) {
            name
            miles
            percent
        }
    }

    private var name: some View {
        Text(freeway.name).font(.body)
    }

    private var miles: some View {
        Text(freeway.milesText)
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(Color.textMuted)
    }

    private var percent: some View {
        Text(freeway.percentText)
            .font(.body)
            .monospacedDigit()
    }
}
