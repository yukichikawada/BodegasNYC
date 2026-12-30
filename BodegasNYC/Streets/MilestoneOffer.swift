import Foundation

/// What the map's milestone medal stands for (#280 PR 3 design DS6, #307): one
/// new milestone, several under one label, or, once, the ones earned before
/// Milestones first ran (owner D1).
nonisolated struct MilestoneOffer: Hashable, Sendable {
    nonisolated enum Kind: Hashable, Sendable {
        case one(EarnedMilestone, detail: String?)
        case several(Int)
        /// How many there are in all: "Twelve milestones so far."
        case reveal(Int)
    }

    let kind: Kind
    /// What a tap or a flick marks seen.
    let ids: Set<String>
    /// What a tap opens (#307).
    let opens: Destination

    /// `nil` when the ledger has nothing left to say. The reveal comes
    /// first: it is what introduces the feature, and the new ones wait for a
    /// later open. With `limitedTo`, only those are offered: a medal
    /// already up never takes on more.
    init?(_ snapshot: MilestoneSnapshot, limitedTo ids: Set<String>? = nil) {
        let revealed = snapshot.revealed
        if ids == nil, snapshot.reveal == .pending, !revealed.isEmpty {
            kind = .reveal(revealed.count)
            self.ids = []
            opens = .list(row: nil)
            return
        }
        let unseen = snapshot.earned.filter { !$0.entry.seen && ids?.contains($0.id) != false }
        guard let first = unseen.first else { return nil }
        self.ids = Set(unseen.map(\.id))
        opens = Self.destination(for: unseen)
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

    /// Where a milestone leads: one big one to its screen, a small one to its
    /// ladder's (#323 DS11); the rest to the trophy case, several at the first
    /// one's cell and a first, which has no screen, at its own. Neighborhoods
    /// have no cell there (#297 DS9): a small one leads to its neighborhood,
    /// and several that are all theirs to the Neighborhoods screen.
    nonisolated enum Destination: Hashable, Sendable {
        case screen(EarnedMilestone)
        case milestone(MilestoneLadder)
        case list(row: String?)
        case neighborhood(region: Int, code: String)
        case neighborhoods(region: Int)
    }

    /// For the medal's milestones or a notification's (#280 PR 4), newest
    /// first.
    static func destination(for milestones: [EarnedMilestone]) -> Destination {
        guard milestones.count == 1, let earned = milestones.first else {
            let regions = Set(milestones.map(\.milestone.subject.regionID))
            guard milestones.allSatisfy({ $0.milestone.family == .neighborhood }), regions.count == 1,
                  case .some(.some(let region)) = regions.first else {
                return .list(row: milestones.lazy.filter { $0.milestone.family != .neighborhood }
                    .compactMap { MilestoneLadder($0.milestone)?.id }.first)
            }
            return .neighborhoods(region: region)
        }
        if earned.milestone.size == .big { return .screen(earned) }
        if case .neighborhood(let region, let code) = earned.milestone.subject {
            return .neighborhood(region: region, code: code)
        }
        guard let ladder = MilestoneLadder(earned.milestone), !ladder.isFirst else {
            return .list(row: MilestoneLadder(earned.milestone)?.id)
        }
        return .milestone(ladder)
    }
}

nonisolated extension MilestoneSnapshot {
    /// What the one card for the old milestones counts: those of the trophy
    /// case it opens. Neighborhoods have no such card (#297 DS10).
    var revealed: [EarnedMilestone] { earned.filter { $0.milestone.family != .neighborhood } }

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
    /// A neighborhood's boundary, which its picture shows (#297 E5).
    let outline: [[Coordinate]]?

    var id: String { earned.id }
    var milestone: Milestone { earned.milestone }

    /// `nil` for a small milestone, which has a map medal and a row only.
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
        if case .neighborhood(_, let code) = earned.milestone.subject {
            outline = region.neighborhoods?.neighborhood(code: code)?.outline
        } else {
            outline = nil
        }
    }

    /// The share a place's celebration counts up to (design DS3). A finished
    /// neighborhood has none, as a freeway: its number is not a hundred.
    var countsTo: Int? {
        switch milestone.goal {
        case .percent(let tier), .neighborhoodPercent(let tier): tier
        default: nil
        }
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
    /// Struck in place of the number: on a first's map medal (#307 D4), and a
    /// finished neighborhood's (#297 DS7), since finished is 95 percent.
    let symbol: String?

    static func metal(for milestone: Milestone, in region: Region) -> Metal {
        switch milestone.goal {
        case .freeway, .firstDriven, .firstFreeway: .gold
        case .percent, .blocks, .miles, .firstCounted, .firstWalked, .neighborhoodPercent, .neighborhoodFinished:
            .walked(region.palette)
        }
    }

    /// `nil` for a first, which has a medal on the map only (`onMap`).
    init?(_ milestone: Milestone, in region: Region) {
        typealias Words = AppCopy.MilestoneMoment
        let place = AppCopy.milestonePlace(milestone.subject, in: region)
        func neighborhood() -> String {
            Self.topLine(place, among: region.neighborhoods?.all.map(\.name) ?? [])
        }
        var symbol: String?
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
        case .neighborhoodPercent(let tier):
            (top, number, bottom) = (neighborhood(), "\(tier)%", Words.ofItsBlocks.copy.text)
        case .neighborhoodFinished:
            (top, number, bottom) = (neighborhood(), "", Words.finished.copy.text)
            symbol = "checkmark"
        case .firstCounted, .firstWalked, .firstDriven, .firstFreeway:
            return nil
        }
        self.symbol = symbol
        metal = Self.metal(for: milestone, in: region)
    }
}

// The medals only the map shows (#307): a first's, the reveal's count, and a
// fan's back ones.
nonisolated extension MilestoneMedal {
    private init(metal: Metal, number: String = "", symbol: String? = nil) {
        self.metal = metal
        self.number = number
        self.symbol = symbol
        top = ""
        bottom = ""
    }

    /// `milestone`'s medal on the map. A first shows who made it, on foot or
    /// by car, since a bare "1" says little (D4). One of no region takes the
    /// palette of `lastActive`.
    static func onMap(
        _ milestone: Milestone, in catalog: RegionCatalog = .shipped, lastActive: Region
    ) -> MilestoneMedal {
        let region = milestone.subject.regionID.flatMap { catalog.region(id: $0) } ?? lastActive
        if let medal = MilestoneMedal(milestone, in: region) { return medal }
        let metal = metal(for: milestone, in: region)
        return MilestoneMedal(metal: metal, symbol: metal == .gold ? "car.fill" : "figure.walk")
    }

    /// The reveal's front medal, struck with how many there are.
    static func count(_ count: Int, lastActive: Region) -> MilestoneMedal {
        MilestoneMedal(metal: .walked(lastActive.palette), number: count < 100 ? "\(count)" : "99+")
    }

    /// Its metal alone, for the back of a fan.
    var blank: MilestoneMedal { MilestoneMedal(metal: metal) }
}
