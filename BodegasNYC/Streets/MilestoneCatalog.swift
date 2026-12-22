import Foundation

/// The tier numbers of the Milestones catalog (#280): the one table to edit
/// when a tier changes. What the tiers apply to (areas, regions, routes) is
/// derived from `RegionCatalog` and each street file, never listed (eng E8).
///
/// A tier's number is part of its milestones' ids, so adding or removing one
/// leaves every other id alone; a removed tier's kept entries stay in the
/// ledger file and are not shown (eng E3).
nonisolated enum MilestoneTiers {
    /// Percent of an area's or a region's street blocks.
    static let coveragePercents = [1, 5, 10, 25, 50, 75, 100]
    /// Blocks walked in a region that reads distance in blocks.
    static let blocks = [100, 500, 1_000, 5_000, 10_000]
    /// Street miles walked in a region that reads distance in miles.
    static let miles = [10, 50, 100, 250, 500, 1_000]
    /// Percent of a freeway's (or one direction's) length driven that counts
    /// as all of it.
    static let freewayPercent = 95

    /// Where a milestone starts to be a big one (design DS2).
    static let bigPercent = 10
    static let bigBlocks = 1_000
    static let bigMiles = 100

    static let millimetersPerMile = 1_609_344
}

/// The raw values are `milestone_earned`'s `family` and never change.
nonisolated enum MilestoneFamily: String, Sendable, CaseIterable {
    case coverage
    case freewayDirection = "freeway_direction"
    case freeway
    case blocks
    case miles
    case first
}

/// A big milestone gets the celebration, a small one a line (design DS2).
/// The raw values are `milestone_earned`'s `size`.
nonisolated enum MilestoneSize: String, Sendable {
    case small
    case big
}

/// What a milestone is about.
nonisolated enum MilestoneSubject: Sendable, Hashable {
    /// Any region: the first walked block, the first drive, the first freeway.
    case anywhere
    /// A region's total row.
    case region(Int)
    /// An area with a row of its own. Codes repeat across regions.
    case area(region: Int, code: UInt8)
    case route(region: Int, id: UInt16)
    case routeDirection(region: Int, id: UInt16, direction: String)

    /// `nil` for `anywhere`, whose milestones every region can reach.
    var regionID: Int? {
        switch self {
        case .anywhere: nil
        case .region(let region), .area(let region, _), .route(let region, _), .routeDirection(let region, _, _): region
        }
    }
}

/// What must hold for a milestone to be earned (`Milestone.isReached`).
nonisolated enum MilestoneGoal: Sendable, Hashable {
    /// This share of the subject's street blocks, by the number its row shows.
    case percent(Int)
    /// This many blocks walked.
    case blocks(Int)
    /// This many street miles walked.
    case miles(Int)
    /// `MilestoneTiers.freewayPercent` of the subject's length driven.
    case freeway
    /// One block by the number the subject's row shows.
    case firstCounted
    case firstWalked
    case firstDriven
    /// One freeway block driven (6 of 10 tenths, as any block).
    case firstFreeway
}

/// One milestone of the catalog (#280). Its id is built from its family,
/// subject and tier, and is what the ledger keeps, so it never changes.
nonisolated struct Milestone: Sendable, Hashable, Identifiable {
    let subject: MilestoneSubject
    let goal: MilestoneGoal

    var family: MilestoneFamily {
        switch goal {
        case .percent: .coverage
        case .blocks: .blocks
        case .miles: .miles
        case .freeway: if case .routeDirection = subject { .freewayDirection } else { .freeway }
        case .firstCounted, .firstWalked, .firstDriven, .firstFreeway: .first
        }
    }

    var size: MilestoneSize {
        let isBig = switch goal {
        case .percent(let tier): tier >= MilestoneTiers.bigPercent
        case .blocks(let tier): tier >= MilestoneTiers.bigBlocks
        case .miles(let tier): tier >= MilestoneTiers.bigMiles
        case .freeway: true
        case .firstCounted, .firstWalked, .firstDriven, .firstFreeway: false
        }
        return isBig ? .big : .small
    }

    /// "coverage.1.3.25" (region 1, area 3, 25 percent), "coverage.1.all.25"
    /// (the region's total), "blocks.1.500", "miles.2.50", "freeway.2.405",
    /// "freeway.2.405.north", "first.counted.1.3", "first.walked".
    var id: String {
        switch goal {
        case .percent(let tier): "coverage.\(subjectKey).\(tier)"
        case .blocks(let tier): "blocks.\(regionKey).\(tier)"
        case .miles(let tier): "miles.\(regionKey).\(tier)"
        case .freeway: "freeway.\(subjectKey)"
        case .firstCounted: "first.counted.\(subjectKey)"
        case .firstWalked: "first.walked"
        case .firstDriven: "first.driven"
        case .firstFreeway: "first.freeway"
        }
    }

    private var regionKey: String { subject.regionID.map(String.init) ?? "any" }

    private var subjectKey: String {
        switch subject {
        case .anywhere: "any"
        case .region(let region): "\(region).all"
        case .area(let region, let code): "\(region).\(code)"
        case .route(let region, let id): "\(region).\(id)"
        case .routeDirection(let region, let id, let direction): "\(region).\(id).\(direction)"
        }
    }
}

