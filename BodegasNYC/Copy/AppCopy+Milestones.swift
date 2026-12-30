import Foundation

// MARK: - Milestones (#280 PR 2, design DS1, DS8, DS13)

nonisolated extension AppCopy {
    /// The Milestones record's strings, the same in every region (DS1).
    /// Nested like `YourBlocks`: one case per string, an exhaustive `copy`,
    /// and `allCases` in `AppCopyVoiceTests`.
    nonisolated enum Milestones: CaseIterable, Hashable, Sendable {
        /// Your Blocks' section header and the trophy case's title (#323 DS9).
        case title
        /// Opens the trophy case.
        case seeAll
        /// The trophy case's last panel.
        case firstsHeader
        /// Its subheads inside a region's panel (#323 DS10).
        case placesHeader, distanceHeader, freewaysHeader
        case firstWalked, firstDriven, firstFreeway
        /// A distance row's name under its region's header.
        case blocksWalked, milesWalked
        /// A finished freeway's state.
        case earned
        /// A freeway's one tier on its own screen (#323 PR 2), with direction
        /// data and without, and the ways under it.
        case eachWay, mainLanes, north, east, south, west

        var copy: CopyString {
            switch self {
            case .title: CopyString(kind: .label, text: "Milestones")
            case .seeAll: CopyString(kind: .label, text: "See All")
            case .firstsHeader: CopyString(kind: .label, text: "Firsts")
            case .placesHeader: CopyString(kind: .label, text: "Places")
            case .distanceHeader: CopyString(kind: .label, text: "Distance")
            case .freewaysHeader: CopyString(kind: .label, text: "Freeways")
            case .firstWalked: CopyString(kind: .body, text: "First block walked.")
            case .firstDriven: CopyString(kind: .body, text: "First block driven.")
            case .firstFreeway: CopyString(kind: .body, text: "First freeway block driven.")
            case .blocksWalked: CopyString(kind: .value, text: "Blocks walked")
            case .milesWalked: CopyString(kind: .value, text: "Miles walked")
            case .earned: CopyString(kind: .value, text: "Earned")
            case .eachWay: CopyString(kind: .value, text: "Each way")
            case .mainLanes: CopyString(kind: .value, text: "Main lanes")
            case .north: CopyString(kind: .value, text: "North")
            case .east: CopyString(kind: .value, text: "East")
            case .south: CopyString(kind: .value, text: "South")
            case .west: CopyString(kind: .value, text: "West")
            }
        }
    }

    /// One short value of a `MilestoneLine`, with what VoiceOver hears for it.
    nonisolated struct MilestoneLinePart: Sendable, Equatable {
        let shown: CopyString
        let spoken: String
    }

    /// A line of a milestone row's data.
    nonisolated struct MilestoneLine: Sendable, Equatable {
        let parts: [MilestoneLinePart]

        /// "3.2% now · 5% next".
        var text: String { parts.map(\.shown.text).joined(separator: walksSeparator) }
        /// "3.2 percent now, 5 percent next".
        var spoken: String { parts.map(\.spoken).joined(separator: ", ") }
    }

    /// A milestone as the event it was, true even if the count has dropped
    /// since (DS8): "Reached ten percent of Manhattan.", "Walked 500 blocks
    /// in New York City.", "All of the 405.", "First block in Queens.".
    /// `region` is the milestone's; `nil` only for the firsts of none.
    static func milestoneEvent(_ milestone: Milestone, in region: Region?) -> CopyString {
        let place = region.map { inSentence(milestonePlace(milestone.subject, in: $0)) } ?? ""
        let text: String
        switch milestone.goal {
        case .percent(let tier): text = "Reached \(spelledOut(tier)) percent of \(place)."
        case .blocks(let tier): text = "Walked \(groupedCount(tier)) blocks in \(place)."
        case .miles(let tier): text = "Walked \(groupedCount(tier)) miles in \(place)."
        case .freeway: text = "All of \(place)."
        case .firstCounted: text = "First block in \(place)."
        case .firstWalked: return Milestones.firstWalked.copy
        case .firstDriven: return Milestones.firstDriven.copy
        case .firstFreeway: return Milestones.firstFreeway.copy
        case .neighborhoodPercent, .neighborhoodFinished: text = "\(neighborhoodVerb(milestone.goal)) \(place)."
        }
        return CopyString(kind: .body, text: text)
    }

    /// How a neighborhood's sentence starts (#297 DS8): "Walked half of".
    private static func neighborhoodVerb(_ goal: MilestoneGoal) -> String {
        guard case .neighborhoodPercent(let tier) = goal else { return "Finished" }
        return switch tier {
        case 25: "Walked a quarter of"
        case 50: "Walked half of"
        case 75: "Walked three quarters of"
        default: "Walked \(spelledOut(tier)) percent of"
        }
    }

    /// A row's name under its region's: "Manhattan", "Blocks walked", "the
    /// 405". With `namesPlace`, for Your Blocks' section, which has no
    /// region headers: "Blocks walked in New York City".
    static func milestoneLadderTitle(_ ladder: MilestoneLadder, in region: Region, namesPlace: Bool) -> String {
        switch ladder {
        case .place(let subject): return milestonePlace(subject, in: region)
        case .freeway(_, let route): return freewayName(route, in: region.voice)
        case .first(let milestone): return milestoneEvent(milestone, in: region).text
        case .distance:
            let name = switch region.distanceStyle {
            case .blocks: Milestones.blocksWalked.copy.text
            case .miles: Milestones.milesWalked.copy.text
            }
            return namesPlace ? "\(name) in \(inSentence(region.placeName))" : name
        }
    }

    /// Nothing earned (DS13): "Nothing yet. One percent of Manhattan is 93
    /// blocks." `nil` when `step` is not a place's percent.
    static func milestonesEmptyLine(_ step: MilestoneStep, catalog: RegionCatalog) -> CopyString? {
        guard case .percent(let tier) = step.milestone.goal,
              let region = step.milestone.subject.regionID.flatMap({ catalog.region(id: $0) }) else { return nil }
        let share = spelledOut(tier)
        let place = inSentence(milestonePlace(step.milestone.subject, in: region))
        let blocks = step.target == 1 ? "1 block" : "\(groupedCount(step.target)) blocks"
        return CopyString(
            kind: .body,
            text: "Nothing yet. \(share.prefix(1).uppercased())\(share.dropFirst()) percent of \(place) is \(blocks)."
        )
    }

    // MARK: The number now and the next tier

    /// "3.2% now · 5% next"; "100% now" with no tier left.
    static func milestoneShare(_ percent: AreaProgress.Percent, next: MilestoneGoal?) -> MilestoneLine {
        var parts = [part("\(percentText(percent)) now", spoken: "\(spokenPercent(percent)) now")]
        if let tier = next?.sharePercent { parts.append(part("\(tier)% next", spoken: "\(tier) percent next")) }
        return MilestoneLine(parts: parts)
    }

    /// "412 blocks now · 500 next", "12 miles now · 50 next".
    static func milestoneDistance(
        _ measures: MilestoneMeasures, style: DistanceStyle, next: MilestoneGoal?
    ) -> MilestoneLine {
        var parts = [part("\(distanceWalked(measures, style: style).text) now")]
        switch next {
        case .blocks(let tier), .miles(let tier): parts.append(part("\(groupedCount(tier)) next"))
        default: break
        }
        return MilestoneLine(parts: parts)
    }

    /// Under a distance badge (#323 DS6): "733 blocks", "112 miles".
    static func distanceWalked(_ measures: MilestoneMeasures, style: DistanceStyle) -> CopyString {
        let text = switch style {
        case .blocks: measures.walkedBlocks == 1 ? "1 block" : "\(groupedCount(measures.walkedBlocks)) blocks"
        case .miles: milesWalked(measures.walkedMillimeters)
        }
        return CopyString(kind: .value, text: text)
    }

    /// "48% of main lanes · 95% each way next"; "95% next" for a freeway with
    /// no direction data, which still leaves its side roadways out (#280 D6:
    /// the Bay's 80). Once earned, "Earned · 97% of main lanes".
    static func milestoneFreeway(
        _ percent: AreaProgress.Percent, hasDirections: Bool, isEarned: Bool
    ) -> MilestoneLine {
        let now = mainLanes(percent)
        if isEarned { return MilestoneLine(parts: [part(Milestones.earned.copy.text, spoken: "earned"), now]) }
        return MilestoneLine(parts: [now, freewayGoal(hasDirections ? "each way next" : "next")])
    }

    /// The sheet's "—" while the first count runs (DS9).
    static let milestoneCounting = MilestoneLine(parts: [part(countingPlaceholder, spoken: countingSpoken)])

    /// "Dec 3, 2026"; month and year only when no day could be derived
    /// (DS8), "December 2026".
    static func milestoneDate(_ day: WalkedDayKey, isDayKnown: Bool) -> MilestoneLine {
        guard isDayKnown else { return MilestoneLine(parts: [part(walkMonthTitle(day).text)]) }
        return MilestoneLine(parts: [
            part(walkDayTitle(day).text, spoken: sharedWalkSpokenDates(first: day, last: day))
        ])
    }

    /// A row's one VoiceOver element (DS11): "Manhattan, 3 of 7 tiers, 12
    /// percent now, 25 percent next, December 3, 2026.".
    static func milestoneRowLabel(title: String, tiers: [Bool], numbers: String?, date: String?) -> CopyString {
        let name = spokenPlaces(title.hasSuffix(".") ? String(title.dropLast()) : title)
        let earned = tiers.isEmpty ? nil : "\(tiers.count(where: \.self)) of \(tiers.count) tiers"
        return CopyString(
            kind: .body, text: [name, earned, numbers, date].compactMap(\.self).joined(separator: ", ") + "."
        )
    }

    /// The loading row's: "Milestones, counting.".
    static var milestonesCountingLabel: CopyString {
        CopyString(kind: .body, text: "\(Milestones.title.copy.text), \(countingSpoken).")
    }

    /// A row's name under its badge (#323): "The 405", "First block walked".
    static func trophyName(_ title: String) -> String {
        capitalized(title.hasSuffix(".") ? String(title.dropLast()) : title)
    }

    // MARK: A milestone's own screen (#323 PR 2)

    /// Under a place's name: "5.1% · 480 of 9,300 blocks".
    static func milestonePlaceNow(_ share: MilestoneMeasures.Share) -> MilestoneLine {
        let percent = AreaProgress.percent(walked: share.count, total: share.total)
        let blocks = share.total == 1 ? "block" : "blocks"
        return MilestoneLine(parts: [
            part(percentText(percent), spoken: spokenPercent(percent)),
            part("\(groupedCount(share.count)) of \(groupedCount(share.total)) \(blocks)")
        ])
    }

    /// Under a distance's: "733 blocks", or "112.4 miles" with the tenth its
    /// cell leaves out, so the miles left add up.
    static func milestoneDistanceNow(_ measures: MilestoneMeasures, style: DistanceStyle) -> MilestoneLine {
        guard style == .miles else { return MilestoneLine(parts: [part(distanceWalked(measures, style: style).text)]) }
        let tenths = milesInTenths(measures.walkedMillimeters)
        let isUnder = measures.walkedMillimeters > 0 && tenths == 0
        return MilestoneLine(parts: [part(isUnder ? "Under 0.1 miles" : miles(tenths: tenths))])
    }

    /// Under a freeway's: "48% of main lanes".
    static func milestoneFreewayNow(_ share: MilestoneMeasures.Share) -> MilestoneLine {
        MilestoneLine(parts: [mainLanes(AreaProgress.percent(walked: share.count, total: share.total))])
    }

    /// A tier's row: "5%", "1,000 blocks", "10 miles", "Each way", or "Main
    /// lanes" for a freeway not known to have direction data, which is judged
    /// on both ways together.
    static func milestoneTier(_ goal: MilestoneGoal, hasDirections: Bool = false) -> MilestoneLine {
        switch goal {
        case .percent(let tier): MilestoneLine(parts: [part("\(tier)%", spoken: "\(tier) percent")])
        case .blocks(let tier): MilestoneLine(parts: [part("\(groupedCount(tier)) blocks")])
        case .miles(let tier): MilestoneLine(parts: [part("\(groupedCount(tier)) miles")])
        case .freeway:
            MilestoneLine(parts: [part((hasDirections ? Milestones.eachWay : .mainLanes).copy.text)])
        // Their ladders have no such screen.
        case .firstCounted, .firstWalked, .firstDriven, .firstFreeway: MilestoneLine(parts: [])
        case .neighborhoodPercent, .neighborhoodFinished: MilestoneLine(parts: [part(neighborhoodTier(goal).text)])
        }
    }

    /// What the next tier still asks for: "46 more blocks", "137.6 more
    /// miles", a freeway's "95% each way", or its row's "95% next" with no
    /// direction data. `nil` for one already reached, which waits for the pass
    /// that records it.
    static func milestoneLeft(to milestone: Milestone, _ measures: MilestoneMeasures) -> MilestoneLine? {
        func blocks(_ left: Int) -> MilestoneLine? {
            left > 0 ? MilestoneLine(parts: [part(moreBlocks(left).text)]) : nil
        }
        switch milestone.goal {
        case .percent(let tier):
            let share = measures.share(of: milestone.subject)
            return blocks(share.target(percent: tier) - share.count)
        case .blocks(let tier):
            return blocks(tier - measures.walkedBlocks)
        case .miles(let tier):
            let left = tier * 10 - milesInTenths(measures.walkedMillimeters)
            return left > 0 ? MilestoneLine(parts: [part(miles(tenths: left, "more "))]) : nil
        case .freeway:
            return MilestoneLine(parts: [freewayGoal(measures.hasDirections(milestone.subject) ? "each way" : "next")])
        case .firstCounted, .firstWalked, .firstDriven, .firstFreeway, .neighborhoodPercent, .neighborhoodFinished:
            return nil
        }
    }

    /// One way of a freeway: "North 62%".
    static func freewayDirection(_ way: CompassDirection, _ share: MilestoneMeasures.Share) -> MilestoneLine {
        let name = switch way {
        case .north: Milestones.north
        case .east: Milestones.east
        case .south: Milestones.south
        case .west: Milestones.west
        }
        let percent = AreaProgress.percent(walked: share.count, total: share.total)
        return MilestoneLine(parts: [part(
            "\(name.copy.text) \(percentText(percent))", spoken: "\(name.copy.text) \(spokenPercent(percent))"
        )])
    }

    /// A tier's row to VoiceOver: "5 percent, October 30, 2026.", "10 percent,
    /// 46 more blocks.", "25 percent, not yet.", "Each way, 95 percent each
    /// way, North 62 percent, South 34 percent.".
    static func milestoneTierLabel(
        _ title: MilestoneLine, trailing: MilestoneLine?, directions: [MilestoneLine]
    ) -> CopyString {
        let parts = [title.spoken, trailing?.spoken ?? "not yet"] + directions.map(\.spoken)
        return CopyString(kind: .body, text: parts.joined(separator: ", ") + ".")
    }

    // MARK: Pieces

    /// "95% each way", "95% next".
    private static func freewayGoal(_ rest: String) -> MilestoneLinePart {
        let tier = MilestoneTiers.freewayPercent
        return part("\(tier)% \(rest)", spoken: "\(tier) percent \(rest)")
    }

    private static func mainLanes(_ percent: AreaProgress.Percent) -> MilestoneLinePart {
        part("\(percentText(percent)) of main lanes", spoken: "\(spokenPercent(percent)) of main lanes")
    }

    /// Rounded down.
    private static func milesInTenths(_ millimeters: Int) -> Int {
        millimeters * 10 / MilestoneTiers.millimetersPerMile
    }

    /// "1 mile", "12 miles", "112.4 miles"; with `more`, "1 more mile".
    private static func miles(tenths: Int, _ more: String = "") -> String {
        if tenths == 10 { return "1 \(more)mile" }
        let whole = groupedCount(tenths / 10)
        return tenths % 10 == 0 ? "\(whole) \(more)miles" : "\(whole).\(tenths % 10) \(more)miles"
    }

    private static func part(_ text: String, spoken: String? = nil) -> MilestoneLinePart {
        MilestoneLinePart(shown: CopyString(kind: .value, text: text), spoken: spoken ?? text)
    }

    static func milestonePlace(_ subject: MilestoneSubject, in region: Region) -> String {
        switch subject {
        case .anywhere, .region: region.placeName
        case .area(_, let code): region.area(code: code)?.name ?? region.placeName
        case .route(_, let id), .routeDirection(_, let id, _): freewayName(id, in: region.voice)
        // Never the code on screen: one with no name is not shown (#297 E4).
        case .neighborhood(_, let code): region.neighborhoods?.neighborhood(code: code)?.name ?? code
        }
    }

    /// `text` as VoiceOver hears it: the dots of a neighborhood of several
    /// places ("SoHo · Little Italy") are pauses.
    static func spokenPlaces(_ text: String) -> String {
        text.replacingOccurrences(of: walksSeparator, with: ", ")
    }

    /// `text` for a title of several lines: a dot between places ends a line
    /// and never starts one.
    static func wrappingPlaces(_ text: String) -> String {
        text.replacingOccurrences(of: walksSeparator, with: "\u{00A0}\u{00B7} ")
    }

    /// A row's name inside a sentence: "the Bronx", "the Bay".
    static func inSentence(_ place: String) -> String {
        if place == YourBlocks.bronx.copy.text { return "the \(place)" }
        return place.hasPrefix("The ") ? "the \(place.dropFirst(4))" : place
    }

    /// Rounded down, so a tier is never shown before it is reached: "9.9
    /// miles", "12 miles", "Under 0.1 miles".
    private static func milesWalked(_ millimeters: Int) -> String {
        let tenths = milesInTenths(millimeters)
        if millimeters > 0, tenths == 0 { return "Under 0.1 miles" }
        return miles(tenths: tenths >= 100 ? tenths / 10 * 10 : tenths)
    }

    /// "five", "twenty-five", "one hundred".
    static func spelledOut(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .spellOut
        formatter.locale = Locale(identifier: "en_US")
        return formatter.string(from: number as NSNumber) ?? String(number)
    }
}
