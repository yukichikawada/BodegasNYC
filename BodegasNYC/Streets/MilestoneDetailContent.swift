import Foundation

/// One milestone's own screen (#323 PR 2, eng E11, design "Strings" and
/// "States"): a place's, a distance's or a freeway's badge, its number now,
/// and each tier with its date, or how far off the next one is. A function of
/// the same rows and snapshot as the trophy case, so the two never disagree.
/// Tiers are what was earned and stay; the number is always the one now.
struct MilestoneDetailContent: Equatable {
    /// A row of the screen, the neighborhood's own type.
    typealias Tier = NeighborhoodDetailContent.Tier

    /// Its trophy case cell: the badge.
    let cell: TrophyCaseContent.Cell
    /// "Manhattan", "Blocks walked in New York City", "The 405".
    let name: String
    /// "5.1% · 480 of 9,300 blocks", "—" while the first count runs, or `nil`
    /// for a region with no count.
    let share: AppCopy.MilestoneLine?
    /// Lowest first; a freeway has one.
    let tiers: [Tier]
    /// Under a freeway's: "North 62%" and "South 34%", where they are known.
    let directions: [AppCopy.MilestoneLine]

    /// `nil` for what the trophy case does not list, and for a first or a
    /// neighborhood, which have no such screen.
    init?(
        _ ladder: MilestoneLadder, in milestones: MilestonesContent, snapshot: MilestoneSnapshot?,
        catalog: RegionCatalog = .shipped
    ) {
        guard !ladder.isFirst, let region = ladder.regionID.flatMap({ catalog.region(id: $0) }),
              let row = milestones.groups.lazy.flatMap(\.rows).first(where: { $0.ladder == ladder }) else { return nil }
        let isCounting = row.numbers == AppCopy.milestoneCounting
        let known = snapshot?.regions[region.id]?.measures
        // Only the numbers the row shows too.
        let measures = isCounting || row.numbers == nil ? nil : known
        cell = TrophyCaseContent.Cell(row, in: region, measures: known)
        name = Self.name(of: ladder, in: region)
        share = isCounting ? AppCopy.milestoneCounting : measures.flatMap { Self.share(of: ladder, $0, in: region) }
        let ways = Self.directions(of: ladder, measures)
        directions = ways

        let ladderTiers = ladder.milestones(in: region)
        let kept = Dictionary(
            (snapshot?.earned ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }
        )
        let next = ladderTiers.first { kept[$0.id] == nil }
        tiers = ladderTiers.map { milestone in
            // With no count it is not known whether the ways are told apart,
            // so nothing is said of them.
            let title = AppCopy.milestoneTier(
                milestone.goal, hasDirections: known?.hasDirections(milestone.subject) ?? false
            )
            let earned = kept[milestone.id]
            var trailing = earned.map { AppCopy.milestoneDate($0.entry.day, isDayKnown: $0.entry.isDayKnown) }
            if milestone == next, let measures { trailing = AppCopy.milestoneLeft(to: milestone, measures) }
            return Tier(
                id: milestone.id.split(separator: ".").last.map(String.init) ?? milestone.id,
                title: title.text,
                isEarned: earned != nil,
                trailing: trailing?.text,
                accessibilityLabel: AppCopy.milestoneTierLabel(title, trailing: trailing, directions: ways).text,
                opens: milestone.size == .big ? earned : nil
            )
        }
    }

    /// Worth keeping on screen when a later count fails.
    var isKept: Bool { share != AppCopy.milestoneCounting }

    /// The cell's name, with the place a distance is of: the region's panel
    /// says it there, and nothing does here.
    static func name(of ladder: MilestoneLadder, in region: Region) -> String {
        AppCopy.trophyName(AppCopy.milestoneLadderTitle(ladder, in: region, namesPlace: true))
    }

    private static func share(
        of ladder: MilestoneLadder, _ measures: MilestoneMeasures, in region: Region
    ) -> AppCopy.MilestoneLine? {
        switch ladder {
        case .place(let subject): AppCopy.milestonePlaceNow(measures.share(of: subject))
        case .distance: AppCopy.milestoneDistanceNow(measures, style: region.distanceStyle)
        // Both ways together, as its cell counts.
        case .freeway(_, let route): AppCopy.milestoneFreewayNow(measures.routes[route] ?? .init())
        case .first: nil
        }
    }

    private static func directions(
        of ladder: MilestoneLadder, _ measures: MilestoneMeasures?
    ) -> [AppCopy.MilestoneLine] {
        guard case .freeway(_, let route) = ladder, let ways = measures?.directions[route] else { return [] }
        return CompassDirection.allCases.compactMap { way in
            ways[way.milestoneKey].map { AppCopy.freewayDirection(way, $0) }
        }
    }
}
