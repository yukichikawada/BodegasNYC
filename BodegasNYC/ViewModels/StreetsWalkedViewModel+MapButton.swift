import Foundation

// The map's floating Streets Walked button (#213 PR 2): its area mask and
// its face.
extension StreetsWalkedViewModel {
    /// Picks up the matcher's area masks once they exist (eng R6): a grid
    /// loads on a pass's first job for its region, so this runs after each
    /// pass for every region the catalog knows (#249) until its mask is
    /// here. The map recomputes its scope when the active one arrives.
    func collectAreaMasks() async {
        for candidate in matcher.catalog.regions where areaMasks[candidate.id] == nil {
            if let mask = await matcher.areaMask(regionID: candidate.id) { areaMasks[candidate.id] = mask }
        }
    }

    /// The button's face for `scope` (the map's `MapButtonScope.area`), in
    /// the active region (#249: its label, AV or NYC, and its own count).
    func mapButtonFace(scope: Area?) -> StreetsWalkedButtonFace {
        StreetsWalkedButtonFace(
            hasHistory: hasHistory,
            recordingState: recordingState,
            count: StreetsWalkedButtonFace.Count(
                YourBlocksContent.phase(countState: countState, hasCounted: hasCounted, progress: areaProgress)
            ),
            scope: scope.flatMap { region.area(code: $0.code) == $0 ? $0 : nil },
            region: region,
            progress: areaProgress
        )
    }
}
