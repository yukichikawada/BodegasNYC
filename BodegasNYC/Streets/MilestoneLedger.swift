import Foundation
import os

/// One earned milestone as the ledger keeps it (#280 spec "Earned marks",
/// design DS7).
nonisolated struct MilestoneEntry: Codable, Sendable, Hashable, Identifiable {
    /// `Milestone.id`. One this build does not know is kept and not shown.
    let id: String
    /// The first walk day it held, as `WalkedDayKey.value`; the day it was
    /// detected when the day rows cannot show one (`isDayKnown` false). Only
    /// ever moves earlier.
    var earnedDay: Int
    /// False when no day could be derived: the date then shows month and
    /// year only (design DS8).
    var isDayKnown = true
    let recordedAt: Date
    /// Its card was tapped or closed, it was opened, or it was old when
    /// recorded.
    var seen = false
    /// Its celebration has played, or never will: an old one has none (spec
    /// "sends no celebration"). Only a big milestone has one to play.
    var celebrated = false

    var day: WalkedDayKey { WalkedDayKey(value: earnedDay) }
}

/// Everything in `milestones.json`. A field added later must decode when it
/// is absent, or every file before it reads as unreadable.
nonisolated struct MilestoneRecord: Codable, Sendable, Equatable {
    /// The one card that covers the old milestones (owner D1).
    nonisolated enum Reveal: String, Codable, Sendable {
        /// No old milestone has been recorded.
        case none
        /// Some have; the card has not been acted on.
        case pending
        /// Shown, and never again until Clear History.
        case shown
    }

    var version = 1
    /// When Milestones first ran here (D1): one earned on an earlier walk
    /// day, in its region's zone, is old. Kept as an instant because each
    /// region has its own zone.
    var firstRanAt: Date
    /// The regions with saved masks at that moment: the only ones whose
    /// first evaluation can find an undated milestone old (D1).
    var regionsWithMasksAtFirstRun: Set<Int> = []
    /// The regions evaluated at least once.
    var evaluatedRegions: Set<Int> = []
    var reveal = Reveal.none
    var entries: [MilestoneEntry] = []
    /// Clear History began and its cache clear has not finished: masks of
    /// deleted walks may be left, so nothing is found until they are gone.
    /// Absent once it has.
    private var clearing: Bool?
    var isClearing: Bool {
        get { clearing == true }
        set { clearing = newValue ? true : nil }
    }

    /// When neighborhoods were first judged here (#297): a tier of one
    /// earned on an earlier walk day is old, as `firstRanAt` is for the rest.
    /// Absent before, and after Clear History.
    var neighborhoodsFirstRanAt: Date?
    /// Absent while empty, as in every file from before neighborhoods.
    private var neighborhoodRegions: Set<Int>?
    /// The regions whose neighborhoods have been judged at least once.
    var neighborhoodRegionsEvaluated: Set<Int> {
        get { neighborhoodRegions ?? [] }
        set { neighborhoodRegions = newValue.isEmpty ? nil : newValue }
    }

    init(firstRanAt: Date, regionsWithMasksAtFirstRun: Set<Int> = []) {
        self.firstRanAt = firstRanAt
        self.regionsWithMasksAtFirstRun = regionsWithMasksAtFirstRun
    }

    /// Whether `milestone`, of `region` and dated `day`, was earned before
    /// Milestones first ran (D1). Undated, it is old only at the region's
    /// first evaluation, and only if the region had saved masks back then.
    /// A neighborhood's goes by when neighborhoods first ran instead, and
    /// undated by their first evaluation there (#297 E9).
    func isOld(_ milestone: Milestone, earnedOn day: WalkedDayKey?, in region: Region) -> Bool {
        let isNeighborhood = milestone.family == .neighborhood
        if let day {
            let first = isNeighborhood ? neighborhoodsFirstRanAt ?? firstRanAt : firstRanAt
            return day < WalkedDayKey(date: first, in: region.timeZone)
        }
        if isNeighborhood { return !neighborhoodRegionsEvaluated.contains(region.id) }
        return !evaluatedRegions.contains(region.id) && regionsWithMasksAtFirstRun.contains(region.id)
    }
}

/// An entry this build can show, with its milestone.
nonisolated struct EarnedMilestone: Sendable, Hashable, Identifiable {
    let milestone: Milestone
    let entry: MilestoneEntry

    var id: String { milestone.id }
}

