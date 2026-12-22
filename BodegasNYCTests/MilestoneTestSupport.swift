//
//  MilestoneTestSupport.swift
//  BodegasNYCTests
//
//  Shared by the milestone tests (#280 PR 1): a ledger in a file of its own
//  with a clock the test sets, the notices it sent, an actor over the corner
//  fixture grid, and walks and saved rows placed on numbered days.
//

import CoreLocation
import Foundation
import SwiftData
import Synchronization
import Testing

@testable import BodegasNYC

/// A ledger file, its clock and what it told telemetry, kept across actors so
/// a test can relaunch.
final class MilestoneBench: Sendable {
    let url: URL
    private let clock: Mutex<Date>
    private let notices = Mutex<[MilestoneNotice]>([])

    init(now: Date) {
        clock = Mutex(now)
        url = URL.temporaryDirectory
            .appending(path: "MilestoneTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "milestones.json")
    }

    func setNow(_ now: Date) { clock.withLock { $0 = now } }

    /// A new ledger over the same file, as a new process has.
    func ledger() -> MilestoneLedger {
        MilestoneLedger(url: url, now: { self.clock.withLock { $0 } }, notify: { notice in
            self.notices.withLock { $0.append(notice) }
        })
    }

    func engine() -> MilestoneEngine { MilestoneEngine(ledger: ledger()) }

    /// The ids told as new, in order.
    var told: [String] {
        notices.withLock { $0 }.flatMap { notice -> [String] in
            if case .earned(let milestones) = notice { milestones.map(\.id) } else { [] }
        }
    }

    var unreadableCount: Int {
        notices.withLock { $0 }.count { if case .unreadable = $0 { true } else { false } }
    }

    /// The file as a later launch reads it.
    func saved() throws -> MilestoneRecord {
        try JSONDecoder().decode(MilestoneRecord.self, from: Data(contentsOf: url))
    }

    func entries() throws -> [String: MilestoneEntry] {
        Dictionary(uniqueKeysWithValues: try saved().entries.map { ($0.id, $0) })
    }

    func write(_ record: MilestoneRecord) throws {
        try writeRaw(JSONEncoder().encode(record))
    }

    func writeRaw(_ data: Data) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }
}

enum MilestoneFixtures {
    private typealias F = StreetFixtures

    /// Noon in New York on day `day` (0 is 2027-01-15), and its walk day.
    static func noon(_ day: Int) -> Date { F.baseDate.addingTimeInterval(9 * 3_600 + Double(day) * 86_400) }
    static func key(_ day: Int) -> WalkedDayKey { WalkedDayKey(date: noon(day), in: .newYork) }

    /// Walks along corner blocks 100 and 300 (parallel, 80 m apart).
    static func walk100(_ day: Int) -> [WalkedPointSnapshot] {
        F.walk(from: (0, 0), to: (100, 0), startTime: noon(day).timeIntervalSince(F.baseDate))
    }

    static func walk300(_ day: Int) -> [WalkedPointSnapshot] {
        F.walk(from: (0, 80), to: (100, 80), startTime: noon(day).timeIntervalSince(F.baseDate))
    }

    /// What one of the corner grid's five Manhattan blocks earns: 20 percent
    /// of Manhattan and of the city, and the firsts.
    static let oneBlock: Set<String> = [
        "first.walked", "first.counted.1.all", "first.counted.1.1",
        "coverage.1.all.1", "coverage.1.all.5", "coverage.1.all.10",
        "coverage.1.1.1", "coverage.1.1.5", "coverage.1.1.10"
    ]

    static func actor(
        _ container: ModelContainer,
        _ engine: MilestoneEngine?,
        grid: StreetGrid = F.cornerGrid(),
        willCommit: @escaping @Sendable (BlockMatchingActor.CommitPoint) throws -> Void = { _ in }
    ) -> BlockMatchingActor {
        BlockMatchingActor(
            container: container,
            activityProvider: FakeMotionProvider(),
            loadGrid: { _ in grid },
            onGridLoadFailure: { _ in },
            willCommit: willCommit,
            milestones: engine
        )
    }

    /// An actor over both fixture regions of `RegionFixtures`.
    static func twoRegionActor(
        _ container: ModelContainer,
        _ engine: MilestoneEngine?,
        willCommit: @escaping @Sendable (BlockMatchingActor.CommitPoint) throws -> Void = { _ in }
    ) -> BlockMatchingActor {
        BlockMatchingActor(
            container: container,
            catalog: RegionFixtures.catalog,
            activityProvider: FakeMotionProvider(),
            loadGrid: { $0.id == 1 ? RegionFixtures.southGrid() : RegionFixtures.northGrid() },
            onGridLoadFailure: { _ in },
            willCommit: willCommit,
            milestones: engine
        )
    }

