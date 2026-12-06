import SwiftUI

/// Your Walks' calendar (#170 design DS1 to DS3, DS5, DS8): one vertical
/// scroll of months, first walked month to this one, opened at the bottom.
/// Each month is a header ("November 2026", `.headline`, header trait) over
/// "8 days · 24 new blocks" in `textMuted`, then an edge-to-edge seven-column
/// grid (DESIGN.md Layout's centred-grid exception). At accessibility sizes
/// each month lists its walked days instead, date over counts, fully
/// scaling; the swap is the app's 0.25 s opacity change.
struct WalkCalendarView: View {
    let content: YourWalksContent
    /// A change scrolls to the current month (the title tap, DS2).
    let scrollToCurrentMonth: Int
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let usesList = dynamicTypeSize.isAccessibilitySize
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(content.months) { month in
                        WalkMonthSection(month: month, usesList: usesList, estimates: content.estimates.text)
                            .id(month.id)
                    }
                    footer
                }
                .padding(.vertical, 16)
                .animation(.easeInOut(duration: 0.25), value: usesList)
            }
            .defaultScrollAnchor(.bottom)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let line = content.statusLine { YourWalksStatusLine(text: line) }
            }
            .onChange(of: scrollToCurrentMonth) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(Self.footerID, anchor: .bottom)
                }
            }
        }
    }

    private static let footerID = "yourWalks.footer"

    /// The sheet's footer (DS5), and the recording line (DS8.2).
    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(content.footer.text)
            if content.isRecording {
                Text(AppCopy.YourWalks.todayPending.copy.text)
            }
        }
        .font(.footnote)
        .foregroundStyle(Color.textMuted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .id(Self.footerID)
    }
}

/// One month: header, grid or list, and the estimate line (DS5).
private struct WalkMonthSection: View {
    let month: WalkMonth
    let usesList: Bool
    /// The estimate line in the active region's voice (#251 PR D).
    let estimates: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
                .padding(.horizontal, 16)
            Group {
                if usesList {
                    WalkDayList(days: month.openedDays)
                } else {
                    WalkMonthGrid(month: month)
                }
            }
            .transition(.opacity)
            if month.hasEstimate {
                Text(estimates)
                    .font(.footnote)
                    .foregroundStyle(Color.textMuted)
                    .padding(.horizontal, 16)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(month.title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            let parts = month.summaryParts
            let modeLines = month.modeLines
            if !modeLines.isEmpty {
                // A month with a drive (#251 DS3.4): the day's two lines.
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(modeLines, id: \.self) { Text($0) }
                }
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Color.textMuted)
                .accessibilityElement(children: .combine)
            } else if !parts.isEmpty {
                Text(parts.joined(separator: AppCopy.walksSeparator))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Color.textMuted)
                    .accessibilityLabel(parts.joined(separator: ", "))
            }
        }
    }
}

/// The seven-column grid: weekday initials (hidden from VoiceOver), then a
/// cell per day, at least 44 pt tall, numbers capped at `.xxxLarge` (DS3).
private struct WalkMonthGrid: View {
    let month: WalkMonth
    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(Array(Self.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption)
                        .foregroundStyle(Color.textMuted)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            LazyVGrid(columns: Self.columns, spacing: 0) {
                ForEach(0 ..< month.leadingBlanks, id: \.self) { _ in
                    Color.clear
                        .frame(minHeight: 44)
                        .accessibilityHidden(true)
                }
                ForEach(month.days) { day in
                    WalkDayCell(day: day)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// The very short weekday names from the layout calendar, starting on
    /// its first weekday.
    private static var weekdaySymbols: [String] {
        let calendar = Calendar.current // symbols and first weekday only: no zone needed
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }
}

/// A day: its number (`.body`, monospaced; `.primary` when walked or today,
/// `textMuted` otherwise; today bold, never green, DS1) over a 6 pt `walked`
/// dot when a block was walked (E3). A walked day is one button into its
/// map; any other day reads its date only and is not a button (DS8.5).
///
/// In Los Angeles County (#251 DS3.4) the dot takes the region's blue, a
/// driven day gets a short `driven` gold dash (the line's shape), and a day
/// with both shows the dot then the dash; a driven day opens like a walked
/// one. A day with neither keeps the empty slot, so numbers never move.
private struct WalkDayCell: View {
    let day: WalkCalendarDay
    @ScaledMetric(relativeTo: .body) private var dotGap: CGFloat = 4

    /// The dash: 10 x 3 pt, a short piece of the 3pt line.
    static let dashSize = CGSize(width: 10, height: 3)

    var body: some View {
        if day.opensDay {
            NavigationLink(value: day.key) { label }
                .buttonStyle(.plain)
                .accessibilityLabel(day.accessibilityLabel)
                .accessibilityIdentifier("yourWalks.day.\(day.key.value)")
        } else {
            label
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(day.accessibilityLabel)
        }
    }

    private var label: some View {
        VStack(spacing: dotGap) {
            Text(String(day.number))
                .font(.body)
                .fontWeight(day.isToday ? .bold : .regular)
                .monospacedDigit()
                .foregroundStyle(day.opensDay || day.isToday ? Color.primary : Color.textMuted)
            HStack(spacing: 2) {
                Circle()
                    .fill(day.palette.walkedColor)
                    .frame(width: 6, height: 6)
                    .opacity(day.isWalked ? 1 : 0)
                if day.isDriven {
                    Capsule()
                        .fill(Color.driven)
                        .frame(width: Self.dashSize.width, height: Self.dashSize.height)
                        .accessibilityIdentifier("yourWalks.drivenDash")
                }
            }
            .frame(height: 6)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}

/// The accessibility-size list (DS3): each walked day as date over counts,
/// the stacked `YourBlocksRow` idiom, one button per day.
private struct WalkDayList: View {
    let days: [WalkCalendarDay]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(days) { day in
                NavigationLink(value: day.key) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppCopy.walkDayDate(day.key).text)
                            .font(.body)
                            .fontWeight(day.isToday ? .bold : .regular)
                            .foregroundStyle(.primary)
                        ForEach(Self.lines(day), id: \.self) { line in
                            Text(line)
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(Color.textMuted)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(day.accessibilityLabel)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("yourWalks.day.\(day.key.value)")
            }
        }
    }

    /// The day's counts: "14 blocks, 9 new · 1.4 miles", or with a drive
    /// (#251 DS3.4) one line per mode, "14 blocks walked, 1.4 miles" and
    /// "212 blocks driven, 18 miles".
    static func lines(_ day: WalkCalendarDay) -> [String] {
        guard day.isDriven else { return day.summary.map { [counts($0)] } ?? [] }
        var lines: [String] = []
        if let walked = day.summary, walked.isWalked { lines.append(AppCopy.walkDayModeLine(walked, mode: .walking)) }
        if let driven = day.driven { lines.append(AppCopy.walkDayModeLine(driven, mode: .driving)) }
        return lines
    }

    /// "14 blocks, 9 new · 1.4 miles".
    static func counts(_ summary: WalkedDaySummary) -> String {
        var blocks = AppCopy.walkDayBlocks(summary.walkedIDs.count).text
        if summary.newCount > 0 { blocks += ", " + AppCopy.walkDayNew(summary.newCount).text }
        return blocks + AppCopy.walksSeparator + AppCopy.walkDayDistance(meters: summary.meters).text
    }
}
