import Foundation

/// One read of the milestones for the screens (#280 PR 2), made off the main
/// actor (`BlockMatchingActor.milestoneSnapshot()`).
nonisolated struct MilestoneSnapshot: Sendable, Equatable {
    /// One region's numbers at its last pass.
    nonisolated struct Numbers: Sendable, Equatable {
        var measures: MilestoneMeasures
        /// The next step of each of its ladders (`MilestoneStep.next`).
        var next: [MilestoneStep] = []
    }

    /// Newest first (`MilestoneRecord.earned(in:)`).
    var earned: [EarnedMilestone] = []
    /// The regions a pass has judged; one not loaded has none.
    var regions: [Int: Numbers] = [:]
    /// The one card for the old milestones (owner D1).
    var reveal = MilestoneRecord.Reveal.none
}

/// The milestones that share a row of the record (#280 design DS4): a
/// place's percents, a region's blocks or miles, a freeway, or one first.
nonisolated enum MilestoneLadder: Sendable, Hashable {
    /// The region's total, a listed area, or a neighborhood (#297).
    case place(MilestoneSubject)
    /// Blocks in a region that reads distance in blocks, miles elsewhere.
    case distance(region: Int)
    case freeway(region: Int, route: UInt16)
    /// Stands alone: nothing leads up to it and nothing follows.
    case first(Milestone)

    /// `nil` for a freeway's one direction, which v1 has no milestone for
    /// (#280 D5): its row would need each direction's state.
    init?(_ milestone: Milestone) {
        switch (milestone.goal, milestone.subject) {
        case (.percent, let subject), (.neighborhoodPercent, let subject), (.neighborhoodFinished, let subject):
            self = .place(subject)
        case (.blocks, let subject), (.miles, let subject):
            guard let region = subject.regionID else { return nil }
            self = .distance(region: region)
        case (.freeway, .route(let region, let id)): self = .freeway(region: region, route: id)
        case (.freeway, _): return nil
        case (.firstCounted, _), (.firstWalked, _), (.firstDriven, _), (.firstFreeway, _): self = .first(milestone)
        }
    }

    var regionID: Int? {
        switch self {
        case .place(let subject): subject.regionID
        case .distance(let region), .freeway(let region, _): region
        case .first(let milestone): milestone.subject.regionID
        }
    }

    /// The place the row stands for in Your Blocks, where each has one row:
    /// itself, and for a first the place it names, if any.
    var shownPlace: MilestoneLadder {
        if case .first(let milestone) = self, milestone.goal == .firstCounted { return .place(milestone.subject) }
        return self
    }

    var isFirst: Bool {
        if case .first = self { true } else { false }
    }

    /// Every milestone of the ladder, lowest first.
    func milestones(in region: Region) -> [Milestone] {
        switch self {
        case .place(.neighborhood(let id, let code)):
            MilestoneCatalog.neighborhood(.neighborhood(region: id, code: code))
        case .place(let subject):
            MilestoneTiers.coveragePercents.map { Milestone(subject: subject, goal: .percent($0)) }
        case .distance(let id):
            switch region.distanceStyle {
            case .blocks: MilestoneTiers.blocks.map { Milestone(subject: .region(id), goal: .blocks($0)) }
            case .miles: MilestoneTiers.miles.map { Milestone(subject: .region(id), goal: .miles($0)) }
            }
        case .freeway(let id, let route): [Milestone(subject: .route(region: id, id: route), goal: .freeway)]
        case .first(let milestone): [milestone]
        }
    }

    /// Part of the row's identity and its accessibility identifier.
    var id: String {
        switch self {
        case .place(.area(let region, let code)): "\(region).\(code)"
        case .place(.neighborhood(let region, let code)): "\(region).\(code)"
        case .place(let subject): "\(subject.regionID ?? 0).all"
        case .distance(let region): "\(region).distance"
        case .freeway(let region, let route): "\(region).freeway.\(route)"
        case .first(let milestone): milestone.id
        }
    }
}

