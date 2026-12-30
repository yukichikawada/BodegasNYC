#if DEBUG
import Foundation

// A milestones ledger for `BodegasNYCUITests` and captures (#280 PR 2).
nonisolated extension UITestFixtures {
    /// `-UITestMilestones` (with `-UITestFixtures`): the in-memory store also
    /// holds `milestoneWalksFixture`, and the ledger beside it starts with
    /// `milestoneRecord`, whose milestones those walks support.
    static let milestonesArgument = "-UITestMilestones"

    static var seedsMilestones: Bool {
        isEnabled && CommandLine.arguments.contains(milestonesArgument)
    }

    /// `-UITestMilestoneCard <kind>` (with `-UITestMilestones`): the map's
    /// milestone medal is on (#280 PR 3, #307; off under the fixtures otherwise, so
    /// no other suite meets it) and the ledger has something for it to say.
    static let milestoneCardArgument = "-UITestMilestoneCard"
    /// `-UITestMilestoneRelaunch`: keeps the ledger an earlier launch with
    /// `-UITestMilestoneCard` left, as a real relaunch does.
    static let milestoneRelaunchArgument = "-UITestMilestoneRelaunch"
    /// `-UITestMilestoneCardOnReturn <kinds>`: on each return from the
    /// background the ledger starts over with the next of these kinds,
    /// comma-separated, so one launch can show several medals (#328). The
    /// walks stay the launch's, so a kind must be one they support.
    static let milestoneCardOnReturnArgument = "-UITestMilestoneCardOnReturn"

    nonisolated enum MilestoneCardSeed: String {
        /// Ten percent of Manhattan, over walks that reach it.
        case area
        /// All of the 405.
        case freeway
        /// Ten percent of Lancaster and of Castro Valley, for each region's
        /// colours, over walks that reach them.
        case losAngeles, bayArea
        /// 500 blocks in New York City, a small one whose trophy case cell is
        /// below the places, off screen until it is scrolled to.
        case small
        /// The first block in Manhattan (#307, for captures).
        case first
        /// Three small ones.
        case several
        /// Only old ones, the reveal pending.
        case reveal
        /// Half of Greenwich Village (#297), over walks that reach it.
        case neighborhood
        /// Several of three boroughs (#297 PR 2, `+Neighborhoods.swift`).
        case neighborhoods

        /// The place a seed outside New York City walks.
        var place: (region: Region, area: Area)? {
            switch self {
            case .losAngeles: (.lancaster, .lancaster)
            case .bayArea: (.bayArea, .castroValley)
            default: nil
            }
        }
    }

    static let milestoneCardSeed: MilestoneCardSeed? = {
        let arguments = CommandLine.arguments
        guard isEnabled, let flag = arguments.firstIndex(of: milestoneCardArgument), flag + 1 < arguments.count
        else { return nil }
        return MilestoneCardSeed(rawValue: arguments[flag + 1])
    }()

    /// Seconds the milestone screen waits before it reads its place, so a
    /// test can meet the hold (`-UITestMilestoneSlowScene 4`).
    static let milestoneSceneDelay: Double? = {
        let arguments = CommandLine.arguments
        guard isEnabled, let flag = arguments.firstIndex(of: "-UITestMilestoneSlowScene"),
              flag + 1 < arguments.count else { return nil }
        return Double(arguments[flag + 1])
    }()

    /// One file for every launch with a card seed; `nil` otherwise.
    static var milestoneLedgerURL: URL? {
        milestoneCardSeed == nil
            ? nil : URL.temporaryDirectory.appending(path: "milestones-uitest/milestones.json")
    }

    /// 480 Manhattan blocks (5.1 percent) and 240 in Brooklyn (1.0 percent),
    /// each a walk of its own 25 minutes apart, the last one days before the
    /// other regions' fixtures begin. For the `area` card, 960 in Manhattan
    /// (10.3 percent) and none in Brooklyn; for the neighborhood ones, those
    /// neighborhoods' alone.
    static func milestoneWalksFixture(grid: StreetGrid, now: Date) -> [WalkedPointSnapshot] {
        guard seedsMilestones else { return [] }
        if let place = milestoneCardSeed?.place { return milestoneWalks(in: place.region, area: place.area, now: now) }
        let blocks = switch milestoneCardSeed {
        case .area: fixtureBlocks(grid: grid, count: 960)
        case .neighborhood, .neighborhoods: neighborhoodBlocks(grid: grid)
        default: fixtureBlocks(grid: grid, count: 480) + fixtureBlocks(grid: grid, area: .brooklyn, count: 240)
        }
        let spacing: TimeInterval = 25 * 60
        let zone = Region.newYorkCity.timeZone
        let end = WalkedDayKey(date: now, in: zone).advanced(by: -5, in: zone).noon(in: zone)
        return blocks.enumerated().flatMap { offset, block in
            let start = end.addingTimeInterval(-Double(blocks.count - offset) * spacing)
            return centerlineWalk(grid: grid, segment: block).map {
                WalkedPointSnapshot(coordinate: $0.0, recordedAt: start.addingTimeInterval($0.1))
            }
        }
    }

    /// Walks over up to a seventh of `area`'s street blocks, a walk each.
    private static func milestoneWalks(in region: Region, area: Area, now: Date) -> [WalkedPointSnapshot] {
        guard let grid = try? StreetGridLoader.shared.grid(for: region.id) else { return [] }
        let all = (0 ..< grid.segmentCount).filter {
            grid.areaCode(for: $0) == area.code && grid.roadClass(for: $0) == StreetGrid.streetClass
        }
        let blocks = all.filter { (60 ... 400).contains(grid.length(of: $0)) }.prefix(all.count / 7)
        let end = WalkedDayKey(date: now, in: region.timeZone).advanced(by: -5, in: region.timeZone)
            .noon(in: region.timeZone)
        return blocks.enumerated().flatMap { offset, block in
            let start = end.addingTimeInterval(-Double(blocks.count - offset) * 25 * 60)
            return centerlineWalk(grid: grid, segment: block).map {
                WalkedPointSnapshot(coordinate: $0.0, recordedAt: start.addingTimeInterval($0.1))
            }
        }
    }

    private static let undatedID = "coverage.1.3.1"

    /// Every New York milestone the walks support, on earlier days, all seen;
    /// Brooklyn's percent has no known day.
    static let milestoneRecord: MilestoneRecord = {
        let days = [
            "first.walked": 20260902, "first.counted.1.all": 20260902, "first.counted.1.1": 20260902,
            "blocks.1.100": 20260914, "coverage.1.1.1": 20260914, "first.counted.1.3": 20260927,
            undatedID: 20261012, "blocks.1.500": 20261018, "coverage.1.1.5": 20261030
        ]
        let recordedAt = WalkedDayKey(value: 20261101).noon(in: Region.newYorkCity.timeZone)
        var record = MilestoneRecord(firstRanAt: recordedAt, regionsWithMasksAtFirstRun: [Region.newYorkCity.id])
        record.evaluatedRegions = [Region.newYorkCity.id]
        record.reveal = .shown
        record.entries = days.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.map {
            MilestoneEntry(
                id: $0.key, earnedDay: $0.value, isDayKnown: $0.key != undatedID, recordedAt: recordedAt,
                seen: true, celebrated: true
            )
        }
        return record
    }()

    /// Which of `milestoneRecord`'s one of these seeds leaves to be seen.
    private static func unseenIDs(for seed: MilestoneCardSeed?) -> Set<String> {
        switch seed {
        case .small: ["blocks.1.500"]
        case .first: ["first.counted.1.1"]
        default: ["coverage.1.1.5", "blocks.1.500", undatedID]
        }
    }

    /// `milestoneRecord` with what `seed`'s card has to say.
    static func milestoneRecord(for seed: MilestoneCardSeed?) -> MilestoneRecord {
        var record = milestoneRecord
        func add(_ id: String, _ day: Int) {
            record.entries.append(
                MilestoneEntry(id: id, earnedDay: day, recordedAt: WalkedDayKey(value: day).noon(in: .gmt))
            )
        }
        func unsee(_ ids: Set<String>) {
            for index in record.entries.indices where ids.contains(record.entries[index].id) {
                record.entries[index].seen = false
            }
        }
        switch seed {
        case .area:
            record.entries.removeAll { $0.id.contains(".1.3") }
            add("coverage.1.1.10", 20261121)
        case .freeway: add("freeway.2.405", 20261119)
        case .losAngeles, .bayArea:
            guard let place = seed?.place else { break }
            // Everything else the walks earn is already seen.
            record.evaluatedRegions.insert(place.region.id)
            let id = "coverage.\(place.region.id).\(place.area.code).10"
            for milestone in MilestoneCatalog.milestones(in: place.region, routes: []) where milestone.id != id {
                record.entries.append(MilestoneEntry(
                    id: milestone.id, earnedDay: 20261101, recordedAt: record.firstRanAt, seen: true, celebrated: true
                ))
            }
            add(id, 20261121)
        case .small, .first, .several: unsee(unseenIDs(for: seed))
        case .reveal: record.reveal = .pending
        case .neighborhood, .neighborhoods:
            record.entries += neighborhoodEntries(for: seed)
        case nil: break
        }
        return record
    }

    /// Writes the seed where the ledger will first read it.
    static func seedMilestones(at url: URL) {
        guard seedsMilestones, !CommandLine.arguments.contains(milestoneRelaunchArgument),
              let data = try? JSONEncoder().encode(milestoneRecord(for: milestoneCardSeed)) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url)
    }

    /// `-UITestMilestoneCardOnReturn`. The ledger has the new record before
    /// this returns, so before the scene is active and its refresh reads it:
    /// the main thread waits, which is safe because the ledger never needs it.
    @MainActor
    static func reseedMilestonesOnReturn(in ledger: MilestoneLedger) {
        guard seedsMilestones else { return }
        var kinds = (argumentValue(after: milestoneCardOnReturnArgument) ?? "").split(separator: ",")
            .compactMap { MilestoneCardSeed(rawValue: String($0)) }
        guard !kinds.isEmpty else { return }
        onReturnFromBackground {
            guard !kinds.isEmpty else { return }
            let record = milestoneRecord(for: kinds.removeFirst())
            let isReplaced = DispatchSemaphore(value: 0)
            Task.detached {
                await ledger.replace(with: record)
                isReplaced.signal()
            }
            isReplaced.wait()
        }
    }
}
#endif
