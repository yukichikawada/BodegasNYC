import Foundation
import MapKit

/// One region's counts in the view model (#249 design DS4.3, eng A4): what a
/// single region's pass result left, apart from every other region's.
struct RegionCount {
    /// Blocks with at least 6 of 10 tenths walked, by `physicalid`.
    var walkedIDs: Set<UInt32> = []
    /// Walked and total blocks per area, in the region's area order.
    var progress: [AreaProgress] = []
    /// The walked blocks chained for drawing (eng R3), with their spatial
    /// index, built off the main actor.
    var runIndex = WalkedRunIndex.empty
    /// Per area, blocks walked, driven and either (#251 PR C, design DS3.2);
    /// empty before a count. Every region has them; only a region with
    /// driving shows them.
    var modeCounts: [AreaModeCounts] = []
    /// Per freeway route, metres driven of all (DS3.1).
    var routes: [RouteProgress] = []
    /// The map's walked-only, driven-only and both layers (#251 PR C).
    var layers = WalkedModeRuns.walkingOnly(.empty)
    /// The region's store's `runsVersion` last applied; `nil` after a
    /// clear. Only ever compared with the same region's (A4).
    var runsVersion: Int?
    var state: StreetsWalkedViewModel.CountState = .idle
    /// A count has saved since launch, so zero walked blocks is a fact, not
    /// a count in progress (design D8).
    var hasCounted = false

    mutating func apply(_ summary: WalkedSummary) {
        runsVersion = summary.runsVersion
        walkedIDs = summary.walkedIDs
        runIndex = summary.runIndex
        progress = summary.progress
        modeCounts = summary.modeCounts
        routes = summary.routes
        layers = summary.layers
    }

    /// Clear History: nothing walked, the totals kept (#113).
    mutating func clearWalked() {
        walkedIDs = []
        runIndex = .empty
        runsVersion = nil
        progress = progress.map { AreaProgress(area: $0.area, walked: 0, total: $0.total) }
        modeCounts = modeCounts.map { AreaModeCounts(area: $0.area, walked: 0, driven: 0, either: 0, total: $0.total) }
        routes = routes.map {
            RouteProgress(routeID: $0.routeID, name: $0.name, drivenMeters: 0, totalMeters: $0.totalMeters)
        }
        layers = .walkingOnly(.empty)
    }

    /// A Clear History overtook the pass: a count in progress settles back.
    mutating func passDropped() {
        if state == .counting { state = hasCounted ? .ready : .idle }
    }

    /// The pass was cancelled: the last counts stand.
    mutating func passCancelled() {
        state = hasCounted ? .ready : .idle
    }

    mutating func passFailed() {
        state = hasCounted ? .ready : .failed
    }

    mutating func failIfUncounted() {
        if !hasCounted, state != .unavailable { state = .failed }
    }

    /// Whether Your Blocks lists the region (design DS4.2): a block walked,
    /// or in a region with driving one driven (#251 DS3.2).
    var hasWalkedBlocks: Bool {
        progress.contains { $0.walked > 0 } || modeCounts.contains { $0.either > 0 }
    }

    /// The counts the region's screens read: walked over street blocks, or
    /// with driving blocks walked or driven, counted once (#251 DS3.2,
    /// DS3.3), as `AreaProgress` so the percent rules stay one.
    func countedProgress(in region: Region) -> [AreaProgress] {
        guard region.hasDriving, modeCounts.count == progress.count else { return progress }
        return modeCounts.map { AreaProgress(area: $0.area, walked: $0.either, total: $0.total) }
    }
}

// The active region (#249 spec PR 3 item 1, eng A1, A4, design DS4.4): the
// order's inputs come from the map's settles and from location fixes; every
// screen reads `region`, which a hold keeps still.
extension StreetsWalkedViewModel {
    /// The region every Streets Walked screen shows.
    var region: Region { regionSelection.current.region }

    /// Design DS3: the place Your Blocks is about is outside every region.
    var isOutsideEveryRegion: Bool { regionSelection.current.isOutside }

    private var activeCount: RegionCount { regionCounts[region.id] ?? RegionCount() }

