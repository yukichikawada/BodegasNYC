import MapKit
import SwiftUI

// Rewind on the main map (#220 PR 2): the card in the bottom slot, the pin
// gate, the layer's change triggers and the close paths. The layer itself is
// picked inside `refreshWalkedOverlay` (`WalkedLayerSource`, eng E4). Nothing
// here reads or writes the camera (spec rule 7, eng E5).
extension MapScreenView {
    /// Pins, pin labels and the stand-in leave the map content while open
    /// (spec rule 12, DS4.13: no fade); `UserAnnotation` stays.
    var isRewindOpen: Bool { streetsWalkedViewModel?.isRewindOpen ?? false }

    var rewindCommands: RewindCommands? { streetsWalkedViewModel.map(RewindCommands.init) }

    /// The bottom slot's Rewind card: today until the person moves it.
    @ViewBuilder
    var rewindCardHost: some View {
        if let streets = streetsWalkedViewModel, let commands = rewindCommands, let range = streets.rewindRange,
           let day = streets.rewindSelection, let card = streets.rewindCard {
            RewindCard(
                range: range,
                selection: day,
                card: card,
                isOverCap: walkedDisplay.visible == .overCap,
                onSelect: commands.select,
                onClose: commands.close
            )
            // The region's blue and its walks-only line (#251 DS1, DS3.5).
            .environment(\.walkedColor, streets.region.palette.walkedColor)
            .environment(\.showsWalksOnly, streets.region.hasDriving)
            .environment(\.regionVoice, streets.region.voice)
        }
    }

    /// A new layer, or Rewind opening or closing, redraws at rest; starting
    /// placement closes Rewind (spec rule 14). Sheets leave it open.
    func rewindHooks(_ content: some View, proxy: MapProxy) -> some View {
        content
            .onChange(of: streetsWalkedViewModel?.rewindLayer) { refreshWalkedOverlay(proxy) }
            .onChange(of: isRewindOpen) { refreshWalkedOverlay(proxy) }
            .onChange(of: isPlacingBodega) { _, isPlacing in
                if isPlacing { rewindCommands?.close() }
            }
    }
}

/// Everything the Rewind UI can ask for (#220). It holds the Streets Walked
/// view model and nothing else, so no Rewind path can reach the map's camera
/// (eng E5, `MapRewindTests`).
@MainActor
struct RewindCommands {
    let streets: StreetsWalkedViewModel

    /// The rail button: opens on today, or closes when open (spec rule 14).
    func toggle() {
        if streets.isRewindOpen { streets.closeRewind() } else { streets.openRewind() }
    }

    func close() {
        streets.closeRewind()
    }

    func select(_ day: WalkedDayKey) {
        streets.selectRewindDay(day)
    }

    /// A chevron or the adjustable action: one day, clamped to the range.
    func step(by days: Int) {
        guard let range = streets.rewindRange, let day = streets.rewindSelection,
              let index = range.index(of: day) else { return }
        streets.selectRewindDay(range.day(at: index + days))
    }
}
