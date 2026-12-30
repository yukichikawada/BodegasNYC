import MapKit
import SwiftUI
import UIKit

// Walked blocks on the map (#108, #154): runs of walked blocks in the
// `walked` cyan, above the roads but under the labels, pins and the location
// dot (#108 D4), styled by width, itself by visible height (D2): at the 8 and
// 5pt bands breadcrumbs (round dots over a 35% track), at 3 and 2pt a solid
// line, so the trail cools as you leave your block (#154 D1, DS9). What is
// drawn changes only at camera rest and swaps in place (D10: MapKit does not
// animate `MapPolyline` changes, so there is no fade, #113), and past the
// cap (500 runs for breadcrumbs, 1,000 for a line, #154 D8) nothing is drawn
// and the bottom card says to zoom in (D3).
//
// In Los Angeles County (#251 design DS1) the walked trail takes the region's
// blue, a block driven and not walked is a gold line under it, and a block
// walked and driven is stripes; driven under walked, all under the labels,
// pins and the location dot. New York City draws its cyan trail alone.
extension MapScreenView {
    @MapContentBuilder
    var walkedBlockOverlay: some MapContent {
        if case .runs(let runs) = walkedDisplay.visible {
            let walkedColor = streetsWalkedViewModel?.region.palette.walkedColor ?? .walked
            DrivenTrail(runs: walkedDisplay.drivenRuns, lineWidth: walkedDisplay.lineWidth)
            BothTrail(runs: walkedDisplay.bothRuns, lineWidth: walkedDisplay.lineWidth, walkedColor: walkedColor)
            // Shared with the Your Walks day map (#170 eng A8).
            WalkedTrail(
                runs: runs,
                lineWidth: walkedDisplay.lineWidth,
                isContrastIncreased: colorSchemeContrast == .increased,
                walkedColor: walkedColor
            )
            // Rewind's day's new blocks, over the rest (#220 DS1).
            WalkedNewBlocksTrail(
                runs: walkedDisplay.newRuns,
                lineWidth: walkedDisplay.lineWidth,
                isContrastIncreased: colorSchemeContrast == .increased,
                walkedColor: walkedColor
            )
        }
    }

    /// The "Zoom in to see your blocks." card: only while the layer would
    /// show (history, Show Blocks on) and the cap hid it.
    var showsZoomInForBlocks: Bool {
        (streetsWalkedViewModel?.showsWalkedOverlay ?? false) && walkedDisplay.visible == .overCap
    }

