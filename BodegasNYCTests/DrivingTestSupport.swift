//
//  DrivingTestSupport.swift
//  BodegasNYCTests
//
//  Shared fixtures for driving (#251 PR B): the two made-up regions of
//  `RegionFixtures` with region 2's area taking walking and driving, drives
//  with ride evidence saved on their fixes, a reader for one region's rows
//  of both modes, and real Los Angeles County blocks the made-up drives run
//  along (found with `build/qa/la_find.py` in the PR's worktree and checked
//  by the tests that use them).
//

import Foundation
import SwiftData

@testable import BodegasNYC

enum DrivingFixtures {
    private typealias F = StreetFixtures
    private typealias R = RegionFixtures

    /// Region 2's one area with both modes, code 1 as `Area.lancaster`.
    static let bothModes = Area(code: 1, name: "North", shortName: "NO", modes: [.walking, .driving])

    /// `RegionFixtures.north` with walking and driving: the same id, zone
    /// and bounds (y from 50 m).
    static let north = Region(
        id: 2, name: "North", shortName: "NO", timeZone: R.north.timeZone,
        bounds: R.north.bounds, center: R.north.center, span: 0.2,
        distanceStyle: .miles, streetFile: "north", areas: [bothModes]
    )

    static let catalog = RegionCatalog(regions: [R.south, north])
    static let filters = BlockMatcher.DrivingFilters(region: north)!

    /// A fix `x`, `y` metres from the fixture origin, `seconds` after
    /// `F.baseDate`, its leg's evidence `ride`.
    static func fix(_ x: Double, _ y: Double, _ seconds: TimeInterval, _ ride: RideEvidence = .unknown) -> WalkedPointSnapshot {
        WalkedPointSnapshot(
            coordinate: F.coordinate(x: x, y: y),
            recordedAt: F.baseDate.addingTimeInterval(seconds),
            ride: ride
        )
    }

    /// Fixes along x at height `y` from `fromX` to `toX`, `spacing` metres
    /// apart at `speed` m/s, the first at `startTime`, each marked `ride`
    /// (the first too: it ends the leg before the drive).
    static func drive(
        y: Double,
        from fromX: Double,
        to toX: Double,
        spacing: Double,
        speed: Double,
        startTime: TimeInterval,
        ride: RideEvidence = .automotive
    ) -> [WalkedPointSnapshot] {
        let length = abs(toX - fromX)
        let steps = max(1, Int((length / spacing).rounded(.up)))
        return (0 ... steps).map { step in
            let t = Double(step) / Double(steps)
            return fix(fromX + (toX - fromX) * t, y, startTime + length * t / speed, ride)
        }
    }

    /// `snapshots` marked `ride` (a drive's evidence as a pass saved it).
    static func marked(_ snapshots: [WalkedPointSnapshot], _ ride: RideEvidence) -> [WalkedPointSnapshot] {
        snapshots.map { var fix = $0; fix.ride = ride; return fix }
    }

    /// Saves `snapshots` as unmatched `WalkedPoint`s with their evidence.
    @MainActor
    static func seed(_ snapshots: [WalkedPointSnapshot], in context: ModelContext) throws {
        for snapshot in snapshots {
            let point = WalkedPoint(
                id: snapshot.id,
                latitude: snapshot.coordinate.latitude,
                longitude: snapshot.coordinate.longitude,
                recordedAt: snapshot.recordedAt
            )
            point.ride = snapshot.ride
            context.insert(point)
        }
        try context.save()
    }

    /// An actor over `catalog` (both fixture regions) on `south` and `north`.
    static func actor(
        _ container: ModelContainer,
        catalog: RegionCatalog = DrivingFixtures.catalog,
        south: StreetGrid,
        north: StreetGrid,
        motion: FakeMotionProvider = FakeMotionProvider(),
        rebuildChunkSize: Int = WalkedBlockStore.rebuildChunkSize,
        willCommit: @escaping @Sendable (BlockMatchingActor.CommitPoint) throws -> Void = { _ in }
    ) -> BlockMatchingActor {
        BlockMatchingActor(
            container: container,
            catalog: catalog,
            activityProvider: motion,
            loadGrid: { $0.id == 1 ? south : north },
            onGridLoadFailure: { _ in },
            willCommit: willCommit,
            rebuildChunkSize: rebuildChunkSize
        )
    }

