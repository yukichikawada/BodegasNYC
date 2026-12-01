import Foundation

/// Rewind's day range and card (#220): one position per calendar walk day
/// from the first day in the history through today, the counts and text for
/// each, and the ruler's ticks. Pure; built on the main actor from the
/// history already read, so `init` is O(1) and the ticks are computed on
/// demand. The blocks drawn for a day come from `WalkRewindPrefix`, off the
/// main actor.
nonisolated struct WalkRewind: Sendable, Equatable {
    let history: WalkedHistory
    /// The first day with a row.
    let first: WalkedDayKey
    /// Today, or a later row's day after a clock change (as `WalkProgress`
    /// extends its series): the last position, which reads "Today".
    let last: WalkedDayKey

    /// `nil` without a walked day (eng E3: no history, no Rewind).
    init?(history: WalkedHistory, today: WalkedDayKey) {
        guard let firstRow = history.days.first?.day, let lastRow = history.days.last?.day,
              !history.walkedDays.isEmpty else { return nil }
        self.history = history
        first = firstRow
        last = max(today, lastRow)
    }

    /// Rewind is offered only when its first day is before today (design
    /// DS4.9), so the card is never a dead end.
    var isAvailable: Bool { first < last }

    var today: WalkedDayKey { last }
    var version: Int { history.version }
    var count: Int { last.dayNumber - first.dayNumber + 1 }

    /// The day at `index`, clamped to the range.
    func day(at index: Int) -> WalkedDayKey {
        first.advancedNumerically(by: min(max(index, 0), count - 1))
    }

    /// `day`'s position, or `nil` outside the range.
    func index(of day: WalkedDayKey) -> Int? {
        let offset = day.dayNumber - first.dayNumber
        return offset >= 0 && offset < count ? offset : nil
    }

    func clamped(_ day: WalkedDayKey) -> WalkedDayKey {
        min(max(day, first), last)
    }

    /// Blocks walked citywide by the end of `day`: on today the live total
    /// when there is one (eng E6, Your Blocks' count), otherwise the last
    /// cumulative count at or before `day`, zero before the first row.
    func blockCount(through day: WalkedDayKey, liveTotal: Int?) -> Int {
        if day == today, let liveTotal { return liveTotal }
        let points = history.cumulative
        var low = 0
        var high = points.count
        while low < high {
            let middle = (low + high) / 2
            if points[middle].day <= day { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? 0 : points[low - 1].count
    }

    /// The blocks first walked on `day`.
    func newCount(on day: WalkedDayKey) -> Int {
        history.summary(for: day)?.newCount ?? 0
    }

    /// The card's two lines and the ruler's VoiceOver value for `day`.
    func card(for day: WalkedDayKey, liveTotal: Int?) -> WalkRewindCard {
        let count = blockCount(through: day, liveTotal: liveTotal)
        let new = newCount(on: day)
        let isEstimate = history.isEstimate(day)
        return WalkRewindCard(
            dateLine: AppCopy.rewindDateLine(day, today: today).text,
            countLine: AppCopy.rewindCountLine(count: count, new: new, isEstimate: isEstimate).text,
            spokenValue: AppCopy.rewindSpokenValue(day, today: today, count: count, new: new, isEstimate: isEstimate)
                .text
        )
    }

    /// One tick per day, first to last (design DS4.6, DS4.7).
    var ticks: [WalkRewindTick] {
        var ticks: [WalkRewindTick] = []
        ticks.reserveCapacity(count)
        var row = history.days.startIndex
        for index in 0 ..< count {
            let day = first.advancedNumerically(by: index)
            while row < history.days.endIndex, history.days[row].day < day { row += 1 }
            let isWalked = row < history.days.endIndex && history.days[row].day == day && history.days[row].isWalked
            let label = Self.candidate(day, index: index, count: count)
            ticks.append(WalkRewindTick(day: day, isWalked: isWalked, label: label))
        }
        return Self.droppingCrowdedLabels(ticks)
    }

    /// "Today" on the last tick; the month on the 1st (the year on January
    /// 1st) and on the first tick; the day number on the 8th, 15th and 22nd.
    private static func candidate(_ day: WalkedDayKey, index: Int, count: Int) -> WalkRewindTick.Label? {
        if index == count - 1 { return .today }
        if day.day == 1 { return day.month == 1 ? .year : .month }
        if index == 0 { return .month }
        return [8, 15, 22].contains(day.day) ? .dayNumber : nil
    }

    /// A label within two ticks of a higher-ranked one is dropped (Today >
    /// month > number), judged highest rank first against the labels kept,
    /// so a dropped label never pushes out another. Two month labels that
    /// close can only be the first tick's and a 1st's: the 1st keeps its
    /// label, the first tick's goes.
    private static func droppingCrowdedLabels(_ ticks: [WalkRewindTick]) -> [WalkRewindTick] {
        let order = ticks.indices.filter { ticks[$0].label != nil }.sorted { lhs, rhs in
            let left = ticks[lhs].label?.rank ?? 0
            let right = ticks[rhs].label?.rank ?? 0
            if left != right { return left > right }
            // The first tick yields to a 1st of the same rank.
            if (lhs == 0) != (rhs == 0) { return rhs == 0 }
            return lhs < rhs
        }
        var kept: [Int] = []
        var result = ticks
        for index in order {
            if kept.contains(where: { abs($0 - index) <= 2 }) {
                result[index] = WalkRewindTick(day: ticks[index].day, isWalked: ticks[index].isWalked, label: nil)
            } else {
                kept.append(index)
            }
        }
        return result
    }

    static func == (lhs: WalkRewind, rhs: WalkRewind) -> Bool {
        lhs.version == rhs.version && lhs.first == rhs.first && lhs.last == rhs.last
    }
}

/// One day on the ruler.
nonisolated struct WalkRewindTick: Sendable, Equatable {
    nonisolated enum Label: Sendable, Equatable {
        case today
        /// The month's abbreviation ("Nov").
        case month
        /// The year, on January 1st ("2026").
        case year
        /// The day of the month ("8").
        case dayNumber

        var rank: Int {
            switch self {
            case .today: 3
            case .month, .year: 2
            case .dayNumber: 1
            }
        }
    }

    let day: WalkedDayKey
    /// A block was walked that day: the tall tick and the dot.
    let isWalked: Bool
    let label: Label?

    /// The label as shown (`AppCopy.rewindTickLabel`).
    var labelText: String? { label.map { AppCopy.rewindTickLabel($0, day: day).text } }
}

/// What the Rewind card shows for a day (design DS3, DS4.3, DS4.11).
nonisolated struct WalkRewindCard: Sendable, Equatable {
    /// "Fri, Nov 20"; "Today, Nov 30".
    let dateLine: String
    /// "1,204 blocks · 9 new · estimate".
    let countLine: String
    /// The ruler's adjustable value.
    let spokenValue: String
}

/// What Rewind draws for a day (design DS1): the blocks walked before it
/// (`base`, with its spatial index) and the blocks first walked on it
/// (`new`), which together are the blocks walked by its end.
nonisolated struct WalkRewindLayer: Sendable, Equatable {
    let day: WalkedDayKey
    let base: WalkedRunIndex
    let new: [WalkedRun]

    static func empty(_ day: WalkedDayKey) -> WalkRewindLayer {
        WalkRewindLayer(day: day, base: .empty, new: [])
    }
}

/// Every walked block in the order it was first walked (eng E1), built once
/// per history version: the blocks walked through day D are a prefix, and
/// D's new blocks are D's own slice, so a day change never unions sets.
/// 4 bytes per block plus two integers per walked day.
nonisolated struct WalkRewindPrefix: Sendable {
    let version: Int
    /// Ascending by first-walked day; by ID within a day.
    private let ids: [UInt32]
    /// The day numbers of the rows with new blocks, ascending.
    private let dayNumbers: [Int]
    /// `ids`' end after each of those rows.
    private let ends: [Int]

    init(history: WalkedHistory) {
        var ids: [UInt32] = []
        var dayNumbers: [Int] = []
        var ends: [Int] = []
        ids.reserveCapacity(history.cumulative.last?.count ?? 0)
        for summary in history.days where !summary.newIDs.isEmpty {
            ids.append(contentsOf: summary.newIDs.sorted())
            dayNumbers.append(summary.day.dayNumber)
            ends.append(ids.count)
        }
        version = history.version
        self.ids = ids
        self.dayNumbers = dayNumbers
        self.ends = ends
    }

    /// The blocks walked before `day` and those first walked on it.
    func slices(through day: WalkedDayKey) -> (base: ArraySlice<UInt32>, new: ArraySlice<UInt32>) {
        let number = day.dayNumber
        var low = 0
        var high = dayNumbers.count
        while low < high {
            let middle = (low + high) / 2
            if dayNumbers[middle] <= number { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return (ids[0 ..< 0], ids[0 ..< 0]) }
        let end = ends[low - 1]
        guard dayNumbers[low - 1] == number else { return (ids[0 ..< end], ids[end ..< end]) }
        let start = low > 1 ? ends[low - 2] : 0
        return (ids[0 ..< start], ids[start ..< end])
    }

    /// Every block walked by the end of `day`.
    func walkedIDs(through day: WalkedDayKey) -> Set<UInt32> {
        let slices = slices(through: day)
        return Set(slices.base).union(slices.new)
    }

    /// The layer for `day`. With `liveIDs` (today, design DS1, eng E6) the
    /// drawn set is exactly the live one: `new` is the day's new blocks
    /// among them and `base` the rest, totals without a day row included.
    func layer(through day: WalkedDayKey, liveIDs: Set<UInt32>?, grid: StreetGrid) -> WalkRewindLayer {
        let slices = slices(through: day)
        var new = Set(slices.new)
        let base: Set<UInt32>
        if let liveIDs {
            new.formIntersection(liveIDs)
            base = liveIDs.subtracting(new)
        } else {
            base = Set(slices.base)
        }
        return WalkRewindLayer(
            day: day,
            base: WalkedRunIndex(runs: WalkedOverlay.runs(walkedIDs: base, grid: grid)),
            new: WalkedOverlay.runs(walkedIDs: new, grid: grid)
        )
    }
}
