import Foundation

/// What one share sends (#177 eng PR 1, E6, E7): a range of walk days and
/// what was walked in it. The form's preview, the picture and the share
/// text are all made from one of these, frozen when the picture is made
/// (design review, "History changes while open"), so what is approved is
/// what is sent. PR 2's link is made from the same value.
nonisolated struct SharedWalk: Sendable, Equatable {
    let firstDay: WalkedDayKey
    let lastDay: WalkedDayKey
    /// The union of the days' walked blocks (`physicalid`s).
    let blockIDs: Set<UInt32>
    /// The distance of the days in range that have a walked block (E6),
    /// rounded once to the nearest whole metre.
    let meters: Int
    /// The sum of the days' new blocks.
    let newCount: Int
    /// Some day in range is an estimate (`WalkedHistory.isEstimate`, E7).
    let isEstimate: Bool
    /// The region walked (#249): the block ids are its street file's, and
    /// its days are keyed in its zone. A link carries it from version 2.
    var regionID: Int = RegionCatalog.legacyRegionID
    /// The one area every block is in, when there is one (#251 PR C): a
    /// walk in Lancaster is named "Lancaster", one elsewhere in the county
    /// or across both "Los Angeles County". Worked out from the street file
    /// (`placed(on:)`), never carried in a link.
    var areaCode: UInt8?

    var blockCount: Int { blockIDs.count }

    /// This walk with `areaCode` read from `grid`: the area of its blocks
    /// when they share one, else none. Ids the file does not know are
    /// skipped, as the drawing skips them.
    func placed(on grid: StreetGrid) -> SharedWalk {
        var placed = self
        placed.areaCode = grid.sharedAreaCode(of: blockIDs)
        return placed
    }
}

nonisolated extension StreetGrid {
    /// The one area code every known block of `ids` has, else `nil` (none
    /// known, or two areas). Ids the file does not know are skipped.
    func sharedAreaCode(of ids: Set<UInt32>) -> UInt8? {
        var codes = Set<UInt8>()
        for id in ids {
            guard let index = index(ofPhysicalID: id) else { continue }
            codes.insert(areaCode(for: index))
            if codes.count > 1 { return nil }
        }
        return codes.first
    }
}

nonisolated extension Region {
    /// The place a walk is named by (#251 PR C): the listed area all its
    /// blocks are in ("Lancaster"), else the region ("Los Angeles County").
    func walkPlaceName(areaCode: UInt8?) -> String {
        guard let areaCode, let area = area(code: areaCode), area.isListed else { return name }
        return area.name
    }
}

/// How a recap names its month outside New York City (#251 PR C): by the
/// area walked that month, as a shared walk is named. `grid` is the
/// region's file when it is already parsed; without it the region's name.
nonisolated struct RecapPlace: Sendable {
    let region: Region
    let grid: StreetGrid?

    func name(for blockIDs: Set<UInt32>) -> String {
        region.walkPlaceName(areaCode: grid?.sharedAreaCode(of: blockIDs))
    }
}

nonisolated extension WalkedHistory {
    /// The walk between `first` and `last`, both included, from the history
    /// already in memory (no SwiftData read). Days with no row add nothing;
    /// a day with no walked block adds no metres (E6: a day's distance
    /// includes walking that matched no block). `first` after `last` is the
    /// empty range.
    func shareSummary(
        from first: WalkedDayKey,
        to last: WalkedDayKey,
        regionID: Int = RegionCatalog.legacyRegionID
    ) -> SharedWalk {
        var ids: Set<UInt32> = []
        var meters = 0.0
        var newCount = 0
        if first <= last {
            for summary in days where summary.day >= first && summary.day <= last {
                ids.formUnion(summary.walkedIDs)
                newCount += summary.newCount
                if summary.isWalked { meters += summary.meters }
            }
        }
        return SharedWalk(
            firstDay: first,
            lastDay: last,
            blockIDs: ids,
            meters: Int(meters.rounded()),
            newCount: newCount,
            // Days up to `estimatedThroughDay` are estimates, so the range
            // holds one exactly when its first day is one.
            isEstimate: first <= last && isEstimate(first),
            regionID: regionID
        )
    }
}

nonisolated extension WalkedDayKey {
    /// The key for the calendar date `date` shows in `timeZone`, whatever its
    /// hour: a date picker's value, which carries the time of day it was
    /// seeded with, not a walk's 4 a.m. boundary.
    init(calendarDate date: Date, in timeZone: TimeZone) {
        let parts = Self.calendar(in: timeZone).dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0)
    }
}
