import Foundation

/// The trophy case (#323 design DS6, DS7, DS10 and its states), as a pure
/// function of `MilestonesContent`: one cell per row of its groups, in their
/// order, and the Neighborhoods tile (eng E1). Which ladders are listed is
/// decided there and nowhere else.
struct TrophyCaseContent: Equatable {
    enum State: Equatable {
        case listed
        /// Nothing earned: this line over the panels.
        case empty(line: String)
        /// No count to show: Your Blocks' line for it. Always a phase that
        /// has one, or the screen would be blank.
        case failed(YourBlocksContent.Phase)

        /// The active region's own reason; when its count did not fail, the
        /// one that did is another region's: outside every region with
        /// nothing walked in the active one, that is all there was to list.
        static func failure(_ active: YourBlocksContent.Phase) -> State {
            switch active {
            case .unavailable, .countFailed: .failed(active)
            case .counting, .zero, .counted: .failed(.countFailed)
            }
        }
    }

    /// What a cell's badge draws; the tiers under it are the cell's.
    enum Badge: Equatable {
        case place(MilestoneSubject)
        case distance(DistanceFace)
        case freeway(FreewayFace)
        case first(First)
        case neighborhoods
    }

    /// The number struck on a distance badge (DS4).
    struct DistanceFace: Equatable {
        /// The newest tier earned, or the next one; "—" while nothing is
        /// earned and the first count runs.
        let number: String
        /// "BLOCKS" or "MILES".
        let unit: String
        let isEarned: Bool
    }

    /// A freeway's marker (DS3).
    struct FreewayFace: Equatable {
        let number: String
        /// 0 to 1, by the number its row shows.
        let driven: Double
        let isEarned: Bool
    }

    /// What a tap on a cell opens (DS11, DS12); a first's opens nothing.
    enum Opens: Equatable {
        /// Its own screen (#323 PR 2).
        case detail(MilestoneLadder)
        /// A big milestone whose celebration has not played comes first; its
        /// Done lands on that screen.
        case medal(EarnedMilestone, then: MilestoneLadder)
        case neighborhoods

        /// For VoiceOver.
        var hint: AppCopy.MilestoneMoment {
            switch self {
            case .detail: .milestoneHint
            case .medal: .rowHint
            case .neighborhoods: .neighborhoodsHint
            }
        }
    }

    /// The four kinds of first, each with its glyph (DS5).
    enum First: Equatable, CaseIterable {
        case place, walked, driven, freeway
    }

    struct Cell: Equatable, Identifiable {
        /// The row's, `MilestoneRow.id`.
        let id: String
        let badge: Badge
        let name: String
        /// Under the name (DS6): the number now, "Earned", or a date.
        let caption: String
        /// Lowest first; empty for a badge without dots.
        var tiers: [Bool] = []
        var palette = RegionPalette.newYork
        let accessibilityLabel: String
        /// With none it is not a button.
        var opens: Opens?
        /// `caption` is a number of the last count.
        var hasCount = false

        var accessibilityIdentifier: String {
            badge == .neighborhoods ? "milestones.neighborhoods" : "milestones.row.\(id)"
        }
    }

    enum Family: Equatable {
        case places, distance, freeways, firsts

        /// DS10; the firsts are a panel of their own, which says so.
        var title: AppCopy.Milestones? {
            switch self {
            case .places: .placesHeader
            case .distance: .distanceHeader
            case .freeways: .freewaysHeader
            case .firsts: nil
            }
        }
    }

    struct Section: Equatable, Identifiable {
        let family: Family
        let cells: [Cell]

        var id: Family { family }
    }

    /// One region, or the firsts of every region.
    struct Panel: Equatable, Identifiable {
        /// `MilestoneGroup.id`.
        let id: Int
        let title: String
        let sections: [Section]
    }

    /// The tile that opens the Neighborhoods screen (owner O2).
    struct Neighborhoods: Equatable {
        let region: Int
        let row: NeighborhoodsContent.Row

        static let cellID = "neighborhoods"
    }

    let state: State
    let panels: [Panel]

    /// Some of it is of a count, so it is worth keeping when a later one fails.
    var hasCounts: Bool { panels.contains { $0.sections.contains { $0.cells.contains(where: \.hasCount) } } }

    /// The panel that holds the cell `id`: where to scroll to before it.
    func panel(ofCell id: String) -> Panel.ID? {
        panels.first { $0.sections.contains { $0.cells.contains { $0.id == id } } }?.id
    }

    /// What an open screen shows: when the count fails under it, the last
    /// numbers stay (#323 states).
    func shown(over last: TrophyCaseContent?) -> TrophyCaseContent {
        if case .failed = state, let last { last } else { self }
    }

