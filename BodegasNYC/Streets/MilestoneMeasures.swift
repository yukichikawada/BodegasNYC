import Foundation

/// The numbers a region's milestones are judged on (#280): the ones its
/// screens show, as integers, so a threshold is an exact comparison. Made
/// from a saved summary, or by `MilestoneReplay` for the end of a past day;
/// both are judged by the one `Milestone.isReached(in:)`.
nonisolated struct MilestoneMeasures: Sendable, Equatable {
    /// Some of a whole: street blocks, or a freeway's length driven, in
    /// tenths of a millimetre (each block adds its driven tenths of its
    /// length, as the Freeways rows count).
    nonisolated struct Share: Sendable, Equatable {
        var count = 0
        var total = 0

        /// False for an empty whole.
        func reaches(percent: Int) -> Bool {
            total > 0 && count * 100 >= percent * total
        }

        /// The least count that reaches `percent`.
        func target(percent: Int) -> Int { (percent * total + 99) / 100 }

        var fraction: Double { total > 0 ? Double(count) / Double(total) : 0 }
    }

    /// Per counted area, the number its row shows (walked, or in a region
    /// with driving walked or driven) of its street blocks.
    var areas: [UInt8: Share] = [:]
    /// The region's total row.
    var region = Share()
    var walkedBlocks = 0
    /// Street and freeway blocks driven.
    var drivenBlocks = 0
    var drivenFreewayBlocks = 0
    /// Street distance walked, every day summed, repeats included.
    var walkedMillimeters = 0
    /// The length driven of each route.
    var routes: [UInt16: Share] = [:]
    /// The same of each known direction, by its key.
    var directions: [UInt16: [String: Share]] = [:]
    /// Of each neighborhood's blocks, by its code, the walked ones (#297):
    /// driving counts for none. Empty in a region without neighborhoods.
    var neighborhoods: [String: Share] = [:]

    init() {}

    /// The numbers of a saved `summary`, with `driven`, the masks it was made
    /// from, for the `freeways`.
    init(
        summary: WalkedSummary,
        walkedMillimeters: Int = 0,
        driven: [UInt32: UInt16] = [:],
        freeways: [FreewayStretch] = [],
        neighborhoods: NeighborhoodBlocks? = nil,
        grid: StreetGrid,
        region: Region
    ) {
        self.neighborhoods = neighborhoods?.shares(walked: summary.walkedIDs) ?? [:]
        for row in AreaProgress.counted(summary.progress, modeCounts: summary.modeCounts, in: region) {
            areas[row.area.code] = Share(count: row.walked, total: row.total)
            self.region.count += row.walked
            self.region.total += row.total
        }
        walkedBlocks = summary.walkedIDs.count
        drivenBlocks = summary.drivenIDs.count
        drivenFreewayBlocks = summary.drivenIDs.count { id in
            grid.index(ofPhysicalID: id).map { grid.roadClass(for: $0) == StreetGrid.freewayClass } ?? false
        }
        self.walkedMillimeters = walkedMillimeters
        for stretch in freeways { measure(stretch, driven: driven) }
    }

    mutating func measure(_ stretch: FreewayStretch, driven: [UInt32: UInt16]) {
        if let direction = stretch.direction {
            directions[stretch.route, default: [:]][direction] = stretch.share(driven: driven)
        } else {
            routes[stretch.route] = stretch.share(driven: driven)
        }
    }

    static func millimeters(_ meters: Double) -> Int { Int((meters * 1_000).rounded()) }

    /// Millimetres walked over `days`, each day rounded once, so the total
    /// does not depend on the order the days are added in.
    static func millimeters(_ days: [WalkedDayKey: Double]) -> Int {
        days.values.reduce(0) { $0 + millimeters($1) }
    }

    /// Whether `subject` is a freeway whose two ways are told apart, and so
    /// judged each on its own.
    func hasDirections(_ subject: MilestoneSubject) -> Bool {
        if case .route(_, let id) = subject { directions[id] != nil } else { false }
    }

    /// What `subject` has of its whole. A route with known directions is as
    /// far along as the direction with least driven.
    func share(of subject: MilestoneSubject) -> Share {
        switch subject {
        case .anywhere: Share()
        case .region: region
        case .area(_, let code): areas[code] ?? Share()
        case .route(_, let id): directions[id]?.values.min { $0.fraction < $1.fraction } ?? routes[id] ?? Share()
        case .routeDirection(_, let id, let direction): directions[id]?[direction] ?? Share()
        case .neighborhood(_, let code): neighborhoods[code] ?? Share()
        }
    }
}

