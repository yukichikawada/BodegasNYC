import Foundation
import os
import SwiftData

/// What a matching actor needs to find milestones (#280): where they are
/// kept, and which way each freeway block runs, where that is known.
nonisolated struct MilestoneEngine: Sendable {
    let ledger: MilestoneLedger
    /// Read once per region, when its grid is first evaluated (#280 PR 0
    /// fills it in; a file that does not match the grid gives `none`, E5).
    var directions: @Sendable (StreetGrid) -> FreewayDirections = { _ in .none }
}

/// What the actor keeps in memory between passes for milestones.
nonisolated struct MilestoneCache {
    /// One region's milestones and the last numbers they were judged on.
    nonisolated struct RegionState {
        let milestones: [Milestone]
        let freeways: [FreewayStretch]
        var measures = MilestoneMeasures()
        /// The summary `measures` came from (`WalkedSummary.runsVersion`).
        var runsVersion: Int?
        /// The store's rebuilds and backfills when its days were last
        /// derived: more since then, and every day is derived again (E4).
        var derivedAt = 0
    }

    var regions: [Int: RegionState] = [:]
}

// Milestones (#280): found right after a pass, in its job, off the main
// actor. A pass that crosses nothing compares numbers already in memory; the
// day rows are read only for a milestone newly reached, or after a rebuild.
extension BlockMatchingActor {
    /// `runPass()`, then its milestones. The ledger is opened first, so its
    /// first run knows which regions had masks before this pass (owner D1).
    /// A Clear History from here on moves the generation, and nothing this
    /// pass finds is written (D3).
    func runPassFindingMilestones() async -> Outcome {
        let startGeneration = generation
        let isCurrent: @Sendable () -> Bool = { self.generation == startGeneration }
        await openLedger(isCurrent: isCurrent)
        let outcome = await runPass()
        WalkedPassProfile.mark("pass")
        if case .updated = outcome { await findMilestones(isCurrent: isCurrent) }
        WalkedPassProfile.mark("milestones")
        return outcome
    }

    /// The last numbers `regionID`'s milestones were judged on, for "next
    /// up" (`MilestoneStep.next`); `nil` until a pass has evaluated it. Like
    /// `areaMask(regionID:)`, read without queueing behind a pass and with
    /// no fetch (eng E14).
    func milestoneMeasures(regionID: Int) -> MilestoneMeasures? {
        guard let state = milestoneCache.regions[regionID], state.runsVersion != nil else { return nil }
        return state.measures
    }

    /// The next milestone of each place, started freeway and distance of
    /// `regionID`, in the catalog's order; empty until a pass has evaluated
    /// it.
    func nextMilestones(regionID: Int) async -> [MilestoneStep] {
        guard let milestones, let state = milestoneCache.regions[regionID],
              let measures = milestoneMeasures(regionID: regionID) else { return [] }
        let earned = Set(await milestones.ledger.record()?.entries.map(\.id) ?? [])
        return MilestoneStep.next(among: state.milestones, measures: measures, earned: earned)
    }

    /// Clear History's part, in the queue (owner D3): the ledger goes again,
    /// after any pass queued before it, and may be written from here on;
    /// then the cache clear, and the numbers "next up" reads, at nothing.
    func runClearWithMilestones() async -> Outcome {
        await milestones?.ledger.finishClear()
        let outcome = runClear()
        if milestones != nil {
            for store in stores.values { _ = try? refreshedMilestones(of: store) }
        }
        return outcome
    }

    // MARK: Finding

