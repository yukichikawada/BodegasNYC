//
//  StreetGridIdentityTests.swift
//  BodegasNYCTests
//
//  #251 PR A2 changes how `StreetGrid` holds its arrays (memory), not what
//  it answers. This holds each grid to the answers `main`'s grid gave at
//  8c59d99, recorded in `Fixtures/grid-results/` by this same test with
//  `TEST_RUNNER_BODEGAS_WRITE_GRID_RESULTS=<directory>` set (it then writes
//  one file per grid there instead of checking).
//

import Foundation
import Testing

@testable import BodegasNYC

struct StreetGridIdentityTests {
    struct Subject: CustomTestStringConvertible, Sendable {
        var tag: UInt8
        var name: String
        var queries: Int
        var filters: [SegmentFilter]
        var maskAreas: [[Area]]

        var testDescription: String { name }

        func grid() throws -> StreetGrid {
            switch tag {
            case 1: return try StreetGridLoader.shared.grid(for: Region.newYorkCity.id)
            case 2: return try StreetGridLoader.shared.grid(for: Region.lancaster.id)
            default:
                let url = try #require(
                    Bundle(for: FakeMotionProvider.self).url(forResource: "lancaster-format-2", withExtension: "bin")
                )
                return try StreetGrid(data: Data(contentsOf: url))
            }
        }
    }

    static let subjects = [
        Subject(
            tag: 1, name: "New York City", queries: 20_000,
            filters: [
                .all, SegmentFilter(areaCodes: [1], roadClasses: [0]),
                .all, SegmentFilter(areaCodes: [3, 4], roadClasses: [0])
            ],
            maskAreas: [Region.newYorkCity.areas] + Region.newYorkCity.areas.map { [$0] }
        ),
        Subject(
            tag: 2, name: "Los Angeles County", queries: 20_000,
            filters: [
                // What `.walking(in: .lancaster)` was when the results were recorded (Lancaster's streets);
                // #251 PR B made the county walk too, so the recorded filter is spelled out.
                .all, SegmentFilter(areaCodes: [1], roadClasses: [0]),
                SegmentFilter(areaCodes: [2], roadClasses: [0]), SegmentFilter(areaCodes: [1, 2], roadClasses: [1])
            ],
            maskAreas: [Region.lancaster.areas, [.lancaster], [.losAngelesCounty]]
        ),
        Subject(
            tag: 3, name: "lancaster-format-2", queries: 2_000,
            filters: [.all, .walking(in: .lancaster)],
            maskAreas: [[.lancaster]]
        )
    ]

    private static func fileName(_ subject: Subject) -> String { "grid-results-\(subject.tag)" }

    /// protects=#251 PR A2's promise (eng A10) that holding the grid in less memory changes no answer: for
    /// New York, the county file and `main`'s Lancaster-only file, 42,000 seeded nearest-block queries (exact
    /// vertices where blocks tie, points pushed off edges, points near vertices, points anywhere; radius 30 m
    /// and 15 m; unfiltered, walking-only, one-area and freeway-only filters) return the block, fraction bits
    /// and distance bits `main` returned, and the snapped coordinates, every block's polyline and length bits,
    /// the id lookup, the vertex bounds and the area masks digest to `main`'s SHA-256;
    /// fails_when=any of those differs in one bit (a coordinate read as Float where `main` read the widened
    /// Double, a length summed in another order, a different tie winner, a cell index that drops an edge);
    /// no_claim=queries outside the recorded set, `BlockMatcher`'s run-level rules (its own suites), or
    /// that `main`'s answers were right (only that they are unchanged).
    @Test(arguments: subjects)
    func answersAreBitForBitMains(_ subject: Subject) throws {
        let grid = try subject.grid()
        let got = GridResults.record(
            grid: grid, tag: subject.tag, count: subject.queries, filters: subject.filters, maskAreas: subject.maskAreas
        )
        if let directory = ProcessInfo.processInfo.environment["BODEGAS_WRITE_GRID_RESULTS"] {
            let url = URL(filePath: directory).appending(path: Self.fileName(subject) + ".bin")
            try GridResults.encode([got]).write(to: url)
            print("GRID-RESULTS wrote \(url.path) hits=\(got.records.count { $0.segment != GridResults.none })")
            return
        }
        let url = try #require(
            Bundle(for: FakeMotionProvider.self).url(forResource: Self.fileName(subject), withExtension: "bin")
        )
        let want = try #require(try GridResults.decode(Data(contentsOf: url)).first)
        #expect(got.tag == want.tag && got.records.count == want.records.count)
        let differing = zip(got.records, want.records).enumerated().filter { $0.element.0 != $0.element.1 }
        let first = differing.prefix(3).map { "\($0.offset): \($0.element.0) vs \($0.element.1)" }
        #expect(differing.isEmpty, "\(differing.count) of \(want.records.count) queries differ; first \(first)")
        #expect(got.gridDigest == want.gridDigest, "polylines, lengths, id lookup, bounds or area masks differ")
        #expect(got.snapDigest == want.snapDigest, "snapped coordinates differ")
        // The sample must exercise matches and misses both, or it proves little.
        let hits = want.records.count { $0.segment != GridResults.none }
        #expect(hits > want.records.count / 4 && hits < want.records.count)
    }
}
