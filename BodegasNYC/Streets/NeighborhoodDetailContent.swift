import Foundation

/// Where one neighborhood stands: what its badge, its place in the order and
/// its own screen are all made from.
nonisolated struct NeighborhoodStanding: Sendable {
    let neighborhood: Neighborhoods.Neighborhood
    /// Its four milestones, lowest first.
    let ladder: [Milestone]
    /// The earned ones, by id.
    let kept: [String: EarnedMilestone]
    let now: MilestoneMeasures.Share
    let isCounting: Bool
    /// Blocks to the next tier; 0 when there is none, or it is reached and
    /// waits for the pass that records it.
    let left: Int

    init(_ neighborhood: Neighborhoods.Neighborhood, input: NeighborhoodsInput, earned: [EarnedMilestone]) {
        self.neighborhood = neighborhood
        ladder = MilestoneCatalog.neighborhood(.neighborhood(region: input.region.id, code: neighborhood.code))
        let kept = Dictionary(earned.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let now = input.share(of: neighborhood.code)
        let next = ladder.first { kept[$0.id] == nil }?.goal.sharePercent
        self.kept = kept
        self.now = now
        isCounting = input.isCounting
        left = next.map { max(0, now.target(percent: $0) - now.count) } ?? 0
    }

    var next: Milestone? { ladder.first { kept[$0.id] == nil } }
    /// Finishing it, once earned.
    var finish: EarnedMilestone? { ladder.last.flatMap { kept[$0.id] } }
    /// DS4: a block walked now, or a tier earned.
    var hasProgress: Bool { now.count > 0 || !kept.isEmpty }

    var badge: NeighborhoodsContent.Badge {
        NeighborhoodsContent.Badge(
            code: neighborhood.code,
            name: neighborhood.name,
            tiers: ladder.map { kept[$0.id] != nil },
            percent: isCounting ? nil : AreaProgress.percent(walked: now.count, total: now.total),
            next: next?.goal,
            finish: finish?.entry
        )
    }

    /// DS4: under way first, fewest blocks to the next tier first, then
    /// finished, newest first; ties by name.
    static func comesBefore(_ left: NeighborhoodStanding, _ right: NeighborhoodStanding) -> Bool {
        switch (left.finish, right.finish) {
        case (nil, .some): return true
        case (.some, nil): return false
        case let (first?, second?) where first.entry.day != second.entry.day: return first.entry.day > second.entry.day
        case (nil, nil) where left.left != right.left: return left.left < right.left
        default:
            return left.neighborhood.name.localizedStandardCompare(right.neighborhood.name) == .orderedAscending
        }
    }
}

/// One neighborhood's own screen (#297 PR 2, design DS6, DS11): its number
/// now, and each tier with its date, or how far off the next one is.
nonisolated struct NeighborhoodDetailContent: Equatable, Sendable {
    nonisolated struct Tier: Equatable, Sendable, Identifiable {
        /// Part of the row's accessibility identifier: "50", "finished".
        let id: String
        let title: String
        let isEarned: Bool
        /// Its date, or on the next one "46 more blocks"; `nil` on a later one.
        let trailing: String?
        let accessibilityLabel: String
        /// The medal it opens: an earned half or finish.
        let opens: EarnedMilestone?
    }

    /// "58% · 155 of 268 blocks", "Finished · 91% now" or "—".
    let share: AppCopy.MilestoneLine
    let tiers: [Tier]
    /// As the grid shows it.
    let badge: NeighborhoodsContent.Badge

    /// `nil` for a code the region's neighborhoods do not have.
    init?(code: String, input: NeighborhoodsInput) {
        guard let neighborhood = input.all?.neighborhood(code: code) else { return nil }
        let standing = NeighborhoodStanding(neighborhood, input: input, earned: input.earned[code] ?? [])
        badge = standing.badge
        share = standing.isCounting
            ? AppCopy.milestoneCounting
            : AppCopy.neighborhoodShare(standing.now, isFinished: standing.finish != nil)
        let next = standing.next
        tiers = standing.ladder.map { milestone in
            let title = AppCopy.neighborhoodTier(milestone.goal)
            let earned = standing.kept[milestone.id]
            let date = earned.map { AppCopy.milestoneDate($0.entry.day, isDayKnown: $0.entry.isDayKnown) }
            let more = milestone == next && standing.left > 0 && !standing.isCounting
                ? AppCopy.moreBlocks(standing.left).text : nil
            return Tier(
                id: milestone.id.split(separator: ".").last.map(String.init) ?? milestone.id,
                title: title.text,
                isEarned: earned != nil,
                trailing: date?.text ?? more,
                accessibilityLabel: AppCopy.neighborhoodTierLabel(title, trailing: date?.spoken ?? more).text,
                opens: milestone.size == .big ? earned : nil
            )
        }
    }
}
