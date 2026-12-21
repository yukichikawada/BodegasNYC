//
//  BodegaDirectionsTests.swift
//  BodegasNYCTests
//
//  The detail's Directions hand-off (#150, #279): the map item, the walking
//  launch option, the Google Maps fallback URLs, which step opens, and what
//  a hand-off where every step failed does (design DS10, eng R4). Nothing is
//  ever launched: `openInMaps` and `openURL` are injected.
//

import Foundation
import MapKit
import Testing

@testable import BodegasNYC

@MainActor
struct BodegaDirectionsTests {
    /// West of Greenwich (negative longitude), with more than six decimals.
    private static let pin = Coordinate(latitude: 40.72910234, longitude: -73.99650178)
    private static let appURL = "comgooglemaps://?daddr=40.729102,-73.996502&directionsmode=walking"
    private static let webURL =
        "https://www.google.com/maps/dir/?api=1&destination=40.729102,-73.996502&travelmode=walking"

    /// protects=Maps is sent the pin's coordinate, titled with the bodega's
    /// name (spec D2: coordinates, not the address); fails_when=the item
    /// carries another point, no name, or the address string;
    /// no_claim=what Maps draws for it.
    @Test func mapItemIsThePinNamedForTheBodega() throws {
        let bodega = try makeTestBodega(
            name: "Fixture Deli", latitude: 40.7128, longitude: -74.006, address: "1 Main St"
        )
        let item = BodegaDirections.makeMapItem(for: bodega)
        #expect(item.name == "Fixture Deli")
        #expect(item.location.coordinate.latitude == 40.7128)
        #expect(item.location.coordinate.longitude == -74.006)
    }

