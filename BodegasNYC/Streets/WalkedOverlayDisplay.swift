import Foundation

/// What the walked layer draws: the visible runs (or over the cap) and the
/// stroke width. It changes only when the camera is at rest (design D10), so
/// nothing the Map's content reads changes during a pan or pinch (the R3
/// device trace showed a graph update on every mid-gesture region change).
///
/// In a region with driving (#251 PR C) it also holds the driven-only runs
/// (the gold line) and the runs walked and driven (the stripes). Each layer
/// has its own cap (#251 spec PR C item 2: the cap is per colour): a line's
/// 1,000 for the driven line, half that for the stripes, which draw two
/// polylines a run like the breadcrumbs. Past any layer's cap nothing is
/// drawn and the bottom card says to zoom in, as before: never a subset.
nonisolated struct WalkedOverlayDisplay: Sendable, Equatable {
    var visible = WalkedOverlay.Visible.runs([])
    /// Rewind's day's new blocks (#220 DS1), drawn over `visible`; empty otherwise.
    var newRuns: [WalkedRun] = []
    /// Blocks driven and not walked (#251 DS1); empty without driving.
    var drivenRuns: [WalkedRun] = []
    /// Blocks walked and driven (#251 DS1); empty without driving.
    var bothRuns: [WalkedRun] = []
    var lineWidth = WalkedOverlay.widestBeyond

    /// The stripes' cap: two polylines a run (gold line, blue dashes).
    static let maxBothRuns = WalkedOverlay.maxVisibleRuns / 2

    /// Recomputes for the current data and settled camera. While the camera
    /// moves it does nothing; the settle that ends the gesture calls it
    /// again. A history at or under the settled band's run cap draws whole,
    /// whatever the region (#119): the visible list is the index's own
    /// array, so a pan settle compares it with itself (`Array ==` returns on
    /// shared storage, no per-run work) and writes nothing. A larger history
    /// is culled through the spatial index, so the cost follows the cells in
    /// view. Returns whether anything the map draws changed; when nothing
    /// did, the caller writes no state and the Map's content is not touched.
    @discardableResult
    mutating func refresh(
        index: WalkedRunIndex,
        showsOverlay: Bool,
        region: WalkedRegion?,
        visibleHeightMeters: Double?,
        isCameraMoving: Bool,
        newRuns: [WalkedRun] = [],
        driven: WalkedRunIndex = .empty,
        both: WalkedRunIndex = .empty
    ) -> Bool {
        guard !isCameraMoving else { return false }
        let before = self
        if let visibleHeightMeters {
            lineWidth = WalkedOverlay.lineWidth(visibleHeightMeters: visibleHeightMeters, current: lineWidth)
        }
        self.newRuns = []
        drivenRuns = []
        bothRuns = []
        if showsOverlay, let region {
            // The cap follows the settled width's style (#154 eng D8) and
            // counts Rewind's new runs with the rest (#220 spec rule 11).
            let cap = WalkedOverlay.maxVisibleRuns(for: WalkedOverlay.trailStyle(width: lineWidth))
            if index.runs.count + newRuns.count <= cap {
                visible = .runs(index.runs)
                self.newRuns = newRuns
            } else if case .runs(let new) = WalkedOverlay.visible(newRuns, in: region, cap: cap) {
                visible = index.visible(in: region, cap: cap - new.count)
                if case .runs = visible { self.newRuns = new }
            } else {
                visible = .overCap
            }
            if case .runs = visible {
                let drivenLayer = Self.layer(driven, in: region, cap: WalkedOverlay.maxVisibleRuns)
                let bothLayer = Self.layer(both, in: region, cap: Self.maxBothRuns)
                if case .runs(let drivenVisible) = drivenLayer, case .runs(let bothVisible) = bothLayer {
                    drivenRuns = drivenVisible
                    bothRuns = bothVisible
                } else {
                    visible = .overCap
                    self.newRuns = []
                }
            }
        } else {
            visible = .runs([])
        }
        return self != before
    }

    /// A layer whole when it fits its cap (#119), else culled to the view.
    private static func layer(_ index: WalkedRunIndex, in region: WalkedRegion, cap: Int) -> WalkedOverlay.Visible {
        index.runs.count <= cap ? .runs(index.runs) : index.visible(in: region, cap: cap)
    }
}
