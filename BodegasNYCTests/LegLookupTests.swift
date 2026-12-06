//
//  LegLookupTests.swift
//  BodegasNYCTests
//
//  #251 PR B2: a leg's samples are looked up through the leg's candidate
//  lists (`StreetGrid+Leg.swift`) instead of each reading its 3x3 cells.
//  Every answer must be `nearestSegment`'s, on the real street files.
//

import Foundation
import Testing

@testable import BodegasNYC

struct LegLookupTests {
    /// protects=PR B2's leg lookups: on the bundled New York and Los Angeles County files, for 800 random
    /// legs each (1,500 with `TEST_RUNNER_BODEGAS_PERF_TESTS=1`) (0 to 150 m, starting up to 40 m off a random block, one in five a freeway block, every
    /// direction), every 2 m sample's
    /// nearest block within 30 m through the leg's lookup equals `nearestSegment` for it (segment, fraction,
    /// distance and projected point, bit for bit), with every filter the matcher uses: all blocks, walking,
    /// driving with its freeway preference read in the same pass (equal to a second `nearestSegment` with
    /// the freeway filter), and a sample with no block within 30 m answers none either way;
    /// fails_when=the candidate list drops an edge a sample could match, keeps them in another order (a tie
    /// goes elsewhere), or the remembered metres along a block differ; no_claim=random legs, not recorded
    /// ones; the legs' credit is `WindowedRebuildTests` against `main`'s loop.
    @Test(arguments: [1, 2])
    func everySampleMatchesItsOwnLookup(regionID: Int) throws {
        let grid = try StreetGridLoader.shared.grid(for: regionID)
        let region = regionID == 1 ? Region.newYorkCity : Region.lancaster
        var filters: [(SegmentFilter, SegmentFilter?)] = [(.all, nil), (.walking(in: region), nil)]
        if let driving = BlockMatcher.DrivingFilters(region: region) {
            filters.append((driving.blocks, driving.freeways))
            filters.append((driving.blocks, nil))
        }
        var rng = SplitMix(state: UInt64(regionID) &* 1_009)
        var samples = 0, matched = 0, preferred = 0
        let freewayBlocks = (0 ..< grid.segmentCount).filter { grid.roadClass(for: $0) == StreetGrid.freewayClass }
        let legs = ProcessInfo.processInfo.environment["BODEGAS_PERF_TESTS"] == "1" ? 1_500 : 800
        for leg in 0 ..< legs {
            // One leg in five starts by a freeway where the file has them.
            let block = leg % 5 == 0 && !freewayBlocks.isEmpty
                ? freewayBlocks[Int.random(in: 0 ..< freewayBlocks.count, using: &rng)]
                : Int.random(in: 0 ..< grid.segmentCount, using: &rng)
            let line = grid.polyline(for: block)
            let anchor = line[Int.random(in: 0 ..< line.count, using: &rng)]
            let start = Self.offset(anchor, east: Double.random(in: -40 ... 40, using: &rng), north: Double.random(in: -40 ... 40, using: &rng))
            let angle = Double.random(in: 0 ..< 2 * .pi, using: &rng)
            let length = Double.random(in: 0 ... 150, using: &rng)
            let end = Self.offset(start, east: cos(angle) * length, north: sin(angle) * length)
            for (filter, freeways) in filters {
                var lookup = grid.legLookup(
                    from: start, to: end, within: BlockMatcher.matchRadiusMeters, filter: filter, preferring: freeways
                )
                let steps = max(1, Int((BlockMatcher.distance(start, end) / BlockMatcher.sampleSpacingMeters).rounded(.up)))
                for step in 0 ... steps {
                    let progress = Double(step) / Double(steps)
                    let sample = Coordinate(
                        latitude: start.latitude + (end.latitude - start.latitude) * progress,
                        longitude: start.longitude + (end.longitude - start.longitude) * progress
                    )
                    let found = grid.nearestSegments(to: sample, in: &lookup)
                    let expected = grid.nearestSegment(to: sample, within: BlockMatcher.matchRadiusMeters, filter: filter)
                    if found.nearest != expected { Issue.record("region \(regionID): \(sample) \(filter)") }
                    if let freeways {
                        let expectedFreeway = grid.nearestSegment(to: sample, within: BlockMatcher.matchRadiusMeters, filter: freeways)
                        if found.preferred != expectedFreeway { Issue.record("region \(regionID): freeway \(sample)") }
                        if expectedFreeway != nil { preferred += 1 }
                    }
                    samples += 1
                    if expected != nil { matched += 1 }
                }
            }
        }
        print("B2 leg lookups region \(regionID): \(samples) samples, \(matched) matched, \(preferred) with a freeway")
        #expect(matched > samples / 4 && (regionID == 1 || preferred > 0))
    }

    private static func offset(_ point: Coordinate, east: Double, north: Double) -> Coordinate {
        Coordinate(
            latitude: point.latitude + north / StreetGrid.metersPerDegreeLatitude,
            longitude: point.longitude
                + east / (cos(point.latitude * .pi / 180) * StreetGrid.metersPerDegreeLongitudeAtEquator)
        )
    }
}
