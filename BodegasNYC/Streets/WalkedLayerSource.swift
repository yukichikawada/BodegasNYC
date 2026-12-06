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
    /// The driven-only and the walked-and-driven runs (#251 PR C): the live
    /// layer's, and none while Rewind is open (design DS3.5: Rewind is
    /// walks only, so the driven layer hides).
    var driven: WalkedRunIndex = .empty
    var both: WalkedRunIndex = .empty

    /// - Parameters:
    ///   - liveIndex: `StreetsWalkedViewModel.walkedRunIndex`.
    ///   - showsLiveOverlay: history and Show Blocks on.
    ///   - isRewindOpen: Rewind draws even with Show Blocks off (spec rule
    ///     13), without changing the setting.
    ///   - rewindLayer: the selected day's layer; `nil` until the first one
    ///     lands, when the live layer (the same blocks as today) stands in.
    ///   - liveLayers: the live layer split by mode (#251 PR C): its walked
    ///     runs replace `liveIndex` and its driven and both runs draw with
    ///     them while Rewind is closed. `nil` draws `liveIndex` alone.
    static func select(
        liveIndex: WalkedRunIndex,
        showsLiveOverlay: Bool,
        isRewindOpen: Bool,
        rewindLayer: WalkRewindLayer?,
        liveLayers: WalkedModeRuns? = nil
    ) -> WalkedLayerSource {
        guard isRewindOpen else {
            guard let liveLayers else {
                return WalkedLayerSource(index: liveIndex, newRuns: [], showsOverlay: showsLiveOverlay)
            }
            return WalkedLayerSource(
                index: liveLayers.walkedOnly,
                newRuns: [],
                showsOverlay: showsLiveOverlay,
                driven: liveLayers.drivenOnly,
                both: liveLayers.both
            )
        }
        return WalkedLayerSource(
            index: rewindLayer?.base ?? liveIndex,
            newRuns: rewindLayer?.new ?? [],
            showsOverlay: true
        )
    }
}
