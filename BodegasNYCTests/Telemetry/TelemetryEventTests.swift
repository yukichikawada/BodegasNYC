//
//  TelemetryEventTests.swift
//  BodegasNYCTests
//
//  The event contract (#147 item 3 table, eng E4/E6, design DS3): every
//  case's name and exact property keys, the allowed value types, and the
//  keys no event may ever carry.
//

import Foundation
import Testing

@testable import BodegasNYC

struct TelemetryEventTests {
    private static let bodegaID = UUID(uuidString: "8f14e45f-ceea-467e-adc9-15476f4eaa15")!

    /// One fixture per case, with its expected name and keys. `expected(for:)`
    /// switches exhaustively, so a new case does not compile until it has a
    /// row here.
    private static let fixtures: [TelemetryEvent] = [
        .onboardingCompleted(wantsToAdd: true),
        .filterApplied(amenityCount: 3),
        .locateMeTapped,
        .bodegaOpened(id: bodegaID, fromMap: true),
        .addStarted(route: .currentLocation),
        .duplicateChosen,
        .bodegaAdded(isFirst: true, amenityCount: 2),
        .photoAdded(hasCaption: false),
        .reviewAdded,
        .flagSubmitted(kind: "Wrong details"),
        .walkStarted,
        .walkStopped,
        .signedIn,
        .signedOut,
        .accountDeleted,
        .directionsOpened,
        .directionsFallback(target: .googleMapsWeb),
        .showOnMap(fromMap: false),
        .walkShared,
        .sharedWalkOpened(result: .needsUpdate),
        .walkHistoryExported,
        .walkHistoryImported,
        .rewindOpened,
        .recapPlayed(fromCard: false),
        .recapVideoShared,
        .milestoneEarned(family: .coverage, size: .big)
    ]

    private static func expected(for event: TelemetryEvent) -> (name: String, keys: Set<String>) {
        switch event {
        case .onboardingCompleted: ("onboarding_completed", ["wants_to_add"])
        case .filterApplied: ("filter_applied", ["amenity_count"])
        case .locateMeTapped: ("locate_me_tapped", [])
        case .bodegaOpened: ("bodega_opened", ["bodega_id", "from_map"])
        case .addStarted: ("add_started", ["route"])
        case .duplicateChosen: ("add_duplicate_chosen", [])
        case .bodegaAdded: ("bodega_added", ["is_first_add", "amenity_count"])
        case .photoAdded: ("photo_added", ["has_caption"])
        case .reviewAdded: ("review_added", [])
        case .flagSubmitted: ("flag_submitted", ["kind"])
        case .walkStarted: ("walk_started", [])
        case .walkStopped: ("walk_stopped", [])
        case .signedIn: ("signed_in", [])
        case .signedOut: ("signed_out", [])
        case .accountDeleted: ("account_deleted", [])
        case .directionsOpened: ("directions_opened", [])
        case .directionsFallback: ("directions_fallback", ["target"])
        case .showOnMap: ("show_on_map", ["from_map"])
        case .walkShared: ("walk_shared", [])
        case .sharedWalkOpened: ("shared_walk_opened", ["result"])
        case .walkHistoryExported: ("walk_history_exported", [])
        case .walkHistoryImported: ("walk_history_imported", [])
        case .rewindOpened: ("rewind_opened", [])
        case .recapPlayed: ("recap_played", ["from_card"])
        case .recapVideoShared: ("recap_video_shared", [])
        case .milestoneEarned: ("milestone_earned", ["family", "size"])
        }
    }

    /// protects=the declared contract: 26 events (no `telemetry_disabled`,
    /// DS3; #150 R4 added `directions_opened` and `show_on_map`, #177
    /// `walk_shared` and `shared_walk_opened`, #180 `walk_history_exported`
    /// and `walk_history_imported`; #213 removed `browse_tab_switched`; #220
    /// added `rewind_opened`, #221 `recap_played` with `from_card` and
    /// `recap_video_shared` with no keys, #279 `directions_fallback` with
    /// `target`, #280 `milestone_earned` with `family` and `size`), each with
    /// its table name and exactly its table keys, and no `bodega_id` on the
    /// authorship events (E4); fails_when=a case is renamed, gains or loses a
    /// key, or a 27th event appears without a row;
    /// no_claim=what the SDK adds on its own (lifecycle events, default
    /// properties), which only the live dashboard shows.
    @Test func everyEventMatchesTheTable() {
        #expect(Self.fixtures.count == 26)
        #expect(Set(Self.fixtures.map(\.name)).count == 26)
        for event in Self.fixtures {
            let expected = Self.expected(for: event)
            #expect(event.name == expected.name)
            #expect(Set(event.properties.keys) == expected.keys, "\(event.name)")
        }
    }