/// A freeway route, or one direction of it, as milestones measure it: its
/// blocks with their lengths in whole millimetres, worked out once per grid,
/// so a share is an exact sum of integers.
nonisolated struct FreewayStretch: Sendable, Equatable {
    nonisolated struct Block: Sendable, Equatable {
        let physicalID: UInt32
        let millimeters: Int
    }

    let route: UInt16
    /// `nil` for the whole route.
    let direction: String?
    let blocks: [Block]
    /// In tenths of a millimetre.
    let total: Int

    init(route: UInt16, direction: String?, physicalIDs: [UInt32], grid: StreetGrid) {
        self.route = route
        self.direction = direction
        blocks = physicalIDs.compactMap { id in
            grid.index(ofPhysicalID: id).map {
                Block(physicalID: id, millimeters: MilestoneMeasures.millimeters(grid.length(of: $0)))
            }
        }
        total = blocks.reduce(0) { $0 + $1.millimeters * 10 }
    }

    /// Every route of `grid`, and each direction of those that have them, by
    /// main lanes only (#280 D6): a direction's blocks still hold its side
    /// roadways. Without direction data a route counts all its blocks.
    ///
    /// The directions are here for the whole route's milestone, which asks
    /// for each of them (`MilestoneMeasures.share(of:)`); whether they have
    /// milestones of their own is the catalog's to say.
    static func all(of grid: StreetGrid, directions: FreewayDirections?) -> [FreewayStretch] {
        grid.routes.flatMap { route -> [FreewayStretch] in
            let data = directions?.route(id: route.id)
            let mainLanes = data?.mainLaneIDs ?? route.physicalIDs
            let whole = FreewayStretch(route: route.id, direction: nil, physicalIDs: mainLanes, grid: grid)
            let isMain = Set(mainLanes)
            let ways = (data?.directions ?? []).map {
                FreewayStretch(
                    route: route.id, direction: $0.compass.milestoneKey,
                    physicalIDs: $0.physicalIDs.filter(isMain.contains), grid: grid
                )
            }
            // A direction of side roadways alone could never be driven.
            return ways.allSatisfy { $0.total > 0 } ? [whole] + ways : [whole]
        }
    }

    func share(driven: [UInt32: UInt16]) -> MilestoneMeasures.Share {
        var count = 0
        for block in blocks {
            if let mask = driven[block.physicalID] { count += block.millimeters * RouteProgress.tenths(mask) }
        }
        return .init(count: count, total: total)
    }
}

nonisolated extension Milestone {
    /// Whether `measures`, of this milestone's region (of any region for
    /// `anywhere`), earn it.
    func isReached(in measures: MilestoneMeasures) -> Bool {
        switch goal {
        case .percent(let tier), .neighborhoodPercent(let tier): measures.share(of: subject).reaches(percent: tier)
        case .neighborhoodFinished:
            measures.share(of: subject).reaches(percent: MilestoneTiers.neighborhoodFinishPercent)
        case .freeway: measures.share(of: subject).reaches(percent: MilestoneTiers.freewayPercent)
        case .blocks(let tier): measures.walkedBlocks >= tier
        case .miles(let tier): measures.walkedMillimeters >= tier * MilestoneTiers.millimetersPerMile
        case .firstCounted: measures.share(of: subject).count > 0
        case .firstWalked: measures.walkedBlocks > 0
        case .firstDriven: measures.drivenBlocks > 0
        case .firstFreeway: measures.drivenFreewayBlocks > 0
        }
    }
}

/// The next milestone of one subject (#280, "next up"): how far along it is,
/// in its goal's unit (blocks, or millimetres for freeways and miles).
nonisolated struct MilestoneStep: Sendable, Equatable, Identifiable {
    let milestone: Milestone
    let current: Int
    let target: Int

    var id: String { milestone.id }
    /// 0 to 1: what "nearest" sorts by.
    var fraction: Double { target > 0 ? min(1, Double(current) / Double(target)) : 0 }

    /// The next step of each ladder of `milestones` (one region's): the
    /// first tier not in `earned`, in the catalog's order. A place is listed
    /// at zero, a freeway only once some of it is driven and a neighborhood
    /// only once a block of it is walked (of 197, most are not). Reads only
    /// `measures`, so it is safe on the main actor (eng E14).
    static func next(
        among milestones: [Milestone],
        measures: MilestoneMeasures,
        earned: Set<String>
    ) -> [MilestoneStep] {
        struct Ladder: Hashable { let family: MilestoneFamily, subject: MilestoneSubject }
        var seen = Set<Ladder>()
        return milestones.compactMap { milestone in
            // The step first: it is nil for most, and an id is a string to build.
            guard let step = step(to: milestone, measures: measures), !earned.contains(milestone.id) else { return nil }
            let ladder = Ladder(family: milestone.family, subject: milestone.subject)
            return seen.insert(ladder).inserted ? step : nil
        }
    }

    /// `nil` for a first, which has no way to be part done, and a freeway
    /// or a neighborhood not started.
    private static func step(to milestone: Milestone, measures: MilestoneMeasures) -> MilestoneStep? {
        let share = measures.share(of: milestone.subject)
        switch milestone.goal {
        case .percent(let tier):
            guard share.total > 0 else { return nil }
            return MilestoneStep(milestone: milestone, current: share.count, target: share.target(percent: tier))
        case .neighborhoodPercent, .neighborhoodFinished:
            guard share.count > 0, let tier = milestone.goal.sharePercent else { return nil }
            return MilestoneStep(milestone: milestone, current: share.count, target: share.target(percent: tier))
        case .freeway:
            guard isStarted(milestone.subject, measures) else { return nil }
            let target = share.target(percent: MilestoneTiers.freewayPercent)
            return MilestoneStep(milestone: milestone, current: share.count / 10, target: (target + 9) / 10)
        case .blocks(let tier):
            return MilestoneStep(milestone: milestone, current: measures.walkedBlocks, target: tier)
        case .miles(let tier):
            return MilestoneStep(
                milestone: milestone,
                current: measures.walkedMillimeters,
                target: tier * MilestoneTiers.millimetersPerMile
            )
        case .firstCounted, .firstWalked, .firstDriven, .firstFreeway:
            return nil
        }
    }

    /// A route driven one way has started, though its other way has not.
    private static func isStarted(_ subject: MilestoneSubject, _ measures: MilestoneMeasures) -> Bool {
        if case .route(_, let id) = subject { return (measures.routes[id]?.count ?? 0) > 0 }
        return measures.share(of: subject).count > 0
    }
}
