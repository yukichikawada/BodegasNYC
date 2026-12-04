import Foundation

// The map's floating Streets Walked button (#213 PR 2): its area mask and
// its face.
extension StreetsWalkedViewModel {
    /// Picks up the matcher's area mask once it exists (eng R6): the grid
    /// loads on a pass's first job, so this runs after each pass until the
    /// mask is here. The map recomputes its scope when it arrives.
    func collectAreaMask() async {
        guard areaMask == nil, let mask = await matcher.areaMask else { return }
        areaMask = mask
    }

    /// The button's face for `scope` (the map's `MapButtonScope.area`).
    func mapButtonFace(scope: Area?) -> StreetsWalkedButtonFace {
        StreetsWalkedButtonFace(
            hasHistory: hasHistory,
            recordingState: recordingState,
            count: StreetsWalkedButtonFace.Count(
                YourBlocksContent.phase(countState: countState, hasCounted: hasCounted, progress: areaProgress)
            ),
            scope: scope,
            region: region,
            progress: areaProgress
        )
    }
}
