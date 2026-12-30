//
//  TrophyCaseContentTests.swift
//  BodegasNYCTests
//
//  What the trophy case holds (#323 PR 1, eng E1, design DS2 to DS7, DS10 and
//  the states table), as a function of the milestones' content, without a
//  view.
//

import Foundation
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct TrophyCaseContentTests {
    typealias Content = TrophyCaseContent

    static func earned(_ id: String, _ day: Int = 20261030, celebrated: Bool = false) throws -> EarnedMilestone {
        EarnedMilestone(
            milestone: try #require(MilestoneCatalog.milestone(id: id)),
            entry: MilestoneEntry(
                id: id, earnedDay: day, isDayKnown: true, recordedAt: Date(timeIntervalSince1970: 0), seen: celebrated,
                celebrated: celebrated
            )
        )
    }

    /// The 2026-10 header counts.
    private static let totals: [UInt8: Int] = [1: 9_300, 2: 13_987, 3: 23_462, 4: 37_882, 5: 14_729]

    static func newYork(_ walked: [UInt8: Int]) -> MilestoneMeasures {
        var measures = MilestoneMeasures()
        for (code, total) in totals {
            measures.areas[code] = .init(count: walked[code] ?? 0, total: total)
            measures.region.count += walked[code] ?? 0
            measures.region.total += total
        }
        measures.walkedBlocks = measures.region.count
        return measures
    }

    /// 112 miles walked, and per route tenths driven of 1,000.
    static func losAngeles(_ routes: [UInt16: Int]) -> MilestoneMeasures {
        var measures = MilestoneMeasures()
        measures.areas[1] = .init(count: 1_217, total: 8_112)
        measures.region = .init(count: 1_217, total: 283_835)
        measures.walkedMillimeters = 112 * MilestoneTiers.millimetersPerMile
        measures.routes = routes.mapValues { .init(count: $0, total: 1_000) }
        measures.directions = [405: ["north": .init(count: 400, total: 500), "south": .init(count: 80, total: 500)]]
        return measures
    }

    static func snapshot(_ measures: [Region: MilestoneMeasures], _ earned: [EarnedMilestone]) -> MilestoneSnapshot {
        var snapshot = MilestoneSnapshot(earned: earned)
        for (region, measures) in measures {
            snapshot.regions[region.id] = .init(measures: measures, next: MilestoneStep.next(
                among: MilestoneCatalog.milestones(
                    in: region, routes: measures.routes.keys.sorted().map { .init(id: $0, name: "", physicalIDs: []) }
                ),
                measures: measures, earned: Set(earned.map(\.id))
            ))
        }
        return snapshot
    }

    static func yourBlocks(
        _ region: Region, _ others: [Region] = [], state: StreetsWalkedViewModel.CountState = .ready,
        hasCounted: Bool = true
    ) -> YourBlocksContent {
        func progress(_ region: Region) -> [AreaProgress] {
            region.countedAreas.map { AreaProgress(area: $0, walked: 1, total: 100) }
        }
        return YourBlocksContent(
            countState: state, hasCounted: hasCounted, region: region, progress: hasCounted ? progress(region) : [],
            isRecording: true, motion: .authorized,
            otherRegions: others.map {
                YourBlocksRegion(region: $0, countState: .ready, hasCounted: true, progress: progress($0))
            }
        )
    }

    private static let tile = Content.Neighborhoods(
        region: 1, row: .init(value: "9 of 197 started", accessibilityLabel: "Neighborhoods, 9 of 197 started.")
    )

    /// Both contents of one snapshot.
    static func make(
        _ snapshot: MilestoneSnapshot?, _ yourBlocks: YourBlocksContent, tile: Content.Neighborhoods? = nil,
        failed: Set<Int> = [], lastActive: Region = .newYorkCity
    ) -> (rows: MilestonesContent, trophies: Content) {
        let rows = MilestonesContent(snapshot: snapshot, yourBlocks: yourBlocks, failedRegions: failed)
        return (rows, Content(
            rows, snapshot: snapshot, neighborhoods: tile, phase: yourBlocks.phase, lastActive: lastActive
        ))
    }

    static func cells(_ content: Content) -> [Content.Cell] {
        content.panels.flatMap(\.sections).flatMap(\.cells)
    }

    static func cell(_ content: Content, _ id: String) throws -> Content.Cell {
        try #require(cells(content).first { $0.id == id }, "no cell \(id)")
    }

    private static func freeway(_ cell: Content.Cell) throws -> Content.FreewayFace {
        guard case .freeway(let face) = cell.badge else { throw Wrong() }
        return face
    }

    private static func distance(_ cell: Content.Cell) throws -> Content.DistanceFace {
        guard case .distance(let face) = cell.badge else { throw Wrong() }
        return face
    }

    private struct Wrong: Error {}

    private static let everyRegion: [Region] = [.newYorkCity, .lancaster, .bayArea]

    static func everything() throws -> MilestoneSnapshot {
        var bay = MilestoneMeasures()
        bay.region = .init(count: 40, total: 219_000)
        bay.routes = [80: .init(count: 1, total: 900), 280: .init(count: 880, total: 900)]
        return snapshot(
            [.newYorkCity: newYork([1: 480]), .lancaster: losAngeles([405: 480, 14: 990, 5: 0]), .bayArea: bay],
            [
                try earned("freeway.2.14", 20261219), try earned("freeway.3.280", 20261218),
                try earned("first.counted.2.1", 20261206), try earned("coverage.1.1.5"),
                try earned("coverage.1.1.1", 20261029), try earned("first.walked", 20261023)
            ]
        )
    }

    // MARK: What is listed

    /// protects=criterion 3: with nothing earned, with New York alone and with three regions with freeways, there is one
    /// cell for each row of `MilestonesContent.groups`, in its group and order, and nothing else but the tile;
    /// fails_when=a ladder is lost, doubled, or moved to another panel; no_claim=which rows there are
    /// (`MilestonesContentTests`).
    @Test func everyRowHasOneCell() throws {
        let cases: [(MilestoneSnapshot, YourBlocksContent)] = [
            (Self.snapshot([.newYorkCity: Self.newYork([:])], []), Self.yourBlocks(.newYorkCity)),
            (
                Self.snapshot([.newYorkCity: Self.newYork([1: 480])], [try Self.earned("coverage.1.1.1")]),
                Self.yourBlocks(.newYorkCity)
            ),
            (try Self.everything(), Self.yourBlocks(.lancaster, [.newYorkCity, .bayArea]))
        ]
        for (snapshot, yourBlocks) in cases {
            for tile in [nil, Self.tile] {
                let (rows, trophies) = Self.make(snapshot, yourBlocks, tile: tile)
                #expect(!rows.groups.isEmpty)
                #expect(trophies.panels.map(\.id) == rows.groups.map(\.id))
                #expect(trophies.panels.map(\.title) == rows.groups.map(\.title))
                for (panel, group) in zip(trophies.panels, rows.groups) {
                    let ids = panel.sections.flatMap(\.cells).map(\.id)
                    #expect(ids.filter { $0 != "neighborhoods" } == group.rows.map(\.id))
                    #expect(ids.contains("neighborhoods") == (tile != nil && group.id == 1))
                }
            }
        }
    }

    /// protects=DS10 and criterion 10: places, distance and freeways under their subheads in that order, the
    /// Neighborhoods tile last of New York's places with the row's own words, firsts a last panel with no subhead, and
    /// no subhead over nothing; fails_when=a family is missing, out of order or empty, or the tile is elsewhere;
    /// no_claim=how they look.
    @Test func familiesHaveSubheads() throws {
        let trophies = Self.make(
            try Self.everything(), Self.yourBlocks(.lancaster, [.newYorkCity, .bayArea]), tile: Self.tile
        ).trophies
        #expect(trophies.panels.map(\.title) == ["Los Angeles County", "New York City", "The Bay", "Firsts"])
        #expect(trophies.panels.map { $0.sections.map { $0.family.title?.copy.text } } == [
            ["Places", "Distance", "Freeways"], ["Places", "Distance"], ["Places", "Distance", "Freeways"], [nil]
        ])
        let last = try #require(trophies.panels[1].sections[0].cells.last)
        #expect(last.badge == .neighborhoods && last.name == "Neighborhoods" && last.caption == "9 of 197 started")
        #expect(last.accessibilityIdentifier == "milestones.neighborhoods")
        #expect(last.accessibilityLabel == "Neighborhoods, 9 of 197 started." && last.tiers.isEmpty)
        #expect(trophies.panel(ofCell: "2.freeway.405") == 2 && trophies.panel(ofCell: "neighborhoods") == 1)
        #expect(trophies.panel(ofCell: "2.freeway.7") == nil)
    }

    /// protects=criteria 4 and 17: a freeway with nothing driven has no cell, and one with a single tenth has one whose
    /// marker fills above zero; fails_when=an undriven freeway is listed, or a started one is empty;
    /// no_claim=that one part in a thousand is wide enough to see.
    @Test func aFreewayIsThereOnceDriven() throws {
        let snapshot = Self.snapshot([.lancaster: Self.losAngeles([405: 1, 5: 0])], [])
        let trophies = Self.make(snapshot, Self.yourBlocks(.lancaster)).trophies
        #expect(!Self.cells(trophies).contains { $0.id == "2.freeway.5" })
        let face = try Self.freeway(Self.cell(trophies, "2.freeway.405"))
        #expect(face.driven > 0 && face.driven < 0.01 && !face.isEarned && face.number == "405")
    }

    /// protects=criterion 19: one more tenth driven changes the marker's fill; fails_when=the fill waits for a whole
    /// block or for the percent under it to move; no_claim=how the tenths are counted.
    @Test func aTenthMovesTheFill() throws {
        let fills = try [480, 481].map { tenths in
            let snapshot = Self.snapshot([.lancaster: Self.losAngeles([405: tenths])], [])
            return try Self.freeway(
                Self.cell(Self.make(snapshot, Self.yourBlocks(.lancaster)).trophies, "2.freeway.405")
            ).driven
        }
        #expect(fills == [0.48, 0.481])
    }

    // MARK: What a cell says

    /// protects=DS4 to DS7: each family's caption and what its badge draws: a place's percent and seven tiers, the
    /// newest distance tier earned or the next one, a freeway's percent or "Earned", a first's date and glyph;
    /// fails_when=a number is another family's, the struck number is not the newest tier's, or an earned freeway shows a
    /// percent; no_claim=the drawing.
    @Test func eachFamilySaysItsNumber() throws {
        var snapshot = try Self.everything()
        snapshot.earned += [try Self.earned("miles.2.100"), try Self.earned("miles.2.50"), try Self.earned("miles.2.10")]
        let trophies = Self.make(snapshot, Self.yourBlocks(.lancaster, [.newYorkCity, .bayArea])).trophies

        let manhattan = try Self.cell(trophies, "1.1")
        #expect(manhattan.name == "Manhattan" && manhattan.caption == "5.1%")
        #expect(manhattan.tiers == [true, true, false, false, false, false, false])
        #expect(manhattan.badge == .place(.area(region: 1, code: 1)))

        let blocks = try Self.cell(trophies, "1.distance")
        #expect(blocks.caption == "480 blocks")
        #expect(try Self.distance(blocks) == .init(number: "100", unit: "BLOCKS", isEarned: false))
        let miles = try Self.cell(trophies, "2.distance")
        #expect(miles.caption == "112 miles" && miles.tiers.filter(\.self).count == 3)
        #expect(try Self.distance(miles) == .init(number: "100", unit: "MILES", isEarned: true))

        let under = try Self.cell(trophies, "2.freeway.405"), done = try Self.cell(trophies, "2.freeway.14")
        #expect(under.name == "The 405" && under.caption == "48%" && under.tiers.isEmpty)
        #expect(done.name == "The 14" && done.caption == "Earned")
        #expect(try Self.freeway(under).isEarned == false && Self.freeway(done).isEarned)
        #expect(try Self.cell(trophies, "3.freeway.280").name == "280")

        let first = try Self.cell(trophies, "first.walked")
        #expect(first.name == "First block walked" && first.caption == "Oct 23, 2026" && first.badge == .first(.walked))
        #expect(try Self.cell(trophies, "first.counted.2.1").badge == .first(.place))
    }

    /// protects=DS5's "the region's walked colour": a first of a place takes its region's, and one of no region the last
    /// active region's, as its medal on the map does; fails_when=someone who walks only in Los Angeles sees New York's
    /// cyan; no_claim=the drawing.
    @Test(arguments: [Region.newYorkCity, .lancaster, .bayArea])
    func aFirstOfNoRegionTakesTheLastActiveOnes(lastActive: Region) throws {
        let trophies = Self.make(
            try Self.everything(), Self.yourBlocks(.lancaster, [.newYorkCity, .bayArea]), lastActive: lastActive
        ).trophies
        #expect(try Self.cell(trophies, "first.walked").palette == lastActive.palette)
        #expect(try Self.cell(trophies, "first.counted.2.1").palette == Region.lancaster.palette)
    }

    /// protects=criterion 5: VoiceOver hears the row's own label in a cell, a freeway's with a capital;
    /// fails_when=the tiers, the number or the date are lost; no_claim=that a cell is one element (UI tests).
    @Test func aCellSaysTheRowsLabel() throws {
        let (rows, trophies) = Self.make(
            try Self.everything(), Self.yourBlocks(.lancaster, [.newYorkCity, .bayArea])
        )
        let labels = rows.groups.flatMap(\.rows).map(\.accessibilityLabel)
        #expect(Self.cells(trophies).map { $0.accessibilityLabel.lowercased() } == labels.map { $0.lowercased() })
        #expect(try Self.cell(trophies, "1.1").accessibilityLabel
            == "Manhattan, 2 of 7 tiers, 5.1 percent now, 10 percent next, October 30, 2026.")
        #expect(try Self.cell(trophies, "2.freeway.405").accessibilityLabel
            == "The 405, 48 percent of main lanes, 95 percent each way next.")
        #expect(Self.cells(trophies).allSatisfy { $0.accessibilityLabel.first?.isLowercase == false })
    }

    /// protects=DS11, DS12 and their hints: a place, a distance and a freeway open their detail, with nothing earned, with
    /// a small one not celebrated and with a big one that was; a big one not celebrated opens its medal first, the newest
    /// such, and lands on the detail; the tile opens Neighborhoods; a first opens nothing; fails_when=a celebrated
    /// medal still comes first, one not celebrated is buried, or a first is a button; no_claim=the screens they open.
    @Test func whatACellOpens() throws {
        let manhattan = MilestoneLadder.place(.area(region: 1, code: 1))
        func opens(_ id: String, _ earned: [(id: String, celebrated: Bool)]) throws -> Content.Opens? {
            let earned = try earned.map { try Self.earned($0.id, celebrated: $0.celebrated) }
            let snapshot = Self.snapshot([.newYorkCity: Self.newYork([1: 2_400])], earned)
            return try Self.cell(Self.make(snapshot, Self.yourBlocks(.newYorkCity), tile: Self.tile).trophies, id).opens
        }
        #expect(try opens("1.1", []) == .detail(manhattan))
        #expect(try opens("1.distance", []) == .detail(.distance(region: 1)))
        #expect(try opens("1.1", [("coverage.1.1.5", false)]) == .detail(manhattan))
        #expect(try opens("1.1", [("coverage.1.1.10", true), ("coverage.1.1.5", false)]) == .detail(manhattan))
        for older in [true, false] {
            let new = try Self.earned("coverage.1.1.25", celebrated: false)
            #expect(try opens("1.1", [("coverage.1.1.25", false), ("coverage.1.1.10", older)])
                == .medal(new, then: manhattan))
        }
        let buried = try Self.earned("coverage.1.1.10", celebrated: false)
        #expect(try opens("1.1", [("coverage.1.1.25", true), ("coverage.1.1.10", false)])
            == .medal(buried, then: manhattan))
        #expect(try opens("first.walked", [("first.walked", false)]) == nil)
        #expect(try opens("neighborhoods", []) == .neighborhoods)
        #expect(try Self.cell(Self.make(Self.everything(), Self.yourBlocks(.lancaster, [.bayArea])).trophies, "2.freeway.405")
            .opens == .detail(.freeway(region: 2, route: 405)))

        #expect(Content.Opens.detail(manhattan).hint.copy.text == "Shows the milestone.")
        #expect(Content.Opens.medal(buried, then: manhattan).hint.copy.text == "Opens the medal.")
        #expect(Content.Opens.neighborhoods.hint.copy.text == "Opens Neighborhoods.")
    }

    // MARK: States

    /// protects=the states table while a first count runs: every place's name at once with rings, "—" for each number
    /// and on the distance face, "counting" for VoiceOver, and no freeway; fails_when=the screen waits, a number shows,
    /// or it reads as zero; no_claim=the count.
    @Test func theFirstCountRuns() throws {
        for snapshot in [nil, MilestoneSnapshot()] {
            let trophies = Self.make(snapshot, Self.yourBlocks(.newYorkCity, state: .counting, hasCounted: false)).trophies
            #expect(trophies.state == .listed && !trophies.hasCounts)
            #expect(Self.cells(trophies).map(\.name) == [
                "New York City", "Manhattan", "Brooklyn", "Queens", "Bronx", "Staten Island", "Blocks walked"
            ])
            #expect(Self.cells(trophies).allSatisfy { $0.caption == "\u{2014}" && !$0.tiers.contains(true) })
            #expect(try Self.distance(Self.cell(trophies, "1.distance"))
                == .init(number: "\u{2014}", unit: "BLOCKS", isEarned: false))
            #expect(try Self.cell(trophies, "1.1").accessibilityLabel.contains("counting"))
        }
    }

    /// protects=the states table with nothing earned: the line over every place at "0%" with seven rings;
    /// fails_when=the line or a place is missing, or a freeway is there; no_claim=the line's own wording for another
    /// region.
    @Test func nothingEarned() throws {
        let trophies = Self.make(
            Self.snapshot([.newYorkCity: Self.newYork([:])], []), Self.yourBlocks(.newYorkCity)
        ).trophies
        #expect(trophies.state == .empty(line: "Nothing yet. One percent of Manhattan is 93 blocks."))
        let manhattan = try Self.cell(trophies, "1.1")
        #expect(manhattan.caption == "0%" && manhattan.tiers == Array(repeating: false, count: 7))
        #expect(try Self.distance(Self.cell(trophies, "1.distance")).number == "100")
        #expect(!Self.cells(trophies).contains { if case .freeway = $0.badge { true } else { false } })
    }

    /// protects=criterion 6 and the states table for a region with no count: only what the ledger has, an earned
    /// freeway solid with its date, a place with its dots and its date, and no number; fails_when=a percent, "Earned"
    /// or a place without a milestone shows; no_claim=how long a region goes without a count.
    @Test func aRegionWithNoCount() throws {
        let snapshot = Self.snapshot(
            [.newYorkCity: Self.newYork([1: 480])],
            [try Self.earned("freeway.2.405", 20261219), try Self.earned("coverage.2.1.1", 20261207)]
        )
        let trophies = Self.make(snapshot, Self.yourBlocks(.newYorkCity)).trophies
        let county = try #require(trophies.panels.first { $0.id == 2 })
        #expect(county.sections.flatMap(\.cells).map(\.id) == ["2.1", "2.freeway.405"])
        let freeway = try Self.cell(trophies, "2.freeway.405")
        #expect(try Self.freeway(freeway).isEarned && freeway.caption == "Dec 19, 2026" && !freeway.hasCount)
        let place = try Self.cell(trophies, "2.1")
        #expect(place.caption == "Dec 7, 2026" && place.tiers.first == true)
    }

    /// protects=the states table when a count fails: Your Blocks' reason with no panels, or the last numbers when the
    /// screen was open; fails_when=an open screen goes blank, or one opened after shows old numbers;
    /// no_claim=when a count fails.
    @Test func aCountThatFails() throws {
        let good = Self.make(
            Self.snapshot([.newYorkCity: Self.newYork([1: 480])], [try Self.earned("coverage.1.1.1")]),
            Self.yourBlocks(.newYorkCity)
        ).trophies
        #expect(good.hasCounts)
        let bad = Self.make(nil, Self.yourBlocks(.newYorkCity, state: .failed, hasCounted: false), failed: [1]).trophies
        #expect(bad.state == .failed(.countFailed) && bad.panels.isEmpty)
        #expect(bad.shown(over: good) == good && bad.shown(over: nil) == bad)
        #expect(good.shown(over: bad) == good)
    }

    /// protects=a failed trophy case always says why: outside every region with nothing walked in the active one, a
    /// milestone's own region that fails leaves nothing to list and no failure in the active region's phase;
    /// fails_when=that screen is blank; no_claim=which region's failure it is.
    @Test(arguments: [true, false])
    func aFailureElsewhereHasItsLine(hasCounted: Bool) throws {
        let outside = YourBlocksContent(
            countState: hasCounted ? .ready : .counting, hasCounted: hasCounted, region: .newYorkCity,
            progress: hasCounted ? Region.newYorkCity.countedAreas.map { .init(area: $0, walked: 0, total: 100) } : [],
            isRecording: true, motion: .authorized, isOutside: true
        )
        #expect(outside.phase == (hasCounted ? .zero : .counting) && outside.regions.isEmpty)
        let trophies = Self.make(Self.snapshot([:], [try Self.earned("coverage.2.1.5")]), outside, failed: [2]).trophies
        #expect(trophies.panels.isEmpty)
        guard case .failed(let phase) = trophies.state else {
            Issue.record("\(trophies.state)")
            return
        }
        #expect(YourBlocksSheet.failureLine(phase) == .countFailed)
    }
}
