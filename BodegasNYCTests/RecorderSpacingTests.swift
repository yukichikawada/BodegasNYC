//
//  RecorderSpacingTests.swift
//  BodegasNYCTests
//
//  The recorder thins at speed (#251 eng E2): one fix per 45 m when the
//  fix's own `CLLocation.speed` is above 7 m/s, 15 m otherwise, a negative
//  (invalid) speed counting as slow, in every region.
//

import CoreLocation
import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct RecorderSpacingTests {
    private static let now = Date(timeIntervalSince1970: 1_900_000_000)

    /// protects=E2's rule on its own: at 6 m/s (and exactly 7) and with a negative speed a fix 15 m from the
    /// last saved one is kept and 14.99 m is not; at 8 and 30 m/s 45 m is kept and 44.99 m (and 15 m) is not;
    /// the first fix after launch is always kept; fails_when=spacing is 45 m when slow or invalid, or 15 m when
    /// fast, or the boundaries are off; no_claim=what CoreLocation reports as speed on a real drive.
    @Test func spacingFollowsTheFixesSpeed() {
        for speed in [6.0, 7, -1] {
            #expect(WalkRecorder.keepsFix(distanceFromLastSaved: 15, speed: speed), "\(speed)")
            #expect(!WalkRecorder.keepsFix(distanceFromLastSaved: 14.99, speed: speed), "\(speed)")
        }
        for speed in [8.0, 30] {
            #expect(WalkRecorder.keepsFix(distanceFromLastSaved: 45, speed: speed), "\(speed)")
            #expect(!WalkRecorder.keepsFix(distanceFromLastSaved: 44.99, speed: speed), "\(speed)")
            #expect(!WalkRecorder.keepsFix(distanceFromLastSaved: 15, speed: speed), "\(speed)")
        }
        #expect(WalkRecorder.keepsFix(distanceFromLastSaved: nil, speed: 30))
    }

    private static func fix(north meters: Double, speed: CLLocationSpeed) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(
                latitude: WalkFixes.origin.latitude + meters / WalkFixes.metersPerDegree,
                longitude: WalkFixes.origin.longitude
            ),
            altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10, course: 0, speed: speed, timestamp: now
        )
    }

    /// protects=E2 through the recorder: each delivered fix's own speed picks its spacing, so at 8 and 30 m/s
    /// fixes 20 and 44 m on are dropped and 46 m on is saved, while at 6 m/s and with an invalid speed 14 m on
    /// is dropped and 16 m on saved; fails_when=the recorder ignores `CLLocation.speed`, or reads it from the
    /// wrong fix; no_claim=the live CoreLocation stream (a scripted backend stands in for it).
    @Test(arguments: [(6.0, [0.0, 14, 16], 2), (-1, [0, 14, 16], 2), (8, [0, 20, 44, 46], 2), (30, [0, 20, 44, 46, 92], 3)])
    func theRecorderSavesByEachFixesSpeed(speed: Double, offsets: [Double], saved: Int) async throws {
        let container = try makeInMemoryModelContainer()
        let defaults = try #require(UserDefaults(suiteName: "RecorderSpacingTests.\(UUID().uuidString)"))
        let backend = FakeWalkBackend()
        let auth = AuthorizationBox(.authorizedAlways)
        let recorder = WalkRecorder(
            modelContainer: container,
            userDefaults: defaults,
            access: { auth.access },
            backend: backend,
            now: { Self.now },
            saveContext: { try $0.save() }
        )
        try recorder.start()
        let target = recorder.handledUpdateCount + offsets.count
        backend.send(offsets.map { Self.fix(north: $0, speed: speed) })
        await waitUntil { recorder.handledUpdateCount >= target }
        #expect(try container.mainContext.fetchCount(FetchDescriptor<WalkedPoint>()) == saved, "\(speed) m/s")
        recorder.stop()
    }
}
