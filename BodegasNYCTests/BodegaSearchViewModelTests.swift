//
//  BodegaSearchViewModelTests.swift
//  BodegasNYCTests
//
//  The Filters sheet's search source (#213 eng R1; the List's view model
//  before it). Same pattern as BodegaMapViewModelTests: real BodegaService +
//  MockURLProtocol, nested under NetworkingTests since it touches the
//  shared stub queue.
//

import Foundation
import MapKit
import Testing

@testable import BodegasNYC

extension NetworkingTests {

@Suite
@MainActor
struct BodegaSearchViewModelTests {
    private static func bodegaJSON(id: UUID = UUID(), name: String, hasCat: Bool = false) -> String {
        """
        {
          "id": "\(id.uuidString)",
          "created_by": "3fa85f64-5717-4562-b3fc-2c963f66afa6",
          "name": "\(name)",
          "latitude": 40.7291,
          "longitude": -73.9965,
          "address": null,
          "has_cat": \(hasCat),
          "serves_hot_food": false,
          "sells_cigarettes": false,
          "sells_beer": false,
          "sells_lotto": false,
          "has_atm": false,
          "has_bathroom": false,
          "hours": null,
          "is_hidden": false,
          "created_at": "2026-07-21T18:30:00.123456+00:00",
          "updated_at": "2026-07-22T00:15:59.000042+00:00"
        }
        """
    }

    private func makeViewModel() -> BodegaSearchViewModel {
        BodegaSearchViewModel(bodegaService: BodegaService(postgrest: makeTestPostgrestClient()))
    }

    /// The rows `results(from:)` shows, or nil for any other state.
    private static func rows(_ results: BodegaSearchViewModel.Results) -> [String]? {
        if case .rows(let bodegas) = results { bodegas.map(\.name) } else { nil }
    }

    @Test func loadInitialIfNeededFetchesAllBodegas() async throws {
        MockURLProtocol.reset()
        let capturedRequest = Captured<URLRequest?>(nil)
        MockURLProtocol.stub(body: Data("[\(Self.bodegaJSON(name: "El Sol"))]".utf8)) { request in
            capturedRequest.set(request)
        }
        let viewModel = makeViewModel()

        viewModel.loadInitialIfNeeded()
        #expect(viewModel.loadState == .loading)
        await viewModel.waitForPendingFetchForTesting()

        #expect(viewModel.loadState == .loaded)
        let request = try #require(capturedRequest.get())
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/rest/v1/bodegas")
        #expect(viewModel.bodegas.count == 1)
    }

    @Test func loadInitialIfNeededIsANoOpOnceAlreadyLoading() async throws {
        MockURLProtocol.reset()
        MockURLProtocol.stub(body: Data("[\(Self.bodegaJSON(name: "El Sol"))]".utf8))
        let viewModel = makeViewModel()

        viewModel.loadInitialIfNeeded()
        viewModel.loadInitialIfNeeded()
        await viewModel.waitForPendingFetchForTesting()

        #expect(viewModel.loadState == .loaded)
    }

    @Test func bodegaWasAddedPrependsAndIsVisibleImmediately() async throws {
        MockURLProtocol.reset()
        MockURLProtocol.stub(body: Data("[\(Self.bodegaJSON(name: "El Sol"))]".utf8))
        let viewModel = makeViewModel()
        viewModel.loadInitialIfNeeded()
        await viewModel.waitForPendingFetchForTesting()
        #expect(viewModel.bodegas.map(\.name) == ["El Sol"])

        let added = try makeTestBodega(name: "Nueva Bodega", latitude: 40.80, longitude: -73.90)
        viewModel.bodegaWasAdded(added)

        #expect(viewModel.bodegas.map(\.name) == ["Nueva Bodega", "El Sol"])
    }

