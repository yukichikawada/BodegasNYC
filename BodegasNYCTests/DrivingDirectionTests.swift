//
//  DrivingDirectionTests.swift
//  BodegasNYCTests
//
//  #278: a driven sample snaps only to a road edge running within 45
//  degrees of its leg, either way along it, so a road the drive only
//  crosses gets no tenth. Made-up drives along real Los Angeles County roads
//  (found with a script over the bundled street file, away from Lancaster):
//  I-405 across I-110, a surface street across its cross streets, a corner,
//  and a curved stretch of I-110, each also matched as before #278
//  (`ReferenceMatcher` with `directionCheck: false`); the check's own
//  limits on made-up geometry.
//

import Foundation
import Testing

@testable import BodegasNYC

struct DrivingDirectionTests {
    private static func countyGrid() throws -> StreetGrid {
        try StreetGridLoader.shared.grid(for: Region.lancaster.id)
    }

    private static let walking = SegmentFilter.walking(in: .lancaster)
    private static let driving = BlockMatcher.DrivingFilters(region: .lancaster)!

    // MARK: Real Los Angeles County roads

    /// One I-405 carriageway in Carson, 2,704 m over six blocks, through its interchange with I-110 (the
    /// freeways cross on different levels; TIGER joins their edges at nodes) and across two surface streets.
    private static let i405AcrossI110: [UInt32] = [
        241_199_086, 241_197_169, 241_197_196, 241_197_200, 241_197_241, 241_196_978
    ]

    /// A straight north-south street in Long Beach, 12 blocks, 2,338 m (101 to 217 m each), crossed at every
    /// node by east-west streets 85 to 89 m long; the parallel streets are 87 m away.
    private static let longBeachStreet: [UInt32] = [
        141_684_707, 141_684_567, 141_684_562, 141_684_550, 141_684_546, 141_684_512,
        141_684_507, 141_684_494, 141_683_976, 141_683_972, 141_683_966, 141_683_962
    ]

    /// The street's first two blocks northward (101 and 212 m), then right onto an east-west street for three
    /// blocks (87, 84 and 87 m).
    private static let corner: [UInt32] = [141_684_707, 141_684_567, 141_684_566, 141_684_590, 141_684_594]

    /// One I-110 carriageway along the Arroyo Seco (the Pasadena Freeway), 4,718 m over seven blocks, turning
    /// about 100 degrees within a kilometre.
    private static let arroyoSeco: [UInt32] = [
        141_758_252, 639_054_273, 141_614_292, 141_615_168, 142_666_382, 141_615_418, 141_615_488
    ]

    /// A drive along `blocks` at `speed` m/s with a fix every `interval` s, every leg marked automotive.
    private static func drive(
        _ blocks: [UInt32], _ grid: StreetGrid, speed: Double, interval: TimeInterval
    ) -> [WalkedPointSnapshot] {
        let fixes = RegionFixtures.centrelineWalk(
            blocks, grid: grid, start: StreetFixtures.baseDate, speed: speed, interval: interval
        )
        return DrivingFixtures.marked(fixes, .automotive)
    }

    /// The driven masks `fixes` make now and before #278. Now's equal the reference loop's with the check
    /// (#278 AC 5, on real roads).
    private static func driven(
        _ fixes: [WalkedPointSnapshot], _ grid: StreetGrid
    ) -> (now: [UInt32: UInt16], before: [UInt32: UInt16]) {
        let zone = Region.lancaster.timeZone
        let now = BlockMatcher.matchByDay(fixes, grid: grid, timeZone: zone, filter: walking, driving: driving)
            .driven.masks
        func reference(_ check: Bool) -> [UInt32: UInt16] {
            ReferenceMatcher.matchByDay(
                fixes, grid: grid, activity: .unavailable, timeZone: zone, inRegion: nil, filter: walking,
                driving: driving, directionCheck: check
            ).driven.masks
        }
        #expect(now == reference(true), "the matcher and the reference loop agree")
        return (now, reference(false))
    }

    private static func credited(_ masks: [UInt32: UInt16]) -> Set<UInt32> {
        Set(masks.filter { BlockMatcher.isWalked(mask: $0.value) }.keys)
    }

    /// The blocks of `masks` outside `blocks`, with their tenths, for messages.
    private static func others(_ masks: [UInt32: UInt16], _ blocks: [UInt32]) -> [UInt32: [Int]] {
        masks.filter { !blocks.contains($0.key) }.mapValues { BlockMatcher.bins(of: $0) }
    }

    private static func isFreeway(_ id: UInt32, _ grid: StreetGrid) -> Bool {
        grid.roadClass(for: grid.index(ofPhysicalID: id)!) == StreetGrid.freewayClass
    }

