//
//  MilestoneMapMedalTests.swift
//  BodegasNYCTests
//
//  The milestone medal on the map (#307): its face, the flick, where it and
//  its label go, and its clock, all without a view. Its rank and its turn are
//  in `MilestoneCardTests`, the medal on screen in `MilestoneMomentUITests`.
//

import SwiftUI
import Testing

@testable import BodegasNYC

@MainActor
struct MilestoneMapMedalTests {
    private typealias Face = MilestoneMapMedal.Face
    private typealias Flick = BottomSlotFlick
    private typealias Layout = MilestoneMapMedalLayout
    private typealias Motion = MilestoneMedalMotion

    /// `ids` newest first, all unseen, with Manhattan at 960 of 9,300 blocks.
    private static func snapshot(_ ids: [String], reveal: Bool = false) throws -> MilestoneSnapshot {
        var measures = MilestoneMeasures()
        measures.areas[1] = .init(count: 960, total: 9_300)
        return MilestoneSnapshot(
            earned: try ids.map { id in
                EarnedMilestone(
                    milestone: try #require(MilestoneCatalog.milestone(id: id)),
                    entry: MilestoneEntry(id: id, earnedDay: 20261120, recordedAt: .distantPast)
                )
            },
            regions: [1: .init(measures: measures)],
            reveal: reveal ? .pending : .none
        )
    }

    private static func face(
        _ ids: [String], reveal: Bool = false, lastActive: Region = .newYorkCity
    ) throws -> Face {
        let snapshot = try snapshot(ids, reveal: reveal)
        let offer = try #require(MilestoneOffer(snapshot))
        return try #require(Face(offer, in: snapshot, lastActive: lastActive))
    }

    // MARK: Face

    /// protects=criteria 1 to 5 as D2 sizes them: a big one is 96 pt with rays and says it opens the medal; a small
    /// one is 72 pt with none and opens the list at its row; VoiceOver hears the count line the map leaves out;
    /// fails_when=a size, the rays, the words or the way it opens is the other kind's; no_claim=the drawing.
    @Test func oneMedal() throws {
        let big = try Self.face(["coverage.1.1.10"])
        #expect(big.medals.map(\.number) == ["10%"] && big.diameter == 96 && big.hasRays)
        #expect(big.title == "Ten percent of Manhattan.")
        #expect(big.accessibilityLabel == "Ten percent of Manhattan. 960 of 9,300 blocks.")
        #expect(big.hint.copy.text == "Opens the medal.")

        let small = try Self.face(["coverage.1.1.5"])
        #expect(small.medals.map(\.number) == ["5%"] && small.diameter == 72 && !small.hasRays)
        #expect(small.title == "Five percent of Manhattan." && small.hint.copy.text == "Shows the milestone.")

        let freeway = try Self.face(["freeway.2.405"])
        #expect(freeway.medals.map(\.number) == ["405"] && freeway.medals[0].metal == .gold && freeway.diameter == 96)
        #expect(freeway.accessibilityLabel == "All of the 405. Counted by main lanes.")
    }

    /// protects=D4: a first is struck with a walker in the walked colour or a car in gold, never a number, and one of
    /// no region takes the last active region's colour; fails_when=a first shows nothing or "1", a drive is not gold,
    /// or a first gets the milestone screen; no_claim=that the symbols draw (recordings).
    @Test(arguments: [
        ("first.counted.1.3", "figure.walk"), ("first.walked", "figure.walk"),
        ("first.driven", "car.fill"), ("first.freeway", "car.fill")
    ])
    func aFirstHasASymbol(id: String, symbol: String) throws {
        let face = try Self.face([id], lastActive: .bayArea)
        let medal = try #require(face.medals.first)
        #expect(medal.symbol == symbol && medal.number.isEmpty && UIImage(systemName: symbol) != nil)
        let walked: MilestoneMedal.Metal = .walked((id == "first.walked" ? Region.bayArea : .newYorkCity).palette)
        #expect(medal.metal == (symbol == "car.fill" ? .gold : walked))
        #expect(face.diameter == 72 && !face.hasRays && face.hint == .listHint)
        let milestone = try #require(MilestoneCatalog.milestone(id: id))
        #expect(MilestoneMedal(milestone, in: .newYorkCity) == nil)
    }

