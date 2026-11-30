import Foundation
import Observation

/// The Filters sheet's search results (#213 eng R1): a flat, unclustered
/// fetch of every bodega, decoupled from `BodegaMapViewModel`, which after
/// Locate Me holds only the bodegas near the camera (`.nearby`). Searching
/// this fetch finds a bodega anywhere in the city whatever the map holds.
///
/// One request through `BodegaService.fetchAll()`, which pages past
/// PostgREST's 1,000-row `max_rows` (#100). Local additions and edits are
/// merged in (`bodegaWasAdded`, `bodegaWasUpdated`), buffered while the
/// first fetch is in flight. Rows are the fetch narrowed by the whole filter
/// (search text and Must Have, so rows and pins agree), nearest first from a
/// fix when there is one and in fetch order (newest first, local additions
/// in front) otherwise (`ordered(_:from:)`).
@MainActor
@Observable
final class BodegaSearchViewModel {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    /// What the Filters sheet's Results section shows (#213 design review,
    /// "States of the Results section").
    enum Results: Equatable {
        /// The trimmed search text is empty: no Results section.
        case hidden
        /// Nothing has loaded yet; the sheet waits 0.5 s before a spinner.
        case loading
        /// At least one match, in display order.
        case rows([Bodega])
        /// Nothing matches a search with no Must Have switch on.
        case searchMiss(query: String)
        /// Nothing matches the search together with Must Have.
        case filterMiss
        /// The fetch failed; the sheet offers Retry.
        case failed
    }

    private(set) var loadState: LoadState = .idle
    /// The full, unfiltered fetch result, with local changes merged in.
    private(set) var bodegas: [Bodega] = []
    /// Pushed in from `BrowseView`, which owns the shared filter state.
    /// Changing it never refetches.
    var filter: BodegaFilter = .none

    /// The Results section's state for `filter`, ordered from `fix`.
    func results(from fix: UserFix?) -> Results {
        let query = filter.trimmedSearchText
        guard !query.isEmpty else { return .hidden }
        switch loadState {
        case .idle, .loading:
            return .loading
        case .failed:
            return .failed
        case .loaded:
            let matches = bodegas.filter(filter.matches)
            if !matches.isEmpty { return .rows(Self.ordered(matches, from: fix)) }
            return filter.requiredAmenities.isEmpty ? .searchMiss(query: query) : .filterMiss
        }
    }

    /// Whether `filter` may match a row somewhere in the city, for the map's
    /// search-miss card (#213 design review, "Map cards"): only a loaded
    /// fetch with no match says no, so the miss card shows only when the
    /// result rows are known to be empty. Before the fetch has succeeded
    /// (idle, loading or failed) the matches are unknown, so this says yes
    /// and no miss card shows.
    var mayHaveMatches: Bool {
        guard loadState == .loaded else { return true }
        return bodegas.contains(where: filter.matches)
    }

    /// A result row was tapped (#213 design DS5): the filter with its search
    /// text cleared (Must Have switches stay as they were) and the event the
    /// map gets once the sheet has closed, the one Show on Map sends (fly to
    /// the pin and spotlight it).
    nonisolated static func choosing(
        _ bodega: Bodega,
        from filter: BodegaFilter
    ) -> (filter: BodegaFilter, event: PinToDetailMotion.Event) {
        (filter.clearingSearch(), .showOnMap(bodega))
    }

    /// `bodegas` nearest first from `fix`: by straight-line distance, then
    /// `createdAt` descending, then `id`, each distance computed once
    /// (`sorted` is not stable, so the key carries the whole tie-break).
    /// Without a fix, the array unchanged: the fetch order with local
    /// additions in front (eng F1 of #81).
    nonisolated static func ordered(_ bodegas: [Bodega], from fix: UserFix?) -> [Bodega] {
        guard let fix else { return bodegas }
        return bodegas
            .map { (bodega: $0, meters: $0.coordinate.distance(to: fix.coordinate)) }
            .sorted { lhs, rhs in
                if lhs.meters != rhs.meters { return lhs.meters < rhs.meters }
                if lhs.bodega.createdAt != rhs.bodega.createdAt { return lhs.bodega.createdAt > rhs.bodega.createdAt }
                return lhs.bodega.id.uuidString < rhs.bodega.id.uuidString
            }
            .map(\.bodega)
    }

