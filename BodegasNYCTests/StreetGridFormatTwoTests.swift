//
//  StreetGridFormatTwoTests.swift
//  BodegasNYCTests
//
//  Street file format 2 (#249 spec PR 1 item 3, AC 5) and the loader by
//  region (item 6): synthetic bytes written by hand, and PR 0's real
//  Lancaster file.
//

import CryptoKit
import Foundation
import Synchronization
import Testing

@testable import BodegasNYC

struct StreetGridFormatTwoTests {
    private typealias F = StreetFixtures

    private static let segments = [
        StreetGrid.Segment(physicalID: 21, areaCode: 2, coordinates: [F.coordinate(x: 0, y: 0), F.coordinate(x: 100, y: 0)]),
        StreetGrid.Segment(
            physicalID: 22, areaCode: 1, roadClass: 1,
            coordinates: [F.coordinate(x: 0, y: 0), F.coordinate(x: 0, y: 60), F.coordinate(x: 10, y: 90)]
        )
    ]

    /// protects=format 2 parses into the header's stamp, region id and per-area counts and each segment's id,
    /// area, road class and vertices; fails_when=a field is read at the wrong offset (the road class byte
    /// shifts the vertex count by one), the region id is dropped, or a reserved freeway class is rejected;
    /// no_claim=the build script's output (the Lancaster test below).
    @Test func parsesFormatTwo() throws {
        let grid = try StreetGrid(data: F.binaryV2(segments: Self.segments, stamp: 0xDEAD_BEEF, regionID: 7))
        #expect(grid.datasetStamp == 0xDEAD_BEEF && grid.regionID == 7)
        #expect(grid.physicalIDs == [21, 22] && grid.areaCodes == [2, 1] && grid.roadClasses == [0, 1])
        #expect(grid.roadClass(for: 1) == 1 && grid.areaCode(for: 0) == 2)
        #expect(grid.blockCounts == [1: 1, 2: 1])
        let parsed = grid.polyline(for: 1)
        #expect(parsed.count == 3)
        for (got, want) in zip(parsed, Self.segments[1].coordinates) {
            #expect(abs(got.latitude - want.latitude) < 1e-5 && abs(got.longitude - want.longitude) < 1e-5)
        }
    }

    /// protects=AC 5: nine areas, a bad magic, an unknown version and a truncated segment each fail with their
    /// own `LoadError` (plus an area code a segment uses but the header lacks, and a repeated header code);
    /// fails_when=any of them parses, or two of them share an error so a report cannot tell them apart;
    /// no_claim=what the app shows for each (the existing unavailable path, unchanged).
    @Test func formatTwoFailuresAreDistinct() {
        let nine = (UInt8(1) ... 9).map { (code: $0, count: UInt32(0)) }
        let errors: [StreetGrid.LoadError?] = [
            Self.error(F.binaryV2(segments: Self.segments, areaCounts: nine)),
            Self.error(F.binaryV2(segments: Self.segments, magic: Array("MBRX".utf8))),
            Self.error(F.binaryV2(segments: Self.segments, version: 4)),
            Self.error(F.binaryV2(segments: Self.segments, truncateBy: 5))
        ]
        #expect(errors == [.tooManyAreas(9), .badMagic, .unsupportedVersion(4), .truncated])
        #expect(Set(errors.map { "\(String(describing: $0))" }).count == 4)
        #expect(Self.error(F.binaryV2(segments: Self.segments, areaCounts: [(code: 1, count: 1)])) == .badArea(2))
        #expect(Self.error(F.binaryV2(segments: Self.segments, areaCounts: [(1, 1), (1, 1)])) == .badArea(1))
        #expect(Self.error(F.binaryV2(segments: Self.segments, areaCounts: [(0, 1), (2, 1)])) == .badArea(0))
        // A format 1 magic with format 2's version, and the other way round.
        #expect(Self.error(F.binary(segments: [F.segment(1, [(0, 0), (10, 0)])], version: 2)) == .unsupportedVersion(2))
        #expect(Self.error(F.binaryV2(segments: Self.segments, version: 1)) == .unsupportedVersion(1))
        #expect(Self.error(F.binaryV2(segments: Self.segments) + Data([0])) == .countMismatch)
    }

