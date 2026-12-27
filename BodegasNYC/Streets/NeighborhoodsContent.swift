import Foundation

/// The Neighborhoods screen, its row in Your Blocks and its order (#297 PR 2,
/// design DS3 to DS5, DS11), as a pure function of what is known, so what is
/// listed, its order and its states are tested without a view.
nonisolated struct NeighborhoodsContent: Equatable, Sendable {
    enum State: Equatable, Sendable {
        /// The city's numbers are not in yet: every borough by its name, and
        /// "—" for each number.
        case counting
        /// Nothing walked in the city, and no tier kept.
        case empty
        case listed
        /// The first count failed or the street file did not load: Your
        /// Blocks' line for it.
        case failed(YourBlocksContent.Phase)
    }

    /// One neighborhood with progress: a block walked now, or a tier earned.
    nonisolated struct Badge: Equatable, Sendable, Identifiable {
        let code: String
        let name: String
        /// Each tier, lowest first, and whether it was ever earned (DS11).
        let tiers: [Bool]
        /// The number now; `nil` while the count runs.
        let percent: AreaProgress.Percent?
        /// The first tier not earned.
        let next: MilestoneGoal?
        /// The last one, once earned.
        let finish: MilestoneEntry?

        var id: String { code }
        var isFinished: Bool { finish != nil }

        /// Under the name: the number now or "—"; "Finished" for one that is.
        var caption: String {
            isFinished
                ? AppCopy.Neighborhoods.finished.copy.text
                : percent.map(AppCopy.percentText) ?? AppCopy.countingPlaceholder
        }

        var accessibilityLabel: String {
            guard let finish else {
                return AppCopy.neighborhoodBadgeLabel(name, percent: percent, tiers: tiers, next: next).text
            }
            let date = AppCopy.milestoneDate(finish.day, isDayKnown: finish.isDayKnown)
            return AppCopy.finishedBadgeLabel(name, on: date, percent: percent).text
        }
    }

    nonisolated struct Borough: Equatable, Sendable, Identifiable {
        /// `Area.code`.
        let id: UInt8
        let name: String
        let total: Int
        /// `nil` while the count runs.
        let started: Int?
        let finished: Int
        let badges: [Badge]

        var accessibilityLabel: String {
            AppCopy.boroughLabel(name, started: started, finished: finished, of: total).text
        }
    }

    /// Your Blocks' row (DS5).
    nonisolated struct Row: Equatable, Sendable {
        /// "9 of 197 started" or "—".
        let value: String
        let accessibilityLabel: String
    }

    /// The order kept while the screen is open (DS4).
    nonisolated struct Order: Equatable, Sendable {
        let boroughs: [UInt8]
        let codes: [String]
    }

    let state: State
    /// Those with progress, by the latest of it; all of them, by the
    /// region's order after that, while the first count runs.
    let boroughs: [Borough]

    var order: Order {
        Order(boroughs: boroughs.map(\.id), codes: boroughs.flatMap { $0.badges.map(\.code) })
    }

    /// The same in `order`; what it does not have comes after, as sorted.
    func ordered(by order: Order?) -> NeighborhoodsContent {
        guard let order else { return self }
        let boroughs = Self.sorted(boroughs, by: order.boroughs, \.id).map { borough in
            Borough(
                id: borough.id, name: borough.name, total: borough.total, started: borough.started,
                finished: borough.finished, badges: Self.sorted(borough.badges, by: order.codes, \.code)
            )
        }
        return NeighborhoodsContent(state: state, boroughs: boroughs)
    }

    private static func sorted<T, ID: Hashable>(_ items: [T], by ids: [ID], _ id: (T) -> ID) -> [T] {
        let places = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        return items.enumerated().sorted {
            (places[id($0.element)] ?? .max, $0.offset) < (places[id($1.element)] ?? .max, $1.offset)
        }.map(\.element)
    }

    private init(state: State, boroughs: [Borough]) {
        self.state = state
        self.boroughs = boroughs
    }
}

