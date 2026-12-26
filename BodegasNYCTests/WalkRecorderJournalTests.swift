//
//  WalkRecorderJournalTests.swift
//  BodegasNYCTests
//
//  What the recorder and the app delegate write in the journal (#317), and
//  that writing it changes nothing about recording. The backend is scripted
//  (`FakeWalkBackend`), the clock is moved by hand and the minute is `tick()`,
//  so nothing waits; the journal is the real one, over a folder of the test's
//  own, read back from disk.
//

import CoreLocation
import Foundation
import SwiftData
import Testing
import UIKit

@testable import BodegasNYC

/// The recorder's `now`, moved by the test.
@MainActor
final class MovableClock {
    var now = Date(timeIntervalSince1970: 1_900_000_000)
    func advance(_ seconds: TimeInterval) { now.addTimeInterval(seconds) }
}

/// The recorder's minute, ended by the test for every task waiting on it, with how often it was waited for.
actor ScriptedMinute {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var waits = 0

    func wait() async {
        waits += 1
        await withCheckedContinuation { waiting.append($0) }
    }

    func end() {
        let ended = waiting
        waiting = []
        for continuation in ended { continuation.resume() }
    }

    /// Returns once `count` waits have begun, or after 2 s, as `waitUntil`.
    nonisolated func waits(reach count: Int) async {
        for _ in 0 ..< 2_000 where await waits < count { try? await Task.sleep(for: .milliseconds(1)) }
    }
}

@Suite
@MainActor
struct WalkRecorderJournalTests {
    private typealias F = StreetFixtures

    @MainActor
    private struct Harness {
        let recorder: WalkRecorder
        let backend = FakeWalkBackend()
        let auth = AuthorizationBox(.authorizedAlways)
        let saves = SaveSwitch()
        let clock = MovableClock()
        let folder: JournalFolder
        let container: ModelContainer
        let defaults: UserDefaults