    /// protects=#278 AC 4 (a freeway crossed): made-up drives along one I-405 carriageway through its I-110
    /// interchange, at 29 m/s with a fix every 45 m and every 2 s, at 13 m/s every 45 m and in a 5 m/s jam every
    /// 15 m, credit the six I-405 blocks whole and no tenth of anything else: no I-110 block, no street crossing
    /// the 405 there; before #278 the fast drive set a tenth of I-110; fails_when=a driven sample snaps to a road
    /// it only crosses; no_claim=centreline fixes; the crossing is a node in the file, as every crossing is.
    @Test func aDriveAlongI405AcrossI110SetsNoTenthOfIt() throws {
        let grid = try Self.countyGrid()
        let crossed = try #require(grid.routes.first { $0.name == "I-110" }).physicalIDs
        let route = Self.i405AcrossI110
        for (speed, interval) in [(29.0, 45.0 / 29), (29, 2), (13, 45.0 / 13), (5, 3)] {
            let (now, before) = Self.driven(Self.drive(route, grid, speed: speed, interval: interval), grid)
            #expect(Self.credited(now) == Set(route), "\(speed) m/s")
            #expect(Self.others(now, route).isEmpty, "\(speed) m/s: \(Self.others(now, route))")
            #expect(crossed.allSatisfy { now[$0] == nil })
            if interval == 45.0 / 29 {
                #expect(crossed.contains { before[$0] != nil }, "the fixture comes within 30 m of I-110")
            }
        }
        #expect(route.allSatisfy { Self.isFreeway($0, grid) })
    }

    /// protects=#278 AC 4 (cross streets): made-up drives along 2.3 km of one Long Beach street (12 blocks) at
    /// 13 m/s every 2 s and every 45 m, at 20 m/s and at 5 m/s every 15 m credit the street's blocks whole and no
    /// tenth of anything else, so none of the cross streets at its intersections; before #278 they set tenths
    /// on cross streets; fails_when=a cross street gets a tenth, or a block of the street is lost;
    /// no_claim=centreline fixes, so a real lane's offset is not modelled.
    @Test func aDriveAlongAStreetSetsNoTenthOfItsCrossStreets() throws {
        let grid = try Self.countyGrid()
        let street = Self.longBeachStreet
        var crossTenthsBefore = 0
        for (speed, interval) in [(13.0, 2.0), (13, 45.0 / 13), (20, 2), (5, 3)] {
            let (now, before) = Self.driven(Self.drive(street, grid, speed: speed, interval: interval), grid)
            #expect(Self.credited(now) == Set(street), "\(speed) m/s")
            #expect(Self.others(now, street).isEmpty, "\(speed) m/s: \(Self.others(now, street))")
            crossTenthsBefore += Self.others(before, street).values.reduce(0) { $0 + $1.count }
        }
        print("#278: the street drives set \(crossTenthsBefore) cross-street tenths before the direction check")
        #expect(crossTenthsBefore > 0, "the fixture's cross streets are within reach")
        let length = street.reduce(0.0) { $0 + grid.length(of: grid.index(ofPhysicalID: $1)!) }
        #expect(length > 2_300 && !street.contains { Self.isFreeway($0, grid) })
    }

    /// protects=#278 AC 4 (a corner): made-up drives that turn a right-angle corner from one Long Beach street
    /// onto another, at 13 m/s every 2 s and every 45 m (the leg across the corner cuts it at about 45 degrees to
    /// both), at 8 m/s and at 5 m/s every 15 m, credit both streets' blocks whole, the same blocks as before
    /// #278; fails_when=the direction check costs a turned street a block; no_claim=a sharp corner on centreline
    /// fixes; a tenth of a block beyond the corner may be set by the leg across it, as before.
    @Test func aDriveTurningACornerCreditsBothStreetsWhole() throws {
        let grid = try Self.countyGrid()
        for (speed, interval) in [(13.0, 2.0), (13, 45.0 / 13), (8, 15.0 / 8), (5, 3)] {
            let (now, before) = Self.driven(Self.drive(Self.corner, grid, speed: speed, interval: interval), grid)
            let tenths = Self.corner.map { now[$0].map { BlockMatcher.bins(of: $0) } ?? [] }
            #expect(Self.credited(now).isSuperset(of: Self.corner), "\(speed) m/s: \(tenths)")
            #expect(Self.credited(now) == Self.credited(before), "\(speed) m/s")
        }
        // The fixture turns a right angle: the second block's direction against the third's.
        func direction(_ id: UInt32) -> (x: Double, y: Double) {
            let line = grid.polyline(for: grid.index(ofPhysicalID: id)!)
            let start = line[0], end = line[line.count - 1]
            return ((end.longitude - start.longitude) * cos(start.latitude * .pi / 180), end.latitude - start.latitude)
        }
        let (first, second) = (direction(Self.corner[1]), direction(Self.corner[2]))
        let dot = first.x * second.x + first.y * second.y
        let cosine = abs(dot) / (hypot(first.x, first.y) * hypot(second.x, second.y))
        #expect(cosine < 0.1, "about 90 degrees: cosine \(cosine)")
    }

