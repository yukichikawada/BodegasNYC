//
//  LancasterStreetsTests.swift
//  BodegasNYCTests
//
//  Lancaster's streets as the matcher and the availability check meet them
//  (#249 PR 2): "available here" by the area cell mask, not the bounding
//  box (A7), and what today's thresholds do on its longest block and on one
//  of its 2 m junction connectors (a measurement for the owner, not a fix).
//

import Foundation
import Testing

@testable import BodegasNYC

struct LancasterStreetsTests {
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures

    /// Quartz Hill's interior point (TIGER/Line 2026 places, `INTPTLAT`/`INTPTLON`): an unincorporated
    /// community west of Lancaster, inside region 2's bounds, with no Lancaster block in its 3 x 3 cells.
    private static let quartzHill = Coordinate(latitude: 34.6519876, longitude: -118.2159454)
    /// A vertex of block 141527114 (820 m, kept because its midpoint is inside the city) that lies outside
    /// the city boundary (TIGER/Line 2026 place 0640130, even-odd test of PR 0's script).
    private static let streetPastTheCityLine = Coordinate(latitude: 34.64577865600586, longitude: -118.15662384033203)

    /// Irvine, Orange County, and open sea west of Palos Verdes: inside region 2's rectangle (eng A12), with
    /// no Los Angeles County street near either.
    private static let irvine = Coordinate(latitude: 33.6846, longitude: -117.8265)
    private static let sea = Coordinate(latitude: 33.60, longitude: -118.60)

    /// protects=A7: "available here" holds on a kept street where it runs past the city boundary (whole
    /// blocks are kept by their midpoint), in downtown Lancaster, and, since #251 PR B counts the county's
    /// streets (eng E1), at Quartz Hill and in downtown Los Angeles; it fails inside the bounding box where no
    /// county street is near (Irvine, the sea). The mask check reads the fix's cell and its 8 neighbours:
    /// against Lancaster's streets alone (PR A's mask, kept here because the county now fills Quartz Hill and
    /// the far point), a point 150 m off the street (its own cell empty) is still near one and one 500 m off
    /// is not; fails_when=the bounding box alone decides (Irvine would read available), the county's streets
    /// do not count, only the fix's own cell is read, or the street crossing the line reads unavailable;
    /// no_claim=cell precision (about 110 m by 145 m here) is the rule's, so "available" can reach a little
    /// past the last street.
    @Test func availableHereFollowsTheStreetsNotTheBox() throws {
        let grid = try StreetGridLoader.shared.grid(for: 2)
        let mask = grid.areaMask(areas: Region.lancaster.countedAreas)
        let lancasterOnly = grid.areaMask(areas: [.lancaster])
        let lancasterWalking = SegmentFilter(areaCodes: [Area.lancaster.code], roadClasses: [StreetGrid.streetClass])
        let bounds = Region.lancaster.bounds
        #expect(bounds.contains(Self.quartzHill) && bounds.contains(Self.streetPastTheCityLine))
        #expect(bounds.contains(Self.irvine) && bounds.contains(Self.sea))
        #expect(mask.hasStreet(near: Self.streetPastTheCityLine))
        #expect(grid.nearestSegment(to: Self.streetPastTheCityLine, within: 1, filter: lancasterWalking)
            .map { grid.physicalIDs[$0.segment] } == 141_527_114)
        #expect(!lancasterOnly.hasStreet(near: Self.quartzHill))
        #expect(grid.nearestSegment(to: Self.quartzHill, within: 300, filter: lancasterWalking) == nil)
        #expect(mask.hasStreet(near: Self.quartzHill), "a county street since #251 PR B")
        #expect(mask.hasStreet(near: Coordinate(latitude: 34.6868, longitude: -118.1542)))
        #expect(mask.hasStreet(near: Coordinate(latitude: 34.0522, longitude: -118.2437)))
        #expect(!mask.hasStreet(near: Self.irvine) && !mask.hasStreet(near: Self.sea))

