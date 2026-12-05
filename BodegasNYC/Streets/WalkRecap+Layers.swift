import Foundation
import MapKit

// MARK: Layers and the frame (eng E2, E4)

/// What a month draws (eng E4), built in one matcher job: the runs of the
/// blocks first walked before the month, and each day's new blocks, day 1
/// first. Step d draws `before` and days 1 to d - 1 as the plain trail and
/// day d with the new-block mark (design DS2).
nonisolated struct WalkRecapLayers: Sendable {
    let month: RecapMonth
    let lastDay: WalkedDayKey
    let version: Int
    let before: [WalkedRun]
    /// N entries; empty on a day without a new block.
    let days: [[WalkedRun]]
    /// Every block walked in the month, repeats included (E2): what the
    /// map frames.
    let framed: [WalkedRun]

    /// Builds the layers for `month` from `prefix` (the same history's
    /// day-ordered blocks).
    static func make(month: WalkRecapMonth, prefix: WalkRewindPrefix, grid: StreetGrid) -> WalkRecapLayers {
        let dayBefore = month.month.first.advancedNumerically(by: -1)
        let before = WalkedOverlay.runs(walkedIDs: prefix.walkedIDs(through: dayBefore), grid: grid)
        let days = (0 ..< month.dayCount).map { offset in
            let day = WalkedDayKey(year: month.month.year, month: month.month.month, day: offset + 1)
            return WalkedOverlay.runs(walkedIDs: Set(prefix.slices(through: day).new), grid: grid)
        }
        return WalkRecapLayers(
            month: month.month,
            lastDay: month.lastDay,
            version: prefix.version,
            before: before,
            days: days,
            framed: WalkedOverlay.runs(walkedIDs: month.walkedIDs, grid: grid)
        )
    }

    /// The map's region (E2, DS1): `WalkRunsMap.fittedRegion` of the
    /// month's walking, widened to the map's 360:424, so the picture never
    /// changes shape. Blocks walked earlier show where they fall inside it.
    @MainActor var region: MKCoordinateRegion {
        WalkRecap.widened(fittedRegion, to: WalkRecapRenderer.mapSize)
    }

    /// The month's fitted region before it is widened: what the trail's
    /// width is chosen from (DS2: "5pt when the fitted height is 2 km or
    /// less"), as the Share a Walk picture chooses it (`SharedWalkCard.make`).
    @MainActor var fittedRegion: MKCoordinateRegion {
        WalkRunsMap.fittedRegion(framed)
    }
}

nonisolated extension WalkRecap {
    /// `region` grown on one axis until its ground shape is `size`'s
    /// (design DS1: the fitted region widened to 360:424). Ground metres
    /// east-west shrink with latitude, so the longitude span is compared in
    /// metres at the centre.
    static func widened(_ region: MKCoordinateRegion, to size: CGSize) -> MKCoordinateRegion {
        let metersPerDegreeLongitude = cos(region.center.latitude * .pi / 180)
            * StreetGrid.metersPerDegreeLongitudeAtEquator
        let width = region.span.longitudeDelta * metersPerDegreeLongitude
        let height = region.span.latitudeDelta * StreetGrid.metersPerDegreeLatitude
        let aspect = size.width / size.height
        var span = region.span
        if width / height < aspect {
            span.longitudeDelta = height * aspect / metersPerDegreeLongitude
        } else {
            span.latitudeDelta = width / aspect / StreetGrid.metersPerDegreeLatitude
        }
        return MKCoordinateRegion(center: region.center, span: span)
    }

    /// The owner's own bodegas for `month` (eng E6, AC 5): created by
    /// `userID` (both sides unwrapped, `Bodega.createdBy`), not hidden,
    /// created inside the month's 4 a.m. instants and by its last step. Each
    /// appears from the step of `WalkedDayKey(date: createdAt)`. Signed out:
    /// none.
    /// `zone` is the region's whose recap it is (#249 A13, DS4.8): its 4 a.m.
    static func ownBodegas(
        _ bodegas: [Bodega],
        userID: UUID?,
        month: WalkRecapMonth,
        in zone: TimeZone = RegionCatalog.shipped.firstRun.timeZone
    ) -> [WalkRecapOwnBodega] {
        guard let userID else { return [] }
        let interval = month.month.interval(in: zone)
        return bodegas.compactMap { bodega in
            guard let createdBy = bodega.createdBy, createdBy == userID, !bodega.isHidden,
                  bodega.createdAt >= interval.start, bodega.createdAt < interval.end else { return nil }
            let day = WalkedDayKey(date: bodega.createdAt, in: zone)
            guard RecapMonth(day) == month.month, day <= month.lastDay else { return nil }
            return WalkRecapOwnBodega(
                id: bodega.id,
                coordinate: bodega.coordinate,
                kind: PinKind(bodega),
                stop: day.day
            )
        }
        .sorted { ($0.stop, $0.id.uuidString) < ($1.stop, $1.id.uuidString) }
    }
}

/// A bodega the owner added in the month: where, which pin, and the step it
/// appears from.
nonisolated struct WalkRecapOwnBodega: Sendable, Equatable {
    let id: UUID
    let coordinate: Coordinate
    let kind: PinKind
    let stop: Int
}
