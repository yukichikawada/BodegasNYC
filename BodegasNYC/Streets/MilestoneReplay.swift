import Foundation

/// The first day each of some milestones held (#280): one replay of a
/// region's saved day rows, walked and driven together, oldest first, for
/// every milestone asked about at once (eng E13). Counts blocks as
/// `WalkedSummary` does, so the last day's numbers are the summary's
/// whenever the saved masks are the OR of their days.
nonisolated struct MilestoneReplay {
    private let grid: StreetGrid
    private let countsDriven: Bool
    private var measures = MilestoneMeasures()
    private var walked: [UInt32: UInt16] = [:]
    private var driven: [UInt32: UInt16] = [:]
    /// The freeways asked about, and which of them each block is in.
    private let freeways: [FreewayStretch]
    private var freewaysOfBlock: [UInt32: [Int]] = [:]
    /// `nil` when no neighborhood is asked about.
    private let neighborhoods: NeighborhoodBlocks?
    /// Each neighborhood's walked blocks so far, and the tiers asked about
    /// and not reached, lowest first, by the count that reaches them. There
    /// are 788, too many to judge again on every day (#297 E8).
    private var neighborhoodCounts: [Int] = []
    private var neighborhoodTiers: [[(count: Int, id: String)]] = []
    /// The neighborhood tiers the day being added reached.
    private var reachedTiers: [String] = []

    /// The days of `milestones` (all of `region` or `anywhere`); one with no
    /// day the rows can show is absent. `freeways` are the region's, every
    /// known direction included.
    static func days(
        of milestones: [Milestone],
        rows: [TravelMode: WalkedDayRows],
        grid: StreetGrid,
        region: Region,
        freeways: [FreewayStretch] = [],
        neighborhoods: NeighborhoodBlocks? = nil
    ) -> [String: WalkedDayKey] {
        var replay = MilestoneReplay(
            milestones, grid: grid, region: region, freeways: freeways, neighborhoods: neighborhoods
        )
        // Neighborhoods are judged as their blocks are added.
        var pending = milestones.filter { $0.family != .neighborhood }
        var waiting = replay.neighborhoodTiers.reduce(0) { $0 + $1.count }
        var found: [String: WalkedDayKey] = [:]
        let days = rows.values.reduce(into: Set<WalkedDayKey>()) { days, mode in
            days.formUnion(mode.masks.keys)
            days.formUnion(mode.meters.keys)
        }
        for day in days.sorted() where !pending.isEmpty || waiting > 0 {
            replay.add(day, rows)
            for id in replay.reachedTiers { found[id] = day }
            waiting -= replay.reachedTiers.count
            pending.removeAll { milestone in
                guard milestone.isReached(in: replay.measures) else { return false }
                found[milestone.id] = day
                return true
            }
        }
        return found
    }

    private init(
        _ milestones: [Milestone], grid: StreetGrid, region: Region, freeways: [FreewayStretch],
        neighborhoods: NeighborhoodBlocks?
    ) {
        self.grid = grid
        self.neighborhoods = milestones.contains { $0.family == .neighborhood } ? neighborhoods : nil
        countsDriven = region.hasDriving
        let asked = Set(milestones.compactMap { milestone -> UInt16? in
            switch milestone.subject {
            case .route(_, let id), .routeDirection(_, let id, _): id
            default: nil
            }
        })
        self.freeways = freeways.filter { asked.contains($0.route) }
        for area in region.countedAreas {
            let total = grid.streetBlockCounts[area.code] ?? 0
            measures.areas[area.code] = .init(total: total)
            measures.region.total += total
        }
        for (index, stretch) in self.freeways.enumerated() {
            for block in stretch.blocks { freewaysOfBlock[block.physicalID, default: []].append(index) }
            // Every direction is known from the start, at nothing driven: a
            // route is done only when each of them is.
            measures.measure(stretch, driven: [:])
        }
        if let all = self.neighborhoods?.neighborhoods { follow(milestones, in: all) }
    }

    /// The tiers of `milestones`, by neighborhood.
    private mutating func follow(_ milestones: [Milestone], in all: Neighborhoods) {
        neighborhoodCounts = Array(repeating: 0, count: all.all.count)
        neighborhoodTiers = Array(repeating: [], count: all.all.count)
        for milestone in milestones {
            guard case .neighborhood(_, let code) = milestone.subject, let percent = milestone.goal.sharePercent,
                  let position = all.position(of: code) else { continue }
            let whole = MilestoneMeasures.Share(total: all.all[position].blockCount)
            neighborhoodTiers[position].append((whole.target(percent: percent), milestone.id))
        }
        for position in neighborhoodTiers.indices { neighborhoodTiers[position].sort { $0.count < $1.count } }
    }

    private mutating func add(_ day: WalkedDayKey, _ rows: [TravelMode: WalkedDayRows]) {
        reachedTiers = []
        if let walking = rows[.walking] {
            measures.walkedMillimeters += MilestoneMeasures.millimeters(walking.meters[day] ?? 0)
            for (id, mask) in walking.masks[day] ?? [:] where Self.passes(id, mask, &walked) {
                addWalked(id)
            }
        }
        var touched = Set<Int>()
        for (id, mask) in rows[.driving]?.masks[day] ?? [:] {
            touched.formUnion(freewaysOfBlock[id] ?? [])
            if Self.passes(id, mask, &driven) { addDriven(id) }
        }
        for index in touched { measures.measure(freeways[index], driven: driven) }
    }

    /// Adds `mask` to the block's running one; whether that made it walked.
    private static func passes(_ id: UInt32, _ mask: UInt16, _ running: inout [UInt32: UInt16]) -> Bool {
        let before = running[id] ?? 0
        running[id] = before | mask
        return !BlockMatcher.isWalked(mask: before) && BlockMatcher.isWalked(mask: before | mask)
    }

    private mutating func addWalked(_ id: UInt32) {
        guard let index = grid.index(ofPhysicalID: id) else { return }
        measures.walkedBlocks += 1
        // Walked, whatever was driven before: a neighborhood counts no drive.
        if let position = neighborhoods?.position(ofBlock: id) { addToNeighborhood(position) }
        // Driven on an earlier day, a street block is counted already.
        if countsDriven, BlockMatcher.isWalked(mask: driven[id] ?? 0),
           grid.roadClass(for: index) == StreetGrid.streetClass { return }
        count(index)
    }

    private mutating func addToNeighborhood(_ position: Int) {
        neighborhoodCounts[position] += 1
        while let next = neighborhoodTiers[position].first, next.count <= neighborhoodCounts[position] {
            reachedTiers.append(next.id)
            neighborhoodTiers[position].removeFirst()
        }
    }

    private mutating func addDriven(_ id: UInt32) {
        guard let index = grid.index(ofPhysicalID: id) else { return }
        measures.drivenBlocks += 1
        guard grid.roadClass(for: index) == StreetGrid.streetClass else {
            measures.drivenFreewayBlocks += 1
            return
        }
        if countsDriven, !BlockMatcher.isWalked(mask: walked[id] ?? 0) { count(index) }
    }

    /// One more block in its area's and the region's rows, if counted.
    private mutating func count(_ index: Int) {
        let code = grid.areaCode(for: index)
        guard measures.areas[code] != nil else { return }
        measures.areas[code]?.count += 1
        measures.region.count += 1
    }
}