/// One row of the record (#280 design DS4, DS8): what it is about, the
/// tiers earned, the number now with the next tier, and the latest date.
nonisolated struct MilestoneRow: Sendable, Equatable, Identifiable {
    let ladder: MilestoneLadder
    /// The place, or in Your Blocks the newest milestone as an event.
    let title: String
    /// Each tier, lowest first, and whether it is earned; empty for a
    /// freeway (its state is text, DS4) and a first.
    var tiers: [Bool] = []
    /// Whose walked colour the tiers take.
    var palette = RegionPalette.newYork
    /// "3.2% now · 5% next", "—" while the first count runs, or `nil` for a
    /// first and for a region with no count.
    var numbers: AppCopy.MilestoneLine?
    var date: AppCopy.MilestoneLine?
    /// The milestone its trophy case cell opens (#280 PR 3, #323): the newest
    /// big one, or first one whose celebration has not played (DS7).
    var opens: EarnedMilestone?

    var id: String { ladder.id }

    /// The row's one VoiceOver element (DS11): place, tiers earned, current
    /// share, next tier, latest date.
    var accessibilityLabel: String {
        AppCopy.milestoneRowLabel(
            title: title, tiers: tiers, numbers: numbers?.spoken, date: date?.spoken
        ).text
    }
}

/// A region's rows in the trophy case (`TrophyCaseContent`), or the firsts
/// after every region.
nonisolated struct MilestoneGroup: Sendable, Equatable, Identifiable {
    let id: Int
    let title: String
    let rows: [MilestoneRow]
}

/// The Milestones section of Your Blocks and every row there is, which the
/// trophy case makes its cells from (#323 eng E1; #280 design DS4,
/// DS9), as a pure function of what is known, so what is chosen, its order
/// and its states are tested without a view.
struct MilestonesContent: Equatable {
    enum State: Equatable {
        /// The counts failed, or there is nothing to say yet.
        case hidden
        /// The first count runs and nothing is earned.
        case loading
        /// Nothing earned: one line, then the nearest three.
        case empty(line: String)
        case earned
    }

    static let sectionLimit = 3

    var state: State
    /// The section's rows, one per place: the latest three earned, newest
    /// first, each titled by its newest milestone; at most one is a first.
    var latest: [MilestoneRow] = []
    /// Then up to three of the others, nearest their next tier first.
    var next: [MilestoneRow] = []
    /// Every row. A neighborhood has one in the section only (#297
    /// DS5): 197 of them have a screen of their own.
    var groups: [MilestoneGroup] = []

    static let hidden = MilestonesContent(state: .hidden)

    private init(state: State) {
        self.state = state
    }

    /// - Parameters:
    ///   - snapshot: `nil` before the first read.
    ///   - yourBlocks: the counts on the same sheet: which regions it lists,
    ///     in what order, and whether the first count still runs.
    ///   - failedRegions: regions whose counts cannot show; their milestones
    ///     hide with them.
    init(
        snapshot: MilestoneSnapshot?,
        yourBlocks: YourBlocksContent,
        failedRegions: Set<Int> = [],
        catalog: RegionCatalog = .shipped
    ) {
        let entries = Self.entries(snapshot, without: failedRegions)
        let listed = yourBlocks.regions.map(\.region)
        let withEntries = Set(entries.compactMap(\.ladder.regionID))
        let regions = (listed + catalog.regions.filter { region in
            withEntries.contains(region.id) && !listed.contains { $0.id == region.id }
        }).filter { !failedRegions.contains($0.id) }
        guard !regions.isEmpty else {
            self = .hidden
            return
        }
        let builder = MilestoneRowBuilder(
            snapshot: snapshot ?? MilestoneSnapshot(),
            earned: Dictionary(grouping: entries, by: \.ladder).mapValues { $0.map(\.milestone) },
            phases: Dictionary(uniqueKeysWithValues: yourBlocks.regions.map { ($0.id, $0.phase) }),
            isCounting: snapshot == nil || yourBlocks.phase == .counting
        )
        let steps = regions.flatMap { snapshot?.regions[$0.id]?.next ?? [] }
        if entries.isEmpty {
            let nearest = Self.nearest(steps)
            if builder.isCounting {
                state = .loading
            } else if let line = nearest.lazy.compactMap({ AppCopy.milestonesEmptyLine($0, catalog: catalog) }).first {
                state = .empty(line: line.text)
            } else {
                self = .hidden
                return
            }
            if state != .loading {
                next = Self.rows(nearest.prefix(Self.sectionLimit), builder: builder, catalog: catalog)
            }
        } else {
            state = .earned
            let newest = Self.newest(entries)
            latest = newest.compactMap { entry in
                let region = entry.ladder.regionID.flatMap { catalog.region(id: $0) }
                return builder.row(
                    entry.ladder, in: region, title: AppCopy.milestoneEvent(entry.milestone.milestone, in: region).text
                )
            }
            let taken = Set(newest.map(\.ladder.shownPlace))
            // Nothing of a place not started: "next" is what is under way.
            let others = steps.filter { step in
                step.fraction > 0 && !(MilestoneLadder(step.milestone).map(taken.contains) ?? true)
            }
            next = Self.rows(Self.nearest(others).prefix(Self.sectionLimit), builder: builder, catalog: catalog)
        }
        groups = regions.compactMap { builder.group($0) } + [builder.firsts(entries.map(\.ladder), catalog: catalog)]
            .compactMap(\.self)
    }

