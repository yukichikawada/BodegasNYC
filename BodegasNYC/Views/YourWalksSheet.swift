import SwiftUI
import UIKit

/// Your Walks (#170 PR 1, design DS1 to DS8): the days you walked, as one
/// vertical scroll of months opened at the current one, and a day pushed
/// from a dot as its map and counts.
///
/// `NavigationStack`, inline title, Done, `.large` only, opaque
/// `systemGroupedBackground`, bare ground with no card around the grid
/// (DS8.4). A Calendar / Progress / Recap switch sits under the title,
/// opening on Calendar (PR 2, DS6; Progress is `WalkProgressView`; Recap,
/// #221, is `WalkRecapView`), or on Recap at a month when `opening` says so
/// (#221 eng E13). A tap on the title scrolls the calendar to the current
/// month (DS2), as before on Calendar and Progress, and does nothing on Recap
/// (#221 DS3); VoiceOver gets the same as a "Show This Month" action on the
/// heading, on Calendar only (#221 DS3).
/// Share a Walk shows on Calendar and Progress and hides on Recap: one share
/// action per screen (#221 DS3).
///
/// States (DS8.2), failure > loading > empty: the street data failing, or
/// the day rows failing (eng A6), shows one `.primary` line and no grid; a
/// first read shows this month's grid with muted numbers and "Finding your
/// walks…" under the title from 0 s; a refresh keeps the last result; no
/// history shows the no-streets copy with the recording lines; history with
/// no walked day shows the grid and "No blocks counted yet.". Clear History
/// with a day open pops back to the calendar (DS8.3).
struct YourWalksSheet: View {
    let viewModel: StreetsWalkedViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var path: [WalkedDayKey] = []
    /// Bumped by a title tap; the calendar scrolls to the current month.
    @State private var scrollToCurrentMonth = 0
    @State private var tab: Tab
    /// Kept across tab switches while the sheet is open; opens on 1 month.
    @State private var range = WalkProgressRange.initial
    /// The Share a Walk form is up (#177).
    @State private var isSharing = false
    /// A share completed from the form; its dismissal returns focus here.
    @State private var didShare = false
    @AccessibilityFocusState private var isShareEntryFocused: Bool
    /// The Recap tab's month, picture and transport, kept across tab
    /// switches while the sheet is open (#221 DS4).
    @State private var recap: WalkRecapSession

    enum Tab: Hashable { case calendar, progress, recap }

    init(viewModel: StreetsWalkedViewModel, opening: YourWalksOpening? = nil) {
        self.viewModel = viewModel
        let month: RecapMonth? = switch opening {
        case .recap(let month): month
        case nil: nil
        }
        _tab = State(initialValue: month == nil ? .calendar : .recap)
        // `.recap` is the month-end card's Play Recap (#221 PR 3): it plays.
        _recap = State(initialValue: WalkRecapSession(opening: month, fromCard: month != nil, viewModel: viewModel))
    }

