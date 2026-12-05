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
/// register. Opaque (`systemGroupedBackground`) at both detents, since the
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
    var onStartRecording: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL
    /// "Counting your blocks…" waits 0.5s, so a quick count never flashes it.
    @State private var showsCountingStatus = false

    static let countingStatusDelay: Duration = .milliseconds(500)

    var body: some View {
        let content = viewModel.yourBlocks
        NavigationStack {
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
                }
                ForEach(content.regions) { section in
                    regionSections(section, content: content, isLast: section.id == content.regions.last?.id)
                }
                motionSection(content.motionRow)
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
        }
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
        if let failure = Self.failureLine(section.phase) {
            Section {
                Text(failure.copy.text)
                    .foregroundStyle(.primary)
            } footer: {
                if isLast { footer(content) }
            }
        } else if section.areas.isEmpty {
            Section {
                YourBlocksRow(row: section.citywide)
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    citywideFooter(section.phase, showsZeroLine: isActive && content.showsZeroLine)
                    if isLast { footer(content) }
                }
            }
        } else {
            Section {
                YourBlocksRow(row: section.citywide)
            } footer: {
                citywideFooter(section.phase, showsZeroLine: isActive && content.showsZeroLine)
            }
            Section {
                ForEach(section.areas) { YourBlocksRow(row: $0) }
            } footer: {
                if isLast { footer(content) }
            }
        }
    }

    @ViewBuilder
    private func citywideFooter(_ phase: YourBlocksContent.Phase, showsZeroLine: Bool) -> some View {
        switch phase {
        case .counting where showsCountingStatus:
            Text(AppCopy.YourBlocks.countingStatus.withTrailingEllipsis)
        case .zero where showsZeroLine:
            Text(AppCopy.emptyNoStreetsBody.copy.text)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func motionSection(_ row: YourBlocksContent.MotionRow) -> some View {
        switch row {
        case .hidden:
            EmptyView()
        case .allowAccess:
            Section {
                Button(AppCopy.YourBlocks.allowMotionAccess.copy.text) {
                    Task { await viewModel.requestMotionAccess() }
                }
            }
        case .openSettings:
            Section {
                Button(AppCopy.YourBlocks.openSettings.copy.text) { openSettings() }
            }
        }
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
            Text(AppCopy.YourBlocks.footer.copy.text)
            if content.isMotionDenied {
                Text(AppCopy.YourBlocks.motionDenied.copy.text)
            }
        }
    }
}

/// One place's row: name over count, percent trailing; stacked at the
/// accessibility sizes. One VoiceOver element (design D11).
private struct YourBlocksRow: View {
    let row: YourBlocksContent.Row
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        layout
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.accessibilityLabel)
            .accessibilityIdentifier(row.accessibilityIdentifier)
    }

    @ViewBuilder
    private var layout: some View {
        if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                sideBySide
                stacked
            }
        }
    }

    private var sideBySide: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                name
                count
            }
            Spacer(minLength: 0)
            percent
                .lineLimit(1)
                .fixedSize()
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 2) {
            name
            count
            percent
        }
    }

    private var name: some View {
        Text(row.name)
            .font(.body)
    }

    /// "412 of 9,300 blocks"; the city's "412 blocks" with "of 99,360" in
    /// `textMuted`; "—" while counting.
    private var count: some View {
        countText
            .font(.subheadline)
            .monospacedDigit()
    }

    private var countText: Text {
        guard let walked = row.walked, let total = row.total else {
            return Text(AppCopy.countingPlaceholder).foregroundStyle(Color.textMuted)
        }
        guard row.area == nil else {
            return Text(AppCopy.boroughBlockCount(walked: walked, total: total).text).foregroundStyle(Color.textMuted)
        }
        let parts = AppCopy.citywideBlockCountParts(walked: walked, total: total)
        let walkedText = Text(parts.walked).foregroundStyle(.primary)
        return Text("\(walkedText) \(Text(parts.total).foregroundStyle(Color.textMuted))")
    }

    private var percent: some View {
        Text(row.percentText)
            .font(.body)
            .monospacedDigit()
    }
}
