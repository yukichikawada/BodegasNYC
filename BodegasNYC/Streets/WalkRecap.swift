import Foundation

/// A calendar month of walk days (#221). Months follow the walk days, so a
/// walk at 2 a.m. on November 1st belongs to October (`WalkedDayKey`'s 4 a.m.
/// New York boundary), and the month's instants run from 4 a.m. on its 1st
/// to 4 a.m. on the next month's 1st.
nonisolated struct RecapMonth: Hashable, Comparable, Sendable, CustomStringConvertible {
    let year: Int
    let month: Int

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    /// The month `day` falls in.
    init(_ day: WalkedDayKey) {
        self.init(year: day.year, month: day.month)
    }

    var first: WalkedDayKey { WalkedDayKey(year: year, month: month, day: 1) }
    var next: RecapMonth {
        month == 12 ? RecapMonth(year: year + 1, month: 1) : RecapMonth(year: year, month: month + 1)
    }

    var previous: RecapMonth {
        month == 1 ? RecapMonth(year: year - 1, month: 12) : RecapMonth(year: year, month: month - 1)
    }

    /// Its length in days.
    var dayCount: Int { next.first.dayNumber - first.dayNumber }
    var last: WalkedDayKey { first.advancedNumerically(by: dayCount - 1) }

    /// 4 a.m. on the 1st to 4 a.m. on the next month's 1st, in `timeZone`
    /// (eng E6: the window a bodega's `created_at` is judged in).
    func interval(in timeZone: TimeZone) -> DateInterval {
        DateInterval(start: first.interval(in: timeZone).start, end: next.first.interval(in: timeZone).start)
    }

    /// `yyyy-MM`.
    var description: String { String(format: "%04d-%02d", year, month) }

    static func < (lhs: RecapMonth, rhs: RecapMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }
}

/// The Recap tab's months (#221 spec rules 1 to 4, design DS4, DS5): every
/// month with a walked day, oldest first, through the current month, which
/// is the month of the last walk day (today, or a later row's day after a
/// clock change, eng E4). Pure; built on the main actor from the history
/// Your Walks already holds.
nonisolated struct WalkRecap: Sendable, Equatable {
    let history: WalkedHistory
    /// The last walk day: the current month's last step.
    let today: WalkedDayKey
    /// Every month with a walked day, a month with no new block included
    /// (design D3, AC 2), oldest first.
    let months: [RecapMonth]
    /// The place outside New York City (#249 design DS4.4): the picture,
    /// the video and the spoken value name it with the month.
    var place: String?
    /// Names each month by the area walked in it (#251 PR C): "Lancaster"
    /// for a month walked only there, else the region; over `place`.
    var placeByArea: RecapPlace?

    /// `nil` without a walked day: the tab shows the history states.
    init?(history: WalkedHistory, today: WalkedDayKey) {
        let walked = history.walkedDays
        guard let lastRow = history.days.last?.day, !walked.isEmpty else { return nil }
        self.history = history
        self.today = max(today, lastRow)
        var months: [RecapMonth] = []
        for summary in walked {
            let month = RecapMonth(summary.day)
            if months.last != month { months.append(month) }
        }
        self.months = months
    }

    var currentMonth: RecapMonth { RecapMonth(today) }

    /// Where the tab opens (DS5): the most recent finished month with a new
    /// block, else the most recent month with a walked day.
    var openingMonth: RecapMonth {
        let finished = months.filter { $0 < currentMonth }
        return finished.last(where: { month($0).hasNewBlocks }) ?? months[months.count - 1]
    }

    /// `month` if it is listed, else where the tab opens.
    func listed(_ month: RecapMonth?) -> RecapMonth {
        guard let month, months.contains(month) else { return openingMonth }
        return month
    }

    func previous(of month: RecapMonth) -> RecapMonth? {
        months.last(where: { $0 < month })
    }

    func next(of month: RecapMonth) -> RecapMonth? {
        months.first(where: { $0 > month })
    }

    func month(_ month: RecapMonth) -> WalkRecapMonth {
        var recapMonth = WalkRecapMonth(month: month, history: history, today: today)
        recapMonth.place = placeByArea?.name(for: recapMonth.walkedIDs) ?? place
        return recapMonth
    }

    static func == (lhs: WalkRecap, rhs: WalkRecap) -> Bool {
        lhs.history.version == rhs.history.version && lhs.today == rhs.today && lhs.months == rhs.months
    }
}

