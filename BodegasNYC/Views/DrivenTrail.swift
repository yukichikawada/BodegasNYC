import MapKit
import SwiftUI

/// Drives on the map (#251 design DS1): in Los Angeles County a block driven
/// and not walked is a solid `driven` gold line, 4pt and 3pt at the
/// breadcrumb bands (8 and 5pt) and the walked widths at the line bands (3
/// and 2pt), freeways included; round caps and joins, as the walked line.
/// Drawn before the walked trail, so a drive sits under a walk, and above
/// the roads, under the labels, pins and the location dot. Shared by the
/// main map and the Your Walks day map.
struct DrivenTrail: MapContent {
    let runs: [WalkedRun]
    /// The band width (`WalkedOverlay.lineWidth`).
    let lineWidth: Double

    /// The gold line's width at a band: 4pt at 8, 3pt at 5, else the band's.
    nonisolated static func width(band: Double) -> Double {
        switch WalkedOverlay.trailStyle(width: band) {
        case .breadcrumbs: band >= 8 ? 4 : 3
        case .line(let width): width
        }
    }

    var body: some MapContent {
        let width = Self.width(band: lineWidth)
        ForEach(runs) { run in
            MapPolyline(run.polyline)
                .stroke(Color.driven, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                .mapOverlayLevel(level: .aboveRoads)
        }
    }
}

/// A block walked and driven (#251 design DS1): stripes at the walked width,
/// the gold line with the region's walked blue over it in dashes, dash and
/// gap each twice the width, flat ends, at every band. Two passes, as the
/// breadcrumbs (#154 eng D3): every gold line first, then every dash, so no
/// gold covers another run's dashes where runs cross.
struct BothTrail: MapContent {
    let runs: [WalkedRun]
    let lineWidth: Double
    var walkedColor: Color = .walkedPacific

    /// The stripes' width, dash and gap: the band's width, twice it, twice it.
    nonisolated static func stroke(band: Double) -> (width: Double, dash: [Double]) {
        (band, [band * 2, band * 2])
    }

    var body: some MapContent {
        let stroke = Self.stroke(band: lineWidth)
        ForEach(runs) { run in
            MapPolyline(run.polyline)
                .stroke(Color.driven, style: StrokeStyle(lineWidth: stroke.width, lineCap: .butt, lineJoin: .miter))
                .mapOverlayLevel(level: .aboveRoads)
        }
        ForEach(runs) { run in
            MapPolyline(run.polyline)
                .stroke(
                    walkedColor,
                    style: StrokeStyle(
                        lineWidth: stroke.width, lineCap: .butt, lineJoin: .miter, dash: stroke.dash.map { CGFloat($0) }
                    )
                )
                .mapOverlayLevel(level: .aboveRoads)
        }
    }
}
