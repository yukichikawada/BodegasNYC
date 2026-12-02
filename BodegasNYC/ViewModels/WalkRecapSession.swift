import Foundation
import Observation
import SwiftUI
import Synchronization
import UIKit

/// Where the Recap tab reads the owner's own bodegas (#221 eng E6): who is
/// signed in and `BodegaService.fetchCreated`, handed down by `BrowseView`
/// through the environment. The default is signed out, so no pins.
struct RecapBodegaSource {
    var userID: UUID?
    var fetch: @Sendable (UUID, DateInterval) async throws -> [Bodega]

    static let signedOut = RecapBodegaSource(userID: nil) { _, _ in [] }
}

extension EnvironmentValues {
    @Entry var recapBodegas = RecapBodegaSource.signedOut
}

/// One Your Walks opening's Recap tab (#221 PR 1): the month on show, its
/// picture (`WalkRecapState`), the transport (`WalkRecapPlayback`) and the
/// image on screen. Owned by `YourWalksSheet`, so a tab switch pauses and
/// keeps the position, and closing the sheet forgets everything (DS4).
@MainActor
@Observable
final class WalkRecapSession {
    /// The month chosen with the chevrons or the sheet's opening; `nil`
    /// opens where `WalkRecap.openingMonth` says.
    private(set) var selected: RecapMonth?
    private(set) var state = WalkRecapState()
    let playback: WalkRecapPlayback
    /// The tab's picture as last drawn, and which picture and presentation
    /// it is, so a new month's map never shows as current before it is drawn.
    private(set) var shown: Shown?

    struct Shown {
        let pictureID: Int
        let presentation: WalkRecapPresentation
        let image: UIImage
    }

    /// The request the view last asked for; results for others are dropped.
    @ObservationIgnored private(set) var currentRequest: WalkRecapRequest?
    /// The month and length the transport was last set up for.
    @ObservationIgnored private var shownTimeline: TimelineKey?
    /// Months whose Play has started in this opening (`recap_played`, eng E15).
    @ObservationIgnored private var playedMonths: Set<RecapMonth> = []

    @ObservationIgnored private let snapshotter: any WalkMapSnapshotting
    @ObservationIgnored private let loadLayers: Layers
    @ObservationIgnored private let recordPlayed: (Bool) -> Void
    @ObservationIgnored let snapshotTimeout: Duration
    @ObservationIgnored let pinTimeout: Duration

    /// Builds a month's layers (the matcher's job; tests gate it).
    typealias Layers = @MainActor @Sendable (WalkRecapMonth, WalkedHistory) async -> WalkRecapLayers?

    private struct TimelineKey: Equatable {
        let month: RecapMonth
        let days: Int
    }

    init(
        opening month: RecapMonth? = nil,
        snapshotter: any WalkMapSnapshotting,
        loadLayers: @escaping Layers,
        recordPlayed: @escaping (Bool) -> Void,
        clock: any Clock<Duration> = ContinuousClock(),
        snapshotTimeout: Duration = SharedWalkCard.snapshotTimeout,
        pinTimeout: Duration = SharedWalkCard.snapshotTimeout
    ) {
        selected = month
        self.snapshotter = snapshotter
        self.loadLayers = loadLayers
        self.recordPlayed = recordPlayed
        self.snapshotTimeout = snapshotTimeout
        self.pinTimeout = pinTimeout
        playback = WalkRecapPlayback(clock: clock)
    }

    /// The Recap tab with the view model's history, MapKit's (or the UI-test
    /// fixtures') snapshotter and its telemetry.
    convenience init(opening month: RecapMonth?, viewModel: StreetsWalkedViewModel) {
        self.init(
            opening: month,
            snapshotter: StreetsWalkedViewModel.walkSnapshotter,
            loadLayers: { [weak viewModel] month, history in
                await viewModel?.recapLayers(month, history: history)
            },
            recordPlayed: { [weak viewModel] fromCard in viewModel?.recapPlayed(fromCard: fromCard) }
        )
    }

    /// A chevron chose `month`: it opens on its totals, paused.
    func select(_ month: RecapMonth) {
        playback.pause()
        selected = month
    }

    /// Sets the transport up for `month` when it is a new month or its
    /// length changed (the current month's rollover); otherwise keeps the
    /// position, as after a tab switch.
    func show(_ month: WalkRecapMonth) {
        let key = TimelineKey(month: month.month, days: month.dayCount)
        guard key != shownTimeline else { return }
        shownTimeline = key
        playback.show(month.timeline)
    }

    /// Play or pause. Starting a month for the first time in this opening
    /// records `recap_played` (E15); the month-end card's opening sets
    /// `fromCard` (PR 3).
    func togglePlay(_ month: RecapMonth, fromCard: Bool = false) {
        guard !playback.isPlaying else {
            playback.pause()
            return
        }
        guard playback.play() else { return }
        if playedMonths.insert(month).inserted { recordPlayed(fromCard) }
    }