    /// Eng review R6 (#25): the add flow inserts immediately, so the row
    /// may already be here from a fetch that landed first. One row,
    /// updated in place, not a prepended duplicate. (The other order, an
    /// insert followed by a fetch holding the row, is
    /// `bodegaWasAddedDuringTheInitialFetchAppearsOnceWhenTheFetchAlsoReturnsIt`.)
    @Test func aFetchContainingTheRowThenTheInsertKeepsOneRow() async throws {
        MockURLProtocol.reset()
        let addedID = UUID()
        let body = "[\(Self.bodegaJSON(id: addedID, name: "Server Copy")),\(Self.bodegaJSON(name: "El Sol"))]"
        MockURLProtocol.stub(body: Data(body.utf8))
        let viewModel = makeViewModel()
        viewModel.loadInitialIfNeeded()
        await viewModel.waitForPendingFetchForTesting()

        viewModel.bodegaWasAdded(try makeTestBodega(id: addedID, name: "Nueva Bodega"))
        viewModel.bodegaWasAdded(try makeTestBodega(id: addedID, name: "Nueva Bodega"))

        #expect(viewModel.bodegas.map(\.name) == ["Nueva Bodega", "El Sol"])
    }

    @Test func aFailedRequestDrivesLoadStateToFailed() async throws {
        MockURLProtocol.reset()
        MockURLProtocol.stub(statusCode: 500, body: Data("{\"message\":\"boom\"}".utf8))
        let viewModel = makeViewModel()

        viewModel.loadInitialIfNeeded()
        await viewModel.waitForPendingFetchForTesting()

        guard case .failed = viewModel.loadState else {
            Issue.record("expected .failed, got \(viewModel.loadState)")
            return
        }
    }

    /// protects: the load-failed state's Retry actually reloads.
    /// fails_when: retry leaves `.failed` in place or never fetches again.
    /// no_claim: the button wiring in `BodegaSearchResultsSection`.
    @Test func retryAfterAFailedLoadRefetchesAndLoadsTheRows() async throws {
        MockURLProtocol.reset()
        MockURLProtocol.stub(statusCode: 500, body: Data("{\"message\":\"boom\"}".utf8))
        let body = "[\(Self.bodegaJSON(name: "El Sol")),\(Self.bodegaJSON(name: "La Luna"))]"
        MockURLProtocol.stub(body: Data(body.utf8))
        let viewModel = makeViewModel()
        viewModel.loadInitialIfNeeded()
        await viewModel.waitForPendingFetchForTesting()
        guard case .failed = viewModel.loadState else {
            Issue.record("expected .failed, got \(viewModel.loadState)")
            return
        }

        viewModel.retry()
        #expect(viewModel.loadState == .loading)
        await viewModel.waitForPendingFetchForTesting()

        #expect(viewModel.loadState == .loaded)
        #expect(viewModel.bodegas.map(\.name) == ["El Sol", "La Luna"])
    }

    @Test func retryIsANoOpOnceLoaded() async throws {
        MockURLProtocol.reset()
        let requestCount = Captured(0)
        MockURLProtocol.stub(body: Data("[\(Self.bodegaJSON(name: "El Sol"))]".utf8)) { _ in
            requestCount.set(requestCount.get() + 1)
        }
        let viewModel = makeViewModel()
        viewModel.loadInitialIfNeeded()
        await viewModel.waitForPendingFetchForTesting()

        viewModel.retry()
        await viewModel.waitForPendingFetchForTesting()

        #expect(viewModel.loadState == .loaded)
        #expect(requestCount.get() == 1)
    }

    /// protects=result rows honour the whole filter (search text and Must Have) and a filter change never
    /// refetches (#213 design review: rows and pins agree); fails_when=rows ignore a switch, or typing refetches;
    /// no_claim=the map's pins (BodegaMapViewModelTests).
    @Test func settingAFilterNarrowsTheResultsWithoutRefetching() async throws {
        MockURLProtocol.reset()
        let requestCount = Captured(0)
        let body = "[\(Self.bodegaJSON(name: "Cat Deli", hasCat: true)),\(Self.bodegaJSON(name: "Plain Deli"))]"
        MockURLProtocol.stub(body: Data(body.utf8)) { _ in
            requestCount.set(requestCount.get() + 1)
        }
        let viewModel = makeViewModel()
        viewModel.loadInitialIfNeeded()
        await viewModel.waitForPendingFetchForTesting()

        viewModel.filter = BodegaFilter(searchText: "deli")
        #expect(Self.rows(viewModel.results(from: nil)) == ["Cat Deli", "Plain Deli"])

        viewModel.filter = BodegaFilter(requiredAmenities: [.hasCat], searchText: "deli")
        #expect(Self.rows(viewModel.results(from: nil)) == ["Cat Deli"])
        // The unfiltered set is untouched.
        #expect(viewModel.bodegas.count == 2)

        viewModel.filter = BodegaFilter(searchText: "plain")
        #expect(Self.rows(viewModel.results(from: nil)) == ["Plain Deli"])

        viewModel.filter = BodegaFilter(requiredAmenities: [.hasCat], searchText: "plain")
        #expect(viewModel.results(from: nil) == .filterMiss)

        await viewModel.waitForPendingFetchForTesting()
        #expect(viewModel.loadState == .loaded)
        #expect(requestCount.get() == 1)
    }