    /// protects=S4: several are the newest first, three at most, over their number in words, and only the front one
    /// is struck: the back ones are their own metal and nothing else; fails_when=an older one is in front, a seen one
    /// is in the fan, a fourth is drawn, or a back medal has a number or a symbol; no_claim=how the fan looks
    /// (recordings).
    @Test func severalAreAFan() throws {
        let ids = ["coverage.1.1.10", "first.driven", "first.counted.1.3", "coverage.1.1.5", "coverage.1.1.1"]
        let walked: MilestoneMedal.Metal = .walked(Region.newYorkCity.palette)
        for (count, title) in [(2, "Two new milestones."), (3, "Three new milestones."), (5, "Five new milestones.")] {
            let face = try Self.face(Array(ids.prefix(count)))
            #expect(face.title == title && face.medals.count == min(3, count))
            #expect(face.medals[0].number == "10%")
            #expect(face.medals.map(\.metal) == Array([walked, .gold, walked].prefix(count)))
            #expect(face.medals.dropFirst().allSatisfy { $0 == $0.blank && $0.number.isEmpty && $0.symbol == nil })
            #expect(face.diameter == 72 && face.hasRays && face.hint == .listHint)
        }
        var snapshot = try Self.snapshot(ids)
        let seen = snapshot.earned[1]
        var entry = seen.entry
        entry.seen = true
        snapshot.earned[1] = EarnedMilestone(milestone: seen.milestone, entry: entry)
        let offer = try #require(MilestoneOffer(snapshot))
        let face = try #require(Face(offer, in: snapshot, lastActive: .newYorkCity))
        #expect(face.medals.map(\.metal) == [walked, walked, walked], "the seen drive is in the fan")
    }

    /// protects=S4's reveal: the front medal is struck with the count in the last active region's colour, "99+" from
    /// 100, over the two newest, blank; fails_when=the count is wrong, a medal is missing or a back one is struck;
    /// no_claim=how the fan looks (recordings).
    @Test func theRevealIsStruckWithItsCount() throws {
        let one = try Self.face(["coverage.1.1.10"], reveal: true, lastActive: .bayArea)
        #expect(one.medals.map(\.number) == ["1", ""])
        #expect(one.medals[1].metal == .walked(Region.newYorkCity.palette))
        #expect(one.medals[0].metal == .walked(Region.bayArea.palette) && one.hasRays)
        let two = try Self.face(["first.driven", "blocks.1.500", "coverage.1.1.5"], reveal: true)
        #expect(two.medals.map(\.number) == ["3", "", ""] && two.title == "Three milestones so far.")
        #expect(two.medals[1].metal == .gold && two.medals.allSatisfy { $0.symbol == nil })
        #expect(MilestoneMedal.count(99, lastActive: .newYorkCity).number == "99")
        #expect(MilestoneMedal.count(100, lastActive: .newYorkCity).number == "99+")
    }

    /// protects=DS12: with no snapshot, or one without a milestone the offer names, there is no medal to tap or
    /// flick; fails_when=something is drawn for it; no_claim=that the layer draws nothing without a face.
    @Test func nothingIsDrawnWithoutTheSnapshot() throws {
        let offer = try #require(MilestoneOffer(try Self.snapshot(["coverage.1.1.10"])))
        #expect(Face(offer, in: nil, lastActive: .newYorkCity) == nil)
        #expect(Face(offer, in: try Self.snapshot(["blocks.1.500"]), lastActive: .newYorkCity) == nil)
    }

    /// protects=criterion 16: a walk's medal is its own region's walked colour in the phone's appearance, wherever
    /// the map is; fails_when=it takes the active region's colour, or the colours are not that appearance's;
    /// no_claim=the view's use of them: a view that passed one fixed appearance would still pass (recordings in both).
    @Test func theMetalIsTheRegions() throws {
        let regions: [(String, Region)] = [
            ("coverage.1.1.10", .newYorkCity), ("coverage.2.1.10", .lancaster), ("coverage.3.all.10", .bayArea)
        ]
        for (id, region) in regions {
            let medal = try #require(try Self.face([id], lastActive: .newYorkCity).medals.first)
            #expect(medal.metal == .walked(region.palette), "\(id)")
            for isDark in [false, true] {
                let traits = UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
                let walked = UIColor(region.palette.walkedColor).resolvedColor(with: traits)
                let base = MilestoneMetalColors(medal.metal, isDark: isDark).base
                #expect(MilestoneMetalColors.contrast(base, walked) < 1.01)
            }
        }
    }

