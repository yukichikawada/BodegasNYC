//
//  NeighborhoodContentTests.swift
//  BodegasNYCTests
//
//  What a neighborhood milestone says and where it leads (#297 PR 1, design
//  DS5, DS7 to DS11, DS13), without a view.
//

import Foundation
import SwiftData
import SwiftUI
import Testing
import UIKit

@testable import BodegasNYC

@Suite
@MainActor
struct NeighborhoodContentTests {
    private typealias F = StreetFixtures
    private typealias M = MilestoneFixtures
    private typealias N = NeighborhoodFixtures

    /// Greenwich Village at `count` of its 203 blocks, and Manhattan at 400 of 9,300.
    private static func measures(_ count: Int, westVillage: Int = 0) -> MilestoneMeasures {
        var measures = MilestoneMeasures()
        measures.areas[1] = .init(count: 400, total: 9_300)
        measures.region = .init(count: 400, total: 99_360)
        measures.walkedBlocks = 400
        measures.neighborhoods = [
            N.village: .init(count: count, total: 203), N.westVillage: .init(count: westVillage, total: 200)
        ]
        return measures
    }

    private static func snapshot(
        _ count: Int, westVillage: Int = 0, earned: [EarnedMilestone] = [], reveal: Bool = false
    ) throws -> MilestoneSnapshot {
        let measures = measures(count, westVillage: westVillage)
        let milestones = MilestoneCatalog.milestones(
            in: .newYorkCity, routes: [], neighborhoods: Region.newYorkCity.neighborhoods
        )
        let next = MilestoneStep.next(among: milestones, measures: measures, earned: Set(earned.map(\.id)))
        var snapshot = MilestoneSnapshot(earned: earned, regions: [1: .init(measures: measures, next: next)])
        snapshot.reveal = reveal ? .pending : .none
        return snapshot
    }

    private static func content(_ snapshot: MilestoneSnapshot) -> MilestonesContent {
        let region = Region.newYorkCity
        return MilestonesContent(snapshot: snapshot, yourBlocks: YourBlocksContent(
            countState: .ready, hasCounted: true, region: region,
            progress: region.countedAreas.map { AreaProgress(area: $0, walked: 0, total: 100) },
            isRecording: true, motion: .authorized
        ))
    }

    // MARK: Rows

    /// protects=DS5 and DS11: an earned neighborhood is one row by its newest tier with four dots, the number now and
    /// the next tier, one under way is a row by its name, and neither is in the full list; fails_when=its tiers take
    /// two rows, the row has a borough's seven dots, or See All lists it; no_claim=how the rows look, and the row's
    /// tap (PR 2).
    @Test func rowsAreInYourBlocksOnly() throws {
        let earned = [N.earned(N.id("50"), 20261121), N.earned(N.id("25"), 20261114)]
        let content = Self.content(try Self.snapshot(120, westVillage: 40, earned: earned))
        let row = try #require(content.latest.first)
        #expect(content.latest.count == 1 && row.id.hasSuffix("1.MN0202"))
        #expect(row.ladder == .place(N.subject()))
        #expect(row.title == "Walked half of Greenwich Village.")
        #expect(row.tiers == [true, true, false, false])
        #expect(row.numbers?.text == "59% now \u{00B7} 75% next" && row.date?.text == "Nov 21, 2026")
        #expect(row.accessibilityLabel
            == "Walked half of Greenwich Village, 2 of 4 tiers, 59 percent now, 75 percent next, November 21, 2026.")
        let next = try #require(content.next.first { $0.ladder == .place(N.subject(N.westVillage)) })
        #expect(next.title == "West Village" && next.tiers == [false, false, false, false])
        #expect(next.numbers?.text == "20% now \u{00B7} 25% next")
        #expect(!content.next.contains { $0.ladder == row.ladder })

