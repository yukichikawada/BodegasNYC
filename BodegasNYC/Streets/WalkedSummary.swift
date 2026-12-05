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

    /// The summary of `masks` against `grid`: a block counts once
    /// `BlockMatcher.isWalked`, and totals are the area's street blocks
    /// (freeways are in no percentage, #251), one row per counted area of
    /// `region` (`Region.countedAreas`), in its display order.
    init(masks: [UInt32: UInt16], grid: StreetGrid, region: Region) {
        var walked: Set<UInt32> = []
        var perArea: [UInt8: Int] = [:]
        for (physicalID, mask) in masks where BlockMatcher.isWalked(mask: mask) {
            guard let index = grid.index(ofPhysicalID: physicalID) else { continue }
            walked.insert(physicalID)
            perArea[grid.areaCode(for: index), default: 0] += 1
        }
        self.init(
            walkedIDs: walked,
            progress: region.countedAreas.map {
                AreaProgress(area: $0, walked: perArea[$0.code] ?? 0, total: grid.streetBlockCounts[$0.code] ?? 0)
            },
            runs: WalkedOverlay.runs(walkedIDs: walked, grid: grid)
        )
    }

    /// This summary with runs that equal one in `previous` replaced by that
    /// run (same `MKPolyline` object, so MapKit keeps its overlay), and
    /// `runsVersion` advanced only if the runs changed.
    func reconciled(with previous: WalkedSummary) -> WalkedSummary {
        var result = self
        if runs == previous.runs {
            result.runIndex = previous.runIndex
            result.runsVersion = previous.runsVersion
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
