//
//  MilestoneMomentTests.swift
//  BodegasNYCTests
//
//  The milestone screen (#280 PR 3, design DS2, DS3, DS8, DS9, DS13) without a
//  view: which milestones have one, what it says and what the medal is made
//  of, the celebration's clock, what is drawn behind it, and the picture.
//

import Foundation
import Testing
import UIKit

@testable import BodegasNYC

@Suite
@MainActor
struct MilestoneMomentTests {
    private typealias M = MilestoneFixtures

    private static func moment(
        _ id: String, measures: MilestoneMeasures = .init(), isDayKnown: Bool = true, celebrated: Bool = false
    ) throws -> MilestoneMoment? {
        let milestone = try #require(MilestoneCatalog.milestone(id: id))
        let entry = MilestoneEntry(
            id: id, earnedDay: 20261203, isDayKnown: isDayKnown, recordedAt: Date(timeIntervalSince1970: 0),
            celebrated: celebrated
        )
        let region = milestone.subject.regionID ?? 1
        return MilestoneMoment(
            EarnedMilestone(milestone: milestone, entry: entry),
            in: MilestoneSnapshot(regions: [region: .init(measures: measures)])
        )
    }

    // MARK: Big and small

    /// protects=DS2's line at its edges: the best milestone reached at 9.9
    /// percent, 999 blocks and 99.9 miles is small and has no screen, and at
    /// 10 percent, 1,000 and 100 it is big; a finished freeway is big and one
    /// under its line is not earned; fails_when=an edge is off by one.
    @Test func bigStartsExactlyAtItsLine() throws {
        func best(_ region: Region, _ goal: (MilestoneGoal) -> Bool, _ measures: MilestoneMeasures) -> Milestone? {
            MilestoneCatalog.milestones(in: region, routes: [.init(id: 405, name: "I-405", physicalIDs: [])])
                .last { goal($0.goal) && $0.isReached(in: measures) }
        }
        func isBig(_ milestone: Milestone?) throws -> Bool {
            let milestone = try #require(milestone)
            let hasScreen = try Self.moment(milestone.id) != nil
            #expect(hasScreen == (milestone.size == .big))
            return hasScreen
        }
        let isPercent: (MilestoneGoal) -> Bool = { if case .percent = $0 { true } else { false } }
        let isBlocks: (MilestoneGoal) -> Bool = { if case .blocks = $0 { true } else { false } }
        let isMiles: (MilestoneGoal) -> Bool = { if case .miles = $0 { true } else { false } }
        for (count, big) in [(99, false), (100, true)] {
            var measures = MilestoneMeasures()
            for area in Region.newYorkCity.countedAreas { measures.areas[area.code] = .init(count: count, total: 1_000) }
            #expect(try isBig(best(.newYorkCity, isPercent, measures)) == big)
        }
        for (count, big) in [(999, false), (1_000, true)] {
            var measures = MilestoneMeasures()
            measures.walkedBlocks = count
            #expect(try isBig(best(.newYorkCity, isBlocks, measures)) == big)
        }
        for (tenths, big) in [(999, false), (1_000, true)] {
            var measures = MilestoneMeasures()
            measures.walkedMillimeters = tenths * MilestoneTiers.millimetersPerMile / 10
            #expect(try isBig(best(.lancaster, isMiles, measures)) == big)
        }
        var measures = MilestoneMeasures()
        measures.routes[405] = .init(count: 949, total: 1_000)
        #expect(best(.lancaster, { $0 == .freeway }, measures) == nil)
        measures.routes[405] = .init(count: 950, total: 1_000)
        #expect(try isBig(best(.lancaster, { $0 == .freeway }, measures)))
    }

    // MARK: Words and medal

    /// protects=DS8, DS13 and the freeway rule: a share says its count while
    /// the tier still holds and nothing once it does not; a freeway says it
    /// is counted by main lanes and never a length; an unknown day is a month;
    /// fails_when=a line is false or contradicts the Freeways row.
    @Test func whatTheScreenSays() throws {
        var measures = MilestoneMeasures()
        measures.areas[1] = .init(count: 930, total: 9_300)
        let area = try #require(try Self.moment("coverage.1.1.10", measures: measures))
        #expect(area.title == "Ten percent of Manhattan." && area.detail == "930 of 9,300 blocks.")
        #expect(area.date.text == "Dec 3, 2026" && area.celebrates && area.countsTo == 10)
        measures.areas[1]?.count = 929
        #expect(try Self.moment("coverage.1.1.10", measures: measures)?.detail == nil)

        let freeway = try #require(try Self.moment("freeway.2.405", isDayKnown: false, celebrated: true))
        #expect(freeway.title == "All of the 405." && freeway.detail == "Counted by main lanes.")
        #expect(freeway.date.text == "December 2026" && !freeway.celebrates && freeway.countsTo == nil)
        #expect(try Self.moment("blocks.1.1000")?.title == "1,000 blocks in New York City.")
        #expect(try Self.moment("miles.2.100")?.title == "100 miles in Los Angeles County.")
    }

