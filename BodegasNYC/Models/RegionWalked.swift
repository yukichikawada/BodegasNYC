import Foundation
import SwiftData

// The region-keyed Streets Walked cache (#249 E1). Every read and write of
// walked blocks, day rows and match state goes through these from #249 PR 1
// on. The four models they replace (`WalkedBlock`, `WalkedDayBlock`,
// `WalkedDay`, `WalkedMatchState`) stay in the schema, unmodified and
// emptied by the one-time copy (`WalkedBlockStore.copyLegacyRows`), until a
// later release removes them. Adding models is the additive change 1.0.0 to
// 1.1.0 already made, so the store migrates lightweight.
//
// `region` is a `RegionCatalog` id; `mode` a `TravelMode` raw value (0
// walking; stage 1 writes only 0). Masks and ids are stored as `Int`
// columns and read through the typed accessors, as the old models do.

/// One street block's walked tenths in one region and mode: `WalkedBlock`
/// with the region and mode in its key.
@Model
final class RegionBlock {
    #Unique<RegionBlock>([\.region, \.mode, \.storedPhysicalID])
    #Index<RegionBlock>([\.region, \.mode])

    var region: Int
    var mode: Int
    var storedPhysicalID: Int
    var storedMask: Int

    init(region: Int, mode: TravelMode, physicalID: UInt32, mask: UInt16) {
        self.region = region
        self.mode = mode.rawValue
        storedPhysicalID = Int(physicalID)
        storedMask = Int(mask)
    }

    var physicalID: UInt32 { UInt32(truncatingIfNeeded: storedPhysicalID) }

    var mask: UInt16 {
        get { UInt16(truncatingIfNeeded: storedMask) }
        set { storedMask = Int(newValue) }
    }
}

/// One block's tenths walked on one walk day, in one region and mode:
/// `WalkedDayBlock` with the region and mode in its key. `day` is a
/// `WalkedDayKey` value in the region's zone.
@Model
final class RegionDayBlock {
    #Unique<RegionDayBlock>([\.region, \.mode, \.day, \.storedPhysicalID])
    #Index<RegionDayBlock>([\.region, \.mode, \.day])

    var region: Int
    var mode: Int
    var day: Int
    var storedPhysicalID: Int
    var storedMask: Int

    init(region: Int, mode: TravelMode, day: WalkedDayKey, physicalID: UInt32, mask: UInt16) {
        self.region = region
        self.mode = mode.rawValue
        self.day = day.value
        storedPhysicalID = Int(physicalID)
        storedMask = Int(mask)
    }

    var dayKey: WalkedDayKey { WalkedDayKey(value: day) }

    var physicalID: UInt32 { UInt32(truncatingIfNeeded: storedPhysicalID) }

    var mask: UInt16 {
        get { UInt16(truncatingIfNeeded: storedMask) }
        set { storedMask = Int(newValue) }
    }
}

/// One walk day's distance in one region and mode: `WalkedDay` with the
/// region and mode in its key.
@Model
final class RegionDay {
    #Unique<RegionDay>([\.region, \.mode, \.day])

    var region: Int
    var mode: Int
    var day: Int
    var meters: Double

    init(region: Int, mode: TravelMode, day: WalkedDayKey, meters: Double) {
        self.region = region
        self.mode = mode.rawValue
        self.day = day.value
        self.meters = meters
    }

    var dayKey: WalkedDayKey { WalkedDayKey(value: day) }
}

/// Which street data a region's masks were matched against, its day rows'
/// version and its estimate day: `WalkedMatchState`, one row per region.
@Model
final class RegionMatchState {
    #Unique<RegionMatchState>([\.region])

    var region: Int
    var datasetStamp: Int
    var dayIndexVersion: Int
    /// The newest walk day rebuilt without saved ride evidence (#170 eng
    /// E2, `WalkedEstimate`); days up to it are estimates.
    var estimatedThroughDay: Int?

    init(region: Int, datasetStamp: Int, dayIndexVersion: Int, estimatedThroughDay: Int?) {
        self.region = region
        self.datasetStamp = datasetStamp
        self.dayIndexVersion = dayIndexVersion
        self.estimatedThroughDay = estimatedThroughDay
    }
}
