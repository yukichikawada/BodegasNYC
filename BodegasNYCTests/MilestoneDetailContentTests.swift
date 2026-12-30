//
//  MilestoneDetailContentTests.swift
//  BodegasNYCTests
//
//  What one milestone's own screen says (#323 PR 2, design "Strings" and the
//  Detail row of "States"), for a place, a distance and a freeway, without a
//  view.
//

import Foundation
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct MilestoneDetailContentTests {
    private typealias Content = MilestoneDetailContent
    private typealias Trophies = TrophyCaseContentTests

    private static let manhattan = MilestoneLadder.place(.area(region: 1, code: 1))
    private static let the405 = MilestoneLadder.freeway(region: 2, route: 405)

    private static func detail(
        _ ladder: MilestoneLadder, _ snapshot: MilestoneSnapshot?, _ yourBlocks: YourBlocksContent? = nil,
        failed: Set<Int> = []
    ) -> Content? {
        let rows = MilestonesContent(
            snapshot: snapshot, yourBlocks: yourBlocks ?? Trophies.yourBlocks(.newYorkCity, [.lancaster]),
            failedRegions: failed
        )
        return Content(ladder, in: rows, snapshot: snapshot)
    }

    /// Manhattan's or the city's detail with this many blocks walked and these earned.
    private static func newYork(
        _ ladder: MilestoneLadder = manhattan, walked: Int, _ earned: [(String, Int)] = []
    ) throws -> Content {
        let earned = try earned.map { try Trophies.earned($0.0, $0.1, celebrated: true) }
        return try #require(detail(ladder, Trophies.snapshot([.newYorkCity: Trophies.newYork([1: walked])], earned)))
    }

    private static func losAngeles(
        _ ladder: MilestoneLadder, tenthMiles: Int = 0, routes: [UInt16: Int] = [:],
        directions: [String: Int]? = nil, _ earned: [(String, Int)] = []
    ) throws -> Content {
        var measures = Trophies.losAngeles(routes)
        // Up to the next tenth, so it is the rounding that is tested.
        measures.walkedMillimeters = tenthMiles * MilestoneTiers.millimetersPerMile / 10 + 100_000
        measures.directions = directions.map { [405: $0.mapValues { .init(count: $0, total: 100) }] } ?? [:]
        let earned = try earned.map { try Trophies.earned($0.0, $0.1, celebrated: true) }
        return try #require(detail(ladder, Trophies.snapshot([.lancaster: measures], earned)))
    }

    // MARK: Each family

    /// protects=criterion 11: a place says its percent and blocks, and has seven tier rows, the earned ones with their
    /// dates, what is left on the next one alone, and nothing on the later ones; only a big earned one opens its medal;
    /// fails_when=a row is missing, a date is another tier's, the blocks left are off by one, or a small or an unearned
    /// tier opens something; no_claim=the layout.
    @Test func aPlace() throws {
        let content = try Self.newYork(
            walked: 884, [("coverage.1.1.5", 20261030), ("coverage.1.1.1", 20260914)]
        )
        #expect(content.name == "Manhattan" && content.share?.text == "9.5% \u{00B7} 884 of 9,300 blocks")
        #expect(content.share?.spoken == "9.5 percent, 884 of 9,300 blocks")
        #expect(content.tiers.map(\.title) == ["1%", "5%", "10%", "25%", "50%", "75%", "100%"])
        #expect(content.tiers.map(\.id) == ["1", "5", "10", "25", "50", "75", "100"])
        #expect(content.tiers.map(\.trailing) == ["Sep 14, 2026", "Oct 30, 2026", "46 more blocks", nil, nil, nil, nil])
        #expect(content.tiers.map(\.isEarned) == [true, true, false, false, false, false, false])
        #expect(content.tiers.map(\.accessibilityLabel).prefix(4) == [
            "1 percent, September 14, 2026.", "5 percent, October 30, 2026.", "10 percent, 46 more blocks.",
            "25 percent, not yet."
        ])
        #expect(content.tiers.allSatisfy { $0.opens == nil } && content.directions.isEmpty)

        let past = try Self.newYork(walked: 2_324, [
            ("coverage.1.1.10", 20261121), ("coverage.1.1.5", 20261030), ("coverage.1.1.1", 20260914)
        ])
        #expect(past.tiers.map { $0.opens?.id } == [nil, nil, "coverage.1.1.10", nil, nil, nil, nil])
        #expect(past.tiers[3].trailing == "1 more block")
    }

    /// protects=a tier the count has reached and no pass has recorded yet says nothing of blocks left, and the tier after
    /// it neither; fails_when="0 more blocks" shows, or a number below zero; no_claim=how long that lasts.
    @Test func aTierReachedAndNotRecorded() throws {
        let content = try Self.newYork(walked: 930, [("coverage.1.1.1", 20260914), ("coverage.1.1.5", 20260914)])
        #expect(content.tiers.map(\.trailing).suffix(5) == [nil, nil, nil, nil, nil])
    }

    /// protects=criterion 12: a count that dropped under an earned tier keeps that tier's date and medal, and the number
    /// is the lower one, with what is left to the tier not earned; fails_when=the row is lost, or the number is the old
    /// one; no_claim=how a count drops.
    @Test func aCountThatDropped() throws {
        let content = try Self.newYork(walked: 480, [
            ("coverage.1.1.10", 20261121), ("coverage.1.1.5", 20261030), ("coverage.1.1.1", 20260914)
        ])
        #expect(content.share?.text == "5.1% \u{00B7} 480 of 9,300 blocks")
        #expect(content.tiers[2].isEarned && content.tiers[2].trailing == "Nov 21, 2026" && content.tiers[2].opens != nil)
        #expect(content.tiers[3].trailing == "1,845 more blocks")
        #expect(content.cell.tiers.filter(\.self).count == 3)
    }

    /// protects=a finished place: every tier with its date, no more to do; fails_when=it asks for more blocks;
    /// no_claim=its solid look (`TrophyBadgeTests`).
    @Test func aFinishedPlace() throws {
        let tiers = MilestoneTiers.coveragePercents.map { ("coverage.1.1.\($0)", 20261121) }
        let content = try Self.newYork(walked: 9_300, tiers)
        #expect(content.share?.text == "100% \u{00B7} 9,300 of 9,300 blocks")
        #expect(content.tiers.allSatisfy { $0.trailing == "Nov 21, 2026" })
        #expect(content.tiers.filter { $0.opens != nil }.map(\.id) == ["10", "25", "50", "75", "100"])
    }

    /// protects=a distance in blocks: its place in the name, the blocks, five tiers and what is left;
    /// fails_when=New York City's is in miles, or the blocks left are another tier's; no_claim=the medal's look.
    @Test func aDistanceInBlocks() throws {
        let content = try Self.newYork(
            .distance(region: 1), walked: 733, [("blocks.1.500", 20261018), ("blocks.1.100", 20260914)]
        )
        #expect(content.name == "Blocks walked in New York City" && content.share?.text == "733 blocks")
        #expect(content.tiers.map(\.title)
            == ["100 blocks", "500 blocks", "1,000 blocks", "5,000 blocks", "10,000 blocks"])
        #expect(content.tiers.map(\.trailing) == ["Sep 14, 2026", "Oct 18, 2026", "267 more blocks", nil, nil])
        #expect(content.tiers[2].accessibilityLabel == "1,000 blocks, 267 more blocks.")
        #expect(content.cell.badge == .distance(.init(number: "500", unit: "BLOCKS", isEarned: true)))
        #expect(try Self.newYork(.distance(region: 1), walked: 1).share?.text == "1 block")
    }

    /// protects=a distance in miles: the tenth its cell leaves out, rounded down, and the miles left, so the two add up
    /// to the tier; 100 miles opens its medal; fails_when=112 shows for 112.4, or the sum is off by a tenth;
    /// no_claim=how miles are counted.
    @Test func aDistanceInMiles() throws {
        let content = try Self.losAngeles(.distance(region: 2), tenthMiles: 1_124, [
            ("miles.2.100", 20261121), ("miles.2.50", 20261030), ("miles.2.10", 20260914)
        ])
        #expect(content.name == "Miles walked in Los Angeles County" && content.share?.text == "112.4 miles")
        #expect(content.tiers.map(\.title)
            == ["10 miles", "50 miles", "100 miles", "250 miles", "500 miles", "1,000 miles"])
        #expect(content.tiers.map(\.trailing).suffix(4) == ["Nov 21, 2026", "137.6 more miles", nil, nil])
        #expect(content.tiers.map { $0.opens?.id } == [nil, nil, "miles.2.100", nil, nil, nil])
        #expect(content.cell.caption == "112 miles")
        for (tenths, now, left) in [
            (0, "Under 0.1 miles", "10 more miles"), (10, "1 mile", "9 more miles"), (90, "9 miles", "1 more mile"),
            (99, "9.9 miles", "0.1 more miles"), (85, "8.5 miles", "1.5 more miles")
        ] {
            let content = try Self.losAngeles(.distance(region: 2), tenthMiles: tenths)
            #expect(content.share?.text == now && content.tiers[0].trailing == left, "\(tenths)")
        }
    }

    /// protects=a freeway under way: its share of main lanes, one row, "95% each way", and each way's own percent under
    /// it, north first and west last, in its label too; fails_when=the two ways are swapped, or the share is one way's;
    /// no_claim=how the ways are told apart (`FreewayDirectionsTests`).
    @Test func aFreewayUnderWay() throws {
        let content = try Self.losAngeles(Self.the405, routes: [405: 480], directions: ["south": 34, "north": 62])
        #expect(content.name == "The 405" && content.share?.text == "48% of main lanes")
        #expect(content.share?.spoken == "48 percent of main lanes")
        let row = try #require(content.tiers.first)
        #expect(content.tiers.count == 1 && row.title == "Each way" && row.trailing == "95% each way")
        #expect(content.directions.map(\.text) == ["North 62%", "South 34%"] && !row.isEarned && row.opens == nil)
        #expect(row.accessibilityLabel == "Each way, 95 percent each way, North 62 percent, South 34 percent.")
        let across = try Self.losAngeles(Self.the405, routes: [405: 480], directions: ["west": 0, "east": 97])
        #expect(across.directions.map(\.text) == ["East 97%", "West 0%"])
    }

    /// protects=an earned freeway: its date on the row, which opens its medal, and its share still said;
    /// fails_when="95% each way" stays, or nothing opens; no_claim=its solid look (`TrophyBadgeTests`).
    @Test func anEarnedFreeway() throws {
        let content = try Self.losAngeles(
            Self.the405, routes: [405: 970], directions: ["north": 98, "south": 96], [("freeway.2.405", 20261219)]
        )
        #expect(content.share?.text == "97% of main lanes" && content.tiers.map(\.trailing) == ["Dec 19, 2026"])
        #expect(content.tiers[0].opens?.id == "freeway.2.405" && content.directions.count == 2)
        #expect(content.tiers[0].accessibilityLabel
            == "Each way, December 19, 2026, North 98 percent, South 96 percent.")
    }

    /// protects=the six freeways with no direction data (`FreewayDirectionsTests` has the list from the bundled files),
    /// judged on both ways together: their row is "Main lanes" and "95% next", its date once earned, with no direction
    /// under it, and their cell says "95 percent next"; the 405 beside the 47 keeps "Each way"; fails_when="each way" is
    /// said of one of the six, on its screen or in its cell; no_claim=the medal's and the notification's words.
    @Test(arguments: [(2, 47), (3, 4), (3, 80), (3, 160), (3, 205), (3, 980)] as [(Int, UInt16)])
    func aFreewayWithNoDirections(region id: Int, route: UInt16) throws {
        let region: Region = id == 2 ? .lancaster : .bayArea
        var measures = Trophies.losAngeles([route: 480, 405: 480])
        if id == 3 { measures.directions = [:] }
        for earned in [[], [try Trophies.earned("freeway.\(id).\(route)", 20261219)]] {
            let snapshot = Trophies.snapshot([region: measures], earned), blocks = Trophies.yourBlocks(region)
            let content = try #require(Self.detail(.freeway(region: id, route: route), snapshot, blocks))
            #expect(content.share?.text == "48% of main lanes" && content.directions.isEmpty)
            #expect(content.tiers.map(\.title) == ["Main lanes"])
            #expect(content.tiers.map(\.trailing) == [earned.isEmpty ? "95% next" : "Dec 19, 2026"])
            #expect(content.tiers[0].accessibilityLabel
                == (earned.isEmpty ? "Main lanes, 95 percent next." : "Main lanes, December 19, 2026."))
            let cell = content.cell.accessibilityLabel
            #expect(!cell.contains("each way"))
            #expect(earned.isEmpty == cell.hasSuffix(", 48 percent of main lanes, 95 percent next."))
            if id == 2 {
                let the405 = try #require(Self.detail(Self.the405, snapshot, blocks))
                #expect(the405.tiers.map(\.title) == ["Each way"] && the405.tiers.map(\.trailing) == ["95% each way"])
                #expect(the405.cell.accessibilityLabel.hasSuffix(", 95 percent each way next."))
            }
        }
    }

    // MARK: States

    /// protects=the Detail row while a first count runs: "—", "counting" to VoiceOver, every tier with the dates there are
    /// and nothing left to do, no direction, also when an earlier snapshot has numbers; fails_when=an old number shows, or
    /// the screen waits; no_claim=the count.
    @Test func theFirstCountRuns() throws {
        let counting = Trophies.yourBlocks(.newYorkCity, state: .counting, hasCounted: false)
        let earned = [try Trophies.earned("coverage.1.1.1", 20260914)]
        for snapshot in [
            nil, MilestoneSnapshot(earned: earned), Trophies.snapshot([.newYorkCity: Trophies.newYork([1: 480])], earned)
        ] {
            let content = try #require(Self.detail(Self.manhattan, snapshot, counting))
            #expect(content.share?.text == "\u{2014}" && content.share?.spoken == "counting" && !content.isKept)
            #expect(content.tiers.map(\.trailing)
                == [snapshot == nil ? nil : "Sep 14, 2026", nil, nil, nil, nil, nil, nil])
        }
        let measures = Trophies.losAngeles([405: 970])
        let freeway = try #require(Self.detail(
            Self.the405, Trophies.snapshot([.lancaster: measures], [try Trophies.earned("freeway.2.405", 20261219)]),
            Trophies.yourBlocks(.lancaster, state: .counting, hasCounted: false)
        ))
        #expect(freeway.share?.text == "\u{2014}" && freeway.directions.isEmpty)
        #expect(freeway.tiers.map(\.trailing) == ["Dec 19, 2026"] && freeway.tiers[0].title == "Each way")
    }

    /// protects=a region with no count: the dates, no number, nothing left to do and no direction; fails_when=a zero, or
    /// anything of a freeway's two ways, shows for what is unknown; no_claim=how long a region goes without a count.
    @Test func aRegionWithNoCount() throws {
        let snapshot = Trophies.snapshot([.newYorkCity: Trophies.newYork([1: 480])], [
            try Trophies.earned("freeway.2.405", 20261219), try Trophies.earned("coverage.2.1.1", 20261207),
            try Trophies.earned("miles.2.10", 20261208)
        ])
        let blocks = Trophies.yourBlocks(.newYorkCity)
        let place = try #require(Self.detail(.place(.area(region: 2, code: 1)), snapshot, blocks))
        #expect(place.share == nil && place.isKept)
        #expect(place.tiers.map(\.trailing) == ["Dec 7, 2026", nil, nil, nil, nil, nil, nil])
        let miles = try #require(Self.detail(.distance(region: 2), snapshot, blocks))
        #expect(miles.share == nil && miles.tiers.map(\.trailing) == ["Dec 8, 2026", nil, nil, nil, nil, nil])
        let freeway = try #require(Self.detail(Self.the405, snapshot, blocks))
        #expect(freeway.share == nil && freeway.directions.isEmpty && freeway.tiers[0].title == "Main lanes")
        #expect(freeway.tiers.map(\.trailing) == ["Dec 19, 2026"])
    }

    /// protects=a count that fails leaves no content, so the screen keeps its last, or says Your Blocks' line for that
    /// region; fails_when=a failed region still has numbers, or the line is missing; no_claim=that the screen shows it.
    @Test func aCountThatFails() throws {
        let good = Trophies.snapshot(
            [.newYorkCity: Trophies.newYork([1: 480]), .lancaster: Trophies.losAngeles([:])],
            [try Trophies.earned("coverage.1.1.1")]
        )
        #expect(Self.detail(Self.manhattan, good)?.isKept == true)
        #expect(Self.detail(Self.manhattan, good, failed: [1]) == nil)
        #expect(Self.detail(.distance(region: 2), good, failed: [1]) != nil)

        let viewModel = try #require(try TrophyCity(walked: [1: [1: 50]], earned: ["coverage.1.1.1"])).viewModel()
        #expect(viewModel.countFailure(ofRegion: 1) == nil && viewModel.countFailure(ofRegion: 2) == nil)
        #expect(viewModel.milestoneDetail(Self.manhattan)?.isKept == true)
        viewModel.regionCounts[1]?.state = .unavailable
        #expect(viewModel.countFailure(ofRegion: 1) == .streetMapUnavailable)
        #expect(viewModel.milestoneDetail(Self.manhattan) == nil)
    }

    // MARK: Which have one

    /// protects=every cell that opens a detail has one with its own badge, and no other: a first and a neighborhood have
    /// none, nor has a freeway not driven; fails_when=a cell leads to an empty screen; no_claim=the screen.
    @Test func everyCellWithADetailHasOne() throws {
        let snapshot = try Trophies.everything()
        let blocks = Trophies.yourBlocks(.lancaster, [.newYorkCity, .bayArea])
        let (rows, trophies) = Trophies.make(snapshot, blocks)
        for row in rows.groups.flatMap(\.rows) {
            let cell = try Trophies.cell(trophies, row.id)
            let detail = Content(row.ladder, in: rows, snapshot: snapshot)
            #expect((detail != nil) == (cell.opens != nil), "\(row.id)")
            #expect(detail.map { $0.cell == cell } ?? row.ladder.isFirst, "\(row.id)")
        }
        #expect(Content(.freeway(region: 2, route: 5), in: rows, snapshot: snapshot) == nil)
        let village = MilestoneLadder.place(.neighborhood(region: 1, code: "MN0202"))
        #expect(Content(village, in: rows, snapshot: snapshot) == nil)
    }
}
