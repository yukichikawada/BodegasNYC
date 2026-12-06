import SwiftUI
import UIKit

/// A region's colours (#251 design DS1): a region carries its palette as it
/// carries its voice. New York City keeps the `walked` cyan and nothing
/// there changes by a pixel; Los Angeles County walks in the `walkedPacific`
/// blue and drives in the `driven` gold; the Bay Area walks in the
/// `walkedBay` asset (Pacific blue in light, pale iron in dark: #252 DS1 as
/// amended by the owner) and drives in the same gold. Each
/// asset has Increase Contrast slots, which the system resolves on its own.
extension RegionPalette {
    /// A walk's trail and every mark of walked history in the region.
    var walkedColor: Color {
        switch self {
        case .newYork: .walked
        case .losAngeles: .walkedPacific
        case .bayArea: .walkedBay
        }
    }

    /// A drive's line and the calendar's dash. New York City has none, so
    /// it never draws one; the gold never appears on a control (DESIGN.md).
    var drivenColor: Color { .driven }

    /// The walked trail on the always-dark pictures (the shared picture and
    /// the recap's frames, #177 DS2, #221): the asset's dark value, fixed,
    /// since a picture is made for other people whatever this phone's
    /// appearance or contrast.
    nonisolated var pictureTrailColor: UIColor {
        switch self {
        case .newYork: UIColor(red: 0x5A / 255, green: 0xE3 / 255, blue: 0xFF / 255, alpha: 1)
        case .losAngeles: UIColor(red: 0x6E / 255, green: 0xA8 / 255, blue: 0xFF / 255, alpha: 1)
        // #252 DS1.2: the asset's dark value, pale iron, on the always-dark pictures.
        case .bayArea: UIColor(red: 0xE3 / 255, green: 0xE7 / 255, blue: 0xEC / 255, alpha: 1)
        }
    }

    /// The palette of the region with `id`, New York City's for an unknown
    /// id (a link from a newer build).
    nonisolated static func of(regionID id: Int, catalog: RegionCatalog = .shipped) -> RegionPalette {
        catalog.region(id: id)?.palette ?? .newYork
    }
}

extension EnvironmentValues {
    /// The walked colour of the region a screen shows (#251 DS1): the
    /// calendar, Rewind's ruler, the Progress line and the bars read it, so
    /// a Los Angeles walk's marks take the blue and New York's stay cyan.
    @Entry var walkedColor: Color = .walked

    /// Whether a walks-only surface says so (#251 DS3.5): "Walks only for
    /// now." on Rewind's card, "Blocks walked" on the Progress chart and the
    /// bars, in a region with driving.
    @Entry var showsWalksOnly = false

    /// The voice of the region a screen shows (#252 eng E3): the walks-only
    /// labels read `AppCopy.SoCal` through it, so a Bay Area text reaches
    /// them. Set beside `showsWalksOnly`.
    @Entry var regionVoice: RegionVoice = .newYork
}