/// One month's counts and steps (design DS4): N elapsed days give N + 1
/// steps, the start (before the month) and each day, walked or not, through
/// the month's last day, or today in the current month (eng E3). Counts come
/// from the day rows only, so the tab, the video and the totals agree (E4).
nonisolated struct WalkRecapMonth: Sendable, Equatable {
    let month: RecapMonth
    /// The current month reads "so far" and ends today.
    let isCurrent: Bool
    /// The month's last step: its last day, or today in the current month.
    let lastDay: WalkedDayKey
    /// The blocks first walked on each day, day 1 first (N entries).
    let newCounts: [Int]
    let daysWalked: Int
    /// The month is an estimate when its first walked day is (E4).
    let isEstimate: Bool
    /// Every block walked in the month, repeats included: what the picture
    /// frames (E2).
    let walkedIDs: Set<UInt32>
    /// `WalkRecap.place`.
    var place: String?

    init(month: RecapMonth, history: WalkedHistory, today: WalkedDayKey) {
        self.month = month
        isCurrent = month == RecapMonth(today)
        let lastDay = month == RecapMonth(today) ? max(today, month.first) : month.last
        self.lastDay = lastDay
        let days = history.days.filter { RecapMonth($0.day) == month && $0.day <= lastDay }
        var counts = Array(repeating: 0, count: lastDay.day)
        var walkedIDs: Set<UInt32> = []
        for summary in days {
            counts[summary.day.day - 1] = summary.newCount
            walkedIDs.formUnion(summary.walkedIDs)
        }
        newCounts = counts
        let walked = days.filter(\.isWalked)
        daysWalked = walked.count
        isEstimate = walked.first.map { history.isEstimate($0.day) } ?? false
        self.walkedIDs = walkedIDs
    }

    /// N, the days elapsed.
    var dayCount: Int { newCounts.count }
    var timeline: WalkRecapTimeline { WalkRecapTimeline(days: dayCount) }
    var newBlocks: Int { newCounts.reduce(0, +) }
    /// A month with walked days and no new block is a still (design D3):
    /// no play, no slider.
    var hasNewBlocks: Bool { newBlocks > 0 }

    /// The day at `stop`; `nil` at the start (stop 0).
    func day(at stop: Int) -> WalkedDayKey? {
        let stop = clamped(stop)
        return stop == 0 ? nil : WalkedDayKey(year: month.year, month: month.month, day: stop)
    }

    /// The month's new blocks through `stop` (0 at the start).
    func newBlocks(through stop: Int) -> Int {
        newCounts.prefix(clamped(stop)).reduce(0, +)
    }

    /// The blocks first walked on `stop`'s day (0 at the start).
    func newBlocks(on stop: Int) -> Int {
        let stop = clamped(stop)
        return stop == 0 ? 0 : newCounts[stop - 1]
    }

    func clamped(_ stop: Int) -> Int {
        min(max(stop, 0), dayCount)
    }

    /// What the month's text reads for `presentation`, with `bodegasAdded`
    /// of the owner's own bodegas (0 signed out, or when the fetch failed).
    func text(_ presentation: WalkRecapPresentation, bodegasAdded: Int) -> WalkRecapText {
        WalkRecapText(month: self, presentation: presentation, bodegasAdded: bodegasAdded)
    }
}

/// What the tab and a video frame show (design DS4): one step of the month,
/// or the totals, which are a presentation, not a step. The totals' map is
/// the last step's with every block plain (DS2, the hold).
nonisolated enum WalkRecapPresentation: Hashable, Sendable {
    case stop(Int)
    case totals
}

