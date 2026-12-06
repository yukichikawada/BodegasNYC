import Foundation

/// One day cell of the calendar (#170 design DS1, DS3, DS8.1, DS8.5).
struct WalkCalendarDay: Equatable, Identifiable {
    let key: WalkedDayKey
    /// `nil` on a day with no row; a row with no walked block is no dot.
    let summary: WalkedDaySummary?
    let isToday: Bool
    let isEstimate: Bool
    /// The day's driving (#251 DS3.4); `nil` on a day with no drive.
    var driven: WalkedDaySummary?
    /// The dot's colours: the region walked's (#251 DS1).
    var palette: RegionPalette = .newYork

    var id: Int { key.value }
    var number: Int { key.day }
    /// A dot (eng E3).
    var isWalked: Bool { summary?.isWalked == true }
    /// A gold dash after the dot (#251 DS3.4).
    var isDriven: Bool { driven?.isWalked == true }
    /// A button into the day: walked or driven (DS3.4).
    var opensDay: Bool { isWalked || isDriven }

    var accessibilityLabel: String {
        if isDriven {
            return AppCopy.walkDayModesLabel(
                day: key,
                walked: summary,
                driven: driven,
                isToday: isToday,
                isEstimate: isEstimate
            ).text
        }
        guard let summary, summary.isWalked else {
            return AppCopy.walkPlainDayLabel(key, isToday: isToday).text
        }
        return AppCopy.walkDayLabel(summary, isToday: isToday, isEstimate: isEstimate).text
    }
}

/// One month of the vertical scroll (DS2): its header, its summary in
/// walked days and new blocks, and its grid, with leading blanks for the
/// weekday the month starts on.
struct WalkMonth: Equatable, Identifiable {
    /// The first of the month.
    let first: WalkedDayKey
    let leadingBlanks: Int
    let days: [WalkCalendarDay]

    var id: Int { first.value }
    var title: String { AppCopy.walkMonthTitle(first).text }
    /// Grid rows: 4 to 6, depending on the length and the first weekday.
    var rowCount: Int { (leadingBlanks + days.count + 6) / 7 }
    var walkedDays: [WalkCalendarDay] { days.filter(\.isWalked) }
    /// The days the accessibility-size list shows: walked or driven.
    var openedDays: [WalkCalendarDay] { days.filter(\.opensDay) }
    var walkedDayCount: Int { walkedDays.count }
    var newBlockCount: Int { walkedDays.reduce(0) { $0 + ($1.summary?.newCount ?? 0) } }
    /// "Some days are estimates." goes under this month (DS5, #180 DS5).
    var hasEstimate: Bool { walkedDays.contains(where: \.isEstimate) }
    /// "8 days", "24 new blocks"; none for a month without walks.
    var summaryParts: [String] {
        guard walkedDayCount > 0 else { return [] }
        return [AppCopy.walkMonthDays(walkedDayCount).text, AppCopy.walkMonthNewBlocks(newBlockCount).text]
    }

    /// A month with a drive (#251 DS3.4) reads the day's two lines for the
    /// month instead: "14 blocks walked, 1.4 miles" and "212 blocks driven,
    /// 18 miles", each the month's distinct blocks and its miles; a mode
    /// with no day is left out. Empty for a month without a drive, which
    /// keeps `summaryParts`.
    var modeLines: [String] {
        guard days.contains(where: \.isDriven) else { return [] }
        var lines: [String] = []
        for mode in [TravelMode.walking, .driving] {
            let summaries = days.compactMap { mode == .walking ? $0.summary : $0.driven }.filter(\.isWalked)
            guard !summaries.isEmpty else { continue }
            let month = WalkedDaySummary(
                day: first,
                walkedIDs: summaries.reduce(into: Set<UInt32>()) { $0.formUnion($1.walkedIDs) },
                newCount: 0,
                meters: summaries.reduce(0) { $0 + $1.meters }
            )
            lines.append(AppCopy.walkDayModeLine(month, mode: mode))
        }
        return lines
    }