/// What is known of one region's neighborhoods.
nonisolated struct NeighborhoodsInput: Sendable {
    let region: Region
    /// `nil` before the first read of the milestones.
    let snapshot: MilestoneSnapshot?
    /// The region's own count; `nil` for one nothing has counted.
    let phase: YourBlocksContent.Phase?
    /// Names and outlines; `nil` until they are read.
    var all: Neighborhoods?
    /// The last day a block of each was walked for the first time
    /// (`NeighborhoodStreets`); empty until it is read.
    var latest: [String: WalkedDayKey] = [:]

    /// The numbers of the last count; `nil` until there are any, and empty
    /// when the sidecar was refused.
    var shares: [String: MilestoneMeasures.Share]? { snapshot?.regions[region.id]?.measures.neighborhoods }

    /// A first count shows "—" for each number, and so does an import's,
    /// which counts the region again.
    var isCounting: Bool { phase == .counting || (shares == nil && failure == nil) }

    /// Why there is no count to show.
    var failure: YourBlocksContent.Phase? { phase == .unavailable || phase == .countFailed ? phase : nil }

    func share(of code: String) -> MilestoneMeasures.Share { shares?[code] ?? .init() }

    /// Each neighborhood's kept tiers.
    var earned: [String: [EarnedMilestone]] {
        Dictionary(grouping: snapshot?.earned.filter { earned in
            guard case .neighborhood(region.id, _) = earned.milestone.subject else { return false }
            return true
        } ?? []) { earned in
            if case .neighborhood(_, let code) = earned.milestone.subject { code } else { "" }
        }
    }
}

nonisolated extension NeighborhoodsContent {
    /// The row in Your Blocks: "—" while the first count runs, `nil` with a
    /// refused sidecar, or in a region nothing has counted.
    static func row(_ input: NeighborhoodsInput) -> Row? {
        if let shares = input.shares {
            guard !shares.isEmpty, input.failure == nil else { return nil }
            if input.phase != .counting {
                let earned = input.earned
                let started = shares.count { $0.value.count > 0 || earned[$0.key] != nil }
                return Row(
                    value: AppCopy.neighborhoodsStarted(started, of: shares.count).text,
                    accessibilityLabel: AppCopy.neighborhoodsRowLabel(started: started, of: shares.count).text
                )
            }
        } else if input.phase != .counting {
            return nil
        }
        return Row(
            value: AppCopy.countingPlaceholder,
            accessibilityLabel: AppCopy.neighborhoodsRowLabel(started: nil, of: 0).text
        )
    }

    init(_ input: NeighborhoodsInput) {
        // The last numbers stay when a later count fails.
        if input.shares == nil, let failure = input.failure {
            self.init(state: .failed(failure), boroughs: [])
            return
        }
        guard let all = input.all else {
            self.init(state: .counting, boroughs: [])
            return
        }
        let earned = input.earned
        let standings = all.all.map { NeighborhoodStanding($0, input: input, earned: earned[$0.code] ?? []) }
        let isFirstCount = input.shares == nil
        let groups = Dictionary(grouping: standings, by: \.neighborhood.areaCode)
        let boroughs = input.region.areas.compactMap { area -> (Borough, WalkedDayKey?)? in
            guard let group = groups[area.code] else { return nil }
            let started = group.filter(\.hasProgress).sorted(by: NeighborhoodStanding.comesBefore)
            guard isFirstCount || !started.isEmpty else { return nil }
            let borough = Borough(
                id: area.code, name: area.name, total: group.count,
                started: input.isCounting ? nil : started.count,
                finished: started.count { $0.finish != nil },
                badges: started.map(\.badge)
            )
            // A tier no day row shows is dated when it was found, which says
            // nothing about when anyone walked.
            let days = started.flatMap { standing in
                standing.kept.values.map(\.entry).filter(\.isDayKnown).map(\.day)
                    + [input.latest[standing.neighborhood.code]].compactMap(\.self)
            }
            return (borough, days.max())
        }
        let sorted = boroughs.enumerated().sorted { left, right in
            let (first, second) = (left.element.1?.value ?? 0, right.element.1?.value ?? 0)
            return first == second ? left.offset < right.offset : first > second
        }.map(\.element.0)
        self.init(state: isFirstCount ? .counting : sorted.isEmpty ? .empty : .listed, boroughs: sorted)
    }
}

/// How many badges stand in a row (DS3, design "Accessibility and sizes").
nonisolated enum NeighborhoodColumns {
    static let minimumCell: CGFloat = 104
    static let spacing: CGFloat = 6
    /// Wide layouts take more than three.
    static let wideWidth: CGFloat = 540

    /// - Parameters:
    ///   - width: the grid's own.
    ///   - container: the screen's.
    ///   - widestWord: of the names shown, at their size: a word is never
    ///     broken or cut, so with one too wide for the cell there are fewer.
    static func count(width: CGFloat, container: CGFloat, isAccessibilitySize: Bool, widestWord: CGFloat) -> Int {
        let fitting = max(1, Int((width + spacing) / (minimumCell + spacing)))
        var count = isAccessibilitySize ? 2 : container >= wideWidth ? fitting : min(fitting, 3)
        while count > 1, cell(width: width, count: count) < widestWord { count -= 1 }
        return count
    }

    static func cell(width: CGFloat, count: Int) -> CGFloat {
        (width - spacing * CGFloat(count - 1)) / CGFloat(count)
    }
}