// What the screens read (#280 PR 2 and 3). Entries this build does not know
// are left out (eng E3), and neighborhoods it cannot name (#297 E4).
nonisolated extension MilestoneRecord {
    /// Newest first; on one day, the last found first.
    func earned(in catalog: RegionCatalog = .shipped) -> [EarnedMilestone] {
        let shown = entries.compactMap { entry in
            MilestoneCatalog.milestone(id: entry.id, in: catalog)
                .flatMap { $0.subject.isNamed(in: catalog) ? EarnedMilestone(milestone: $0, entry: entry) : nil }
        }
        return shown.enumerated().sorted {
            ($0.element.entry.earnedDay, $0.offset) > ($1.element.entry.earnedDay, $1.offset)
        }.map(\.element)
    }

    /// What the bottom card has still to say (design DS6, DS7).
    func unseen(in catalog: RegionCatalog = .shipped) -> [EarnedMilestone] {
        earned(in: catalog).filter { !$0.entry.seen }
    }

    /// The big ones whose celebration has not played, seen or not (DS7).
    func uncelebrated(in catalog: RegionCatalog = .shipped) -> [EarnedMilestone] {
        earned(in: catalog).filter { $0.milestone.size == .big && !$0.entry.celebrated }
    }
}

/// What one pass's detection found, merged into the ledger in one write.
nonisolated struct MilestoneChanges: Sendable, Equatable {
    /// New milestones, each with whether it is old (recorded seen, silently).
    nonisolated struct Found: Sendable, Equatable {
        let milestone: Milestone
        let entry: MilestoneEntry
        let isOld: Bool
    }

    var found: [Found] = []
    /// Days re-derived after a rebuild, by id; applied only when earlier.
    var days: [String: WalkedDayKey] = [:]
    var evaluatedRegions: Set<Int> = []
    /// Neighborhoods judged for the first time, and when that began.
    var neighborhoodRegions: Set<Int> = []
    var neighborhoodsFirstRanAt: Date?
}

/// What the ledger tells the app, for telemetry.
nonisolated enum MilestoneNotice: Sendable {
    /// Written as new, never the old ones.
    case earned([Milestone])
    /// The file was there and could not be read (eng E3).
    case unreadable(any Error)
}

