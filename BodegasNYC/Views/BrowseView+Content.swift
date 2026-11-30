import SwiftUI

/// `BrowseView`'s content: the map and its toolbar hosts, kept out of
/// `BrowseView.swift` so that file stays within its length budget.
extension BrowseView {
    @ViewBuilder
    var content: some View {
        ZStack {
            MapScreenView(
                viewModel: mapViewModel,
                cameraPosition: $cameraPosition,
                locationPermissionClient: locationPermissionClient,
                userLocation: userLocation,
                streetsWalkedViewModel: streetsWalkedViewModel,
                isPlacingBodega: $isPlacingBodega,
                onConfirmPlacement: { presentAddBodegaSheet(coordinate: $0) },
                onSelectBodega: { path.append($0) },
                cardActions: mapCardActions,
                searchMayHaveMatches: searchViewModel.mayHaveMatches,
                showsAddTip: showsAddTip,
                addCompletion: addCompletion,
                hasLeftMap: !path.isEmpty,
                isForeground: isMapForeground,
                firstRunState: firstRunState,
                telemetry: telemetry,
                settingsSections: settingsAccountSections,
                settingsFocusRequest: settingsFocusRequest
            )
            // Pin → detail (#23 T1): the held pin's state and the zoom's
            // namespace, and the pop / placement events it reacts to.
            .environment(pinMotion)
            .environment(\.pinZoomNamespace, detailTransition)
            .pinMotionEvents(pinMotion, presentedBodegaID: path.last?.id, isPlacing: isPlacingBodega)

            // Hosts Add after the map's own toolbar items (Your Walks,
            // Settings), so those come first (toolbar items merge in view order).
            Color.clear
                .frame(width: 0, height: 0)
                .toolbar { trailingToolbar }
        }
        // The Account sheet (#127): VoiceOver returns to the gear after any
        // dismissal (DS7, #213 PR 3).
        .sheet(
            isPresented: $showingAccount,
            onDismiss: accountSheetDidDismiss,
            content: { AccountView(accountService: accountService, sessionStore: sessionStore, telemetry: telemetry) }
        )
    }

    /// The map cards' actions that change `BrowseView` state (#57, #213).
    private var mapCardActions: MapScreenView.CardActions {
        MapScreenView.CardActions(
            clearFilters: { filter = mapViewModel.clearedFilterForMapCard(from: filter) },
            clearSearch: { filter = filter.clearingSearch() },
            retryLoad: {
                mapViewModel.retry()
                searchViewModel.retry()
            }
        )
    }

    /// Enters placement mode on the map.
    func requestPlacement() {
        addRoute.userStartsPlacement()
        isPlacingBodega = true
    }
}
