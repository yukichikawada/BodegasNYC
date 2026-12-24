//
//  RegionTestSupport.swift
//  BodegasNYCTests
//
//  Shared fixtures for matching per region (#249 PR 2): two made-up regions
//  10 m apart around the street fixtures' Midtown origin, a reader for one
//  region's saved rows, a walk along the centrelines of real Lancaster
//  blocks, and a street loader that counts parses per region.
//

import Foundation
import SwiftData

@testable import BodegasNYC

enum RegionFixtures {
    private typealias F = StreetFixtures

    /// The fixture plane's box from `south` to `north` metres, x from -300
    /// to 300 m.
    static func bounds(south: Double, north: Double) -> RegionBounds {
        let southWest = F.coordinate(x: -300, y: south)
        let northEast = F.coordinate(x: 300, y: north)
        return RegionBounds(
            minLatitude: southWest.latitude,
            maxLatitude: northEast.latitude,
            minLongitude: southWest.longitude,
            maxLongitude: northEast.longitude
        )
    }

    /// Region 1, y up to 40 m: New York's zone, block 10 along y = 0 from
    /// x = 0 to 100.
    static let south = Region(
        id: 1, name: "South", shortName: "SO", timeZone: .newYork,
        bounds: bounds(south: -300, north: 40), center: F.coordinate(x: 0, y: 0), span: 0.2,
        distanceStyle: .blocks, streetFile: "south", areas: [.manhattan]
    )

    /// Region 2, y from 50 m: Los Angeles' zone, block 20 along y = 80 from
    /// x = 0 to 100. Between the two, y 40 to 50 m, is in no region.
    static let north = Region(
        id: 2, name: "North", shortName: "NO", timeZone: TimeZone(identifier: "America/Los_Angeles")!,
        bounds: bounds(south: 50, north: 300), center: F.coordinate(x: 0, y: 100), span: 0.2,
        distanceStyle: .miles, streetFile: "north", areas: [.lancaster]
    )

    static let catalog = RegionCatalog(regions: [south, north])

    static func southGrid(stamp: UInt32 = 1) -> StreetGrid {
        StreetGrid(datasetStamp: stamp, regionID: 1, segments: [F.segment(10, [(0, 0), (100, 0)])])
    }

    static func northGrid(stamp: UInt32 = 2) -> StreetGrid {
        StreetGrid(datasetStamp: stamp, regionID: 2, segments: [F.segment(20, [(0, 80), (100, 80)], area: .lancaster)])
    }

    /// A fix `x`, `y` metres from the origin, `seconds` after `F.baseDate`.
    static func fix(_ x: Double, _ y: Double, _ seconds: TimeInterval) -> WalkedPointSnapshot {
        WalkedPointSnapshot(coordinate: F.coordinate(x: x, y: y), recordedAt: F.baseDate.addingTimeInterval(seconds))
    }

    /// An actor over the two fixture regions.
    static func actor(
        _ container: ModelContainer,
        motion: FakeMotionProvider = FakeMotionProvider(),
        northStamp: UInt32 = 2
    ) -> BlockMatchingActor {
        BlockMatchingActor(
            container: container,
            catalog: catalog,
            activityProvider: motion,
            loadGrid: { $0.id == 1 ? southGrid() : northGrid(stamp: northStamp) },
            onGridLoadFailure: { _ in }
        )
    }

    // MARK: Saved rows

    /// One region's saved walking rows as plain values.
    struct Rows: Equatable {
        var blocks: [Int: Int] = [:]
        var dayBlocks: Set<[Int]> = []
        var days: [Int: Double] = [:]
        /// Stamp, day index version, estimate day; `nil` with no state.
        var state: [Int?]?

        var walkedIDs: Set<Int> {
            Set(blocks.filter { BlockMatcher.isWalked(mask: UInt16($0.value)) }.keys)
        }
    }

