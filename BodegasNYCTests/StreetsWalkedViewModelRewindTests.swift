//
//  StreetsWalkedViewModelRewindTests.swift
//  BodegasNYCTests
//
//  Rewind's view model (#220 PR 1): availability, open on today, the
//  telemetry event, latest-wins day changes, today's base/new split (design
//  DS1), close, Clear History (eng E3), a new history version and the 4 a.m.
//  rollover, and no camera anywhere in the API (eng E5). The real view model
//  over an in-memory store and the fixture corner grid; Rewind's clock is
//  pinned through `rewind.clock`.
//

import CoreLocation
import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

/// Holds each layer request until the test releases it, so two requests
/// can be resolved out of order.
@MainActor
final class RewindLayerGate {
    private var waiting: [WalkedDayKey: CheckedContinuation<Void, Never>] = [:]
    private var watchers: [WalkedDayKey: CheckedContinuation<Void, Never>] = [:]
    private(set) var requested: [WalkedDayKey] = []

    func isWaiting(_ day: WalkedDayKey) -> Bool { waiting[day] != nil }

    func load(_ day: WalkedDayKey) async -> WalkRewindLayer {
        requested.append(day)
        await withCheckedContinuation { continuation in
            waiting[day] = continuation
            watchers.removeValue(forKey: day)?.resume()
        }
        return .empty(day)
    }

    /// Returns once `day`'s request is parked at the gate, without polling.
    func parked(_ day: WalkedDayKey) async {
        guard !isWaiting(day) else { return }
        await withCheckedContinuation { watchers[day] = $0 }
    }

    func release(_ day: WalkedDayKey) {
        waiting.removeValue(forKey: day)?.resume()
    }
}

@Suite
@MainActor
struct StreetsWalkedViewModelRewindTests {
    private typealias F = StreetFixtures
    private typealias K = WalkedDayKeyTests

    private static let monday = WalkedDayKey(value: 20270118)
    private static let tuesday = WalkedDayKey(value: 20270119)
    private static let thursday = WalkedDayKey(value: 20270121)
    private static let friday = WalkedDayKey(value: 20270122)

    /// Monday: blocks 100 and 201. Tuesday: 100 again and 300 (new).
    /// Thursday: 400 (as `WalkedDayStoreTests`).
    private static let mondayWalks =
        K.walk((0, 12), (100, 12), at: K.newYork(2027, 1, 18, 12))
        + K.walk((88, 12), (88, 80), at: K.newYork(2027, 1, 18, 12, 30))

    private static let history = mondayWalks
        + K.walk((0, 12), (100, 12), at: K.newYork(2027, 1, 19, 12))
        + K.walk((0, 68), (100, 68), at: K.newYork(2027, 1, 19, 12, 30))
        + K.walk((100, 12), (200, 12), at: K.newYork(2027, 1, 21, 12))

    private struct Harness {
        let viewModel: StreetsWalkedViewModel
        let container: ModelContainer
        let sink: RecordingSink
    }

