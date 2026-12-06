import MapKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// One window's walk history import UI (#180 PR 2): the file picker, the
/// store-unavailable alert and what happens when the import sheet closes.
/// The import itself is app-wide, on the view model (eng A4).
struct HistoryImportPresentation {
    var isPicking = false
    /// A file picked, waiting for the picker to finish going.
    var pickedURL: URL?
    /// A file opened with no Streets Walked store (spec validation table).
    var isShowingUnavailable = false
    /// Start Recording on the import's done state (design DS4) or in Your
    /// Blocks' status section (#213 PR 3): the Settings menu's path runs
    /// once the sheet has gone.
    var startsRecordingAfterDismiss = false
    /// The import sheet was up: VoiceOver returns to the gear, where Import
    /// History… lives, when it closes (design D14, #213 PR 3).
    var focusesSettingsAfterDismiss = false
}

// Import History… (design D11), the picker, and the incoming-file rules
// (design D8, D9, D13): a waiting file is claimed by a map window that is
// frontmost and active, replacing Your Blocks, Your Walks or the intro, and
// waiting behind anything else presented. Kept out of `MapScreenView.swift`,
// which is at its length limit.
extension MapScreenView {
    /// The Settings menu item, under Export History… (D11): no icon, the label with
    /// an ellipsis, available with or without history, disabled while busy.
    func historyImportMenuItem(_ viewModel: StreetsWalkedViewModel) -> some View {
        Button(AppCopy.HistoryImport.menuItem.menuItemWithEllipsis) {
            historyImportUI.isPicking = true
        }
        .accessibilityHint(AppCopy.HistoryImport.menuHint.copy(in: streetsVoice).text)
        .disabled(!viewModel.canImportHistory)
    }

    /// The picker, the claim of a waiting file, the sheet's owner sync and
    /// the unavailable alert, wrapped around `content`.
    func historyImportHooks(_ content: some View) -> some View {
        content
            .fileImporter(
                isPresented: $historyImportUI.isPicking,
                allowedContentTypes: [WalkHistoryFile.contentType]
            ) { result in
                guard case .success(let url) = result else { return }
                historyImportUI.pickedURL = url
                if !historyImportUI.isPicking { openPickedHistoryFile() }
            }
            // Presented once the picker's binding is false, never in the same
            // update as its dismissal (the Export First precedent).
            .onChange(of: historyImportUI.isPicking) { _, isPicking in
                if !isPicking { openPickedHistoryFile() }
            }
            .onChange(of: streetsWalkedViewModel?.historyImport?.owner, initial: true) { syncHistoryImportSheet() }
            .task(id: historyFileClaimKey) { await claimWaitingHistoryFile() }
            .alert(
                AppCopy.HistoryImport.storeUnavailable.copy(in: unavailableVoice).text,
                isPresented: $historyImportUI.isShowingUnavailable
            ) {
                Button(AppCopy.doneAction.copy.text, role: .cancel) {}
            }
    }

    /// The no-store alert's voice (#251 PR D). With no store there is no
    /// view model and so no active region: the region at the map's centre
    /// names the feature ("Your Streets" in Los Angeles County), else New
    /// York's words.
    var unavailableVoice: RegionVoice {
        if let streetsWalkedViewModel { return streetsWalkedViewModel.region.voice }
        guard let center = lastVisibleRegion?.center else { return .newYork }
        return RegionCatalog.shipped.region(containing: Coordinate(center))?.voice ?? .newYork
    }

    /// The import sheet's slot in `StreetsSheet`'s presentation.
    func historyImportSheet(_ viewModel: StreetsWalkedViewModel) -> some View {
        WalkHistoryImportSheet(
            viewModel: viewModel,
            owner: streetsSceneToken,
            onShowYourWalks: { streetsSheet = .yourWalks },
            onStartRecording: {
                historyImportUI.startsRecordingAfterDismiss = true
                streetsSheet = nil
            }
        )
    }

    /// Any Streets Walked sheet closed: Start Recording from the import's
    /// done state or Your Blocks runs the Settings menu's path now that
    /// nothing covers the system prompt (DS4); otherwise, with nothing
    /// replacing the sheet, VoiceOver returns to the button it opened from
    /// (the gear after an import, #213 PR 3).
    func streetsSheetDidDismiss() {
        defer { historyImportUI.focusesSettingsAfterDismiss = false }
        if historyImportUI.startsRecordingAfterDismiss {
            historyImportUI.startsRecordingAfterDismiss = false
            streetsSheetOrigin = nil
            if streetsWalkedViewModel?.recordingState == .off {
                Task { await toggleStreetsWalked() }
            }
            return
        }
        guard streetsSheet == nil else { return }
        returnFocusAfterStreetsSheet(importWasUp: historyImportUI.focusesSettingsAfterDismiss)
    }

