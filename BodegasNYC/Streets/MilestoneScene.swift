import CoreGraphics
import Foundation

/// What the milestone screen draws behind its medal (#280 PR 3, design DS3):
/// a place's blocks in the order they light up (a neighborhood's walked ones
/// only, #297), or a freeway's line. Decorative: no text on the screen comes
/// from it, and none says it is every block (past `maxLines` it is a sample).
nonisolated struct MilestoneScene: Sendable, Equatable {
    nonisolated struct Line: Sendable, Equatable {
        let coordinates: [Coordinate]
        /// Driven and not walked: gold.
        let isDriven: Bool
        /// 0 at the first block walked there to 1 at the farthest.
        let order: Double
    }

    nonisolated struct Bounds: Sendable, Equatable {
        var south = Double.infinity, north = -Double.infinity
        var west = Double.infinity, east = -Double.infinity

        init() {}

        init(_ region: RegionBounds) {
            south = region.minLatitude
            north = region.maxLatitude
            west = region.minLongitude
            east = region.maxLongitude
        }

        var isEmpty: Bool { south > north }

        mutating func add(_ point: Coordinate) {
            south = min(south, point.latitude)
            north = max(north, point.latitude)
            west = min(west, point.longitude)
            east = max(east, point.longitude)
        }
    }

    /// The map layer's own limit on lines.
    static let maxLines = WalkedOverlay.maxVisibleRuns
    /// About how many of a place's blocks are read to find its extent.
    private static let boundsSample = 10_000

    /// What the camera fits: the whole place for a share of it (its outline
    /// for a neighborhood), else what is drawn.
    let bounds: Bounds
    let lines: [Line]

    /// `nil` when there is nothing to draw.
    ///
    /// - Parameter first: the first block counted there, where the wave
    ///   starts; the lowest id when no day shows one.
    init?(
        _ milestone: Milestone, grid: StreetGrid, neighborhoods: NeighborhoodBlocks? = nil,
        walked: Set<UInt32>, driven: Set<UInt32>, first: UInt32?
    ) {
        var bounds = Bounds()
        switch milestone.subject {
        case .route(_, let id), .routeDirection(_, let id, _):
            let blocks = grid.routes.first { $0.id == id }?.physicalIDs ?? []
            // Chained, so the line has no gap at any zoom.
            lines = WalkedOverlay.runs(walkedIDs: Set(blocks), grid: grid).prefix(Self.maxLines).map {
                Line(coordinates: WalkedOverlay.simplified($0.coordinates), isDriven: true, order: 0)
            }
        case .area, .region, .anywhere, .neighborhood:
            let isInside = Self.isInside(milestone.subject, grid: grid, neighborhoods: neighborhoods)
            lines = Self.blocks(where: isInside, grid: grid, walked: walked, driven: driven, first: first)
            if case .neighborhood(_, let code) = milestone.subject {
                neighborhoods?.neighborhoods.neighborhood(code: code)?.outline.joined().forEach { bounds.add($0) }
            } else if case .percent = milestone.goal {
                bounds = Self.bounds(where: isInside, grid: grid)
            }
        }
        guard !lines.isEmpty else { return nil }
        if bounds.isEmpty { lines.forEach { $0.coordinates.forEach { bounds.add($0) } } }
        self.bounds = bounds
    }

    /// Whether a street block of the grid, by its index, counts for a share
    /// of `subject`: any for a region; none for a neighborhood not known.
    static func isInside(
        _ subject: MilestoneSubject, grid: StreetGrid, neighborhoods: NeighborhoodBlocks?
    ) -> (Int) -> Bool {
        switch subject {
        case .area(_, let code): return { grid.areaCode(for: $0) == code }
        case .neighborhood(_, let code):
            guard let neighborhoods, let position = neighborhoods.neighborhoods.position(of: code) else {
                return { _ in false }
            }
            return { neighborhoods.holds(segment: $0, at: position) }
        case .anywhere, .region, .route, .routeDirection: return { _ in true }
        }
    }

    /// The street blocks `isInside`, nearest the first first, sampled evenly
    /// past `maxLines`.
    private static func blocks(
        where isInside: (Int) -> Bool, grid: StreetGrid, walked: Set<UInt32>, driven: Set<UInt32>, first: UInt32?
    ) -> [Line] {
        struct Block {
            let id: UInt32
            let index: Int
            let start: Coordinate
        }
        let found = walked.union(driven).sorted().compactMap { id -> Block? in
            guard let index = grid.index(ofPhysicalID: id), grid.roadClass(for: index) == StreetGrid.streetClass,
                  isInside(index), let start = grid.polyline(for: index).first else { return nil }
            return Block(id: id, index: index, start: start)
        }
        guard let origin = found.first(where: { $0.id == first }) ?? found.first else { return [] }
        let ordered = found.map { (block: $0, meters: BlockMatcher.distance(origin.start, $0.start)) }
            .sorted { ($0.meters, $0.block.id) < ($1.meters, $1.block.id) }
        let farthest = max(ordered.last?.meters ?? 0, 1)
        let step = (ordered.count + maxLines - 1) / maxLines
        return stride(from: 0, to: ordered.count, by: step).map { position in
            let (block, meters) = ordered[position]
            return Line(
                coordinates: WalkedOverlay.simplified(grid.polyline(for: block.index)),
                isDriven: !walked.contains(block.id),
                order: meters / farthest
            )
        }
    }

    private static func bounds(where isInside: (Int) -> Bool, grid: StreetGrid) -> Bounds {
        var bounds = Bounds()
        let blocks = (0 ..< grid.segmentCount).filter {
            grid.roadClass(for: $0) == StreetGrid.streetClass && isInside($0)
        }
        for position in stride(from: 0, to: blocks.count, by: max(1, blocks.count / boundsSample)) {
            grid.polyline(for: blocks[position]).first.map { bounds.add($0) }
        }
        return bounds
    }
}