    /// Data changes wait for the camera to rest; the settle itself refreshes
    /// (`cameraDidSettle`). The scene coming forward runs a catch-up pass
    /// (eng A2).
    func walkedBlockTriggers(_ content: some View, proxy: MapProxy) -> some View {
        // The intro's sheet sits beside Your Blocks' sheet, whose flag is in
        // the intro's gate, so the two never compete for one presentation
        // (#126 eng).
        streetsWalkedIntro(
            settingsFocusHooks(historyImportHooks(historyFileDialogs(milestoneHooks(
                rewindHooks(content, proxy: proxy)
            ))))
                .onChange(of: streetsWalkedViewModel?.walkedRunsVersion) { refreshWalkedOverlay(proxy) }
                .onChange(of: streetsWalkedViewModel?.showsWalkedOverlay) { refreshWalkedOverlay(proxy) }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    streetsWalkedViewModel?.sceneActivityChanged(isActive: phase == .active, scene: streetsSceneToken)
                    // The month-end card is judged again (#221 eng E12).
                    if phase == .active { streetsWalkedViewModel?.evaluateRecapOffer() }
                }
                .sheet(item: $streetsSheet, onDismiss: streetsSheetDidDismiss) { sheet in
                    if let streetsWalkedViewModel {
                        switch sheet {
                        case .yourBlocks:
                            yourBlocksSheet(streetsWalkedViewModel)
                        case .milestones(let row): // the milestone medal (#280 PR 3, #307)
                            yourBlocksSheet(streetsWalkedViewModel, opening: [.milestones(row: row)])
                        case .milestone(let ladder): // a small one's (#323 DS11)
                            yourBlocksSheet(
                                streetsWalkedViewModel, opening: [.milestones(row: ladder.id), .milestone(ladder)]
                            )
                        case .neighborhoods(let code): // neighborhood milestones (#297 DS9)
                            yourBlocksSheet(
                                streetsWalkedViewModel,
                                opening: [.neighborhoods] + (code.map { [.neighborhood(code: $0)] } ?? [])
                            )
                        case .yourWalks: YourWalksSheet(viewModel: streetsWalkedViewModel)
                        case .yourWalksRecap(let month): // the month-end card's Play Recap (#221)
                            YourWalksSheet(viewModel: streetsWalkedViewModel, opening: .recap(month))
                        case .importHistory: historyImportSheet(streetsWalkedViewModel)
                        }
                    }
                }
        )
    }

    /// Your Blocks, however it opens. Start Recording closes the sheet
    /// first, then runs the Settings menu's path (#213 PR 3).
    private func yourBlocksSheet(
        _ viewModel: StreetsWalkedViewModel, opening: [YourBlocksSheet.Page] = []
    ) -> some View {
        YourBlocksSheet(viewModel: viewModel, opening: opening) {
            historyImportUI.startsRecordingAfterDismiss = true
            streetsSheet = nil
        }
    }

    /// Recomputes what the walked layer draws for the settled region; a
    /// no-op while the camera moves (`WalkedOverlayDisplay.refresh`), so the
    /// Map's content is untouched mid-gesture, and no state write at all
    /// when nothing it draws changed. A history under the band's run cap
    /// draws whole, so a pan settle changes nothing (#119); a larger one is
    /// culled through the spatial index, so a settle costs what is in view,
    /// not the whole history. The write is
    /// plain, never in an animated transaction: MapKit applies `MapPolyline`
    /// changes within a frame either way (design D10, #113).
    func refreshWalkedOverlay(_ proxy: MapProxy) {
        guard let streetsWalkedViewModel else { return }
        // The bands read the level-equivalent height (#156 spec D3); the
        // culling keeps MapKit's region, so a pitched view draws every run up
        // to the far field and the run cap stays the valve (eng D3).
        let measured = measuredHeightMeters(proxy)
        let height = settledFrame(measuredHeight: measured).map(\.heightMeters) ?? measured
        // Live or Rewind, read here so a settle applies the latest day (#220 E4).
        let source = WalkedLayerSource.select(
            liveIndex: streetsWalkedViewModel.walkedRunIndex,
            showsLiveOverlay: streetsWalkedViewModel.showsWalkedOverlay,
            isRewindOpen: streetsWalkedViewModel.isRewindOpen,
            rewindLayer: streetsWalkedViewModel.rewindLayer,
            liveLayers: streetsWalkedViewModel.region.hasDriving ? streetsWalkedViewModel.walkedLayers : nil
        )
        var next = walkedDisplay
        let changed = next.refresh(
            index: source.index,
            showsOverlay: source.showsOverlay,
            region: lastVisibleRegion.map(WalkedRegion.init),
            visibleHeightMeters: height,
            isCameraMoving: isCameraMoving,
            newRuns: source.newRuns,
            driven: source.driven,
            both: source.both
        )
        #if DEBUG
        // The tile checks' proof of band (#251 DS3.9): the height the bands read and the width chosen.
        if UITestFixtures.seedsLosAngeles || UITestFixtures.seedsBayArea {
            fputs("UITestBand visibleHeight=\(Int(height ?? -1)) m width=\(next.lineWidth)pt\n", stderr)
        }
        #endif
        guard changed else { return }
        walkedDisplay = next
    }

    // MARK: Recording and history actions (design D5, D6, D11)

    /// Start Recording. The sole trigger for the separate Always location
    /// prompt (PRD §5.2: never bundled with the core When-In-Use ask). No
    /// jump to Settings (#123 design DS4): any answer but Always saves the
    /// intent, and the recorder card says what Settings needs (While Using:
    /// needsAlways; Never: denied; restricted: no action). Granting Always
    /// later starts recording when the app comes back (eng R1).
    func toggleStreetsWalked() async {
        guard let streetsWalkedViewModel else { return }
        guard streetsWalkedViewModel.recordingState == .off else {
            streetsWalkedViewModel.disableTracking()
            return
        }
        switch await streetsWalkedViewModel.requestTrackingPermission() {
        case .authorizedAlways:
            do {
                try await streetsWalkedViewModel.enableTracking()
            } catch {
                return
            }
            // Once, after Start Recording succeeds and the location
            // dialogs have closed (design D6).
            await streetsWalkedViewModel.requestMotionAccessIfNeeded()
        default:
            streetsWalkedViewModel.saveRecordingIntent()
        }
    }

    /// Clear History at the confirm tap (eng R9), then says so (design D11):
    /// the overlay goes without a sound otherwise.
    func clearStreetsWalkedHistory(at tapTime: Date) async {
        guard let streetsWalkedViewModel else { return }
        do {
            try await streetsWalkedViewModel.clearHistory(at: tapTime)
            AccessibilityNotification.Announcement(AppCopy.historyClearedAnnouncement.copy.text).post()
        } catch {
            return // Logged and reported by the view model.
        }
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

/// The Streets Walked sheets (#170): one presentation, so Your Blocks
/// and Your Walks never compete, and the intro's gate reads one flag. An
/// import (#180 design D1) takes the same slot, replacing either (D8).
/// The month-end card's Play Recap opens Your Walks on Recap at its month
/// (#221 PR 3). The milestone medal opens Your Blocks on the trophy case, at a
/// cell (#280 PR 3), with one milestone's own screen over it (#323 DS11), or
/// for neighborhoods' milestones on the Neighborhoods screen, with one of them
/// over it (#297 PR 2).
enum StreetsSheet: Identifiable, Hashable {
    case yourBlocks
    case milestones(row: String?)
    case milestone(MilestoneLadder)
    case neighborhoods(code: String?)
    case yourWalks
    case yourWalksRecap(RecapMonth)
    case importHistory

    var id: Self { self }
}

extension WalkedRegion {
    init(_ region: MKCoordinateRegion) {
        self.init(
            centerLatitude: region.center.latitude,
            centerLongitude: region.center.longitude,
            latitudeDelta: region.span.latitudeDelta,
            longitudeDelta: region.span.longitudeDelta
        )
    }
}
