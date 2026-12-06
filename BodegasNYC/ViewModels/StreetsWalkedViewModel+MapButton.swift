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
    /// In Los Angeles County (#251 design DS3.3) "AV" with Lancaster's
    /// number when Lancaster is the area in view, else "LA" with the
    /// county's: an area that is not listed is the region's own scope, and
    /// the number is blocks walked or driven, counted once.
    func mapButtonFace(scope: Area?) -> StreetsWalkedButtonFace {
        let progress = countedProgress
        return StreetsWalkedButtonFace(
            hasHistory: hasHistory,
            recordingState: recordingState,
            count: StreetsWalkedButtonFace.Count(
                YourBlocksContent.phase(countState: countState, hasCounted: hasCounted, progress: progress)
            ),
            scope: Self.buttonScope(scope, in: region),
            region: region,
            progress: progress
        )
    }

    /// `scope` when it is a listed area of `region`, else the region (`nil`).
    nonisolated static func buttonScope(_ scope: Area?, in region: Region) -> Area? {
        scope.flatMap { region.area(code: $0.code) == $0 && $0.isListed ? $0 : nil }
    }
}
