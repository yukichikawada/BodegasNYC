import SwiftUI
import UIKit

/// Your Blocks (#108 PR 2, design D7, D8, D6, D11): walked blocks out of
/// every street block, citywide and per borough. The sheet is the
/// accessible equivalent of the overlay.
///
/// Inset-grouped `List`, inline title, Done; `.medium` and `.large`, `.large`
/// only at the accessibility sizes (the `BodegaFilterSheet` precedent).
/// Section 1 is the region (New York City), section 2 its areas (the five
/// boroughs) in `Region.areas` order. A row is the name (`.body`) over the count
/// (`.subheadline` `textMuted`) with the percent trailing, monospaced
/// digits; it stacks at the accessibility sizes and otherwise uses
/// `ViewThatFits` (the `BodegaRow` idiom). No progress bars, no display
/// register; the Milestones section (#280, `+Milestones.swift`) after the
/// counts has the only colour, its tiers' dots, and pushes the trophy case
/// (#323), one milestone's own screen, the Neighborhoods screen and one
/// neighborhood's own (#297 PR 2).
/// Opaque (`systemGroupedBackground`) at both detents, since the
/// counts are `textMuted`.
///
/// States (D8), failure > counting > zero: the street data failing, or a
/// first count failing twice (#113), replaces both sections with one
/// `.primary` line; a first count shows "—" and,
/// 0.5s in, "Counting your blocks…"; a recount keeps the last counts; zero
/// adds "Walk somewhere. This fills in on its own." (not while paused). The
/// footer adds the Motion denial line when it applies.
///
/// Below everything, in every state, the status section (#213 PR 3; moved
/// from the top, owner decision 2026-11-30: the counts are what the sheet is
/// opened for): "Recording is on." with Stop Recording, the off line with
/// Start Recording, or the paused line with Open Settings when Settings can
/// fix it (#123 design DS3); restricted has no action. Start Recording closes the sheet first
/// (`onStartRecording`), so the system prompt never stacks on it.
struct YourBlocksSheet: View {
    let viewModel: StreetsWalkedViewModel
    /// Closes the sheet and runs the Settings menu's Start Recording path.
    let onStartRecording: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL
    /// "Counting your blocks…" waits 0.5s, so a quick count never flashes it.
    @State private var showsCountingStatus = false
    @State var path: [Page]
    /// The medal a trophy case cell opened, and whose screen its Done lands on
    /// (#323 DS12).
    @State var moment: MilestoneMoment?
    @State var landing: MilestoneLadder?
    /// Coming back from a page returns VoiceOver to the row that opened it
    /// (#280 design DS11, #297 DS9).
    @AccessibilityFocusState var focusedRow: Page?
    /// What it opened over the Neighborhoods screen, where Back lands.
    private let openedOver: String?

    static let countingStatusDelay: Duration = .milliseconds(500)

    /// `opening` are the pages it opens on, the last on top: the milestone
    /// medal's trophy case (#280 PR 3, #323), with one milestone's own screen
    /// over it (DS11), or a neighborhood over the Neighborhoods screen (#297
    /// PR 2).
    init(viewModel: StreetsWalkedViewModel, opening: [Page] = [], onStartRecording: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onStartRecording = onStartRecording
        if case .neighborhood(let code) = opening.last { openedOver = code } else { openedOver = nil }
        _path = State(initialValue: opening)
    }