        // South of that vertex, outside the city: 150 m off, the fix's own cell holds no Lancaster street but
        // the cell north of it does (checked with the cell rule in Python against the file), so it is near
        // one; 500 m off it is not.
        let street = Self.streetPastTheCityLine
        let near = Coordinate(latitude: street.latitude - 150 / StreetGrid.metersPerDegreeLatitude, longitude: street.longitude)
        let far = Coordinate(latitude: street.latitude - 500 / StreetGrid.metersPerDegreeLatitude, longitude: street.longitude)
        #expect(grid.nearestSegment(to: far, within: 450, filter: lancasterWalking) == nil,
                "the far point must be clear of every Lancaster street")
        #expect(lancasterOnly.hasStreet(near: near))
        #expect(!lancasterOnly.hasStreet(near: far))
    }

    /// protects=A7 through the actor: `isAvailable(at:)` is true on a Lancaster street, in New York City, and
    /// since #251 PR B at Quartz Hill and in downtown Los Angeles (county streets count), false in Irvine
    /// (inside region 2's box, no county street); fails_when=the actor answers by bounds alone, leaves out
    /// the county's streets, or reads the wrong region's mask; no_claim=the screen that reads it.
    @MainActor
    @Test func theActorAnswersAvailabilityByTheMask() async throws {
        let actor = R.shippedActor(try makeInMemoryModelContainer(), loader: R.countingLoader())
        #expect(await actor.isAvailable(at: Self.streetPastTheCityLine))
        #expect(await actor.isAvailable(at: Self.quartzHill))
        #expect(await actor.isAvailable(at: F.coordinate(x: 50, y: 0)))
        #expect(await actor.isAvailable(at: Coordinate(latitude: 34.0522, longitude: -118.2437)))
        #expect(await !actor.isAvailable(at: Self.irvine))
    }

    /// Tenths touched per block for `walk` on the real grid, as the store matches it (walking's filter, #251
    /// eng A1), and the walked ids.
    private static func credit(_ walk: [WalkedPointSnapshot], grid: StreetGrid) -> (tenths: [UInt32: Int], walked: Set<UInt32>) {
        let masks = BlockMatcher.match(walk, grid: grid, filter: .walking(in: .lancaster))
        return (masks.mapValues { ($0 & 0x3FF).nonzeroBitCount }, Set(masks.filter { BlockMatcher.isWalked(mask: $0.value) }.keys))
    }

    /// Lancaster's longest block (TIGER chain from TLID 142703239, 1,983 m, straight, no other block within
    /// 30 m along it).
    private static let longBlock: UInt32 = 142_703_239
    /// A 2.1 m connector (TLID 142683393) between two 200 m blocks of the same street (141797950, 141527867):
    /// a cross street meets the street at its two ends, 2 m apart. Dropped by the build since #251 PR A (#257:
    /// three blocks at each of its ends, so no neighbour to join).
    private static let connector: UInt32 = 142_683_393
    private static let connectorStreet: [UInt32] = [141_797_950, 141_527_867]

    /// protects=a measurement the owner asked for (point 8 of the brief, the spec's "matcher rules on long
    /// blocks" risk), pinned as observed so a threshold change shows up here, at 1.4 m/s with a fix every
    /// 5 s. The 1,983 m block: walked whole, all ten tenths, and the block meeting its start (141521696) is
    /// touched in one tenth, not walked; walked from its start for 1,000 m (50.4% of it) it reaches a sixth
    /// tenth and counts as walked, for 990 m (49.9%) it has five and does not: on this block 6 of 10 means
    /// just over half, about 1 km. The 2.1 m connector (on `main` it got one tenth of ten and was never
    /// walked) is no longer in the file (#257, #251 PR A): walked straight through along its street, both
    /// 200 m blocks are walked whole and the cross streets at its two ends (141527836, 141527866) are touched
    /// in one tenth each (on `main` the connector took the near one's tenth); fails_when=a threshold, the bin rule, the tie rule, the matcher or the fold changes what
    /// these walks credit, or the connector comes back; no_claim=whether these outcomes are right for
    /// Lancaster: that is the owner's call, and fixes on the centreline say nothing about GPS drift.
    @Test func lancasterLongAndShortBlocks() throws {
        let grid = try StreetGridLoader.shared.grid(for: 2)
        let long = grid.index(ofPhysicalID: Self.longBlock)!
        #expect(abs(grid.length(of: long) - 1_983) < 1)

        let whole = Self.credit(R.centrelineWalk([Self.longBlock], grid: grid, start: F.baseDate), grid: grid)
        print("long block, whole walk: tenths \(whole.tenths), walked \(whole.walked)")
        #expect(whole.tenths == [Self.longBlock: 10, 141_521_696: 1] && whole.walked == [Self.longBlock])

        for (meters, tenths) in [(1_000.0, 6), (990.0, 5)] {
            let walk = R.centrelineWalk([Self.longBlock], grid: grid, start: F.baseDate, stopAfter: meters)
            let part = Self.credit(walk, grid: grid)
            print("long block, first \(meters) m: tenths \(part.tenths), walked \(part.walked)")
            #expect(part.tenths == [Self.longBlock: tenths, 141_521_696: 1], "\(meters) m")
            #expect(part.walked == (tenths >= 6 ? [Self.longBlock] : []), "\(meters) m")
        }

        #expect(grid.index(ofPhysicalID: Self.connector) == nil)
        let through = Self.credit(R.centrelineWalk(Self.connectorStreet, grid: grid, start: F.baseDate), grid: grid)
        print("through the connector: tenths \(through.tenths), walked \(through.walked)")
        #expect(through.tenths == [
            Self.connectorStreet[0]: 10, Self.connectorStreet[1]: 10, 141_527_836: 1, 141_527_866: 1
        ])
        #expect(through.walked == Set(Self.connectorStreet))
    }
}