        init(
            hasJournal: Bool = true, intent: Bool = false,
            waitForTick: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(3_600)) }
        ) throws {
            folder = try JournalFolder()
            container = try makeInMemoryModelContainer()
            defaults = try #require(UserDefaults(suiteName: "WalkRecorderJournalTests.\(UUID().uuidString)"))
            defaults.set(intent, forKey: WalkRecorder.trackingEnabledDefaultsKey)
            recorder = WalkRecorder(
                modelContainer: container, userDefaults: defaults, access: { [auth] in auth.access }, backend: backend,
                now: { [clock] in clock.now }, saveContext: { [saves] in try saves.save($0) },
                journal: hasJournal ? RecorderJournal(folder: folder.url, run: 5) : nil, waitForTick: waitForTick
            )
        }

        func deliver(_ updates: [WalkUpdate]) async {
            let target = recorder.handledUpdateCount + updates.count
            for update in updates { backend.send(update) }
            await waitUntil { recorder.handledUpdateCount >= target }
        }

        func deliver(_ locations: [CLLocation]) async {
            await deliver(locations.map { WalkUpdate(location: $0) })
        }

        func fix(north meters: Double, accuracy: CLLocationAccuracy = 10, age: TimeInterval = 0) -> CLLocation {
            WalkFixes.fix(north: meters, accuracy: accuracy, at: clock.now.addingTimeInterval(-age))
        }

        /// Every line so far without its head ("start why=start"), the run checked.
        func events() async throws -> [String] {
            await recorder.journal?.settle()
            return try folder.lines().map { line in
                let parts = line.split(separator: " ", maxSplits: 2)
                #expect(parts.count == 3 && parts[1] == "run=5", "\(line)")
                return String(parts[2])
            }
        }

        /// Each saved point as latitude, longitude and time, south to north.
        func saved() throws -> [[Double]] {
            try container.mainContext
                .fetch(FetchDescriptor<WalkedPoint>(sortBy: [SortDescriptor(\.latitude)]))
                .map { [$0.latitude, $0.longitude, $0.recordedAt.timeIntervalSince1970] }
        }
    }

    /// AC 1's ten fixes: 3 to keep, 2 at 80 m, 1 of 45 s ago and 4 inside the spacing.
    private static func mixedMinute(_ harness: Harness) -> [CLLocation] {
        [
            harness.fix(north: 0), harness.fix(north: 20), harness.fix(north: 40),
            harness.fix(north: 80, accuracy: 80), harness.fix(north: 100, accuracy: 80),
            harness.fix(north: 120, age: 45),
            harness.fix(north: 41), harness.fix(north: 42), harness.fix(north: 43), harness.fix(north: 44)
        ]
    }

    // MARK: The minute

    /// protects=AC 1: the tick after a mixed minute writes exactly one `minute` line, whose counts say what became
    /// of each fix; fails_when=a fix is counted under the wrong reason, the line is missing or doubled, or the
    /// counts carry into the next minute; no_claim=the timer (`theMinuteRunsWhileRecording`).
    @Test func aTickWritesWhatBecameOfEachFix() async throws {
        let harness = try Harness()
        defer { harness.folder.remove() }
        try harness.recorder.start()
        await harness.deliver(Self.mixedMinute(harness))

        harness.clock.advance(60)
        harness.recorder.tick()
        await harness.deliver([WalkUpdate(location: nil)])
        harness.clock.advance(60)
        harness.recorder.tick()

        #expect(try await harness.events().filter { $0.hasPrefix("minute") } == [
            "minute secs=60 delivered=10 located=10 kept=3 inaccurate=2 stale=1 close=4 unsaved=0 fast=0 accMax=80 ageMax=45",
            "minute secs=60 delivered=1 located=0 kept=0 inaccurate=0 stale=0 close=0 unsaved=0 fast=0"
        ])
    }

    /// protects=AC 2: the same script saves the same points with a journal and without; fails_when=the journal's
    /// wiring drops, adds or moves a saved fix; no_claim=that these are the points `main` saves, which the unchanged
    /// `WalkRecorderTests` and `RecorderSpacingTests` show.
    @Test func theJournalChangesNoSavedFix() async throws {
        let with = try Harness()
        let without = try Harness(hasJournal: false)
        defer { with.folder.remove(); without.folder.remove() }
        for harness in [with, without] {
            try harness.recorder.start()
            await harness.deliver(Self.mixedMinute(harness))
            harness.clock.advance(60)
            harness.recorder.tick()
        }

        #expect(try with.saved().count == 3)
        #expect(try with.saved() == without.saved())
        #expect(!without.folder.exists)
    }

    /// protects=AC 3: a hundred handled fixes write nothing until the tick; fails_when=a delivery is written as it
    /// is handled; no_claim=the cost of counting.
    @Test func handlingAFixWritesNothing() async throws {
        let harness = try Harness()
        defer { harness.folder.remove() }
        try harness.recorder.start()
        await harness.deliver([WalkUpdate(location: nil)]) // the first `stationary`
        let before = try await harness.events()

        await harness.deliver((0 ..< 100).map { harness.fix(north: Double($0) * 7) })

        #expect(try await harness.events() == before)
        harness.clock.advance(60)
        harness.recorder.tick()
        #expect(try await harness.events().count == before.count + 1)
    }

    /// protects=eng E1: a tick that fires late because the process was suspended says how long it covers;
    /// fails_when=the line reads as one minute; no_claim=iOS suspending the process, for which moving the clock 754 s
    /// stands in.
    @Test func aTickAfterASuspensionSaysHowLongItWas() async throws {
        let harness = try Harness()
        defer { harness.folder.remove() }
        try harness.recorder.start()
        await harness.deliver([harness.fix(north: 0)])

        harness.clock.advance(754)
        harness.recorder.tick()

        #expect(try await harness.events().last?.hasPrefix("minute secs=754 delivered=1 ") == true)
    }

    /// protects=the minute's timer: it runs from the start of recording, ticks each time a minute ends, and stops
    /// with recording; fails_when=nothing ever calls `tick()` in the app, or a stopped recorder goes on writing;
    /// no_claim=that the app's minute is 60 s (the default argument, read in review).
    @Test func theMinuteRunsWhileRecording() async throws {
        let minute = ScriptedMinute()
        let harness = try Harness(waitForTick: { await minute.wait() })
        defer { harness.folder.remove() }
        #expect(harness.recorder.tickTask == nil)

        try harness.recorder.start()
        await minute.waits(reach: 1)
        for count in 2 ... 3 {
            await harness.deliver([WalkUpdate(location: nil)])
            await minute.end()
            await minute.waits(reach: count)
        }
        #expect(try await harness.events().filter { $0.hasPrefix("minute") }.count == 2)

        let ticking = try #require(harness.recorder.tickTask)
        harness.recorder.stop()
        await minute.end()
        #expect(ticking.isCancelled)
        if ticking.isCancelled { await ticking.value }
        #expect(harness.recorder.tickTask == nil)
        #expect(await minute.waits == 3)
        #expect(try await harness.events().last == "stop why=stop")
    }

    /// protects=a rebuild (stop then start) leaves one minute running: the first task is cancelled and each minute
    /// after is one `minute` line; fails_when=the old task goes on ticking beside the new one, so every minute has a
    /// second, empty line; no_claim=why Core Location asks for a rebuild (scripted).
    @Test func aRebuildLeavesOneMinuteRunning() async throws {
        let minute = ScriptedMinute()
        let harness = try Harness(waitForTick: { await minute.wait() })
        defer { harness.folder.remove() }
        try harness.recorder.start()
        await minute.waits(reach: 1)
        let first = try #require(harness.recorder.tickTask)
        await harness.deliver([WalkUpdate(location: nil, diagnostics: [.insufficientlyInUse])])

        harness.recorder.resync()
        #expect(harness.backend.starts == 2 && first.isCancelled)
        await minute.waits(reach: 2)
        for count in 3 ... 4 {
            await harness.deliver([WalkUpdate(location: nil)])
            await minute.end()
            await minute.waits(reach: count)
        }

        let afterRebuild = try #require(try await harness.events().split(separator: "start why=rebuild").last)
        #expect(afterRebuild.filter { $0.hasPrefix("minute") }.count == 2, "\(afterRebuild)")
        #expect(await minute.waits == 4)
        harness.recorder.stop()
        await minute.end()
    }

    // MARK: Events

    /// protects=AC 6 for the sessions: every start and stop is one line with its reason (Start, a launch, an
    /// activation, a rebuild; Stop, losing Always, a rebuild), and a stop writes the seconds counted so far first;
    /// fails_when=a path is silent, doubled or gives another's reason, or a stop loses its counts; no_claim=the
    /// real sessions.
    @Test func startsAndStopsSayWhy() async throws {
        let harness = try Harness(intent: true)
        defer { harness.folder.remove() }
        let recorder = harness.recorder
        recorder.resumeIfPreviouslyEnabled(isBackgroundLaunch: true)
        await harness.deliver([WalkUpdate(location: nil, diagnostics: [.insufficientlyInUse])])
        harness.clock.advance(9)
        recorder.resync() // rebuilds
        harness.auth.status = .authorizedWhenInUse
        recorder.resync()
        harness.auth.status = .authorizedAlways
        recorder.resync()
        recorder.stop()
        recorder.stop()
        try recorder.start()
        recorder.stop()
        recorder.enable()

        #expect(try await harness.events() == [
            "start why=launch", "stationary value=0", "diagnostics flags=insufficientlyInUse",
            "minute secs=9 delivered=1 located=0 kept=0 inaccurate=0 stale=0 close=0 unsaved=0 fast=0 partial=1",
            "stop why=rebuild", "start why=rebuild",
            "stop why=notAlways", "problem value=needsAlways",
            "start why=activation", "problem value=none",
            "stop why=stop", "start why=start", "stop why=stop", "start why=start"
        ])
    }

    /// protects=AC 6 for deliveries: a stationary change, a flag change, a problem and a stream that ended are one
    /// line each time they change, not each time they are delivered; fails_when=a repeat writes a line, or a change
    /// writes none; no_claim=what iOS delivers.
    @Test func changesAreWrittenOnce() async throws {
        let harness = try Harness()
        defer { harness.folder.remove() }
        try harness.recorder.start()
        let still = WalkUpdate(location: nil, isStationary: true, problem: .denied, diagnostics: [.locationUnavailable])
        await harness.deliver([still, still, WalkUpdate(location: harness.fix(north: 0))])
        harness.backend.endStream()
        await waitUntil { !harness.recorder.isLoopAlive }

        #expect(try await harness.events() == [
            "start why=start",
            "stationary value=1", "diagnostics flags=locationUnavailable", "problem value=denied",
            "stationary value=0", "diagnostics flags=none", "problem value=none",
            "streamEnded"
        ])
    }

    /// protects=AC 6 and eng E8 for saves: a save that throws is one line at once, with the error's type, and its
    /// fix counts as `unsaved`, so the minute still adds up; fails_when=the failure waits for the tick, or the fix
    /// is counted as kept or not at all; no_claim=what makes SwiftData fail (injected).
    @Test func aFailedSaveIsWrittenAtOnceAndCounted() async throws {
        let harness = try Harness()
        defer { harness.folder.remove() }
        try harness.recorder.start()
        harness.saves.failing = true
        await harness.deliver([harness.fix(north: 0)])
        let failures = try await harness.events().filter { $0.hasPrefix("saveFailed") }
        #expect(failures == ["saveFailed type=BodegasNYCTests.SaveSwitch.InjectedFailure code=1"])

        harness.saves.failing = false
        await harness.deliver([harness.fix(north: 20)])
        harness.clock.advance(60)
        harness.recorder.tick()
        let minute = try #require(try await harness.events().last)
        #expect(minute.contains(" located=2 kept=1 inaccurate=0 stale=0 close=0 unsaved=1 "), "\(minute)")
    }

    /// protects=eng O4: the stream's error is one `threw` line that counts no delivery and leaves the stationary
    /// and flag state alone, so the next real update writes no change; fails_when=the error is handled as an empty
    /// update (a delivery, `stationary value=0`, `flags=none`); no_claim=that `CLLocationUpdate.liveUpdates` throws,
    /// or the one line in `produceLiveUpdates` that forwards it (read in review; Core Location cannot be scripted).
    @Test func aThrownErrorIsNotADelivery() async throws {
        let harness = try Harness()
        defer { harness.folder.remove() }
        try harness.recorder.start()
        let still = WalkUpdate(location: nil, isStationary: true, problem: .denied, diagnostics: [.locationUnavailable])
        await harness.deliver([still])
        let before = try await harness.events()

        harness.backend.send(WalkUpdate(threw: URLError(.timedOut)))
        await harness.deliver([still])

        #expect(try await harness.events() == before + ["threw type=Foundation.URLError code=-1001"])
        #expect(harness.recorder.handledUpdateCount == 2)
        #expect(harness.recorder.topProblem == .denied)
        harness.clock.advance(60)
        harness.recorder.tick()
        #expect(try await harness.events().last?.hasPrefix("minute secs=60 delivered=2 located=0 ") == true)
    }

    /// protects=AC 7: after a drive's worth of events the folder holds neither coordinate, to 2 decimals or more,
    /// nor any number with decimals but the times' and versions' own; fails_when=a position reaches a line by any
    /// event driven here; no_claim=the events this script does not raise, whose payloads have no floating point
    /// (`RecorderJournal.Event`).
    @Test func noLineHoldsAPosition() async throws {
        let harness = try Harness()
        defer { harness.folder.remove() }
        try harness.recorder.start()
        await harness.deliver(Self.mixedMinute(harness))
        harness.saves.failing = true
        await harness.deliver([harness.fix(north: 300)])
        harness.backend.send(WalkUpdate(threw: URLError(.timedOut)))
        await harness.deliver([WalkUpdate(location: harness.fix(north: 330), isStationary: true, problem: .preciseOff)])
        harness.clock.advance(60)
        harness.recorder.tick()
        harness.recorder.appDid(.terminate)
        harness.recorder.stop()

        let text = try await harness.events().joined(separator: "\n")
        #expect(text.contains("minute ") && text.contains("saveFailed ") && text.contains("threw "))
        #expect(!text.contains("40.75") && !text.contains("73.99"))
        #expect(text.firstMatch(of: /\d\.\d/) == nil)
    }

    // MARK: Clear History

    /// protects=AC 9 and eng O1 through Clear History itself: the folder goes though a fix after the tap survives,
    /// and what was counted before is in no later line, neither its fixes nor its 400 m; fails_when=the journal
    /// outlives the history, or a minute under way writes the time before the clear; no_claim=the confirmation
    /// screen.
    @Test func clearHistoryTakesTheJournalAndTheCountsInMemory() async throws {
        let harness = try Harness()
        defer { harness.folder.remove() }
        let matcher = BlockMatchingActor(
            container: harness.container, activityProvider: FakeMotionProvider(), loadGrid: { _ in F.cornerGrid() }
        )
        let viewModel = StreetsWalkedViewModel(
            locationPermissionClient: LocationPermissionClient(), modelContainer: harness.container,
            recorder: harness.recorder, userDefaults: harness.defaults, motion: FakeMotionProvider(), matcher: matcher,
            announce: { _ in }
        )
        try harness.recorder.start()
        await harness.deliver([harness.fix(north: 0), harness.fix(north: 20, accuracy: 400)])
        harness.clock.advance(60)
        harness.recorder.tick()
        await harness.deliver([harness.fix(north: 40, accuracy: 400)])
        let tap = harness.clock.now
        harness.clock.advance(5)
        await harness.deliver([harness.fix(north: 60)])
        #expect(try await harness.events().isEmpty == false)

        try await viewModel.clearHistory(at: tap)
        #expect(!harness.folder.exists)
        #expect(try harness.saved().count == 1)

        harness.clock.advance(10)
        await harness.deliver([harness.fix(north: 80)])
        harness.clock.advance(20)
        harness.recorder.tick()
        #expect(try await harness.events() == [
            "minute secs=30 delivered=1 located=1 kept=1 inaccurate=0 stale=0 close=0 unsaved=0 fast=0 accMax=10 ageMax=0"
        ])
        while viewModel.isRefreshing { await Task.yield() }
    }

    /// When a match pass meets a Clear History that is waiting on the journal.
    enum PassDuringClear: CaseIterable {
        /// Under way before the clear, and free to go on once the fixes are deleted.
        case underWay
        /// Asked for once the fixes are deleted.
        case askedAfterTheDelete
        /// Asked for once the passes in flight were told to drop their work.
        case askedAfterTheInvalidation
    }

    /// protects=Clear History with a journal leaves nothing on the map: no fix, no saved block and no block shown,
    /// whether a pass was under way or was asked for (as opening Your Blocks does) in either half of the clear;
    /// fails_when=the main actor is let go between `matcher.invalidate()` and `matcher.clearCache()`, so a pass with
    /// the new generation queues ahead of the cache clear and shows the deleted blocks after it; no_claim=a slow
    /// disk, or every interleaving: a pass that finishes inside such a gap is wiped by the clear and hides it, so
    /// each case is run 10 times with nothing queued before the clear.
    @Test(arguments: PassDuringClear.allCases)
    func aPassDuringClearHistoryBringsNoBlockBack(_ pass: PassDuringClear) async throws {
        for round in 1 ... 10 { try await clearHistory(meeting: pass, round: round) }
    }

    private func clearHistory(meeting pass: PassDuringClear, round: Int) async throws {
        let harness = try Harness(intent: true)
        defer { harness.folder.remove() }
        let motion = FakeMotionProvider()
        let matcher = BlockMatchingActor(
            container: harness.container, activityProvider: motion, loadGrid: { _ in F.cornerGrid() }
        )
        let viewModel = StreetsWalkedViewModel(
            locationPermissionClient: LocationPermissionClient(), modelContainer: harness.container,
            recorder: harness.recorder, userDefaults: harness.defaults, motion: motion, matcher: matcher,
            announce: { _ in }
        )
        let context = harness.container.mainContext
        func fixes() throws -> Int { try context.fetchCount(FetchDescriptor<WalkedPoint>()) }
        try F.seed(F.walk(from: (0, 12), to: (100, 12)), in: context)
        if pass == .underWay {
            motion.holdNext()
            viewModel.scheduleRefresh()
            await motion.waitUntilHeld()
        } else {
            await viewModel.refreshWalkedBlocks()
            #expect(viewModel.walkedBlockIDs == [100])
        }
        harness.recorder.note(.memoryWarning)

        let generation = matcher.generation
        let clear = Task { try await viewModel.clearHistory(at: F.baseDate.addingTimeInterval(86_400)) }
        if pass == .askedAfterTheInvalidation {
            while matcher.generation == generation { await Task.yield() }
        } else {
            while try fixes() > 0 { await Task.yield() }
        }
        if pass == .underWay { motion.release() } else { viewModel.scheduleRefresh(evenWithoutHistory: true) }
        try await clear.value
        while viewModel.isRefreshing { await Task.yield() }

        #expect(try fixes() == 0, "round \(round)")
        #expect(try context.fetchCount(FetchDescriptor<RegionBlock>()) == 0, "round \(round)")
        #expect(viewModel.walkedBlockIDs.isEmpty && viewModel.walkedRuns.isEmpty, "round \(round)")
        #expect(!harness.folder.exists, "round \(round)")
    }

    // MARK: Failure

    /// protects=AC 10: with a file where the folder should be, fixes save as before and no error is reported;
    /// fails_when=a journal failure reaches `onSaveError` (telemetry) or the recorder's problems, or stops the
    /// saving; no_claim=a full disk, which would fail the store too.
    @Test func recordingGoesOnWhenTheJournalCannotWrite() async throws {
        let harness = try Harness()
        defer { harness.folder.remove() }
        try Data().write(to: harness.folder.parent.appending(path: RecorderJournal.folderName))
        var reported = 0
        harness.recorder.onSaveError = { _ in reported += 1 }
        try harness.recorder.start()

        await harness.deliver(Self.mixedMinute(harness))
        harness.recorder.tick()
        await harness.recorder.journal?.settle()
        harness.recorder.stop()

        #expect(try harness.saved().count == 3)
        #expect(reported == 0 && harness.recorder.problems.isEmpty)
    }

    // MARK: The app

    private func launch(
        _ container: ModelContainer, defaults: UserDefaults, notifications: NotificationCenter = NotificationCenter(),
        isBackgroundLaunch: Bool
    ) -> AppDelegate {
        let delegate = AppDelegate()
        delegate.setUpStreetsWalked(
            container: container, backend: FakeWalkBackend(), access: { AuthorizationBox(.authorizedAlways).access },
            notificationCenter: FakeMilestoneNotificationCenter(), userDefaults: defaults,
            appNotifications: notifications, isBackgroundLaunch: isBackgroundLaunch
        )
        return delegate
    }

    /// protects=AC 5 and the app's own events: `launch` is a process's first line, before the recorder's start, with
    /// a run one above the last process's; activation, the background, a memory
    /// warning and termination follow, the last seconds counted going before the background and the end; and the
    /// folder is beside the store; fails_when=the recorder's line comes first, the run stands still, or an event has
    /// no observer; no_claim=iOS posting these or leaving time to write them; two app delegates stand in for two
    /// processes.
    @Test func eachProcessOpensWithItsLaunch() async throws {
        let folder = try JournalFolder()
        defer { folder.remove() }
        let container = try ModelContainer(
            for: Schema(StreetsWalkedSchema.models),
            configurations: ModelConfiguration(url: folder.parent.appending(path: "walks.store"))
        )
        let defaults = try #require(UserDefaults(suiteName: "WalkRecorderJournalTests.\(UUID().uuidString)"))
        defaults.set(true, forKey: WalkRecorder.trackingEnabledDefaultsKey)
        let notifications = NotificationCenter()

        let first = launch(container, defaults: defaults, notifications: notifications, isBackgroundLaunch: true)
        let recorder = try #require(first.walkRecorder)
        recorder.tally.count(nil, outcome: nil, now: Date())
        for name in [
            UIApplication.didBecomeActiveNotification, UIApplication.didReceiveMemoryWarningNotification,
            UIApplication.didEnterBackgroundNotification
        ] { notifications.post(name: name, object: nil) }
        first.applicationWillTerminate(UIApplication.shared)
        await recorder.journal?.settle()
        let second = launch(container, defaults: defaults, isBackgroundLaunch: false)
        await second.walkRecorder?.journal?.settle()

        let system = ProcessInfo.processInfo.operatingSystemVersion
        let versions = "build=\(Bundle.main.appVersion.build) os=\(system.majorVersion).\(system.minorVersion)"
        let lines = try folder.lines().map { $0.split(separator: " ").dropFirst().joined(separator: " ") }
        #expect(lines.map { $0.hasPrefix("run=1 minute ") ? "run=1 minute" : $0 } == [
            "run=1 launch enabled=1 \(versions)", "run=1 start why=launch",
            "run=1 scene value=active", "run=1 memoryWarning",
            "run=1 minute", "run=1 scene value=background", "run=1 terminate",
            "run=2 launch enabled=1 \(versions)", "run=2 start why=launch"
        ])
        withExtendedLifetime((first, second)) {}
    }

    /// protects=someone who never turned recording on has no log: a process with the intent off, told of its launch,
    /// scenes, a memory warning and its end, makes no folder, and its run still counts; turning recording on
    /// mid-process then writes `launch` first and `start` next, once; fails_when=any of those events is written with
    /// the intent off, or a journal opens without saying which process it is; no_claim=iOS posting these.
    @Test func nothingIsWrittenUntilRecordingIsTurnedOn() async throws {
        let folder = try JournalFolder()
        defer { folder.remove() }
        let container = try ModelContainer(
            for: Schema(StreetsWalkedSchema.models),
            configurations: ModelConfiguration(url: folder.parent.appending(path: "walks.store"))
        )
        let defaults = try #require(UserDefaults(suiteName: "WalkRecorderJournalTests.\(UUID().uuidString)"))
        let notifications = NotificationCenter()
        let delegate = launch(container, defaults: defaults, notifications: notifications, isBackgroundLaunch: false)
        let recorder = try #require(delegate.walkRecorder)

        for name in [
            UIApplication.didBecomeActiveNotification, UIApplication.didReceiveMemoryWarningNotification,
            UIApplication.didEnterBackgroundNotification
        ] { notifications.post(name: name, object: nil) }
        delegate.applicationWillTerminate(UIApplication.shared)
        await recorder.journal?.settle()
        #expect(recorder.journal != nil && !folder.exists)
        #expect(defaults.integer(forKey: RecorderJournal.runDefaultsKey) == 1)

        try recorder.start()
        recorder.stop()
        try recorder.start()
        await recorder.journal?.settle()
        let events = try folder.lines().map { $0.split(separator: " ").dropFirst(2).joined(separator: " ") }
        #expect(events.first?.hasPrefix("launch enabled=1 build=") == true)
        #expect(events.dropFirst() == ["start why=start", "stop why=stop", "start why=start"])
        withExtendedLifetime(delegate) {}
    }

    /// protects=turning recording on without Always opens the journal with `launch` and the problem, and turning it
    /// off, paused or recording, ends it: `stop` (after the seconds counted) is the last line, whatever the app does
    /// next; fails_when=the pause is silent, the stop or its counts are lost, or a scene change, a warning or the
    /// problem clearing is written after it; no_claim=the Settings round trip.
    @Test func nothingIsWrittenAfterRecordingIsTurnedOff() async throws {
        let harness = try Harness()
        defer { harness.folder.remove() }
        let recorder = harness.recorder
        recorder.appDidLaunch(.init(build: 11, osMajor: 26, osMinor: 5))
        harness.auth.status = .authorizedWhenInUse
        recorder.enable()
        recorder.stop()
        let paused = ["launch enabled=1 build=11 os=26.5", "problem value=needsAlways", "stop why=stop"]
        #expect(try await harness.events() == paused)

        harness.auth.status = .authorizedAlways
        recorder.enable()
        await harness.deliver([WalkUpdate(location: nil, problem: .denied)])
        harness.clock.advance(9)
        recorder.stop()
        for event in [RecorderJournal.Event.scene(.active), .memoryWarning, .scene(.background), .terminate] {
            recorder.appDid(event)
        }
        recorder.tick()
        recorder.stop()
        #expect(try await harness.events() == paused + [
            "start why=start", "stationary value=0", "problem value=denied",
            "minute secs=9 delivered=1 located=0 kept=0 inaccurate=0 stale=0 close=0 unsaved=0 fast=0 partial=1",
            "stop why=stop"
        ])
    }

    /// protects=AC 11: a store in memory gets no journal: none on the recorder, no run counted, no folder in the
    /// temporary directory; fails_when=UI-test fixtures or previews write one; no_claim=the test host's own journal
    /// in Application Support, which this process's real launch writes.
    @Test func aStoreInMemoryHasNoJournal() throws {
        func journalFolders() -> Set<String> {
            let all = FileManager.default.enumerator(at: .temporaryDirectory, includingPropertiesForKeys: nil)
            return Set((all?.compactMap { $0 as? URL } ?? [])
                .filter { $0.lastPathComponent == RecorderJournal.folderName }.map(\.path))
        }
        let before = journalFolders()
        let defaults = try #require(UserDefaults(suiteName: "WalkRecorderJournalTests.\(UUID().uuidString)"))
        defaults.set(true, forKey: WalkRecorder.trackingEnabledDefaultsKey)

        let delegate = launch(try makeInMemoryModelContainer(), defaults: defaults, isBackgroundLaunch: false)

        #expect(delegate.walkRecorder?.isRecording == true)
        #expect(delegate.walkRecorder?.journal == nil)
        #expect(defaults.object(forKey: RecorderJournal.runDefaultsKey) == nil)
        #expect(journalFolders() == before)
    }
}