/// The month's play time and frames (design D5, amending eng E3): play
/// time is min(8, N + 1) seconds, each step the same share of it, then the
/// video holds the totals for 2 s. Frame f of the playing part shows step
/// `min(N, f * (N + 1) / (30 * playSeconds))`. The tab plays at the same
/// pace, from elapsed time (E9), and settles on the totals with no hold.
nonisolated struct WalkRecapTimeline: Sendable, Equatable {
    static let framesPerSecond = 30
    static let holdSeconds = 2
    static let maxPlaySeconds = 8

    /// N, the days elapsed.
    let days: Int

    var stopCount: Int { days + 1 }
    var playSeconds: Int { min(Self.maxPlaySeconds, days + 1) }
    var playFrames: Int { Self.framesPerSecond * playSeconds }
    /// The whole video: the playing frames, then the hold.
    var totalFrames: Int { playFrames + Self.framesPerSecond * Self.holdSeconds }

    /// The step frame `frame` of the playing part shows; the last step from
    /// the end of the playing part on.
    func stop(atFrame frame: Int) -> Int {
        guard frame < playFrames else { return days }
        return min(days, max(frame, 0) * stopCount / playFrames)
    }

    /// What video frame `frame` shows: a step while playing, the totals in
    /// the hold.
    func presentation(atFrame frame: Int) -> WalkRecapPresentation {
        frame < playFrames ? .stop(stop(atFrame: frame)) : .totals
    }

    /// The first playing frame that shows `stop`; `playFrames` past the last.
    func firstFrame(of stop: Int) -> Int {
        guard stop > 0 else { return 0 }
        guard stop <= days else { return playFrames }
        // The smallest f with f * (N + 1) / playFrames >= stop.
        return (stop * playFrames + stopCount - 1) / stopCount
    }

    /// The playing frame at `elapsed` from the start of play.
    static func frame(at elapsed: Duration) -> Int {
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) * 1e-18
        // A microsecond's slack, so waking exactly on a frame's instant
        // never reads the frame before it.
        return Int(((seconds + 1e-6) * Double(framesPerSecond)).rounded(.down))
    }

    /// When `frame` starts, from the start of play.
    static func time(ofFrame frame: Int) -> Duration {
        .seconds(Double(frame) / Double(framesPerSecond))
    }
}

/// The month's own lines for one presentation (design DS1, DS3, DS7, D7).
nonisolated struct WalkRecapText: Sendable, Equatable {
    let month: WalkRecapMonth
    let presentation: WalkRecapPresentation
    let bodegasAdded: Int

    /// The tab's title line: "Before October", "Oct 14", "312 new blocks".
    var title: String {
        switch presentation {
        case .stop(let stop):
            month.day(at: stop).map { AppCopy.recapDay($0).text } ?? AppCopy.recapBefore(month.month).text
        case .totals: AppCopy.walkMonthNewBlocks(month.newBlocks).text
        }
    }

    /// The tab's detail line: "0 new blocks", "212 new blocks · 9 that
    /// day", "22 days walked · 1 bodega added".
    var detail: String {
        switch presentation {
        case .stop(let stop):
            var parts = [AppCopy.walkMonthNewBlocks(month.newBlocks(through: stop)).text]
            if month.day(at: stop) != nil, month.newBlocks(on: stop) > 0 {
                parts.append(AppCopy.recapThatDay(month.newBlocks(on: stop)).text)
            }
            return parts.joined(separator: AppCopy.walksSeparator)
        case .totals:
            return totalsLine
        }
    }

    /// The frame's count line (DS1 line 1): the month's running new blocks.
    var bandCount: String {
        switch presentation {
        case .stop(let stop): AppCopy.walkMonthNewBlocks(month.newBlocks(through: stop)).text
        case .totals: AppCopy.walkMonthNewBlocks(month.newBlocks).text
        }
    }

    /// The frame's second line (DS1 line 2), the only line that changes
    /// kind: "Before October", "Oct 14 · 9 that day", the totals.
    var bandSecondLine: String {
        switch presentation {
        case .stop(let stop):
            guard let day = month.day(at: stop) else { return AppCopy.recapBefore(month.month).text }
            var parts = [AppCopy.recapDay(day).text]
            if month.newBlocks(on: stop) > 0 { parts.append(AppCopy.recapThatDay(month.newBlocks(on: stop)).text) }
            return parts.joined(separator: AppCopy.walksSeparator)
        case .totals:
            return totalsLine
        }
    }

    /// The frame's month (DS1 line 3): "October 2026"; the current month's
    /// dates, "Dec 1–9, 2026", never "so far": the video is watched later.
    var bandMonth: String {
        let dates = month.isCurrent
            ? AppCopy.sharedWalkDates(first: month.month.first, last: month.lastDay).text
            : AppCopy.walkMonthTitle(month.month.first).text
        return month.place.map { $0 + AppCopy.walksSeparator + dates } ?? dates // #249 DS4.4
    }

    /// The one adjustable element's value (DS7).
    var spokenValue: String {
        AppCopy.recapSpokenValue(self).text
    }

    /// "22 days walked · 1 bodega added", the bodega part left out at zero.
    var totalsLine: String {
        var parts = [AppCopy.recapDaysWalked(month.daysWalked).text]
        if bodegasAdded > 0 { parts.append(AppCopy.recapBodegasAdded(bodegasAdded).text) }
        return parts.joined(separator: AppCopy.walksSeparator)
    }
}