    @Test func bodegaWasUpdatedReplacesByIDInPlaceAndRespectsTheFilter() async throws {
        MockURLProtocol.reset()
        let requestCount = Captured(0)
        let body = "[\(Self.bodegaJSON(name: "Cat Deli", hasCat: true)),\(Self.bodegaJSON(name: "Plain Deli"))]"
        MockURLProtocol.stub(body: Data(body.utf8)) { _ in
            requestCount.set(requestCount.get() + 1)
        }
        let viewModel = makeViewModel()
        viewModel.loadInitialIfNeeded()
        await viewModel.waitForPendingFetchForTesting()
        viewModel.filter = BodegaFilter(requiredAmenities: [.hasCat], searchText: "deli")
        #expect(Self.rows(viewModel.results(from: nil)) == ["Cat Deli"])
        var edited = try #require(viewModel.bodegas.last)
        edited.name = "Plain Deli (now with cat)"
        edited.hasCat = true

        viewModel.bodegaWasUpdated(edited)
        await viewModel.waitForPendingFetchForTesting()

        #expect(viewModel.bodegas.map(\.name) == ["Cat Deli", "Plain Deli (now with cat)"])
        #expect(Self.rows(viewModel.results(from: nil))?.count == 2)
        #expect(requestCount.get() == 1)
    }

    /// Regression for issue #35 (and, before it, a QA finding that the same
    /// scenario stranded `loadState` at `.loading`): adding a bodega while
    /// the initial fetch is in flight used to drop that fetch, leaving the
    /// list holding only the added bodega. The fetch now lands and the
    /// added row is merged in front of its result. The test is
    /// `@MainActor`, so the fetch's Task can't start before the synchronous
    /// `bodegaWasAdded` call right after `loadInitialIfNeeded`.
    @Test func bodegaWasAddedDuringTheInitialFetchIsMergedIntoItsResult() async throws {
        MockURLProtocol.reset()
        MockURLProtocol.stub(body: Data("[\(Self.bodegaJSON(name: "El Sol"))]".utf8))
        let viewModel = makeViewModel()

        viewModel.loadInitialIfNeeded()
        #expect(viewModel.loadState == .loading)
        viewModel.bodegaWasAdded(try makeTestBodega(name: "Nueva Bodega"))
        await viewModel.waitForPendingFetchForTesting()

        #expect(viewModel.loadState == .loaded)
        #expect(viewModel.bodegas.map(\.name) == ["Nueva Bodega", "El Sol"])
    }

    /// The fetch can race the insert and already contain the added row:
    /// it must appear once, at the front, with the locally held data.
    @Test func bodegaWasAddedDuringTheInitialFetchAppearsOnceWhenTheFetchAlsoReturnsIt() async throws {
        MockURLProtocol.reset()
        let addedID = UUID()
        let body = "[\(Self.bodegaJSON(name: "El Sol")),\(Self.bodegaJSON(id: addedID, name: "Server Copy"))]"
        MockURLProtocol.stub(body: Data(body.utf8))
        let viewModel = makeViewModel()

        viewModel.loadInitialIfNeeded()
        viewModel.bodegaWasAdded(try makeTestBodega(id: addedID, name: "Nueva Bodega"))
        await viewModel.waitForPendingFetchForTesting()

        #expect(viewModel.bodegas.map(\.name) == ["Nueva Bodega", "El Sol"])
        #expect(viewModel.bodegas.filter { $0.id == addedID }.count == 1)
    }