// The scene is read by region off the main actor, like every other.
extension BlockMatchingActor {
    /// `milestone`'s scene, after any pass already queued; `nil` when its
    /// region's streets do not load or nothing is there to draw. It leaves
    /// nothing behind: a region loaded only for this is let go again, and
    /// the day rows it reads are not kept.
    func milestoneScene(for milestone: Milestone) async -> MilestoneScene? {
        guard let regionID = milestone.subject.regionID else { return nil }
        return await enqueue { actor in
            let wasLoaded = actor.stores[regionID] != nil
            let wasParsed = StreetGridLoader.shared.loadedGrid(for: regionID) != nil
            defer {
                if !wasLoaded { actor.releaseStore(regionID: regionID) }
                if !wasParsed { StreetGridLoader.shared.forget(regionID) }
            }
            guard let store = actor.prepareStore(regionID: regionID),
                  let summary = try? store.summary() else { return nil }
            // What the milestone counted: driven blocks only where a share does.
            var driven: Set<UInt32> = []
            if case .percent = milestone.goal, store.region.hasDriving { driven = summary.drivenIDs }
            var neighborhoods: NeighborhoodBlocks?
            if case .neighborhood = milestone.subject {
                neighborhoods = actor.milestoneCache.regions[regionID]?.neighborhoods ?? NeighborhoodBlocks(
                    actor.milestones?.neighborhoods(store.region, store.grid), grid: store.grid
                )
            }
            var first: UInt32?
            switch milestone.subject {
            case .route, .routeDirection: break
            case .area, .region, .anywhere, .neighborhood:
                let modes: [TravelMode] = driven.isEmpty ? [.walking] : [.walking, .driving]
                let isInside = MilestoneScene.isInside(
                    milestone.subject, grid: store.grid, neighborhoods: neighborhoods
                )
                first = Self.firstBlock(where: isInside, in: store, modes: modes)
            }
            return MilestoneScene(
                milestone, grid: store.grid, neighborhoods: neighborhoods,
                walked: summary.walkedIDs, driven: driven, first: first
            )
        }
    }

    /// The lowest block first covered on the earliest day that covers one,
    /// by the day rows: those in memory if a screen has loaded them, else
    /// read here and dropped.
    private static func firstBlock(
        where isInside: (Int) -> Bool, in store: WalkedBlockStore, modes: [TravelMode]
    ) -> UInt32? {
        guard let rows = try? store.days ?? store.loadDays() else { return nil }
        let grid = store.grid
        func counts(_ id: UInt32) -> Bool {
            guard let index = grid.index(ofPhysicalID: id),
                  grid.roadClass(for: index) == StreetGrid.streetClass else { return false }
            return isInside(index)
        }
        let firsts = modes.compactMap { mode -> (day: WalkedDayKey, id: UInt32)? in
            let masks = rows[mode]?.masks ?? [:]
            var running: [UInt32: UInt16] = [:]
            for day in masks.keys.sorted() {
                var covered: UInt32?
                for (id, mask) in masks[day] ?? [:] where counts(id) {
                    running[id, default: 0] |= mask
                    if BlockMatcher.isWalked(mask: running[id] ?? 0) { covered = min(covered ?? id, id) }
                }
                if let covered { return (day, covered) }
            }
            return nil
        }
        return firsts.min { $0.day < $1.day }?.id
    }
}