    /// The months from `start`'s through `end`'s, in order. `layout` places
    /// the weekdays (`Calendar.current` in New York time, eng A7); the days
    /// themselves are always New York walk days.
    static func months(
        from start: WalkedDayKey,
        through end: WalkedDayKey,
        history: WalkedHistory?,
        today: WalkedDayKey,
        layout: Calendar,
        drivenHistory: WalkedHistory? = nil,
        dayPalettes: [WalkedDayKey: RegionPalette] = [:]
    ) -> [WalkMonth] {
        var months: [WalkMonth] = []
        var first = WalkedDayKey(year: start.year, month: start.month, day: 1)
        let last = WalkedDayKey(year: end.year, month: end.month, day: 1)
        while first <= last {
            months.append(month(
                first,
                history: history,
                today: today,
                layout: layout,
                drivenHistory: drivenHistory,
                dayPalettes: dayPalettes
            ))
            let next = first.month == 12 ? (first.year + 1, 1) : (first.year, first.month + 1)
            first = WalkedDayKey(year: next.0, month: next.1, day: 1)
        }
        return months
    }

    static func month(
        _ first: WalkedDayKey,
        history: WalkedHistory?,
        today: WalkedDayKey,
        layout: Calendar,
        drivenHistory: WalkedHistory? = nil,
        dayPalettes: [WalkedDayKey: RegionPalette] = [:]
    ) -> WalkMonth {
        let noon = first.noon(in: layout.timeZone)
        let count = layout.range(of: .day, in: .month, for: noon)?.count ?? 30
        let weekday = layout.component(.weekday, from: noon)
        let blanks = (weekday - layout.firstWeekday + 7) % 7
        let days = (1 ... count).map { number in
            let key = WalkedDayKey(year: first.year, month: first.month, day: number)
            let summary = history?.summary(for: key)
            return WalkCalendarDay(
                key: key,
                summary: summary,
                isToday: key == today,
                isEstimate: summary?.isWalked == true && history?.isEstimate(key) == true,
                driven: drivenHistory?.summary(for: key),
                palette: dayPalettes[key] ?? .newYork
            )
        }
        return WalkMonth(first: first, leadingBlanks: blanks, days: days)
    }
}

/// What the Your Walks sheet shows (#170 PR 1, design DS2, DS5, DS8.2), as a
/// pure function of the view model's state, so the precedence is
/// unit-tested without a view.
struct YourWalksContent: Equatable {
    /// DS8.2, in the Your Blocks order: failure > loading > empty.
    enum Phase: Equatable {
        /// The street data did not load: Your Blocks' line, no grid.
        case streetMapUnavailable
        /// The day rows could not be read (eng A6): one line, no grid.
        case historyFailed
        /// No fix stored: no grid, the no-streets copy.
        case noHistory
        /// The first read is running: this month's grid, numbers muted, no
        /// dots, "Finding your walks…" under the title from 0 s.
        case loading
        /// History, but no day with a walked block: grid without dots and
        /// "No blocks counted yet." under the title.
        case noWalkedDay
        case ready
    }

    var phase: Phase
    /// First walked month (or this one) through this month, oldest first.
    var months: [WalkMonth]
    var isRecording: Bool
    var isRecordingOff: Bool
    var pausedProblem: RecorderProblem?
    /// The walked days, so an open day closes when Clear History empties it
    /// (DS8.3).
    var walkedDays: Set<WalkedDayKey>
    /// The active region's voice (#251 PR D): the loading line, the
    /// footer, the failure lines and the estimate line read it.
    var voice: RegionVoice = .newYork

    var showsGrid: Bool { Self.showsGrid(phase) }

    static func showsGrid(_ phase: Phase) -> Bool {
        switch phase {
        case .loading, .noWalkedDay, .ready: true
        case .streetMapUnavailable, .historyFailed, .noHistory: false
        }
    }

    /// The one line under the title (DS8.2), if any.
    var statusLine: String? {
        switch phase {
        // In the region's voice (#252 eng item 3): "Finding your walks…" in
        // New York City, "Finding walks and drives…" where it drives.
        case .loading:
            AppCopy.voiced(AppCopy.YourWalks.findingWalks.copy, .findingDays, in: voice).text + "\u{2026}"
        case .noWalkedDay: AppCopy.YourWalks.noBlocksYet.copy.text
        default: nil
        }
    }