    @Test func bodegaWasUpdatedDuringTheInitialFetchWinsOverTheFetchedCopy() async throws {
        MockURLProtocol.reset()
        let editedID = UUID()
        let body = "[\(Self.bodegaJSON(name: "El Sol")),\(Self.bodegaJSON(id: editedID, name: "Plain Deli"))]"
        MockURLProtocol.stub(body: Data(body.utf8))
        let viewModel = makeViewModel()

        viewModel.loadInitialIfNeeded()
        viewModel.bodegaWasUpdated(try makeTestBodega(id: editedID, name: "Renamed Deli", hasCat: true))
        await viewModel.waitForPendingFetchForTesting()

        #expect(viewModel.loadState == .loaded)
        #expect(viewModel.bodegas.map(\.name) == ["El Sol", "Renamed Deli"])
        #expect(viewModel.bodegas.last?.hasCat == true)
    }

    /// An add followed by an edit of that same bodega, both during the
    /// initial fetch, keeps one row at the front with the edited data.
    @Test func bodegaAddedThenUpdatedDuringTheInitialFetchKeepsTheEditAtTheFront() async throws {
        MockURLProtocol.reset()
        MockURLProtocol.stub(body: Data("[\(Self.bodegaJSON(name: "El Sol"))]".utf8))
        let viewModel = makeViewModel()
        let addedID = UUID()

        viewModel.loadInitialIfNeeded()
        viewModel.bodegaWasAdded(try makeTestBodega(id: addedID, name: "Nueva Bodega"))
        viewModel.bodegaWasUpdated(try makeTestBodega(id: addedID, name: "Nueva Bodega (edited)"))
        await viewModel.waitForPendingFetchForTesting()

        #expect(viewModel.bodegas.map(\.name) == ["Nueva Bodega (edited)", "El Sol"])
    }

    /// The first fetch failing after an add: `loadState` must settle on
    /// `.failed` (not stay `.loading`), and the optimistic row stays held.
    /// Only Retry refetches once past `.idle`.
    @Test func bodegaWasAddedDuringAFailingInitialFetchSettlesOnFailed() async throws {
        MockURLProtocol.reset()
        MockURLProtocol.stub(statusCode: 500, body: Data("{\"message\":\"boom\"}".utf8))
        let viewModel = makeViewModel()

        viewModel.loadInitialIfNeeded()
        viewModel.bodegaWasAdded(try makeTestBodega(name: "Nueva Bodega"))
        #expect(viewModel.loadState == .loading)
        await viewModel.waitForPendingFetchForTesting()

        guard case .failed = viewModel.loadState else {
            Issue.record("expected .failed, got \(viewModel.loadState)")
            return
        }
        #expect(viewModel.bodegas.map(\.name) == ["Nueva Bodega"])
        // Still a no-op: `.failed` is past `.idle`, so nothing restarts a
        // fetch that could leave the state at `.loading`.
        viewModel.loadInitialIfNeeded()
        await viewModel.waitForPendingFetchForTesting()
        guard case .failed = viewModel.loadState else {
            Issue.record("expected .failed, got \(viewModel.loadState)")
            return
        }
    }

    @Test func bodegaWasUpdatedIgnoresABodegaThatIsNotLoaded() async throws {
        MockURLProtocol.reset()
        MockURLProtocol.stub(body: Data("[\(Self.bodegaJSON(name: "El Sol"))]".utf8))
        let viewModel = makeViewModel()
        viewModel.loadInitialIfNeeded()
        await viewModel.waitForPendingFetchForTesting()

        viewModel.bodegaWasUpdated(try makeTestBodega(name: "Elsewhere"))

        #expect(viewModel.bodegas.map(\.name) == ["El Sol"])
    }

    // MARK: Order (#81, kept for search by #213 eng R1)

    /// The fix every ordering test measures from (Washington Square).
    private static let here = Coordinate(latitude: 40.7291, longitude: -73.9965)
    private static let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

    private static func fix(latitude: Double = 40.7291) -> UserFix {
        UserFix(
            coordinate: Coordinate(latitude: latitude, longitude: -73.9965),
            horizontalAccuracy: 10,
            timestamp: referenceDate
        )
    }