/// The earned milestones, in one small JSON file beside the walk store
/// (#280, eng E3): read and written whole, replaced atomically, readable
/// after the first unlock, and in the device's backup. This actor is its
/// only reader and writer.
///
/// Nothing but Clear History removes an entry. `beginClear()` puts an empty
/// record in the file's place before any fix is deleted (owner D3) and
/// refuses every write until `finishClear(cacheIsClear:)`, which
/// `BlockMatchingActor.clearCache()` calls in its queue; a detection's write
/// also asks, here, right before it writes, whether the pass's generation
/// still stands. A clear that comes a moment later waits for that write,
/// then replaces it.
///
/// The empty record is a first run dated at the clear, not at the next
/// pass: a walk between the two is new.
actor MilestoneLedger {
    nonisolated let url: URL
    nonisolated let now: @Sendable () -> Date
    private let notify: @Sendable (MilestoneNotice) -> Void
    private var loaded: MilestoneRecord?
    private var hasLoaded = false
    private var hasReportedUnreadable = false
    /// Clear Histories under way.
    private var clears = 0
    /// Files written so far (tests: a pass with nothing new writes none).
    private(set) var writeCount = 0

    init(
        url: URL,
        now: @escaping @Sendable () -> Date = { AppClock.now() },
        notify: @escaping @Sendable (MilestoneNotice) -> Void = { _ in }
    ) {
        self.url = url
        self.now = now
        self.notify = notify
    }

    /// What is saved, or `nil` before Milestones has run. A file that is not a ledger counts as
    /// none, and the next first run replaces it (eng E3). One the system
    /// will not hand over (before the first unlock) is not known to be bad:
    /// it is asked for again next time, and nothing is written over it.
    func record() -> MilestoneRecord? {
        guard !hasLoaded else { return loaded }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            hasLoaded = true
            return nil
        } catch {
            reportUnreadable(error)
            return nil
        }
        hasLoaded = true
        do {
            loaded = try JSONDecoder().decode(MilestoneRecord.self, from: data)
        } catch {
            reportUnreadable(error)
        }
        return loaded
    }

    /// The first run (D1): saves a record dated now, unless there is one.
    /// Asked before a pass, so `regionsWithMasks` are the masks from before.
    func open(regionsWithMasks: Set<Int>, isCurrent: @Sendable () -> Bool) -> MilestoneRecord? {
        if let record = record() { return record }
        let first = MilestoneRecord(firstRanAt: now(), regionsWithMasksAtFirstRun: regionsWithMasks)
        return write(first, isCurrent: isCurrent) ? first : nil
    }

    /// Merges a detection. False, with nothing changed, when Clear History
    /// overtook it or the write failed: the next pass finds it all again.
    @discardableResult
    func commit(_ changes: MilestoneChanges, isCurrent: @Sendable () -> Bool) -> Bool {
        guard var next = record(), !next.isClearing else { return false }
        let known = Set(next.entries.map(\.id))
        let found = changes.found.filter { !known.contains($0.milestone.id) }
        for index in next.entries.indices {
            guard let day = changes.days[next.entries[index].id], day <= next.entries[index].day else { continue }
            next.entries[index].earnedDay = day.value
            next.entries[index].isDayKnown = true
        }
        next.entries += found.map(\.entry)
        next.evaluatedRegions.formUnion(changes.evaluatedRegions)
        next.neighborhoodRegionsEvaluated.formUnion(changes.neighborhoodRegions)
        next.neighborhoodsFirstRanAt = next.neighborhoodsFirstRanAt ?? changes.neighborhoodsFirstRanAt
        // Old neighborhood tiers get no card (#297 DS10).
        let hasOld = found.contains { $0.isOld && $0.milestone.family != .neighborhood }
        if next.reveal == .none, hasOld { next.reveal = .pending }
        guard write(next, isCurrent: isCurrent) else { return false }
        let new = found.filter { !$0.isOld }.map(\.milestone)
        if !new.isEmpty { notify(.earned(new)) }
        return true
    }

    /// The milestones `ids` were tapped, closed or opened (design DS7).
    func markSeen(_ ids: Set<String>) {
        update { record in
            for index in record.entries.indices where ids.contains(record.entries[index].id) {
                record.entries[index].seen = true
            }
        }
    }

    /// The celebration of `id` played; it plays once (design DS2). Opening it
    /// is seeing it too.
    func markCelebrated(_ id: String) {
        update { record in
            for index in record.entries.indices where record.entries[index].id == id {
                record.entries[index].celebrated = true
                record.entries[index].seen = true
            }
        }
    }

    /// The reveal card was tapped or closed.
    func markRevealShown() {
        update { if $0.reveal == .pending { $0.reveal = .shown } }
    }

    // MARK: Clear History

    /// Empties the ledger, before any fix is deleted, and refuses writes
    /// until `finishClear`. Throws, still open and as it was, when the file
    /// can be neither replaced nor removed, so the history is not deleted
    /// under milestones that stay.
    func beginClear() throws {
        var empty = MilestoneRecord(firstRanAt: now())
        empty.isClearing = true
        do {
            try save(empty)
        } catch {
            // No room to write, perhaps; gone is as good while this process
            // lives, and `finishClear` writes it again.
            do {
                try FileManager.default.removeItem(at: url)
            } catch let error as CocoaError where error.code == .fileNoSuchFile {}
            loaded = empty
            hasLoaded = true
        }
        clears += 1
    }

    /// One Clear History is over. If its cache clear failed, or its delete
    /// did, the record stays marked and `needsCacheClear` says so.
    func finishClear(cacheIsClear: Bool) {
        clears = max(0, clears - 1)
        if cacheIsClear { cacheDidClear() }
    }

    /// Whether an earlier Clear History, of this process or one that was
    /// killed, left its cache clear undone; never while one is under way.
    var needsCacheClear: Bool { clears == 0 && record()?.isClearing == true }

    /// The masks are gone: what is found from here on is found again.
    func cacheDidClear() { update { $0.isClearing = false } }

    // MARK: The file

    #if DEBUG
    /// `-UITestMilestoneCardOnReturn`: `record` in place of what is kept, file
    /// and memory in one step of this actor, so no pass writes between them.
    func replace(with record: MilestoneRecord) {
        try? save(record)
    }
    #endif

    private func update(_ change: (inout MilestoneRecord) -> Void) {
        guard var next = record() else { return }
        change(&next)
        write(next)
    }

    private func reportUnreadable(_ error: any Error) {
        if !hasReportedUnreadable { notify(.unreadable(error)) }
        hasReportedUnreadable = true
    }

    /// Writes `next` whole, then keeps it: memory never holds what the file
    /// does not. An unchanged record is not written.
    @discardableResult
    private func write(_ next: MilestoneRecord, isCurrent: @Sendable () -> Bool = { true }) -> Bool {
        guard hasLoaded, clears == 0, isCurrent() else { return false }
        guard next != loaded else { return true }
        do {
            try save(next)
        } catch {
            WalkRecorder.logger.error("milestones: \(error.localizedDescription, privacy: .public)")
            return false
        }
        return true
    }

    private func save(_ next: MilestoneRecord) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(next)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        loaded = next
        hasLoaded = true
        writeCount += 1
    }
}
