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
            if regions.contains(where: { Self.isWalked(day, in: $0, viewModel: viewModel) }) {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareWalkEntryButton(focus: $isEntryFocused) { isSharing = true }
                }
            }
        }
        .sheet(isPresented: $isSharing, onDismiss: shareFormDidDismiss) {
            // Share a Walk is walks only (#251 DS3.5): the first region walked.
            if let first = regions.first(where: { Self.isWalked(day, in: $0, viewModel: viewModel) }) {
                ShareWalkSheet(viewModel: viewModel, region: first, preset: day) { didShare = true }
            }
        }
        .task(id: walked.map(\.id)) {
            order = walked.count > 1 ? await viewModel.walkDayRegions(day) : walked
        }
    }

    /// Whether `day` has a walked block in `region`: Share a Walk is walks
    /// only (#251 DS3.5).
    static func isWalked(_ day: WalkedDayKey, in region: Region, viewModel: StreetsWalkedViewModel) -> Bool {
        viewModel.regionHistories[region.id]?.summary(for: day)?.isWalked == true
    }

    /// The regions with a walked block on `day`, or where the region
    /// drives a driven one (#251 DS3.4), in catalog order.
    static func walkedRegions(_ day: WalkedDayKey, viewModel: StreetsWalkedViewModel) -> [Region] {
        viewModel.matcher.catalog.regions.filter { viewModel.dayHasBlocks(day, in: $0) }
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
    @State private var drivenRuns: [WalkedRun] = []
    @State private var position: MapCameraPosition = .automatic
    @State private var barHeight: CGFloat = 0

    var body: some View {
        let history = viewModel.regionHistories[region.id]
        let summary = history?.summary(for: day)
        let driven = viewModel.regionDrivenHistories[region.id]?.summary(for: day)
        GeometryReader { geometry in
            let roomForMap = geometry.size.height - barHeight
            ScrollView {
                VStack(spacing: 0) {
                    WalkRunsMap(
                        runs: runs,
                        position: $position,
                        accessibilityLabel: WalkDaySummaryBar.mapLabel(region),
                        accessibilityValue: WalkDaySummaryBar.mapValue(summary, driven: driven, region: region),
                        drivenRuns: drivenRuns,
                        walkedColor: region.palette.walkedColor
                    )
                    .frame(height: max(WalkDayView.minimumMapHeight, roomForMap))
                    WalkDaySummaryBar(
                        summary: summary,
                        isEstimate: history?.isEstimate(day) ?? false,
                        driven: region.hasDriving ? driven : nil,
                        showsModes: region.hasDriving,
                        voice: region.voice
                    )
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
            drivenRuns = await viewModel.driveDayRuns(day, in: region)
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
    @State private var drivenRuns: [WalkedRun] = []
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        let history = viewModel.regionHistories[region.id]
        let summary = history?.summary(for: day)
        let driven = viewModel.regionDrivenHistories[region.id]?.summary(for: day)
        VStack(alignment: .leading, spacing: 8) {
            Text(region.placeName)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16)
            WalkRunsMap(
                runs: runs,
                position: $position,
                accessibilityLabel: WalkDaySummaryBar.mapLabel(region),
                accessibilityValue: WalkDaySummaryBar.mapValue(summary, driven: driven, region: region),
                drivenRuns: drivenRuns,
                walkedColor: region.palette.walkedColor
            )
            .frame(height: WalkDayView.sectionMapHeight)
            WalkDaySummaryBar(
                summary: summary,
                isEstimate: history?.isEstimate(day) ?? false,
                driven: region.hasDriving ? driven : nil,
                showsModes: region.hasDriving,
                voice: region.voice
            )
        }
        .task(id: WalkDayRunsKey(day: day, regionID: region.id, version: history?.version)) {
            drivenRuns = await viewModel.driveDayRuns(day, in: region)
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
/// on an estimated day (DS5). In a region with driving (#251 DS3.4) one
/// line per mode the day has: "14 blocks walked, 1.4 miles" (`.body`) and
/// "212 blocks driven, 18 miles".
private struct WalkDaySummaryBar: View {
    let summary: WalkedDaySummary?
    let isEstimate: Bool
    var driven: WalkedDaySummary?
    var showsModes = false
    /// The day's region's voice: the estimate line (#251 PR D).
    var voice: RegionVoice = .newYork
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The day map's VoiceOver label: "Map of this day's walk.", or in Los
    /// Angeles County, where a day can hold a drive, "Map of this day."
    /// (#251 PR D).
    static func mapLabel(_ region: Region) -> String {
        AppCopy.voiced(AppCopy.YourWalks.dayMapLabel.copy, .dayMapLabel, in: region.voice).text
    }

    /// The day map's VoiceOver value: "14 blocks, 9 new, 1.4 miles.", or
    /// with driving both modes' lines (DS3.4).
    static func mapValue(_ summary: WalkedDaySummary?, driven: WalkedDaySummary?, region: Region) -> String {
        guard region.hasDriving else { return summary.map { AppCopy.walkDaySummary($0).text } ?? "" }
        let lines = modeLines(summary, driven: driven)
        return lines.isEmpty ? "" : lines.joined(separator: ", ") + "."
    }

    static func modeLines(_ summary: WalkedDaySummary?, driven: WalkedDaySummary?) -> [String] {
        var lines: [String] = []
        if let summary, summary.isWalked { lines.append(AppCopy.walkDayModeLine(summary, mode: .walking)) }
        if let driven, driven.isWalked { lines.append(AppCopy.walkDayModeLine(driven, mode: .driving)) }
        return lines
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if showsModes {
                ForEach(Self.modeLines(summary, driven: driven), id: \.self) { line in
                    Text(line)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("walkDay.modeLine")
                }
            } else if let summary {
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
                Text(AppCopy.voiced(AppCopy.YourWalks.estimates.copy, .estimates, in: voice).text)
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
