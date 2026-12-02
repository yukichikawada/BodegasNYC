//
//  WalkRecapSessionTests.swift
//  BodegasNYCTests
//
//  The Recap tab's picture (#221 eng E5, E6, design DS5): one frozen
//  request, late results dropped, a failed or slow snapshot, Retry, the
//  pins redrawn over the kept snapshot on a sign-in, and the pins' 5 s cap.
//  Stubbed layers, snapshotter and bodega fetch; no views.
//

import Foundation
import MapKit
import Testing

@testable import BodegasNYC

/// Holds a month's layers until the test releases them.
@MainActor
private final class LayersGate {
    private var waiting: [RecapMonth: CheckedContinuation<Void, Never>] = [:]
    private var watchers: [RecapMonth: CheckedContinuation<Void, Never>] = [:]

    func load(_ month: WalkRecapMonth, _ history: WalkedHistory) async -> WalkRecapLayers? {
        await withCheckedContinuation { continuation in
            waiting[month.month] = continuation
            watchers.removeValue(forKey: month.month)?.resume()
        }
        return WalkRecapLayers.make(month: month, prefix: WalkRewindPrefix(history: history), grid: StreetFixtures.cornerGrid())
    }

    func parked(_ month: RecapMonth) async {
        guard waiting[month] == nil else { return }
        await withCheckedContinuation { watchers[month] = $0 }
    }

    func release(_ month: RecapMonth) {
        waiting.removeValue(forKey: month)?.resume()
    }
}

/// Fails the first `failures` snapshots, then draws the flat stand-in.
@MainActor
private final class FlakySnapshotter: WalkMapSnapshotting {
    struct Failure: Error {}
    private(set) var calls = 0
    let failures: Int

    init(failures: Int) {
        self.failures = failures
    }

    func snapshot(region: MKCoordinateRegion, size: CGSize) async throws -> WalkMapSnapshot {
        calls += 1
        if calls <= failures { throw Failure() }
        return try await UITestFixtures.FlatWalkSnapshotter().snapshot(region: region, size: size)
    }
}

/// Answers after `delay` whatever the cancellation.
private struct SlowSnapshotter: WalkMapSnapshotting {
    var delay: Duration = .seconds(3)

    func snapshot(region: MKCoordinateRegion, size: CGSize) async throws -> WalkMapSnapshot {
        let start = ContinuousClock.now
        while ContinuousClock.now - start < delay {
            try? await Task.sleep(for: .milliseconds(20))
        }
        return try await UITestFixtures.FlatWalkSnapshotter().snapshot(region: region, size: size)
    }
}

@Suite
@MainActor
struct WalkRecapSessionTests {
    private typealias R = WalkRecapTests

    private static let history = R.history()
    private static let october = WalkRecapMonth(month: R.october, history: history, today: R.nov5)
    private static let november = WalkRecapMonth(month: R.november, history: history, today: R.nov5)

    private static func layers(_ month: WalkRecapMonth, _ history: WalkedHistory) -> WalkRecapLayers? {
        WalkRecapLayers.make(month: month, prefix: WalkRewindPrefix(history: history), grid: StreetFixtures.cornerGrid())
    }

    private static func request(_ month: WalkRecapMonth, user: UUID? = nil) -> WalkRecapRequest {
        WalkRecapRequest(month: month, historyVersion: history.version, userID: user)
    }

    private static func source(user: UUID?, rows: [Bodega], delay: Duration = .zero) -> RecapBodegaSource {
        RecapBodegaSource(userID: user) { _, _ in
            if delay > .zero { try await Task.sleep(for: delay) }
            return rows
        }
    }

    private static func session(
        snapshotter: any WalkMapSnapshotting = UITestFixtures.FlatWalkSnapshotter(),
        loadLayers: @escaping WalkRecapSession.Layers = layers,
        pinTimeout: Duration = .seconds(5)
    ) -> WalkRecapSession {
        WalkRecapSession(
            snapshotter: snapshotter,
            loadLayers: loadLayers,
            recordPlayed: { _ in },
            clock: ManualClock(),
            snapshotTimeout: .milliseconds(500),
            pinTimeout: pinTimeout
        )
    }

    /// protects=DS5's making and ready states: before its picture lands a
    /// request is making; then ready with the month's own layers, a scene
    /// over the snapshot and no pins signed out; fails_when=a request reads
    /// ready before its picture or the picture is another month's;
    /// no_claim=the panel's look (captures).
    @Test func aRequestIsMakingUntilItsPictureLands() async {
        let session = Self.session()
        let request = Self.request(Self.october)
        #expect(session.state.phase(for: request) == .making)
        await session.make(request, month: Self.october, history: Self.history, bodegas: .signedOut)
        #expect(session.state.phase(for: request) == .ready)
        let picture = session.state.readyPicture(for: request)
        #expect(picture?.request == request && picture?.layers.month == R.october)
        #expect(picture?.scene.days.count == 31 && picture?.scene.pins.isEmpty == true && picture?.bodegasAdded == 0)
        #expect(session.state.phase(for: Self.request(Self.november)) == .making)
    }

