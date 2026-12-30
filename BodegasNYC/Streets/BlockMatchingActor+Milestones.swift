import Foundation
import os
import SwiftData

/// What a matching actor needs to find milestones (#280): where they are
/// kept, and which freeway blocks are main lanes and which way they run.
nonisolated struct MilestoneEngine: Sendable {
    let ledger: MilestoneLedger
    /// Read once per region, when its grid is first evaluated; `nil` when
    /// there is no matching sidecar (E5), and a freeway's whole length counts.
    var directions: @Sendable (Region, StreetGrid) -> FreewayDirections? = {
        FreewayDirections.load($0, grid: $1)
    }
    /// Read once per region with the directions (#297); `nil` where a region
    /// has none or its sidecar is refused, and there are no neighborhoods.
    /// Their blocks are counted only on the grid the sidecar was made with.
    var neighborhoods: @Sendable (Region, StreetGrid) -> Neighborhoods? = { region, _ in region.neighborhoods }
    /// Off for UI tests that have none: whether a sidecar is refused is known
    /// only once a count is in, and until then the row reads "—".
    var listsNeighborhoods = true
    /// Whether each direction of a freeway has a milestone of its own. Off in
    /// v1 (#280 D5): turning it on adds ids and changes none.
    var hasDirectionMilestones = false
}

