import Foundation

/// A property value PostHog receives: only these three shapes, never a
/// coordinate, an address, a name, a caption or anything typed (#147 item 3).
nonisolated enum TelemetryValue: Equatable, Sendable {
    case string(String)
    case int(Int)
    case bool(Bool)

    /// What the SDK's `[String: Any]` takes.
    var sdkValue: Any {
        switch self {
        case .string(let value): value
        case .int(let value): value
        case .bool(let value): value
        }
    }
}

/// The app's only named events (16 after design DS3, 18 with #150's two, 20 with #177's
/// `walk_shared` and `shared_walk_opened`, 21 with #180's `walk_history_exported`, one fewer since
/// #213 dropped `browse_tab_switched` with the List tab, 22 with #220's `rewind_opened`, 23 with #221's
/// `recap_played`, 24 with its `recap_video_shared`, 25 with #279's `directions_fallback`, 26 with #280's
/// `milestone_earned`). The SDK adds its own lifecycle events and default properties; nothing else leaves the app.
/// `bodega_id` (the public row UUID) appears on `bodega_opened` only: the
/// authorship events carry no id, so no vendor can tie an account to what
/// it added (eng E4).
nonisolated enum TelemetryEvent: Equatable, Sendable {

    /// How the add sheet was reached (eng E6).
    nonisolated enum AddRoute: String, Sendable {
        /// Drop a Pin on Map, then the placement bar's confirm.
        case placement
        /// The toolbar's Use Current Location shortcut, which skips placement.
        case currentLocation = "current_location"
        /// Placement entered from onboarding's "Add a Bodega You Know".
        case onboarding

        /// The add sheet's single entry point (`presentAddBodegaSheet`) maps
        /// its caller to a route here.
        static func resolve(fromCurrentLocation: Bool, placementFromOnboarding: Bool) -> AddRoute {
            if fromCurrentLocation { return .currentLocation }
            return placementFromOnboarding ? .onboarding : .placement
        }

        /// Whether the placement in progress began from onboarding, for
        /// `BrowseView`. Cleared whenever placement ends (confirmed or
        /// cancelled) and when the sheet opens, so a later placement from
        /// Drop a Pin, the empty-state card or the Add tip reads "placement".
        nonisolated struct Tracker: Equatable, Sendable {
            private(set) var placementFromOnboarding = false

            /// Onboarding's "Add a Bodega You Know" is starting placement.
            mutating func onboardingStartsPlacement() { placementFromOnboarding = true }

            /// Drop a Pin or a map card's Add a Bodega: an ordinary placement.
            mutating func userStartsPlacement() { placementFromOnboarding = false }

            /// `isPlacingBodega` went false, by confirm or cancel.
            mutating func placementEnded() { placementFromOnboarding = false }

            /// The add sheet opens: its route, and the flag is spent.
            mutating func sheetPresented(fromCurrentLocation: Bool) -> AddRoute {
                defer { placementFromOnboarding = false }
                return AddRoute.resolve(
                    fromCurrentLocation: fromCurrentLocation,
                    placementFromOnboarding: placementFromOnboarding
                )
            }
        }
    }

    /// Where Directions went when Apple Maps didn't open (#279): the Google
    /// Maps app, or Google Maps on the web in the default browser.
    nonisolated enum DirectionsFallbackTarget: String, Sendable {
        case googleMaps = "google_maps"
        case googleMapsWeb = "google_maps_web"
    }

    case onboardingCompleted(wantsToAdd: Bool)
    case filterApplied(amenityCount: Int)
    case locateMeTapped
    case bodegaOpened(id: UUID, fromMap: Bool)
    case addStarted(route: AddRoute)
    case duplicateChosen
    case bodegaAdded(isFirst: Bool, amenityCount: Int)
    case photoAdded(hasCaption: Bool)
    case reviewAdded
    case flagSubmitted(kind: String)
    case walkStarted
    case walkStopped
    case signedIn
    case signedOut
    case accountDeleted
    /// The detail's Directions button (#150 R4), on the tap; a hand-off
    /// where every step failed (#279) is also recorded as an error, context
    /// `directions.open`.
    case directionsOpened
    /// Apple Maps didn't open and a fallback did (#279): which one. No
    /// coordinate, name or URL.
    case directionsFallback(target: DirectionsFallbackTarget)
    /// The detail's Show on Map or its map preview (#150 R4): whether the
    /// detail had been opened from a map pin.
    case showOnMap(fromMap: Bool)
    /// The share sheet completed a Share a Walk (#177): fired from its
    /// completion handler only when `completed` is true. No properties: no
    /// count, date, block or destination.
    case walkShared
    /// A walk link was opened (#177 PR 2): only how it decoded. No count,
    /// date, block, URL or fragment.
    case sharedWalkOpened(result: SharedWalkOpenResult)
    /// The share sheet completed a walk history export (#180): fired from
    /// its completion handler only when `completed` is true. No properties:
    /// no count, date, size or destination.
    case walkHistoryExported
    /// An import saved at least one fix (#180 PR 2). No properties: no
    /// count, date, size or source.
    case walkHistoryImported
    /// Rewind opened (#220 eng D3): once per open. No properties: no day,
    /// count or camera.
    case rewindOpened
    /// The Recap tab's Play first started a month (#221 eng E15): once per
    /// month shown per Your Walks opening. `from_card` is whether the
    /// month-end card's Play Recap opened it (#221 PR 3). No month, count
    /// or block.
    case recapPlayed(fromCard: Bool)
    /// The share sheet completed a recap video (#221 eng E15): fired from
    /// its completion handler only when `completed` is true. No properties:
    /// no month, count, block or destination.
    case recapVideoShared
    /// A new milestone was recorded (#280), one event each; the ones earned
    /// before Milestones first ran send nothing. Only its kind and whether
    /// it is a big one: no place, tier, route, count or date.
    case milestoneEarned(family: MilestoneFamily, size: MilestoneSize)

    var name: String {
        switch self {
        case .onboardingCompleted: "onboarding_completed"
        case .filterApplied: "filter_applied"
        case .locateMeTapped: "locate_me_tapped"
        case .bodegaOpened: "bodega_opened"
        case .addStarted: "add_started"
        case .duplicateChosen: "add_duplicate_chosen"
        case .bodegaAdded: "bodega_added"
        case .photoAdded: "photo_added"
        case .reviewAdded: "review_added"
        case .flagSubmitted: "flag_submitted"
        case .walkStarted: "walk_started"
        case .walkStopped: "walk_stopped"
        case .signedIn: "signed_in"
        case .signedOut: "signed_out"
        case .accountDeleted: "account_deleted"
        case .directionsOpened: "directions_opened"
        case .directionsFallback: "directions_fallback"
        case .showOnMap: "show_on_map"
        case .walkShared: "walk_shared"
        case .sharedWalkOpened: "shared_walk_opened"
        case .walkHistoryExported: "walk_history_exported"
        case .walkHistoryImported: "walk_history_imported"
        case .rewindOpened: "rewind_opened"
        case .recapPlayed: "recap_played"
        case .recapVideoShared: "recap_video_shared"
        case .milestoneEarned: "milestone_earned"
        }
    }

    var properties: [String: TelemetryValue] {
        switch self {
        case .onboardingCompleted(let wantsToAdd):
            ["wants_to_add": .bool(wantsToAdd)]
        case .filterApplied(let amenityCount):
            ["amenity_count": .int(amenityCount)]
        case .bodegaOpened(let id, let fromMap):
            ["bodega_id": .string(id.uuidString.lowercased()), "from_map": .bool(fromMap)]
        case .addStarted(let route):
            ["route": .string(route.rawValue)]
        case .bodegaAdded(let isFirst, let amenityCount):
            ["is_first_add": .bool(isFirst), "amenity_count": .int(amenityCount)]
        case .photoAdded(let hasCaption):
            ["has_caption": .bool(hasCaption)]
        case .flagSubmitted(let kind):
            ["kind": .string(kind)]
        case .directionsFallback(let target):
            ["target": .string(target.rawValue)]
        case .showOnMap(let fromMap):
            ["from_map": .bool(fromMap)]
        case .sharedWalkOpened(let result):
            ["result": .string(result.rawValue)]
        case .recapPlayed(let fromCard):
            ["from_card": .bool(fromCard)]
        case .milestoneEarned(let family, let size):
            ["family": .string(family.rawValue), "size": .string(size.rawValue)]
        case .locateMeTapped, .duplicateChosen, .reviewAdded, .walkStarted, .walkStopped,
             .signedIn, .signedOut, .accountDeleted, .directionsOpened, .walkShared, .walkHistoryExported,
             .walkHistoryImported, .rewindOpened, .recapVideoShared:
            [:]
        }
    }
}
