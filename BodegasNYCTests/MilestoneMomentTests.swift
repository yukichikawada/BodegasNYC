//
//  MilestoneMomentTests.swift
//  BodegasNYCTests
//
//  The milestone screen (#280 PR 3, design DS2, DS3, DS8, DS9, DS13) without a
//  view: which milestones have one, what it says and what the medal is made
//  of, the celebration's clock, what is drawn behind it, and the picture.
//

import Foundation
import SwiftData
import Testing
import UIKit

@testable import BodegasNYC

@Suite
@MainActor
struct MilestoneMomentTests {
    private typealias M = MilestoneFixtures

    private static func moment(
        _ id: String, measures: MilestoneMeasures = .init(), isDayKnown: Bool = true, celebrated: Bool = false,
        now: Date = MilestoneMomentTests.earnedDay
    ) throws -> MilestoneMoment? {
        let milestone = try #require(MilestoneCatalog.milestone(id: id))
        let entry = MilestoneEntry(
            id: id, earnedDay: 20261203, isDayKnown: isDayKnown, recordedAt: Date(timeIntervalSince1970: 0),
            celebrated: celebrated
        )
        let region = milestone.subject.regionID ?? 1
        return MilestoneMoment(
            EarnedMilestone(milestone: milestone, entry: entry),
            in: MilestoneSnapshot(regions: [region: .init(measures: measures)]),
            now: now
        )
    }

    /// Noon on the day every milestone here is earned.
    private static let earnedDay = WalkedDayKey(value: 20261203).noon(in: Region.newYorkCity.timeZone)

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