    /// protects=every name and card line against the voice rules, for every
    /// milestone of every region; fails_when=one is too long, unfinished or
    /// says "just"; no_claim=how it reads.
    @Test func everyNamePassesTheVoiceRules() throws {
        var copy = [0, 1, 2, 12, 21, 99, 100, 1_234].flatMap {
            [AppCopy.milestonesNew($0), AppCopy.milestonesSoFar($0)]
        }
        for region in RegionCatalog.shipped.regions {
            let routes = [StreetGrid.Route(id: 405, name: "", physicalIDs: []), .init(id: 1, name: "", physicalIDs: [])]
            for milestone in MilestoneCatalog.milestones(in: region, routes: routes) + MilestoneCatalog.anywhere {
                copy.append(AppCopy.milestoneName(milestone, in: region))
                for total in [1, 9_300, 283_835] {
                    var measures = MilestoneMeasures()
                    measures.region = .init(count: total, total: total)
                    for area in region.areas { measures.areas[area.code] = .init(count: total, total: total) }
                    copy += [AppCopy.milestoneDetail(milestone, measures: measures)].compactMap(\.self)
                }
            }
        }
        for string in copy {
            for rule in VoiceRule.allCases { #expect(rule.passes(string), "\(rule): \(string.text)") }
            #expect(!string.text.lowercased().contains("just"), "\(string.text)")
        }
    }

    /// protects=gold's one meaning (driven): a freeway's medal is gold and
    /// every other takes its region's walked colour, and "on foot" is only
    /// said where driven blocks do not count; fails_when=a walking medal is
    /// gold or a Los Angeles share says it was walked.
    @Test func theMedalsMetal() throws {
        let freeway = try #require(try Self.moment("freeway.2.405")).medal
        #expect(freeway.metal == .gold && [freeway.top, freeway.number, freeway.bottom] == ["All of", "405", "Freeway"])
        let manhattan = try #require(try Self.moment("coverage.1.1.10")).medal
        #expect(manhattan.metal == .walked(.newYork))
        #expect([manhattan.top, manhattan.number, manhattan.bottom] == ["Manhattan", "10%", "On Foot"])
        let lancaster = try #require(try Self.moment("coverage.2.1.25")).medal
        #expect(lancaster.metal == .walked(.losAngeles) && lancaster.bottom == "Of Blocks")
        #expect(try Self.moment("miles.2.100")?.medal.metal == .walked(.losAngeles))
        #expect(MilestoneMetalColors(.walked(.newYork)).base == SharedWalkCard.trailColor)
    }

    // MARK: The clock

    /// protects=DS2 and DS3's order: blocks and counter, then the medal, then
    /// the coins as it lands, then the words, and at rest everything is still
    /// and complete, which is the Reduce Motion version; fails_when=the medal
    /// overlaps the counter, or rest leaves something turned, faded or in the
    /// air; no_claim=how it looks (captures and recordings).
    @Test func theCelebrationsClock() {
        let motion = MilestoneMotion(hasLights: true)
        #expect(motion.light(of: 0, at: 0.5) == 0 && motion.light(of: 0, at: 0.9) == 1)
        #expect(motion.light(of: 1, at: 1) == 0 && motion.light(of: 1, at: motion.medalStart) == 1)
        #expect(motion.count(to: 10, at: 0) == 0 && motion.count(to: 10, at: 2.1) == 10)
        #expect(motion.medal(at: motion.medalStart).opacity == 0 && motion.dim(at: motion.medalStart) == 0)
        #expect(motion.foot(at: motion.landing) == 0 && motion.foot(at: motion.rest) > 0.99)
        #expect(motion.landing < motion.rest && motion.rest < motion.end)

        let coins = MilestoneStage.medalCoins
        #expect(coins.coins(at: -0.01, from: .zero, width: 400).isEmpty)
        #expect(coins.coins(at: 0.1, from: .zero, width: 400).count == 130)
        #expect(coins.coins(at: motion.end - motion.landing, from: .zero, width: 400).isEmpty)

        for still in [MilestoneMotion(), motion] {
            let rest = MilestoneMotion.atRest
            #expect(still.medal(at: rest) == .init(scale: 1, degrees: 1_080, opacity: 1))
            #expect(still.mapScale(at: rest) == 1 && still.light(of: 1, at: rest) == 1 && still.dim(at: rest) == 1)
            #expect(still.foot(at: rest) == 1 && still.countOpacity(at: rest) == 0)
            #expect(coins.coins(at: rest - still.landing, from: .zero, width: 400).isEmpty)
        }
    }

    // MARK: Behind it

    /// protects=DS3's wave and DS9: a place's blocks run outward from the
    /// first one walked, only that place's, driven ones marked, and a freeway
    /// is its own line; no blocks is no scene, so the medal plays alone;
    /// fails_when=the wave starts elsewhere or another area lights up.
    @Test func theSceneBehind() throws {
        let grid = M.county
        let share = try #require(MilestoneCatalog.milestone(id: "coverage.2.1.10"))
        let scene = try #require(MilestoneScene(
            share, grid: grid, walked: [1, 2, 10, 101], driven: [10, 20, 1_000], first: 10
        ))
        #expect(scene.lines.count == 4, "ids 1, 2, 10 and 20; not the county's 101 or the freeway")
        #expect(scene.lines.map(\.order) == scene.lines.map(\.order).sorted())
        #expect(scene.lines[0].order == 0 && scene.lines[0].coordinates == grid.polyline(for: 9))
        #expect(scene.lines.count(where: \.isDriven) == 1)
        #expect(MilestoneScene(share, grid: grid, walked: [], driven: [], first: nil) == nil)