    private func openLedger(isCurrent: @Sendable () -> Bool) async {
        guard let milestones, await milestones.ledger.record() == nil else { return }
        do {
            let regions = try WalkedBlockStore.regionsWithMasks(in: container)
            _ = await milestones.ledger.open(regionsWithMasks: regions, isCurrent: isCurrent)
        } catch {
            // No first run without knowing what came before: the next pass asks again.
            WalkRecorder.logger.error("milestones: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Judges every loaded region and writes what is new, in one write. A
    /// failure (a read, the seam, the write) leaves the ledger as it was,
    /// and the next pass finds the same again.
    private func findMilestones(isCurrent: @escaping @Sendable () -> Bool) async {
        guard let milestones, let record = await milestones.ledger.record() else { return }
        var changes = MilestoneChanges()
        var derived: [Int: Int] = [:]
        do {
            for (id, store) in stores.sorted(by: { $0.key < $1.key }) where isCurrent() {
                try judge(store, against: record, into: &changes)
                derived[id] = store.dayDerivations
            }
            guard isCurrent() else { return }
            if changes != MilestoneChanges() {
                try willCommit(.milestones)
                guard await milestones.ledger.commit(changes, isCurrent: isCurrent) else { return }
            }
        } catch {
            WalkRecorder.logger.error("milestones: \(error.localizedDescription, privacy: .public)")
            return
        }
        for (id, count) in derived { milestoneCache.regions[id]?.derivedAt = count }
    }

    private func judge(
        _ store: WalkedBlockStore,
        against record: MilestoneRecord,
        into changes: inout MilestoneChanges
    ) throws {
        let region = store.region
        let state = try refreshedMilestones(of: store)
        let kept = Set(record.entries.map(\.id))
        let reached = (state.milestones + MilestoneCatalog.anywhere).filter { $0.isReached(in: state.measures) }
        let new = reached.filter { !kept.contains($0.id) }
        // After a rebuild, or at the region's first evaluation (a first
        // walked block kept from another region may be older here), the kept
        // ones are dated again (E4).
        let isFirst = !record.evaluatedRegions.contains(region.id)
        let again = isFirst || state.derivedAt != store.dayDerivations
            ? reached.filter { kept.contains($0.id) } : []
        if isFirst { changes.evaluatedRegions.insert(region.id) }
        guard !(new.isEmpty && again.isEmpty) else { return }
        // Read here and not kept: a crossing is rare, and the day rows are
        // the largest thing a store can hold (eng O4). No rows, no days.
        let rows = try store.dayRows()
        WalkedPassProfile.mark("milestones: day rows")
        let days = rows.map {
            MilestoneReplay.days(
                of: new + again, rows: $0, grid: store.grid, region: region, freeways: state.freeways
            )
        } ?? [:]
        WalkedPassProfile.mark("milestones: replay")
        for milestone in again {
            guard let day = days[milestone.id],
                  let entry = record.entries.first(where: { $0.id == milestone.id }),
                  day < entry.day || (day == entry.day && !entry.isDayKnown) else { continue }
            changes.days[milestone.id] = min(day, changes.days[milestone.id] ?? day)
        }
        for milestone in new {
            changes.add(milestone, on: days[milestone.id], in: region, record: record, now: ledgerNow)
        }
    }

    private var ledgerNow: Date { milestones?.ledger.now() ?? Date() }

    /// The region's milestones with the saved numbers, worked out again only
    /// when its summary moved; the distance is summed each time (a walk on
    /// blocks already walked moves nothing else).
    private func refreshedMilestones(of store: WalkedBlockStore) throws -> MilestoneCache.RegionState {
        let id = store.region.id
        var state = milestoneCache.regions[id] ?? {
            let directions = milestones?.directions(store.grid) ?? .none
            return MilestoneCache.RegionState(
                milestones: MilestoneCatalog.milestones(
                    in: store.region, routes: store.grid.routes, directions: directions
                ),
                freeways: FreewayStretch.all(of: store.grid, directions: directions)
            )
        }()
        let summary = try store.summary()
        let walked = MilestoneMeasures.millimeters(try store.walkedDayMeters())
        if state.runsVersion != summary.runsVersion {
            state.measures = MilestoneMeasures(
                summary: summary,
                walkedMillimeters: walked,
                driven: try store.loadMasks()[.driving] ?? [:],
                freeways: state.freeways,
                grid: store.grid,
                region: store.region
            )
            state.runsVersion = summary.runsVersion
        }
        state.measures.walkedMillimeters = walked
        milestoneCache.regions[id] = state
        return state
    }
}

nonisolated extension MilestoneChanges {
    /// Adds `milestone`, reached in `region` and first held on `day` (`nil`
    /// when no day row shows it: then it is dated `now`). One that two
    /// regions reach at once keeps the earlier day.
    mutating func add(
        _ milestone: Milestone, on day: WalkedDayKey?, in region: Region, record: MilestoneRecord, now: Date
    ) {
        let isOld = record.isOld(earnedOn: day, in: region)
        let entry = MilestoneEntry(
            id: milestone.id,
            earnedDay: (day ?? WalkedDayKey(date: now, in: region.timeZone)).value,
            isDayKnown: day != nil,
            recordedAt: now,
            seen: isOld,
            celebrated: isOld
        )
        let next = Found(milestone: milestone, entry: entry, isOld: isOld)
        guard let index = found.firstIndex(where: { $0.milestone.id == milestone.id }) else {
            found.append(next)
            return
        }
        let other = found[index]
        // Earlier wins; on one day, a day shown by a row; old if either is.
        let isBetter = (entry.earnedDay, entry.isDayKnown ? 0 : 1)
            < (other.entry.earnedDay, other.entry.isDayKnown ? 0 : 1)
        var kept = isBetter ? entry : other.entry
        kept.seen = isOld || other.isOld
        kept.celebrated = kept.seen
        found[index] = Found(milestone: milestone, entry: kept, isOld: kept.seen)
    }
}
