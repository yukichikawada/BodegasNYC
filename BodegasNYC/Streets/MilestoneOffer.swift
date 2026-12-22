import Foundation

/// What the map's milestone card says (#280 PR 3, design DS6): one new
/// milestone, several folded into one card, or, once, the ones earned before
/// Milestones first ran (owner D1).
nonisolated struct MilestoneOffer: Hashable, Sendable {
    nonisolated enum Kind: Hashable, Sendable {
        case one(EarnedMilestone, detail: String?)
        case several(Int)
        /// How many there are in all: "Twelve milestones so far."
        case reveal(Int)
    }

    let kind: Kind
    /// What tapping or closing the card marks seen.
    let ids: Set<String>

    /// `nil` when the ledger has nothing left to say. The reveal comes
    /// first: it is what introduces the feature, and the new ones wait for a
    /// later open. With `limitedTo`, only those are offered: a card already
    /// up never takes on more.
    init?(_ snapshot: MilestoneSnapshot, limitedTo ids: Set<String>? = nil) {
        if ids == nil, snapshot.reveal == .pending, !snapshot.earned.isEmpty {
            kind = .reveal(snapshot.earned.count)
            self.ids = []
            return
        }
        let unseen = snapshot.earned.filter { !$0.entry.seen && ids?.contains($0.id) != false }
        guard let first = unseen.first else { return nil }
        self.ids = Set(unseen.map(\.id))
        kind = unseen.count > 1
            ? .several(unseen.count)
            : .one(first, detail: snapshot.detail(of: first.milestone))
    }

    var isReveal: Bool {
        if case .reveal = kind { true } else { false }
    }

    func title(in catalog: RegionCatalog = .shipped) -> String {
        switch kind {
        case .one(let earned, _):
            let region = earned.milestone.subject.regionID.flatMap { catalog.region(id: $0) }
            return AppCopy.milestoneName(earned.milestone, in: region).text
        case .several(let count): return AppCopy.milestonesNew(count).text
        case .reveal(let count): return AppCopy.milestonesSoFar(count).text
        }
    }

    var message: String? {
        if case .one(_, let detail) = kind { detail } else { nil }
    }

    var action: AppCopy.MilestoneMoment {
        if case .one = kind { .seeIt } else { .seeThem }
    }
}

nonisolated extension MilestoneSnapshot {
    /// The line under `milestone`'s name, by the region's last numbers;
    /// `isLater` when it stands beside an earlier day's date.
    func detail(of milestone: Milestone, isLater: Bool = false) -> String? {
        let measures = milestone.subject.regionID.flatMap { regions[$0]?.measures }
        return AppCopy.milestoneDetail(milestone, measures: measures, isLater: isLater)?.text
    }
}

/// The milestone screen for one milestone (design DS2): what it says, its
/// medal, and whether it celebrates.
nonisolated struct MilestoneMoment: Identifiable, Sendable, Equatable {
    let earned: EarnedMilestone
    let title: String
    let detail: String?
    let date: AppCopy.MilestoneLine
    let medal: MilestoneMedal
    /// A big milestone whose celebration has not played. Otherwise the
    /// screen opens at rest.
    let celebrates: Bool

    var id: String { earned.id }
    var milestone: Milestone { earned.milestone }

    /// `nil` for a small milestone, which has a card and a row only.
    init?(
        _ earned: EarnedMilestone, in snapshot: MilestoneSnapshot, catalog: RegionCatalog = .shipped,
        now: Date = AppClock.now()
    ) {
        guard earned.milestone.size == .big,
              let region = earned.milestone.subject.regionID.flatMap({ catalog.region(id: $0) }),
              let medal = MilestoneMedal(earned.milestone, in: region) else { return nil }
        self.earned = earned
        self.medal = medal
        title = AppCopy.milestoneName(earned.milestone, in: region).text
        let isToday = earned.entry.isDayKnown && earned.entry.day >= WalkedDayKey(date: now, in: region.timeZone)
        detail = snapshot.detail(of: earned.milestone, isLater: !isToday)
        date = AppCopy.milestoneDate(earned.entry.day, isDayKnown: earned.entry.isDayKnown)
        celebrates = !earned.entry.celebrated
    }

    /// The share a place's celebration counts up to (design DS3).
    var countsTo: Int? {
        if case .percent(let tier) = milestone.goal { tier } else { nil }
    }
}

/// What is struck on a medal, and its metal (design DS2).
nonisolated struct MilestoneMedal: Sendable, Equatable {
    /// Gold means driven and nothing else, so a walking milestone's medal
    /// takes its region's walked colour. Change `metal(for:in:)` to change
    /// that; every medal, ray and coin follows, in the app and the picture.
    nonisolated enum Metal: Sendable, Equatable {
        case gold
        case walked(RegionPalette)
    }

    let metal: Metal
    let top: String
    let number: String
    let bottom: String

    static func metal(for milestone: Milestone, in region: Region) -> Metal {
        milestone.goal == .freeway ? .gold : .walked(region.palette)
    }

    /// `nil` for a first, which has no medal.
    init?(_ milestone: Milestone, in region: Region) {
        typealias Words = AppCopy.MilestoneMoment
        let place = AppCopy.milestonePlace(milestone.subject, in: region)
        switch milestone.goal {
        case .freeway:
            let route: UInt16
            switch milestone.subject {
            case .route(_, let id), .routeDirection(_, let id, _): route = id
            default: return nil
            }
            (top, number, bottom) = (Words.allOf.copy.text, "\(route)", Words.freeway.copy.text)
        case .percent(let tier):
            // Driven blocks count too where there is driving (#251).
            let how = region.hasDriving ? Words.ofBlocks : Words.onFoot
            (top, number, bottom) = (place, "\(tier)%", how.copy.text)
        case .blocks(let tier):
            (top, number, bottom) = (place, AppCopy.groupedCount(tier), Words.blocks.copy.text)
        case .miles(let tier):
            (top, number, bottom) = (place, AppCopy.groupedCount(tier), Words.miles.copy.text)
        case .firstCounted, .firstWalked, .firstDriven, .firstFreeway:
            return nil
        }
        metal = Self.metal(for: milestone, in: region)
    }
}
