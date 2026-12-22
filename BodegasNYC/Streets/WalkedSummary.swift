import Foundation

/// Walked blocks out of an area's total (#108 spec Implementation 5; areas
/// since #249).
nonisolated struct AreaProgress: Sendable, Equatable, Identifiable {
    /// How the percentage reads (#213, owner decision 2026-11-30): 0 walked
    /// is `zero`; a nonzero count under 0.1% is `lessThanTenth`; under 10%
    /// one decimal, rounded down, carried in tenths of a percent
    /// (`tenths(32)` is 3.2%); from 10% a whole number, rounded down.
    nonisolated enum Percent: Sendable, Equatable {
        case zero
        case lessThanTenth
        /// Tenths of a percent, 1 to 99.
        case tenths(Int)
        /// A whole percent, 10 to 100.
        case whole(Int)
    }

    let area: Area
    let walked: Int
    let total: Int

    var id: UInt8 { area.code }

    var percent: Percent {
        Self.percent(walked: walked, total: total)
    }

    /// In integers (`walked * 1000 / total`, per mille rounded down), so no
    /// floating-point rounding ever lifts 9.99% to "10%".
    static func percent(walked: Int, total: Int) -> Percent {
        guard total > 0, walked > 0 else { return .zero }
        let perMille = walked * 1_000 / total
        if perMille == 0 { return .lessThanTenth }
        if perMille < 100 { return .tenths(perMille) }
        return .whole(perMille / 10)
    }

    /// The counts `region`'s rows show: walked over street blocks, or with
    /// driving blocks walked or driven, counted once (#251 DS3.2, DS3.3), as
    /// `AreaProgress` so the percent rules stay one. Milestones (#280) are
    /// judged on the same numbers.
    static func counted(
        _ progress: [AreaProgress], modeCounts: [AreaModeCounts], in region: Region
    ) -> [AreaProgress] {
        guard region.hasDriving, modeCounts.count == progress.count else { return progress }
        return modeCounts.map { AreaProgress(area: $0.area, walked: $0.either, total: $0.total) }
    }
}

/// One area's street blocks by mode (#251 PR B item 9): walked, driven, and
/// either (a block walked and driven counts once), over its street blocks.
/// Freeway blocks are in no area's count.
nonisolated struct AreaModeCounts: Sendable, Equatable, Identifiable {
    let area: Area
    let walked: Int
    let driven: Int
    let either: Int
    let total: Int

    var id: UInt8 { area.code }
}

/// One freeway route's driven share (#251 PR B item 9): the metres of its
/// blocks driven (6 of 10 tenths, as a street block) of all its metres, both
/// carriageways in each.
nonisolated struct RouteProgress: Sendable, Equatable, Identifiable {
    let routeID: UInt16
    let name: String
    let drivenMeters: Double
    let totalMeters: Double
    /// The metres driven counted by tenths (#251 PR C, design DS3.1): each
    /// block adds its driven tenths of ten times its length, so 3 km driven
    /// on one 5.6 km single-edge block reads as driven, not as zero. What
    /// the Freeways rows show; `drivenMeters` (whole blocks at 6 of 10
    /// tenths) is kept as PR B wrote it.
    var drivenTenthMeters: Double = 0

    var id: UInt16 { routeID }

    /// The rows' order (DS3.1): routes with something driven first, then
    /// the rest, each by route number.
    static func ordered(_ routes: [RouteProgress]) -> [RouteProgress] {
        routes.sorted { lhs, rhs in
            let (left, right) = (lhs.drivenTenthMeters > 0, rhs.drivenTenthMeters > 0)
            return left == right ? lhs.routeID < rhs.routeID : left
        }
    }

    /// The driven tenths of a block's mask, 0 to 10.
    static func tenths(_ mask: UInt16) -> Int {
        (mask & 0x3FF).nonzeroBitCount
    }
}

