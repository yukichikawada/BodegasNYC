//
//  MilestoneBackgroundPassTests.swift
//  BodegasNYCTests
//
//  The pass run while the app records in the background (#280 PR 4): which
//  street files it loads, what it leaves for the next open, Clear History
//  during it (owner D3), when it runs, and a relaunched process with no view
//  model. The cost on a phone (memory, time) is the device's.
//

import CoreLocation
import Foundation
import SwiftData
import Synchronization
import Testing

@testable import BodegasNYC

/// A notification centre that keeps what it was given.
final class FakeMilestoneNotificationCenter: MilestoneNotificationCenter {
    var state: MilestoneNotificationAccess
    /// What the person answers when asked.
    var answer = MilestoneNotificationAccess.allowed
    /// iOS refuses every notification.
    var refuses = false
    private(set) var posted: [MilestoneNote] = []
    private(set) var requests = 0
    private(set) var removals = 0
    private(set) var onTap: (@MainActor (Set<String>) -> Void)?

    init(_ state: MilestoneNotificationAccess = .allowed) { self.state = state }

    func deliverTaps(to onTap: @escaping @MainActor (Set<String>) -> Void) { self.onTap = onTap }
    func access() async -> MilestoneNotificationAccess { state }
    func requestAccess() async -> MilestoneNotificationAccess {
        requests += 1
        if state == .notAsked { state = answer }
        return state
    }
    func post(_ note: MilestoneNote) async throws {
        if refuses { throw CocoaError(.featureUnsupported) }
        posted.append(note)
    }
    func removeDelivered() { removals += 1 }
}

@Suite
@MainActor
struct MilestoneBackgroundPassTests {
    private typealias F = StreetFixtures
    private typealias M = MilestoneFixtures
    private typealias R = RegionFixtures

    // MARK: Which street files load

    /// The regions whose file was asked for, in order.
    private final class Loads: Sendable {
        private let regions = Mutex<[Int]>([])
        var ids: [Int] { regions.withLock { $0 } }
        func grid(_ region: Region) -> StreetGrid {
            regions.withLock { $0.append(region.id) }
            return region.id == 1 ? R.southGrid() : R.northGrid()
        }
    }

    private static func actor(
        _ container: ModelContainer, _ engine: MilestoneEngine?, _ loads: Loads
    ) -> BlockMatchingActor {
        BlockMatchingActor(
            container: container, catalog: R.catalog, activityProvider: FakeMotionProvider(),
            loadGrid: { loads.grid($0) }, onGridLoadFailure: { _ in }, milestones: engine
        )
    }

    /// Along block 10 (`south`) or block 20 on `day`: its first 20 m, too little to count it, or all of it.
    private static func walk(south: Bool, all: Bool = false, day: Int) -> [WalkedPointSnapshot] {
        let y: Double = south ? 0 : 80
        return F.walk(
            from: (0, y), to: (all ? 100 : 20, y), startTime: M.noon(day).timeIntervalSince(F.baseDate)
        )
    }

    /// protects=the phone measurement's one miss (#280 gate): with history in two regions, a cold pass whose new
    /// fixes are all in one loads that region's street file and no other, whichever it is, and still matches them
    /// and finds their milestones; fails_when=the catalog's first region, or every region with history, loads too;
    /// no_claim=the megabytes (a phone), and the foreground's pass, which does load both.
    @Test(arguments: [1, 2]) func onlyTheRegionOfTheNewFixesLoads(region: Int) async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(Self.walk(south: true, day: 1) + Self.walk(south: false, day: 2), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(2))
        _ = await Self.actor(container, bench.engine(), Loads()).catchUp()
        #expect(try bench.saved().evaluatedRegions == [1, 2] && bench.told.isEmpty)

