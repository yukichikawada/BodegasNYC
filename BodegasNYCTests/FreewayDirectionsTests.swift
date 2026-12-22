//
//  FreewayDirectionsTests.swift
//  BodegasNYCTests
//
//  Which way each freeway block runs (#280 PR 0): the bundled sidecars
//  against their street files, every way a sidecar is refused, and the
//  driven share per direction. How direction is derived is tested in
//  `scripts/test_freeway_directions.py`.
//

import Foundation
import Testing

@testable import BodegasNYC

struct FreewayDirectionsTests {
    private typealias D = DrivingFixtures
    private typealias F = StreetFixtures
    private typealias R = RegionFixtures
    private typealias LoadError = FreewayDirections.LoadError

    // MARK: A made-up route

    /// Route 5: 1 and 2 one way, 3 and 4 the other, 5 in neither; 6 is a street.
    private static func smallGrid(stamp: UInt32 = 77) -> StreetGrid {
        func block(_ id: UInt32, _ x: Double, _ y: Double, roadClass: UInt8 = 1) -> StreetGrid.Segment {
            StreetGrid.Segment(
                physicalID: id, areaCode: 1, roadClass: roadClass,
                coordinates: [F.coordinate(x: x, y: y), F.coordinate(x: x + 500, y: y)]
            )
        }
        return StreetGrid(
            datasetStamp: stamp, regionID: 2,
            segments: [
                block(1, 0, 100), block(2, 500, 100), block(3, 0, 130), block(4, 500, 130), block(5, 1_000, 115),
                block(6, 0, 400, roadClass: 0)
            ],
            routes: [StreetGrid.Route(id: 5, name: "I-5", physicalIDs: [1, 2, 3, 4, 5])]
        )
    }

    private static func sidecar(
        magic: String = "MBRD", version: UInt16 = 1, stamp: UInt32 = 77, region: UInt16 = 2,
        routes: [(id: UInt16, directions: [(code: UInt8, blocks: [UInt32])])] = [(5, [(1, [1, 2]), (3, [3, 4])])],
        auxiliary: [UInt32] = [2]
    ) -> Data {
        var data = Data(magic.utf8)
        func append(_ value: some FixedWidthInteger) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        append(version)
        append(stamp)
        append(region)
        append(UInt16(routes.count))
        for route in routes {
            append(route.id)
            append(UInt8(route.directions.count))
            for direction in route.directions {
                append(direction.code)
                append(UInt32(direction.blocks.count))
                direction.blocks.forEach { append($0) }
            }
            append(UInt32(auxiliary.count))
            auxiliary.forEach { append($0) }
        }
        return data
    }

