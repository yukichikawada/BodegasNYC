//
//  DrivingMatcherTests.swift
//  BodegasNYCTests
//
//  Driving in the matcher (#251 PR B, eng A1, A2, A3, A5, A9): made-up
//  drives along real Los Angeles County streets and freeways, each limit of
//  the driven-leg rule, the late-start recovery from every evidence value,
//  and freeway against street.
//

import Foundation
import Testing

@testable import BodegasNYC

struct DrivingMatcherTests {
    private typealias D = DrivingFixtures
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures

    private static func countyGrid() throws -> StreetGrid { try StreetGridLoader.shared.grid(for: Region.lancaster.id) }

    private static let walking = SegmentFilter.walking(in: .lancaster)
    private static let driving = BlockMatcher.DrivingFilters(region: .lancaster)!

    private static func match(_ fixes: [WalkedPointSnapshot], _ grid: StreetGrid) -> BlockMatcher.MatchResult {
        BlockMatcher.matchByDay(fixes, grid: grid, timeZone: Region.lancaster.timeZone, filter: walking, driving: driving)
    }

    private static func credited(_ masks: [UInt32: UInt16]) -> Set<UInt32> {
        Set(masks.filter { BlockMatcher.isWalked(mask: $0.value) }.keys)
    }

    private static func meters(_ result: BlockMatcher.ModeResult) -> Double {
        result.days.values.reduce(0) { $0 + $1.meters }
    }

    /// A drive along `blocks` at `speed` m/s with a fix every `interval` s, every leg marked `ride`.
    private static func drive(
        _ blocks: [UInt32], _ grid: StreetGrid, speed: Double, interval: TimeInterval, ride: RideEvidence = .automotive
    ) -> [WalkedPointSnapshot] {
        D.marked(R.centrelineWalk(blocks, grid: grid, start: F.baseDate, speed: speed, interval: interval), ride)
    }

    // MARK: Real streets and freeways

    /// protects=#251 AC 5 (eng A1, A2): a made-up drive along 3 km of one Los Angeles street (13 blocks) at
    /// 15 m/s, a fix every 2 s, marked automotive, credits every block of the street as driven and no other
    /// block, no block as walked and no walked metre, nothing at all on the streets that run parallel 58 to
    /// 77 m away, and about the street's length in driven metres; fails_when=a block of the street is missed,
    /// a parallel or crossing street is credited, the drive is credited as walking, or driven metres are not
    /// counted; no_claim=fixes are generated on the centreline at even spacing, so nothing is proven about
    /// real GPS at speed or urban canyons (spec AC 20 covers that on one drive only).
    @Test func aDriveAlongALosAngelesStreetCreditsItDrivenAndNothingBeside() throws {
        let grid = try Self.countyGrid()
        let fixes = Self.drive(D.longStreet, grid, speed: 15, interval: 2)
        let result = Self.match(fixes, grid)
        #expect(Self.credited(result.driven.masks) == Set(D.longStreet))
        #expect(result.walked.masks.isEmpty && Self.meters(result.walked) == 0)
        #expect(D.parallelStreets.allSatisfy { result.driven.masks[$0] == nil })
        let length = D.longStreet.reduce(0.0) { $0 + grid.length(of: grid.index(ofPhysicalID: $1)!) }
        #expect(abs(Self.meters(result.driven) - length) < length * 0.01, "\(Self.meters(result.driven)) of \(length)")
        // The fixture is what it says: 3 km of street blocks, the parallel ones 50 to 90 m from the drive.
        #expect(length > 3_000 && D.longStreet.allSatisfy { grid.roadClass(for: grid.index(ofPhysicalID: $0)!) == 0 })
        for id in D.parallelStreets {
            let line = grid.polyline(for: grid.index(ofPhysicalID: id)!)
            let nearest = line.map { point in fixes.map { BlockMatcher.distance($0.coordinate, point) }.min()! }.min()!
            #expect(nearest > 45 && nearest < 95, "parallel block \(id) at \(nearest) m")
        }
    }

