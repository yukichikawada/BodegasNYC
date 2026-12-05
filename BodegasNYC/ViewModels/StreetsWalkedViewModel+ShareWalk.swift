import Foundation

// Share a Walk (#177 PR 1): the form reads the history Your Walks already
// holds (`walksHistory`); runs for the picture are built off the main actor.
extension StreetsWalkedViewModel {
    /// The walked runs for a shared walk's picture, in its own region's
    /// street file (#249).
    func shareRuns(_ walk: SharedWalk) async -> [WalkedRun] {
        await matcher.runs(for: walk.blockIDs, regionID: walk.regionID)
    }

    /// Your Walks' Share a Walk (#177 eng E4: the most recent walked day),
    /// across every region (#249 design DS2): the region and day of the
    /// latest walk; the active region's on a tie.
    var latestWalk: (region: Region, day: WalkedDayKey)? {
        var latest: (region: Region, day: WalkedDayKey)?
        for candidate in [region] + matcher.catalog.regions.filter({ $0.id != region.id }) {
            guard let day = regionHistories[candidate.id]?.walkedDays.last?.day else { continue }
            if latest.map({ day > $0.day }) ?? true { latest = (candidate, day) }
        }
        return latest
    }

    /// The snapshotter the picture uses: MapKit's, or under the DEBUG UI-test
    /// fixtures (no network) a flat stub, unless `-UITestLiveSnapshot` asks
    /// for MapKit's for a live check.
    static var walkSnapshotter: any WalkMapSnapshotting {
        #if DEBUG
        if UITestFixtures.isEnabled, !UITestFixtures.usesLiveSnapshot {
            return UITestFixtures.FlatWalkSnapshotter()
        }
        #endif
        return MapKitWalkSnapshotter()
    }
}