        let freeway = try #require(MilestoneCatalog.milestone(id: "freeway.2.405"))
        let line = try #require(MilestoneScene(freeway, grid: grid, walked: [1], driven: [], first: nil))
        #expect(!line.lines.isEmpty && line.lines.allSatisfy(\.isDriven))
    }

    /// protects=DS3's limit: past it a sample is drawn, spread over the whole
    /// place; fails_when=more lines than the limit, or only the nearest.
    @Test func theSceneIsSampledPastTheLimit() throws {
        let count = MilestoneScene.maxLines * 2 + 1
        let grid = StreetGrid(regionID: 1, segments: M.blocks(1, count, area: .manhattan), routes: [])
        let share = try #require(MilestoneCatalog.milestone(id: "coverage.1.1.10"))
        let scene = try #require(MilestoneScene(
            share, grid: grid, walked: Set(1 ... UInt32(count)), driven: [], first: 1
        ))
        #expect(scene.lines.count <= MilestoneScene.maxLines && scene.lines.count > MilestoneScene.maxLines / 2)
        #expect((scene.lines.last?.order ?? 0) > 0.99)
    }

    // MARK: The picture

    /// protects=the picture's privacy: everything it can say is the medal, the
    /// name, the count and the date, and the share holds that picture and the
    /// name only, with no link or place data; fails_when=a line, a link or a
    /// file is added; no_claim=the drawing (capture).
    @Test func thePictureSaysOnlyTheMilestone() throws {
        var measures = MilestoneMeasures()
        measures.areas[1] = .init(count: 930, total: 9_300)
        let moment = try #require(try Self.moment("coverage.1.1.10", measures: measures))
        let content = MilestonePicture.Content(moment)
        #expect(content.title == "Ten percent of Manhattan.")
        #expect(content.lines == ["930 of 9,300 blocks.", "Dec 3, 2026"] && content.medal == moment.medal)
        #expect(Mirror(reflecting: content).children.compactMap(\.label) == ["medal", "title", "lines"])

        let item = MilestoneShareItem(moment)
        #expect(item.image.size == SharedWalkCard.size && item.image.scale == SharedWalkCard.scale)
        #expect(item.activityItems.count == 2)
        #expect((item.activityItems[0] as? SharedWalkImageItem)?.title == content.title)
        #expect(item.activityItems[1] as? String == content.title)
    }

    /// protects=the picture's medal: its middle is the milestone's metal, gold
    /// for a freeway and cyan for a New York walk, on black; fails_when=the
    /// medal is missing or the wrong colour.
    @Test func thePictureHasItsMedal() throws {
        for (id, isGold) in [("freeway.2.405", true), ("coverage.1.1.10", false)] {
            let image = MilestonePicture.render(.init(try #require(try Self.moment(id))))
            Attachment.record(try #require(image.pngData()), named: "milestone-picture-\(id).png")
            let corner = try pixel(image, x: 0.01, y: 0.01)
            #expect(corner.allSatisfy { $0 < 60 }, "\(id): \(corner)")
            // On the medal, right of its number.
            let metal = try pixel(image, x: 0.745, y: 0.36)
            #expect(isGold ? metal[0] > metal[2] + 80 : metal[2] > metal[0] + 80, "\(id): \(metal)")
        }
    }

    /// Red, green and blue, 0 to 255, at a fraction of the image.
    private func pixel(_ image: UIImage, x: Double, y: Double) throws -> [Int] {
        let whole = try #require(image.cgImage)
        let point = CGRect(x: Int(x * Double(whole.width)), y: Int(y * Double(whole.height)), width: 1, height: 1)
        let one = try #require(whole.cropping(to: point))
        var bytes = [UInt8](repeating: 0, count: 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return bytes.prefix(3).map(Int.init)
    }
}