    /// protects=#251 AC 6 and eng A9: a made-up drive along 5 km of one SR 71 carriageway (9 blocks) at 29 m/s
    /// with a fix every 45 m (the thinned spacing) credits all nine blocks as driven, credits no other block
    /// (no block of the opposite carriageway and no surface street it passes), and nothing as walked. The
    /// number of other freeway blocks touched at all (any tenth) is printed for the PR (A9); fails_when=a block
    /// of the carriageway is missed, or the opposite carriageway or a crossing street reaches 6 tenths;
    /// no_claim=centreline fixes; whether TIGER's two carriageways are far enough apart for real GPS is the
    /// owner's drive (spec AC 20).
    @Test func aDriveAlongAFreewayCreditsOneCarriageway() throws {
        let grid = try Self.countyGrid()
        let fixes = Self.drive(D.freewayCarriageway, grid, speed: 29, interval: 45.0 / 29)
        let result = Self.match(fixes, grid)
        #expect(Self.credited(result.driven.masks) == Set(D.freewayCarriageway))
        #expect(result.walked.masks.isEmpty)
        let others = result.driven.masks.keys.filter { !D.freewayCarriageway.contains($0) }
        let otherFreeways = others.filter { grid.roadClass(for: grid.index(ofPhysicalID: $0)!) == StreetGrid.freewayClass }
        print("A9: the SR 71 drive touched \(otherFreeways.count) other freeway blocks and \(others.count - otherFreeways.count) "
            + "street blocks; tenths \(others.map { BlockMatcher.bins(of: result.driven.masks[$0]!) })")
        let length = D.freewayCarriageway.reduce(0.0) { $0 + grid.length(of: grid.index(ofPhysicalID: $1)!) }
        #expect(length > 5_000 && D.freewayCarriageway.allSatisfy {
            grid.roadClass(for: grid.index(ofPhysicalID: $0)!) == StreetGrid.freewayClass
        })
    }

    /// protects=#251 AC 7 and eng A3: the street drive and the freeway drive with every mark changed to
    /// cycling, ride (2) or unknown credit nothing in either mode and no metre; marked imported they credit
    /// nothing either (too fast to walk, never driven); fails_when=any mark but automotive (or a recovered
    /// walking one) makes a leg driven; no_claim=no CoreMotion: the marks stand in for saved evidence.
    @Test(arguments: [RideEvidence.cycling, .ride, .unknown, .imported])
    func aDriveWithAnyOtherMarkCreditsNothing(_ ride: RideEvidence) throws {
        let grid = try Self.countyGrid()
        for fixes in [
            Self.drive(D.longStreet, grid, speed: 15, interval: 2, ride: ride),
            Self.drive(D.freewayCarriageway, grid, speed: 29, interval: 45.0 / 29, ride: ride)
        ] {
            let result = Self.match(fixes, grid)
            #expect(result.driven.masks.isEmpty && result.walked.masks.isEmpty, "\(ride)")
            #expect(Self.meters(result.driven) == 0 && Self.meters(result.walked) == 0)
        }
    }

    /// protects=eng A5 and the review's tests row "freeway jam, a street crossing a freeway, a frontage road 25
    /// m away": a drive along an I-10 block at 5 m/s (a jam, fix every 15 m) and at 29 m/s credits the freeway
    /// block and not the frontage street 26 to 29 m beside it; a drive along that frontage street at 15 m/s
    /// credits the street and not the freeway; fails_when=a jam leaves the freeway, or the frontage road and
    /// the freeway credit each other; no_claim=a frontage road driven faster than 22 m/s is credited to the
    /// freeway within 30 m (A5's stated limit), not tested as right.
    @Test func freewayJamAndFrontageRoadCreditTheirOwnBlock() throws {
        let grid = try Self.countyGrid()
        for (speed, interval) in [(5.0, 3.0), (29, 45.0 / 29)] {
            let result = Self.match(Self.drive([D.frontageFreeway], grid, speed: speed, interval: interval), grid)
            #expect(Self.credited(result.driven.masks).contains(D.frontageFreeway), "freeway at \(speed) m/s")
            #expect(result.driven.masks[D.frontageStreet] == nil, "frontage at \(speed) m/s")
        }
        let street = Self.match(Self.drive([D.frontageStreet], grid, speed: 15, interval: 2), grid)
        #expect(Self.credited(street.driven.masks).contains(D.frontageStreet))
        #expect(!Self.credited(street.driven.masks).contains(D.frontageFreeway))
    }

    /// protects=eng A5 and #278 AC 4: a drive along two street blocks that cross I-5 at a node, at 15 m/s,
    /// credits both street blocks and no tenth of the freeway (before #278's direction check it set a tenth or
    /// two there); a drive along the freeway block at 29 m/s credits the freeway and no tenth of either street
    /// block; fails_when=a crossing sets any tenth of the road crossed; no_claim=a node crossing in the file,
    /// not a grade-separated one drawn apart (TIGER joins crossing roads at nodes; `DrivingDirectionTests` has
    /// I-405 across I-110).
    @Test func aStreetCrossingAFreewayCreditsOnlyTheRoadDriven() throws {
        let grid = try Self.countyGrid()
        let across = Self.match(Self.drive(D.crossingStreet, grid, speed: 15, interval: 2), grid)
        #expect(Self.credited(across.driven.masks).isSuperset(of: D.crossingStreet))
        #expect(across.driven.masks[D.crossedFreeway] == nil,
                "tenths of I-5: \(BlockMatcher.bins(of: across.driven.masks[D.crossedFreeway] ?? 0))")
        let along = Self.match(Self.drive([D.crossedFreeway], grid, speed: 29, interval: 45.0 / 29), grid)
        #expect(Self.credited(along.driven.masks).contains(D.crossedFreeway))
        #expect(D.crossingStreet.allSatisfy { along.driven.masks[$0] == nil })
    }

    /// protects=#251 AC 8: the street drive with a 40 s hole (600 m with no fix) credits nothing across the
    /// hole (no tenth of a block lying wholly inside it) and resumes after it (every block wholly after it is
    /// driven); fails_when=the leg across the hole is credited, or the drive is not credited after it;
    /// no_claim=a clean hole; a tunnel's real fixes are not modelled.
    @Test func aFortySecondHoleCreditsNothingAcrossIt() throws {
        let grid = try Self.countyGrid()
        let full = Self.drive(D.longStreet, grid, speed: 15, interval: 2)
        let holeStart = F.baseDate.addingTimeInterval(70), holeEnd = holeStart.addingTimeInterval(40)
        let fixes = full.filter { $0.recordedAt <= holeStart || $0.recordedAt >= holeEnd }
        #expect(fixes.count == full.count - 19)
        let result = Self.match(fixes, grid)
        // Along-distance of each block on the drive, in order: the hole runs 1,050 m to 1,650 m.
        var along = 0.0
        var inside: [UInt32] = [], after: [UInt32] = []
        for id in D.longStreet {
            let length = grid.length(of: grid.index(ofPhysicalID: id)!)
            if along >= 1_050, along + length <= 1_650 { inside.append(id) }
            if along >= 1_650 { after.append(id) }
            along += length
        }
        #expect(!inside.isEmpty && after.count >= 3)
        #expect(inside.allSatisfy { result.driven.masks[$0] == nil }, "\(inside.map { result.driven.masks[$0] })")
        #expect(Self.credited(result.driven.masks).isSuperset(of: after))
    }

    // MARK: The rule on made-up streets

    /// Region 2 of the driving fixtures: block 1 from x 0 to 100 and block 2 from x 100 to 400, at y = 80.
    private static let fixtureGrid = StreetGrid(datasetStamp: 2, regionID: 2, segments: [
        F.segment(1, [(0, 80), (100, 80)], area: D.bothModes),
        F.segment(2, [(100, 80), (400, 80)], area: D.bothModes)
    ])

    private static func fixtureMatch(_ fixes: [WalkedPointSnapshot]) -> BlockMatcher.MatchResult {
        BlockMatcher.matchByDay(fixes, grid: fixtureGrid, timeZone: D.north.timeZone, filter: .walking(in: D.north), driving: D.filters)
    }

    /// Three legs over block 1 at 15 m/s marked `first` (ending at x = 90, 6 s in), then a fix standing at
    /// x = 90 after each of `waits` (walking-marked), then automotive legs from there over block 2.
    private static func lateStart(_ first: RideEvidence, waits: [TimeInterval] = []) -> [WalkedPointSnapshot] {
        var fixes = D.drive(y: 80, from: 0, to: 90, spacing: 30, speed: 15, startTime: 0, ride: first)
        var time = 6.0
        for wait in waits {
            time += wait
            fixes.append(D.fix(90, 80, time, .walking))
        }
        fixes += D.drive(y: 80, from: 120, to: 390, spacing: 30, speed: 15, startTime: time + 2, ride: .automotive)
        return fixes
    }

    /// protects=#251 AC 9 and eng A3's recovery: when the first three legs of a drive (block 1) are marked
    /// walking but faster than 7 m/s and the automotive legs follow at once, block 1 is driven; marked
    /// cycling, ride, imported or unknown it is not (a tenth from the first automotive leg at most); a lone
    /// run of fast walking-marked legs with no automotive leg after it credits nothing; fails_when=recovery
    /// overrides another mark, the first seconds of a drive are lost, or a fast walk-marked leg with no
    /// automotive leg near it is credited; no_claim=CoreMotion's real delays are stood in for by hand marks.
    @Test(arguments: RideEvidence.allCases.filter { $0 != .automotive })
    func onlyWalkingMarkedFastLegsBeforeADriveAreRecovered(_ first: RideEvidence) {
        let result = Self.fixtureMatch(Self.lateStart(first))
        #expect(Self.credited(result.driven.masks).contains(1) == (first == .walking), "\(first)")
        #expect(Self.credited(result.driven.masks).contains(2))
        #expect(result.walked.masks.isEmpty)
        let lone = Self.fixtureMatch(D.drive(y: 80, from: 0, to: 390, spacing: 30, speed: 15, startTime: 0, ride: .walking))
        #expect(lone.driven.masks.isEmpty && lone.walked.masks.isEmpty)
    }

    /// protects=eng A3's two limits on recovery, leg by leg: each walking-marked fast leg is measured from its
    /// own end to the automotive leg's start, so with waits of 40, 40 and 35.9 s the first leg (ending 2 s in)
    /// ends 119.9 s before and is recovered, and with 36.1 s it ends 120.1 s before and is not, while the
    /// later two still are; one wait of 59.9 s keeps all three, 60.1 s (a gap over 60 s) drops all three and
    /// block 1 with them; fails_when=recovery reaches past 120 s or across a gap over 60 s, stops short of
    /// either, or is judged once for a whole run instead of per leg; no_claim=the exact second (a `Date` sum
    /// of 120 s lands a hair over it, so the boundaries are probed 0.1 s each side), made-up fixes.
    @Test func recoveryStopsAtTwoMinutesAndAtAGapOverAMinute() {
        func recovered(_ waits: [TimeInterval]) -> [Bool] {
            let fixes = Self.lateStart(.walking, waits: waits)
            return Array(BlockMatcher.recoveredLegs(fixes, rides: [.unknown] + fixes.dropFirst().map(\.ride))[1 ... 3])
        }
        #expect(recovered([40, 40, 35.9]) == [true, true, true])
        #expect(recovered([40, 40, 36.1]) == [false, true, true])
        #expect(recovered([59.9]) == [true, true, true])
        #expect(recovered([60.1]) == [false, false, false])
        #expect(Self.credited(Self.fixtureMatch(Self.lateStart(.walking, waits: [59.9])).driven.masks).contains(1))
        #expect(!Self.credited(Self.fixtureMatch(Self.lateStart(.walking, waits: [60.1])).driven.masks).contains(1))
    }

    /// protects=eng A3 without the spec's 10 s limit: 400 m at 1 m/s marked automotive, a fix every 15 m, with
    /// stops of 30 s and 90 s (no fix while stopped), credits both blocks as driven and none as walked, and
    /// 15 m legs taking up to 105 s count; fails_when=a crawled block is not driven, or a slow automotive leg is
    /// credited as walking (a leg is never both, A2); no_claim=made-up even crawling.
    @Test func stopAndGoTrafficIsDriven() {
        var fixes: [WalkedPointSnapshot] = []
        var time = 0.0
        var x = 0.0
        while x <= 390 {
            fixes.append(D.fix(x, 80, time, .automotive))
            x += 15
            time += 15
            if x == 105 { time += 30 }
            if x == 255 { time += 90 }
        }
        let result = Self.fixtureMatch(fixes)
        #expect(Self.credited(result.driven.masks) == [1, 2])
        #expect(result.walked.masks.isEmpty)
        #expect(BlockMatcher.legKind(
            from: fixes[6], to: fixes[7], ride: .automotive, recovered: false, drives: true, activity: .unavailable
        ) == .driven)
    }

    /// protects=eng A2 and A3's limits: a leg is never both (a slow walking-marked leg is walked, a slow
    /// automotive one driven); a driven leg needs 150 m or less, 45 m/s or less, and the same trip (20 min);
    /// a region with no driving area drives nothing; fails_when=a limit is off or a leg is both;
    /// no_claim=boundaries only, on made-up fixes.
    @Test func legKindsAndTheirLimits() {
        func kind(_ meters: Double, _ seconds: TimeInterval, _ ride: RideEvidence, drives: Bool = true) -> BlockMatcher.LegKind {
            BlockMatcher.legKind(
                from: D.fix(0, 80, 0), to: D.fix(meters, 80, seconds, ride),
                ride: ride, recovered: false, drives: drives, activity: .unavailable
            )
        }
        #expect(kind(10, 10, .walking) == .walked && kind(10, 10, .automotive) == .driven)
        #expect(kind(150, 10, .automotive) == .driven && kind(151, 10, .automotive) == .neither)
        #expect(kind(135, 3, .automotive) == .driven && kind(136, 3, .automotive) == .neither)
        #expect(kind(100, 1_200, .automotive) == .driven && kind(100, 1_201, .automotive) == .neither)
        #expect(kind(4.9, 0, .automotive) == .driven && kind(5.1, 0, .automotive) == .neither)
        #expect(kind(10, 10, .automotive, drives: false) == .neither)
    }
}

extension BlockMatcher {
    /// The tenths set in `mask`, for messages.
    static func bins(of mask: UInt16) -> [Int] {
        (0 ..< binCount).filter { mask & (1 << $0) != 0 }
    }
}
