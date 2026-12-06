import SwiftUI

/// The Rewind card in the map's bottom slot (#220 design DS3, DS4.1 to
/// DS4.12): the date over the count, then the day ruler between its
/// chevrons, at one fixed height. `MapBottomCardChrome`'s material, radius
/// and shadow, but no symbol column (a written departure from DD13): 16pt
/// top, 12pt bottom, the text 16pt in, the ruler row edge to edge. Date,
/// count and ruler are one adjustable VoiceOver element ("Day").
struct RewindCard: View {
    let range: WalkRewind
    let selection: WalkedDayKey
    let card: WalkRewindCard
    /// Over the run cap the count line says to zoom in (DS4.1).
    let isOverCap: Bool
    let onSelect: (WalkedDayKey) -> Void
    let onClose: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// "Walks only for now." under the count in a region with driving
    /// (#251 DS3.5), also read after the day's value.
    @Environment(\.showsWalksOnly) private var showsWalksOnly
    @Environment(\.regionVoice) private var regionVoice
    @AccessibilityFocusState private var isDayFocused: Bool
    /// The close button's measured width: its glyph outgrows 44pt at
    /// accessibility sizes, and the text keeps clear of it.
    @State private var closeWidth: CGFloat = 44

    /// One reserved line each for the date and the count, two from
    /// `.accessibility1` (DS4.12; the date's second line is the
    /// orchestrator's DS4.3 amendment of 2026-12-01).
    private var reservedLines: Int { dynamicTypeSize >= .accessibility1 ? 2 : 1 }
    private var index: Int { range.index(of: selection) ?? range.count - 1 }

    private var countLine: String {
        isOverCap ? AppCopy.zoomInForBlocksTitle.copy.text : card.countLine
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                // The hidden lines reserve the height, so no day, estimate
                // or zoom-in line changes the card's height (DS4.1).
                ZStack(alignment: .topLeading) {
                    reservedHeight
                    Text(card.dateLine)
                        .lineLimit(reservedLines)
                        .minimumScaleFactor(reservedLines == 1 ? 0.85 : 1)
                }
                .font(.headline)
                ZStack(alignment: .topLeading) {
                    reservedHeight
                    Text(countLine).lineLimit(reservedLines)
                }
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.primary)
                if showsWalksOnly {
                    Text(AppCopy.SoCal.walksOnly.copy(in: regionVoice).text)
                        .font(.footnote)
                        .foregroundStyle(Color.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 16)
            .padding(.trailing, 16 + closeWidth) // the close button's column
            rulerRow
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppCopy.Rewind.day.copy.text)
        .accessibilityValue(
            showsWalksOnly ? card.spokenValue + " " + AppCopy.SoCal.walksOnly.copy(in: regionVoice).text : card.spokenValue
        )
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(by: 1)
            case .decrement: step(by: -1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("rewind.day")
        .accessibilityFocused($isDayFocused)
        .overlay(alignment: .topTrailing) {
            CardCloseButton(label: AppCopy.Rewind.close.copy.text, action: onClose)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { closeWidth = $0 }
                .padding(.trailing, 16)
                .accessibilityIdentifier("rewind.close")
        }
        .modifier(MapBottomCardChrome(insets: EdgeInsets(top: 16, leading: 0, bottom: 12, trailing: 0)))
        .accessibilityIdentifier("rewind.card")
        // Focus moves to the day on open (DS4.11).
        .task { isDayFocused = true }
    }

    /// `reservedLines` lines of the surrounding font, invisible.
    private var reservedHeight: some View {
        Text(verbatim: reservedLines == 2 ? "0\n0" : "0").hidden()
    }

    private var rulerRow: some View {
        HStack(spacing: 0) {
            chevron("chevron.left", label: AppCopy.Rewind.previousDay, by: -1, isDisabled: index == 0)
            RewindRuler(range: range, selectionIndex: index) { onSelect(range.day(at: $0)) }
            chevron("chevron.right", label: AppCopy.Rewind.nextDay, by: 1, isDisabled: index == range.count - 1)
        }
        .frame(height: RewindRuler.height)
    }

    /// 44pt, Deli Green, the system disabled look at its end; holding
    /// repeats (DS4.8). Hidden from VoiceOver: the adjustable action covers
    /// it (DS4.11).
    private func chevron(_ symbol: String, label: AppCopy.Rewind, by days: Int, isDisabled: Bool) -> some View {
        Button {
            step(by: days)
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .tint(.accentColor)
        .buttonRepeatBehavior(.enabled)
        .disabled(isDisabled)
        .accessibilityLabel(label.copy.text)
        .accessibilityHidden(true)
    }

    private func step(by days: Int) {
        onSelect(range.day(at: index + days))
    }
}
