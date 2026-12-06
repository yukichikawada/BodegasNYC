//
//  BayAreaTestSupport.swift
//  BodegasNYCTests
//
//  Real Bay Area blocks for #252 PR B's tests, found in
//  `bay-area-streets.bin` (stamp 1922283487) by `build/qa/252/prb/bay_find.py`
//  in the PR's worktree: straight chains of consecutive street blocks that
//  turn under 10 degrees at each junction, and one I-880 carriageway. A
//  made-up walk and drive along each, matched by the app's matcher built -O
//  for the Mac (`build/qa/252/prb/harness`), credited exactly the chain; the
//  tests that use them check it again here.
//

import Foundation

@testable import BodegasNYC

enum BayAreaFixtures {
    /// The Bay Area grid, parsed once for this process.
    static func grid() throws -> StreetGrid { try StreetGridLoader.shared.grid(for: Region.bayArea.id) }

    /// San Francisco (area 1): ten blocks of one Sunset avenue, 2,066 m,
    /// from 37.76038 N, -122.50700, every block 206 to 208 m.
    static let sanFranciscoStreet: [UInt32] = [
        192_276_821, 192_276_916, 192_276_921, 192_276_925, 192_276_950,
        192_276_954, 192_276_963, 192_276_967, 192_277_064, 192_277_069
    ]

    /// Castro Valley (area 2): six blocks, 742 m, from 37.70995 N,
    /// -122.09249, blocks of 68 to 251 m.
    static let castroValleyStreet: [UInt32] = [
        125_014_315, 125_014_323, 125_014_986, 125_038_791, 125_014_990, 639_858_707
    ]

    /// Oakland (area 3, the Bay Area outside its listed cities): eight
    /// blocks, 837 m, from 37.81592 N, -122.25679, blocks of 92 to 142 m.
    static let oaklandStreet: [UInt32] = [
        125_000_476, 125_000_495, 125_000_497, 125_000_503,
        125_000_504, 125_000_508, 125_000_509, 125_000_975
    ]

    /// I-880 in Oakland, five blocks of one carriageway, 3,274 m, in order,
    /// from 37.80165 N, -122.28318.
    static let freewayCarriageway: [UInt32] = [124_996_857, 637_702_989, 124_997_338, 125_001_048, 641_384_233]

    /// I-880's blocks within 120 m of a midpoint of `freewayCarriageway`
    /// that are not on it: the other direction's carriageway.
    static let oppositeCarriageway: [UInt32] = [
        606_097_037, 606_178_816, 606_801_715, 617_286_569, 637_703_236, 637_703_396, 641_383_849
    ]

    /// The file's street blocks per area (its freeways are in no total):
    /// San Francisco 15,201, Castro Valley 2,238, the rest 199,398.
    static let streetBlocks: [UInt8: Int] = [1: 15_201, 2: 2_238, 3: 199_398]
}