    /// protects=a sidecar made with this street file gives its route's two directions, their blocks and lengths,
    /// and the blocks in neither; fails_when=codes, blocks or lengths are read wrong, or the untold block is lost
    /// or put in a direction; no_claim=a made-up file; the bundled ones are the next test's.
    @Test func aMatchingSidecarGivesEachDirectionsBlocksAndLength() throws {
        let grid = Self.smallGrid()
        let directions = try FreewayDirections(data: Self.sidecar(), grid: grid)
        let route = try #require(directions.route(id: 5))
        #expect(directions.routes.count == 1 && route.name == "I-5")
        #expect(route.directions.map(\.compass) == [.east, .west])
        #expect(route[.east]?.physicalIDs == [1, 2] && route[.west]?.physicalIDs == [3, 4])
        #expect(route[.north] == nil && route.undirectedIDs == [5])
        for direction in route.directions { #expect(abs(direction.meters - 1_000) < 2, "\(direction.meters)") }
    }

    /// protects=E5: a sidecar made with a street file of another stamp gives no direction data at all, both ways
    /// round (old sidecar, old street file); fails_when=a mismatched sidecar is read, in whole or in part;
    /// no_claim=nothing about a sidecar with the right stamp and wrong contents beyond the checks below.
    @Test func aStampMismatchGivesNoDirectionData() {
        #expect(throws: LoadError.stampMismatch(78)) {
            try FreewayDirections(data: Self.sidecar(stamp: 78), grid: Self.smallGrid())
        }
        #expect(throws: LoadError.stampMismatch(77)) {
            try FreewayDirections(data: Self.sidecar(), grid: Self.smallGrid(stamp: 78))
        }
    }

    /// protects=every other malformed sidecar is refused with its own error, and one cut short at any byte never
    /// crashes or loads; fails_when=a bad file loads, traps, or is refused for another reason; no_claim=the listed
    /// faults only; there is no checksum, so blocks swapped between directions would load.
    @Test func malformedSidecarsAreRefused() {
        let grid = Self.smallGrid()
        let cases: [(Data, LoadError)] = [
            (Self.sidecar(magic: "MBRS"), .badMagic),
            (Self.sidecar(version: 2), .unsupportedVersion(2)),
            (Self.sidecar(region: 3), .regionMismatch(3)),
            (Self.sidecar() + Data([0]), .countMismatch),
            (Self.sidecar(routes: [(6, [(1, [1]), (3, [3])])]), .badRoute(6)),
            (Self.sidecar(routes: [(5, [(1, [1]), (3, [3])]), (5, [(1, [2]), (3, [4])])]), .badRoute(5)),
            (Self.sidecar(routes: [(5, [(1, [1, 2])])]), .badDirections(route: 5)),
            (Self.sidecar(routes: [(5, [(1, [1]), (2, [3])])]), .badDirections(route: 5)),
            (Self.sidecar(routes: [(5, [(1, [1]), (4, [3])])]), .badDirections(route: 5)),
            (Self.sidecar(routes: [(5, [(1, [1]), (3, [])])]), .badDirections(route: 5)),
            (Self.sidecar(routes: [(5, [(1, [1, 2]), (3, [2, 3])])]), .badBlock(route: 5, block: 2)),
            (Self.sidecar(routes: [(5, [(1, [1, 6]), (3, [3])])]), .badBlock(route: 5, block: 6)),
            (Self.sidecar(auxiliary: [6]), .badBlock(route: 5, block: 6)),
            (Self.sidecar(auxiliary: [2, 2]), .badBlock(route: 5, block: 2)),
            (Self.sidecar(routes: []), .badRoute(5)),
            (Self.sidecar(auxiliary: [1, 2, 3, 4, 5]), .noMainLanes(route: 5)),
            (Self.sidecar(routes: [(5, [])], auxiliary: [1, 2, 3, 4, 5]), .noMainLanes(route: 5))
        ]
        for (data, error) in cases {
            #expect(throws: error) { try FreewayDirections(data: data, grid: grid) }
        }
        let whole = Self.sidecar()
        for length in 0 ..< whole.count {
            #expect(throws: LoadError.truncated) { try FreewayDirections(data: whole.prefix(length), grid: grid) }
        }
    }

    /// protects=a region whose sidecar is missing, or whose loaded grid has another stamp, gives nil from the
    /// bundle loader, never an error or a crash; fails_when=`load` traps or returns another file's directions;
    /// no_claim=New York City ships no sidecar because it has no freeways, which is the missing case here.
    @Test func aMissingOrMismatchedBundledSidecarIsNil() throws {
        #expect(FreewayDirections.load(.newYorkCity, grid: Self.smallGrid()) == nil)
        #expect(FreewayDirections.load(D.north, grid: Self.smallGrid()) == nil)
        #expect(FreewayDirections.load(.lancaster, grid: Self.smallGrid()) == nil)
        #expect(FreewayDirections.resourceName(streetFile: "la-county-streets") == "la-county-directions")
    }

    /// protects=#280 D6: a route's main lanes are its blocks less the auxiliary ones, with their length and driven
    /// share, the same whether or not the route has directions; fails_when=a route without directions is refused or
    /// loses its auxiliary set, an auxiliary block counts, or an undirected block (5) does not; no_claim=made-up
    /// roads; which blocks are side roadways is the script's.
    @Test(arguments: [true, false])
    func mainLanesLeaveOutAuxiliaryBlocks(_ directed: Bool) throws {
        let grid = Self.smallGrid()
        let data = directed ? Self.sidecar() : Self.sidecar(routes: [(5, [])])
        let directions = try FreewayDirections(data: data, grid: grid)
        let route = try #require(directions.route(id: 5))
        #expect(route.directions.count == (directed ? 2 : 0) && route.undirectedIDs == (directed ? [5] : [1, 2, 3, 4, 5]))
        #expect(route.auxiliaryIDs == [2] && route.mainLaneIDs == [1, 3, 4, 5])
        #expect(abs(route.mainLaneMeters - 2_000) < 4, "\(route.mainLaneMeters)")
        let progress = directions.mainLaneProgress(driven: [1: 0x3FF, 2: 0x3FF, 5: 0b1_1111, 6: 0x3FF], grid: grid)
        #expect(progress.map(\.routeID) == [5] && abs(progress[0].share - 0.375) < 0.001, "\(progress)")
    }

    // MARK: The bundled sidecars

    /// protects=#280 D6 on the shipped files: every route of each region, the six without directions included, has
    /// main lanes and an auxiliary set that are disjoint and together its blocks; the routes with auxiliary blocks are
    /// the eight known ones; every main lane driven reads as the whole denominator; and the I-10's main lanes alone are
    /// under 95% of its whole length (the busway is why D6 exists); fails_when=a route is missing, a block is in both
    /// sets or neither, or the busway counts again; no_claim=that each side roadway is one on the ground.
    @Test(arguments: [
        (Region.lancaster, [UInt16(5), 10]),
        (Region.bayArea, [24, 80, 85, 87, 101, 580])
    ])
    func bundledMainLanesAndAuxiliaryBlocksMakeUpEachRoute(_ region: Region, _ withAuxiliary: [UInt16]) throws {
        let grid = try StreetGridLoader.shared.grid(for: region.id)
        let directions = try #require(FreewayDirections.load(region, grid: grid))
        #expect(directions.routes.map(\.id) == grid.routes.map(\.id).sorted())
        #expect(directions.routes.filter { !$0.auxiliaryIDs.isEmpty }.map(\.id) == withAuxiliary)
        var driven: [UInt32: UInt16] = [:]
        for route in directions.routes {
            let whole = try #require(grid.routes.first { $0.id == route.id })
            #expect(Set(route.mainLaneIDs).isDisjoint(with: route.auxiliaryIDs), "\(route.name)")
            #expect((route.mainLaneIDs + route.auxiliaryIDs).sorted() == whole.physicalIDs.sorted(), "\(route.name)")
            for block in route.mainLaneIDs { driven[block] = 0x3FF }
            if region == .lancaster, route.id == 10 {
                let total = whole.physicalIDs.reduce(0.0) { $0 + grid.length(of: grid.index(ofPhysicalID: $1)!) }
                #expect(route.mainLaneMeters < total * 0.95, "\(route.mainLaneMeters) of \(total)")
            }
        }
        for progress in directions.mainLaneProgress(driven: driven, grid: grid) {
            #expect(abs(progress.share - 1) < 1e-9, "\(progress)")
        }
    }

    /// protects=the shipped sidecars: each loads against its bundled street file (the stamps match), every
    /// directed block is a freeway block of exactly one direction of one route, both directions and the untold
    /// blocks make up the route's blocks and its length to 1 m, at most 2% of a listed route's length is untold,
    /// its two directions are within 10% of each other, and the routes with no direction data are the six known
    /// ones; fails_when=a street file is rebuilt without its sidecar, a block is in two directions, or a route's
    /// data drops under the spec's line; no_claim=that a block's direction is the right one (synthetic roads in
    /// the script's tests; Caltrans's postmiles in `scripts/check-freeway-directions.py`).
    @Test(arguments: [
        (Region.lancaster, [UInt16(47)]),
        (Region.bayArea, [4, 80, 160, 205, 980])
    ])
    func bundledDirectionsCoverTheirRoutes(_ region: Region, _ without: [UInt16]) throws {
        let grid = try StreetGridLoader.shared.grid(for: region.id)
        let directions = try #require(FreewayDirections.load(region, grid: grid))
        #expect(directions.routes.filter(\.directions.isEmpty).map(\.id) == without)
        var seen: Set<UInt32> = []
        for route in directions.routes where !route.directions.isEmpty {
            let whole = try #require(grid.routes.first { $0.id == route.id })
            let blocks = route.directions.flatMap(\.physicalIDs)
            #expect(blocks.allSatisfy { seen.insert($0).inserted }, "\(route.name): a block twice")
            #expect((blocks + route.undirectedIDs).sorted() == whole.physicalIDs.sorted(), "\(route.name)")
            func meters(_ ids: [UInt32]) -> Double {
                ids.reduce(0) { $0 + grid.length(of: grid.index(ofPhysicalID: $1)!) }
            }
            let total = meters(whole.physicalIDs), untold = meters(route.undirectedIDs)
            let lengths = route.directions.map(\.meters)
            #expect(abs(lengths.reduce(untold, +) - total) < 1, "\(route.name)")
            #expect(untold <= total * 0.02, "\(route.name): \(untold) m of \(total) untold")
            #expect(lengths.max()! - lengths.min()! <= lengths.max()! * 0.1, "\(route.name): \(lengths)")
        }
    }

    // MARK: Driven share

    /// protects=the share counts driven tenths of each block's length over the direction's whole length, per
    /// direction, and ignores the route's untold blocks and streets; fails_when=tenths are rounded to blocks, a
    /// side is credited with the other's, or the untold block counts; no_claim=made-up masks.
    @Test func theShareIsDrivenTenthsOfTheDirection() throws {
        let grid = Self.smallGrid()
        let directions = try FreewayDirections(data: Self.sidecar(), grid: grid)
        let progress = directions.progress(driven: [1: 0x3FF, 2: 0b1_1111, 3: 0b1, 5: 0x3FF, 6: 0x3FF], grid: grid)
        #expect(progress.map(\.compass) == [.east, .west] && progress.allSatisfy { $0.routeID == 5 })
        #expect(abs(progress[0].share - 0.75) < 0.001 && abs(progress[1].share - 0.05) < 0.001, "\(progress)")
        #expect(directions.progress(driven: [:], grid: grid).allSatisfy { $0.share == 0 })
    }

    /// protects=a made-up drive along 5 km of one carriageway, SR 71 running on into SR 57, both northbound, credits
    /// those two northbound directions only: together at least 95% of the driven blocks' length, their southbound
    /// sides at most 1% of it, and no other direction anything; fails_when=the sidecar splits one carriageway
    /// between two directions, or the matcher credits the opposite one; no_claim=fixes on the centreline; real GPS
    /// drifts up to the other side (D2's replay of recorded drives, local only).
    @Test func aOneWayDriveCreditsOneDirection() throws {
        let region = Region.lancaster
        let grid = try StreetGridLoader.shared.grid(for: region.id)
        let directions = try #require(FreewayDirections.load(region, grid: grid))
        let fixes = D.marked(
            R.centrelineWalk(D.freewayCarriageway, grid: grid, start: F.baseDate, speed: 29, interval: 45.0 / 29),
            .automotive
        )
        let masks = BlockMatcher.matchByDay(
            fixes, grid: grid, timeZone: region.timeZone, filter: .walking(in: region),
            driving: BlockMatcher.DrivingFilters(region: region)
        ).driven.masks
        let progress = directions.progress(driven: masks, grid: grid)
        func driven(_ compass: CompassDirection) -> [UInt16: Double] {
            let touched = progress.filter { $0.compass == compass && $0.drivenTenthMeters > 0 }
            return Dictionary(uniqueKeysWithValues: touched.map { ($0.routeID, $0.drivenTenthMeters) })
        }
        let length = D.freewayCarriageway.reduce(0.0) { $0 + grid.length(of: grid.index(ofPhysicalID: $1)!) }
        let north = driven(.north), south = driven(.south)
        #expect(Set(north.keys) == [57, 71] && north.values.reduce(0, +) >= length * 0.95, "\(north) of \(length)")
        #expect(Set(south.keys).isSubset(of: [57, 71]) && south.values.reduce(0, +) <= length * 0.01, "\(south)")
        #expect(driven(.east).isEmpty && driven(.west).isEmpty)
    }

    /// protects=what the sidecar costs: each bundled one loads in under 1 s in a Debug test run, and the block ids in
    /// all the arrays it keeps (directions, undirected, auxiliary, main lanes) are under 1 MB; time and bytes are
    /// printed (`DIRECTIONS`); fails_when=a load takes 1 s or more, or those ids reach 1 MB; no_claim=device or
    /// Release time, resident memory, or anything the value might hold besides those arrays.
    @Test(arguments: [Region.lancaster, .bayArea])
    func loadingIsCheap(_ region: Region) throws {
        let grid = try StreetGridLoader.shared.grid(for: region.id)
        let clock = ContinuousClock()
        let start = clock.now
        let directions = try #require(FreewayDirections.load(region, grid: grid))
        let took = clock.now - start
        let ids = directions.routes.reduce(0) { sum, route in
            sum + route.undirectedIDs.count + route.auxiliaryIDs.count + route.mainLaneIDs.count
                + route.directions.reduce(0) { $0 + $1.physicalIDs.count }
        }
        let bytes = ids * MemoryLayout<UInt32>.stride
        print("DIRECTIONS \(region.streetFile): \(took), \(directions.routes.count) routes, \(ids) ids, \(bytes) bytes")
        #expect(took < .seconds(1) && bytes < 1_048_576)
    }
}