    static func rows(_ container: ModelContainer, region: Int) throws -> Rows {
        let context = ModelContext(container)
        var rows = Rows()
        for row in try context.fetch(FetchDescriptor<RegionBlock>(predicate: #Predicate { $0.region == region })) {
            rows.blocks[row.storedPhysicalID] = row.storedMask
        }
        for row in try context.fetch(FetchDescriptor<RegionDayBlock>(predicate: #Predicate { $0.region == region })) {
            rows.dayBlocks.insert([row.day, row.storedPhysicalID, row.storedMask])
        }
        for row in try context.fetch(FetchDescriptor<RegionDay>(predicate: #Predicate { $0.region == region })) {
            rows.days[row.day] = row.meters
        }
        let states = try context.fetch(FetchDescriptor<RegionMatchState>(predicate: #Predicate { $0.region == region }))
        rows.state = states.first.map { [$0.datasetStamp, $0.dayIndexVersion, $0.estimatedThroughDay] }
        return rows
    }

    static func summary(_ outcome: BlockMatchingActor.Outcome) -> WalkedSummary? {
        if case .updated(let summary, _) = outcome { return summary }
        return nil
    }

    // MARK: Lancaster

    /// A loader that parses region 1 as the corner fixture grid (fast) and
    /// every other region from the bundle, counting parses per region. What
    /// is counted is this loader's calls; the grid it hands back is the
    /// process's one parse of that file (2 s each in a Debug build, #311).
    static func countingLoader() -> StreetGridLoader {
        StreetGridLoader { id in id == 1 ? F.cornerGrid() : try StreetGridLoader.shared.grid(for: id) }
    }

    /// The real catalog's actor on `loader`.
    static func shippedActor(
        _ container: ModelContainer,
        loader: StreetGridLoader,
        motion: FakeMotionProvider = FakeMotionProvider()
    ) -> BlockMatchingActor {
        BlockMatchingActor(
            container: container,
            activityProvider: motion,
            loadGrid: { try loader.grid(for: $0.id) },
            onGridLoadFailure: { _ in }
        )
    }

    /// Ten consecutive blocks of one east-west Lancaster street at about
    /// 34.6677 N, from -118.1236 to -118.1093 (1,436 m, blocks of 92 to
    /// 253 m), in order: straight (each block's ends at most 1% shorter
    /// than its centreline, under 10 degrees between blocks), and away from
    /// the junctions no other block runs within 30 m of it (checked against
    /// `la-county-streets.bin`; none of the 48 shared-end-point groups or
    /// the near-duplicate pair is on it).
    static let lancasterStreet: [UInt32] = [
        141_846_752, 141_527_010, 141_527_012, 141_527_014, 141_527_724,
        141_527_726, 141_843_790, 647_695_766, 141_832_969, 651_504_172
    ]

    /// A walk along the centrelines of `blocks`, joined end to end in the
    /// given order, at `speed` m/s with a fix every `interval` seconds (AC
    /// 7: 1.4 m/s, 5 s), the first at `start`. The last fix is the path's
    /// end, `stopAfter` metres in when given.
    static func centrelineWalk(
        _ blocks: [UInt32],
        grid: StreetGrid,
        start: Date,
        speed: Double = 1.4,
        interval: TimeInterval = 5,
        stopAfter: Double? = nil
    ) -> [WalkedPointSnapshot] {
        let path = joinedPath(blocks, grid: grid)
        let step = speed * interval
        var lengths = [0.0]
        for (from, to) in zip(path, path.dropFirst()) {
            lengths.append(lengths[lengths.count - 1] + BlockMatcher.distance(from, to))
        }
        let total = min(stopAfter ?? .infinity, lengths[lengths.count - 1])
        var fixes: [WalkedPointSnapshot] = []
        var along = 0.0
        var edge = 0
        while true {
            let at = min(along, total)
            while edge < path.count - 2, lengths[edge + 1] < at { edge += 1 }
            let span = lengths[edge + 1] - lengths[edge]
            let fraction = span > 0 ? (at - lengths[edge]) / span : 0
            let from = path[edge], to = path[edge + 1]
            fixes.append(WalkedPointSnapshot(
                coordinate: Coordinate(
                    latitude: from.latitude + (to.latitude - from.latitude) * fraction,
                    longitude: from.longitude + (to.longitude - from.longitude) * fraction
                ),
                recordedAt: start.addingTimeInterval(at / speed)
            ))
            guard at < total else { return fixes }
            along += step
        }
    }

    /// The blocks' vertices end to end, each block turned to start where
    /// the previous one ended.
    private static func joinedPath(_ blocks: [UInt32], grid: StreetGrid) -> [Coordinate] {
        let lines = blocks.map { grid.polyline(for: grid.index(ofPhysicalID: $0)!) }
        var path: [Coordinate] = []
        for (index, original) in lines.enumerated() {
            var line = original
            if let last = path.last {
                if BlockMatcher.distance(line[line.count - 1], last) < BlockMatcher.distance(line[0], last) {
                    line.reverse()
                }
                path += line.dropFirst()
            } else if index + 1 < lines.count {
                let next = lines[index + 1]
                let nearEnd = min(BlockMatcher.distance(line[line.count - 1], next[0]),
                                  BlockMatcher.distance(line[line.count - 1], next[next.count - 1]))
                let nearStart = min(BlockMatcher.distance(line[0], next[0]),
                                    BlockMatcher.distance(line[0], next[next.count - 1]))
                if nearStart < nearEnd { line.reverse() }
                path = line
            } else {
                path = line
            }
        }
        return path
    }
}
