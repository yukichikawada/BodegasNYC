//
//  SharedWalkPictureRegressionTests.swift
//  BodegasNYCTests
//
//  #221 eng E8: `SharedWalkCard.drawTrail` is split into projecting (main
//  actor) and stroking (any actor) so the monthly recap's renderer shares
//  the trail rule. The contract is that the Share a Walk picture does not
//  move by a single byte: these hashes were recorded from the picture made
//  by the code before the split, on the pinned test simulator.
//

import CryptoKit
import Foundation
import MapKit
import Testing
import UIKit

@testable import BodegasNYC

@Suite
@MainActor
struct SharedWalkPictureRegressionTests {
    /// SHA-256 of the PNG before the split, without and with the estimate
    /// line (recorded 2026-12-01 on the pinned iPhone 17 Pro simulator).
    private static let recorded: [Bool: String] = [
        false: "20be36fb77179d75c2a2615be009d7372ecff641011044097f86a8c7bc269250",
        true: "f3c6f14e117b5824c476fbc80ea5e85e92124807e91427147fdaeedb1acf0ea2"
    ]

    /// protects=the Share a Walk picture (#177 DS2, DS3) for a fixture walk
    /// over every block of the corner grid, drawn over the flat snapshotter,
    /// is byte-identical to the PNG the code made before #221 split the
    /// trail drawing, with and without the estimate line; fails_when=any
    /// pixel, the size, the colour space or the PNG encoding of the picture
    /// differs; no_claim=MapKit's real tiles (the flat stub stands in), other
    /// simulator runtimes or devices (the hashes are the pinned device's;
    /// text rasterising may differ elsewhere).
    @Test(arguments: [false, true])
    func pictureIsByteIdenticalAfterTheTrailSplit(isEstimate: Bool) async throws {
        let walk = SharedWalk(
            firstDay: WalkedDayKey(value: 20261103),
            lastDay: WalkedDayKey(value: 20261109),
            blockIDs: [100, 200, 201, 300, 400],
            meters: 3_380,
            newCount: 2,
            isEstimate: isEstimate
        )
        let runs = WalkedOverlay.runs(walkedIDs: walk.blockIDs, grid: StreetFixtures.cornerGrid())
        let result = await SharedWalkCard.make(walk: walk, runs: runs, snapshotter: UITestFixtures.FlatWalkSnapshotter())
        guard case .picture(let picture) = result else {
            Issue.record("the flat snapshot made no picture")
            return
        }
        let hash = SHA256.hash(data: picture.png).map { String(format: "%02x", $0) }.joined()
        print("SharedWalkCard PNG SHA-256, estimate \(isEstimate): \(hash)")
        #expect(hash == Self.recorded[isEstimate], "the picture changed: \(hash)")
    }
}