    /// The app's view model over `matcher`, by default `actor(_:_:)`.
    @MainActor
    static func viewModel(
        _ container: ModelContainer,
        _ engine: MilestoneEngine,
        telemetry: Telemetry = Telemetry(sinks: []),
        matcher: BlockMatchingActor? = nil,
        willCommit: @escaping @Sendable (BlockMatchingActor.CommitPoint) throws -> Void = { _ in },
        announce: @escaping @MainActor (String) -> Void = { _ in }
    ) throws -> StreetsWalkedViewModel {
        let defaults = try #require(UserDefaults(suiteName: "MilestoneTests.\(UUID().uuidString)"))
        return StreetsWalkedViewModel(
            locationPermissionClient: LocationPermissionClient(),
            modelContainer: container,
            recorder: WalkRecorder(
                modelContainer: container,
                userDefaults: defaults,
                access: { AuthorizationBox(.authorizedAlways).access },
                backend: FakeWalkBackend(),
                now: { Date() }
            ),
            userDefaults: defaults,
            motion: FakeMotionProvider(),
            matcher: matcher ?? actor(container, engine, willCommit: willCommit),
            firstCountRetryDelay: .zero,
            announce: announce,
            telemetry: telemetry
        )
    }

    // MARK: Numbers without a store

    static let full: UInt16 = 0x3FF
    /// Exactly 6 of 10 tenths, and one short of it.
    static let justWalked: UInt16 = 0b11_1111
    static let notWalked: UInt16 = 0b1_1111

    static func masks(_ ids: some Sequence<UInt32>, _ mask: UInt16 = full) -> [UInt32: UInt16] {
        Dictionary(uniqueKeysWithValues: ids.map { ($0, mask) })
    }

    /// The measures a store with these masks would be judged on.
    static func measures(
        walked: [UInt32: UInt16] = [:],
        driven: [UInt32: UInt16] = [:],
        meters: Double = 0,
        grid: StreetGrid,
        region: Region,
        directions: FreewayDirections? = nil
    ) -> MilestoneMeasures {
        MilestoneMeasures(
            summary: WalkedSummary(masks: walked, driven: driven, grid: grid, region: region),
            walkedMillimeters: MilestoneMeasures.millimeters(meters),
            driven: driven,
            freeways: FreewayStretch.all(of: grid, directions: directions),
            grid: grid,
            region: region
        )
    }

    /// `count` parallel 100 m blocks of `area` from id `first`.
    static func blocks(_ first: UInt32, _ count: Int, area: Area, freeway: Bool = false) -> [StreetGrid.Segment] {
        (0 ..< UInt32(count)).map { index in
            var segment = F.segment(first + index, [(0, Double(index) * 50), (100, Double(index) * 50)], area: area)
            segment.roadClass = freeway ? StreetGrid.freewayClass : StreetGrid.streetClass
            return segment
        }
    }

    /// Los Angeles County with 40 Lancaster and 60 county street blocks, and
    /// route 405: 20 equal freeway blocks, ids 1000 to 1009 one way and 1010
    /// to 1019 the other.
    static let county: StreetGrid = StreetGrid(
        regionID: 2,
        segments: blocks(1, 40, area: .lancaster) + blocks(101, 60, area: .losAngelesCounty)
            + (UInt32(0) ..< 20).map { index in
                var segment = F.segment(1_000 + index, [(0, 0), (100, 0)], area: .losAngelesCounty)
                segment.roadClass = StreetGrid.freewayClass
                return segment
            },
        routes: [StreetGrid.Route(id: 405, name: "I-405", physicalIDs: Array(1_000 ..< 1_020))]
    )

    /// The county's 405, one way and the other, with no side roadways.
    static let twoWays = directions(
        of: county, [(.north, Array(1_000 ..< 1_010)), (.south, Array(1_010 ..< 1_020))]
    )

    /// Direction data for `grid`'s one route, through the sidecar's parser.
    static func directions(
        of grid: StreetGrid, _ ways: [(CompassDirection, [UInt32])], auxiliary: [UInt32] = []
    ) -> FreewayDirections {
        var data = Data("MBRD".utf8)
        func append(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        append(UInt16(1))
        append(grid.datasetStamp)
        append(UInt16(grid.regionID))
        append(UInt16(1))
        append(grid.routes[0].id)
        append(UInt8(ways.count))
        for (compass, blocks) in ways {
            append(compass.rawValue)
            append(UInt32(blocks.count))
            blocks.forEach { append($0) }
        }
        append(UInt32(auxiliary.count))
        auxiliary.forEach { append($0) }
        do {
            return try FreewayDirections(data: data, grid: grid)
        } catch {
            fatalError("a fixture sidecar was refused: \(error)")
        }
    }
}