    private struct Entry {
        let ladder: MilestoneLadder
        let milestone: EarnedMilestone
    }

    /// The earned milestones with a row, newest first. One of no region
    /// (the first walk) stays whatever failed.
    private static func entries(_ snapshot: MilestoneSnapshot?, without failed: Set<Int>) -> [Entry] {
        (snapshot?.earned ?? []).compactMap { earned in
            guard let ladder = MilestoneLadder(earned.milestone),
                  !(ladder.regionID.map(failed.contains) ?? false) else { return nil }
            return Entry(ladder: ladder, milestone: earned)
        }
    }

    /// The section's latest: each place's newest milestone, and of the firsts
    /// only the newest, so a day of firsts leaves room for the tiers. That
    /// one is left out too when its place has a tier, which says more.
    private static func newest(_ entries: [Entry]) -> [Entry] {
        let tiered = Set(entries.map(\.ladder).filter { !$0.isFirst })
        let newestFirst = entries.first { $0.ladder.isFirst }?.ladder
        var shown = Set<MilestoneLadder>()
        return Array(entries.filter { entry in
            if entry.ladder.isFirst, entry.ladder != newestFirst || tiered.contains(entry.ladder.shownPlace) {
                return false
            }
            return shown.insert(entry.ladder).inserted
        }.prefix(sectionLimit))
    }

    /// The largest part done first; then, on a tie, the least left to do. One
    /// already reached waits for the pass that records it.
    private static func nearest(_ steps: [MilestoneStep]) -> [MilestoneStep] {
        steps.filter { $0.current < $0.target }.enumerated().sorted { left, right in
            let (first, second) = (left.element, right.element)
            if first.fraction != second.fraction { return first.fraction > second.fraction }
            let (leftOver, rightOver) = (first.target - first.current, second.target - second.current)
            return leftOver == rightOver ? left.offset < right.offset : leftOver < rightOver
        }.map(\.element)
    }

    private static func rows(
        _ steps: some Sequence<MilestoneStep>, builder: MilestoneRowBuilder, catalog: RegionCatalog
    ) -> [MilestoneRow] {
        steps.compactMap { step in
            guard let ladder = MilestoneLadder(step.milestone),
                  let region = ladder.regionID.flatMap({ catalog.region(id: $0) }) else { return nil }
            let title = AppCopy.milestoneLadderTitle(ladder, in: region, namesPlace: true)
            return builder.row(ladder, in: region, title: title)
        }
    }
}

/// Makes the rows of both surfaces, so a place reads the same on each.
private struct MilestoneRowBuilder {
    let snapshot: MilestoneSnapshot
    /// Each ladder's, newest first.
    let earned: [MilestoneLadder: [EarnedMilestone]]
    /// The listed regions' own counts: one still counting shows "—" as its
    /// count does, whatever the last snapshot had (an import recounts).
    let phases: [Int: YourBlocksContent.Phase]
    /// The active region's, for a region Your Blocks does not list yet.
    let isCounting: Bool