    var body: some View {
        let content = viewModel.yourBlocks
        NavigationStack(path: $path) {
            List {
                if content.isOutside {
                    // Design DS3: in the failure line's place, no symbol, no action.
                    Section {
                        Text(AppCopy.YourBlocks.notCountedHere.copy.text)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .accessibilityIdentifier("yourBlocks.notCountedHere")
                    } footer: {
                        if content.regions.isEmpty { footer(content) }
                    }
                } else if content.isOffStreet {
                    // #251 DS3.7: the same place and shape, in the region's voice.
                    Section {
                        Text(AppCopy.SoCal.offStreet.copy(in: content.voice).text)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .accessibilityIdentifier("yourBlocks.offStreet")
                    }
                }
                ForEach(content.regions) { section in
                    regionSections(section, content: content, isLast: section.id == content.regions.last?.id)
                }
                milestonesSection(viewModel.milestones)
                motionSection(content.motionRow, drivesNote: content.showsDrivesNeedMotion)
                statusSection(content.status)
            }
            .listStyle(.insetGrouped)
            .navigationTitle(AppCopy.YourBlocks.title.copy.text)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppCopy.doneAction.copy.text) { dismiss() }
                }
            }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .milestones(let row):
                    TrophyCaseScreen(viewModel: viewModel, openingRow: row, onOpen: open) { dismiss() }
                case .milestone(let ladder):
                    MilestoneDetailScreen(viewModel: viewModel, ladder: ladder) { dismiss() }
                case .neighborhoods:
                    NeighborhoodsScreen(viewModel: viewModel, openedOver: openedOver) {
                        path.append(.neighborhood(code: $0))
                    } onDone: { dismiss() }
                case .neighborhood(let code):
                    NeighborhoodDetailScreen(viewModel: viewModel, code: code) { dismiss() }
                }
            }
        }
        .milestoneCover(medal, viewModel: viewModel) {}
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        // Opaque at every detent: the counts are `textMuted` data lines, which
        // DESIGN.md allows on opaque surfaces only; iOS 26 draws a `.medium`
        // sheet as glass by default.
        .presentationBackground(Color(.systemGroupedBackground))
        .task(id: content.phase == .counting) {
            guard content.phase == .counting else {
                showsCountingStatus = false
                return
            }
            try? await Task.sleep(for: Self.countingStatusDelay)
            if !Task.isCancelled { showsCountingStatus = true }
        }
        .onAppear { viewModel.yourBlocksDidOpen() }
        .onDisappear { viewModel.yourBlocksDidClose() }
        .onChange(of: path) { old, new in if new.isEmpty { focusedRow = old.first?.row } }
    }

    /// The one line that replaces both sections when counts can't show.
    static func failureLine(_ phase: YourBlocksContent.Phase) -> AppCopy.YourBlocks? {
        switch phase {
        case .unavailable: .streetMapUnavailable
        case .countFailed: .countFailed
        case .counting, .zero, .counted: nil
        }
    }

    /// One region (#249 design DS4.1 to DS4.3): its failure line, or its
    /// total row then, for a region with several areas, its area rows. The
    /// sheet's footer goes under the last region's last section.
    @ViewBuilder
    private func regionSections(_ section: YourBlocksRegion, content: YourBlocksContent, isLast: Bool) -> some View {
        let isActive = section.id == content.regions.first?.id && !content.isOutside
        let zeroLine = isActive && content.showsZeroLine
        if let failure = Self.failureLine(section.phase) {
            Section {
                // In the region's own voice (#251 PR D).
                Text(AppCopy.yourBlocksLine(failure, in: section.region.voice).text)
                    .foregroundStyle(.primary)
            } footer: {
                if isLast { footer(content) }
            }
        } else if section.areas.isEmpty {
            Section {
                YourBlocksRow(row: section.citywide)
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    citywideFooter(section.phase, voice: content.voice, showsZeroLine: zeroLine)
                    if isLast, section.freeways.isEmpty { footer(content) }
                }
            }
            freewaySection(section, content: content, isLast: isLast)
        } else {
            Section {
                YourBlocksRow(row: section.citywide)
            } footer: {
                citywideFooter(section.phase, voice: content.voice, showsZeroLine: zeroLine)
            }
            Section {
                ForEach(section.areas) { YourBlocksRow(row: $0) }
            } footer: {
                if isLast, section.freeways.isEmpty { footer(content) }
            }
            freewaySection(section, content: content, isLast: isLast)
        }
    }

    /// The Freeways section under the areas (#251 DS3.1): one row per route,
    /// "Each direction counts." under it; the sheet's footer follows when
    /// it is the last region's.
    @ViewBuilder
    private func freewaySection(_ section: YourBlocksRegion, content: YourBlocksContent, isLast: Bool) -> some View {
        if !section.freeways.isEmpty {
            Section {
                ForEach(section.freeways) { YourBlocksFreewayRow(freeway: $0) }
            } header: {
                Text(AppCopy.SoCal.freewaysHeader.copy(in: section.region.voice).text)
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(AppCopy.SoCal.freewaysFooter.copy(in: section.region.voice).text)
                    if isLast { footer(content) }
                }
            }
        }
    }

    @ViewBuilder
    private func citywideFooter(
        _ phase: YourBlocksContent.Phase, voice: RegionVoice, showsZeroLine: Bool
    ) -> some View {
        switch phase {
        case .counting where showsCountingStatus:
            Text(AppCopy.YourBlocks.countingStatus.withTrailingEllipsis)
        case .zero where showsZeroLine:
            Text(AppCopy.voiced(AppCopy.emptyNoStreetsBody.copy, .zeroBody, in: voice).text)
        default:
            EmptyView()
        }
    }

    /// The Motion row (design D6); in a region with driving it opens with
    /// "Drives aren't counted without Motion & Fitness." over its action
    /// (#251 DS3.6).
    @ViewBuilder
    private func motionSection(_ row: YourBlocksContent.MotionRow, drivesNote: Bool) -> some View {
        switch row {
        case .hidden:
            EmptyView()
        case .allowAccess:
            Section {
                if drivesNote { drivesNeedMotionLine }
                Button(AppCopy.YourBlocks.allowMotionAccess.copy.text) {
                    Task { await viewModel.requestMotionAccess() }
                }
            }
        case .openSettings:
            Section {
                if drivesNote { drivesNeedMotionLine }
                Button(AppCopy.YourBlocks.openSettings.copy.text) { openSettings() }
            }
        }
    }

    private var drivesNeedMotionLine: some View {
        Text(AppCopy.SoCal.drivesNeedMotion.copy(in: viewModel.region.voice).text)
            .font(.body)
            .foregroundStyle(.primary)
            .accessibilityIdentifier("yourBlocks.drivesNeedMotion")
    }

    /// The status line over its one action, a plain tint row.
    private func statusSection(_ status: YourBlocksStatus) -> some View {
        Section {
            Text(Self.statusLine(status.line).copy.text)
                .font(.body)
                .foregroundStyle(.primary)
                .accessibilityIdentifier("yourBlocks.status")
            switch status.action {
            case .stopRecording:
                Button(AppCopy.stopRecordingAction.copy.text) { viewModel.disableTracking() }
            case .startRecording:
                Button(AppCopy.startRecordingAction.copy.text) { onStartRecording() }
            case .openSettings:
                Button(AppCopy.YourBlocks.openSettings.copy.text) { openSettings() }
            case nil:
                EmptyView()
            }
        }
    }

    static func statusLine(_ line: YourBlocksStatus.Line) -> AppCopy.YourBlocks {
        switch line {
        case .recording: .recordingOn
        case .off: .recordingOff
        case .paused: .recordingPaused
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    private func footer(_ content: YourBlocksContent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // A listed region that drives (#251 DS3.2): walked or driven,
            // and a block walked and driven counts once.
            Text(
                content.listsDriving
                    ? AppCopy.SoCal.yourBlocksFooter.copy(in: content.voice).text : AppCopy.YourBlocks.footer.copy.text
            )
            if content.isMotionDenied {
                Text(AppCopy.YourBlocks.motionDenied.copy.text)
            }
        }
    }
}
