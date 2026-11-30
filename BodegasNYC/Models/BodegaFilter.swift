import Foundation

/// What the browse surfaces (the map's pins and the Filters sheet's search
/// results) narrow their already-fetched
/// bodegas down to: any combination of the seven data points, plus a
/// free-text name/address search. Applied entirely client-side against the
/// in-memory set each view model already holds — deliberately not pushed
/// into `BodegaService`'s queries, so `.nearby`'s radius refetches and the
/// `currentFetchGeneration` guards stay exactly as they are.
///
/// Lives alongside `BrowseMode` for the same reason it does: one concept
/// shared by both view models, owned by `BrowseView` so the two never
/// disagree.
nonisolated struct BodegaFilter: Equatable, Sendable {
    /// One of `Bodega`'s seven yes/no data points. `allCases` order is the
    /// display order on every surface: the Filters sheet, the Add/Edit
    /// form, the detail screen and onboarding page 2.
    nonisolated enum Amenity: String, CaseIterable, Identifiable, Sendable {
        case hasCat
        case servesHotFood
        case sellsCigarettes
        case sellsBeer
        case sellsLotto
        /// Last: the five original points keep their order, and ATM, the
        /// first service point, follows them (#141).
        case hasAtm
        /// After ATM, the second service point (#194).
        case hasBathroom

        var id: Self { self }

        /// The one source of each amenity's short label (#141 design DS6):
        /// onboarding page 2, the detail data points, the Add/Edit form and,
        /// through `label`, the Filters sheet all read it.
        var caption: AppCopy {
            switch self {
            case .hasCat: .onboardingCatLabel
            case .servesHotFood: .onboardingHotFoodLabel
            case .sellsCigarettes: .onboardingNicotineLabel
            case .sellsBeer: .onboardingBeerLabel
            case .sellsLotto: .onboardingLottoLabel
            case .hasAtm: .onboardingAtmLabel
            case .hasBathroom: .onboardingBathroomLabel
            }
        }

        /// What the Filters sheet shows. The section is titled "Must Have",
        /// so the verb ("Has", "Sells") would only repeat it.
        var label: String { caption.copy.text }

        /// What VoiceOver reads for the same toggle: the section title is
        /// not spoken with each row, so the verb carries the meaning there.
        var accessibilityLabel: String {
            switch self {
            case .hasCat: "Has a Cat"
            case .servesHotFood: "Serves Hot Food"
            case .sellsCigarettes: "Sells Nicotine"
            case .sellsBeer: "Sells Beer"
            case .sellsLotto: "Sells Lotto"
            case .hasAtm: "Has an ATM"
            case .hasBathroom: "Has a Bathroom"
            }
        }

        var systemImage: String {
            switch self {
            case .hasCat: "cat"
            case .servesHotFood: "flame"
            case .sellsCigarettes: "cross"
            case .sellsBeer: "mug"
            case .sellsLotto: "ticket"
            case .hasAtm: "banknote"
            case .hasBathroom: "toilet"
            }
        }

        func isSatisfied(by bodega: Bodega) -> Bool {
            switch self {
            case .hasCat: bodega.hasCat
            case .servesHotFood: bodega.servesHotFood
            case .sellsCigarettes: bodega.sellsCigarettes
            case .sellsBeer: bodega.sellsBeer
            case .sellsLotto: bodega.sellsLotto
            case .hasAtm: bodega.hasAtm
            case .hasBathroom: bodega.hasBathroom
            }
        }
    }

    /// AND semantics: a bodega must satisfy *every* amenity in here.
    var requiredAmenities: Set<Amenity> = []
    /// Raw text as typed, bound directly to the Filters sheet's search field
    /// (#213), so it must not be trimmed on write (the user couldn't type a space between words).
    /// Matching and `activeCount` use `trimmedSearchText` instead.
    var searchText: String = ""

    static let none = BodegaFilter()

    var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isActive: Bool { activeCount > 0 }

    /// Each required amenity counts as one, plus one for a non-blank search:
    /// what the toolbar filter button badges. Search counts because the
    /// search field lives in the Filters sheet, so once the sheet is closed
    /// the badge is the only signal that a search is still narrowing pins.
    var activeCount: Int {
        requiredAmenities.count + (trimmedSearchText.isEmpty ? 0 : 1)
    }

    /// What the Filters sheet's no-matches Clear Filters action applies
    /// (design DD6): drops every amenity toggle but keeps the search text, so
    /// clearing filters never also throws away what the user typed (the
    /// search field is right there). The map card uses
    /// `clearingForMapCard(in:)` instead.
    func clearingAmenities() -> BodegaFilter {
        var copy = self
        copy.requiredAmenities = []
        return copy
    }

    /// What the map's search-miss card's Clear Search and a Filters sheet
    /// result row apply (#213): drops the search text and keeps every Must
    /// Have switch.
    func clearingSearch() -> BodegaFilter {
        var copy = self
        copy.searchText = ""
        return copy
    }

    /// What the map's no-matches card's Clear Filters applies (#57),
    /// decided by outcome against the loaded `bodegas`: DD6's
    /// `clearingAmenities()` when that brings back at least one pin, and
    /// otherwise `.none`. The map has no search field of its own, so a search that
    /// on its own matches nothing would leave the card stuck after an
    /// amenities-only clear; one tap must always bring pins back.
    func clearingForMapCard(in bodegas: [Bodega]) -> BodegaFilter {
        let amenitiesCleared = clearingAmenities()
        return bodegas.contains(where: amenitiesCleared.matches) ? amenitiesCleared : .none
    }

    func requires(_ amenity: Amenity) -> Bool {
        requiredAmenities.contains(amenity)
    }

    mutating func setRequired(_ amenity: Amenity, _ isRequired: Bool) {
        if isRequired {
            requiredAmenities.insert(amenity)
        } else {
            requiredAmenities.remove(amenity)
        }
    }

    /// True when `bodega` has every required amenity and — if there's a
    /// non-blank search — its name or address contains that text.
    /// `localizedStandardContains` is case- and diacritic-insensitive, so
    /// "cafe" finds "Café" and "deli" finds "DELI".
    func matches(_ bodega: Bodega) -> Bool {
        guard requiredAmenities.allSatisfy({ $0.isSatisfied(by: bodega) }) else { return false }
        let query = trimmedSearchText
        guard !query.isEmpty else { return true }
        if bodega.name.localizedStandardContains(query) { return true }
        return bodega.address?.localizedStandardContains(query) ?? false
    }
}
