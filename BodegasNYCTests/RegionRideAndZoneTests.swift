//
//  RegionRideAndZoneTests.swift
//  BodegasNYCTests
//
//  #249 PR 1's smaller pieces: ride kinds saved apart (eng E2), walk days
//  keyed in a region's own zone (spec item 5, AC 8, A13), and a failed
//  Streets Walked container reported instead of dropped (E1).
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct RegionRideAndZoneTests {
    private typealias F = StreetFixtures

    private static let losAngeles = TimeZone(identifier: "America/Los_Angeles")!

    // MARK: Ride kinds (E2)

    /// protects=E2: the match pass saves CoreMotion's automotive legs as 4 and cycling legs as 5, never the
    /// merged 2, and still credits neither; fails_when=the recorder merges the kinds again, saves them on the
    /// wrong leg, or a ride of a new kind is credited as walking; no_claim=CoreMotion's own classification
    /// (a fake provider stands in), and stage 2's use of the kinds.
    @Test func thePassSavesAutomotiveAndCyclingApart() throws {
        let container = try makeInMemoryModelContainer()
        let walk = F.walk(from: (0, 0), to: (100, 0), spacing: 5, speed: 1.4)
        try F.seed(walk, in: container.mainContext)
        let start = try #require(walk.first).recordedAt
        let end = try #require(walk.last).recordedAt
        let middle = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
        let activity = VehicleActivity(
            rides: [
                .init(interval: DateInterval(start: start, end: middle), kind: .automotive),
                .init(interval: DateInterval(start: middle, end: end.addingTimeInterval(1)), kind: .cycling)
            ],
            coverage: DateInterval(start: start.addingTimeInterval(-60), end: end.addingTimeInterval(60))
        )
        let store = WalkedBlockStore(container: container, grid: F.cornerGrid(), region: .newYorkCity)
        let plan = try #require(try store.plan())
        #expect(try store.apply(plan, activity: activity) { true })

        let points = try ModelContext(container).fetch(FetchDescriptor<WalkedPoint>(sortBy: [SortDescriptor(\.recordedAt)]))
        let saved = points.dropFirst().map(\.storedRide)
        #expect(points.first?.storedRide == 0, "the first fix ends no leg")
        #expect(saved.contains(4) && saved.contains(5))
        #expect(saved.allSatisfy { $0 == 4 || $0 == 5 })
        #expect(Array(saved.drop(while: { $0 == 4 })).allSatisfy { $0 == 5 }, "automotive legs come first, then cycling")
        #expect(try store.summary().walkedIDs.isEmpty, "a ride of either kind credits nothing")
    }

    /// protects=E2's mapping from CoreMotion and the matcher's rule: automotive wins when both flags are set,
    /// cycling alone is cycling, low confidence or neither is no ride; 2, 4 and 5 all end a leg uncredited and
    /// walking still credits; fails_when=a kind is lost or swapped, or the matcher credits a new kind;
    /// no_claim=CoreMotion's real samples.
    @Test func coreMotionKindsAndTheMatcherRule() throws {
        let ride = CoreMotionActivityProvider.ride(automotive:cycling:isLowConfidence:)
        #expect(ride(true, true, false) == .automotive)
        #expect(ride(false, true, false) == .cycling)
        #expect(ride(true, false, true) == nil && ride(false, false, false) == nil)
        let t0 = F.baseDate
        let rides = CoreMotionActivityProvider.rides(
            [.init(startDate: t0, ride: .cycling), .init(startDate: t0.addingTimeInterval(60), ride: .automotive)],
            until: t0.addingTimeInterval(120)
        )
        #expect(rides.map(\.kind) == [.cycling, .automotive])
        let start = WalkedPointSnapshot(coordinate: F.coordinate(x: 0, y: 0), recordedAt: t0)
        for kind in [RideEvidence.ride, .automotive, .cycling] {
            let end = WalkedPointSnapshot(coordinate: F.coordinate(x: 10, y: 0), recordedAt: t0.addingTimeInterval(8), ride: kind)
            #expect(!BlockMatcher.isCreditableLeg(from: start, to: end, activity: .unavailable), "\(kind)")
        }
        let walking = WalkedPointSnapshot(coordinate: F.coordinate(x: 10, y: 0), recordedAt: t0.addingTimeInterval(8), ride: .walking)
        #expect(BlockMatcher.isCreditableLeg(from: start, to: walking, activity: .unavailable))
        #expect(RideEvidence.allCases.filter(\.isRide) == [.ride, .automotive, .cycling])
    }

    /// protects=E2's export rule: a file round-trips `ride` 4 and 5 through encode, decode and import
    /// validation, a value past 5 still reads as 0, and the file carries the raw 4 and 5, which an older
    /// version's rule (0 to 3 kept, anything else 0) reads as 0; fails_when=export drops or remaps the new
    /// kinds, import refuses them, or the file writes them in a form an older reader cannot parse;
    /// no_claim=the older rule is re-stated here from 1.3.0's code (`(0 ... 3).contains`), not run from an
    /// installed 1.3.0.
    @Test func exportRoundTripsTheNewKindsAndOlderReadersReadZero() throws {
        let fixes = [4, 5, 2].enumerated().map { index, ride in
            WalkHistoryFile.Fix(
                id: UUID(), latitude: 40.75, longitude: -73.99,
                recordedAt: F.baseDate.addingTimeInterval(Double(index)), ride: ride
            )
        }
        let data = try WalkHistoryFile.encode(fixes, exportedAt: F.baseDate, appVersion: "1.4.0")
        #expect(try WalkHistoryFile.decode(data).fixes.map(\.ride) == [4, 5, 2])
        #expect(try WalkHistoryFile.validate(data, now: F.baseDate).fixes.map(\.ride) == [4, 5, 2])

        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let raw = try #require(json["fixes"] as? [[String: Any]]).compactMap { $0["ride"] as? Int }
        #expect(raw == [4, 5, 2])
        let olderReader = { (ride: Int) in (0 ... 3).contains(ride) ? ride : 0 }
        #expect(raw.map(olderReader) == [0, 0, 2])

        let tooHigh = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"ride\":5", with: "\"ride\":6")
        #expect(tooHigh.contains("\"ride\":6"))
        #expect(try WalkHistoryFile.decode(Data(tooHigh.utf8)).fixes.map(\.ride) == [4, 0, 2])
    }

    // MARK: Walk days per zone (AC 8, A13)

    /// protects=AC 8: 03:30 Pacific falls on the walk day before in Los Angeles (before 4 a.m. there), while the
    /// same instant keyed for New York (06:30 there) is New York's own day; each zone's interval holds the
    /// instant, and its 4 a.m. start is 4 a.m. in that zone; fails_when=a key ignores the zone it is given
    /// (quietly New York), or the boundary moves; no_claim=no region uses Los Angeles until PR 2.
    @Test func aWalkDayIsKeyedInItsRegionsZone() throws {
        var pacific = Calendar(identifier: .gregorian)
        pacific.timeZone = Self.losAngeles
        let instant = try #require(pacific.date(from: DateComponents(year: 2027, month: 1, day: 15, hour: 3, minute: 30)))
        let inLosAngeles = WalkedDayKey(date: instant, in: Self.losAngeles)
        let inNewYork = WalkedDayKey(date: instant, in: .newYork)
        #expect(inLosAngeles == WalkedDayKey(value: 20270114))
        #expect(inNewYork == WalkedDayKey(value: 20270115))
        #expect(inLosAngeles.interval(in: Self.losAngeles).contains(instant))
        #expect(inNewYork.interval(in: .newYork).contains(instant))
        #expect(pacific.component(.hour, from: inLosAngeles.interval(in: Self.losAngeles).start) == 4)
        #expect(inLosAngeles.noon(in: Self.losAngeles).timeIntervalSince(inLosAngeles.noon(in: .newYork)) == 3 * 3_600)
        #expect(WalkedDayKey.calendar(in: Self.losAngeles).timeZone == Self.losAngeles)
        #expect(WalkedDayKey(calendarDate: instant, in: Self.losAngeles) == WalkedDayKey(value: 20270115))
        #expect(WalkedDayKey(value: 20270228).advanced(by: 1, in: Self.losAngeles) == WalkedDayKey(value: 20270301))
    }

    // MARK: Container (E1)

    /// protects=E1: a Streets Walked container that fails to open is reported to the telemetry sinks as one
    /// sanitized error (context "streets_walked.container", the error's type and no message or user data) and
    /// Streets Walked gets no container, as before; a container that opens is returned with nothing reported;
    /// fails_when=the failure is swallowed silently again, or a message reaches the report; no_claim=that
    /// Sentry's SDK delivers it (the sink stands in), and which real errors SwiftData throws.
    @Test func aFailedContainerOpenIsReported() throws {
        struct SchemaBroke: Error, CustomStringConvertible {
            var description: String { "store at /private/var/mobile/Containers/secret" }
        }
        let (telemetry, sink) = makeRecordingTelemetry()
        let failed = AppDelegate.openStreetsWalkedContainer(telemetry: telemetry) { throw SchemaBroke() }
        #expect(failed == nil)
        #expect(sink.reports.count == 1)
        let report = try #require(sink.reports.first)
        #expect(report.context == "streets_walked.container")
        #expect(report.errorType.hasSuffix("SchemaBroke") && report.code == nil)
        #expect(!"\(report)".contains("secret"))

        let (quiet, quietSink) = makeRecordingTelemetry()
        let opened = AppDelegate.openStreetsWalkedContainer(telemetry: quiet) { try makeInMemoryModelContainer() }
        #expect(opened != nil && quietSink.reports.isEmpty)
    }
}
