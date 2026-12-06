import Foundation

// MARK: - The Bay Area voice (#252 eng E3, design DS2)

nonisolated extension AppCopy.SoCal {
    /// The Bay Area's text for each Southern California string (#252 eng
    /// E3): the Bay Area's own words where design DS2 chose them, else Los
    /// Angeles's. Exhaustive with no `default`, so a string added to
    /// `SoCal` must say here what the Bay Area reads. The region's name
    /// ("The Bay") is the catalog's, and freeways are `freewayName(_:in:)`.
    var bayArea: CopyString {
        switch self {
        // DS2: the more local empty state.
        case .zeroBody: CopyString(kind: .body, text: "Walk or drive somewhere. Hella blocks to go.")
        // DS2: "Your Streets" and "Walks and Drives" as in Los Angeles.
        case .featureTitle, .calendarTitle, .showCalendar: copy
        case .offStreet, .drivesNeedMotion, .yourBlocksFooter: copy
        // DS2.1: "Each direction counts." stays (east-west freeways).
        case .freewaysHeader, .freewaysFooter: copy
        case .walksOnly, .blocksWalked, .introHeadline, .introBody: copy
        case .exportConfirmTitle, .exportConfirmBody: copy
        case .importHeading, .importOwnHistory, .importFooter: copy
        case .clearHistoryConfirmTitle, .clearHistoryConfirmTitleEveryRegion, .clearHistoryConfirmBody: copy
        case .needsAlwaysBody, .calendarFooter, .estimates, .storeUnavailable: copy
        case .streetMapUnavailable, .countFailed, .historyFailed, .findingDays, .dayMapLabel: copy
        case .calendarMenuHint, .exportMenuHint, .importMenuHint: copy
        case .importAddAction, .importSaving, .importSavingAnnouncement, .importDone: copy
        case .importNothingNew, .importNoWalks, .importSaveFailure: copy
        }
    }

    /// The text in a region's voice, for a screen that shows a string only
    /// where the region drives (Your Blocks' driving lines, the walks-only
    /// labels): Los Angeles's text, or the Bay Area's table. New York City
    /// never shows these; it reads Los Angeles's, as today.
    func copy(in voice: RegionVoice) -> CopyString {
        switch voice {
        case .newYork, .southernCalifornia: copy
        case .bayArea: bayArea
        }
    }
}