    /// The active region's walked blocks.
    var walkedBlockIDs: Set<UInt32> { activeCount.walkedIDs }
    /// The active region's areas, in its area order.
    var areaProgress: [AreaProgress] { activeCount.progress }
    var walkedRunIndex: WalkedRunIndex { activeCount.runIndex }
    var walkedRuns: [WalkedRun] { walkedRunIndex.runs }
    /// The active region's count state.
    var countState: CountState { activeCount.state }
    var hasCounted: Bool { activeCount.hasCounted }
    /// The active region's map-button scope lookup (#213 eng R6).
    var areaMask: AreaCellMask? { areaMasks[region.id] }
    /// Changes when the active region or its mask's arrival does: the map
    /// recomputes the button's scope then.
    var areaMaskKey: Int { region.id * 2 + (areaMask == nil ? 0 : 1) }

    /// The active region's walk history (Progress, Rewind, the recap, Share
    /// a Walk; design DS2). Your Walks' calendar reads every region's.
    var walksHistory: WalkedHistory? {
        get { regionHistories[region.id] }
        set { regionHistories[region.id] = newValue }
    }

    /// The map came to rest (A1): `isFallbackCamera` while the launch camera
    /// is still up, which never selects a region by itself.
    func mapDidSettle(center: Coordinate, isFallbackCamera: Bool) {
        updateRegion { $0.mapCenter = isFallbackCamera ? nil : center }
    }

    /// A usable location fix: the recorder's last saved one, or the browse
    /// distances' (A1: the first one supersedes the fallback camera).
    func locationFixDidArrive(_ coordinate: Coordinate) {
        updateRegion { $0.lastFix = coordinate }
    }

    /// Holds the region on screen while `holder` is open (DS4.4).
    func holdRegion(_ holder: RegionSelection.Holder) {
        regionSelection.hold(holder)
    }

    /// Ends `holder`'s hold; the region catches up with the order when the
    /// last hold ends.
    func releaseRegion(_ holder: RegionSelection.Holder) {
        let before = region
        regionSelection.release(holder)
        regionDidChange(from: before)
    }

    private func updateRegion(_ change: (inout ActiveRegion.Inputs) -> Void) {
        let before = regionSelection.current
        regionSelection.update(change)
        let resolved = regionSelection.resolved
        if resolved.persists, resolved.region.id != regionSelection.inputs.lastActiveID {
            regionSelection.update { $0.lastActiveID = resolved.region.id }
            if Self.persistsLastActiveRegion {
                userDefaults.set(resolved.region.id, forKey: RegionCatalog.lastActiveRegionDefaultsKey)
            }
        }
        regionDidChange(from: before.region)
    }

    /// Never under the DEBUG UI-test fixtures, whose launches share the
    /// simulator's defaults: one test's region would move the next one's
    /// launch camera. A test sets it with `-streetsWalked.lastActiveRegion`.
    private static var persistsLastActiveRegion: Bool {
        #if DEBUG
        return !UITestFixtures.isEnabled
        #else
        return true
        #endif
    }

    /// A new active region: the map draws its runs, and its counts are
    /// brought up to date (its street file loads off the main actor, on the
    /// matcher; the button shows "—" meanwhile, DS4.3). The overlay and the
    /// counts never mix two regions: they are read by region id.
    private func regionDidChange(from old: Region) {
        guard region != old else { return }
        walkedRunsVersion += 1
        walksHistoryFailed = false
        scheduleRefresh()
    }

    func land(_ outcome: BlockMatchingActor.Outcome, on id: Int) {
        switch outcome {
        case .updated(let summary, _):
            apply(summary, to: id)
            regionCounts[id, default: RegionCount()].hasCounted = true
            regionCounts[id]?.state = .ready
        case .unavailable:
            regionCounts[id, default: RegionCount()].state = .unavailable
        case .cancelled:
            regionCounts[id]?.passCancelled()
        case .failed(let message):
            lastMatchError = message
            regionCounts[id, default: RegionCount()].passFailed()
        }
    }

    /// Publishes a region's summary only when its runs changed: its store's
    /// `runsVersion` (an integer compare on the main actor, never the arrays)
    /// moves exactly when they do, and the walked set and counts move with
    /// them. The version is that region's own count, so it is compared only
    /// with the same region's (eng A4). A catch-up that found nothing new
    /// writes no state, so the map's content is not touched (R3 device check).
    func apply(_ summary: WalkedSummary, to id: Int) {
        guard summary.runsVersion != regionCounts[id]?.runsVersion else { return }
        regionCounts[id, default: RegionCount()].apply(summary)
        if id == region.id { walkedRunsVersion += 1 }
    }
}
