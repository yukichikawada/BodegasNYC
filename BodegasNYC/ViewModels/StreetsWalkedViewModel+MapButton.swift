import Foundation

// The map's floating Streets Walked button (#213 PR 2): its borough mask
// and its face.
extension StreetsWalkedViewModel {
    /// Picks up the matcher's borough mask once it exists (eng R6): the
    /// grid loads on a pass's first job, so this runs after each pass until
    /// the mask is here. The map recomputes its scope when it arrives.
    func collectBoroughMask() async {
        guard boroughMask == nil, let mask = await matcher.boroughMask else { return }
        boroughMask = mask
    }

    /// The button's face for `scope` (the map's `MapButtonScope.borough`).
    func mapButtonFace(scope: Borough?) -> StreetsWalkedButtonFace {
        StreetsWalkedButtonFace(
            hasHistory: hasHistory,
            recordingState: recordingState,
            count: StreetsWalkedButtonFace.Count(
                YourBlocksContent.phase(countState: countState, hasCounted: hasCounted, progress: boroughProgress)
            ),
            scope: scope,
            progress: boroughProgress
        )
    }
}
