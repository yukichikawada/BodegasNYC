//
//  NeighborhoodLedgerTests.swift
//  BodegasNYCTests
//
//  Neighborhood milestones found by real passes and kept in the ledger (#297
//  PR 1): old and new by date, what 1.5.0 wrote, Clear History, and a sidecar
//  that is missing, of another street file or without a name.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct NeighborhoodLedgerTests {
    private typealias F = StreetFixtures
    private typealias M = MilestoneFixtures
    private typealias N = NeighborhoodFixtures

    // MARK: Old and new

    /// protects=criteria 5 and 6 with E9: on the update's first pass a tier of an earlier walk day is recorded seen
    /// and celebrated with its own day and never returned, while one of that same day is new, returned once and not
    /// again by later passes or a relaunch; the reveal stays as it was (DS10); fails_when=history celebrates, the
    /// first day itself is old, a tier is told twice or an old one brings the reveal card; no_claim=a phone's history.
    @Test func theUpdateRecordsHistorySilently() async throws {
        let container = try makeInMemoryModelContainer()
        let bench = MilestoneBench(now: M.noon(0))
        let before = M.actor(container, N.engine(bench, nil))
        _ = await before.catchUp()
        bench.setNow(M.noon(4))
        try F.seed(M.walk100(4), in: container.mainContext)
        _ = await before.catchUp()
        let told = bench.told
        #expect(Set(told) == M.oneBlock)

        bench.setNow(M.noon(6))
        try F.seed(M.walk300(6), in: container.mainContext)
        let updated = M.actor(container, N.engine(bench))
        _ = await updated.catchUp()

        let entries = try bench.entries()
        let quarter = try #require(entries[N.id("25")])
        #expect(quarter.day == M.key(4) && quarter.isDayKnown && quarter.seen && quarter.celebrated)
        let half = try #require(entries[N.id("50")])
        #expect(half.day == M.key(6) && half.isDayKnown && !half.seen && !half.celebrated)
        #expect(entries[N.id("75")] == nil)
        let new = bench.told.dropFirst(told.count).filter { $0.hasPrefix("neighborhood.") }
        #expect(new == [N.id("50")])
        let record = try bench.saved()
        #expect(record.reveal == .none && record.neighborhoodsFirstRanAt == M.noon(6))
        #expect(record.neighborhoodRegionsEvaluated == [1] && record.firstRanAt == M.noon(0))

        let all = bench.told
        bench.setNow(M.noon(8))
        _ = await updated.catchUp()
        _ = await M.actor(container, N.engine(bench)).catchUp()
        #expect(bench.told == all)
        #expect(try bench.saved() == record)
    }

    /// protects=E9's rule by itself: dated, a tier is old before the day neighborhoods first ran, not on it, whatever
    /// Milestones' own first day; undated, only at their first evaluation in the region; the other families keep
    /// their own rule; fails_when=either date stands in for the other; no_claim=which days a store holds.
    @Test func whatIsOld() throws {
        var record = MilestoneRecord(firstRanAt: M.noon(2), regionsWithMasksAtFirstRun: [])
        record.evaluatedRegions = [1]
        record.neighborhoodsFirstRanAt = M.noon(6)
        let half = try #require(MilestoneCatalog.milestone(id: N.id("50")))
        let borough = try #require(MilestoneCatalog.milestone(id: "coverage.1.1.50"))
        func isOld(_ milestone: Milestone, _ day: Int?) -> Bool {
            record.isOld(milestone, earnedOn: day.map(M.key), in: .newYorkCity)
        }
        #expect([1, 5, 6, 7].map { isOld(half, $0) } == [true, true, false, false])
        #expect([1, 2, 5].map { isOld(borough, $0) } == [true, false, false])
        #expect(isOld(half, nil) && !isOld(borough, nil))
        record.neighborhoodRegionsEvaluated = [1]
        #expect(!isOld(half, nil))
    }

    /// protects=a new install's first walk: its neighborhood tier is new, even with the walk days before the pass that
    /// finds it; fails_when=the neighborhoods' first run is taken as the pass that found them and a new user's first
    /// tier is swallowed; no_claim=an install whose ledger could not be read.
    @Test func aNewInstallsFirstTierIsNew() async throws {
        let container = try makeInMemoryModelContainer()
        let bench = MilestoneBench(now: M.noon(0))
        let actor = M.actor(container, N.engine(bench))
        _ = await actor.catchUp()
        bench.setNow(M.noon(3))
        try F.seed(M.walk100(2), in: container.mainContext)
        _ = await actor.catchUp()
        #expect(bench.told.contains(N.id("25")))
        #expect(try bench.entries()[N.id("25")]?.seen == false)
    }

    // MARK: Files of other builds

    /// protects=E2 and criterion 9: a file as 1.5.0 writes it, frozen as text, decodes with every entry and state, and
    /// the new fields read as never judged; fails_when=a new stored field must be in the file, so every update would
    /// find the ledger unreadable; no_claim=files of builds before 1.5.0.
    @Test func aFileOf150Decodes() throws {
        let file = """
            {"entries":[{"celebrated":true,"earnedDay":20261101,"id":"coverage.1.1.10","isDayKnown":true,\
            "recordedAt":817000000.5,"seen":true},{"celebrated":false,"earnedDay":20261212,"id":"freeway.2.405",\
            "isDayKnown":false,"recordedAt":818000000,"seen":false}],"evaluatedRegions":[1,2],"firstRanAt":816900000,\
            "regionsWithMasksAtFirstRun":[1],"reveal":"shown","version":1}
            """
        let record = try JSONDecoder().decode(MilestoneRecord.self, from: Data(file.utf8))
        #expect(record.entries == [
            MilestoneEntry(
                id: "coverage.1.1.10", earnedDay: 20261101, recordedAt: Date(timeIntervalSinceReferenceDate: 817_000_000.5),
                seen: true, celebrated: true
            ),
            MilestoneEntry(
                id: "freeway.2.405", earnedDay: 20261212, isDayKnown: false,
                recordedAt: Date(timeIntervalSinceReferenceDate: 818_000_000)
            )
        ])
        #expect(record.evaluatedRegions == [1, 2] && record.regionsWithMasksAtFirstRun == [1])
        #expect(record.reveal == .shown && !record.isClearing)
        #expect(record.neighborhoodsFirstRanAt == nil && record.neighborhoodRegionsEvaluated.isEmpty)
        #expect(record.earned().count == 2)
    }

    /// protects=criterion 9's other way and E4: neighborhood entries stay in the file and are not shown where the
    /// region has no neighborhoods, its sidecar is missing, or the code has no name; criterion 21: with the real one
    /// they are shown and named with no street file read; fails_when=an entry is dropped, or shown as a code;
    /// no_claim=a build without this family (unknown ids, `MilestonePassTests`).
    @Test func anUnnamedNeighborhoodIsKeptAndNotShown() throws {
        var record = MilestoneRecord(firstRanAt: M.noon(0))
        record.neighborhoodsFirstRanAt = M.noon(0)
        record.neighborhoodRegionsEvaluated = [1]
        for id in ["coverage.1.1.10", N.id("50"), N.id("50", "ZZ9999")] {
            record.entries.append(MilestoneEntry(id: id, earnedDay: 20261101, recordedAt: M.noon(0)))
        }
        let read = try JSONDecoder().decode(MilestoneRecord.self, from: JSONEncoder().encode(record))
        #expect(read == record && read.entries.count == 3)
        for file in [nil, "no-such-neighborhoods"] {
            let catalog = N.catalog(neighborhoodFile: file)
            #expect(read.earned(in: catalog).map(\.id) == ["coverage.1.1.10"])
            #expect(read.unseen(in: catalog).count == 1 && read.uncelebrated(in: catalog).count == 1)
        }
        #expect(Set(read.earned().map(\.id)) == ["coverage.1.1.10", N.id("50")])

        // Los Angeles alone has numbers, as when only its street file is loaded.
        let snapshot = MilestoneSnapshot(earned: read.earned(), regions: [2: .init(measures: .init())])
        let offer = try #require(MilestoneOffer(snapshot, limitedTo: [N.id("50")]))
        #expect(offer.title() == "Walked half of Greenwich Village.")
    }

    /// protects=criterion 7: with no sidecar, or one of another street file, a pass finds exactly the milestones it
    /// found before, no neighborhood is earned or next, one earned earlier stays in the file unshown, and neither new
    /// field is written, so a good sidecar later still has its silent first run; fails_when=a refused sidecar
    /// loses a milestone or shows one with no number; no_claim=each way a file is refused (`NeighborhoodsTests`).
    @Test(arguments: [false, true]) func aBadSidecarChangesNothing(isStale: Bool) async throws {
        let container = try makeInMemoryModelContainer()
        let bench = MilestoneBench(now: M.noon(0))
        var kept = MilestoneRecord(firstRanAt: M.noon(0))
        kept.entries = [MilestoneEntry(id: N.id("25", N.westVillage), earnedDay: 20261101, recordedAt: M.noon(0))]
        try bench.write(kept)
        let stale = N.neighborhoods([N.village: [100, 300]], grid: F.cornerGrid(), stamp: 9)
        let actor = M.actor(container, N.engine(bench, isStale ? stale : nil))
        try F.seed(M.walk100(3), in: container.mainContext)
        bench.setNow(M.noon(3))
        _ = await actor.catchUp()

        #expect(Set(bench.told) == M.oneBlock)
        let record = try bench.saved()
        #expect(record.entries.count == M.oneBlock.count + 1)
        #expect(record.neighborhoodsFirstRanAt == nil && record.neighborhoodRegionsEvaluated.isEmpty)
        let snapshot = try #require(await actor.milestoneSnapshot())
        #expect(snapshot.earned.allSatisfy { $0.milestone.family != .neighborhood })
        #expect(snapshot.earned.count == M.oneBlock.count)
        #expect(snapshot.regions[1]?.next.contains { $0.milestone.family == .neighborhood } == false)
    }

    // MARK: Clear History

    /// protects=criterion 8: Clear History leaves no neighborhood entry and neither field, and the tier is earned
    /// again as new by a walk after it, though the pass that finds it runs two days later; fails_when=an entry or a
    /// date survives, or the new walk is taken for history; no_claim=a real crash between the steps
    /// (`MilestoneClearTests`).
    @Test func clearHistoryForgetsNeighborhoods() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(1), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(4))
        let viewModel = try M.viewModel(container, N.engine(bench))
        await viewModel.refreshWalkedBlocks()
        #expect(try bench.entries()[N.id("25")]?.seen == true)

        try await viewModel.clearHistory(at: M.noon(4))
        #expect(try bench.saved() == MilestoneRecord(firstRanAt: M.noon(4)))
        let file = try #require(String(data: Data(contentsOf: bench.url), encoding: .utf8))
        #expect(!file.contains("eighborhood"))

        bench.setNow(M.noon(6))
        try F.seed(M.walk300(4), in: container.mainContext)
        await viewModel.refreshWalkedBlocks()
        let entry = try #require(try bench.entries()[N.id("25")])
        #expect(entry.day == M.key(4) && !entry.seen && !entry.celebrated)
        #expect(bench.told.contains(N.id("25")))
    }

    /// protects=telemetry: a neighborhood's event has its family and size and nothing else, so no name or code leaves
    /// the phone; fails_when=either is a property; no_claim=the vendors' own properties.
    @Test func telemetryNamesNoNeighborhood() {
        let (telemetry, sink) = makeRecordingTelemetry()
        telemetry.report(.earned(MilestoneCatalog.neighborhood(N.subject())))
        #expect(sink.events.map(\.name) == Array(repeating: "milestone_earned", count: 4))
        #expect(sink.events.map(\.properties) == ["small", "big", "small", "big"].map {
            ["family": .string("neighborhood"), "size": .string($0)]
        })
    }
}