    /// protects=names and keys are snake_case and no key is ever a
    /// coordinate, address, name, caption, free text or email; fails_when=a
    /// key such as `lat` or `caption` is added to any event; no_claim=the
    /// values' content (a `kind` string is the flag reason's raw value).
    @Test func noEventCarriesAForbiddenKey() {
        let forbidden: Set<String> = [
            "lat", "lon", "lng", "latitude", "longitude", "coordinate", "address",
            "name", "caption", "text", "body", "email", "details"
        ]
        let snakeCase = /^[a-z]+(_[a-z]+)*$/
        for event in Self.fixtures {
            #expect(event.name.wholeMatch(of: snakeCase) != nil, "\(event.name)")
            for key in event.properties.keys {
                #expect(!forbidden.contains(key), "\(event.name).\(key)")
                #expect(key.wholeMatch(of: snakeCase) != nil, "\(event.name).\(key)")
            }
        }
    }

    /// protects=property values reach the SDK as plain String, Int or Bool,
    /// with the fixture's value (`bodega_id` lowercased, the route's raw
    /// value, the fallback target's raw value); fails_when=a value is
    /// wrapped, stringified or mistyped, or a target is renamed;
    /// no_claim=PostHog's own serialization.
    @Test func valuesAreStringIntOrBool() {
        let opened = TelemetryEvent.bodegaOpened(id: Self.bodegaID, fromMap: false).properties
        #expect(opened["bodega_id"] == .string("8f14e45f-ceea-467e-adc9-15476f4eaa15"))
        #expect(opened["from_map"]?.sdkValue as? Bool == false)
        #expect(TelemetryEvent.showOnMap(fromMap: true).properties["from_map"]?.sdkValue as? Bool == true)
        #expect(TelemetryEvent.filterApplied(amenityCount: 6).properties["amenity_count"]?.sdkValue as? Int == 6)
        #expect(TelemetryEvent.addStarted(route: .currentLocation).properties["route"] == .string("current_location"))
        #expect(TelemetryEvent.directionsFallback(target: .googleMaps).properties["target"] == .string("google_maps"))
        #expect(
            TelemetryEvent.directionsFallback(target: .googleMapsWeb).properties["target"]?.sdkValue as? String
                == "google_maps_web"
        )
    }

    /// protects=`add_started`'s route for the add sheet's three ways in
    /// (E6): the Use Current Location shortcut, placement, and placement
    /// begun from onboarding; fails_when=the shortcut reads as placement, or
    /// an onboarding placement reads as plain placement; no_claim=that
    /// `BrowseView` passes the right flags (live QA through the three routes).
    /// protects=a placement begun from onboarding and then cancelled does
    /// not leave a later placement (from the empty-state card or the Add
    /// tip, which never call Drop a Pin's path) reading "onboarding"; the
    /// onboarding route survives until its own sheet opens, and is spent
    /// there; fails_when=cancel-then-re-enter logs "onboarding", or the
    /// onboarding placement itself logs "placement"; no_claim=that
    /// `BrowseView` calls `placementEnded()` on every `isPlacingBodega`
    /// false (its `onChange`; live QA through the cancel path).
    @Test func addRouteTrackerForgetsOnboardingWhenPlacementEnds() {
        var tracker = TelemetryEvent.AddRoute.Tracker()
        tracker.onboardingStartsPlacement()
        tracker.placementEnded() // Cancel on the placement bar
        // Re-entered from the empty-state card: no tracker call.
        #expect(tracker.sheetPresented(fromCurrentLocation: false) == .placement)

        tracker.onboardingStartsPlacement()
        #expect(tracker.sheetPresented(fromCurrentLocation: false) == .onboarding)
        #expect(tracker.sheetPresented(fromCurrentLocation: false) == .placement)

        tracker.onboardingStartsPlacement()
        tracker.userStartsPlacement()
        #expect(tracker.sheetPresented(fromCurrentLocation: false) == .placement)
        tracker.onboardingStartsPlacement()
        #expect(tracker.sheetPresented(fromCurrentLocation: true) == .currentLocation)
    }

    @Test func addRouteMapping() {
        typealias Route = TelemetryEvent.AddRoute
        #expect(Route.resolve(fromCurrentLocation: true, placementFromOnboarding: false) == .currentLocation)
        #expect(Route.resolve(fromCurrentLocation: true, placementFromOnboarding: true) == .currentLocation)
        #expect(Route.resolve(fromCurrentLocation: false, placementFromOnboarding: false) == .placement)
        #expect(Route.resolve(fromCurrentLocation: false, placementFromOnboarding: true) == .onboarding)
        #expect([Route.placement, .currentLocation, .onboarding].map(\.rawValue)
            == ["placement", "current_location", "onboarding"])
    }
}