    func retry() {
        state.retry()
    }

    /// Makes the picture for `request` (E5, DS5): the month's layers, then
    /// one snapshot of its region, while the owner's bodegas are fetched.
    /// One deadline, `snapshotTimeout` (5 s) from the request's start, bounds
    /// the whole making state: layers that are not in by then, or a snapshot
    /// that fails or is not in by then, fail the request (the line and
    /// Retry); the bodegas, started at the same moment under the same 5 s,
    /// are left out past it. When only who is signed in changed, the pins
    /// alone are redrawn over the kept snapshot. A result for a request that
    /// is no longer current is dropped.
    func make(
        _ request: WalkRecapRequest,
        month: WalkRecapMonth,
        history: WalkedHistory,
        bodegas source: RecapBodegaSource
    ) async {
        currentRequest = request
        if state.needsPinsOnly(for: request), let picture = state.picture {
            let bodegas = await ownBodegas(for: request, month: month, source: source)
            guard !Task.isCancelled else { return }
            let scene = WalkRecapScene.make(layers: picture.layers, snapshot: picture.snapshot, bodegas: bodegas)
            let result = WalkRecapState.Result.picture(
                layers: picture.layers,
                snapshot: picture.snapshot,
                scene: scene,
                bodegasAdded: bodegas.count
            )
            state.pictureMade(result, for: request, current: currentRequest)
            return
        }
        guard state.phase(for: request) == .making else { return }
        let start = ContinuousClock.now
        async let fetched = ownBodegas(for: request, month: month, source: source)
        let loader = loadLayers
        let layers = await RecapTimeout.first(within: snapshotTimeout) { @MainActor in
            await loader(month, history)
        }
        guard !Task.isCancelled else { return }
        guard let layers else {
            state.pictureMade(.failed, for: request, current: currentRequest)
            return
        }
        let snapshot = await SharedWalkCard.snapshot(
            region: layers.region,
            size: WalkRecapRenderer.mapSize,
            with: snapshotter,
            timeout: max(snapshotTimeout - (ContinuousClock.now - start), .zero)
        )
        let bodegas = await fetched
        guard !Task.isCancelled else { return }
        guard let snapshot else {
            state.pictureMade(.failed, for: request, current: currentRequest)
            return
        }
        let scene = WalkRecapScene.make(layers: layers, snapshot: snapshot, bodegas: bodegas)
        let result = WalkRecapState.Result.picture(
            layers: layers,
            snapshot: snapshot,
            scene: scene,
            bodegasAdded: bodegas.count
        )
        state.pictureMade(result, for: request, current: currentRequest)
    }

    /// Draws `presentation` of `picture` off the main actor at `scale` and
    /// shows it, unless a newer draw was asked for meanwhile.
    func draw(
        _ picture: WalkRecapPicture,
        _ presentation: WalkRecapPresentation,
        text: WalkRecapText,
        scale: CGFloat
    ) async {
        let image = await WalkRecapRenderer.renderMap(picture.scene, presentation, text: text, scale: scale)
        guard !Task.isCancelled else { return }
        shown = Shown(pictureID: picture.id, presentation: presentation, image: image)
    }

    /// The owner's bodegas for the request's month: none signed out, on a
    /// failed fetch or past `pinTimeout` (no error line, eng E6).
    private func ownBodegas(
        for request: WalkRecapRequest,
        month: WalkRecapMonth,
        source: RecapBodegaSource
    ) async -> [WalkRecapOwnBodega] {
        guard let userID = request.userID else { return [] }
        let interval = month.month.interval
        let fetch = source.fetch
        let rows = await RecapTimeout.first(within: pinTimeout) {
            try? await fetch(userID, interval)
        }
        return WalkRecap.ownBodegas(rows ?? [], userID: userID, month: month)
    }
}

/// The first of `work`'s answer and a timeout (#221 DS5: the pins wait at
/// most as long as the snapshot), without waiting for work that ignores
/// cancellation, as `SharedWalkCard.snapshot` does.
nonisolated enum RecapTimeout {
    static func first<T: Sendable>(
        within timeout: Duration,
        _ work: @escaping @Sendable () async -> T?
    ) async -> T? {
        let once = Once<T?>()
        return await withCheckedContinuation { continuation in
            once.set(continuation)
            let task = Task { once.resume(await work()) }
            Task {
                try? await Task.sleep(for: timeout)
                once.resume(nil)
                task.cancel()
            }
        }
    }

    /// Resumes a continuation once, whichever answer comes first.
    private final class Once<Value: Sendable>: Sendable {
        private let continuation = Mutex<CheckedContinuation<Value, Never>?>(nil)

        func set(_ continuation: CheckedContinuation<Value, Never>) {
            self.continuation.withLock { $0 = continuation }
        }

        func resume(_ value: Value) {
            let taken = continuation.withLock { stored -> CheckedContinuation<Value, Never>? in
                defer { stored = nil }
                return stored
            }
            taken?.resume(returning: value)
        }
    }
}