    /// protects=what a tap opens ("Where things lead", #323): the screen for one big one, its detail for a small place,
    /// distance or freeway, the trophy case at its cell for a first, at the first one's for several, and from its top for
    /// the reveal; fails_when=a small one celebrates or opens the trophy case, or a cell is lost; no_claim=that they
    /// then show (`MilestoneMomentUITests`), or that a tap is taken (`MilestoneCardTests`).
    @Test func whatATapOpens() throws {
        func opens(_ ids: [String], reveal: Bool = false) throws -> MilestoneOffer.Destination? {
            MilestoneOffer(try Self.snapshot(ids, reveal: reveal))?.opens
        }
        let big = try Self.snapshot(["coverage.1.1.10"]).earned[0]
        #expect(try opens(["coverage.1.1.10"]) == .screen(big))
        #expect(try opens(["coverage.1.1.5"]) == .milestone(.place(.area(region: 1, code: 1))))
        #expect(try opens(["blocks.1.500"]) == .milestone(.distance(region: 1)))
        #expect(try opens(["miles.2.10"]) == .milestone(.distance(region: 2)))
        #expect(try opens(["coverage.2.all.1"]) == .milestone(.place(.region(2))))
        for first in ["first.counted.1.3", "first.walked", "first.driven", "first.freeway"] {
            #expect(try opens([first]) == .list(row: first))
        }
        #expect(try opens(["coverage.1.1.10", "blocks.1.500"]) == .list(row: "1.1"))
        #expect(try opens(["blocks.1.500", "coverage.1.1.10"]) == .list(row: "1.distance"))
        #expect(try opens(["coverage.1.1.10"], reveal: true) == .list(row: nil))
    }

    // MARK: Flick

    /// protects=criterion 10: 40 pt down, or still going past 120, sends it away and nothing less, up or sideways
    /// does; fails_when=a short pull, a push up or a pan of the map across it dismisses a milestone unseen;
    /// no_claim=what the gesture reports for a real finger (the UI tests drag 20 and 70 pt).
    @Test func theFlick() {
        func outcome(_ y: CGFloat, x: CGFloat = 0, predicted: CGFloat) -> Flick.Outcome {
            Flick.outcome(translation: CGSize(width: x, height: y), predictedEnd: CGSize(width: x, height: predicted))
        }
        #expect(outcome(40, predicted: 40) == .dismiss && outcome(12, predicted: 120) == .dismiss)
        #expect(outcome(39, predicted: 119) == .stay)
        #expect(outcome(-60, predicted: -200) == .stay && outcome(-5, predicted: 120) == .stay)
        #expect(outcome(0, x: 200, predicted: 0) == .stay && outcome(0, predicted: 120) == .stay)
        #expect(Flick.isPastThreshold(CGSize(width: 0, height: 40)))
        #expect(!Flick.isPastThreshold(CGSize(width: 90, height: 39)))
    }

    /// protects=DS11: down with the finger, a fifth of the way up and sideways and never over 12 pt; fails_when=it
    /// lags the finger going down, or can be dragged around the map; no_claim=the medal, rays and label moving as one
    /// (recordings).
    @Test func theObjectFollowsTheFingerDownOnly() {
        #expect(Flick.offset(for: CGSize(width: 0, height: 73)) == CGSize(width: 0, height: 73))
        #expect(Flick.offset(for: CGSize(width: 20, height: -30)) == CGSize(width: 4, height: -6))
        #expect(Flick.offset(for: CGSize(width: -500, height: -500)) == CGSize(width: -12, height: -12))
        #expect(Flick.offset(for: .zero) == .zero)
    }

    // MARK: Layout