    /// - Parameters:
    ///   - snapshot: what `milestones` was made from: the shares behind its
    ///     numbers.
    ///   - neighborhoods: Your Blocks' row; `nil` when it has none.
    ///   - phase: the active region's, for why there is nothing to list.
    ///   - lastActive: whose palette a first of no region takes, as its
    ///     medal on the map does (`MilestoneMedal.onMap`).
    init(
        _ milestones: MilestonesContent, snapshot: MilestoneSnapshot?, neighborhoods: Neighborhoods?,
        phase: YourBlocksContent.Phase, lastActive: Region, catalog: RegionCatalog = .shipped
    ) {
        state = switch milestones.state {
        case .hidden: .failure(phase)
        case .empty(let line): .empty(line: line)
        case .loading, .earned: .listed
        }
        panels = milestones.groups.map { group in
            let cells = group.rows.map { row in
                let region = row.ladder.regionID.flatMap { catalog.region(id: $0) }
                let numbers = row.ladder.regionID.flatMap { snapshot?.regions[$0] }
                var cell = Cell(row, in: region, measures: numbers?.measures)
                if region == nil { cell.palette = lastActive.palette }
                return (Family(row.ladder), cell)
            }
            let sections = [Family.places, .distance, .freeways, .firsts].compactMap { family -> Section? in
                var own = cells.filter { $0.0 == family }.map(\.1)
                if family == .places, let neighborhoods, neighborhoods.region == group.id {
                    own.append(Cell(neighborhoods.row))
                }
                return own.isEmpty ? nil : Section(family: family, cells: own)
            }
            return Panel(id: group.id, title: group.title, sections: sections)
        }
    }
}

private extension TrophyCaseContent.Family {
    init(_ ladder: MilestoneLadder) {
        switch ladder {
        case .place: self = .places
        case .distance: self = .distance
        case .freeway: self = .freeways
        case .first: self = .firsts
        }
    }
}

private extension TrophyCaseContent.Opens {
    init?(_ row: MilestoneRow) {
        if row.ladder.isFirst { return nil }
        if let medal = row.opens, !medal.entry.celebrated {
            self = .medal(medal, then: row.ladder)
        } else {
            self = .detail(row.ladder)
        }
    }
}

extension TrophyCaseContent.Cell {
    fileprivate init(_ neighborhoods: NeighborhoodsContent.Row) {
        self.init(
            id: TrophyCaseContent.Neighborhoods.cellID, badge: .neighborhoods,
            name: AppCopy.Neighborhoods.title.copy.text, caption: neighborhoods.value,
            accessibilityLabel: neighborhoods.accessibilityLabel, opens: .neighborhoods
        )
    }

    /// A row with no numbers is of a region with no count, or a first: its
    /// date stands in their place.
    init(_ row: MilestoneRow, in region: Region?, measures: MilestoneMeasures?) {
        let isCounting = row.numbers == AppCopy.milestoneCounting
        let counted = row.numbers == nil || isCounting ? nil : measures
        // A freeway's milestone is its one tier, and its date says it is earned.
        let isEarned = row.date != nil
        var caption = isCounting ? AppCopy.countingPlaceholder : row.date?.text ?? ""
        let badge: TrophyCaseContent.Badge
        switch row.ladder {
        case .place(let subject):
            badge = .place(subject)
            if let share = counted?.share(of: subject) { caption = AppCopy.percentText(share.percent) }
        case .distance:
            badge = .distance(.init(row, in: region, isCounting: isCounting))
            if let counted, let region {
                caption = AppCopy.distanceWalked(counted, style: region.distanceStyle).text
            }
        case .freeway(_, let route):
            // Both ways together, as its row counts.
            let share = measures?.routes[route] ?? .init()
            badge = .freeway(.init(number: String(route), driven: share.fraction, isEarned: isEarned))
            if isEarned, row.numbers != nil {
                caption = AppCopy.Milestones.earned.copy.text
            } else if counted != nil {
                caption = AppCopy.percentText(share.percent)
            }
        case .first(let milestone):
            badge = .first(.init(milestone.goal))
        }
        self.init(
            id: row.id, badge: badge, name: AppCopy.trophyName(row.title), caption: caption, tiers: row.tiers,
            palette: row.palette, accessibilityLabel: AppCopy.capitalized(row.accessibilityLabel),
            opens: TrophyCaseContent.Opens(row), hasCount: counted != nil
        )
    }
}

private extension TrophyCaseContent.DistanceFace {
    init(_ row: MilestoneRow, in region: Region?, isCounting: Bool) {
        let earned = row.tiers.lastIndex(of: true)
        let goals = region.map { row.ladder.milestones(in: $0).map(\.goal) } ?? []
        let tier: Int? = switch goals.dropFirst(earned ?? 0).first {
        case .blocks(let tier), .miles(let tier): tier
        default: nil
        }
        let unit: AppCopy.MilestoneMoment = region?.distanceStyle == .miles ? .miles : .blocks
        number = earned == nil && isCounting
            ? AppCopy.countingPlaceholder : tier.map(AppCopy.groupedCount) ?? AppCopy.countingPlaceholder
        self.unit = unit.copy.text.uppercased()
        isEarned = earned != nil
    }
}

private extension TrophyCaseContent.First {
    init(_ goal: MilestoneGoal) {
        self = switch goal {
        case .firstWalked: .walked
        case .firstDriven: .driven
        case .firstFreeway: .freeway
        default: .place
        }
    }
}

private extension MilestoneMeasures.Share {
    var percent: AreaProgress.Percent { AreaProgress.percent(walked: count, total: total) }
}