        let listed = content.groups.flatMap(\.rows).map(\.ladder)
        #expect(!listed.isEmpty && !listed.contains(row.ladder) && !listed.contains(next.ladder))
        #expect(Self.content(try Self.snapshot(0)).next.allSatisfy { $0.ladder != row.ladder })
    }

    /// protects=DS11: a tier stays earned when the count drops, beside the true number, and a finished one with every
    /// tier has nothing next; the number rounds down under a tier; fails_when=a dot empties, 49.8 shows as 50, or
    /// "100% next" is asked for; no_claim=how a count drops.
    @Test func earnedAndNowAreSeparate() throws {
        let four = ["25", "50", "75", "finished"].map { N.earned(N.id($0)) }
        func row(_ count: Int, _ earned: [EarnedMilestone]) throws -> MilestoneRow {
            try #require(Self.content(try Self.snapshot(count, earned: earned)).latest.first)
        }
        let dropped = try row(184, four.reversed())
        #expect(dropped.title == "Finished Greenwich Village." && dropped.tiers == [true, true, true, true])
        #expect(dropped.numbers?.text == "90% now" && dropped.opens?.id == N.id("finished"))
        let near = try row(101, [N.earned(N.id("25"))])
        #expect(near.numbers?.text == "49% now \u{00B7} 50% next" && near.opens == nil)
        let last = try row(192, Array(four.prefix(3).reversed()))
        #expect(last.numbers?.text == "94% now \u{00B7} 95% next")
        #expect(last.accessibilityLabel.contains("95 percent next"))
    }

    // MARK: Words and faces

    /// protects=DS7 and DS8 to the letter: each tier's sentence and medal face, in the region's walked colour, and
    /// "finished" under a checkmark, never "all" or "95%"; fails_when=a word, the colour or the symbol changes;
    /// no_claim=the drawing (the kept pictures).
    @Test func sentencesAndFaces() throws {
        let region = Region.newYorkCity
        let four = MilestoneCatalog.neighborhood(N.subject())
        #expect(four.map { AppCopy.milestoneName($0, in: region).text } == [
            "Walked a quarter of Greenwich Village.", "Walked half of Greenwich Village.",
            "Walked three quarters of Greenwich Village.", "Finished Greenwich Village."
        ])
        #expect(four.map { AppCopy.milestoneEvent($0, in: region) } == four.map { AppCopy.milestoneName($0, in: region) })
        let medals = try four.map { try #require(MilestoneMedal($0, in: region)) }
        #expect(medals.map(\.top) == Array(repeating: "Greenwich Village", count: 4))
        #expect(medals.map(\.number) == ["25%", "50%", "75%", ""])
        #expect(medals.map(\.bottom) == ["Of Its Blocks", "Of Its Blocks", "Of Its Blocks", "Finished"])
        #expect(medals.map(\.symbol) == [nil, nil, nil, "checkmark"])
        #expect(medals.allSatisfy { $0.metal == .walked(.newYork) })
    }

    /// protects=the voice for all 197 names and every tier: name, row title, count line and notification keep the
    /// app's rules, and VoiceOver's form has no dot; fails_when=a city name breaks a rule or a dot is spoken;
    /// no_claim=how it reads aloud (a phone).
    @Test func everyNameKeepsTheVoice() throws {
        let neighborhoods = try #require(Region.newYorkCity.neighborhoods)
        for neighborhood in neighborhoods.all {
            var measures = MilestoneMeasures()
            measures.neighborhoods[neighborhood.code] = .init(
                count: neighborhood.blockCount, total: neighborhood.blockCount
            )
            let snapshot = MilestoneSnapshot(regions: [1: .init(measures: measures)])
            for milestone in MilestoneCatalog.neighborhood(N.subject(neighborhood.code)) {
                let note = try #require(AppCopy.milestoneNotification([N.earned(milestone.id)], in: snapshot))
                let name = AppCopy.milestoneName(milestone, in: .newYorkCity)
                #expect(note.title == name && name.text.contains(neighborhood.name), "\(name.text)")
                let label = AppCopy.milestoneRowLabel(title: name.text, tiers: [true], numbers: nil, date: nil)
                let detail = try #require(AppCopy.milestoneDetail(milestone, measures: measures))
                for copy in [name, label, detail, note.title, note.body].compactMap(\.self) {
                    #expect(VoiceRule.allCases.allSatisfy { $0.passes(copy) }, "\(copy.text)")
                }
                #expect(!label.text.contains("\u{00B7}"), "\(label.text)")
            }
        }
    }

    /// protects=DS13 for all 197 names: the medal's top line fits its lines at the least size, a short one is one of
    /// the name's places, no two are alike, and the full list is kept with the run; a bracket is whole and beside the
    /// place it follows in the name; and no line of any of the medals, as SwiftUI lays it out at the sizes the screen
    /// draws it at, is cut, nor the name on the counter's plate; fails_when=a line does not fit, two neighborhoods have
    /// one line, a bracket has an ellipsis in it or none to close it, or a bracket is on a place that does not have it;
    /// no_claim=how it looks (the kept pictures).
    @Test func everyNameHasATopLine() throws {
        let neighborhoods = try #require(Region.newYorkCity.neighborhoods)
        let names = neighborhoods.all.map(\.name)
        var printed: [String] = [], cut = 0
        for neighborhood in neighborhoods.all {
            let line = MilestoneMedal.topLine(neighborhood.name, among: names)
            let plain = line.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\n", with: " ")
            #expect(MilestoneMedalWords.fitsTop(line), "\(neighborhood.name): \(line)")
            if plain != neighborhood.name {
                cut += 1
                let places = neighborhood.name.components(separatedBy: " \u{00B7} ")
                let start = plain.replacingOccurrences(of: "\u{2026}", with: "").components(separatedBy: " (")[0]
                #expect(places.contains { $0.hasPrefix(start) } && !start.isEmpty, "\(neighborhood.name): \(line)")
            }
            let hasRightBrackets = plain.components(separatedBy: " \u{00B7} ").allSatisfy { place in
                !place.contains("(") || neighborhood.name.components(separatedBy: " \u{00B7} ").contains(place)
            }
            #expect(hasRightBrackets, "\(neighborhood.name): \(line)")
            let brackets = plain.split(separator: "(").dropFirst()
            #expect(brackets.allSatisfy { $0.contains(")") && !$0.contains("\u{2026}") }, "\(line)")
            printed.append(plain == neighborhood.name && !line.contains("\n")
                ? plain : "\(neighborhood.name) -> \(line.replacingOccurrences(of: "\n", with: " / "))")
        }
        #expect(printed.count == 197 && cut < 197)
        let lines = names.map { MilestoneMedal.topLine($0, among: names) }
        #expect(Set(lines).count == lines.count, "\(Dictionary(grouping: lines) { $0 }.filter { $1.count > 1 }.keys)")
        for neighborhood in neighborhoods.all {
            let milestone = try #require(MilestoneCatalog.milestone(id: N.id("50", neighborhood.code)))
            let medal = try #require(MilestoneMedal(milestone, in: .newYorkCity))
            for diameter in [128, 157, 202, 217, 237] as [CGFloat] {
                let isCut = MilestoneMedalPicture.cutsAWord(medal, diameter: diameter)
                #expect(isCut == false, "\(medal.top) at \(diameter)")
            }
            for size in [CGSize(width: 375, height: 667), CGSize(width: 402, height: 874)] {
                let layout = MilestoneStageLayout(size: size, isCompact: false, isAccessibilitySize: false)
                let font = UIFont.systemFont(ofSize: layout.counterSize * 0.26 * 0.6, weight: .heavy, width: .condensed)
                let width = (medal.topOnOneLine as NSString).size(withAttributes: [.font: font]).width
                #expect(width <= layout.counterPlate.width - 24, "\(medal.topOnOneLine) on the plate: \(width)")
            }
        }
        Attachment.record(printed.joined(separator: "\n"), named: "neighborhood-top-lines.txt")
        print("NEIGHBORHOOD-TOP-LINES \(cut) shortened\n" + printed.joined(separator: "\n"))
    }

    /// protects=DS13's order, whatever the widths: whole, then the first place with its own bracket, then that
    /// bracket on its own line, then the place cut from the end, bracket kept; a later place's bracket is its own, and
    /// that place stands in only when another name has the first; fails_when=a bracket moves or is cut, or a step is
    /// skipped; no_claim=which names need it.
    @Test func howATopLineIsShortened() {
        func line(_ name: String, _ limit: Int, among names: [String] = []) -> String {
            MilestoneMedal.topLine(name, among: names) { $0.split(separator: "\n").allSatisfy { $0.count <= limit } }
        }
        #expect(line("Alpha \u{00B7} Beta (East)", 40) == "Alpha\u{00A0}\u{00B7} Beta (East)")
        #expect(line("Alpha \u{00B7} Beta (East)", 14, among: ["Alpha \u{00B7} Beta (East)", "Beta (West)"]) == "Alpha")
        for other in ["Alpha", "Gamma \u{00B7} Alpha", "Alpha (West)"] {
            #expect(line("Alpha \u{00B7} Beta (East)", 14, among: [other]) == "Beta (East)", "\(other)")
        }
        #expect(line("Alphabet (East)", 10) == "Alphabet\n(East)")
        #expect(line("Alphabet (East)", 7) == "Alphab\u{2026}\n(East)")
        #expect(line("Alpha (North) \u{00B7} Beta", 14) == "Alpha (North)")
        #expect(line("Alpha (North) \u{00B7} Beta (East)", 14) == "Alpha (North)")
        #expect(line("Alpha \u{00B7} Beta", 8) == "Alpha")
        #expect(line("Alphabetical", 6) == "Alpha\u{2026}")
        #expect(line("Alpha Beta", 7) == "Alpha\u{2026}")
    }

    // MARK: Where they lead

    /// protects=DS9 as amended: a big tier alone opens its medal, a small one alone its neighborhood, several that are
    /// all neighborhoods' the Neighborhoods screen, and several with another family among them the trophy case at the
    /// first cell one of them has (#323), from the map's medal and a notification alike, each with the hint that says so; fails_when=neighborhoods lead to the list, where
    /// they have no row, or a mixed fan leaves it; no_claim=that the screens open (`NeighborhoodsUITests`).
    @Test func whatATapOpens() throws {
        for (tier, big) in [("25", false), ("50", true), ("75", false), ("finished", true)] {
            let earned = N.earned(N.id(tier))
            let offer = try #require(MilestoneOffer(try Self.snapshot(203, earned: [earned])))
            let expected = big ? MilestoneOffer.Destination.screen(earned) : .neighborhood(region: 1, code: N.village)
            #expect(offer.opens == expected && MilestoneOffer.destination(for: [earned]) == expected, "\(tier)")
            let snapshot = try Self.snapshot(203, earned: [earned])
            let face = try #require(MilestoneMapMedal.Face(offer, in: snapshot, lastActive: .bayArea))
            #expect(face.hint == (big ? .rowHint : .neighborhoodHint) && face.hasRays == big)
            #expect(face.medals.first?.metal == .walked(.newYork))
        }
        let two = [N.earned(N.id("50")), N.earned(N.id("25", N.westVillage))]
        let fans: [([EarnedMilestone], MilestoneOffer.Destination, AppCopy.MilestoneMoment)] = [
            (two, .neighborhoods(region: 1), .neighborhoodsHint),
            (two + [N.earned("coverage.1.1.1")], .list(row: "1.1"), .listHint)
        ]
        for (earned, expected, hint) in fans {
            let snapshot = try Self.snapshot(120, earned: earned)
            let offer = try #require(MilestoneOffer(snapshot))
            #expect(offer.opens == expected && MilestoneOffer.destination(for: earned) == expected)
            #expect(MilestoneMapMedal.Face(offer, in: snapshot, lastActive: .newYorkCity)?.hint == hint)
        }
    }

    /// protects=DS10: the one-time card counts what the list it opens holds, so no neighborhood, and there is none
    /// for neighborhoods alone; fails_when=its number is more than the list's; no_claim=when it is due
    /// (`NeighborhoodLedgerTests`).
    @Test func theOneTimeCardLeavesThemOut() throws {
        let old = [N.earned(N.id("50"), seen: true, celebrated: true), N.earned("coverage.1.1.1", seen: true)]
        let snapshot = try Self.snapshot(120, earned: old, reveal: true)
        let offer = try #require(MilestoneOffer(snapshot))
        #expect(offer.kind == .reveal(1))
        #expect(MilestoneMapMedal.Face(offer, in: snapshot, lastActive: .newYorkCity)?.medals.count == 2)
        #expect(MilestoneOffer(try Self.snapshot(120, earned: [old[0]], reveal: true)) == nil)
    }

    /// protects=the screen for the big tiers: its sentence, count and date, a count up to 50 for half and none for
    /// finished, and no screen for the small ones; the notification has the same sentence and the count;
    /// fails_when=finished counts to a hundred, or a quiet tier celebrates; no_claim=the celebration's look.
    @Test func theBigScreen() throws {
        let day = WalkedDayKey(value: 20261121).noon(in: Region.newYorkCity.timeZone)
        func moment(_ tier: String, _ count: Int) throws -> MilestoneMoment? {
            MilestoneMoment(N.earned(N.id(tier), 20261121), in: try Self.snapshot(count), now: day)
        }
        let half = try #require(try moment("50", 102))
        #expect(half.title == "Walked half of Greenwich Village." && half.detail == "102 of 203 blocks.")
        #expect(half.countsTo == 50 && half.celebrates && half.date.text == "Nov 21, 2026")
        let finished = try #require(try moment("finished", 193))
        #expect(finished.title == "Finished Greenwich Village." && finished.detail == "193 of 203 blocks.")
        #expect(finished.countsTo == nil && finished.celebrates)
        #expect(try moment("finished", 192)?.detail == nil)
        #expect(try moment("25", 60) == nil && moment("75", 160) == nil)
        let note = try #require(AppCopy.milestoneNotification([N.earned(N.id("50"))], in: try Self.snapshot(102)))
        #expect(note.title.text == half.title && note.body?.text == "102 blocks.")
    }

    // MARK: Behind it, and the picture

    /// protects=what lights up: the neighborhood's walked blocks only, from the first one walked, and a camera that
    /// fits its whole outline; nothing walked there is no scene; fails_when=a block outside it or a driven one is
    /// drawn, or the camera fits the blocks alone; no_claim=the map's own rendering.
    @Test func theSceneBehind() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk300(0) + M.walk100(1), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(1))
        let grid = F.cornerGrid()
        let actor = M.actor(container, N.engine(bench))
        _ = await actor.catchUp()
        let half = try #require(MilestoneCatalog.milestone(id: N.id("50")))
        let scene = try #require(await actor.milestoneScene(for: half))
        let first = try #require(grid.index(ofPhysicalID: 300))
        #expect(scene.lines.count == 2 && scene.lines[0].coordinates == grid.polyline(for: first))
        #expect(scene.lines.allSatisfy { !$0.isDriven })
        #expect(scene.bounds.south == 40.5 && scene.bounds.north == 40.75)
        #expect(scene.bounds.west == -74.25 && scene.bounds.east == -74)

        let one = N.neighborhoods([N.village: [100, 200]], grid: grid)
        let narrow = M.actor(container, N.engine(bench, one))
        #expect(await narrow.milestoneScene(for: half)?.lines.count == 1)
        let none = M.actor(container, N.engine(bench, N.neighborhoods([N.village: [201]], grid: grid)))
        #expect(await none.milestoneScene(for: half) == nil)
    }

    /// protects=E5 and criterion 20: the shared picture has the neighborhood's published outline, its sentence, count
    /// and date, and nothing made from a walk but the count; fails_when=a street, a badge or a link gets into it;
    /// no_claim=pixels beyond the outline's colour (the kept pictures).
    @Test func thePictureIsTheOutline() throws {
        let neighborhoods = try #require(Region.newYorkCity.neighborhoods)
        let village = try #require(neighborhoods.neighborhood(code: N.village))
        for (tier, count, title) in [("50", 102, "Walked half of"), ("finished", 193, "Finished")] {
            let moment = try #require(MilestoneMoment(N.earned(N.id(tier), 20261121), in: try Self.snapshot(count)))
            let content = MilestonePicture.Content(moment)
            #expect(content.outline == village.outline)
            #expect(content.title == "\(title) Greenwich Village." && content.lines.last == "Nov 21, 2026")
            #expect(content.lines.first?.hasPrefix("\(count) of 203 blocks") == true && content.lines.count == 2)
            let parts = Mirror(reflecting: content).children.compactMap(\.label)
            #expect(parts == ["medal", "title", "lines", "outline"])
            #expect(MilestoneShareItem(moment).activityItems.count == 2)
            Attachment.record(
                try #require(MilestonePicture.render(content).pngData()), named: "neighborhood-picture-\(tier).png"
            )
        }
        let longest = try #require(neighborhoods.all.max { $0.name.count < $1.name.count })
        let moment = try #require(MilestoneMoment(N.earned(N.id("50", longest.code)), in: MilestoneSnapshot()))
        Attachment.record(
            try #require(MilestonePicture.render(.init(moment)).pngData()), named: "neighborhood-picture-longest.png"
        )
    }

    /// protects=the outline's shape: inside its frame, touching both sides of the longer way, centred, north up, every
    /// ring closed; fails_when=it is stretched, mirrored or cut; no_claim=its colour.
    @Test func theOutlineFitsItsFrame() throws {
        let neighborhoods = try #require(Region.newYorkCity.neighborhoods)
        let frame = CGRect(x: 10, y: 20, width: 200, height: 160)
        for neighborhood in neighborhoods.all {
            let box = NeighborhoodShape(rings: neighborhood.outline, inset: 2).path(in: frame).boundingRect
            let inner = frame.insetBy(dx: 2, dy: 2)
            #expect(inner.insetBy(dx: -0.01, dy: -0.01).contains(box), "\(neighborhood.code): \(box)")
            #expect(abs(box.width - inner.width) < 0.01 || abs(box.height - inner.height) < 0.01, "\(neighborhood.code)")
            #expect(abs(box.midX - inner.midX) < 0.01 && abs(box.midY - inner.midY) < 0.01, "\(neighborhood.code)")
        }
        // A triangle pointing north: its tip is at the top.
        let triangle = [(40.0, -74.0), (40.0, -73.9), (40.1, -73.95)].map { Coordinate(latitude: $0.0, longitude: $0.1) }
        let path = NeighborhoodShape(rings: [triangle]).path(in: frame)
        #expect(path.contains(CGPoint(x: frame.midX, y: frame.minY + 5)))
        #expect(!path.contains(CGPoint(x: frame.midX + 40, y: frame.minY + 5)))
        #expect(NeighborhoodShape(rings: []).path(in: frame).isEmpty)
    }

    /// protects=a neighborhood medal's words stay inside its pale ring, two lines on top or three; fails_when=a line is
    /// wide enough or low enough to reach the ring; no_claim=other places' medals.
    @Test func noWordIsOnTheRing() throws {
        for neighborhood in try #require(Region.newYorkCity.neighborhoods).all {
            for goal in ["50", "finished"] {
                let milestone = try #require(MilestoneCatalog.milestone(id: N.id(goal, neighborhood.code)))
                let medal = try #require(MilestoneMedal(milestone, in: .newYorkCity))
                #expect(MilestoneMedalPicture.inkOnTheRing(medal, diameter: 128) == 0, "\(medal.topOnOneLine) \(goal)")
            }
        }
    }

    /// protects=what the drawn medal looks like, kept to be looked at: half, finished, the longest name, a split one,
    /// and the ones with a bracket on its own line or left out, at the smallest and largest sizes the screen draws;
    /// fails_when=one renders nothing; no_claim=taste.
    @Test func theMedalsAreDrawn() throws {
        let neighborhoods = try #require(Region.newYorkCity.neighborhoods)
        let longest = try #require(neighborhoods.all.max { $0.name.count < $1.name.count })
        func code(_ name: String) throws -> String { try #require(neighborhoods.all.first { $0.name == name }).code }
        for (name, id) in [
            ("half", N.id("50")), ("finished", N.id("finished")), ("longest", N.id("finished", longest.code)),
            ("split", N.id("50", "MN0201")),
            ("bedstuy-west", N.id("50", try code("Bedford-Stuyvesant (West)"))),
            ("bedstuy-east", N.id("finished", try code("Bedford-Stuyvesant (East)"))),
            ("claremont", N.id("50", try code("Claremont Village \u{00B7} Claremont (East)")))
        ] {
            let milestone = try #require(MilestoneCatalog.milestone(id: id))
            let medal = try #require(MilestoneMedal(milestone, in: .newYorkCity))
            for diameter in [128, 237] as [CGFloat] {
                let colors = MilestoneMetalColors(medal.metal, isDark: diameter > 200)
                let image = try #require(MilestoneMedalPicture.render(medal, diameter: diameter, colors: colors))
                Attachment.record(
                    try #require(image.pngData()), named: "neighborhood-medal-\(name)-\(Int(diameter)).png"
                )
            }
        }
    }
}
