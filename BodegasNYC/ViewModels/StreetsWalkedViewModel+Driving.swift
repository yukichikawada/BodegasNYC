import Foundation

// Driving on the screens (#251 PR C): what the active region's map layer,
// Your Blocks and the map button read beside the walked counts. A region
// without driving (New York City) reads exactly as before: its layers are
// the walked trail alone and its counts are walked blocks.
extension StreetsWalkedViewModel {
    /// The active region's map layers: walked only, driven only and both.
    var walkedLayers: WalkedModeRuns {
        regionCounts[region.id]?.layers ?? .walkingOnly(walkedRunIndex)
    }

    /// The active region's counts as its screens read them: walked blocks,
    /// or in a region with driving blocks walked or driven, counted once.
    var countedProgress: [AreaProgress] {
        (regionCounts[region.id] ?? RegionCount()).countedProgress(in: region)
    }

    /// Per area, walked, driven and either (#251 DS3.2), in area order.
    var modeCounts: [AreaModeCounts] {
        regionCounts[region.id]?.modeCounts ?? []
    }

    /// Per freeway route, metres driven of all (DS3.1), in the file's order.
    var freewayRoutes: [RouteProgress] {
        regionCounts[region.id]?.routes ?? []
    }

    /// Design DS3.7: the place Your Blocks is about is inside a driving
    /// region's rectangle but away from every street cell of its file (most
    /// of Orange County, the ocean), so nothing there is counted. Only a
    /// region with driving: New York City's screens do not change (DS1).
    /// `false` until the region's cell mask has loaded.
    var isOffStreet: Bool {
        guard region.hasDriving, !isOutsideEveryRegion,
              let place = regionSelection.inputs.mapCenter ?? regionSelection.inputs.lastFix,
              region.bounds.contains(place), let mask = areaMask
        else { return false }
        return !mask.hasStreet(near: place)
    }
}