    /// protects=E5: a month's layers that land after the person moved to
    /// another month are dropped; the newer month's picture stands and the
    /// older month is still making; fails_when=a late result overwrites the
    /// current picture or reads as ready for its stale request;
    /// no_claim=real matcher timing (a gate stands in).
    @Test func aLateResultForAnEarlierMonthIsDropped() async {
        let gate = LayersGate()
        let session = Self.session(loadLayers: gate.load)
        let older = Self.request(Self.october)
        let newer = Self.request(Self.november)
        let first = Task { await session.make(older, month: Self.october, history: Self.history, bodegas: .signedOut) }
        await gate.parked(R.october)
        let second = Task { await session.make(newer, month: Self.november, history: Self.history, bodegas: .signedOut) }
        await gate.parked(R.november)
        gate.release(R.november)
        await second.value
        gate.release(R.october)
        await first.value
        #expect(session.state.phase(for: newer) == .ready)
        #expect(session.state.picture?.request == newer)
        #expect(session.state.phase(for: older) == .making)
    }

    /// protects=DS5's failed state and Retry: a failed snapshot fails the
    /// request (no picture), Retry bumps the attempt and makes it again, a
    /// slow snapshot past the cap fails too; fails_when=a failure leaves a
    /// picture, Retry does nothing, or a slow snapshot hangs the tab;
    /// no_claim=MapKit's own failures (the stub stands in).
    @Test func aFailedOrSlowSnapshotFailsAndRetryMakesItAgain() async {
        let flaky = FlakySnapshotter(failures: 1)
        let session = Self.session(snapshotter: flaky)
        let request = Self.request(Self.october)
        await session.make(request, month: Self.october, history: Self.history, bodegas: .signedOut)
        #expect(session.state.phase(for: request) == .failed && session.state.picture == nil)
        await session.make(request, month: Self.october, history: Self.history, bodegas: .signedOut)
        #expect(flaky.calls == 1, "a failed request remade itself without Retry")
        session.retry()
        #expect(session.state.attempt == 1 && session.state.phase(for: request) == .making)
        await session.make(request, month: Self.october, history: Self.history, bodegas: .signedOut)
        #expect(session.state.phase(for: request) == .ready && flaky.calls == 2)

        let slow = Self.session(snapshotter: SlowSnapshotter())
        let start = ContinuousClock.now
        await slow.make(request, month: Self.october, history: Self.history, bodegas: .signedOut)
        #expect(slow.state.phase(for: request) == .failed)
        #expect(ContinuousClock.now - start < .seconds(2), "the cap waited for the slow snapshot")

        let unavailable = Self.session(loadLayers: { _, _ in nil })
        await unavailable.make(request, month: Self.october, history: Self.history, bodegas: .signedOut)
        #expect(unavailable.state.phase(for: request) == .failed, "no street data is a failure, not a hang")
    }

    /// protects=DS5 and E6: signing in redraws the pins over the kept
    /// snapshot with no making state (the request reads ready throughout),
    /// the month's own bodega counts as added, and signing out drops them;
    /// fails_when=a sign-in remakes the snapshot, passes through making, or
    /// the signed-out picture keeps the pins; no_claim=SessionStore's own
    /// sign-in (the environment value stands in).
    @Test func signingInRedrawsThePinsOverTheKeptSnapshot() async throws {
        let session = Self.session()
        let signedOut = Self.request(Self.october)
        await session.make(signedOut, month: Self.october, history: Self.history, bodegas: .signedOut)
        let first = try #require(session.state.picture)

        let signedIn = Self.request(Self.october, user: R.owner)
        #expect(session.state.phase(for: signedIn) == .ready, "a sign-in passed through making")
        let rows = [try R.bodega(1, createdBy: R.owner, createdAt: R.newYork(10, 14, 18))]
        await session.make(signedIn, month: Self.october, history: Self.history, bodegas: Self.source(user: R.owner, rows: rows))
        let second = try #require(session.state.readyPicture(for: signedIn))
        #expect(second.id != first.id && second.bodegasAdded == 1 && second.scene.pins.count == 1)
        #expect(second.snapshot.image === first.snapshot.image, "the snapshot was remade")

        await session.make(signedOut, month: Self.october, history: Self.history, bodegas: .signedOut)
        let third = try #require(session.state.readyPicture(for: signedOut))
        #expect(third.bodegasAdded == 0 && third.scene.pins.isEmpty)
    }