    /// A bodega `metersNorth` of `here` (about 111 km per degree), created
    /// `createdMinutesAgo` before the reference date.
    private static func bodega(
        _ name: String,
        metersNorth: Double,
        createdMinutesAgo: Double,
        id: UUID = UUID(),
        hasCat: Bool = false
    ) throws -> Bodega {
        var bodega = try makeTestBodega(
            id: id,
            name: name,
            latitude: here.latitude + metersNorth / 111_000,
            longitude: here.longitude,
            hasCat: hasCat
        )
        bodega.createdAt = referenceDate.addingTimeInterval(-createdMinutesAgo * 60)
        return bodega
    }

    /// A loaded view model holding `bodegas` in this fetch order: an empty
    /// fetch lands, then each local add prepends, so they are added back to
    /// front.
    private func makeLoadedViewModel(_ bodegas: [Bodega]) async -> BodegaSearchViewModel {
        MockURLProtocol.reset()
        MockURLProtocol.stub(body: Data("[]".utf8))
        let viewModel = makeViewModel()
        viewModel.loadInitialIfNeeded()
        await viewModel.waitForPendingFetchForTesting()
        for bodega in bodegas.reversed() { viewModel.bodegaWasAdded(bodega) }
        return viewModel
    }

    /// protects: nearest first sorts by straight-line metres, equal metres
    /// newest first, then equal metres and `createdAt` by id (spec D2).
    /// fails_when: the sort ignores distance, breaks a metre tie oldest
    /// first, or leaves a full tie to `sorted`'s unstable order.
    /// no_claim: the rows' rendering; fixtures are `makeTestBodega` rows at
    /// known offsets, no mocks.
    @Test func orderedSortsByMetresThenNewestThenID() throws {
        let lowID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let highID = try #require(UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000001"))
        let far = try Self.bodega("Far", metersNorth: 900, createdMinutesAgo: 1)
        let nearOld = try Self.bodega("Near old", metersNorth: 100, createdMinutesAgo: 60)
        let nearNew = try Self.bodega("Near new", metersNorth: 100, createdMinutesAgo: 30)
        let tieHigh = try Self.bodega("Tie high", metersNorth: 300, createdMinutesAgo: 10, id: highID)
        let tieLow = try Self.bodega("Tie low", metersNorth: 300, createdMinutesAgo: 10, id: lowID)
        let fetched = [far, tieHigh, nearOld, tieLow, nearNew]

        let ordered = BodegaSearchViewModel.ordered(fetched, from: Self.fix())

        #expect(ordered.map(\.name) == ["Near new", "Near old", "Tie low", "Tie high", "Far"])
    }

    /// protects: without a fix the rows keep the fetch order (newest first,
    /// local additions in front), with no client-side sort (eng F1).
    /// fails_when: a nil fix sorts.
    /// no_claim: none beyond protects.
    @Test func withoutAFixTheFetchOrderIsKept() throws {
        // Deliberately not in createdAt order: insertion order is the contract.
        let fetched = [
            try Self.bodega("A", metersNorth: 900, createdMinutesAgo: 50),
            try Self.bodega("B", metersNorth: 100, createdMinutesAgo: 5),
            try Self.bodega("C", metersNorth: 500, createdMinutesAgo: 20)
        ]
        #expect(BodegaSearchViewModel.ordered(fetched, from: nil).map(\.name) == ["A", "B", "C"])
    }

    /// protects=result rows come from the fetch of every bodega (`/rest/v1/bodegas`, never the nearby RPC) and
    /// show only while the trimmed text is not empty (#213 eng R1, DS4); fails_when=rows come from another
    /// request, or an empty or blank search shows a Results section; no_claim=the sheet's rendering (UI test).
    @Test func resultsComeFromTheFetchOfEveryBodegaAndHideForBlankText() async throws {
        MockURLProtocol.reset()
        let capturedRequest = Captured<URLRequest?>(nil)
        let body = "[\(Self.bodegaJSON(name: "El Sol")),\(Self.bodegaJSON(name: "La Luna"))]"
        MockURLProtocol.stub(body: Data(body.utf8)) { capturedRequest.set($0) }
        let viewModel = makeViewModel()
        viewModel.loadInitialIfNeeded()
        await viewModel.waitForPendingFetchForTesting()

        #expect(try #require(capturedRequest.get()).url?.path == "/rest/v1/bodegas")
        #expect(viewModel.results(from: nil) == .hidden)
        viewModel.filter = BodegaFilter(searchText: "   ")
        #expect(viewModel.results(from: nil) == .hidden)
        viewModel.filter = BodegaFilter(searchText: " sol ")
        #expect(Self.rows(viewModel.results(from: nil)) == ["El Sol"])
    }