    /// The view model with `history` seeded and counted, Rewind's clock at
    /// `now` (Friday noon by default).
    private func makeHarness(
        now: Date = K.newYork(2027, 1, 22, 12),
        fixes: [WalkedPointSnapshot] = history
    ) async throws -> Harness {
        let container = try makeInMemoryModelContainer()
        let defaults = try #require(UserDefaults(suiteName: "RewindTests.\(UUID().uuidString)"))
        let motion = FakeMotionProvider()
        let sink = RecordingSink()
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
            matcher: BlockMatchingActor(
                container: container,
                activityProvider: motion,
                loadGrid: { _ in F.cornerGrid() },
                onGridLoadFailure: { _ in }
            ),
            firstCountRetryDelay: .zero,
            telemetry: Telemetry(sinks: [sink], userDefaults: defaults)
        )
        viewModel.rewind.clock = { now }
        if !fixes.isEmpty {
            try F.seed(fixes, in: container.mainContext)
            await viewModel.refreshWalkedBlocks()
        }
        return Harness(viewModel: viewModel, container: container, sink: sink)
    }

    private static func runs(_ ids: Set<UInt32>) -> [WalkedRun] {
        WalkedOverlay.runs(walkedIDs: ids, grid: F.cornerGrid())
    }

    private func settle(_ viewModel: StreetsWalkedViewModel) async {
        while viewModel.isRefreshing { await Task.yield() }
        await viewModel.waitForRewindLayer()
    }

    /// protects=eng E3 and DS4.9: Rewind is available once a history with
    /// a walked day before today has been read (after the first pass, with
    /// no sheet open), and not without history; opening without it does
    /// nothing and sends nothing; fails_when=the button would show with no
    /// history, or never shows until Your Walks opens; no_claim=the button
    /// itself (PR 2).
    @Test func availableOnlyWithAnEarlierWalkedDay() async throws {
        let empty = try await makeHarness(fixes: [])
        #expect(!empty.viewModel.isRewindAvailable)
        empty.viewModel.openRewind()
        #expect(!empty.viewModel.isRewindOpen && empty.sink.events.isEmpty)

        let walked = try await makeHarness()
        #expect(!walked.viewModel.isYourWalksOpen)
        #expect(walked.viewModel.walksHistory?.walkedDays.map(\.day) == [Self.monday, Self.tuesday, Self.thursday])
        #expect(walked.viewModel.isRewindAvailable)

        // Monday's walks only, on Monday evening: the first day is today.
        let onlyToday = try await makeHarness(now: K.newYork(2027, 1, 18, 20), fixes: Self.mondayWalks)
        #expect(onlyToday.viewModel.walksHistory?.days.map(\.day) == [Self.monday])
        #expect(!onlyToday.viewModel.isRewindAvailable)
        onlyToday.viewModel.openRewind()
        #expect(!onlyToday.viewModel.isRewindOpen)
    }

    /// protects=opening selects today, draws exactly the live layer on a
    /// today without new blocks (same runs), counts the live total, and
    /// sends `rewind_opened` once per open (eng D3); fails_when=it opens on
    /// another day, today draws anything but the live set, or a second tap
    /// while open sends a second event; no_claim=the event reaching PostHog.
    @Test func opensOnTodayWithTheLiveLayer() async throws {
        let harness = try await makeHarness()
        let viewModel = harness.viewModel
        viewModel.openRewind()
        viewModel.openRewind()
        await settle(viewModel)
        #expect(viewModel.isRewindOpen)
        #expect(viewModel.rewindSelection == Self.friday)
        #expect(viewModel.rewindRange?.first == Self.monday && viewModel.rewindRange?.last == Self.friday)
        #expect(harness.sink.events == [.rewindOpened])
        let layer = try #require(viewModel.rewindLayer)
        #expect(layer.base == viewModel.walkedRunIndex && layer.new.isEmpty && !layer.base.runs.isEmpty)
        #expect(viewModel.rewindCard?.dateLine == "Today, Jan 22")
        #expect(viewModel.rewindCard?.countLine == "4 blocks")

        viewModel.closeRewind()
        viewModel.openRewind()
        #expect(harness.sink.events == [.rewindOpened, .rewindOpened])
    }

    /// protects=a past day's layer comes from the matcher, off the main
    /// actor: the base is the blocks walked before it and `new` its own new
    /// blocks; the card follows; closing restores the closed state (no
    /// selection, layer or card); fails_when=the base includes the day's
    /// new blocks, a later day leaks in, or close leaves state behind;
    /// no_claim=the map's switch back to the live layer (PR 2).
    @Test func pastDayDrawsBaseAndNewAndCloseRestores() async throws {
        let viewModel = try await makeHarness().viewModel
        viewModel.openRewind()
        viewModel.selectRewindDay(Self.tuesday)
        #expect(viewModel.rewindCard?.dateLine == "Tue, Jan 19") // the text moves at once
        await settle(viewModel)
        let layer = try #require(viewModel.rewindLayer)
        #expect(layer.day == Self.tuesday)
        #expect(layer.base.runs == Self.runs([100, 201]))
        #expect(layer.new == Self.runs([300]))
        #expect(viewModel.rewindCard?.countLine == "3 blocks \u{00B7} 1 new")

        viewModel.selectRewindDay(WalkedDayKey(value: 20260101)) // clamps to the first day
        #expect(viewModel.rewindSelection == Self.monday)

        viewModel.closeRewind()
        #expect(!viewModel.isRewindOpen)
        #expect(viewModel.rewindSelection == nil && viewModel.rewindLayer == nil && viewModel.rewindCard == nil)
        viewModel.selectRewindDay(Self.tuesday) // ignored while closed
        #expect(viewModel.rewindSelection == nil)
    }

    /// protects=design DS1 on today: when today has new blocks, the drawn
    /// set is still the live set, with today's new blocks split out of the
    /// base; fails_when=the base draws today's new blocks, or the two
    /// together differ from the live layer; no_claim=the stroke (PR 2).
    @Test func todaySplitsItsNewBlocksOutOfTheLiveSet() async throws {
        let viewModel = try await makeHarness(now: K.newYork(2027, 1, 21, 20)).viewModel
        viewModel.openRewind()
        await settle(viewModel)
        #expect(viewModel.rewindSelection == Self.thursday)
        let layer = try #require(viewModel.rewindLayer)
        #expect(viewModel.walkedBlockIDs == [100, 201, 300, 400])
        #expect(layer.base.runs == Self.runs([100, 201, 300]))
        #expect(layer.new == Self.runs([400]))
    }

    /// protects=latest wins (spec AC 7): two day requests resolved out of
    /// order leave the later day's layer; fails_when=the older result
    /// overwrites the newer one; no_claim=the matcher's own ordering (its
    /// queue is FIFO; the gate stands in for a slow request).
    @Test func latestDayWinsWhenResultsArriveOutOfOrder() async throws {
        let viewModel = try await makeHarness().viewModel
        let gate = RewindLayerGate()
        viewModel.rewind.loadLayer = { day, _ in await gate.load(day) }
        viewModel.openRewind()
        viewModel.selectRewindDay(Self.monday)
        let mondayRequest = try #require(viewModel.rewind.pending)
        await gate.parked(Self.monday)
        viewModel.selectRewindDay(Self.tuesday)
        let tuesdayRequest = try #require(viewModel.rewind.pending)
        await gate.parked(Self.tuesday)
        #expect(gate.requested == [Self.monday, Self.tuesday])

        gate.release(Self.tuesday)
        await tuesdayRequest.value
        #expect(viewModel.rewindLayer?.day == Self.tuesday)
        // The stale request resolves last; once its task has finished, the
        // later day's layer still stands.
        gate.release(Self.monday)
        await mondayRequest.value
        #expect(viewModel.rewindLayer?.day == Self.tuesday)
        #expect(viewModel.rewindSelection == Self.tuesday)
    }

    /// protects=close drops a layer request in flight: when it completes
    /// after the close, Rewind stays closed with no layer (stored or
    /// shown); fails_when=the late result lands in the closed state or
    /// reopens anything; no_claim=the matcher's own work being cancelled
    /// (it finishes; only its result is dropped).
    @Test func closeDropsALayerRequestInFlight() async throws {
        let viewModel = try await makeHarness().viewModel
        let gate = RewindLayerGate()
        viewModel.rewind.loadLayer = { day, _ in await gate.load(day) }
        viewModel.openRewind()
        viewModel.selectRewindDay(Self.monday)
        let request = try #require(viewModel.rewind.pending)
        await gate.parked(Self.monday)

        viewModel.closeRewind()
        gate.release(Self.monday)
        await request.value
        #expect(!viewModel.isRewindOpen)
        #expect(viewModel.rewindLayer == nil && viewModel.rewind.layer == nil)
        #expect(viewModel.rewindSelection == nil && viewModel.rewindCard == nil)
    }

    /// protects=the availability read (neither Your Walks nor Rewind open)
    /// runs at most once per launch: after it fails, later passes do not
    /// read the history again, and the failure does not mark Your Walks'
    /// history as failed; fails_when=every pass re-reads a failing history
    /// for people who never open Rewind, or Your Walks opens on a failure
    /// it never read itself; no_claim=why a real read fails (store tests;
    /// the seam returns `.failed`).
    @Test func aFailedAvailabilityReadIsNotRetried() async throws {
        let harness = try await makeHarness(fixes: [])
        let viewModel = harness.viewModel
        var reads = 0
        viewModel.rewind.readHistory = {
            reads += 1
            return .failed
        }
        try F.seed(Self.history, in: harness.container.mainContext)
        await viewModel.refreshWalkedBlocks()
        #expect(reads == 1)
        await viewModel.refreshWalkedBlocks()
        await viewModel.refreshWalkedBlocks()
        #expect(reads == 1)
        #expect(viewModel.walksHistory == nil && !viewModel.walksHistoryFailed)
        #expect(!viewModel.isRewindAvailable)
    }

    /// protects=after a failed availability read, Your Walks' own read on
    /// open (through the matcher) makes Rewind available; fails_when=the
    /// failed background read leaves Rewind unavailable for the launch;
    /// no_claim=the button appearing (PR 2).
    @Test func aLaterYourWalksReadMakesRewindAvailable() async throws {
        let harness = try await makeHarness(fixes: [])
        let viewModel = harness.viewModel
        var reads = 0
        viewModel.rewind.readHistory = {
            reads += 1
            return .failed
        }
        try F.seed(Self.history, in: harness.container.mainContext)
        await viewModel.refreshWalkedBlocks()
        #expect(reads == 1 && !viewModel.isRewindAvailable)

        viewModel.yourWalksDidOpen()
        while viewModel.isRefreshing { await Task.yield() }
        #expect(reads == 1) // Your Walks reads through the matcher itself
        #expect(viewModel.walksHistory?.walkedDays.map(\.day) == [Self.monday, Self.tuesday, Self.thursday])
        #expect(viewModel.isRewindAvailable)
    }

    /// protects=eng E3: Clear History closes Rewind, and with no history
    /// left it is no longer available; fails_when=Rewind stays open over
    /// cleared history, or the button survives the clear;
    /// no_claim=fixes recorded after the confirm tap (Clear's own tests).
    @Test func clearHistoryClosesRewind() async throws {
        let viewModel = try await makeHarness().viewModel
        viewModel.openRewind()
        viewModel.selectRewindDay(Self.tuesday)
        try await viewModel.clearHistory(at: K.newYork(2027, 1, 23, 12))
        #expect(!viewModel.isRewindOpen && viewModel.rewindLayer == nil)
        #expect(!viewModel.isRewindAvailable)
        #expect(viewModel.walksHistory?.days.isEmpty == true)
    }

    /// protects=spec rule 15 at the 4 a.m. rollover: today selected at 3:59
    /// a.m. follows to the new today once the next history read sees the
    /// new walk day, even with no new history version; fails_when=the
    /// selection stays on yesterday or the range keeps the old end;
    /// no_claim=a rollover with no pass at all (the next pass applies it).
    @Test func todayFollowsTheRollover() async throws {
        var now = K.newYork(2027, 1, 22, 3, 59)
        let viewModel = try await makeHarness(now: now).viewModel
        viewModel.rewind.clock = { now }
        viewModel.openRewind()
        await settle(viewModel)
        #expect(viewModel.rewindSelection == Self.thursday)

        now = K.newYork(2027, 1, 22, 4, 1)
        await viewModel.refreshWalkedBlocks()
        await settle(viewModel)
        #expect(viewModel.rewindSelection == Self.friday)
        #expect(viewModel.rewindRange?.last == Self.friday)
        #expect(viewModel.rewindLayer?.day == Self.friday)
    }

    /// protects=spec rule 15: a new history version while open rebuilds the
    /// range and the selected day's layer, and a past selection stays on
    /// its day; fails_when=the selection jumps to today, or the layer keeps
    /// the old version's blocks; no_claim=the pass itself (matcher tests).
    @Test func aNewVersionRebuildsAndKeepsAPastDay() async throws {
        let harness = try await makeHarness()
        let viewModel = harness.viewModel
        viewModel.openRewind()
        viewModel.selectRewindDay(Self.tuesday)
        await settle(viewModel)
        let before = try #require(viewModel.rewindRange?.version)

        // Friday morning: block 201 again, a repeat, so a new history
        // version with no new block before Friday.
        try F.seed(K.walk((88, 12), (88, 80), at: K.newYork(2027, 1, 22, 9)), in: harness.container.mainContext)
        await viewModel.refreshWalkedBlocks()
        await settle(viewModel)
        #expect(try #require(viewModel.rewindRange?.version) > before)
        #expect(viewModel.rewindSelection == Self.tuesday)
        #expect(viewModel.rewindLayer?.day == Self.tuesday)
        #expect(viewModel.rewindLayer?.new == Self.runs([300]))
    }

    /// protects=eng E5: the Rewind API takes and returns no camera value of
    /// any kind, and its state holds none; fails_when=a camera, region or
    /// position parameter or stored value appears; no_claim=the map view
    /// never writing its camera (PR 2's UI test and review).
    @Test func theAPICarriesNoCamera() async throws {
        let viewModel = try await makeHarness(fixes: []).viewModel
        // Compile-time: the whole API is days in, nothing out.
        let open: @MainActor () -> Void = viewModel.openRewind
        let close: @MainActor () -> Void = viewModel.closeRewind
        let select: @MainActor (WalkedDayKey) -> Void = viewModel.selectRewindDay
        let outputs: (WalkedDayKey?, WalkRewind?, WalkRewindLayer?, WalkRewindCard?) = (
            viewModel.rewindSelection, viewModel.rewindRange, viewModel.rewindLayer, viewModel.rewindCard
        )
        _ = (open, close, select, outputs)
        let banned = ["camera", "region", "position", "bounds", "span", "heading", "pitch"]
        for child in Mirror(reflecting: RewindState()).children {
            let text = "\(child.label ?? "") \(type(of: child.value))".lowercased()
            #expect(!banned.contains { text.contains($0) }, "\(text)")
        }
        for child in Mirror(reflecting: WalkRewindLayer.empty(Self.friday)).children {
            let text = "\(child.label ?? "") \(type(of: child.value))".lowercased()
            #expect(!banned.contains { text.contains($0) }, "\(text)")
        }
    }
}
