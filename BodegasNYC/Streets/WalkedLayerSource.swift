import Foundation

/// A settled camera's visible region as plain numbers, so the overlay's
/// culling stays a pure function.
nonisolated struct WalkedRegion: Sendable, Equatable {
    var centerLatitude: Double
    var centerLongitude: Double
    var latitudeDelta: Double
    var longitudeDelta: Double
}

/// What the map's walked layer reads at a refresh (#220 eng E4): the live
/// index while Rewind is closed, Rewind's layer for the selected day while
/// it is open. `MapScreenView.refreshWalkedOverlay` picks it at every
/// refresh, the camera settle included, so a day chosen while the map glides
/// lands at the settle through the one code path.
nonisolated struct WalkedLayerSource: Equatable, Sendable {
    let index: WalkedRunIndex
    /// The selected day's new blocks (design DS1), drawn over `index`.
    let newRuns: [WalkedRun]
    let showsOverlay: Bool

    /// - Parameters:
    ///   - liveIndex: `StreetsWalkedViewModel.walkedRunIndex`.
    ///   - showsLiveOverlay: history and Show Blocks on.
    ///   - isRewindOpen: Rewind draws even with Show Blocks off (spec rule
    ///     13), without changing the setting.
    ///   - rewindLayer: the selected day's layer; `nil` until the first one
    ///     lands, when the live layer (the same blocks as today) stands in.
    static func select(
        liveIndex: WalkedRunIndex,
        showsLiveOverlay: Bool,
        isRewindOpen: Bool,
        rewindLayer: WalkRewindLayer?
    ) -> WalkedLayerSource {
        guard isRewindOpen else {
            return WalkedLayerSource(index: liveIndex, newRuns: [], showsOverlay: showsLiveOverlay)
        }
        return WalkedLayerSource(
            index: rewindLayer?.base ?? liveIndex,
            newRuns: rewindLayer?.new ?? [],
            showsOverlay: true
        )
    }
}
