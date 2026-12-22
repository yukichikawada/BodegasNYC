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
    /// milestone card is on (#280 PR 3; off under the fixtures otherwise, so
    /// no other suite meets it) and the ledger has something for it to say.
    static let milestoneCardArgument = "-UITestMilestoneCard"
    /// `-UITestMilestoneRelaunch`: keeps the ledger an earlier launch with
    /// `-UITestMilestoneCard` left, as a real relaunch does.
    static let milestoneRelaunchArgument = "-UITestMilestoneRelaunch"

    nonisolated enum MilestoneCardSeed: String {
        /// Ten percent of Manhattan, over walks that reach it.
        case area
        /// All of the 405.
        case freeway
        /// Five percent of Manhattan, a small one.
        case small
        /// Three small ones.
        case several
        /// Only old ones, the reveal pending.
        case reveal
    }

    static let milestoneCardSeed: MilestoneCardSeed? = {
        let arguments = CommandLine.arguments
        guard isEnabled, let flag = arguments.firstIndex(of: milestoneCardArgument), flag + 1 < arguments.count
        else { return nil }
        return MilestoneCardSeed(rawValue: arguments[flag + 1])
    }()

    /// One file for every launch with a card seed; `nil` otherwise.
    static var milestoneLedgerURL: URL? {
        milestoneCardSeed == nil
            ? nil : URL.temporaryDirectory.appending(path: "milestones-uitest/milestones.json")
    }

    /// 480 Manhattan blocks (5.1 percent) and 240 in Brooklyn (1.0 percent),
    /// each a walk of its own 25 minutes apart, the last one days before the
    /// other regions' fixtures begin. For the `area` card, 960 in Manhattan
    /// (10.3 percent) and none in Brooklyn.
    static func milestoneWalksFixture(grid: StreetGrid, now: Date) -> [WalkedPointSnapshot] {
        guard seedsMilestones else { return [] }
        let blocks = milestoneCardSeed == .area
            ? fixtureBlocks(grid: grid, count: 960)
            : fixtureBlocks(grid: grid, count: 480) + fixtureBlocks(grid: grid, area: .brooklyn, count: 240)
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
        case .small: unsee(["coverage.1.1.5"])
        case .several: unsee(["coverage.1.1.5", "blocks.1.500", undatedID])
        case .reveal: record.reveal = .pending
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
}
#endif