/// The driven layer's runs (#251 PR C item 2): a region's blocks split by
/// what they have, each chained into runs as the walked trail is. A block
/// walked and driven is in `both` only, so the map draws it once, as
/// stripes; `walkedOnly` is the blue trail's, `drivenOnly` the gold line's.
nonisolated struct WalkedModeRuns: Sendable, Equatable {
    var walkedOnly: WalkedRunIndex
    var drivenOnly: WalkedRunIndex
    var both: WalkedRunIndex

    init(walkedOnly: WalkedRunIndex, drivenOnly: WalkedRunIndex, both: WalkedRunIndex) {
        self.walkedOnly = walkedOnly
        self.drivenOnly = drivenOnly
        self.both = both
    }

    /// The three layers of `walked` and `driven` blocks on `grid`.
    init(walked: Set<UInt32>, driven: Set<UInt32>, grid: StreetGrid) {
        let both = walked.intersection(driven)
        self.init(
            walkedOnly: WalkedRunIndex(runs: WalkedOverlay.runs(walkedIDs: walked.subtracting(both), grid: grid)),
            drivenOnly: WalkedRunIndex(runs: WalkedOverlay.runs(walkedIDs: driven.subtracting(both), grid: grid)),
            both: WalkedRunIndex(runs: WalkedOverlay.runs(walkedIDs: both, grid: grid))
        )
    }

    /// No driving: the walked trail is every walked run.
    static func walkingOnly(_ walked: WalkedRunIndex) -> WalkedModeRuns {
        WalkedModeRuns(walkedOnly: walked, drivenOnly: .empty, both: .empty)
    }
}