    /// protects=rows are nearest first from a fix and in fetch order (newest first) without one, ordering only the
    /// matches (#213 eng R1); fails_when=a fix is ignored, a missing fix sorts, or a non-match is listed;
    /// no_claim=which fix `BrowseView` passes (live QA), distance rendering (BodegaRowTests).
    @Test func resultsAreNearestFirstWithAFixAndFetchOrderWithout() async throws {
        let viewModel = await makeLoadedViewModel([
            try Self.bodega("Far Deli", metersNorth: 900, createdMinutesAgo: 1),
            try Self.bodega("Mid Grocery", metersNorth: 400, createdMinutesAgo: 2),
            try Self.bodega("Near Deli", metersNorth: 100, createdMinutesAgo: 3)
        ])
        viewModel.filter = BodegaFilter(searchText: "deli")

        #expect(Self.rows(viewModel.results(from: Self.fix())) == ["Near Deli", "Far Deli"])
        #expect(Self.rows(viewModel.results(from: nil)) == ["Far Deli", "Near Deli"])

        viewModel.bodegaWasAdded(try Self.bodega("New Deli", metersNorth: 500, createdMinutesAgo: 0))
        #expect(Self.rows(viewModel.results(from: Self.fix())) == ["Near Deli", "New Deli", "Far Deli"])
        #expect(Self.rows(viewModel.results(from: nil)) == ["New Deli", "Far Deli", "Near Deli"])
    }

    /// protects=each Results state (#213 design review table): loading before the fetch lands, the search-only
    /// miss with the trimmed query, the miss with Must Have on, and failed; fails_when=a state is mislabelled, a
    /// Must Have miss reads as a search miss, or a failure reads as a miss; no_claim=the 0.5 s spinner delay and
    /// the rendering (UI test, live QA).
    @Test func resultsStatesFollowTheLoadAndTheFilter() async throws {
        MockURLProtocol.reset()
        MockURLProtocol.stub(statusCode: 500, body: Data("{\"message\":\"boom\"}".utf8))
        MockURLProtocol.stub(body: Data("[\(Self.bodegaJSON(name: "El Sol"))]".utf8))
        let viewModel = makeViewModel()
        viewModel.filter = BodegaFilter(searchText: " zaragoza ")
        viewModel.loadInitialIfNeeded()
        #expect(viewModel.results(from: nil) == .loading)
        await viewModel.waitForPendingFetchForTesting()
        #expect(viewModel.results(from: nil) == .failed)

        viewModel.retry()
        await viewModel.waitForPendingFetchForTesting()
        #expect(viewModel.results(from: nil) == .searchMiss(query: "zaragoza"))

        viewModel.filter = BodegaFilter(requiredAmenities: [.hasCat], searchText: "zaragoza")
        #expect(viewModel.results(from: nil) == .filterMiss)
    }

    /// protects=a bodega far from the camera is found by search after Locate Me put the map in `.nearby`, whose
    /// fetch holds only the bodegas around the camera (#213 eng finding 1); fails_when=search reads the map's
    /// loaded rows, so the far bodega has no row; no_claim=the map's own pins and cards (MapBottomCardTests).
    @Test func aFarBodegaIsFoundAfterTheMapIsInNearbyMode() async throws {
        MockURLProtocol.reset()
        let near = Self.bodegaJSON(name: "Corner Deli")
        let far = """
        {"id": "\(UUID().uuidString)", "created_by": "3fa85f64-5717-4562-b3fc-2c963f66afa6",
         "name": "Zaragoza Deli", "latitude": 40.5795, "longitude": -74.1502, "address": null,
         "has_cat": false, "serves_hot_food": false, "sells_cigarettes": false, "sells_beer": false,
         "sells_lotto": false, "has_atm": false, "has_bathroom": false, "hours": null, "is_hidden": false,
         "created_at": "2026-07-21T18:30:00.123456+00:00", "updated_at": "2026-07-22T00:15:59.000042+00:00"}
        """
        let service = BodegaService(postgrest: makeTestPostgrestClient())
        let map = BodegaMapViewModel(bodegaService: service)
        let search = BodegaSearchViewModel(bodegaService: service)
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 40.7291, longitude: -73.9965),
            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        )