    private let bodegaService: BodegaService
    private let telemetry: Telemetry
    private var fetchTask: Task<Void, Never>?
    /// Guards against a stale fetch's result overwriting a newer one, same
    /// rationale as `BodegaMapViewModel.currentFetchGeneration`.
    private var currentFetchGeneration = 0
    /// Whether any fetch has succeeded yet. Until one has, local changes
    /// are buffered in `pendingLocalChanges` rather than superseding the
    /// in-flight fetch; see `isFirstFetchInFlight`.
    private var hasLoadedOnce = false
    private var pendingLocalChanges = PendingBodegaChanges()

    init(bodegaService: BodegaService, telemetry: Telemetry = Telemetry(sinks: [])) {
        self.bodegaService = bodegaService
        self.telemetry = telemetry
    }

    /// Safe to call on every view appearance: a no-op once `loadState` has
    /// moved past `.idle`.
    func loadInitialIfNeeded() {
        guard loadState == .idle else { return }
        refetch()
    }

    /// The Results section's Retry: re-runs the initial load by moving
    /// `.failed` back to `.idle`. A no-op in any other state, so a stray tap
    /// can't restart a load in progress or throw away loaded rows.
    func retry() {
        guard case .failed = loadState else { return }
        loadState = .idle
        loadInitialIfNeeded()
    }

    /// Optimistically reflects a just-inserted bodega without a full
    /// refetch, mirroring `BodegaMapViewModel.bodegaWasAdded`. Once data has
    /// loaded, this bumps `currentFetchGeneration` so an already-in-flight
    /// refetch can't land afterward and silently overwrite this prepend.
    /// During the *first* fetch it instead buffers the row and lets that
    /// fetch land, merging the row into its result (issue #35).
    func bodegaWasAdded(_ bodega: Bodega) {
        if isFirstFetchInFlight {
            pendingLocalChanges.recordAdded(bodega)
        } else {
            supersedeInFlightFetch()
        }
        // Idempotent (eng review R6 of #25): a fetch that already brought
        // this row back keeps one copy, updated in place.
        if let index = bodegas.firstIndex(where: { $0.id == bodega.id }) {
            bodegas[index] = bodega
        } else {
            bodegas.insert(bodega, at: 0)
        }
    }

    /// Reflects an Edit Bodega save without a full refetch: replaces the
    /// bodega with the same id in place. A no-op if it isn't loaded, except
    /// during the first fetch, when the edit is buffered so it wins over
    /// that fetch's (possibly pre-edit) copy of the row.
    func bodegaWasUpdated(_ bodega: Bodega) {
        let index = bodegas.firstIndex(where: { $0.id == bodega.id })
        if isFirstFetchInFlight {
            pendingLocalChanges.recordUpdated(bodega)
        } else {
            guard index != nil else { return }
            supersedeInFlightFetch()
        }
        if let index {
            bodegas[index] = bodega
        }
    }

    /// True while the fetch in flight would be the first dataset this view
    /// model holds, so there's nothing valid to fall back on if it were
    /// dropped.
    private var isFirstFetchInFlight: Bool {
        loadState == .loading && !hasLoadedOnce
    }

    /// Same as `BodegaMapViewModel.supersedeInFlightFetch()`: drops any
    /// in-flight fetch and moves `.loading` to `.loaded`, so the spinner
    /// can't be stranded by a fetch whose result is now ignored.
    private func supersedeInFlightFetch() {
        currentFetchGeneration += 1
        if loadState == .loading {
            loadState = .loaded
        }
    }

    private func refetch() {
        fetchTask?.cancel()
        currentFetchGeneration += 1
        let generation = currentFetchGeneration
        loadState = .loading
        // This fetch starts after every change buffered so far, so its
        // result already reflects them.
        pendingLocalChanges = PendingBodegaChanges()

        fetchTask = Task { [bodegaService] in
            do {
                let fetched = try await bodegaService.fetchAll()
                guard generation == currentFetchGeneration else { return }
                bodegas = pendingLocalChanges.applied(to: fetched)
                pendingLocalChanges = PendingBodegaChanges()
                hasLoadedOnce = true
                loadState = .loaded
            } catch {
                telemetry.record(error, context: "search.fetch")
                guard generation == currentFetchGeneration else { return }
                pendingLocalChanges = PendingBodegaChanges()
                loadState = .failed(error.localizedDescription)
            }
        }
    }

#if DEBUG
    /// Test-only determinism hook, mirroring `BodegaMapViewModel`'s.
    func waitForPendingFetchForTesting() async {
        await fetchTask?.value
    }
#endif
}
