import Foundation

// Your Walks (#170 PR 1): the history comes from `BlockMatchingActor`, read
// after every pass while the sheet is open; nothing here fetches from
// SwiftData on the main actor (spec AC 8).
extension StreetsWalkedViewModel {
    /// Your Walks opened: the street data loads even with no history (as
    /// for Your Blocks), and the refresh that follows reads the history.
    /// A previous result stays up meanwhile (DS8.2).
    func yourWalksDidOpen() {
        isYourWalksOpen = true
        holdRegion(.yourWalks) // its day, recap and share stay put (#249 DS4.4)
        scheduleRefresh(evenWithoutHistory: true)
    }

    func yourWalksDidClose() {
        isYourWalksOpen = false
        releaseRegion(.yourWalks)
    }

    /// Reads the history after any queued pass: the active region's, and
    /// every other loaded region's for the calendar (#249 design DS2), each
    /// kept under its own region id (eng A4). Publishes a region only when
    /// its `version` moved (eng A3), so a pass that changed no day writes no
    /// state. A read that a Clear History overtook is dropped: the Clear
    /// reads again itself.
    func loadWalksHistory() async {
        let start = recapReadStart() // the month-end card's freshness (#221)
        let generation = matcher.generation
        let shown = region.id
        let outcomes = await matcher.histories(showing: shown)
        // The driving days (#251 DS3.4): the calendar's only, read while it
        // can show them, never by Rewind or the month-end card alone.
        let drives = isYourWalksOpen ? await matcher.drivenHistories(showing: shown) : [:]
        guard matcher.generation == generation else { return }
        for (id, outcome) in outcomes {
            guard case .ready(let history) = outcome else { continue }
            if history.version != regionHistories[id]?.version || regionHistories[id] == nil {
                regionHistories[id] = history
            }
        }
        for (id, history) in drives where history.version != regionDrivenHistories[id]?.version
            || regionDrivenHistories[id] == nil {
            regionDrivenHistories[id] = history
        }
        switch outcomes[shown] {
        case .ready:
            walksHistoryFailed = false
            rewindHistoryRead() // a new version or walk day rebuilds Rewind (#220)
            recapHistoryLanded(readStart: start) // the month-end card's month (#221 PR 3)
        case .failed:
            walksHistoryFailed = true
        case .unavailable, nil:
            break
        }
    }

    /// One day's runs in the region it was walked, for its map (eng A5).
    func walkDayRuns(_ day: WalkedDayKey, in region: Region) async -> [WalkedRun] {
        await matcher.dayRuns(day, regionID: region.id)
    }

    /// One day's driven runs in `region` (#251 DS3.4); none without driving.
    func driveDayRuns(_ day: WalkedDayKey, in region: Region) async -> [WalkedRun] {
        guard region.hasDriving else { return [] }
        return await matcher.drivenDayRuns(day, regionID: region.id)
    }

    /// Whether `day` has a block walked or, where the region drives, driven
    /// in `region`: the calendar opens it (#251 DS3.4).
    func dayHasBlocks(_ day: WalkedDayKey, in region: Region) -> Bool {
        regionHistories[region.id]?.summary(for: day)?.isWalked == true
            || regionDrivenHistories[region.id]?.summary(for: day)?.isWalked == true
    }

    /// The regions `day` was walked or driven in, in the order walked (#249
    /// design DS2): the calendar's day opens one section per region.
    func walkDayRegions(_ day: WalkedDayKey) async -> [Region] {
        let walked = matcher.catalog.regions.filter { dayHasBlocks(day, in: $0) }
        guard walked.count > 1 else { return walked }
        let order = await matcher.walkOrder(of: walked.map(\.id), on: day)
        return order.compactMap { matcher.catalog.region(id: $0) }
    }

    /// The calendar's history (#249 design DS2): every region's days on one
    /// list; the active region's alone when it is the only one read.
    var calendarHistory: WalkedHistory? {
        let read = matcher.catalog.regions.compactMap { regionHistories[$0.id] }
        return WalkedHistory.calendar(merging: read)
    }

    /// The calendar's driving days (#251 DS3.4), every driving region's on
    /// one list; `nil` with none read.
    var calendarDrivenHistory: WalkedHistory? {
        let read = matcher.catalog.regions.compactMap { regionDrivenHistories[$0.id] }
        return WalkedHistory.calendar(merging: read)
    }

    /// The walked days whose dot takes a region's own colour (#251 DS1).
    var calendarDayPalettes: [WalkedDayKey: RegionPalette] {
        Self.dayPalettes(histories: regionHistories, catalog: matcher.catalog)
    }

    /// A day walked in New York City keeps the cyan (no entry), whatever
    /// else was walked that day. Otherwise the day takes the palette of the
    /// region walked that is latest in the catalog's order: a day walked in
    /// both Los Angeles County and the Bay Area (#252) takes the Bay Area's
    /// iron. One dot holds one colour; such a day needs a flight or a
    /// six-hour drive, and its day map still draws each walk in its own
    /// region's colour, so the catalog order is an acceptable tiebreak.
    nonisolated static func dayPalettes(
        histories: [Int: WalkedHistory], catalog: RegionCatalog
    ) -> [WalkedDayKey: RegionPalette] {
        var palettes: [WalkedDayKey: RegionPalette] = [:]
        var newYorkDays = Set<WalkedDayKey>()
        for region in catalog.regions {
            for day in histories[region.id]?.walkedDays ?? [] {
                if region.palette == .newYork {
                    newYorkDays.insert(day.day)
                } else {
                    palettes[day.day] = region.palette
                }
            }
        }
        for day in newYorkDays { palettes[day] = nil }
        return palettes
    }

    /// The Progress chart's data (PR 2, DS6), from the history already read,
    /// with Your Blocks' citywide count as the headline once a count has
    /// run; `nil` before the first history read.
    func walkProgress(now: Date = AppClock.now()) -> WalkProgress? {
        guard let walksHistory else { return nil }
        let citywide = hasCounted ? areaProgress.reduce(0) { $0 + $1.walked } : nil
        return WalkProgress(
            history: walksHistory, citywideWalked: citywide, today: WalkedDayKey(date: now, in: region.timeZone)
        )
    }

    /// What the Your Walks sheet shows (DS2, DS8.2): one calendar for every
    /// region, today in the active region's zone (#249 A13).
    func yourWalks(now: Date = AppClock.now()) -> YourWalksContent {
        var content = YourWalksContent(
            countState: countState,
            hasHistory: hasHistory,
            history: calendarHistory,
            historyFailed: walksHistoryFailed,
            isRecording: recordingState == .recording,
            pausedProblem: recordingState.pausedProblem,
            now: now,
            layout: YourWalksContent.layoutCalendar(in: region.timeZone),
            drivenHistory: calendarDrivenHistory,
            dayPalettes: calendarDayPalettes
        )
        content.voice = region.voice
        return content
    }
}
