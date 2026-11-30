//
//  BodegaMapViewModelRetryTests.swift
//  BodegasNYCTests
//
//  The map's load-failed card input and its Retry (#213 eng R3). Same
//  pattern as BodegaMapViewModelTests: real BodegaService + MockURLProtocol,
//  nested under NetworkingTests since it touches the shared stub queue.
//

import Foundation
import MapKit
import Testing

@testable import BodegasNYC

extension NetworkingTests {

@Suite
@MainActor
struct BodegaMapViewModelRetryTests {
    private static let region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 40.7291, longitude: -73.9965),
        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
    )

    private static let rowJSON = """
    [{"id": "\(UUID().uuidString)", "created_by": "3fa85f64-5717-4562-b3fc-2c963f66afa6",
      "name": "El Sol", "latitude": 40.7291, "longitude": -73.9965, "address": null,
      "has_cat": false, "serves_hot_food": false, "sells_cigarettes": false, "sells_beer": false,
      "sells_lotto": false, "has_atm": false, "has_bathroom": false, "hours": null, "is_hidden": false,
      "created_at": "2026-07-21T18:30:00.123456+00:00", "updated_at": "2026-07-22T00:15:59.000042+00:00"}]
    """

    private static let failure = Data("{\"message\":\"boom\"}".utf8)

    private func makeViewModel() -> BodegaMapViewModel {
        BodegaMapViewModel(bodegaService: BodegaService(postgrest: makeTestPostgrestClient()))
    }

    /// protects=a failed first fetch selects the load-failed card, and Retry refetches every bodega and clears
    /// it with the pins back (#213 eng R3, failure modes "First fetch fails"); fails_when=the failure shows no
    /// card, Retry does not refetch, or the card stays after a good Retry; no_claim=the card's rendering and the
    /// button wiring (UI test).
    @Test func aFailedLoadSelectsTheLoadFailedCardAndRetryLoadsThePins() async throws {
        MockURLProtocol.reset()
        let paths = Captured<[String]>([])
        let record: @Sendable (URLRequest) -> Void = { paths.set(paths.get() + [$0.url?.path ?? ""]) }
        MockURLProtocol.stub(statusCode: 500, body: Self.failure, onRequest: record)
        MockURLProtocol.stub(body: Data(Self.rowJSON.utf8), onRequest: record)
        let viewModel = makeViewModel()

        viewModel.loadInitialIfNeeded(region: Self.region)
        await viewModel.waitForPendingFetchForTesting()
        #expect(viewModel.isLoadFailed)
        #expect(cardState(viewModel) == .loadFailed)

        viewModel.retry()
        #expect(viewModel.loadState == .loading)
        await viewModel.waitForPendingFetchForTesting()

        #expect(!viewModel.isLoadFailed)
        #expect(cardState(viewModel) == nil)
        #expect(viewModel.displayItems.count == 1)
        #expect(paths.get() == ["/rest/v1/bodegas", "/rest/v1/bodegas"])
    }

    /// protects=Retry refetches in the mode the map is in, so a failed `.nearby` pan retries the nearby RPC, and
    /// a Retry once loaded is a no-op (#213 eng R3); fails_when=Retry falls back to another mode, or restarts a
    /// load that did not fail; no_claim=the camera region the RPC is centred on (BodegaMapViewModelTests).
    @Test func retryKeepsTheModeAndIsANoOpOnceLoaded() async throws {
        MockURLProtocol.reset()
        let paths = Captured<[String]>([])
        let record: @Sendable (URLRequest) -> Void = { paths.set(paths.get() + [$0.url?.path ?? ""]) }
        MockURLProtocol.stub(statusCode: 500, body: Self.failure, onRequest: record)
        MockURLProtocol.stub(body: Data(Self.rowJSON.utf8), onRequest: record)
        let viewModel = makeViewModel()

        viewModel.browseModeDidChange(.nearby, currentRegion: Self.region)
        await viewModel.waitForPendingFetchForTesting()
        #expect(viewModel.isLoadFailed)
        viewModel.retry()
        await viewModel.waitForPendingFetchForTesting()
        #expect(viewModel.loadState == .loaded)

        viewModel.retry()
        await viewModel.waitForPendingFetchForTesting()
        #expect(paths.get() == ["/rest/v1/rpc/nearby_bodegas", "/rest/v1/rpc/nearby_bodegas"])
    }

    private func cardState(_ viewModel: BodegaMapViewModel) -> MapBottomCard.EmptyState? {
        MapBottomCard.bodegaEmptyState(
            browseMode: viewModel.browseMode,
            isLoadedEmpty: viewModel.isLoadedEmpty,
            isFilteredEmpty: viewModel.isFilteredEmpty,
            isBlockZoom: false,
            isLoadFailed: viewModel.isLoadFailed
        )
    }
}

}
