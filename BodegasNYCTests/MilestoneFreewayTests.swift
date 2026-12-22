//
//  MilestoneFreewayTests.swift
//  BodegasNYCTests
//
//  What a whole-freeway milestone asks for on the shipped street files and
//  their sidecars (#280 owner D5, D6): 95 percent of the main lanes, each
//  way where the way is known, and no milestone per direction.
//

import Foundation
import Testing

@testable import BodegasNYC

@Suite
struct MilestoneFreewayTests {
    private typealias M = MilestoneFixtures

    private static func milestone(_ region: Region, _ route: UInt16) -> Milestone {
        Milestone(subject: .route(region: region.id, id: route), goal: .freeway)
    }

    private static func isReached(
        _ route: UInt16, driven: some Sequence<UInt32>, in region: Region, _ directions: FreewayDirections?
    ) throws -> Bool {
        let grid = try StreetGridLoader.shared.grid(for: region.id)
        let measures = M.measures(driven: M.masks(driven), grid: grid, region: region, directions: directions)
        return milestone(region, route).isReached(in: measures)
    }

    private static func day(_ number: Int) -> WalkedDayKey { WalkedDayKey(value: 20_270_100 + number) }

    /// protects=D6 on the real I-10: its main lanes alone earn it with the
    /// busway undriven, and not with one way undriven; the replay gives the
    /// day the second way was finished; without the sidecar the same drives
    /// are short of the whole length, and every block is needed;
    /// fails_when=the busway counts, one way stands for both, the replay
    /// counts other blocks than the live numbers, or a missing sidecar earns
    /// too soon or never; no_claim=that a real drive credits every main lane.
    @Test func theI10IsEarnedByItsMainLanes() throws {
        let region = Region.lancaster
        let grid = try StreetGridLoader.shared.grid(for: region.id)
        let sidecar = try #require(FreewayDirections.load(region, grid: grid))
        let route = try #require(sidecar.route(id: 10))
        let main = Set(route.mainLaneIDs)
        let ways = route.directions.map { $0.physicalIDs.filter(main.contains) }
        #expect(!route.auxiliaryIDs.isEmpty && ways.count == 2)

        #expect(try Self.isReached(10, driven: ways[0] + ways[1], in: region, sidecar))
        for way in ways { #expect(try !Self.isReached(10, driven: way, in: region, sidecar)) }
        #expect(try !Self.isReached(10, driven: ways[0] + route.auxiliaryIDs, in: region, sidecar))

        #expect(try !Self.isReached(10, driven: main, in: region, nil))
        #expect(try Self.isReached(10, driven: route.mainLaneIDs + route.auxiliaryIDs, in: region, nil))

        let driving = [
            Self.day(1): M.masks(ways[0]), Self.day(4): M.masks(ways[1]), Self.day(6): M.masks(route.auxiliaryIDs)
        ]
        func days(_ directions: FreewayDirections?) -> [String: WalkedDayKey] {
            MilestoneReplay.days(
                of: [Self.milestone(region, 10)], rows: [.driving: WalkedDayRows(masks: driving)],
                grid: grid, region: region, freeways: FreewayStretch.all(of: grid, directions: directions)
            )
        }
        #expect(days(sidecar) == ["freeway.2.10": Self.day(4)])
        #expect(days(nil) == ["freeway.2.10": Self.day(6)])
    }

    /// protects=D6 for a route without directions but with side roadways
    /// (the Bay Area's I-80): its main lanes pooled, at 95 percent of their
    /// length and not under; fails_when=its side roadways count, or having
    /// no directions means the whole length; no_claim=which blocks are side
    /// roadways.
    @Test func aRouteWithoutDirectionsPoolsItsMainLanes() throws {
        let region = Region.bayArea
        let grid = try StreetGridLoader.shared.grid(for: region.id)
        let sidecar = try #require(FreewayDirections.load(region, grid: grid))
        let route = try #require(sidecar.route(id: 80))
        #expect(route.directions.isEmpty && !route.auxiliaryIDs.isEmpty)
        var driven: [UInt32] = [], length = 0.0
        for id in route.mainLaneIDs {
            let next = grid.length(of: try #require(grid.index(ofPhysicalID: id)))
            guard length + next < route.mainLaneMeters * 0.949 else { continue }
            driven.append(id)
            length += next
        }
        #expect(length > route.mainLaneMeters * 0.94)
        #expect(try !Self.isReached(80, driven: driven, in: region, sidecar))
        #expect(try !Self.isReached(80, driven: driven + route.auxiliaryIDs, in: region, sidecar))
        #expect(try Self.isReached(80, driven: route.mainLaneIDs, in: region, sidecar))
    }

    /// protects=every shipped freeway can be finished by its main lanes, and
    /// D5: the 42 freeway milestones v1 lists hold none for a direction;
    /// fails_when=a direction without main lanes makes a route impossible,
    /// or a direction milestone is listed; no_claim=the pass
    /// (`MilestonePassTests`).
    @Test func everyFreewayCanBeFinishedAndNoneIsADirection() throws {
        var listed: [Milestone] = []
        for region in [Region.lancaster, .bayArea] {
            let grid = try StreetGridLoader.shared.grid(for: region.id)
            let sidecar = try #require(FreewayDirections.load(region, grid: grid))
            let freeways = MilestoneCatalog.milestones(in: region, routes: grid.routes).filter { $0.goal == .freeway }
            listed += freeways
            let measures = M.measures(
                driven: M.masks(Set(sidecar.routes.flatMap(\.mainLaneIDs))), grid: grid, region: region,
                directions: sidecar
            )
            for freeway in freeways { #expect(freeway.isReached(in: measures), "\(freeway.id)") }
        }
        #expect(listed.count == 42)
        #expect(listed.allSatisfy { $0.family == .freeway })
    }
}
