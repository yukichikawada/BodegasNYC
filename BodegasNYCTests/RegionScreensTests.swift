//
//  RegionScreensTests.swift
//  BodegasNYCTests
//
//  The region on screen (#249 PR 3 step 1): the active region's order (spec
//  PR 3 item 1, eng A1), (region, revision) identity of what the view model
//  shows (A4), per-region count states and Your Blocks' sections (design
//  DS4.1 to DS4.3), the outside-every-region line (DS3, AC 13) and the
//  button's labels (DS1). On the two made-up regions of `RegionFixtures`
//  (south is region 1, north region 2), unless a test names the shipped
//  catalog.
//

import CoreLocation
import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct RegionScreensTests {
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures
    private typealias Inputs = ActiveRegion.Inputs

    /// Fixes in each fixture region and one in the gap between them.
    private static let inSouth = F.coordinate(x: 50, y: 0)
    private static let inNorth = F.coordinate(x: 50, y: 80)
    private static let outside = F.coordinate(x: 50, y: 45)

    // MARK: The order (spec PR 3 item 1, A1)

    /// protects=spec PR 3 item 1's order: the settled map's region, else the last fix's, else the last
    /// active region, else the catalog's first; fails_when=a later rule outranks an earlier one (a fix
    /// beating the map, the persisted region beating a fix) or the first-run region is not the catalog's
    /// first; no_claim=where the inputs come from (`MapScreenView` and the location fixes).
    @Test func theOrderIsMapThenFixThenLastActiveThenFirstRun() {
        func pick(_ inputs: Inputs) -> (Int, ActiveRegion.Source) {
            let active = ActiveRegion.resolve(inputs, catalog: R.catalog)
            return (active.region.id, active.source)
        }
        #expect(pick(Inputs(mapCenter: Self.inNorth, lastFix: Self.inSouth, lastActiveID: 1)) == (2, .map))
        #expect(pick(Inputs(mapCenter: Self.outside, lastFix: Self.inNorth, lastActiveID: 1)) == (2, .fix))
        #expect(pick(Inputs(mapCenter: Self.outside, lastFix: Self.outside, lastActiveID: 2)) == (2, .lastActive))
        #expect(pick(Inputs(mapCenter: nil, lastFix: nil, lastActiveID: 9)) == (1, .firstRun))
        #expect(pick(Inputs()) == (1, .firstRun))
        #expect(RegionCatalog.shipped.firstRun == .newYorkCity)
    }

    /// protects=eng A1: while the fallback camera is up (`mapCenter` nil) the first usable fix picks the
    /// region, and the camera's own centre never does; once the user moves the map, its centre outranks the
    /// fix; fails_when=the view model treats the launch camera's centre as the map's (it would pick the
    /// last active region over a fresh fix) or keeps ignoring the map after it moved; no_claim=the 20 m
    /// takeover rule `MapScreenView.regionDidSettle` uses to tell a moved map (`LocateMeTests` covers
    /// `isCameraTakeover`).
    @Test func theFallbackCameraNeverPicksARegion() throws {
        let harness = try makeHarness()
        let viewModel = harness.viewModel
        viewModel.mapDidSettle(center: Self.inSouth, isFallbackCamera: true)
        #expect(viewModel.region.id == 1, "nothing else known: the first-run region")
        viewModel.locationFixDidArrive(Self.inNorth)
        #expect(viewModel.region.id == 2, "the first fix supersedes the fallback camera")
        viewModel.mapDidSettle(center: Self.inSouth, isFallbackCamera: true)
        #expect(viewModel.region.id == 2, "a settle of the fallback camera picks nothing")
        viewModel.mapDidSettle(center: Self.inSouth, isFallbackCamera: false)
        #expect(viewModel.region.id == 1, "the moved map outranks the fix")
    }

    /// protects=design DS3's coverage: outside is judged at the moved map's centre, else at the last fix,
    /// and the region stays the order's pick (the last fix's, or the last active one); fails_when=a map in
    /// the gap between regions reads as covered, or the fallback camera's centre decides coverage, or the
    /// region falls back to the first-run one while a fix or a persisted region is known; no_claim=A7's
    /// street-cell test, which the line does not use (bounds only, see the report).
    @Test func coverageFollowsTheMovedMapElseTheFix() {
        let mapOut = ActiveRegion.resolve(Inputs(mapCenter: Self.outside, lastFix: Self.inNorth), catalog: R.catalog)
        #expect(mapOut.isOutside && mapOut.region.id == 2)
        let fixOut = ActiveRegion.resolve(Inputs(lastFix: Self.outside, lastActiveID: 2), catalog: R.catalog)
        #expect(fixOut.isOutside && fixOut.region.id == 2)
        let mapIn = ActiveRegion.resolve(Inputs(mapCenter: Self.inSouth, lastFix: Self.outside), catalog: R.catalog)
        #expect(!mapIn.isOutside && mapIn.region.id == 1)
        #expect(!ActiveRegion.resolve(Inputs(), catalog: R.catalog).isOutside, "nothing known is not outside")
    }

    /// protects=design DS4.4's hold: while any holder is open the region on screen does not move, whatever
    /// the inputs do; it catches up when the last holder closes; fails_when=a settle or a fix changes the
    /// held region, or the first of two holders to close releases it; no_claim=which screens hold (Rewind
    /// and Your Walks, `RegionHoldTests`).
    @Test func aHoldKeepsTheRegionUntilTheLastHolderCloses() {
        var selection = RegionSelection(inputs: Inputs(mapCenter: Self.inSouth), catalog: R.catalog)
        selection.hold(.rewind)
        selection.hold(.yourWalks)
        selection.update { $0.mapCenter = Self.inNorth }
        #expect(selection.current.region.id == 1 && selection.resolved.region.id == 2)
        selection.release(.rewind)
        #expect(selection.current.region.id == 1, "Your Walks still holds")
        selection.release(.yourWalks)
        #expect(selection.current.region.id == 2)
    }

    /// protects=spec PR 3 item 1's persisted last active region: a pick by the map or a fix is saved, and a
    /// new view model on the same defaults starts there, as does the launch camera's region; fails_when=the
    /// pick is not saved, or a pick by the fallback rules overwrites it; no_claim=the fallback camera's
    /// pixels (`MapScreenView.fallbackCamera` reads the same key).
    @Test func theLastActiveRegionIsPersisted() throws {
        let harness = try makeHarness()
        harness.viewModel.locationFixDidArrive(Self.inNorth)
        #expect(harness.defaults.integer(forKey: RegionCatalog.lastActiveRegionDefaultsKey) == 2)
        harness.viewModel.locationFixDidArrive(Self.outside)
        #expect(harness.defaults.integer(forKey: RegionCatalog.lastActiveRegionDefaultsKey) == 2)
        let again = try makeHarness(container: harness.container, defaults: harness.defaults)
        #expect(again.viewModel.region.id == 2)
        #expect(R.catalog.lastActiveRegion(in: harness.defaults).id == 2)
        #expect(RegionCatalog.shipped.lastActiveRegion(in: try fresh()) == .newYorkCity)
    }

    // MARK: Counts per region (A4, DS4.2, DS4.3)

    /// protects=eng A4: each region's summary lands on its own counts, compared only with the same region's
    /// `runsVersion`; both stores' first summaries carry the same version number, and switching the map
    /// between them shows each one's blocks; fails_when=a summary is skipped because another region's
    /// revision matched, or one region's blocks show under the other; no_claim=the map's drawing (the
    /// overlay reads `walkedRuns`, which reads these counts).
    @Test func eachRegionKeepsItsOwnCountsAndRevision() async throws {
        let harness = try makeHarness()
        try F.seed(Self.southWalk + Self.northWalk, in: harness.context)
        let viewModel = harness.viewModel
        viewModel.mapDidSettle(center: Self.inSouth, isFallbackCamera: false)
        await viewModel.refreshWalkedBlocks()
        #expect(viewModel.walkedBlockIDs == [10])
        let south = try #require(viewModel.regionCounts[1]?.runsVersion)
        let north = try #require(viewModel.regionCounts[2]?.runsVersion)
        #expect(south == north, "the two stores count their versions apart: the same number here")
        let drawn = viewModel.walkedRunsVersion
        viewModel.mapDidSettle(center: Self.inNorth, isFallbackCamera: false)
        #expect(viewModel.walkedBlockIDs == [20] && viewModel.walkedRunsVersion > drawn)
        #expect(viewModel.areaProgress.map(\.walked) == [1])
        await viewModel.refreshWalkedBlocks()
        #expect(viewModel.walkedBlockIDs == [20])
        viewModel.mapDidSettle(center: Self.inSouth, isFallbackCamera: false)
        #expect(viewModel.walkedBlockIDs == [10])
    }

    /// protects=design DS4.3: the first count of a region shows "—" on the button and "counting" in
    /// VoiceOver while the other region's numbers stay listed in Your Blocks; fails_when=switching region
    /// shows the other region's percentage under the new label, or blanks the first region's section;
    /// no_claim=how long the grid takes to load (here it is instant; the state is read before the pass).
    @Test func aFirstCountShowsCountingWhileTheOtherRegionKeepsItsNumbers() async throws {
        let harness = try makeHarness()
        try F.seed(Self.southWalk, in: harness.context)
        let viewModel = harness.viewModel
        viewModel.mapDidSettle(center: Self.inSouth, isFallbackCamera: false)
        await viewModel.refreshWalkedBlocks()
        viewModel.mapDidSettle(center: Self.inNorth, isFallbackCamera: false)
        let face = viewModel.mapButtonFace(scope: nil)
        #expect(face.percentText == AppCopy.countingPlaceholder)
        #expect(face.accessibilityValue == "Lancaster, counting", "north's one area is the fixture's Lancaster")
        let content = viewModel.yourBlocks
        #expect(content.regions.map(\.id) == [2, 1])
        #expect(content.regions[0].phase == .counting && content.regions[1].phase == .counted)
        await viewModel.refreshWalkedBlocks()
        #expect(viewModel.mapButtonFace(scope: nil).percentText == "0%")
        #expect(viewModel.yourBlocks.regions.map(\.id) == [2, 1], "the region on the map first, even at zero")
    }

    /// protects=design DS4.3: a street file that fails in one region shows that region's failure line and
    /// leaves the other's counts; fails_when=one region's failure blanks the other, or the failed region
    /// reads as zero; no_claim=a real bundle failure (the test loader throws for region 2).
    @Test func aFailedRegionDoesNotBlankTheOther() async throws {
        let harness = try makeHarness(northLoads: false)
        try F.seed(Self.southWalk, in: harness.context)
        let viewModel = harness.viewModel
        viewModel.mapDidSettle(center: Self.inSouth, isFallbackCamera: false)
        await viewModel.refreshWalkedBlocks()
        viewModel.mapDidSettle(center: Self.inNorth, isFallbackCamera: false)
        await viewModel.refreshWalkedBlocks()
        let content = viewModel.yourBlocks
        #expect(content.regions.map(\.phase) == [.unavailable, .counted])
        #expect(YourBlocksSheet.failureLine(content.regions[0].phase) == .streetMapUnavailable)
        #expect(viewModel.regionCounts[1]?.walkedIDs == [10])
    }

    /// protects=design DS4.2 and DS4.1: Your Blocks lists the region on the map first, then only the other
    /// regions with walked blocks; a region with one area is its total row only, New York City keeps its
    /// areas; fails_when=a region with no walked block is listed when it is not on the map, the order
    /// puts the map's region second, or a one-area region repeats its name as an area row;
    /// no_claim=the sheet's drawing (`RegionUITests`).
    @Test func yourBlocksListsTheMapsRegionFirstThenRegionsWithBlocks() async throws {
        let harness = try makeHarness()
        try F.seed(Self.northWalk, in: harness.context)
        let viewModel = harness.viewModel
        viewModel.mapDidSettle(center: Self.inSouth, isFallbackCamera: false)
        await viewModel.refreshWalkedBlocks()
        var content = viewModel.yourBlocks
        #expect(content.regions.map(\.id) == [1, 2])
        #expect(content.regions[0].areas.isEmpty && content.regions[1].areas.isEmpty, "one area each here")
        #expect(content.regions[1].citywide.walked == 1 && content.regions[1].citywide.total == 1)
        viewModel.mapDidSettle(center: Self.inNorth, isFallbackCamera: false)
        content = viewModel.yourBlocks
        #expect(content.regions.map(\.id) == [2], "south has no walked block: not listed")
        let city = YourBlocksRegion(
            region: .newYorkCity, countState: .ready, hasCounted: true,
            progress: Region.newYorkCity.areas.map { AreaProgress(area: $0, walked: 0, total: 10) }
        )
        #expect(city.areas.count == 5)
    }

    /// protects=AC 13 and design DS3: with the map moved outside every region, the last fix outside too and
    /// no history, Your Blocks opens with the not-counted line, lists no region, shows no zero line, and
    /// keeps the recording status and its control; fails_when=the line is missing, a region at zero is
    /// listed, "Walk somewhere." shows, or the status section goes; no_claim=the sheet's drawing
    /// (`RegionUITests.testOutsideEveryRegion`).
    @Test func outsideEveryRegionShowsTheLineAndKeepsRecording() throws {
        let harness = try makeHarness()
        let viewModel = harness.viewModel
        viewModel.locationFixDidArrive(Self.outside)
        viewModel.mapDidSettle(center: Self.outside, isFallbackCamera: false)
        let content = viewModel.yourBlocks
        #expect(content.isOutside && content.regions.isEmpty && !content.showsZeroLine)
        #expect(content.status == YourBlocksStatus(line: .off, action: .startRecording))
        #expect(AppCopy.YourBlocks.notCountedHere.copy.text
            == "Blocks aren't counted here yet. Your walks are still saved.")
        let zeroInside = YourBlocksContent(
            countState: .ready, hasCounted: true, region: R.south,
            progress: [AreaProgress(area: .manhattan, walked: 0, total: 1)], isRecording: true, motion: .authorized
        )
        #expect(zeroInside.showsZeroLine && !zeroInside.isOutside, "control: inside, the zero line shows")
        let zeroOutside = YourBlocksContent(
            countState: .ready, hasCounted: true, region: R.south,
            progress: [AreaProgress(area: .manhattan, walked: 0, total: 1)], isRecording: true, motion: .authorized,
            isOutside: true
        )
        #expect(!zeroOutside.showsZeroLine && zeroOutside.regions.isEmpty, "outside: no zero line, no region at zero")
    }

    // MARK: Labels (DS1, DS4.1)

    /// protects=design DS1 and DS4.1 on the shipped catalog, as #251 PR B leaves them: region 2's button reads
    /// "AV" over its percentage (the region's short name until PR C), scoped to Lancaster it says "Lancaster",
    /// and for the whole region, now that both its areas are counted (eng E1), VoiceOver, the large-content
    /// title and the Your Blocks total say "Los Angeles County"; New York City is unchanged ("NYC", "New York
    /// City"); fails_when=a full name is on the button, "AV" is spoken or listed, or the whole region is named
    /// after one of its areas; no_claim=the capsule's width (DS4.9 live check) and PR C's county label.
    @Test func lancasterReadsAVOnTheButtonAndLancasterInFull() {
        let progress = [AreaProgress(area: .lancaster, walked: 0, total: 8_484)]
        let face = StreetsWalkedButtonFace(
            hasHistory: true, recordingState: .off, count: .ready, scope: nil, region: .lancaster, progress: progress
        )
        // #251 PR C (DS3.3): the region's own scope reads "LA"; Lancaster's stays "AV".
        #expect(face.scopeLabel == "LA" && face.percentText == "0%")
        #expect(face.accessibilityValue == "Los Angeles County, 0 percent")
        let row = YourBlocksContent.Row(area: nil, region: .lancaster, walked: 3, total: 8_484)
        #expect(row.name == "Los Angeles County")
        #expect(row.accessibilityLabel == "Los Angeles County, 3 of 8,484 blocks, less than 0.1 percent.")
        #expect(row.accessibilityIdentifier == "yourBlocks.row.2.0")
        let scoped = StreetsWalkedButtonFace(
            hasHistory: true, recordingState: .off, count: .ready, scope: .lancaster, region: .lancaster,
            progress: progress
        )
        #expect(scoped.scopeLabel == "AV" && scoped.accessibilityValue == "Lancaster, 0 percent")
        let city = StreetsWalkedButtonFace(
            hasHistory: true, recordingState: .off, count: .ready, scope: nil, region: .newYorkCity, progress: []
        )
        #expect(city.scopeLabel == "NYC" && city.accessibilityValue == "New York City, 0 percent")
        // #249 PR 3b (DS4.6): the full place in every region, New York City's too.
        #expect(face.largeContentTitle == "Los Angeles County 0%" && city.largeContentTitle == "New York City 0%")
        #expect(YourBlocksContent.Row(area: nil, region: .newYorkCity).accessibilityIdentifier == "yourBlocks.row.0")
    }

    // MARK: Actor (A4)

    /// protects=eng A4 for Rewind's prefix (PR 2's trap): each region's store counts its own history
    /// versions, so two regions read at the same version must still give each its own blocks;
    /// fails_when=the prefix is cached by version alone and region 2's layer comes from region 1's blocks;
    /// no_claim=the recap's layers, which read the same cache (`recapLayers`).
    @Test func rewindPrefixesAreKeptPerRegion() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(Self.southWalk + Self.northWalk, in: container.mainContext)
        let actor = R.actor(container)
        _ = await actor.catchUp(showing: 2)
        let histories = await actor.histories(showing: 2)
        guard case .ready(let south) = histories[1], case .ready(let north) = histories[2] else {
            Issue.record("both regions read")
            return
        }
        #expect(south.version == north.version, "the same version number in both regions")
        let day = try #require(north.walkedDays.last?.day)
        let southLayer = await actor.rewindRuns(through: day, liveIDs: nil, regionID: 1)
        let northLayer = await actor.rewindRuns(through: day, liveIDs: nil, regionID: 2)
        #expect(southLayer.new.map(\.id) == [10])
        #expect(northLayer.new.map(\.id) == [20])
    }

    // MARK: Fixtures

    /// Walks along block 10 (south) and block 20 (north), 10 m a fix at 1.4 m/s, an hour apart.
    private static let southWalk = (0 ... 10).map { R.fix(Double($0) * 10, 0, Double($0) * 7) }
    private static let northWalk = (0 ... 10).map { R.fix(Double($0) * 10, 80, 3_600 + Double($0) * 7) }

    private struct Harness {
        let viewModel: StreetsWalkedViewModel
        let container: ModelContainer
        let context: ModelContext
        let defaults: UserDefaults
    }

    private func fresh() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "RegionScreensTests.\(UUID().uuidString)"))
    }

    private func makeHarness(
        container: ModelContainer? = nil,
        defaults: UserDefaults? = nil,
        northLoads: Bool = true
    ) throws -> Harness {
        let container = try container ?? makeInMemoryModelContainer()
        let defaults = try defaults ?? fresh()
        let motion = FakeMotionProvider()
        let matcher = BlockMatchingActor(
            container: container,
            catalog: R.catalog,
            activityProvider: motion,
            loadGrid: { region in
                if region.id == 1 { return R.southGrid() }
                guard northLoads else { throw StreetGrid.LoadError.badMagic }
                return R.northGrid()
            },
            onGridLoadFailure: { _ in }
        )
        let viewModel = StreetsWalkedViewModel(
            locationPermissionClient: LocationPermissionClient(),
            modelContainer: container,
            recorder: WalkRecorder(
                modelContainer: container,
                userDefaults: defaults,
                access: { AuthorizationBox(.authorizedAlways).access },
                backend: FakeWalkBackend(),
                now: { Date() }
            ),
            userDefaults: defaults,
            motion: motion,
            matcher: matcher,
            firstCountRetryDelay: .zero
        )
        return Harness(viewModel: viewModel, container: container, context: container.mainContext, defaults: defaults)
    }
}
