import MapKit
import SwiftUI

/// Show on Map (#150): the detail's way back to its bodega on the live map,
/// kept out of `BrowseView.swift` so that file stays within its length
/// budget. The map side is `PinToDetailMotion`'s `.spotlit` phase (eng R2).
extension BrowseView {
    /// The detail's Show on Map or its map preview (#150): pops the detail
    /// and flies to its pin. From a pin-opened detail the zoom pop shrinks
    /// the page into the pin where it is, and the camera flies when the
    /// release has run (R3); from the duplicate prompt it flies at once.
    /// `bodega` is the detail's post-edit value. A second tap (the button or
    /// the preview) while the first is under way is ignored: once the pop
    /// has begun `path` is empty, so the event, telemetry and flight run
    /// once per detail.
    func showOnMap(_ bodega: Bodega) {
        guard !path.isEmpty else { return }
        telemetry.capture(.showOnMap(fromMap: zoomsFromPin(to: bodega)))
        path.removeAll()
        pinMotion.send(.showOnMap(bodega))
    }

    /// Whether a detail counts as opened from its map pin: not from the add
    /// flow's duplicate prompt (a standard push with no pin, #20). The zoom
    /// transition (`zoomsFromPin`) and the `from_map` of `bodega_opened` and
    /// Show on Map (#150 R4) all read it.
    static func opensFromPin(addFlowBodegaID: Bodega.ID?, bodegaID: Bodega.ID) -> Bool {
        addFlowBodegaID != bodegaID
    }

    // MARK: Search result rows (#213 DS5)

    /// A Filters sheet result row: the search text is cleared (Must Have
    /// stays), the sheet closes, and once it is gone the map flies to the
    /// pin and spotlights it through Show on Map's event.
    func chooseSearchResult(_ bodega: Bodega) {
        let choice = BodegaSearchViewModel.choosing(bodega, from: filter)
        filter = choice.filter
        pendingSearchFlight = choice.event
        showingFilters = false
    }

    /// The Filters sheet's `onDismiss`: sends a chosen row's flight, if any.
    func flyToChosenResult() {
        guard let event = pendingSearchFlight else { return }
        pendingSearchFlight = nil
        pinMotion.send(event)
    }

    /// Binds the spotlight's camera flight to the camera and mirrors the
    /// spotlit pin into the map view model's clustering exclusion (one
    /// writer: this modifier).
    var spotlightWiring: some ViewModifier {
        SpotlightWiring(pinMotion: pinMotion, mapViewModel: mapViewModel, camera: $cameraPosition)
    }
}

private struct SpotlightWiring: ViewModifier {
    let pinMotion: PinMotionState
    let mapViewModel: BodegaMapViewModel
    let camera: Binding<MapCameraPosition>

    func body(content: Content) -> some View {
        content
            .onAppear {
                let camera = camera
                // Locate Me's easing and camera (#156); the pan stays under
                // Reduce Motion, which lands level (DESIGN.md Motion).
                pinMotion.flyCamera = { target, seconds in
                    withAnimation(.easeInOut(duration: seconds)) {
                        camera.wrappedValue = .camera(target)
                    }
                }
            }
            .onChange(of: pinMotion.phase.spotlitBodega?.id) { _, id in
                mapViewModel.spotlitBodegaID = id
            }
    }
}