/// Which way each freeway block runs, for the routes where that is known
/// (#280 PR 0 supplies it; `none` until then). A route listed here gains a
/// milestone per direction, and its whole-freeway milestone, whose id stays
/// the same, then asks for each direction instead of the route as one.
nonisolated struct FreewayDirections: Sendable, Equatable {
    nonisolated struct Direction: Sendable, Equatable {
        /// Part of the milestone's id, so it never changes: "north".
        let key: String
        let physicalIDs: [UInt32]
    }

    /// By route id.
    var routes: [UInt16: [Direction]] = [:]

    static let none = FreewayDirections()
}

/// Every milestone, derived from the regions and their street files (#280).
nonisolated enum MilestoneCatalog {
    /// Milestones of no region in particular.
    static let anywhere = [MilestoneGoal.firstWalked, .firstDriven, .firstFreeway].map {
        Milestone(subject: .anywhere, goal: $0)
    }

    /// `region`'s milestones. `routes` are its street file's.
    static func milestones(
        in region: Region,
        routes: [StreetGrid.Route],
        directions: FreewayDirections = .none
    ) -> [Milestone] {
        fixed(in: region) + routes.flatMap { route in
            (directions.routes[route.id] ?? []).map {
                Milestone(
                    subject: .routeDirection(region: region.id, id: route.id, direction: $0.key), goal: .freeway
                )
            } + [Milestone(subject: .route(region: region.id, id: route.id), goal: .freeway)]
        }
    }

    /// The places with a coverage row in Your Blocks: the region's total and
    /// its listed areas, never an unlisted remainder.
    static func places(in region: Region) -> [MilestoneSubject] {
        [.region(region.id)] + region.listedAreas.map { .area(region: region.id, code: $0.code) }
    }

    /// `region`'s milestones that need no street file.
    private static func fixed(in region: Region) -> [Milestone] {
        let covered = places(in: region).flatMap { place in
            [Milestone(subject: place, goal: .firstCounted)]
                + MilestoneTiers.coveragePercents.map { Milestone(subject: place, goal: .percent($0)) }
        }
        let distance: [MilestoneGoal] = switch region.distanceStyle {
        case .blocks: MilestoneTiers.blocks.map { .blocks($0) }
        case .miles: MilestoneTiers.miles.map { .miles($0) }
        }
        return covered + distance.map { Milestone(subject: .region(region.id), goal: $0) }
    }

    /// The milestone `id` names, or `nil` for one this build does not know
    /// (kept in the ledger, not shown: eng E3). Needs no street file, so an
    /// unloaded region's earned freeways still resolve: any route number of
    /// a region that drives is taken as known.
    static func milestone(id: String, in catalog: RegionCatalog = .shipped) -> Milestone? {
        if let match = anywhere.first(where: { $0.id == id }) { return match }
        let parts = id.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard let region = parts.lazy.compactMap({ Int($0) }).first.flatMap({ catalog.region(id: $0) }) else {
            return nil
        }
        if parts[0] == "freeway", region.hasDriving, parts.count >= 3, let route = UInt16(parts[2]) {
            let subject: MilestoneSubject = parts.count == 3
                ? .route(region: region.id, id: route)
                : .routeDirection(region: region.id, id: route, direction: parts[3])
            let candidate = Milestone(subject: subject, goal: .freeway)
            return candidate.id == id ? candidate : nil
        }
        return fixed(in: region).first { $0.id == id }
    }
}