        bench.setNow(M.noon(3))
        try F.seed(Self.walk(south: region == 1, all: true, day: 3), in: container.mainContext)
        let loads = Loads()
        let relaunched = Self.actor(container, bench.engine(), loads)
        guard case .matched(let new, let snapshot) = await relaunched.backgroundPass() else {
            Issue.record("the pass matched nothing")
            return
        }
        #expect(loads.ids == [region])
        #expect(new.contains { $0.id == "coverage.\(region).all.100" })
        #expect(new.allSatisfy { !$0.entry.seen && !$0.entry.celebrated })
        #expect(Set(new.map(\.id)) == Set(bench.told))
        #expect(snapshot.regions.keys.sorted() == [region])
        #expect(try R.rows(container, region: region).walkedIDs == [region == 1 ? 10 : 20])
        guard case .nothingNew = await relaunched.backgroundPass() else {
            Issue.record("a second pass found work")
            return
        }
        #expect(loads.ids == [region])
    }

    // MARK: What waits for the next open

    private enum Waiting: CaseIterable {
        case firstRun, lateFix, newRegion, newStreetFile, unfinishedClear
    }

    /// protects=a background pass does the new fixes' work only: Milestones' first run, a fix older than the
    /// newest matched one, a region with no history yet, a new street file and an unfinished Clear History are all
    /// left, with the ledger's file, the saved rows and the unmatched fixes as they were, and the next open's pass
    /// does each; fails_when=it rebuilds, backfills or clears, or earns something from old history;
    /// no_claim=how long the wait is.
    @Test(arguments: Waiting.allCases) private func theRestWaitsForTheNextOpen(_ waiting: Waiting) async throws {
        let container = try makeInMemoryModelContainer()
        let context = container.mainContext
        let bench = MilestoneBench(now: M.noon(2))
        try F.seed(Self.walk(south: true, day: 2), in: context)
        if waiting != .firstRun { _ = await M.twoRegionActor(container, bench.engine()).catchUp() }

        let new: [WalkedPointSnapshot] = switch waiting {
        case .lateFix: Self.walk(south: true, all: true, day: 1)
        case .newRegion: Self.walk(south: false, day: 3)
        default: Self.walk(south: true, all: true, day: 3)
        }
        try F.seed(new, in: context)
        if waiting == .unfinishedClear {
            var record = try bench.saved()
            record.isClearing = true
            try bench.write(record)
        }
        let file = try? Data(contentsOf: bench.url)
        let rows = try R.rows(container, region: 1)
        let unmatched = FetchDescriptor<WalkedPoint>(predicate: #Predicate { $0.isMatched == false })
        let waitingFixes = try ModelContext(container).fetchCount(unmatched)

        let stamp: UInt32 = waiting == .newStreetFile ? 9 : 1
        let relaunched = BlockMatchingActor(
            container: container, catalog: R.catalog, activityProvider: FakeMotionProvider(),
            loadGrid: { $0.id == 1 ? R.southGrid(stamp: stamp) : R.northGrid() },
            onGridLoadFailure: { _ in }, milestones: bench.engine()
        )
        guard case .waitsForOpen = await relaunched.backgroundPass() else {
            Issue.record("\(waiting) did not wait")
            return
        }
        #expect((try? Data(contentsOf: bench.url)) == file)
        #expect(try R.rows(container, region: 1) == rows)
        #expect(try ModelContext(container).fetchCount(unmatched) == waitingFixes && waitingFixes > 0)

        _ = await relaunched.catchUp()
        #expect(try ModelContext(container).fetchCount(unmatched) == 0)
    }

    /// protects=never announcing an old milestone (owner D1): new fixes of a day before Milestones first ran earn
    /// theirs as old, and the pass returns none; fails_when=an old one is returned, which would notify;
    /// no_claim=the reveal medal.
    @Test func anOldMilestoneIsNotReturned() async throws {
        let container = try makeInMemoryModelContainer()
        let bench = MilestoneBench(now: M.noon(5))
        let actor = M.actor(container, bench.engine())
        _ = await actor.catchUp()
        try F.seed(M.walk100(3), in: container.mainContext)
        guard case .matched(let new, _) = await actor.backgroundPass() else {
            Issue.record("the pass matched nothing")
            return
        }
        #expect(new.isEmpty)
        let entries = try bench.saved().entries
        #expect(Set(entries.map(\.id)) == M.oneBlock && entries.allSatisfy(\.seen))
    }

    /// protects=owner D3 for this pass: Clear History while it is about to write its milestones leaves the ledger
    /// empty and returns nothing to announce; fails_when=its writes are not gated on the generation;
    /// no_claim=other interleavings (`MilestoneClearTests` has the ledger's own).
    @Test func clearHistoryOvertakesIt() async throws {
        let container = try makeInMemoryModelContainer()
        let bench = MilestoneBench(now: M.noon(4))
        _ = await M.actor(container, bench.engine()).catchUp()
        let park = PassPark(at: .milestones)
        let engine = bench.engine()
        let matcher = M.actor(container, engine) { park.hook($0) }
        let viewModel = try M.viewModel(container, engine, matcher: matcher)
        try F.seed(M.walk100(4), in: container.mainContext)
        let pass = Task { await matcher.backgroundPass() }
        while !park.isParked { await Task.yield() }
        let generation = matcher.generation
        let clear = Task { try await viewModel.clearHistory(at: M.noon(5)) }
        while matcher.generation == generation { await Task.yield() }
        park.release()
        guard case .cancelled = await pass.value else {
            Issue.record("the pass kept what it found")
            return
        }
        try await clear.value
        #expect(!park.timedOut && bench.told.isEmpty)
        #expect(try bench.saved().entries.isEmpty)
    }

    // MARK: When it runs

    @MainActor
    private final class Harness {
        let container: ModelContainer
        let bench = MilestoneBench(now: M.noon(5))
        let center: FakeMilestoneNotificationCenter
        let backend = FakeWalkBackend()
        let recorder: WalkRecorder
        let engine: MilestoneEngine
        let matcher: BlockMatchingActor
        let motion: FakeMotionProvider
        let defaults: UserDefaults
        var time = M.noon(6)
        var isInBackground = true
        var holds = 0
        var pass: MilestoneBackgroundPass!

        init(
            _ access: MilestoneNotificationAccess = .allowed, activity: VehicleActivity = .unavailable
        ) async throws {
            container = try makeInMemoryModelContainer()
            center = FakeMilestoneNotificationCenter(access)
            defaults = try #require(UserDefaults(suiteName: "MilestoneBackgroundPassTests.\(UUID().uuidString)"))
            engine = bench.engine()
            matcher = M.actor(container, engine)
            motion = FakeMotionProvider(authorization: .authorized, activity: activity)
            var clock: () -> Date = { M.noon(6) }
            recorder = WalkRecorder(
                modelContainer: container, userDefaults: defaults,
                access: { AuthorizationBox(.authorizedAlways).access }, backend: backend, now: { clock() }
            )
            let notifications = MilestoneNotifications(center: center, ledger: engine.ledger, userDefaults: defaults)
            pass = MilestoneBackgroundPass(
                matcher: matcher, recorder: recorder, notifications: notifications,
                motion: motion, userDefaults: defaults,
                now: { clock() }, isInBackground: { [unowned self] in isInBackground },
                holdProcess: { [unowned self] in
                    holds += 1
                    return { [unowned self] in holds -= 1 }
                }
            )
            clock = { [unowned self] in time }
            recorder.onPointsSavedForBackgroundPass = { [unowned self] in pass.fixSaved() }
            _ = await matcher.catchUp()
            bench.setNow(M.noon(6))
            try recorder.start()
        }

        /// One fix `x` metres along y = `y`, at `time`, and its pass if one started.
        func fix(_ x: Double, _ y: Double, speed: Double = 1.4) async {
            await save(x, y, speed: speed)
            await pass.running?.value
        }

        /// The fix alone; its pass may still run.
        func save(_ x: Double, _ y: Double, speed: Double = 1.4) async {
            let handled = recorder.handledUpdateCount
            let coordinate = F.coordinate(x: x, y: y).clLocationCoordinate
            backend.send([CLLocation(
                coordinate: coordinate, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, course: 0,
                speed: speed, timestamp: time
            )])
            while recorder.handledUpdateCount == handled { await Task.yield() }
        }

        /// A walk of the block along y = `y`, saved and not yet matched, that ended a second ago.
        func walk(_ y: Double) throws {
            let end = time.timeIntervalSince(F.baseDate) - 1
            try F.seed(F.walk(from: (0, y), to: (100, y), startTime: end - 100 / 1.4), in: container.mainContext)
        }
    }

    /// protects=one notification for everything a pass earned, sent from a saved fix in the background, with the
    /// process held for the pass and let go after; and not a second one for the same milestones; fails_when=each
    /// milestone notifies, or the hold is never released; no_claim=that iOS shows it, and that the hold is enough.
    @Test func aPassSendsOneNotification() async throws {
        let harness = try await Harness()
        try harness.walk(0)
        await harness.fix(100, 20)
        #expect(harness.center.posted.count == 1)
        let note = try #require(harness.center.posted.first)
        #expect(note.milestones == M.oneBlock)
        #expect(note.title == "Nine new milestones." && note.body == nil && !note.isPassive)
        #expect(harness.holds == 0)
        // On to the next block: a second pass, whose note has the new ones only.
        harness.time += 301
        await harness.fix(100, 60)
        #expect(harness.center.posted.count == 2)
        #expect(harness.center.posted.last?.milestones == ["coverage.1.1.25", "coverage.1.all.25"])
        // Off every street: a third pass that finds nothing sends nothing.
        harness.time += 301
        await harness.fix(250, 60)
        #expect(!MilestoneBackgroundPass.Schedule(userDefaults: harness.defaults).takeTurn(at: harness.time))
        #expect(harness.center.posted.count == 2)
    }

    /// protects=at most one pass in 5 minutes, across relaunches: a walk finished 299 s after a pass waits, and is
    /// announced at 300 s; fails_when=the floor is short, or lives in memory only; no_claim=a walk that ends inside
    /// the five minutes with no fix after it (it waits for the next fix or the next open).
    @Test func passesAreFiveMinutesApart() async throws {
        let harness = try await Harness()
        await harness.fix(0, -60)
        harness.time += 299
        try harness.walk(0)
        await harness.fix(100, 20)
        #expect(harness.center.posted.isEmpty)
        harness.time += 1
        await harness.fix(100, 60)
        #expect(harness.center.posted.count == 1)

        let schedule = MilestoneBackgroundPass.Schedule(userDefaults: harness.defaults)
        #expect(!schedule.takeTurn(at: harness.time.addingTimeInterval(299)))
        #expect(schedule.takeTurn(at: harness.time.addingTimeInterval(300)))
        #expect(schedule.takeTurn(at: harness.time.addingTimeInterval(-3_600)), "a clock set back holds it up")
    }

    /// protects=nothing runs in the foreground, or before notifications are allowed: no milestone is found and none
    /// is announced, and the fixes wait for the view model's pass; and the prompt is never raised from here;
    /// fails_when=a pass runs then, or asks; no_claim=the view model's passes.
    @Test(arguments: [
        (MilestoneNotificationAccess.allowed, false), (.denied, true), (.notAsked, true)
    ])
    func itRunsOnlyInTheBackgroundAndWhenAllowed(access: MilestoneNotificationAccess, background: Bool) async throws {
        let harness = try await Harness(access)
        harness.isInBackground = background
        try harness.walk(0)
        await harness.fix(100, 20)
        #expect(harness.center.posted.isEmpty && harness.center.requests == 0)
        #expect(try harness.bench.saved().entries.isEmpty)
        #expect(harness.holds == 0)
    }

    /// protects=DS10: a notification delivered while Motion & Fitness has the phone in a vehicle, or while its last
    /// fix is faster than 7 m/s, is passive; on foot or on a bike it is not; fails_when=either sign is missed, or a
    /// drive that has ended still counts; no_claim=what the phone's Motion & Fitness says at a red light.
    @Test func drivingMakesItPassive() async throws {
        let now = M.noon(6)
        func activity(_ kind: RideEvidence, until end: Date) -> VehicleActivity {
            let interval = DateInterval(start: now.addingTimeInterval(-1_200), end: end)
            return VehicleActivity(rides: [.init(interval: interval, kind: kind)], coverage: nil)
        }
        func isDriving(_ speed: Double?, _ activity: VehicleActivity) -> Bool {
            MilestoneBackgroundPass.isDriving(speed: speed, activity: activity, at: now)
        }
        #expect(isDriving(0, activity(.automotive, until: now)))
        #expect(isDriving(7.1, .unavailable))
        #expect(!isDriving(7, .unavailable) && !isDriving(-1, .unavailable) && !isDriving(nil, .unavailable))
        #expect(!isDriving(5, activity(.cycling, until: now)))
        #expect(!isDriving(1.4, activity(.automotive, until: now.addingTimeInterval(-60))))

        let harness = try await Harness()
        try harness.walk(0)
        await harness.fix(100, 20, speed: 13)
        #expect(harness.center.posted.map(\.isPassive) == [true])
    }

    /// protects=owner D3 up to the last step: Clear History while the pass, its milestones already written, asks
    /// Motion & Fitness whether the phone is driving: nothing is announced and none is left; fails_when=the generation
    /// is not checked again after the question; no_claim=a clear after iOS has the notification (it is removed then,
    /// `MilestoneNotificationTests`).
    @Test func clearHistoryDuringTheMotionQueryStopsTheNotification() async throws {
        let harness = try await Harness()
        let viewModel = try M.viewModel(harness.container, harness.engine, matcher: harness.matcher)
        try harness.walk(0)
        harness.motion.holdNext()
        await harness.save(100, 20)
        await harness.motion.waitUntilHeld()
        #expect(Set(try harness.bench.saved().entries.map(\.id)) == M.oneBlock)
        try await viewModel.clearHistory(at: harness.time)
        harness.motion.release()
        await harness.pass.running?.value
        #expect(harness.center.posted.isEmpty && harness.holds == 0)
        #expect(try harness.bench.saved().entries.isEmpty)
    }

    /// protects=a notification iOS refuses loses nothing: its milestones stay unseen, and the next open offers them on
    /// the map; fails_when=a failed post marks them, or stops the pass from ending; no_claim=why iOS would refuse.
    @Test func aRefusedNotificationLeavesTheMedal() async throws {
        let harness = try await Harness()
        harness.center.refuses = true
        try harness.walk(0)
        await harness.fix(100, 20)
        #expect(harness.center.posted.isEmpty && harness.holds == 0 && harness.pass.running == nil)
        let entries = try harness.bench.saved().entries
        #expect(Set(entries.map(\.id)) == M.oneBlock && entries.allSatisfy { !$0.seen && !$0.celebrated })
        let viewModel = try M.viewModel(harness.container, harness.engine, matcher: harness.matcher)
        await viewModel.refreshWalkedBlocks()
        #expect(viewModel.milestoneOffer.offer?.ids == M.oneBlock)
    }

    // MARK: A relaunched process

    /// protects=the path iOS takes mid-walk: over a store and ledger an earlier process left, the app delegate's set-up
    /// alone, with no scene and no view model, listens for taps, resumes recording, and on the next saved fix runs
    /// the pass and posts, naming the milestone, having loaded New York City's streets only; fails_when=any of it
    /// needs `streetsWalkedViewModel(...)`, or a second matcher finds it again; no_claim=iOS relaunching the app,
    /// or delivering what is posted (device).
    @Test func aRelaunchedProcessNotifiesWithoutAViewModel() async throws {
        let folder = URL.temporaryDirectory.appending(path: "relaunch-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try ModelContainer(
            for: Schema(StreetsWalkedSchema.models),
            configurations: ModelConfiguration(url: folder.appending(path: "walks.store"))
        )
        let defaults = try #require(UserDefaults(suiteName: "MilestoneBackgroundPassTests.\(UUID().uuidString)"))
        defaults.set(true, forKey: WalkRecorder.trackingEnabledDefaultsKey)
        // Milestones first ran two days ago, so today's are new whatever the time of day.
        let first = MilestoneRecord(firstRanAt: Date().addingTimeInterval(-2 * 86_400))
        try JSONEncoder().encode(first).write(to: folder.appending(path: "milestones.json"))
        let grid = try StreetGridLoader.shared.grid(for: 1)
        func walk(_ area: Area, endedAgo: TimeInterval) throws -> [WalkedPointSnapshot] {
            let block = try #require(UITestFixtures.fixtureBlocks(grid: grid, area: area, count: 1).first)
            let line = UITestFixtures.centerlineWalk(grid: grid, segment: block)
            let start = Date().addingTimeInterval(-endedAgo - (line.last?.1 ?? 0))
            return line.map { WalkedPointSnapshot(coordinate: $0.0, recordedAt: start.addingTimeInterval($0.1)) }
        }
        func launch(_ backend: FakeWalkBackend, _ center: FakeMilestoneNotificationCenter) -> AppDelegate {
            let delegate = AppDelegate()
            delegate.setUpStreetsWalked(
                container: container, backend: backend, access: { AuthorizationBox(.authorizedAlways).access },
                notificationCenter: center, userDefaults: defaults, isInBackground: { true }, isBackgroundLaunch: true
            )
            return delegate
        }
        try F.seed(try walk(.manhattan, endedAgo: 7_200), in: container.mainContext)
        let before = launch(FakeWalkBackend(), FakeMilestoneNotificationCenter())
        _ = await before.blockMatcher?.catchUp()

        let onFoot = try walk(.brooklyn, endedAgo: 20)
        try F.seed(onFoot, in: container.mainContext)
        let backend = FakeWalkBackend()
        let center = FakeMilestoneNotificationCenter()
        let relaunched = launch(backend, center)
        #expect(center.onTap != nil)
        #expect(relaunched.walkRecorder?.isRecording == true)
        let last = try #require(onFoot.last).coordinate
        backend.send([CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: last.latitude, longitude: last.longitude), altitude: 0,
            horizontalAccuracy: 5, verticalAccuracy: 5, course: 0, speed: 0, timestamp: Date()
        )])
        while relaunched.walkRecorder?.handledUpdateCount == 0 { await Task.yield() }
        await relaunched.milestoneBackgroundPass?.running?.value

        #expect(center.posted.map(\.title) == ["First block in Brooklyn."])
        #expect(center.posted.first?.milestones == ["first.counted.1.3"])
        #expect(await relaunched.blockMatcher?.areaMasks.keys.sorted() == [1])
    }
}