    /// protects=criterion 12 as eng O3 amends it: the medal's and the rays' limit is 12 pt short of the buttons as
    /// measured, or of a 52 pt button's place with none or a stale wider measure, and the object is 360 pt at most;
    /// fails_when=a wide Streets Walked button is overlapped; no_claim=the frames on screen (the UI test).
    @Test(arguments: [320, 375, 393, 440, 932] as [CGFloat])
    func itStaysClearOfTheRail(width: CGFloat) {
        for rail in [nil, width - 16 - 52, width - 16 - 71] as [CGFloat?] {
            let limit = Layout.trailingLimit(safeAreaWidth: width, railMinX: rail)
            #expect(limit == (rail ?? width - 68) - 12)
            let widest = Layout.maxWidth(safeAreaWidth: width, railMinX: rail)
            #expect(widest == min(360, limit - 16) && 16 + widest <= limit)
            #expect(widest > Layout.fanWidth(count: 3, diameter: 72))
        }
        #expect(Layout.trailingLimit(safeAreaWidth: width, railMinX: 5_000) == width - 80)
    }

    /// protects=DS12's fan: centres 0, 0.45 and 0.9 of a diameter out, smaller and turned further back, and the label
    /// tucks under the last one's edge; fails_when=the bound is not where the last medal ends; no_claim=that the view
    /// places the medals there (recordings).
    @Test func theFansBounds() {
        #expect((0 ..< 3).map(Layout.fanOffset) == [0, 0.45, 0.9])
        #expect((0 ..< 3).map(Layout.fanDegrees) == [0, 8, 16])
        #expect((0 ..< 3).map(Layout.fanScale) == [1, 0.9, 0.8])
        for (count, width) in [(1, 72.0), (2, 100.8), (3, 129.6)] {
            #expect(abs(Layout.fanWidth(count: count, diameter: 72) - width) < 0.001)
        }
    }

