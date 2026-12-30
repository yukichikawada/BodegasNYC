import Foundation

// MARK: - The milestone medal on the map, celebration and picture (#280 PR 3, design DS2, DS6, DS8, DS13; #307)

nonisolated extension AppCopy {
    /// The map medal's and the celebration's fixed strings. Share and Done are
    /// the app's own.
    nonisolated enum MilestoneMoment: CaseIterable, Hashable, Sendable {
        /// Under a freeway: the Freeways row counts the whole length, this
        /// counts main lanes (#280 D6), so no miles and no "end to end".
        case mainLanes
        /// The medal's rim words, set in capitals.
        case allOf, freeway, onFoot, ofBlocks, blocks, miles
        /// A neighborhood's (#297 DS7): never "all", since finished is 95
        /// percent.
        case ofItsBlocks, finished
        /// What the map's medal for a big milestone, a tier's row and a trophy
        /// case cell not yet celebrated do (VoiceOver).
        case rowHint
        /// What every other cell and the map's small medal do (#323 DS11).
        case milestoneHint
        /// What the map's medal does for the others (#307).
        case listHint
        /// What a neighborhood's small medal, its row in Your Blocks and its
        /// badge do (#297 DS9).
        case neighborhoodHint
        /// What the map's medal does for several, all neighborhoods' (#297
        /// DS9 as amended).
        case neighborhoodsHint

        var copy: CopyString {
            switch self {
            case .mainLanes: CopyString(kind: .body, text: "Counted by main lanes.")
            case .allOf: CopyString(kind: .label, text: "All of")
            case .freeway: CopyString(kind: .label, text: "Freeway")
            case .onFoot: CopyString(kind: .label, text: "On Foot")
            case .ofBlocks: CopyString(kind: .label, text: "Of Blocks")
            case .blocks: CopyString(kind: .label, text: "Blocks")
            case .miles: CopyString(kind: .label, text: "Miles")
            case .ofItsBlocks: CopyString(kind: .label, text: "Of Its Blocks")
            case .finished: CopyString(kind: .label, text: "Finished")
            case .rowHint: CopyString(kind: .body, text: "Opens the medal.")
            case .milestoneHint: CopyString(kind: .body, text: "Shows the milestone.")
            case .listHint: CopyString(kind: .body, text: "Opens Milestones.")
            case .neighborhoodHint: CopyString(kind: .body, text: "Shows the neighborhood.")
            case .neighborhoodsHint: CopyString(kind: .body, text: "Opens Neighborhoods.")
            }
        }
    }

    /// A milestone's name on the map, the celebration and the picture
    /// (DS13): "Ten percent of Manhattan.", "All of the 405.", "1,000 blocks
    /// in New York City.", "First block in Queens.". It says what was
    /// reached and never "just" (DS8). A neighborhood's is its event's
    /// sentence everywhere (#297 DS8), a body: the city's own names run to
    /// nine words.
    static func milestoneName(_ milestone: Milestone, in region: Region?) -> CopyString {
        let place = region.map { inSentence(milestonePlace(milestone.subject, in: $0)) } ?? ""
        let text: String
        switch milestone.goal {
        case .percent(let tier): text = "\(capitalized(spelledOut(tier))) percent of \(place)."
        case .blocks(let tier): text = "\(groupedCount(tier)) blocks in \(place)."
        case .miles(let tier): text = "\(groupedCount(tier)) miles in \(place)."
        case .freeway, .firstCounted, .firstWalked, .firstDriven, .firstFreeway:
            text = milestoneEvent(milestone, in: region).text
        case .neighborhoodPercent, .neighborhoodFinished:
            return milestoneEvent(milestone, in: region)
        }
        return CopyString(kind: .title, text: text)
    }

    /// The line under the name: "930 of 9,300 blocks." for a share, with the
    /// counts of now; `nil` when they are not known, or have dropped under
    /// the tier since (DS8), and for a milestone whose name says it all.
    /// Beside an earlier day's date (`isLater`) it says the count is now's:
    /// "2,325 of 9,300 blocks now."
    static func milestoneDetail(
        _ milestone: Milestone, measures: MilestoneMeasures?, isLater: Bool = false
    ) -> CopyString? {
        switch milestone.goal {
        case .percent, .neighborhoodPercent, .neighborhoodFinished:
            guard let tier = milestone.goal.sharePercent,
                  let share = measures?.share(of: milestone.subject), share.reaches(percent: tier) else { return nil }
            let blocks = share.total == 1 ? "block" : "blocks"
            let counts = "\(groupedCount(share.count)) of \(groupedCount(share.total)) \(blocks)"
            return CopyString(kind: .body, text: isLater ? "\(counts) now." : "\(counts).")
        case .freeway:
            return MilestoneMoment.mainLanes.copy
        case .blocks, .miles, .firstCounted, .firstWalked, .firstDriven, .firstFreeway:
            return nil
        }
    }

    /// Several new ones under one label: "Three new milestones."
    static func milestonesNew(_ count: Int) -> CopyString {
        CopyString(kind: .title, text: "\(cardCount(count)) new \(count == 1 ? "milestone" : "milestones").")
    }

    /// The one label for what was earned before Milestones first ran:
    /// "Twelve milestones so far."
    static func milestonesSoFar(_ count: Int) -> CopyString {
        CopyString(kind: .title, text: "\(cardCount(count)) \(count == 1 ? "milestone" : "milestones") so far.")
    }

    /// Words up to ninety-nine, digits from there.
    private static func cardCount(_ count: Int) -> String {
        count < 100 ? capitalized(spelledOut(count)) : groupedCount(count)
    }

    static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}
