import Foundation
import SwiftData

// Which regions a pass must match (#249 spec PR 2 items 5 and 6): a region's
// street file is loaded only when history holds a fix inside its bounds.
nonisolated extension WalkedBlockStore {
    /// Whether a pass must match `region` (spec PR 2 item 6), decided
    /// without its street file:
    ///
    /// - it has a match state (its rows need the stamp check, a backfill,
    ///   and every later fix);
    /// - an unmatched fix lies inside its bounds (`isMatched` is indexed).
    ///   A pass never flips a fix inside the bounds of a region it did not
    ///   match (`plan(for:withheld:)`), so a fix that arrives while the
    ///   region is not matched stays unmatched until it is;
    /// - with `scanningHistory`, it has no match state and a fix of any age
    ///   lies inside its bounds: history from before the region existed
    ///   (the retroactive pass, spec item 5), or from a build that matched
    ///   without it. `BlockMatchingActor` asks this once per region per
    ///   launch, because it scans the fixes (no coordinate index).
    static func hasWork(_ region: Region, scanningHistory: Bool, in container: ModelContainer) throws -> Bool {
        let context = makeContext(container)
        let id = region.id
        var stateQuery = FetchDescriptor<RegionMatchState>(predicate: #Predicate { $0.region == id })
        stateQuery.fetchLimit = 1
        if try context.fetchCount(stateQuery) > 0 { return true }
        if try hasFix(in: region.bounds, unmatchedOnly: true, context: context) { return true }
        return try scanningHistory && hasFix(in: region.bounds, unmatchedOnly: false, context: context)
    }

    /// Whether a fix (an unmatched one, with `unmatchedOnly`) lies inside
    /// `bounds`, edges included. Counted in the store, one row at most.
    static func hasFix(in bounds: RegionBounds, unmatchedOnly: Bool, context: ModelContext) throws -> Bool {
        let south = bounds.minLatitude, north = bounds.maxLatitude
        let west = bounds.minLongitude, east = bounds.maxLongitude
        let predicate: Predicate<WalkedPoint> = unmatchedOnly
            ? #Predicate {
                $0.isMatched == false && $0.latitude >= south && $0.latitude <= north
                    && $0.longitude >= west && $0.longitude <= east
            }
            : #Predicate {
                $0.latitude >= south && $0.latitude <= north && $0.longitude >= west && $0.longitude <= east
            }
        var descriptor = FetchDescriptor<WalkedPoint>(predicate: predicate)
        descriptor.fetchLimit = 1
        return try context.fetchCount(descriptor) > 0
    }
}