    /// protects=PR 0's real Lancaster file (bundled until #251 PR A, kept as the test fixture
    /// `lancaster-format-2.bin`) reads through the format 2 parser: region 2, one area (code 1) of 8,484
    /// blocks, 8,484 street segments, no routes, the stamp equal to the first 4 bytes of the segment section's
    /// SHA-256 recomputed here, and the vertex box PR 0 reported; fails_when=the parser misreads a real file's
    /// header or any segment, a format 2 file stops loading once format 3 exists, or the file and its stamp
    /// drift apart; no_claim=that the blocks exist on the ground (PR 0's satellite check) or match well (PR 2).
    @Test func readsTheRealLancasterFile() throws {
        let url = try #require(Bundle(for: FakeMotionProvider.self).url(forResource: "lancaster-format-2", withExtension: "bin"))
        let data = try Data(contentsOf: url)
        #expect(data.count == 371_318)
        let grid = try StreetGrid(data: data)
        #expect(grid.regionID == 2 && grid.blockCounts == [1: 8_484] && grid.segmentCount == 8_484)
        #expect(grid.routes.isEmpty && grid.streetBlockCounts == [1: 8_484])
        #expect(grid.areaCodes.allSatisfy { $0 == 1 } && grid.roadClasses.allSatisfy { $0 == 0 })
        let headerSize = 17 + 5
        let digest = Array(SHA256.hash(data: data.dropFirst(headerSize)))
        let stamp = digest[0 ..< 4].enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) }
        #expect(grid.datasetStamp == stamp && grid.datasetStamp == 0x5434_C371)
        let box = grid.vertexBounds
        #expect(abs(box.minLongitude - -118.325172) < 1e-5 && abs(box.maxLongitude - -117.934196) < 1e-5)
        #expect(abs(box.minLatitude - 34.630947) < 1e-5 && abs(box.maxLatitude - 34.762348) < 1e-5)
    }

    /// protects=the format 1 file still reads as region 1 with road class 0 everywhere, and loading it for a
    /// region whose id it does not carry fails; fails_when=format 1 picks up a region id or road class from
    /// its bytes, or a file is accepted for the wrong region; no_claim=none beyond protects.
    @Test func formatOneIsRegionOneAndAFileMustMatchItsRegion() throws {
        let grid = try StreetGrid(data: F.binary(segments: [F.segment(1, [(0, 0), (10, 0)], area: .bronx)]))
        #expect(grid.regionID == 1 && grid.roadClasses == [0] && grid.areaCodes == [2])
        let wrong = Region(
            id: 9, name: "Elsewhere", shortName: "EL", timeZone: .newYork, bounds: Region.newYorkCity.bounds,
            center: Region.newYorkCity.center, span: 0.2, distanceStyle: .miles, streetFile: "nyc-streets", areas: []
        )
        #expect(throws: StreetGrid.LoadError.regionMismatch(1)) { try StreetGrid.load(wrong) }
    }

    /// protects=spec item 6: the loader parses each region once per process, keeps a success per region and
    /// retries a failure; fails_when=a second call re-parses, one region's grid answers for another, or a
    /// failure sticks; no_claim=the bundled loader (the real files have their own tests).
    @Test func theLoaderParsesEachRegionOnceAndRetriesFailures() throws {
        let failNext = OnceFlag()
        let segment = F.segment(1, [(0, 0), (10, 0)])
        let loader = StreetGridLoader { regionID in
            if regionID == 3, failNext.take() {
                throw StreetGrid.LoadError.truncated
            }
            return StreetGrid(datasetStamp: UInt32(regionID), regionID: regionID, segments: [segment])
        }
        let first = try loader.grid(for: 1)
        #expect(try loader.grid(for: 1) === first)
        #expect(loader.loads(for: 1) == 1)
        #expect(throws: StreetGrid.LoadError.truncated) { try loader.grid(for: 3) }
        #expect(try loader.grid(for: 3).regionID == 3)
        #expect(loader.loads(for: 3) == 2 && loader.loads(for: 2) == 0 && loader.loads == 3)
    }

    private static func error(_ data: Data) -> StreetGrid.LoadError? {
        do {
            _ = try StreetGrid(data: data)
            return nil
        } catch {
            return error as? StreetGrid.LoadError
        }
    }
}

/// True the first time it is taken, false after.
private nonisolated final class OnceFlag: Sendable {
    private let state = Mutex(true)

    func take() -> Bool {
        state.withLock { value in
            defer { value = false }
            return value
        }
    }
}
