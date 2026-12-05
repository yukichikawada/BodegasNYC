import CoreLocation
import SwiftUI

// Distances (#68): when `BrowseView` asks `UserLocationProvider` for a fresh
// fix. Kept out of `BrowseView.swift` so that file stays within its length
// budget.

extension BrowseView {
    /// The refresh triggers, fed from `BrowseView`'s state.
    var userLocationRefresh: UserLocationRefresh {
        UserLocationRefresh(
            provider: userLocation,
            showsFilters: showingFilters,
            pathCount: path.count,
            authorizationStatus: locationPermissionClient.authorizationStatus
        )
    }
}

/// A fresh fix whenever the Filters sheet opens (its search result rows show
/// distances and sort nearest first, #213 eng R1), the navigation path
/// changes (a detail pushed or popped), authorization changes (a Locate Me
/// grant fills distances in; a revocation clears them), or the app returns
/// to the foreground with the sheet or a detail on screen (eng D6, D9).
/// Never prompts: `UserLocationProvider.refresh()` reads a fix only when
/// location is already authorized. Not continuous tracking. Triggers that
/// land while a refresh is in flight are coalesced into it
/// (`requestRefresh()`).
struct UserLocationRefresh: ViewModifier {
    let provider: UserLocationProvider
    let showsFilters: Bool
    let pathCount: Int
    let authorizationStatus: CLAuthorizationStatus

    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: showsFilters) { _, showsFilters in
                if showsFilters { provider.requestRefresh() }
            }
            .onChange(of: pathCount) { provider.requestRefresh() }
            .onChange(of: authorizationStatus) { provider.requestRefresh() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active, showsFilters || pathCount > 0 { provider.requestRefresh() }
            }
    }
}

/// The active region's "last location fix" from the browse distances' fix
/// (#249 eng A1): one fix is asked for at launch when location is already
/// authorized (never a prompt), and every usable fix after it is handed to
/// Streets Walked, so the first one supersedes the fallback camera.
struct ActiveRegionFixes: ViewModifier {
    let provider: UserLocationProvider
    let streets: StreetsWalkedViewModel?

    func body(content: Content) -> some View {
        content
            .task { if provider.isAuthorized { provider.requestRefresh() } }
            .onChange(of: provider.coordinate, initial: true) { _, fix in
                if let fix { streets?.locationFixDidArrive(fix) }
            }
    }
}
