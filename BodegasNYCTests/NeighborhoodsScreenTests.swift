//
//  NeighborhoodsScreenTests.swift
//  BodegasNYCTests
//
//  The Neighborhoods screen, its row in Your Blocks and one neighborhood's own
//  screen (#297 PR 2, design DS1 to DS6, DS9, DS11, DS12), without a view.
//

import Foundation
import SwiftUI
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct NeighborhoodsScreenTests {
    private typealias N = NeighborhoodFixtures

    // The city's own: three of Manhattan, two of Brooklyn, one of Staten Island.
    private static let village = N.village // 203 blocks
    private static let westVillage = N.westVillage
    private static let stuyvesantTown = "MN0601" // 114
    private static let prospectHeights = "BK0801" // 131
    private static let sunsetPark = "BK1201" // 136
    private static let annadale = "SI0304" // 1,597

    private static let four = ["25", "50", "75", "finished"]

    private static func input(
        _ counts: [String: Int]?, earned: [EarnedMilestone] = [], latest: [String: Int] = [:],
        phase: YourBlocksContent.Phase? = .counted
    ) throws -> NeighborhoodsInput {
        let all = try #require(Region.newYorkCity.neighborhoods)
        var snapshot = MilestoneSnapshot(earned: earned)
        if let counts {
            var measures = MilestoneMeasures()
            for neighborhood in all.all {
                measures.neighborhoods[neighborhood.code] = .init(
                    count: counts[neighborhood.code] ?? 0, total: neighborhood.blockCount
                )
            }
            snapshot.regions[1] = .init(measures: measures)
        }
        return NeighborhoodsInput(
            region: .newYorkCity, snapshot: snapshot, phase: phase, all: all,
            latest: latest.mapValues { WalkedDayKey(value: $0) }
        )
    }

    private static func finished(_ code: String, _ day: Int) -> [EarnedMilestone] {
        four.map { N.earned(N.id($0, code), day) }
    }

    private static func codes(_ content: NeighborhoodsContent) -> [[String]] {
        content.boroughs.map { $0.badges.map(\.code) }
    }

    // MARK: What is listed, and its order

    /// protects=DS4: only a neighborhood with a block walked now or a tier kept has a badge, a borough with none is not
    /// there, and the counts of each borough and of Your Blocks' row are those of the badges; fails_when=an untouched
    /// neighborhood or borough shows, one kept with nothing walked now is left out, or a number disagrees with the
    /// badges; no_claim=how the maps and badges look (captures).
    @Test func onlyThoseWithProgress() throws {
        let input = try Self.input(
            [Self.village: 120, Self.westVillage: 1, Self.annadale: 200],
            earned: [N.earned(N.id("25", Self.prospectHeights))] + Self.finished(Self.stuyvesantTown, 20261101)
        )
        let content = NeighborhoodsContent(input)
        #expect(content.state == .listed)
        #expect(Set(content.boroughs.map(\.id)) == [1, 3, 5])
        let manhattan = try #require(content.boroughs.first { $0.id == 1 })
        #expect(Set(manhattan.badges.map(\.code)) == [Self.village, Self.westVillage, Self.stuyvesantTown])
        #expect(manhattan.name == "Manhattan" && manhattan.started == 3 && manhattan.finished == 1)
        #expect(manhattan.total == 32)
        #expect(manhattan.accessibilityLabel == "Manhattan, 3 of 32 neighborhoods started, 1 finished.")
        let island = try #require(content.boroughs.first { $0.id == 5 })
        #expect(island.accessibilityLabel == "Staten Island, 1 of 16 neighborhoods started.")
        let row = try #require(NeighborhoodsContent.row(input))
        #expect(row.value == "5 of 197 started" && row.accessibilityLabel == "Neighborhoods, 5 of 197 started.")
        #expect(content.boroughs.compactMap(\.started).reduce(0, +) == 5)
    }

    /// protects=DS4 to the letter: the borough with the latest progress first, by a block walked there for the first
    /// time or a tier, whichever is later; in one, those under way by the fewest blocks to the next tier, then the
    /// finished, newest first, and a tie by name; fails_when=boroughs stand in the city's order, a finished one is among
    /// those under way, the nearest by percent goes before the nearest by blocks, or an equal pair swaps;
    /// no_claim=which day a block was first walked (`latestIsTheFirstWalkOfABlock`).
    @Test func theOrder() throws {
        let earned = Self.finished(Self.stuyvesantTown, 20261101) + Self.finished("MN0301", 20261110)
            + [N.earned(N.id("25", Self.prospectHeights), 20261120)]
        // To a quarter: 40 of 51 leaves 11 in Greenwich Village; the West Village's is worked out from its size.
        let all = try #require(Region.newYorkCity.neighborhoods)
        let west = try #require(all.neighborhood(code: Self.westVillage)).blockCount
        let input = try Self.input(
            [Self.village: 40, Self.westVillage: (west * 25 + 99) / 100 - 3, Self.annadale: 390, Self.sunsetPark: 4],
            earned: earned, latest: [Self.village: 20261115, Self.annadale: 20261118, Self.sunsetPark: 20261003]
        )
        let content = NeighborhoodsContent(input)
        #expect(content.boroughs.map(\.id) == [3, 5, 1])
        #expect(Self.codes(content).last == [Self.westVillage, Self.village, "MN0301", Self.stuyvesantTown])
        // A quarter kept, Prospect Heights needs 66 of 131; Sunset Park 30 more of 34.
        #expect(Self.codes(content).first == [Self.sunsetPark, Self.prospectHeights])

        // Two the same number of blocks away, and two finished on one day.
        let names = Dictionary(uniqueKeysWithValues: all.all.map { ($0.code, $0.name) })
        func target(_ code: String) -> Int { ((all.neighborhood(code: code)?.blockCount ?? 0) * 25 + 99) / 100 }
        let tied = [Self.village, Self.westVillage, "MN0303"]
        let ties = NeighborhoodsContent(try Self.input(
            Dictionary(uniqueKeysWithValues: tied.map { ($0, target($0) - 5) }),
            earned: Self.finished(Self.stuyvesantTown, 20261101) + Self.finished("MN0801", 20261101)
        ))
        let sorted = Self.codes(ties)[0].compactMap { names[$0] }
        #expect(sorted == sorted.prefix(3).sorted() + sorted.suffix(2).sorted())
    }

    /// protects=DS4's "most recent progress": a tier whose day no one knows, dated the day it was found, is not progress,
    /// so its borough stands by its walks alone; fails_when=the day a tier was found puts its borough first, or a borough
    /// with nothing else is left out; no_claim=the order inside a borough, and the date a neighborhood's screen shows.
    @Test func aTierWithNoKnownDayIsNotRecent() throws {
        func undated(_ code: String) throws -> EarnedMilestone {
            var entry = N.earned(N.id("25", code), 20261125).entry
            entry.isDayKnown = false
            return EarnedMilestone(milestone: try #require(MilestoneCatalog.milestone(id: entry.id)), entry: entry)
        }
        let counts = [Self.village: 60, Self.prospectHeights: 40, Self.annadale: 410]
        let latest = [Self.village: 20261110, Self.prospectHeights: 20261103]
        let content = NeighborhoodsContent(try Self.input(
            counts, earned: [undated(Self.prospectHeights), undated(Self.annadale)], latest: latest
        ))
        #expect(content.boroughs.map(\.id) == [1, 3, 5])
        // The same day, known, is.
        let known = NeighborhoodsContent(try Self.input(
            counts, earned: [N.earned(N.id("25", Self.prospectHeights), 20261125)], latest: latest
        ))
        #expect(known.boroughs.map(\.id) == [3, 1, 5])
    }

    /// protects=DS4: the order stays while the screen is open: numbers change in place, one that begins goes last in its
    /// borough, and one with nothing left goes; fails_when=a count that passes another's moves a badge, a new one is
    /// left out, or an emptied borough stays; no_claim=when the screen settles its order (`NeighborhoodsUITests`).
    @Test func theOrderStaysWhileOpen() throws {
        let first = NeighborhoodsContent(try Self.input(
            [Self.village: 45, Self.westVillage: 5, Self.prospectHeights: 10], latest: [Self.village: 20261115]
        ))
        #expect(Self.codes(first) == [[Self.village, Self.westVillage], [Self.prospectHeights]])
        let next = NeighborhoodsContent(try Self.input(
            [Self.village: 5, Self.westVillage: 45, Self.stuyvesantTown: 28, Self.annadale: 3],
            latest: [Self.annadale: 20261120]
        ))
        #expect(Self.codes(next).last?.first != Self.village && next.boroughs.first?.id == 5)
        let kept = next.ordered(by: first.order)
        #expect(Self.codes(kept) == [[Self.village, Self.westVillage, Self.stuyvesantTown], [Self.annadale]])
        #expect(kept.boroughs[0].badges.map(\.percent) == Self.codes(kept)[0].map { code in
            next.boroughs.flatMap(\.badges).first { $0.code == code }?.percent
        })
        #expect(next.ordered(by: nil) == next)
    }

    // MARK: States

    /// protects=the states table: on a first count every borough by name with "—", and the row too; nothing walked is
    /// "0 of 197 started" and one line; a refused sidecar and a region nothing counts have no row; a failed first count
    /// is Your Blocks' line, but the last numbers stay when a later one fails, and an import's count shows "—" over
    /// them; fails_when=a zero stands in for a count under way, a state shows another's words, or a row leads to an
    /// empty screen; no_claim=the section hiding the row (`MilestonesContentTests`), an import on a phone.
    @Test func states() throws {
        let counting = try Self.input(nil, earned: [N.earned(N.id("25"))], phase: .counting)
        let first = NeighborhoodsContent(counting)
        #expect(first.state == .counting && first.boroughs.map(\.name)
            == ["Manhattan", "Brooklyn", "Queens", "Bronx", "Staten Island"])
        #expect(first.boroughs.allSatisfy { $0.started == nil })
        #expect(first.boroughs[3].accessibilityLabel == "Bronx, counting.")
        let kept = try #require(first.boroughs[0].badges.first)
        #expect(first.boroughs[0].badges.count == 1 && kept.caption == "\u{2014}")
        #expect(kept.accessibilityLabel == "Greenwich Village, counting, 1 of 4 tiers, 50 percent next.")
        #expect(NeighborhoodsContent.row(counting)?.value == "\u{2014}")
        #expect(NeighborhoodsContent.row(counting)?.accessibilityLabel == "Neighborhoods, counting.")

        let nothing = try Self.input([:], phase: .zero)
        #expect(NeighborhoodsContent(nothing).state == .empty && NeighborhoodsContent(nothing).boroughs.isEmpty)
        #expect(NeighborhoodsContent.row(nothing)?.value == "0 of 197 started")
        #expect(AppCopy.Neighborhoods.empty.copy.text == "Nothing yet. Walk a block and its neighborhood shows up here.")
        #expect(AppCopy.Neighborhoods.footer.copy.text == "A neighborhood is finished at 95% of its blocks.")

        var refused = MilestoneSnapshot()
        refused.regions[1] = .init(measures: MilestoneMeasures())
        #expect(NeighborhoodsContent.row(
            NeighborhoodsInput(region: .newYorkCity, snapshot: refused, phase: .counted)
        ) == nil)
        #expect(NeighborhoodsContent.row(try Self.input(nil, phase: nil)) == nil)

        for phase in [YourBlocksContent.Phase.countFailed, .unavailable] {
            let failed = try Self.input(nil, phase: phase)
            #expect(NeighborhoodsContent(failed).state == .failed(phase) && NeighborhoodsContent.row(failed) == nil)
            let later = NeighborhoodsContent(try Self.input([Self.village: 120], phase: phase))
            #expect(later.state == .listed && later.boroughs.first?.badges.first?.caption == "59%")
        }

        let recount = NeighborhoodsContent(try Self.input([Self.village: 120], phase: .counting))
        #expect(recount.state == .listed && Self.codes(recount) == [[Self.village]])
        #expect(recount.boroughs[0].started == nil && recount.boroughs[0].badges[0].caption == "\u{2014}")
    }

    // MARK: Badges and a neighborhood's own screen

    /// protects=DS1, DS2, DS11 and the accessibility text to the letter: a badge under way says its number, tiers and
    /// next tier, a finished one its day and the number now, dots between places as pauses; the number rounds down;
    /// fails_when=a word or an order differs, 49.8 reads 50, or a finished one whose count dropped is under way again;
    /// no_claim=how it sounds.
    @Test func badges() throws {
        func badge(_ code: String, _ count: Int, _ earned: [EarnedMilestone]) throws -> NeighborhoodsContent.Badge {
            let content = NeighborhoodsContent(try Self.input([code: count], earned: earned))
            return try #require(content.boroughs.first?.badges.first)
        }
        let half = try badge(Self.village, 120, [N.earned(N.id("25")), N.earned(N.id("50"))])
        #expect(half.accessibilityLabel == "Greenwich Village, 59 percent now, 2 of 4 tiers, 75 percent next.")
        #expect(half.tiers == [true, true, false, false] && !half.isFinished && half.caption == "59%")
        #expect(try badge(Self.village, 101, []).caption == "49%")
        let last = try badge(Self.village, 190, Self.four.prefix(3).map { N.earned(N.id($0)) })
        #expect(last.accessibilityLabel.hasSuffix("3 of 4 tiers, 95 percent next."))
        let done = try badge(Self.stuyvesantTown, 111, Self.finished(Self.stuyvesantTown, 20261030))
        #expect(done.accessibilityLabel
            == "Stuyvesant Town, Peter Cooper Village, finished October 30, 2026, 97 percent now.")
        #expect(done.isFinished && done.caption == "Finished")
        #expect(try badge(Self.stuyvesantTown, 80, Self.finished(Self.stuyvesantTown, 20261030)).isFinished)
    }

    /// protects=DS6 and DS11: the number and blocks now, each earned tier's day, what is left on the next tier alone,
    /// and a medal behind an earned half and finish only; a finish whose count dropped reads "Finished · 91% now" with
    /// nothing left to do; fails_when=a tier not earned has a date, a later one a count, a quarter opens a medal, a big
    /// tier earned opens none, or one block is "1 more blocks"; no_claim=the medal itself (`NeighborhoodsUITests`).
    @Test func aNeighborhoodsOwnScreen() throws {
        func detail(_ count: Int, _ earned: [EarnedMilestone], _ phase: YourBlocksContent.Phase = .counted) throws
            -> NeighborhoodDetailContent {
            try #require(NeighborhoodDetailContent(
                code: Self.village, input: try Self.input([Self.village: count], earned: earned, phase: phase)
            ))
        }
        let two = [N.earned(N.id("25"), 20261114), N.earned(N.id("50"), 20261121)]
        let half = try detail(120, two)
        #expect(half.share.text == "59% \u{00B7} 120 of 203 blocks" && half.share.spoken == "59 percent, 120 of 203 blocks")
        #expect(half.tiers.map(\.title) == ["A quarter", "Half", "Three quarters", "Finished"])
        #expect(half.tiers.map(\.trailing) == ["Nov 14, 2026", "Nov 21, 2026", "33 more blocks", nil])
        #expect(half.tiers.map { $0.opens?.id } == [nil, N.id("50"), nil, nil])
        #expect(half.tiers.map(\.accessibilityLabel) == [
            "A quarter, November 14, 2026.", "Half, November 21, 2026.", "Three quarters, 33 more blocks.",
            "Finished, not yet."
        ])
        #expect(try detail(152, two).tiers[2].trailing == "1 more block")
        // Reached, and not yet in the ledger: the pass that records it says so.
        #expect(try detail(153, two).tiers[2].trailing == nil)
        #expect(try detail(1, []).tiers.map(\.trailing) == ["50 more blocks", nil, nil, nil])

        let finish = Self.finished(Self.village, 20261030)
        let done = try detail(199, finish)
        #expect(done.share.text == "98% \u{00B7} 199 of 203 blocks")
        #expect(done.tiers.map { $0.opens?.id } == [nil, N.id("50"), nil, N.id("finished")])
        let dropped = try detail(185, finish)
        #expect(dropped.share.text == "Finished \u{00B7} 91% now" && dropped.share.spoken == "Finished, 91 percent now")
        #expect(dropped.badge.isFinished && dropped.tiers.allSatisfy { $0.isEarned && $0.trailing == "Oct 30, 2026" })

        let counting = try detail(120, two, .counting)
        #expect(counting.share.text == "\u{2014}" && counting.share.spoken == "counting")
        #expect(counting.tiers.map(\.trailing) == ["Nov 14, 2026", "Nov 21, 2026", nil, nil])
        #expect(NeighborhoodDetailContent(code: "XX0000", input: try Self.input([:])) == nil)

        var undated = N.earned(N.id("50"), 20261121).entry
        undated.isDayKnown = false
        let milestone = try #require(MilestoneCatalog.milestone(id: N.id("50")))
        let unknown = try detail(120, [EarnedMilestone(milestone: milestone, entry: undated)])
        #expect(unknown.tiers[1].trailing == "November 2026")
    }

    /// protects=the voice for every line this screen makes up, over all 197 names; fails_when=one breaks a rule of
    /// `AppCopyVoiceTests` for its kind, or a name's dot is spoken; no_claim=how it reads aloud, and a percent on its
    /// own ("75%"), which is a number to those rules, as Your Blocks' are.
    @Test func theCopyKeepsTheVoice() throws {
        let all = try #require(Region.newYorkCity.neighborhoods)
        let date = AppCopy.milestoneDate(WalkedDayKey(value: 20261030), isDayKnown: true)
        let half = MilestoneGoal.neighborhoodPercent(50)
        var copy = [
            AppCopy.neighborhoodsStarted(9, of: 197), AppCopy.neighborhoodsFinished(1), AppCopy.moreBlocks(1),
            AppCopy.moreBlocks(1_204), AppCopy.neighborhoodsRowLabel(started: 9, of: 197),
            AppCopy.boroughLabel("Staten Island", started: 9, finished: 2, of: 16)
        ]
        copy += AppCopy.neighborhoodShare(.init(count: 1_204, total: 1_597), isFinished: false).parts.dropFirst().map(\.shown)
        copy += AppCopy.neighborhoodShare(.init(count: 1, total: 100), isFinished: true).parts.map(\.shown)
        for name in all.all.map(\.name) {
            let badge = AppCopy.neighborhoodBadgeLabel(
                name, percent: .whole(58), tiers: [true, false, false, false], next: half
            )
            let done = AppCopy.finishedBadgeLabel(name, on: date, percent: .whole(97))
            #expect(!badge.text.contains("\u{00B7}") && !done.text.contains("\u{00B7}"))
            copy += [badge, done]
        }
        for line in copy {
            #expect(VoiceRule.allCases.allSatisfy { $0.passes(line) }, "\(line.text)")
        }
    }

    // MARK: Layout

    /// protects=the columns rule: three at 104pt a cell or more, never a fourth on a phone, more from 540pt, two at the
    /// accessibility sizes, and fewer while a word is wider than a cell; fails_when=a narrow phone gets three cells
    /// under 104pt, a wide one stops at three, or a word would break; no_claim=what the names look like (captures).
    @Test(arguments: [
        // (grid, screen, accessibility size, widest word, columns)
        (338.0, 402.0, false, 80.0, 3), (324, 388, false, 80, 3), (323, 387, false, 80, 2),
        (450, 530, false, 80, 3), (500, 564, false, 80, 4), (892, 956, false, 80, 8),
        (338, 402, true, 150, 2), (338, 402, true, 167, 1), (892, 956, true, 200, 2),
        (338, 402, false, 110, 2), (90, 154, false, 80, 1), (90, 154, false, 200, 1)
    ] as [(CGFloat, CGFloat, Bool, CGFloat, Int)])
    func columns(width: CGFloat, container: CGFloat, isLarge: Bool, word: CGFloat, expected: Int) {
        let count = NeighborhoodColumns.count(
            width: width, container: container, isAccessibilitySize: isLarge, widestWord: word
        )
        #expect(count == expected)
    }

    /// protects=a word is never broken: the widest is found by its width, not its letters; and a title's dot ends a line,
    /// with the name otherwise as it is; fails_when=a short wide word is passed over for longer narrow ones, or a dot can
    /// start a line; no_claim=where a line breaks (captures).
    @Test func wordsAndDots() {
        let narrow = ["illillil", "lillilli", "iliilill", "llilliil", "ililllil"]
        let widest = NeighborhoodGridWords.widest(["WWWWWWW"] + narrow, at: .large)
        #expect(widest == NeighborhoodGridWords.widest(["WWWWWWW"], at: .large))
        #expect(widest > NeighborhoodGridWords.widest(narrow, at: .large))
        #expect(AppCopy.wrappingPlaces("SoHo \u{00B7} Little Italy") == "SoHo\u{00A0}\u{00B7} Little Italy")
        #expect(AppCopy.wrappingPlaces("Greenwich Village") == "Greenwich Village")
    }

    /// protects=DS2 and DS6's geometry: no corner of any finished shape leaves its circle, one under way leaves room at
    /// the frame's edge, and the detail's badge is 30 percent of the height, 200pt at most and never too small to show the
    /// streets not walked; fails_when=a long shape's corner pokes out of the circle, the badge outgrows either limit, or
    /// a half sheet's has no hairlines; no_claim=how it looks (captures).
    @Test func shapesStayInTheirFrame() throws {
        let frame = CGRect(x: 0, y: 0, width: 100, height: 100)
        for neighborhood in try #require(Region.newYorkCity.neighborhoods).all {
            let badge = NeighborhoodBadgeOutline(neighborhood.outline)
            let done = NeighborhoodShape(outline: badge.kept, style: .inCircle).path(in: frame)
            var farthest = 0.0
            done.forEach { element in
                if case .move(let point) = element { farthest = max(farthest, hypot(point.x - 50, point.y - 50)) }
                if case .line(let point) = element { farthest = max(farthest, hypot(point.x - 50, point.y - 50)) }
            }
            #expect((20 ... 45.01).contains(farthest), "\(neighborhood.name)")
            let box = NeighborhoodShape(outline: badge.kept, style: .badge).path(in: frame).boundingRect
            #expect(abs(max(box.width, box.height) - 82) < 0.1 && frame.insetBy(dx: 8.9, dy: 8.9).contains(box))
        }
        #expect(NeighborhoodDetailScreen.side(height: 600) == 180)
        for height in [0.0, 300, 350, 400] {
            #expect(NeighborhoodDetailScreen.side(height: height) == 120)
            #expect(NeighborhoodDetailScreen.side(height: height) >= NeighborhoodBadgeView.hairlineSide)
        }
        #expect(NeighborhoodDetailScreen.side(height: 750) == 200)
    }
}