    // MARK: Saved rows by mode

    /// One region's saved rows of both modes as plain values: block and day
    /// block rows keyed with their mode, day metres by mode and day, the
    /// state as `RegionFixtures.Rows` reads it.
    struct ModeRows: Equatable {
        var blocks: [[Int]: Int] = [:]
        var dayBlocks: Set<[Int]> = []
        var days: [[Int]: Double] = [:]
        var state: [Int?]?

        func blocks(_ mode: TravelMode) -> [Int: Int] {
            Dictionary(uniqueKeysWithValues: blocks.filter { $0.key[0] == mode.rawValue }.map { ($0.key[1], $0.value) })
        }

        func walked(_ mode: TravelMode) -> Set<Int> {
            Set(blocks(mode).filter { BlockMatcher.isWalked(mask: UInt16($0.value)) }.keys)
        }

        func meters(_ mode: TravelMode) -> Double {
            days.filter { $0.key[0] == mode.rawValue }.values.reduce(0, +)
        }
    }

    static func rows(_ container: ModelContainer, region: Int) throws -> ModeRows {
        let context = ModelContext(container)
        var rows = ModeRows()
        for row in try context.fetch(FetchDescriptor<RegionBlock>(predicate: #Predicate { $0.region == region })) {
            rows.blocks[[row.mode, row.storedPhysicalID]] = row.storedMask
        }
        for row in try context.fetch(FetchDescriptor<RegionDayBlock>(predicate: #Predicate { $0.region == region })) {
            rows.dayBlocks.insert([row.mode, row.day, row.storedPhysicalID, row.storedMask])
        }
        for row in try context.fetch(FetchDescriptor<RegionDay>(predicate: #Predicate { $0.region == region })) {
            rows.days[[row.mode, row.day]] = row.meters
        }
        let states = try context.fetch(FetchDescriptor<RegionMatchState>(predicate: #Predicate { $0.region == region }))
        rows.state = states.first.map { [$0.datasetStamp, $0.dayIndexVersion, $0.estimatedThroughDay] }
        return rows
    }

    /// `a` and `b` equal with day metres compared to 1e-6 m.
    static func same(_ lhs: ModeRows, _ rhs: ModeRows) -> Bool {
        lhs.blocks == rhs.blocks && lhs.dayBlocks == rhs.dayBlocks && lhs.state == rhs.state
            && Set(lhs.days.keys) == Set(rhs.days.keys)
            && lhs.days.allSatisfy { abs($0.value - (rhs.days[$0.key] ?? .infinity)) < 1e-6 }
    }

    // MARK: Real Los Angeles County blocks

    /// A straight surface street of 13 blocks, 3,053 m, in order, with no
    /// freeway within 30 m; streets parallel to it run 58 to 77 m away
    /// (`parallelStreets`).
    static let longStreet: [UInt32] = [
        141_522_902, 655_821_371, 141_794_141, 141_796_731, 141_522_298, 141_829_130, 241_248_900,
        141_829_217, 241_248_901, 141_522_248, 647_533_096, 142_669_974, 142_669_971
    ]
    /// Blocks parallel to `longStreet`, 58 to 77 m from it.
    static let parallelStreets: [UInt32] = [141_829_225, 141_522_242, 141_842_607, 141_801_743, 141_799_299, 141_522_249]

    /// SR 71, nine blocks of one carriageway, 5,014 m, in order.
    static let freewayCarriageway: [UInt32] = [
        141_729_306, 142_789_797, 642_861_020, 141_813_843, 142_789_170, 142_789_169, 142_789_167, 141_726_020, 141_806_648
    ]

    /// A 270 m frontage street 26 to 29 m from I-10 block 141649555 all along.
    static let frontageStreet: UInt32 = 141_649_387
    static let frontageFreeway: UInt32 = 141_649_555

    /// Two street blocks (209 and 175 m) meeting I-5 block 141516868 (778
    /// m) at right angles, at one node, at 34.48973 N, -118.61906.
    static let crossingStreet: [UInt32] = [141_516_871, 141_516_875]
    static let crossedFreeway: UInt32 = 141_516_868
}