    /// The sheet's footer (DS5): in Los Angeles County miles count driving
    /// too, freeways included (#251 PR D).
    var footer: CopyString { AppCopy.voiced(AppCopy.YourWalks.footer.copy, .calendarFooter, in: voice) }

    /// Under a month with estimated days (DS5).
    var estimates: CopyString { AppCopy.voiced(AppCopy.YourWalks.estimates.copy, .estimates, in: voice) }

    /// The no-grid failure line (DS8.2), or `nil` for the other phases.
    var failureLine: CopyString? {
        switch phase {
        case .streetMapUnavailable: AppCopy.yourBlocksLine(.streetMapUnavailable, in: voice)
        case .historyFailed: AppCopy.voiced(AppCopy.YourWalks.historyFailed.copy, .historyFailed, in: voice)
        default: nil
        }
    }

    var showsPausedSettingsRow: Bool { pausedProblem?.opensSettings == true }

    init(
        countState: StreetsWalkedViewModel.CountState,
        hasHistory: Bool,
        history: WalkedHistory?,
        historyFailed: Bool,
        isRecording: Bool,
        pausedProblem: RecorderProblem?,
        now: Date,
        layout: Calendar,
        drivenHistory: WalkedHistory? = nil,
        dayPalettes: [WalkedDayKey: RegionPalette] = [:]
    ) {
        let phase = Self.phase(
            countState: countState,
            hasHistory: hasHistory,
            history: history,
            historyFailed: historyFailed,
            drivenHistory: drivenHistory
        )
        self.phase = phase
        // Today in the layout's zone: the active region's (#249 A13).
        let today = WalkedDayKey(date: now, in: layout.timeZone)
        let walked = history?.walkedDays ?? []
        let driven = drivenHistory?.walkedDays ?? []
        // A driven day opens like a walked one (#251 DS3.4), so it closes on
        // a Clear History as a walked day does.
        walkedDays = Set(walked.map(\.day)).union(driven.map(\.day))
        let firstOpened = [walked.first?.day, driven.first?.day].compactMap { $0 }.min()
        let start = switch phase {
        case .ready: firstOpened ?? today
        case .noWalkedDay: history?.days.first?.day ?? today
        default: today
        }
        // Through the last day with a row when it is after today: a calendar
        // of every region (#249 DS2) can hold a day keyed in another zone
        // that is already tomorrow here (a New York walk at 5 a.m. Eastern
        // is still yesterday's 2 a.m. in Lancaster), and it must show.
        let end = max(today, history?.days.last?.day ?? today, drivenHistory?.days.last?.day ?? today)
        months = Self.showsGrid(phase)
            ? WalkMonth.months(
                from: min(start, today),
                through: end,
                history: history,
                today: today,
                layout: layout,
                drivenHistory: drivenHistory,
                dayPalettes: dayPalettes
            )
            : []
        self.isRecording = isRecording
        isRecordingOff = !isRecording && pausedProblem == nil
        self.pausedProblem = pausedProblem
    }

    static func phase(
        countState: StreetsWalkedViewModel.CountState,
        hasHistory: Bool,
        history: WalkedHistory?,
        historyFailed: Bool,
        drivenHistory: WalkedHistory? = nil
    ) -> Phase {
        if countState == .unavailable { return .streetMapUnavailable }
        if history == nil, historyFailed { return .historyFailed }
        guard hasHistory else { return .noHistory }
        guard let history else { return .loading }
        // A drive is a day with blocks too (#251 DS3.4).
        let drove = drivenHistory?.days.contains(where: \.isWalked) == true
        return history.days.contains(where: \.isWalked) || drove ? .ready : .noWalkedDay
    }

    /// The months the grid draws for `layout`, as `Calendar.current` with
    /// the active region's zone (eng A7, #249 A13): "today" is that zone's
    /// walk day. Nonisolated so `WalkProgress` can take its first weekday
    /// as a default (#188 eng E5), which no zone changes.
    nonisolated static func layoutCalendar(in zone: TimeZone) -> Calendar {
        var calendar = Calendar.current
        calendar.timeZone = zone
        return calendar
    }

    /// `Calendar.current`'s first weekday, for `WalkProgress`.
    nonisolated static var layoutFirstWeekday: Int { Calendar.current.firstWeekday }
}