/// What a saved match pass hands the view model: the walked blocks, their
/// per-area counts and the overlay's runs (with their spatial index), all
/// from the same masks. `runsVersion` changes exactly when the runs do
/// (`BlockMatchingActor` reconciles them off the main actor), so the view
/// model compares an integer, never the run arrays.
nonisolated struct WalkedSummary: Sendable, Equatable {
    var walkedIDs: Set<UInt32>
    /// In the region's area order (`Region.areas`).
    var progress: [AreaProgress]
    var runIndex: WalkedRunIndex
    var runsVersion: Int
    /// The driven blocks, street and freeway (#251 PR B): no screen reads
    /// them until PR C.
    var drivenIDs: Set<UInt32> = []
    /// Per counted area, every mode's count, in `progress`'s order.
    var modeCounts: [AreaModeCounts] = []
    /// Per freeway route of the grid, in the file's route order.
    var routes: [RouteProgress] = []
    /// The map's three layers (#251 PR C); `nil` with nothing driven, when
    /// the walked trail is `runIndex` itself.
    var modeRuns: WalkedModeRuns?

    var runs: [WalkedRun] { runIndex.runs }

    static let empty = WalkedSummary(walkedIDs: [], progress: [], runs: [])

    /// The whole region: every area summed.
    var citywide: (walked: Int, total: Int) {
        progress.reduce((0, 0)) { ($0.0 + $1.walked, $0.1 + $1.total) }
    }

    init(walkedIDs: Set<UInt32>, progress: [AreaProgress], runs: [WalkedRun], runsVersion: Int = 0) {
        self.walkedIDs = walkedIDs
        self.progress = progress
        runIndex = WalkedRunIndex(runs: runs)
        self.runsVersion = runsVersion
    }

    /// The summary of `masks` (walking's) and `driven` against `grid`: a
    /// block counts once `BlockMatcher.isWalked` reads its mask (6 of 10
    /// tenths, either mode), and totals are the area's street blocks
    /// (freeways are in no percentage, #251), one row per counted area of
    /// `region` (`Region.countedAreas`), in its display order. `progress`
    /// and the runs are walking's, as every screen reads them until #251 PR C.
    init(masks: [UInt32: UInt16], driven: [UInt32: UInt16] = [:], grid: StreetGrid, region: Region) {
        var walked: Set<UInt32> = []
        var perArea: [UInt8: Int] = [:]
        for (physicalID, mask) in masks where BlockMatcher.isWalked(mask: mask) {
            guard let index = grid.index(ofPhysicalID: physicalID) else { continue }
            walked.insert(physicalID)
            perArea[grid.areaCode(for: index), default: 0] += 1
        }
        var drivenIDs: Set<UInt32> = []
        var drivenStreets: [UInt8: Int] = [:]
        var eitherStreets = perArea
        for (physicalID, mask) in driven where BlockMatcher.isWalked(mask: mask) {
            guard let index = grid.index(ofPhysicalID: physicalID) else { continue }
            drivenIDs.insert(physicalID)
            guard grid.roadClass(for: index) == StreetGrid.streetClass else { continue }
            let code = grid.areaCode(for: index)
            drivenStreets[code, default: 0] += 1
            if !walked.contains(physicalID) { eitherStreets[code, default: 0] += 1 }
        }
        let counted = region.countedAreas
        self.init(
            walkedIDs: walked,
            progress: counted.map {
                AreaProgress(area: $0, walked: perArea[$0.code] ?? 0, total: grid.streetBlockCounts[$0.code] ?? 0)
            },
            runs: WalkedOverlay.runs(walkedIDs: walked, grid: grid)
        )
        self.drivenIDs = drivenIDs
        modeCounts = counted.map {
            AreaModeCounts(
                area: $0,
                walked: perArea[$0.code] ?? 0,
                driven: drivenStreets[$0.code] ?? 0,
                either: eitherStreets[$0.code] ?? 0,
                total: grid.streetBlockCounts[$0.code] ?? 0
            )
        }
        routes = grid.routes.map { Self.routeProgress($0, drivenIDs: drivenIDs, driven: driven, grid: grid) }
        if !drivenIDs.isEmpty { modeRuns = WalkedModeRuns(walked: walked, driven: drivenIDs, grid: grid) }
    }

    /// One route's metres driven, whole blocks and by tenths (#251 PR C), of
    /// all its metres.
    private static func routeProgress(
        _ route: StreetGrid.Route,
        drivenIDs: Set<UInt32>,
        driven: [UInt32: UInt16],
        grid: StreetGrid
    ) -> RouteProgress {
        var drivenMeters = 0.0, totalMeters = 0.0, tenthMeters = 0.0
        for physicalID in route.physicalIDs {
            guard let index = grid.index(ofPhysicalID: physicalID) else { continue }
            let length = grid.length(of: index)
            totalMeters += length
            if drivenIDs.contains(physicalID) { drivenMeters += length }
            if let mask = driven[physicalID] { tenthMeters += Double(RouteProgress.tenths(mask)) / 10 * length }
        }
        var progress = RouteProgress(
            routeID: route.id, name: route.name, drivenMeters: drivenMeters, totalMeters: totalMeters
        )
        progress.drivenTenthMeters = tenthMeters
        return progress
    }

    /// What the map's walked trail draws: every walked run, or with driving
    /// the walked-only ones (`modeRuns`).
    var layers: WalkedModeRuns {
        modeRuns ?? .walkingOnly(runIndex)
    }

    /// This summary with runs that equal one in `previous` replaced by that
    /// run (same `MKPolyline` object, so MapKit keeps its overlay), and
    /// `runsVersion` advanced only if the runs changed.
    func reconciled(with previous: WalkedSummary) -> WalkedSummary {
        var result = self
        // The driven layer and its counts (#251 PR C) move the version too,
        // so a drive that adds no walked run still reaches the screens.
        let drivingSame = drivenIDs == previous.drivenIDs && modeCounts == previous.modeCounts
            && routes == previous.routes
        if runs == previous.runs {
            result.runIndex = previous.runIndex
            // Same blocks of every kind: the same layers, polylines and all.
            if drivingSame { result.modeRuns = previous.modeRuns }
            result.runsVersion = drivingSame ? previous.runsVersion : previous.runsVersion &+ 1
            return result
        }
        let old = Dictionary(previous.runs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        result.runIndex = WalkedRunIndex(runs: runs.map { run in
            if let kept = old[run.id], kept == run { return kept }
            return run
        })
        result.runsVersion = previous.runsVersion &+ 1
        return result
    }
}
