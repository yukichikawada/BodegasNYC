import MapKit
import SwiftUI

/// One walked day (#170 design DS4, DS5, DS7, DS8.4): its map and, in a
/// bottom bar on the opaque ground, "14 blocks" with "9 new" in `textMuted`
/// over "1.4 miles". Title "Nov 3, 2025", inline.
///
/// The map is `WalkRunsMap` (#177: level, north-up, fitted to the day's
/// runs, the shared trail, the run cap, its VoiceOver actions). It keeps a
/// 200 pt minimum height; when the bar leaves less than that (landscape,
/// large type) the page scrolls. VoiceOver reads the map as one element,
/// "Map of this day's walk.", with the counts as its value.
///
/// The day opens in the region it was walked (#249 design DS2). A day walked
/// in two regions shows both, one section each in the order walked: the
/// place's name as a `.headline` header over that region's map (300 pt) and
/// bar, in one scroll.
///
/// Share a Walk (#177 DS4) is a `.topBarTrailing` toolbar item, opening the form on
/// this day in its region (the first walked, on a day with two); it hides
/// while the day has no walked block.
struct WalkDayView: View {
    let day: WalkedDayKey
    let viewModel: StreetsWalkedViewModel
    /// The day's regions in the order walked, once the matcher has answered.
    @State private var order: [Region]?
    @State private var isSharing = false
    /// A share completed from the form; its dismissal returns focus here.
    @State private var didShare = false
    @AccessibilityFocusState private var isEntryFocused: Bool

    static let minimumMapHeight: CGFloat = 200
    /// Each region's map on a day walked in two regions.
    static let sectionMapHeight: CGFloat = 300

    var body: some View {
        let walked = Self.walkedRegions(day, viewModel: viewModel)
        // The matcher's walk order once it covers the same regions.
        let regions = order.flatMap { Set($0.map(\.id)) == Set(walked.map(\.id)) ? $0 : nil } ?? walked
        Group {
            if regions.count > 1 {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(regions) { region in
                            WalkDayRegionSection(day: day, region: region, viewModel: viewModel)
                        }
                    }
                    .padding(.vertical, 16)
                }
            } else {
                WalkDaySingle(day: day, region: regions.first ?? viewModel.region, viewModel: viewModel)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(AppCopy.walkDayTitle(day).text)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !regions.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareWalkEntryButton(focus: $isEntryFocused) { isSharing = true }
                }
            }
        }
        .sheet(isPresented: $isSharing, onDismiss: shareFormDidDismiss) {
            if let first = regions.first {
                ShareWalkSheet(viewModel: viewModel, region: first, preset: day) { didShare = true }
            }
        }
        .task(id: walked.map(\.id)) {
            order = walked.count > 1 ? await viewModel.walkDayRegions(day) : walked
        }
    }

    /// The regions with a walked block on `day`, in catalog order.
    static func walkedRegions(_ day: WalkedDayKey, viewModel: StreetsWalkedViewModel) -> [Region] {
        viewModel.matcher.catalog.regions.filter {
            viewModel.regionHistories[$0.id]?.summary(for: day)?.isWalked == true
        }
    }

    /// After a completed share, VoiceOver goes back to the entry button
    /// (#177 design Accessibility).
    private func shareFormDidDismiss() {
        guard didShare else { return }
        didShare = false
        isEntryFocused = true
    }
}

/// A day walked in one region: the map fills the room the bar leaves.
private struct WalkDaySingle: View {
    let day: WalkedDayKey
    let region: Region
    let viewModel: StreetsWalkedViewModel
    @State private var runs: [WalkedRun]?
    @State private var position: MapCameraPosition = .automatic
    @State private var barHeight: CGFloat = 0