    /// protects=DS5's "Ready waits for the bodega fetch under the same 5 s
    /// cap, then goes without pins" (0.2 s here) and E6's failed fetch: no
    /// pins, no bodega count, no error; fails_when=a slow fetch holds the
    /// picture past the cap or a failed one fails the picture;
    /// no_claim=network timing (a sleeping stub stands in).
    @Test func theBodegaFetchIsCappedAndAFailureIsSilent() async throws {
        let session = Self.session(pinTimeout: .milliseconds(200))
        let request = Self.request(Self.october, user: R.owner)
        let rows = [try R.bodega(1, createdBy: R.owner, createdAt: R.newYork(10, 14, 18))]
        let start = ContinuousClock.now
        await session.make(request, month: Self.october, history: Self.history, bodegas: Self.source(user: R.owner, rows: rows, delay: .seconds(10)))
        #expect(ContinuousClock.now - start < .seconds(3), "the picture waited for the slow fetch")
        #expect(session.state.readyPicture(for: request)?.bodegasAdded == 0)

        let failing = Self.session()
        let throwing = RecapBodegaSource(userID: R.owner) { _, _ in throw URLError(.notConnectedToInternet) }
        await failing.make(request, month: Self.october, history: Self.history, bodegas: throwing)
        #expect(failing.state.phase(for: request) == .ready && failing.state.picture?.bodegasAdded == 0)
    }

    /// protects=DS5's "Clear History cancels whatever is in flight": the
    /// emptied history has no recap (so the tab drops to the history states
    /// and its making task is cancelled with the view), and a render whose
    /// task is cancelled while its layers are still being built lands
    /// nothing, even when the layers arrive afterwards; fails_when=the old
    /// month's picture lands after the clear, or an empty history still
    /// lists a month; no_claim=the view's own task cancellation on leaving
    /// (SwiftUI's `.task(id:)`), the matcher's clear (StreetsWalkedViewModelTests).
    @Test func clearHistoryCancelsARenderInFlight() async {
        #expect(WalkRecap(history: .empty, today: R.nov5) == nil)
        let gate = LayersGate()
        let session = Self.session(loadLayers: gate.load)
        let request = Self.request(Self.october)
        let making = Task { await session.make(request, month: Self.october, history: Self.history, bodegas: .signedOut) }
        await gate.parked(R.october)
        making.cancel()
        gate.release(R.october)
        await making.value
        #expect(session.state.picture == nil, "a cancelled render landed its picture")
        #expect(session.state.phase(for: request) == .making)
    }

    /// protects=DS5's "Failed or over 5 s" for the whole making state: one
    /// deadline from the request's start bounds the layers too, so a matcher
    /// job that is not in by then fails the request (the line and Retry)
    /// instead of leaving "Making the picture…" up (0.5 s here);
    /// fails_when=a slow layer job holds the making state past the deadline,
    /// or the snapshot gets a fresh 5 s after slow layers; no_claim=the
    /// matcher's real timing behind recording passes (a gate stands in).
    @Test func slowLayersFailAtTheDeadline() async {
        let gate = LayersGate()
        let session = Self.session(loadLayers: gate.load)
        let request = Self.request(Self.october)
        let start = ContinuousClock.now
        await session.make(request, month: Self.october, history: Self.history, bodegas: .signedOut)
        #expect(session.state.phase(for: request) == .failed)
        #expect(ContinuousClock.now - start < .seconds(2), "the deadline waited for the layers")
        gate.release(R.october)

        // Layers in at 0.4 s leave 0.1 s for a snapshot that takes 0.3 s.
        let late = Self.session(
            snapshotter: SlowSnapshotter(delay: .milliseconds(300)),
            loadLayers: { month, history in
                try? await Task.sleep(for: .milliseconds(400))
                return Self.layers(month, history)
            }
        )
        await late.make(request, month: Self.october, history: Self.history, bodegas: .signedOut)
        #expect(late.state.phase(for: request) == .failed, "the snapshot got its own fresh deadline")
    }

    /// protects=E5's rule in the pure state: a result is kept only for the
    /// request still current; a new history version or the current month's
    /// rollover is a new request (making), while who is signed in is not
    /// part of the snapshot's key; fails_when=a stale result lands or a
    /// version change keeps the old picture as ready; no_claim=none beyond
    /// protects.
    @Test func theStateKeepsOnlyTheCurrentRequestsResult() {
        var state = WalkRecapState()
        let request = Self.request(Self.october)
        let other = Self.request(Self.november)
        state.pictureMade(.failed, for: request, current: other)
        #expect(state.phase(for: request) == .making, "a stale failure landed")
        state.pictureMade(.failed, for: request, current: request)
        #expect(state.phase(for: request) == .failed)
        state.retry()
        #expect(state.phase(for: request) == .making)

        let newer = WalkRecapRequest(month: Self.october, historyVersion: 2, userID: nil)
        #expect(newer.map != request.map)
        let rolled = WalkRecapMonth(month: R.november, history: Self.history, today: WalkedDayKey(value: 20261106))
        #expect(WalkRecapRequest(month: rolled, historyVersion: 1, userID: nil).map != other.map)
        #expect(Self.request(Self.october, user: R.owner).map == request.map)
    }
}
