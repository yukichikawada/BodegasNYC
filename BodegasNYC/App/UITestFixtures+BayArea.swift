#if DEBUG
import Foundation

// Bay Area walks and drives for `BodegasNYCUITests` and the real-tile colour
// checks (#252 PR B, spec AC 14 and 15, design DS1.3).
nonisolated extension UITestFixtures {
    /// `-UITestBayAreaWalk`: the in-memory store also holds one walked San
    /// Francisco block and one walked Castro Valley block
    /// (`bayAreaWalkFixture`), so Your Blocks reads one of each.
    static let bayAreaWalkArgument = "-UITestBayAreaWalk"
    /// `-UITestBayArea`: the Los Angeles fixture's plan in San Francisco
    /// (`bayAreaFixture`): walked, driven and walked-and-driven streets from
    /// one corner and a drive along US 101, for the tile checks.
    static let bayAreaArgument = "-UITestBayArea"
    /// `-UITestMapOnBayAreaCorner`: the map opens on that fixture's corner.
    static let mapOnBayAreaCornerArgument = "-UITestMapOnBayAreaCorner"

    static var seedsBayAreaWalk: Bool {
        isEnabled && CommandLine.arguments.contains(bayAreaWalkArgument)
    }

    static var seedsBayArea: Bool {
        isEnabled && CommandLine.arguments.contains(bayAreaArgument)
    }

    /// The tile checks' streets, worked out once per launch.
    static let bayAreaPlan: LosAngelesFixturePlan? = {
        guard isEnabled, CommandLine.arguments.contains(bayAreaArgument),
              let grid = try? StreetGridLoader.shared.grid(for: Region.bayArea.id)
        else { return nil }
        return LosAngelesFixturePlan(grid: grid, area: Area.sanFrancisco.code, routeID: 101)
    }()

    /// The corner's coordinate under `-UITestMapOnBayAreaCorner`.
    static let bayAreaCornerCenter: Coordinate? = {
        guard isEnabled, CommandLine.arguments.contains(mapOnBayAreaCornerArgument), let plan = bayAreaPlan
        else { return nil }
        // For the tile checks' location dot (`simctl location set`).
        fputs("UITestBayAreaCorner \(plan.corner.latitude),\(plan.corner.longitude)\n", stderr)
        return plan.corner
    }()

    /// The tile checks' fixes: `trips` on the Bay Area plan, in Pacific time.
    /// Empty without `-UITestBayArea` or the file.
    static func bayAreaFixture(now: Date) -> [WalkedPointSnapshot] {
        guard seedsBayArea, let plan = bayAreaPlan else { return [] }
        return trips(plan, zone: Region.bayArea.timeZone, now: now)
    }

    /// A walk down the centreline of the first San Francisco street block
    /// (area 1, road class 0, by file order) between 80 and 200 m long,
    /// ending five hours before `now`, and of the first such Castro Valley
    /// block, ending six hours before: Your Blocks reads "The Bay, 2 of
    /// 216,837 blocks" over "San Francisco, 1 of 15,201 blocks" and "Castro
    /// Valley, 1 of 2,238 blocks". Clear of the New York fixtures' walks (an
    /// hour back) and Lancaster's (three hours back), since interleaved fixes
    /// would make every leg cross regions. Empty without `-UITestBayAreaWalk`
    /// or the file.
    static func bayAreaWalkFixture(now: Date) -> [WalkedPointSnapshot] {
        guard seedsBayAreaWalk, let grid = try? StreetGridLoader.shared.grid(for: Region.bayArea.id) else { return [] }
        var fixes: [WalkedPointSnapshot] = []
        for (area, hoursBack) in [(Area.sanFrancisco, 5.0), (Area.castroValley, 6.0)] {
            guard let index = (0 ..< grid.segmentCount).first(where: {
                grid.areaCode(for: $0) == area.code && grid.roadClass(for: $0) == StreetGrid.streetClass
                    && (80 ... 200).contains(grid.length(of: $0))
            }) else { return [] }
            let walk = centerlineWalk(grid: grid, segment: index)
            let start = now.addingTimeInterval(-hoursBack * 3_600 - (walk.last?.1 ?? 0))
            fixes += walk.map { WalkedPointSnapshot(coordinate: $0.0, recordedAt: start.addingTimeInterval($0.1)) }
        }
        return fixes
    }
}
#endif
