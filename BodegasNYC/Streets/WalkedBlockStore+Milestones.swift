import Foundation
import SwiftData

// What finding milestones reads from a store (#280).
nonisolated extension WalkedBlockStore {
    /// How often this process has derived this region's days anew: its
    /// rebuilds (of some days too) and day-row backfills.
    var dayDerivations: Int { rebuildCount + backfillCount }

    /// Every mode's day rows: the ones held for Your Walks, or read now and
    /// not kept; `nil` while they are behind `dayIndexVersion`.
    func dayRows() throws -> [TravelMode: WalkedDayRows]? {
        if isDayIndexCurrent == true, let days { return days }
        return try loadDays()
    }

    /// Each walk day's street metres, read once (one small row a day, not
    /// the day blocks) and kept current from each pass as the rows are.
    /// Empty while the region has no match state or its day rows are behind.
    func walkedDayMeters() throws -> [WalkedDayKey: Double] {
        if let days, isDayIndexCurrent == true { return days[.walking]?.meters ?? [:] }
        if let dayMeters { return dayMeters }
        let context = Self.makeContext(container)
        guard let state = try fetchState(context), state.dayIndexVersion == Self.dayIndexVersion else { return [:] }
        let read = Dictionary(
            try fetchDays(context, mode: .walking).map { ($0.dayKey, $0.meters) }, uniquingKeysWith: +
        )
        dayMeters = read
        return read
    }

    /// Mirrors a saved pass's walking day rows in `dayMeters`, as
    /// `didSave(_:estimatedThroughDay:)` does in `days`.
    func mirrorDayMeters(_ write: DayWrite?) {
        switch write {
        case .replaced(let all): dayMeters = all.mapValues(\.meters)
        case .merged(let delta):
            for (day, change) in delta where dayMeters != nil { dayMeters?[day, default: 0] += change.meters }
        case let .replacedDays(scope, rows):
            for day in scope { dayMeters?[day] = nil }
            for (day, change) in rows where dayMeters != nil { dayMeters?[day] = change.meters }
        case nil: break
        }
    }

    /// The regions with a saved mask of either mode, legacy rows included
    /// (the first pass has not moved them yet).
    static func regionsWithMasks(in container: ModelContainer) throws -> Set<Int> {
        let context = makeContext(container)
        var regions = Set<Int>()
        var query = FetchDescriptor<RegionBlock>()
        query.fetchLimit = 1
        while let row = try context.fetch(query).first {
            regions.insert(row.region)
            let known = Array(regions)
            query.predicate = #Predicate { !known.contains($0.region) }
        }
        var legacy = FetchDescriptor<WalkedBlock>()
        legacy.fetchLimit = 1
        if try context.fetchCount(legacy) > 0 { regions.insert(RegionCatalog.legacyRegionID) }
        return regions
    }
}
