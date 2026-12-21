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
    /// protects=PR B2's leg lookups and #278 AC 5: on the bundled New York and Los Angeles County files, for
    /// 800 random legs each (1,500 with `TEST_RUNNER_BODEGAS_PERF_TESTS=1`) (0 to 150 m, starting up to 40 m
    /// off a random block, one in five a freeway block, every direction), every 2 m sample's
    /// nearest block within 30 m through the leg's lookup equals `nearestSegment` for it (segment, fraction,
    /// distance and projected point, bit for bit), with every filter the matcher uses: all blocks, walking,
    /// driving with its freeway preference read in the same pass and the leg's direction check (equal to
    /// `nearestSegment` with the same heading, the freeway answer to a second one with the freeway filter),
    /// driving with neither, and a sample with no block within 30 m answers none either way; on the county file
    /// the direction check changes some answers (it is exercised); fails_when=the candidate list drops an edge
    /// a sample could match, keeps them in another order (a tie goes elsewhere), judges an edge's direction
    /// differently from `nearestSegment`, or the remembered metres along a block differ; no_claim=random legs,
    /// not recorded ones; the legs' credit is `WindowedRebuildTests` against `main`'s loop.
    @Test(arguments: [1, 2])
    func everySampleMatchesItsOwnLookup(regionID: Int) throws {
        let grid = try StreetGridLoader.shared.grid(for: regionID)
        let region = regionID == 1 ? Region.newYorkCity : Region.lancaster
        // The matcher's walking and driven lookups, and two more.
        var lookups = [Lookup(filter: .all), Lookup(filter: .walking(in: region))]
        if let driving = BlockMatcher.DrivingFilters(region: region) {
            lookups.append(Lookup(filter: driving.blocks, freeways: driving.freeways, checksDirection: true))
            lookups.append(Lookup(filter: driving.blocks))
        }
        var rng = SplitMix(state: UInt64(regionID) &* 1_009)
        var counts = Counts(region: regionID)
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
            for lookup in lookups {
                Self.check(from: start, to: end, lookup, grid: grid, counts: &counts)
            }
        }
        print("B2 leg lookups region \(regionID): \(counts.samples) samples, \(counts.matched) matched, "
            + "\(counts.preferred) with a freeway, \(counts.turned) answered otherwise by the direction check")
        #expect(counts.matched > counts.samples / 4 && (regionID == 1 || (counts.preferred > 0 && counts.turned > 0)))
    }

    /// One lookup the matcher makes: a filter, the freeway filter preferred with it, and whether the leg's
    /// direction is checked (#278).
    private struct Lookup {
        var filter: SegmentFilter
        var freeways: SegmentFilter?
        var checksDirection = false
    }

    private struct Counts {
        let region: Int
        var samples = 0, matched = 0, preferred = 0, turned = 0
    }

    /// Every sample of the leg `start` to `end`, through the leg's lookup and through `nearestSegment`.
    private static func check(
        from start: Coordinate, to end: Coordinate, _ lookup: Lookup, grid: StreetGrid, counts: inout Counts
    ) {
        let region = counts.region
        let radius = BlockMatcher.matchRadiusMeters
        let heading = lookup.checksDirection ? BlockMatcher.drivenHeading(from: start, to: end) : nil
        var legLookup = grid.legLookup(
            from: start, to: end, within: radius, filter: lookup.filter, preferring: lookup.freeways, heading: heading
        )
        let steps = max(1, Int((BlockMatcher.distance(start, end) / BlockMatcher.sampleSpacingMeters).rounded(.up)))
        for step in 0 ... steps {
            let progress = Double(step) / Double(steps)
            let sample = Coordinate(
                latitude: start.latitude + (end.latitude - start.latitude) * progress,
                longitude: start.longitude + (end.longitude - start.longitude) * progress
            )
            let found = grid.nearestSegments(to: sample, in: &legLookup)
            let expected = grid.nearestSegment(to: sample, within: radius, filter: lookup.filter, heading: heading)
            if found.nearest != expected { Issue.record("region \(region): \(sample) \(lookup.filter)") }
            if let freeways = lookup.freeways {
                let expectedFreeway = grid.nearestSegment(
                    to: sample, within: radius, filter: freeways, heading: heading
                )
                if found.preferred != expectedFreeway { Issue.record("region \(region): freeway \(sample)") }
                if expectedFreeway != nil { counts.preferred += 1 }
            }
            if heading != nil, expected != grid.nearestSegment(to: sample, within: radius, filter: lookup.filter) {
                counts.turned += 1
            }
            counts.samples += 1
            if expected != nil { counts.matched += 1 }
        }
    }

    private static func offset(_ point: Coordinate, east: Double, north: Double) -> Coordinate {
        Coordinate(
            latitude: point.latitude + north / StreetGrid.metersPerDegreeLatitude,
            longitude: point.longitude
                + east / (cos(point.latitude * .pi / 180) * StreetGrid.metersPerDegreeLongitudeAtEquator)
        )
    }
}