        // The nearby RPC answers with the corner bodega only.
        MockURLProtocol.stub(body: Data("[\(near)]".utf8))
        map.browseModeDidChange(.nearby, currentRegion: region)
        await map.waitForPendingFetchForTesting()
        MockURLProtocol.stub(body: Data("[\(near),\(far)]".utf8))
        search.loadInitialIfNeeded()
        await search.waitForPendingFetchForTesting()

        let filter = BodegaFilter(searchText: "zaragoza")
        map.filter = filter
        search.filter = filter
        #expect(map.browseMode == .nearby)
        #expect(map.isFilteredEmpty, "the map's nearby rows do not hold the far bodega")
        #expect(Self.rows(search.results(from: nil)) == ["Zaragoza Deli"])
        #expect(search.mayHaveMatches)
    }

    /// protects=no search-miss card while the search fetch has not succeeded: the map card's input says no only
    /// when a loaded fetch has no match, and yes (matches unknown) while idle, loading or failed (#213 design
    /// review, "Map cards"); fails_when=a failed or in-flight search fetch is treated as zero matches, or a loaded
    /// miss says yes; no_claim=the card selection itself (MapBottomCardTests).
    @Test func mayHaveMatchesIsFalseOnlyForALoadedMiss() async throws {
        MockURLProtocol.reset()
        MockURLProtocol.stub(statusCode: 500, body: Data("{\"message\":\"boom\"}".utf8))
        MockURLProtocol.stub(body: Data("[\(Self.bodegaJSON(name: "El Sol"))]".utf8))
        let viewModel = makeViewModel()
        viewModel.filter = BodegaFilter(searchText: "luna")
        #expect(viewModel.mayHaveMatches, "idle")
        viewModel.loadInitialIfNeeded()
        #expect(viewModel.mayHaveMatches, "loading")
        await viewModel.waitForPendingFetchForTesting()
        guard case .failed = viewModel.loadState else {
            Issue.record("expected .failed, got \(viewModel.loadState)")
            return
        }
        #expect(viewModel.mayHaveMatches, "failed: matches unknown")
        #expect(MapBottomCard.bodegaEmptyState(
            browseMode: .nearby, isLoadedEmpty: false, isFilteredEmpty: true, isBlockZoom: false,
            filter: viewModel.filter, searchMayHaveMatches: viewModel.mayHaveMatches
        ) == nil, "a failed search fetch produced the search-miss card")

        viewModel.retry()
        #expect(viewModel.mayHaveMatches, "loading again")
        await viewModel.waitForPendingFetchForTesting()
        #expect(!viewModel.mayHaveMatches, "a loaded miss")
        viewModel.filter = BodegaFilter(searchText: "sol")
        #expect(viewModel.mayHaveMatches, "a loaded match")
    }

    /// protects=a result row tap clears the search text, keeps every Must Have switch, and sends the map Show on
    /// Map's event for that bodega, which flies to and spotlights its pin (#213 DS5); fails_when=the text stays,
    /// a switch is dropped, or the event is anything but `.showOnMap(bodega)`; no_claim=that `BrowseView` sends it
    /// after the sheet closes (UI test), the flight itself (BrowseMotionTests).
    @Test func choosingARowClearsTheTextKeepsMustHaveAndShowsItOnTheMap() throws {
        let bodega = try makeTestBodega(name: "Zaragoza Deli")
        let filter = BodegaFilter(requiredAmenities: [.hasCat, .hasAtm], searchText: "zaragoza")

        let choice = BodegaSearchViewModel.choosing(bodega, from: filter)

        #expect(choice.filter == BodegaFilter(requiredAmenities: [.hasCat, .hasAtm]))
        #expect(choice.event == .showOnMap(bodega))
        let (phase, effects) = PinToDetailMotion.reduce(.idle, choice.event)
        #expect(phase == .spotlit(bodega))
        #expect(effects == [.moveCamera(bodega)])
    }
}

}
