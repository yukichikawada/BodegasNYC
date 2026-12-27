#if DEBUG
import MapKit
import SwiftUI

// Regions for `BodegasNYCUITests` (#249 PR 3).
nonisolated extension UITestFixtures {
    /// `-UITestMapCenter <latitude>,<longitude>` (with `-UITestFixtures`):
    /// the map opens centred there, as a map the user moved (eng A1: it
    /// counts for the active region where the fallback camera would not),
    /// so a test can put the map on Lancaster, or outside every region,
    /// without a pan.
    static let mapCenterArgument = "-UITestMapCenter"

    static let mapCenter: Coordinate? = coordinate(after: mapCenterArgument) ?? losAngelesCornerCenter
        ?? bayAreaCornerCenter

    /// `-UITestMapCenterOnReturn <latitude>,<longitude>`: the first return
    /// from the background moves the map there, as a pan would, so one launch
    /// can look at two places (#328).
    static let mapCenterOnReturnArgument = "-UITestMapCenterOnReturn"

    @MainActor private static var hasMapCenterOnReturn = false

    /// Once per launch, however often the map appears.
    @MainActor
    static func moveMapOnReturn(_ camera: Binding<MapCameraPosition>) {
        guard !hasMapCenterOnReturn, let center = coordinate(after: mapCenterOnReturnArgument) else { return }
        hasMapCenterOnReturn = true
        var hasMoved = false
        onReturnFromBackground {
            if !hasMoved { camera.wrappedValue = .region(MapScreenView.fallbackCamera(center: center, span: mapSpan)) }
            hasMoved = true
        }
    }

    /// `-UITestBodegaAt <latitude>,<longitude>` (#249 PR 3b): the fixture
    /// bodega stands there instead of Lower Manhattan, so a test can measure
    /// a distance from a fix in another region (design DS4.5).
    static let bodegaAtArgument = "-UITestBodegaAt"

    static let bodegaCoordinate: Coordinate =
        coordinate(after: bodegaAtArgument) ?? Coordinate(latitude: 40.7128, longitude: -74.006)

    /// `-UITestLancasterWalk`: the in-memory store also holds a walk down
    /// one real Lancaster block (`lancasterWalkFixture`).
    static let lancasterWalkArgument = "-UITestLancasterWalk"
    /// `-UITestEmptyWalks`: an empty in-memory store (no history), so a
    /// test never reads the simulator's real one.
    static let emptyWalksArgument = "-UITestEmptyWalks"

    static var seedsLancasterWalk: Bool {
        isEnabled && CommandLine.arguments.contains(lancasterWalkArgument)
    }

    /// Either region argument asks for the in-memory store.
    static var seedsRegionStore: Bool {
        seedsMilestones || seedsLancasterWalk || seedsLosAngeles || seedsBayArea || seedsBayAreaWalk
            || (isEnabled && CommandLine.arguments.contains(emptyWalksArgument))
    }

    /// `-UITestFixOnRewind <latitude>,<longitude>`: two seconds after
    /// Rewind opens, the view model gets that location fix (design DS4.4's
    /// "a late fix arrives in another region"), since the fixtures' location
    /// backend delivers none.
    static let fixOnRewindArgument = "-UITestFixOnRewind"

    static let fixOnRewind: Coordinate? = coordinate(after: fixOnRewindArgument)

    /// A walk down the centreline of the first Lancaster street block (area
    /// 1, road class 0, by id) between 80 and 200 m long, ending three hours
    /// before `now`: Lancaster reads "1 of 8,112 blocks". Empty without
    /// `-UITestLancasterWalk` or the file.
    static func lancasterWalkFixture(now: Date) -> [WalkedPointSnapshot] {
        guard seedsLancasterWalk,
              let grid = try? StreetGridLoader.shared.grid(for: Region.lancaster.id),
              let index = (0 ..< grid.segmentCount).first(where: {
                  grid.areaCode(for: $0) == Area.lancaster.code && grid.roadClass(for: $0) == StreetGrid.streetClass
                      && (80 ... 200).contains(grid.length(of: $0))
              })
        else { return [] }
        let walk = centerlineWalk(grid: grid, segment: index)
        // Three hours back, clear of the New York fixtures' walks (an hour
        // back): interleaved fixes would make every leg cross regions (A2).
        let start = now.addingTimeInterval(-3 * 3_600 - (walk.last?.1 ?? 0))
        return walk.map { WalkedPointSnapshot(coordinate: $0.0, recordedAt: start.addingTimeInterval($0.1)) }
    }

    private static func coordinate(after argument: String) -> Coordinate? {
        let arguments = CommandLine.arguments
        guard isEnabled, let flag = arguments.firstIndex(of: argument), flag + 1 < arguments.count else {
            return nil
        }
        let parts = arguments[flag + 1].split(separator: ",").compactMap { Double($0) }
        guard parts.count == 2 else { return nil }
        return Coordinate(latitude: parts[0], longitude: parts[1])
    }
}

extension StreetsWalkedViewModel {
    /// Under `-UITestFixOnRewind`, the late fix (DEBUG only).
    func deliverUITestFixOnRewind() {
        guard let fix = UITestFixtures.fixOnRewind else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.locationFixDidArrive(fix)
        }
    }
}
#endif