    /// protects=#278 AC 4 (a curve): made-up drives along 4.7 km of one I-110 carriageway on the Arroyo Seco at
    /// 29 m/s, a fix every 45 m, every 2 s, and every 100 and 140 m (fixes missed: legs up to the 150 m limit
    /// cut the curves), credit the seven blocks whole and every tenth exactly as before #278; fails_when=a
    /// curve's local direction turns an edge of the road driven away; no_claim=centreline fixes on one stretch.
    @Test func aDriveAlongACurvedFreewayCreditsWhatItDidBefore() throws {
        let grid = try Self.countyGrid()
        for (speed, interval) in [(29.0, 45.0 / 29), (29, 2), (29, 100.0 / 29), (29, 140.0 / 29)] {
            let (now, before) = Self.driven(Self.drive(Self.arroyoSeco, grid, speed: speed, interval: interval), grid)
            #expect(Self.credited(now) == Set(Self.arroyoSeco), "\(interval) s")
            #expect(now == before, "every tenth as before, a fix every \(interval) s")
        }
        // The fixture curves: legs 45 m apart turn about 100 degrees within a kilometre (22 legs).
        let fixes = Self.drive(Self.arroyoSeco, grid, speed: 29, interval: 45.0 / 29)
        let bearings = zip(fixes, fixes.dropFirst()).map { start, end in
            let (first, last) = (start.coordinate, end.coordinate)
            let east = (last.longitude - first.longitude) * cos(first.latitude * .pi / 180)
            return atan2(last.latitude - first.latitude, east) * 180 / .pi
        }
        var turn = 0.0
        for (index, bearing) in bearings.enumerated() {
            for later in bearings[index ..< min(bearings.count, index + 22)] {
                turn = max(turn, abs((later - bearing + 540).truncatingRemainder(dividingBy: 360) - 180))
            }
        }
        #expect(turn > 80, "the stretch turns \(turn) degrees within a kilometre")
    }

    // MARK: The check itself

    /// protects=#278 AC 1 and 2 on made-up geometry: a leg's check admits an edge at 44 degrees to it either way
    /// along it and turns away one at 46 degrees, a perpendicular one and one of no length; a leg under 10 m has
    /// no check (nil); so an 8 m driven leg across a lone street still credits it, as before #278, and a 12 m
    /// leg does not; fails_when=the angle is directed, the limit moves, or a short leg is checked;
    /// no_claim=the bounds are probed a degree each side, not at 45 exactly.
    @Test func theCheckIsUndirectedStopsAt45DegreesAndSkipsShortLegs() throws {
        typealias Fixtures = StreetFixtures
        let heading = try #require(BlockMatcher.drivenHeading(
            from: Fixtures.coordinate(x: 0, y: 80), to: Fixtures.coordinate(x: 100, y: 80)
        ))
        func edge(degrees: Double, length: Double = 20) -> StreetGridCells.EdgeEnds {
            let radians = degrees * .pi / 180
            let start = Fixtures.coordinate(x: 50, y: 80)
            let end = Fixtures.coordinate(x: 50 + cos(radians) * length, y: 80 + sin(radians) * length)
            return StreetGridCells.EdgeEnds(
                startLatitude: start.latitude, startLongitude: start.longitude,
                endLatitude: end.latitude, endLongitude: end.longitude
            )
        }
        for degrees in [0.0, 44, -44, 136, 180, 224] { #expect(heading.admits(edge(degrees: degrees)), "\(degrees)") }
        for degrees in [46.0, -46, 90, 134, 226, 270] { #expect(!heading.admits(edge(degrees: degrees)), "\(degrees)") }
        #expect(!heading.admits(edge(degrees: 0, length: 0)))
        let origin = Fixtures.coordinate(x: 0, y: 80)
        #expect(BlockMatcher.drivenHeading(from: origin, to: Fixtures.coordinate(x: 9.9, y: 80)) == nil)
        #expect(BlockMatcher.drivenHeading(from: origin, to: Fixtures.coordinate(x: 10.1, y: 80)) != nil)

        let area = DrivingFixtures.bothModes
        let street = Fixtures.segment(1, [(0, 80), (100, 80)], area: area)
        let grid = StreetGrid(datasetStamp: 2, regionID: 2, segments: [street])
        func driven(north meters: Double) -> [UInt32: UInt16] {
            let fixes = [
                DrivingFixtures.fix(50, 84, 0, .automotive), DrivingFixtures.fix(50, 84 + meters, 2, .automotive)
            ]
            let region = DrivingFixtures.north
            return BlockMatcher.matchByDay(
                fixes, grid: grid, timeZone: region.timeZone, filter: .walking(in: region),
                driving: DrivingFixtures.filters
            ).driven.masks
        }
        #expect((driven(north: 8)[1] ?? 0) != 0, "a short leg keeps the nearest block")
        #expect(driven(north: 12).isEmpty, "a 12 m leg across the street credits nothing")
    }
}