    /// protects=DS5 and DS6: the label is beside the medal at the regular sizes and over it at the accessibility
    /// ones, and no word is ever wider than its line, so none is broken, for every title form on the narrowest
    /// phones; fails_when=a form changes side or a longest word does not fit; no_claim=the lines it takes and that
    /// they all fit (`theWholeTitleFits`).
    @Test(arguments: DynamicTypeSize.allCases)
    func theLabelsPlace(size: DynamicTypeSize) {
        for width in [320, 375, 402] as [CGFloat] {
            for (title, count) in Self.titles {
                let fan = Layout.fanWidth(count: count, diameter: count == 1 ? 96 : 72)
                let most = Layout.maxWidth(safeAreaWidth: width, railMinX: width - 16 - 66)
                let word = MilestoneMapLabel.widestWord(of: title, at: size)
                let label = Layout.label(
                    maxWidth: most, fanWidth: fan, widestWord: word, isAccessibilitySize: size.isAccessibilitySize
                )
                if size.isAccessibilitySize { #expect(label.isAbove) }
                if width == 402, size <= .large { #expect(!label.isAbove, "\(title)") }
                let line = (label.isAbove ? most : most - fan + 14) - label.insets.leading - label.insets.trailing
                #expect(word * label.fontScale <= line + 0.01, "\(title) at \(size), \(width) pt")
            }
        }
    }

    /// protects=DS5 and DS6: every title form is whole within its lines at every text size, at full size on an iPhone
    /// 17 Pro and at three quarters of it or more on the narrowest phone, so none ends in an ellipsis (the text may shrink
    /// to half); fails_when=a line limit cuts a title; no_claim=landscape at the largest sizes,
    /// where the height runs out and the text shrinks (capture in `MilestoneMomentUITests`).
    @Test(arguments: DynamicTypeSize.allCases)
    func theWholeTitleFits(size: DynamicTypeSize) {
        func height(_ title: String, _ form: Layout.Label, width: CGFloat) -> CGFloat {
            let label = MilestoneMapLabel(title: title, form: form, isContrastIncreased: false)
            let host = UIHostingController(rootView: label.environment(\.dynamicTypeSize, size))
            host.safeAreaRegions = []
            return host.sizeThatFits(in: CGSize(width: width, height: 10_000)).height
        }
        for width in [375, 402] as [CGFloat] {
            for (title, count) in Self.titles {
                let fan = Layout.fanWidth(count: count, diameter: count == 1 ? 96 : 72)
                let most = Layout.maxWidth(safeAreaWidth: width, railMinX: width - 16 - 66)
                var form = Layout.label(
                    maxWidth: most, fanWidth: fan, widestWord: MilestoneMapLabel.widestWord(of: title, at: size),
                    isAccessibilitySize: size.isAccessibilitySize
                )
                let room = form.isAbove ? most : most - fan + 14
                if width == 375 { form.fontScale *= 0.75 }
                let shown = height(title, form, width: room)
                form.lineLimit = 20
                #expect(shown == height(title, form, width: room), "\(title) at \(size), \(width) pt")
            }
        }
    }

    private static let titles = [
        ("Ten percent of Manhattan.", 1), ("Seventy-five percent of Los Angeles County.", 1),
        ("1,000 blocks in New York City.", 1), ("Three new milestones.", 3), ("Thirteen milestones so far.", 3)
    ]

    // MARK: Motion

    /// protects=DS7, D1 and criterion 15: it falls once, fades in still under Reduce Motion, and fades back after
    /// another occupant, with a dip after the fall alone; the haptic is when the spring first reaches its end;
    /// fails_when=a return drops, Reduce Motion moves it, or the tap is felt in mid-air; no_claim=the look.
    @Test func theArrival() {
        #expect(Motion.arrival(hasLanded: false, reduceMotion: false) == .drops)
        #expect(Motion.arrival(hasLanded: false, reduceMotion: true) == .fadesIn)
        #expect(Motion.arrival(hasLanded: true, reduceMotion: false) == .returns)
        #expect(Motion.arrival(hasLanded: true, reduceMotion: true) == .returns)
        #expect(Motion.dips(.drops) && !Motion.dips(.fadesIn) && !Motion.dips(.returns))
        func height(_ time: TimeInterval) -> Double {
            Motion.spring.value(fromValue: -140.0, toValue: 0, initialVelocity: 0, time: time)
        }
        #expect(abs(height(Motion.landsAt)) < 3 && height(Motion.landsAt - 0.03) < -10)
        #expect((0 ..< 3).map { Motion.fanDelay($0, of: 3) } == [0.16, 0.08, 0])
        #expect(Motion.landing(.drops, count: 3) == 0.16 + Motion.landsAt && Motion.landing(.fadesIn, count: 3) == 0.2)
    }

    /// protects=eng E6: the rays turn only with the map in front, and never under Reduce Motion or in Low Power
    /// Mode; fails_when=the rule lets them turn behind a sheet, in the background or against either setting;
    /// no_claim=the view's use of it: this is only the yes or no, not that the drawing stops or what turning costs.
    @Test func whenTheRaysTurn() {
        #expect(Motion.raysTurn(isMapInFront: true, reduceMotion: false, isLowPower: false))
        #expect(!Motion.raysTurn(isMapInFront: false, reduceMotion: false, isLowPower: false))
        #expect(!Motion.raysTurn(isMapInFront: true, reduceMotion: true, isLowPower: false))
        #expect(!Motion.raysTurn(isMapInFront: true, reduceMotion: false, isLowPower: true))
    }

    // MARK: The slot

    /// protects=criterion 11's rule: the slot holds a medal and not a card, and the buttons sit as over an empty
    /// slot; fails_when=the milestone is drawn as a card or lifts the rail; no_claim=frames (the UI test).
    @Test func theSlotHoldsAMedal() throws {
        let offer = try #require(MilestoneOffer(try Self.snapshot(["coverage.1.1.10"])))
        let slot = BrowseMotion.BottomSlot.select(isPlacing: false, card: .milestone(offer))
        #expect(slot == .medal(offer) && !MapScreenView.slotHasCard(slot))
        #expect(BrowseMotion.BottomSlot.select(isPlacing: true, card: .milestone(offer)) == .placing)
        let rewind = BrowseMotion.BottomSlot.select(isPlacing: false, isRewindOpen: true, card: .milestone(offer))
        #expect(rewind == .rewind)
        #expect(MapScreenView.medalOffer(in: .card(.addTip)) == nil && MapScreenView.medalOffer(in: .empty) == nil)
    }
}