    /// protects=Directions asks Maps for a walking route (spec D2);
    /// fails_when=the mode is missing or is driving or transit;
    /// no_claim=that Maps honours it.
    @Test func launchOptionsAreWalking() {
        #expect(
            BodegaDirections.launchOptions == [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking]
        )
    }

    /// protects=both fallback URLs, exactly (#279 AC 5): walking directions
    /// to "lat,lng" rounded to six places, "." decimals, the longitude's
    /// "-", one unescaped comma, the Google Maps app's `daddr` and
    /// `directionsmode`, the Maps URLs API's `api=1`, `destination` and
    /// `travelmode`; the de_DE line shows what a formatter that followed a
    /// German phone would write ("-73,996502"), which these pins reject;
    /// fails_when=a separator, sign, precision, parameter, mode, scheme or
    /// host changes, or the comma is escaped or doubled;
    /// no_claim=that the code ran under de_DE (`Locale.current` is
    /// process-wide and suites run in parallel, so the test does not switch
    /// it; the formatter takes no locale: `String(format:)` without one never
    /// localizes), or that Google opens these (owner device check, AC 9).
    @Test func fallbackURLsArePinnedWhateverTheLocale() {
        #expect(String(format: "%.6f", locale: Locale(identifier: "de_DE"), Self.pin.longitude) == "-73,996502")
        #expect(BodegaDirections.url(for: .googleMaps, to: Self.pin).absoluteString == Self.appURL)
        #expect(BodegaDirections.url(for: .googleMapsWeb, to: Self.pin).absoluteString == Self.webURL)
        #expect(BodegaDirections.fallbacks == [.googleMaps, .googleMapsWeb])
    }

    /// protects=when Apple Maps opens, no Google step runs, no fallback event
    /// fires, no line shows and nothing is recorded (#279 AC 1); the tap
    /// still captures `directions_opened`; fails_when=a Google URL is opened
    /// after Maps took the hand-off, or a fallback event, line, announcement
    /// or report appears; no_claim=what Apple Maps shows.
    @Test func appleMapsOpeningTriesNoFallback() async throws {
        let bodega = try makeTestBodega(name: "Fixture Deli")
        let (telemetry, sink) = makeRecordingTelemetry()
        let fake = FakeHandOff(maps: [true], urls: [])
        let directions = fake.makeDirections(telemetry: telemetry)

        await directions.open(bodega)

        #expect(fake.mapItems.map(\.name) == ["Fixture Deli"])
        #expect(fake.urls.isEmpty)
        #expect(sink.events == [.directionsOpened])
        #expect(sink.reports.isEmpty)
        #expect(fake.announcements.isEmpty)
        #expect(!directions.didNotOpen)
    }

    /// protects=when Apple Maps fails and the Google Maps app opens, the app
    /// is sent the pinned URL and `directions_fallback(target: google_maps)`
    /// fires, silently: no line, no announcement, no report (#279 AC 2);
    /// fails_when=the web step also runs, the event is missing or names the
    /// web, or the failure line, speech or a report appears;
    /// no_claim=when iOS reports success (`UIApplication.open`'s `success`).
    @Test func theGoogleMapsAppOpensSilentlyWhenAppleMapsDoesNot() async throws {
        let bodega = try makeTestBodega(latitude: Self.pin.latitude, longitude: Self.pin.longitude)
        let (telemetry, sink) = makeRecordingTelemetry()
        let fake = FakeHandOff(maps: [false], urls: [true])
        let directions = fake.makeDirections(telemetry: telemetry)

        await directions.open(bodega)

        #expect(fake.urls == [Self.appURL])
        #expect(sink.events == [.directionsOpened, .directionsFallback(target: .googleMaps)])
        #expect(sink.reports.isEmpty)
        #expect(fake.announcements.isEmpty)
        #expect(!directions.didNotOpen)
    }

    /// protects=when Apple Maps and the Google Maps app both fail and the web
    /// opens, the web gets the pinned URL after the app's, and
    /// `directions_fallback(target: google_maps_web)` fires with no line, no
    /// announcement and no report (#279 AC 3); fails_when=the web is tried
    /// first or not at all, the event names the app or is missing, or the
    /// failure shows; no_claim=which browser opens it.
    @Test func theWebOpensSilentlyWhenBothAppsDoNot() async throws {
        let bodega = try makeTestBodega(latitude: Self.pin.latitude, longitude: Self.pin.longitude)
        let (telemetry, sink) = makeRecordingTelemetry()
        let fake = FakeHandOff(maps: [false], urls: [false, true])
        let directions = fake.makeDirections(telemetry: telemetry)

        await directions.open(bodega)

        #expect(fake.urls == [Self.appURL, Self.webURL])
        #expect(sink.events == [.directionsOpened, .directionsFallback(target: .googleMapsWeb)])
        #expect(sink.reports.isEmpty)
        #expect(fake.announcements.isEmpty)
        #expect(!directions.didNotOpen)
    }

    /// protects=only when all three steps fail does "Maps didn't open."
    /// show, get announced, and `MapsHandOffError.didNotOpen` get recorded
    /// once with context `directions.open`, with no fallback event; the next
    /// tap clears the line; every tap captures `directions_opened` (#279
    /// AC 4, R4, DS10); fails_when=a failure is silent, unrecorded, recorded
    /// twice, logged as a fallback, or sticks after a tap that opened Maps;
    /// no_claim=the line's rendering or VoiceOver speech (live QA), or when
    /// iOS returns false.
    @Test func aFailedHandOffShowsTheLineUntilTheNextTap() async throws {
        let bodega = try makeTestBodega(name: "Fixture Deli")
        let (telemetry, sink) = makeRecordingTelemetry()
        let fake = FakeHandOff(maps: [false, true], urls: [false, false])
        let directions = fake.makeDirections(telemetry: telemetry)
        #expect(!directions.didNotOpen)

        await directions.open(bodega)
        #expect(directions.didNotOpen)
        #expect(fake.urls.count == 2)
        #expect(fake.announcements == ["Maps didn't open."])
        #expect(sink.reports.map(\.context) == ["directions.open"])
        #expect(sink.reports.map(\.errorType) == [String(reflecting: BodegaDirections.MapsHandOffError.self)])
        #expect(sink.events == [.directionsOpened])

        await directions.open(bodega)
        #expect(!directions.didNotOpen)
        #expect(fake.urls.count == 2)
        #expect(fake.announcements.count == 1)
        #expect(sink.reports.count == 1)
        #expect(sink.events == [.directionsOpened, .directionsOpened])
        #expect(fake.mapItems.map(\.name) == ["Fixture Deli", "Fixture Deli"])
    }

    /// protects=a tap while a hand-off is still waiting on a Google step
    /// does nothing: no second Apple Maps or Google try, no second
    /// `directions_opened`, and the first tap still finishes and logs its
    /// fallback (#279 AC 6); the guard is released afterwards;
    /// fails_when=a double tap opens a second app or fires a second event, or
    /// Directions stays dead after the first hand-off ends;
    /// no_claim=the button's own `Task` per tap (this drives `open`
    /// directly; two taps queue two main-actor Tasks, and the first sets the
    /// guard before its first await).
    @Test func aTapWhileHandingOffDoesNothing() async throws {
        let bodega = try makeTestBodega()
        let (telemetry, sink) = makeRecordingTelemetry()
        var mapsTries = 0
        var urls: [URL] = []
        var pending: CheckedContinuation<Bool, Never>?
        let directions = BodegaDirections(
            telemetry: telemetry,
            openInMaps: { _ in
                mapsTries += 1
                return false
            },
            openURL: { url in
                urls.append(url)
                // Only the first try waits, so a second tap that got past the
                // guard fails the counts below instead of hanging the test.
                guard pending == nil else { return false }
                return await withCheckedContinuation { pending = $0 }
            },
            announce: { _ in Issue.record("Nothing failed, so nothing is announced.") }
        )

        let firstTap = Task { await directions.open(bodega) }
        for _ in 0 ..< 1_000 where pending == nil {
            await Task.yield()
        }
        let googleMapsApp = try #require(pending)
        #expect(directions.isHandingOff)

        await directions.open(bodega)
        #expect(mapsTries == 1)
        #expect(urls.count == 1)
        #expect(sink.events == [.directionsOpened])

        googleMapsApp.resume(returning: true)
        await firstTap.value
        #expect(!directions.isHandingOff)
        #expect(urls.count == 1)
        #expect(sink.events == [.directionsOpened, .directionsFallback(target: .googleMaps)])
        #expect(!directions.didNotOpen)
    }
}

/// Scripted answers for Apple Maps and the URL opener, and a log of what
/// each was asked. A step asked for more often than scripted fails the test
/// and answers false, rather than crashing the run.
@MainActor
private final class FakeHandOff {
    private var mapsAnswers: [Bool]
    private var urlAnswers: [Bool]
    private(set) var mapItems: [MKMapItem] = []
    private(set) var urls: [String] = []
    private(set) var announcements: [String] = []

    init(maps: [Bool], urls: [Bool]) {
        mapsAnswers = maps
        urlAnswers = urls
    }

    func makeDirections(telemetry: Telemetry) -> BodegaDirections {
        BodegaDirections(
            telemetry: telemetry,
            openInMaps: { [self] item in
                mapItems.append(item)
                return Self.next(&mapsAnswers, step: "Apple Maps")
            },
            openURL: { [self] url in
                urls.append(url.absoluteString)
                return Self.next(&urlAnswers, step: url.absoluteString)
            },
            announce: { [self] text in announcements.append(text) }
        )
    }

    private static func next(_ answers: inout [Bool], step: String) -> Bool {
        guard !answers.isEmpty else {
            Issue.record("Unscripted try: \(step)")
            return false
        }
        return answers.removeFirst()
    }
}