    private func openPickedHistoryFile() {
        guard let url = historyImportUI.pickedURL, let streetsWalkedViewModel else { return }
        historyImportUI.pickedURL = nil
        guard streetsWalkedViewModel.canImportHistory else { return }
        streetsWalkedViewModel.openHistoryFile(.picked(url), owner: streetsSceneToken)
    }

    /// This window shows the import sheet exactly while the app's import is
    /// its own: a takeover by another window closes it without a word (D13).
    private func syncHistoryImportSheet() {
        let isMine = streetsWalkedViewModel?.historyImport?.owner == streetsSceneToken
        if isMine, streetsSheet != .importHistory, streetsWalkedViewModel?.historyImport?.phase.isCancellable == true {
            historyImportUI.focusesSettingsAfterDismiss = true
            streetsSheet = .importHistory
        } else if !isMine, streetsSheet == .importHistory {
            streetsSheet = nil
        }
    }

    private struct HistoryFileClaimKey: Hashable {
        let file: Int?
        let scenePhase: ScenePhase
        let isForeground: Bool
        let canReceive: Bool
    }

    private var historyFileClaimKey: HistoryFileClaimKey {
        HistoryFileClaimKey(
            file: sharedWalkInbox?.pendingHistoryFile?.id,
            scenePhase: scenePhase,
            isForeground: isForeground,
            canReceive: streetsWalkedViewModel?.canReceiveHistoryFile ?? true
        )
    }

    /// Re-checks every 0.5 s while a file waits (the Shared Walk gate's
    /// cadence) and claims it once this window may show it.
    private func claimWaitingHistoryFile() async {
        while sharedWalkInbox?.pendingHistoryFile != nil, !Task.isCancelled {
            if mayClaimHistoryFile(), let file = sharedWalkInbox?.takeHistoryFile() {
                claim(file)
                return
            }
            guard (try? await Task.sleep(for: SharedWalkPresentation.pollInterval)) != nil else { return }
        }
    }

    /// The map is frontmost and active in this window, nothing of the
    /// export or Clear is up, no shared walk waits, and nothing is presented
    /// but this map's own Your Blocks, Your Walks or import sheet (replaced
    /// in place). The intro is closed first and the claim waits for it to go.
    /// Sheets with input (Add Bodega, photos, a review, Account, sign-in)
    /// are presentations, so the file waits for them (D8).
    private func mayClaimHistoryFile() -> Bool {
        guard scenePhase == .active, isForeground else { return false }
        guard !historyExport.isPresenting, !showingClearConfirmation, !historyImportUI.isPicking,
              !historyImportUI.isShowingUnavailable, sharedWalkInbox?.pending == nil
        else { return false }
        if let streetsWalkedViewModel, !streetsWalkedViewModel.canReceiveHistoryFile { return false }
        if showingStreetsWalkedIntro {
            showingStreetsWalkedIntro = false
            return false
        }
        let depth = Self.presentationDepth()
        return streetsSheet == nil ? depth == 0 : depth <= 1
    }

    private func claim(_ file: SharedWalkInbox.HistoryFile) {
        guard let streetsWalkedViewModel else {
            // No store (spec): say so, and drop the copy.
            Task.detached { WalkHistoryTransfer.removeInboxCopy(file.url) }
            historyImportUI.isShowingUnavailable = true
            return
        }
        streetsWalkedViewModel.openHistoryFile(.opened(file.url), owner: streetsSceneToken)
    }

    /// How many presentations are stacked on the key window's root view
    /// controller. Read only.
    private static func presentationDepth() -> Int {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        let window = windows.first(where: \.isKeyWindow) ?? windows.first
        var presented = window?.rootViewController?.presentedViewController
        var depth = 0
        while let current = presented {
            depth += 1
            presented = current.presentedViewController
        }
        return depth
    }
}

extension WalkHistoryFile {
    /// The exported type, for the picker (declared in `Info.plist`).
    static let contentType = UTType(exportedAs: typeIdentifier, conformingTo: .data)
}