    func row(_ ladder: MilestoneLadder, in region: Region?, title: String) -> MilestoneRow {
        let latest = earned[ladder]?.first?.entry
        var row = MilestoneRow(
            ladder: ladder,
            title: title,
            date: latest.map { AppCopy.milestoneDate($0.day, isDayKnown: $0.isDayKnown) }
        )
        let big = (earned[ladder] ?? []).filter { $0.milestone.size == .big }
        row.opens = big.first { !$0.entry.celebrated } ?? big.first
        guard let region else { return row }
        row.palette = region.palette
        switch ladder {
        case .first:
            return row
        case .place, .distance:
            let kept = Set((earned[ladder] ?? []).map(\.id))
            row.tiers = ladder.milestones(in: region).map { kept.contains($0.id) }
        case .freeway:
            break
        }
        row.numbers = numbers(ladder, in: region)
        return row
    }

    /// The region's places, then its distance, then each freeway started or
    /// earned, by number. A region with no numbers lists only what the
    /// ledger has, but while its own first count runs every place is there
    /// at once (#323 states).
    func group(_ region: Region) -> MilestoneGroup? {
        let places = MilestoneCatalog.places(in: region).map { MilestoneLadder.place($0) }
        let started = (snapshot.regions[region.id]?.measures.routes ?? [:]).filter { $0.value.count > 0 }.map(\.key)
        let finished = earned.keys.compactMap { ladder -> UInt16? in
            if case .freeway(region.id, let route) = ladder { route } else { nil }
        }
        let freeways = Set(started + finished).sorted().map { MilestoneLadder.freeway(region: region.id, route: $0) }
        let isListed = snapshot.regions[region.id] != nil || phases[region.id] == .counting
        let rows = (places + [.distance(region: region.id)] + freeways)
            .filter { isListed || earned[$0] != nil }
            .map { row($0, in: region, title: AppCopy.milestoneLadderTitle($0, in: region, namesPlace: false)) }
        return rows.isEmpty ? nil : MilestoneGroup(id: region.id, title: region.placeName, rows: rows)
    }

    /// The firsts of every region, newest first.
    func firsts(_ ladders: [MilestoneLadder], catalog: RegionCatalog) -> MilestoneGroup? {
        let rows = ladders.compactMap { ladder -> MilestoneRow? in
            guard case .first(let milestone) = ladder else { return nil }
            let region = ladder.regionID.flatMap { catalog.region(id: $0) }
            return row(ladder, in: region, title: AppCopy.milestoneEvent(milestone, in: region).text)
        }
        return rows.isEmpty
            ? nil : MilestoneGroup(id: 0, title: AppCopy.Milestones.firstsHeader.copy.text, rows: rows)
    }

    private func numbers(_ ladder: MilestoneLadder, in region: Region) -> AppCopy.MilestoneLine? {
        let isRegionCounting = phases[region.id].map { $0 == .counting } ?? isCounting
        if isRegionCounting { return AppCopy.milestoneCounting }
        guard let numbers = snapshot.regions[region.id] else { return nil }
        let measures = numbers.measures
        // One already reached and not yet in the ledger is not "next".
        let next = numbers.next.first { MilestoneLadder($0.milestone) == ladder && $0.current < $0.target }
        switch ladder {
        case .place(let subject):
            let share = measures.share(of: subject)
            return AppCopy.milestoneShare(
                AreaProgress.percent(walked: share.count, total: share.total), next: next?.milestone.goal
            )
        case .distance:
            return AppCopy.milestoneDistance(measures, style: region.distanceStyle, next: next?.milestone.goal)
        case .freeway(_, let route):
            // Both ways together, as the Freeways row counts, but of the
            // main lanes only (#280 D6), which the text says: the two
            // percents may differ on one sheet. The goal is each way's.
            let share = measures.routes[route] ?? MilestoneMeasures.Share()
            return AppCopy.milestoneFreeway(
                AreaProgress.percent(walked: share.count, total: share.total),
                hasDirections: measures.directions[route] != nil,
                isEarned: earned[ladder] != nil
            )
        case .first:
            return nil
        }
    }
}