        // The count is now's, so beside an earlier date, or none, it says so.
        measures.areas[1]?.count = 2_325
        let later = Self.earnedDay.addingTimeInterval(86_400)
        #expect(try Self.moment("coverage.1.1.10", measures: measures, now: later)?.detail == "2,325 of 9,300 blocks now.")
        #expect(try Self.moment("coverage.1.1.10", measures: measures, isDayKnown: false)?.detail
            == "2,325 of 9,300 blocks now.")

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
                    copy += [false, true].compactMap {
                        AppCopy.milestoneDetail(milestone, measures: measures, isLater: $0)
                    }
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
    }

    /// protects=each region's walked medal in the phone's own appearance (the Bay is Pacific blue in light and pale
    /// iron in dark), lettering that reads on every metal, and rays that show on the ground; fails_when=a metal is
    /// another appearance's, letters fall under 4.5 to 1 on the metal's face, or rays vanish on white or black;
    /// no_claim=taste (captures).
    @Test func theMetalsReadInBothAppearances() {
        func hex(_ color: UIColor) -> String {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
            color.getRed(&red, green: &green, blue: &blue, alpha: nil)
            return [red, green, blue].map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
        }
        #expect(hex(MilestoneMetalColors(.walked(.bayArea), isDark: false).base) == "1D4ED8")
        #expect(hex(MilestoneMetalColors(.walked(.bayArea), isDark: true).base) == "E3E7EC")
        #expect(hex(MilestoneMetalColors(.walked(.losAngeles), isDark: true).base) == "6EA8FF")
        #expect(hex(MilestoneMetalColors(.walked(.newYork), isDark: false).base) == "0891B2")
        #expect(hex(MilestoneMetalColors(.walked(.newYork), isDark: true).base) == hex(SharedWalkCard.trailColor))
        #expect(hex(MilestoneMetalColors(.gold, isDark: false).base) == hex(MilestoneMetalColors(.gold, isDark: true).base))
        let metals = [MilestoneMedal.Metal.gold, .walked(.newYork), .walked(.losAngeles), .walked(.bayArea)]
        for metal in metals {
            for (isDark, isHigh) in [(false, false), (false, true), (true, false), (true, true)] {
                let colors = MilestoneMetalColors(metal, isDark: isDark, isHighContrast: isHigh)
                for face in [colors.highlight, colors.base] {
                    let contrast = MilestoneMetalColors.contrast(colors.ink, face)
                    #expect(contrast >= 4.5, "\(metal) dark \(isDark) high \(isHigh): \(contrast)")
                }
                let shown = MilestoneMetalColors.contrast(colors.spark, isDark ? .black : .white)
                #expect(shown >= 3, "\(metal) dark \(isDark) high \(isHigh): rays \(shown)")
            }
        }
    }

    // MARK: Layout

    /// protects=DS12 with nothing drawn behind the words: the fitted place, the medal at rest and the words keep
    /// clear of each other in portrait, landscape and at the largest text on small and large iPhones; fails_when=the
    /// medal covers the place at rest, or either reaches the words; no_claim=the text's own height (UI test, captures).
    @Test func nothingOverlapsAtRest() {
        for size in [CGSize(width: 375, height: 667), CGSize(width: 402, height: 874), CGSize(width: 440, height: 956)] {
            for isLarge in [false, true] {
                let portrait = MilestoneStageLayout(size: size, isCompact: false, isAccessibilitySize: isLarge)
                let landscape = MilestoneStageLayout(
                    size: CGSize(width: size.height, height: size.width), isCompact: true, isAccessibilitySize: isLarge
                )
                for layout in [portrait, landscape] {
                    let side = layout.medalDiameter
                    let medal = CGRect(
                        x: layout.medalCenter.x - side / 2, y: layout.medalCenter.y - side / 2, width: side, height: side
                    )
                    #expect(!medal.intersects(layout.mapArea), "\(layout)")
                    if !layout.isCompact {
                        // The counter, at the board's size whatever the text size, is whole and clear of the name.
                        let plate = layout.counterPlate
                        #expect(layout.counterSize >= size.width * 0.26 && plate.maxY < layout.wordsTop, "\(layout)")
                        #expect(plate.minX > 0 && plate.minY > 60, "\(layout): \(plate)")
                        let font = UIFont.systemFont(ofSize: layout.counterSize, weight: .black, width: .condensed)
                        let widest = ("100%" as NSString).size(withAttributes: [.font: font]).width
                        #expect(widest < plate.width - 24, "\(layout): \(widest)")
                        #expect(widest * 1.5 < size.width + 12, "\(layout): \(widest) at its pop")
                    }
                    #expect(layout.mapFrame.contains(layout.mapArea) && layout.mapArea.height > 60, "\(layout)")
                    #expect(
                        layout.isCompact ? medal.maxX <= layout.mapFrame.maxX : medal.maxY <= layout.wordsTop,
                        "\(layout)"
                    )
                }
            }
        }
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
        #expect(motion.dim(at: motion.landing) == 1 && motion.settle(at: motion.rest) == 0)
        #expect(motion.foot(at: motion.landing) == 0 && motion.foot(at: motion.rest) > 0.99)
        #expect(motion.landing < motion.rest && motion.rest < motion.end)

        let coins = MilestoneStage.medalCoins
        #expect(coins.coins(at: -0.01, from: .zero, width: 400).isEmpty)
        #expect(coins.coins(at: 0.1, from: .zero, width: 400).count == 130)
        #expect(coins.coins(at: motion.end - motion.landing, from: .zero, width: 400).isEmpty)

        for still in [MilestoneMotion(), motion] {
            let rest = MilestoneMotion.atRest
            #expect(still.medal(at: rest) == .init(scale: 1, degrees: 1_080, opacity: 1))
            #expect(still.mapScale(at: rest) == 1 && still.light(of: 1, at: rest) == 1)
            #expect(still.dim(at: rest) == 0 && still.settle(at: rest) == 1, "the lit map shows at rest")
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

    /// protects=the scene's own reads: the wave starts at the block first covered on the earliest day, the day rows
    /// it read are not kept, and a region loaded only for it is let go; fails_when=Your Walks' history or a grid
    /// stays in memory after the screen, or a region in use is dropped.
    @Test func readingTheSceneLeavesNothingBehind() async throws {
        let container = try makeInMemoryModelContainer()
        try StreetFixtures.seed(M.walk300(0) + M.walk100(1), in: container.mainContext)
        let actor = M.actor(container, nil)
        _ = await actor.catchUp()
        // A pass on a fresh day index keeps its day rows; a later launch has none.
        let relaunched = M.actor(container, nil)
        _ = await relaunched.enqueue { $0.prepareStore(regionID: 1) != nil }
        func held(_ actor: BlockMatchingActor) async -> [Bool] {
            await actor.enqueue { actor in
                [actor.stores[1] != nil, actor.stores[1]?.days != nil, actor.stores[1]?.cachedHistory.isEmpty == false]
            }
        }
        #expect(await held(relaunched) == [true, false, false])
        let share = try #require(MilestoneCatalog.milestone(id: "coverage.1.1.10"))
        #expect(await relaunched.milestoneScene(for: share) != nil)
        #expect(await held(relaunched) == [true, false, false], "the scene kept what it read")
        let before = await held(actor)
        let scene = try #require(await actor.milestoneScene(for: share))
        let grid = StreetFixtures.cornerGrid()
        let first = try #require(grid.index(ofPhysicalID: 300))
        #expect(scene.lines.count == 2 && scene.lines[0].coordinates == grid.polyline(for: first))
        #expect(await held(actor) == before)

        let cold = M.actor(container, nil)
        #expect(await cold.milestoneScene(for: share) == scene)
        let isEmpty = await cold.enqueue { $0.stores.isEmpty && $0.areaMasks.isEmpty }
        #expect(isEmpty)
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
        #expect(Mirror(reflecting: content).children.compactMap(\.label) == ["medal", "title", "lines", "outline"])
        #expect(content.outline == nil, "an outline is a neighborhood's only (#297)")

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