    var body: some View {
        let history = viewModel.regionHistories[region.id]
        let summary = history?.summary(for: day)
        GeometryReader { geometry in
            let roomForMap = geometry.size.height - barHeight
            ScrollView {
                VStack(spacing: 0) {
                    WalkRunsMap(
                        runs: runs,
                        position: $position,
                        accessibilityLabel: AppCopy.YourWalks.dayMapLabel.copy.text,
                        accessibilityValue: summary.map { AppCopy.walkDaySummary($0).text } ?? ""
                    )
                    .frame(height: max(WalkDayView.minimumMapHeight, roomForMap))
                    WalkDaySummaryBar(summary: summary, isEstimate: history?.isEstimate(day) ?? false)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
                }
            }
            .scrollDisabled(roomForMap >= WalkDayView.minimumMapHeight)
            .scrollBounceBehavior(.basedOnSize)
        }
        // Keyed on the history's version too, so a pass that adds to this
        // day while it is open redraws the trail with the counts. Only the
        // first load fits the camera (`WalkRunsMap`); a reload keeps where
        // the person panned.
        .task(id: WalkDayRunsKey(day: day, regionID: region.id, version: history?.version)) {
            runs = await viewModel.walkDayRuns(day, in: region)
        }
    }
}

/// One region of a day walked in two (#249 design DS2): its name, its map
/// and its bar.
private struct WalkDayRegionSection: View {
    let day: WalkedDayKey
    let region: Region
    let viewModel: StreetsWalkedViewModel
    @State private var runs: [WalkedRun]?
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        let history = viewModel.regionHistories[region.id]
        let summary = history?.summary(for: day)
        VStack(alignment: .leading, spacing: 8) {
            Text(region.placeName)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16)
            WalkRunsMap(
                runs: runs,
                position: $position,
                accessibilityLabel: AppCopy.YourWalks.dayMapLabel.copy.text,
                accessibilityValue: summary.map { AppCopy.walkDaySummary($0).text } ?? ""
            )
            .frame(height: WalkDayView.sectionMapHeight)
            WalkDaySummaryBar(summary: summary, isEstimate: history?.isEstimate(day) ?? false)
        }
        .task(id: WalkDayRunsKey(day: day, regionID: region.id, version: history?.version)) {
            runs = await viewModel.walkDayRuns(day, in: region)
        }
    }
}

/// What a day's runs depend on: the day, its region and the history they
/// came from.
private struct WalkDayRunsKey: Hashable {
    let day: WalkedDayKey
    let regionID: Int
    let version: Int?
}

/// Two lines (DS4), stacking at accessibility sizes, and the estimate line
/// on an estimated day (DS5).
private struct WalkDaySummaryBar: View {
    let summary: WalkedDaySummary?
    let isEstimate: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let summary {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                layout {
                    Text(AppCopy.walkDayBlocks(summary.walkedIDs.count).text)
                        .foregroundStyle(.primary)
                    if summary.newCount > 0 {
                        Text(AppCopy.walkDayNew(summary.newCount).text)
                            .foregroundStyle(Color.textMuted)
                    }
                }
                .font(.body)
                Text(AppCopy.walkDayDistance(meters: summary.meters).text)
                    .font(.subheadline)
                    .foregroundStyle(Color.textMuted)
            }
            if isEstimate {
                Text(AppCopy.YourWalks.estimates.copy.text)
                    .font(.footnote)
                    .foregroundStyle(Color.textMuted)
                    .padding(.top, 4)
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.systemGroupedBackground))
    }
}

/// The Share a Walk entry (#177 DS4): `square.and.arrow.up` in the label
/// colour on the bar's glass, "Share a Walk" with the hint "Picks days to
/// send." for VoiceOver. `focus` takes VoiceOver back to it after a share.
struct ShareWalkEntryButton: View {
    let focus: AccessibilityFocusState<Bool>.Binding
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "square.and.arrow.up")
        }
        .accessibilityLabel(AppCopy.ShareWalk.title.copy.text)
        .accessibilityHint(AppCopy.ShareWalk.entryHint.copy.text)
        .accessibilityIdentifier("shareWalk.entry")
        .accessibilityFocused(focus)
    }
}