/// What the actor keeps in memory between passes for milestones.
nonisolated struct MilestoneCache {
    /// One region's milestones and the last numbers they were judged on.
    nonisolated struct RegionState {
        let milestones: [Milestone]
        let freeways: [FreewayStretch]
        let neighborhoods: NeighborhoodBlocks?
        var measures = MilestoneMeasures()
        /// What the badges draw, made when a screen first asks (#297 PR 2).
        var streets: NeighborhoodStreets?
        /// The same for the trophy case's place badges (#323).
        var placeStreets: PlaceStreets?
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
    ///
    /// `shown` is the region on screen, which loads with this pass even with
    /// nothing to match: loaded before the milestones are found, so it is
    /// judged in the pass that first shows it and has its "next up" (#280
    /// PR 2).
    func runPassFindingMilestones(showing shown: Int? = nil) async -> Outcome {
        let startGeneration = generation
        let isCurrent: @Sendable () -> Bool = { self.generation == startGeneration }
        await finishInterruptedClear()
        await openLedger(isCurrent: isCurrent)
        let outcome = await runPass()
        WalkedPassProfile.mark("pass")
        if case .updated = outcome {
            if milestones != nil, let shown { _ = prepareStore(regionID: shown) }
            await findMilestones(isCurrent: isCurrent)
        }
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
        guard let milestones else { return [] }
        let earned = Set(await milestones.ledger.record()?.entries.map(\.id) ?? [])
        return nextMilestones(regionID: regionID, earned: earned)
    }

    private func nextMilestones(regionID: Int, earned: Set<String>) -> [MilestoneStep] {
        guard let state = milestoneCache.regions[regionID],
              let measures = milestoneMeasures(regionID: regionID) else { return [] }
        return MilestoneStep.next(among: state.milestones, measures: measures, earned: earned)
    }

    /// What the record shows (#280 PR 2): the ledger's milestones and each
    /// evaluated region's last numbers, both from one read of the ledger, so
    /// a milestone is never both earned and next. Not queued and with no
    /// fetch, as `milestoneMeasures(regionID:)`; `nil` without an engine.
    func milestoneSnapshot() async -> MilestoneSnapshot? {
        guard let milestones else { return nil }
        let record = await milestones.ledger.record()
        let earned = Set(record?.entries.map(\.id) ?? [])
        var snapshot = MilestoneSnapshot(earned: record?.earned(in: catalog) ?? [])
        snapshot.reveal = record?.reveal ?? .none
        for id in milestoneCache.regions.keys {
            guard let measures = milestoneMeasures(regionID: id) else { continue }
            snapshot.regions[id] = MilestoneSnapshot.Numbers(
                measures: measures, next: nextMilestones(regionID: id, earned: earned)
            )
        }
        // Named by the sidecar, but its blocks do not fit this street file:
        // there is no number to show, so nothing of them is (#297 criterion 7).
        snapshot.earned.removeAll { earned in
            guard case .neighborhood(let region, _) = earned.milestone.subject,
                  let numbers = snapshot.regions[region] else { return false }
            return numbers.measures.neighborhoods.isEmpty
        }
        return snapshot
    }

    /// Clear History's part, in the queue (owner D3): the cache clear, after
    /// any pass queued before it; once it is done the ledger may be written
    /// again, and the numbers "next up" reads are at nothing.
    func runClearWithMilestones() async -> Outcome {
        let outcome = runClear()
        await milestones?.ledger.finishClear(cacheIsClear: outcome.isSuccess)
        if milestones != nil {
            for store in stores.values { _ = try? refreshedMilestones(of: store) }
        }
        return outcome
    }

    // MARK: Finding

    /// A Clear History whose cache clear failed, or that the app was killed
    /// before, leaves masks and day rows of walks that are gone. They would
    /// pass for walks: found again, and as new and unseen when they share the
    /// ledger's first day. So the ledger stays marked, and finds nothing,
    /// until this has cleared the cache, before the next pass. That pass then
    /// rebuilds from the fixes there are: the ones after the tap, or all of
    /// them if the kill came before the delete.
    private func finishInterruptedClear() async {
        guard let ledger = milestones?.ledger, await ledger.needsCacheClear else { return }
        guard runClear().isSuccess else { return }
        await ledger.cacheDidClear()
    }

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

    /// Judges every loaded region, or those in `ids`, and writes what is new,
    /// in one write. Returns the new ones it wrote, without the old (D1). A
    /// failure (a read, the seam, the write) leaves the ledger as it was,
    /// and the next pass finds the same again.
    @discardableResult
    func findMilestones(
        in ids: Set<Int>? = nil, isCurrent: @escaping @Sendable () -> Bool
    ) async -> [EarnedMilestone] {
        guard let milestones, let record = await milestones.ledger.record(), !record.isClearing else { return [] }
        var changes = MilestoneChanges()
        var derived: [Int: Int] = [:]
        do {
            for (id, store) in stores.sorted(by: { $0.key < $1.key }) where isCurrent() && ids?.contains(id) != false {
                try judge(store, against: record, into: &changes)
                derived[id] = store.dayDerivations
            }
            guard isCurrent() else { return [] }
            if changes != MilestoneChanges() {
                try willCommit(.milestones)
                guard await milestones.ledger.commit(changes, isCurrent: isCurrent) else { return [] }
            }
        } catch {
            WalkRecorder.logger.error("milestones: \(error.localizedDescription, privacy: .public)")
            return []
        }
        for (id, count) in derived { milestoneCache.regions[id]?.derivedAt = count }
        return changes.found.filter { !$0.isOld }.map { EarnedMilestone(milestone: $0.milestone, entry: $0.entry) }
    }

    private func judge(
        _ store: WalkedBlockStore,
        against record: MilestoneRecord,
        into changes: inout MilestoneChanges
    ) throws {
        let region = store.region
        let state = try refreshedMilestones(of: store)
        let record = opening(neighborhoodsOf: state, in: region, record, &changes)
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
                of: new + again, rows: $0, grid: store.grid, region: region, freeways: state.freeways,
                neighborhoods: state.neighborhoods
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

    /// `record` as `region`'s neighborhoods are judged by (#297 E9): from the
    /// first time any are, a tier of an earlier walk day is old. A ledger that
    /// has judged nothing at all, new or just cleared, began with them, so a
    /// walk between a Clear History and the next pass is new.
    private func opening(
        neighborhoodsOf state: MilestoneCache.RegionState, in region: Region,
        _ record: MilestoneRecord, _ changes: inout MilestoneChanges
    ) -> MilestoneRecord {
        guard state.neighborhoods != nil else { return record }
        if !record.neighborhoodRegionsEvaluated.contains(region.id) { changes.neighborhoodRegions.insert(region.id) }
        guard record.neighborhoodsFirstRanAt == nil else { return record }
        var opened = record
        opened.neighborhoodsFirstRanAt = changes.neighborhoodsFirstRanAt
            ?? (record.evaluatedRegions.isEmpty ? record.firstRanAt : ledgerNow)
        changes.neighborhoodsFirstRanAt = opened.neighborhoodsFirstRanAt
        return opened
    }

    private var ledgerNow: Date { milestones?.ledger.now() ?? Date() }

    /// The region's milestones with the saved numbers, worked out again only
    /// when its summary moved; the distance is summed each time (a walk on
    /// blocks already walked moves nothing else).
    private func refreshedMilestones(of store: WalkedBlockStore) throws -> MilestoneCache.RegionState {
        let id = store.region.id
        var state = milestoneCache.regions[id] ?? {
            let directions = milestones?.directions(store.region, store.grid)
            let listed = milestones?.hasDirectionMilestones == true ? directions : nil
            let neighborhoods = NeighborhoodBlocks(
                milestones?.neighborhoods(store.region, store.grid), grid: store.grid
            )
            return MilestoneCache.RegionState(
                milestones: MilestoneCatalog.milestones(
                    in: store.region, routes: store.grid.routes, directions: listed,
                    neighborhoods: neighborhoods?.neighborhoods
                ),
                freeways: FreewayStretch.all(of: store.grid, directions: directions),
                neighborhoods: neighborhoods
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
                neighborhoods: state.neighborhoods,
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

nonisolated private extension BlockMatchingActor.Outcome {
    var isSuccess: Bool { if case .failed = self { false } else { true } }
}

nonisolated extension MilestoneChanges {
    /// Adds `milestone`, reached in `region` and first held on `day` (`nil`
    /// when no day row shows it: then it is dated `now`). One that two
    /// regions reach at once keeps the earlier day.
    mutating func add(
        _ milestone: Milestone, on day: WalkedDayKey?, in region: Region, record: MilestoneRecord, now: Date
    ) {
        let isOld = record.isOld(milestone, earnedOn: day, in: region)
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