    var body: some View {
        let content = viewModel.yourWalks()
        // "Walks and Drives" in Los Angeles County (#251 DS2).
        let title = AppCopy.voiced(AppCopy.YourWalks.title.copy, .calendarTitle, in: viewModel.region.voice).text
        NavigationStack(path: $path) {
            calendarOrProgress(content)
                .background(Color(.systemGroupedBackground))
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(title)
                            .font(.headline)
                            .lineLimit(1)
                            .onTapGesture { if tab != .recap { scrollToCurrentMonth += 1 } }
                            .accessibilityAddTraits(.isHeader)
                            .modifier(ShowThisMonthAction(isActive: tab == .calendar) { scrollToCurrentMonth += 1 })
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(AppCopy.doneAction.copy.text) { dismiss() }
                    }
                    // Share a Walk (#177 DS4), on Calendar and Progress;
                    // hidden on Recap (#221 DS3), and while the history
                    // loads or has no walked day.
                    if tab != .recap, content.phase == .ready, !content.walkedDays.isEmpty {
                        ToolbarItem(placement: .topBarLeading) {
                            ShareWalkEntryButton(focus: $isShareEntryFocused) { isSharing = true }
                        }
                    }
                }
                .navigationDestination(for: WalkedDayKey.self) { day in
                    WalkDayView(day: day, viewModel: viewModel)
                }
        }
        .sheet(isPresented: $isSharing, onDismiss: shareFormDidDismiss) {
            // Opened from Your Walks: the most recent walked day (eng E4), in
            // the region it was walked (#249).
            if let latest = viewModel.latestWalk {
                ShareWalkSheet(viewModel: viewModel, region: latest.region, preset: latest.day) { didShare = true }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(Color(.systemGroupedBackground))
        .onAppear { viewModel.yourWalksDidOpen() }
        .onDisappear { viewModel.yourWalksDidClose() }
        .onChange(of: tab) { _, new in Self.tabDidChange(to: new, recap: recap) }
        .onChange(of: content.walkedDays) { _, walked in
            // Clear History emptied the open day (DS8.3).
            path.removeAll { !walked.contains($0) }
        }
        // Recap's video on the share sheet (#221 eng E11), here so the
        // sheet outlives the tab; Clear History cancels a render and closes
        // the share sheet (DS5).
        .background {
            FileSharePresenter(item: Bindable(recap.video).sharing) { share, completed in
                recap.video.shareFinished(share, completed: completed)
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .onChange(of: viewModel.isClearingHistory) { _, isClearing in
            if isClearing { recap.video.historyCleared() }
        }
    }

    /// Leaving Recap drops Play Recap's intent (#221 DS6), also when Recap
    /// showed a history state and never drew its view (which drops it on
    /// disappearing too), and cancels a video being made (PR 2, DS5: no
    /// line; the view's disappearing does the same).
    static func tabDidChange(to tab: Tab, recap: WalkRecapSession) {
        guard tab != .recap else { return }
        recap.dropAutoplay()
        recap.video.cancel()
    }

    /// After a completed share, VoiceOver goes back to the entry button
    /// (#177 design Accessibility).
    private func shareFormDidDismiss() {
        guard didShare else { return }
        didShare = false
        isShareEntryFocused = true
    }

    /// The Calendar / Progress switch under the title (PR 2, DS6), opening
    /// on Calendar, then the chosen tab. The states with no grid show the
    /// same lines on both tabs.
    private func calendarOrProgress(_ content: YourWalksContent) -> some View {
        VStack(spacing: 0) {
            Picker(AppCopy.YourWalks.tabPicker.copy.text, selection: $tab) {
                Text(AppCopy.YourWalks.calendarTab.copy.text).tag(Tab.calendar)
                Text(AppCopy.YourWalks.progressTab.copy.text).tag(Tab.progress)
                Text(AppCopy.Recap.tab.copy.text).tag(Tab.recap)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            Group {
                if !content.showsGrid {
                    stateList(content)
                } else {
                    switch tab {
                    case .calendar:
                        WalkCalendarView(content: content, scrollToCurrentMonth: scrollToCurrentMonth)
                    case .progress:
                        WalkProgressView(content: content, progress: viewModel.walkProgress(), range: $range)
                            // The region's blue, and "Blocks walked" where it drives (#251 DS1, DS3.5).
                            .environment(\.walkedColor, viewModel.region.palette.walkedColor)
                            .environment(\.showsWalksOnly, viewModel.region.hasDriving)
                    case .recap:
                        recapTab(content)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    /// Recap (#221): the history states as the other tabs show them (DS5),
    /// else the month played back.
    @ViewBuilder
    private func recapTab(_ content: YourWalksContent) -> some View {
        if content.phase == .ready, let months = viewModel.walkRecap() {
            WalkRecapView(recap: months, session: recap)
                // Opening Recap at the last finished month retires its card (#221 D4).
                .onChange(of: months.listed(recap.selected), initial: true) { _, month in
                    viewModel.recapMonthShown(month)
                }
        } else {
            VStack(spacing: 0) {
                if let line = content.statusLine { YourWalksStatusLine(text: line) }
                Spacer(minLength: 0)
            }
        }
    }

    /// The states with no grid (DS8.2): a failure line, or no history.
    private func stateList(_ content: YourWalksContent) -> some View {
        List {
            Section {
                switch content.phase {
                case .streetMapUnavailable:
                    Text(AppCopy.YourBlocks.streetMapUnavailable.copy.text)
                        .foregroundStyle(.primary)
                case .historyFailed:
                    Text(AppCopy.YourWalks.historyFailed.copy.text)
                        .foregroundStyle(.primary)
                default:
                    // The section empty state (DD9): title over body, muted.
                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppCopy.emptyNoStreetsTitle.copy.text)
                            .font(.subheadline)
                        Text(AppCopy.voiced(.emptyNoStreetsBody, .zeroBody, in: viewModel.region.voice).text)
                            .font(.footnote)
                    }
                    .foregroundStyle(Color.textMuted)
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(AppCopy.YourWalks.footer.copy.text)
                    if content.phase == .noHistory, content.isRecordingOff {
                        Text(AppCopy.YourBlocks.recordingOff.copy.text)
                    }
                    if content.phase == .noHistory, content.pausedProblem != nil {
                        Text(AppCopy.YourBlocks.recordingPaused.copy.text)
                    }
                }
            }
            if content.phase == .noHistory, content.showsPausedSettingsRow {
                Section {
                    Button(AppCopy.YourBlocks.openSettings.copy.text) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}

/// "Finding your walks…" or "No blocks counted yet." under the title
/// (DS8.2), on both tabs.
struct YourWalksStatusLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Color.textMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(.systemGroupedBackground))
    }
}

/// How the sheet opens (#221 eng E13): on Recap at a month, set by the
/// month-end card's Play Recap (PR 3). Without it the sheet opens on
/// Calendar.
enum YourWalksOpening: Equatable {
    case recap(RecapMonth)
}

/// The title's "Show This Month" VoiceOver action, Calendar's only (#221
/// DS3; DS2's tap equivalent).
private struct ShowThisMonthAction: ViewModifier {
    let isActive: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if isActive {
            content.accessibilityAction(named: AppCopy.YourWalks.showThisMonth.copy.text, action)
        } else {
            content
        }
    }
}
