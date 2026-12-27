import MapKit
import SwiftUI

/// A big milestone, full screen (#280 PR 3, design DS2, DS3): the app's
/// second authored moment. It opens only from a tap, on the map's medal or on
/// a row of the milestones list.
///
/// The first time it celebrates: a place's blocks light up outward from the
/// first one walked and a counter runs up to its share (DS3), then the medal
/// comes in from the distance spinning, lands in a burst of coins on turning
/// rays, with the haptic (DS2), and settles under the map. A tap anywhere
/// goes straight to the end. It ends on the lit map, the medal, the name in
/// the display register, the count, the date, Share and Done, which is all
/// there is under Reduce Motion, for VoiceOver and every later time (DS2,
/// DS11). `MilestonePlayback` decides when it has been seen.
struct MilestoneMomentView: View {
    let moment: MilestoneMoment
    let viewModel: StreetsWalkedViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var playback: MilestonePlayback
    @State private var scene: MilestoneScene?
    @State private var drawing: MilestoneStageDrawing?
    @State private var map: LoadedMap?
    @State private var layout: MilestoneStageLayout?
    @State private var haptics = MilestoneHaptics()
    @State private var sharing: MilestoneShareItem?
    /// Reduce Motion: the screen fades in and out in place of the slide.
    @State private var isShown = false
    /// Nothing has moved for a while: the way out shows.
    @State private var isHoldLong = false
    /// This is the first new one: its resting screen asks about
    /// notifications (#280 PR 4, DS10).
    @State private var offersNotifications = false
    @State private var isOfferInView = false
    /// There are words below the fold.
    @State private var hasMoreWords = false
    @AccessibilityFocusState private var isTitleFocused: Bool

    init(moment: MilestoneMoment, viewModel: StreetsWalkedViewModel) {
        self.moment = moment
        self.viewModel = viewModel
        _playback = State(initialValue: MilestonePlayback(
            celebrates: moment.celebrates, hasLights: moment.countsTo != nil,
            isActive: { UIApplication.shared.applicationState == .active }
        ))
    }

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let layout = MilestoneStageLayout(
                size: CGSize(
                    width: proxy.size.width + insets.leading + insets.trailing,
                    height: proxy.size.height + insets.top + insets.bottom
                ),
                isCompact: verticalSizeClass == .compact,
                isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
            )
            TimelineView(.animation(paused: !playback.isPlaying)) { context in
                let time = isStill ? MilestoneMotion.atRest : playback.time(at: context.date)
                ZStack(alignment: .topLeading) {
                    MilestoneStage(
                        moment: moment, motion: playback.motion, time: time, layout: layout,
                        drawing: isRegionMapUp ? nil : drawing, maps: map?.key.layout == layout ? map?.images ?? [] : []
                    )
                    .offset(x: -insets.leading, y: -insets.top)
                    words(foot: playback.motion.foot(at: time), layout: layout, insets: insets)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                .contentShape(Rectangle())
                .onTapGesture { playback.finish() }
            }
            .overlay(alignment: .topTrailing) { holdClose }
            .onChange(of: layout, initial: true) { _, new in
                self.layout = new
                playback.isCompact = new.isCompact
                drawing = scene.map { MilestoneStageDrawing($0, layout: new) }
            }
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .background { FileSharePresenter(item: $sharing) { _, _ in } }
        .opacity(isShown || !reduceMotion ? 1 : 0)
        .presentationBackground(reduceMotion ? AnyShapeStyle(.clear) : AnyShapeStyle(Color(.systemBackground)))
        .task { withAnimation(.easeInOut(duration: 0.25)) { isShown = true } }
        // Restarted from the beginning each time the app comes back.
        .task(id: scenePhase == .active) { await play() }
        .task { await loadScene() }
        .task { offersNotifications = await viewModel.notifications?.offers(on: moment) ?? false }
        .onChange(of: offersNotifications && isOfferInView && playback.phase == .atRest, initial: true) { _, isUp in
            if isUp { viewModel.notifications?.didOffer() }
        }
        .onChange(of: playback.isPlaying) { _, isPlaying in
            if isPlaying { dropRegionMap() }
        }
        .task(id: MapTask(key: mapKey, isActive: scenePhase == .active)) { await loadMap() }
        .accessibilityAction(.escape) { close() }
    }

    private var isStill: Bool { !moment.celebrates || reduceMotion || isVoiceOverOn }

    /// Done and the escape gesture. One tapped on its way in ends the play
    /// first, so what was seen is kept.
    private func close() {
        playback.finish()
        guard reduceMotion else {
            dismiss()
            return
        }
        withAnimation(.easeInOut(duration: 0.25)) {
            isShown = false
        } completion: {
            dismiss()
        }
    }

    /// The way out while the place is still being read: it leaves without a
    /// play, so the celebration is there the next time.
    @ViewBuilder
    private var holdClose: some View {
        if isHoldLong, playback.phase == .waiting, !isStill {
            Button { close() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(.regularMaterial, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppCopy.dismissAction.copy.text)
            .accessibilityIdentifier("milestone.close")
            .padding(.trailing, 16)
            .padding(.top, 8)
        }
    }

    // MARK: Words and buttons

    private func words(foot: Double, layout: MilestoneStageLayout, insets: EdgeInsets) -> some View {
        HStack(spacing: 0) {
            if layout.isCompact {
                Color.clear.frame(width: layout.mapFrame.width - insets.leading).accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                if !layout.isCompact {
                    Color.clear.frame(height: layout.wordsTop - insets.top).accessibilityHidden(true)
                }
                ScrollView {
                    VStack(spacing: 16) {
                        text(foot: foot)
                        if offersNotifications { notifyRow(foot: foot) }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .defaultScrollAnchor(layout.isCompact ? .center : .top, for: .alignment)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentSize.height - geometry.visibleRect.maxY > 8
                } action: { _, hasMore in
                    hasMoreWords = hasMore
                }
                .overlay(alignment: .bottom) { moreWords.opacity(foot) }
                buttons
                    .opacity(foot)
                    .offset(y: 16 * (1 - foot))
                    .allowsHitTesting(foot > 0) // each ends the play first, so a tap on the way in counts
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
            }
        }
    }

    /// Words that go on below fade out over a chevron, so a cut line reads
    /// as more to scroll to and not as the end.
    @ViewBuilder
    private var moreWords: some View {
        if hasMoreWords {
            LinearGradient(
                colors: [Color(.systemBackground).opacity(0), Color(.systemBackground)],
                startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.7)
            )
            .frame(height: 56)
            .overlay(alignment: .bottom) {
                Image(systemName: "chevron.compact.down").font(.title2).foregroundStyle(.secondary)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func text(foot: Double) -> some View {
        VStack(spacing: 8) {
            Text(moment.title)
                .font(.display(.largeTitle))
                .accessibilityLabel(AppCopy.spokenPlaces(moment.title))
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($isTitleFocused)
                .accessibilityIdentifier("milestone.title")
            VStack(spacing: 4) {
                if let detail = moment.detail {
                    Text(detail).accessibilityIdentifier("milestone.detail")
                }
                Text(moment.date.text)
                    .accessibilityLabel(moment.date.spoken)
                    .accessibilityIdentifier("milestone.date")
            }
            .font(.body)
            .monospacedDigit()
            .opacity(foot)
            .offset(y: 16 * (1 - foot))
        }
        .foregroundStyle(.primary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func notifyRow(foot: Double) -> some View {
        MilestoneNotifyRow { isOfferInView = $0 } onNotify: {
            playback.finish()
            Task {
                await viewModel.notifications?.requestAccess()
                offersNotifications = false
                isTitleFocused = true
            }
        }
        .opacity(foot)
        .offset(y: 16 * (1 - foot))
        .allowsHitTesting(foot > 0)
    }

    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { buttonPair }
            VStack(spacing: 12) { buttonPair }
        }
        .controlSize(.large)
        .frame(maxWidth: 480)
    }

    @ViewBuilder
    private var buttonPair: some View {
        Button {
            playback.finish()
            sharing = MilestoneShareItem(moment)
        } label: {
            Text(AppCopy.ShareWalk.shareAction.copy.text).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .background(Color(.systemBackground), in: Capsule()) // its tint lets rays and coins through
        .accessibilityIdentifier("milestone.share")
        Button { close() } label: {
            Text(AppCopy.doneAction.copy.text).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("milestone.done")
    }

    // MARK: Playing

    private func play() async {
        guard scenePhase == .active else {
            playback.stop()
            return
        }
        playback.onLanding = { haptics.play() }
        playback.onPlayed = { viewModel.milestoneCelebrated(moment) }
        if moment.celebrates { haptics.prepare() }
        if isStill { isTitleFocused = true }
        isHoldLong = false
        Task {
            // Not for the moment a loaded place takes: it would only flash.
            try? await Task.sleep(for: .seconds(0.7))
            isHoldLong = true
        }
        await playback.play(isStill: isStill)
    }

}

// MARK: - The map behind

private extension MilestoneMomentView {
    /// What a map is for.
    struct MapKey: Equatable {
        let layout: MilestoneStageLayout
        let isDark: Bool
        /// Of the place itself, not of its whole region while the place is
        /// still being read.
        let isFitted: Bool
    }

    /// Asked again on return to the app, for a map lost on the way out.
    struct MapTask: Equatable {
        let key: MapKey?
        let isActive: Bool
    }

    struct LoadedMap {
        let key: MapKey
        /// The newest last, over the one it fades in on.
        let images: [UIImage]
    }

    /// The place's lines belong to its own map, not to its region's.
    var isRegionMapUp: Bool { map?.key.isFitted == false }

    /// Its own map is late or lost: its lines go on without one.
    func dropRegionMap() {
        if isRegionMapUp, drawing != nil { map = nil }
    }

    var mapKey: MapKey? {
        layout.map { MapKey(layout: $0, isDark: colorScheme == .dark, isFitted: drawing != nil) }
    }

    func loadScene() async {
        #if DEBUG
        if let delay = UITestFixtures.milestoneSceneDelay { try? await Task.sleep(for: .seconds(delay)) }
        #endif
        scene = await viewModel.matcher.milestoneScene(for: moment.milestone)
        if let scene, let layout { drawing = MilestoneStageDrawing(scene, layout: layout) }
        playback.drawing = scene == nil ? .none : .ready
        // Without the place, its region's map is the one there is.
        if scene == nil { playback.map = map == nil ? .none : .ready }
    }

    func loadMap() async {
        guard scenePhase == .active, let key = mapKey, map?.key != key else { return }
        let rect: MKMapRect
        if let drawing {
            rect = drawing.mapRect
            playback.map = .loading
        } else {
            // A loaded place comes before this map would.
            guard (try? await Task.sleep(for: .seconds(0.3))) != nil,
                  let region = moment.milestone.subject.regionID.flatMap({ RegionCatalog.shipped.region(id: $0) })
            else { return }
            rect = MilestoneStageDrawing.mapRect(fitting: .init(region.bounds), layout: key.layout)
        }
        let snapshotter = StreetsWalkedViewModel.milestoneSnapshotter(isDark: key.isDark)
        for _ in 0 ..< 2 {
            let snapshot = try? await snapshotter.snapshot(
                region: MKCoordinateRegion(rect), size: key.layout.mapFrame.size
            )
            guard !Task.isCancelled else { return }
            if let snapshot {
                let under = map?.key.layout == key.layout ? map?.images.suffix(1) ?? [] : []
                map = LoadedMap(key: key, images: under + [snapshot.image])
                if key.isFitted { playback.map = .ready }
                return
            }
        }
        if key.isFitted {
            playback.map = .none
            dropRegionMap()
        }
    }
}

extension View {
    /// Opens the screen for `moment`. With Reduce Motion the cover itself
    /// does not move, and the screen fades itself in and out.
    func milestoneCover(
        _ moment: Binding<MilestoneMoment?>, viewModel: StreetsWalkedViewModel?, onDismiss: @escaping () -> Void
    ) -> some View {
        modifier(MilestoneCover(moment: moment, viewModel: viewModel, onDismiss: onDismiss))
    }
}

/// The cover is on a view of its own: other animations in the same update
/// (the card leaving) would otherwise slide it up under Reduce Motion.
private struct MilestoneCover: ViewModifier {
    @Binding var moment: MilestoneMoment?
    let viewModel: StreetsWalkedViewModel?
    let onDismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.background {
            Color.clear
                .fullScreenCover(item: $moment, onDismiss: onDismiss) { moment in
                    if let viewModel { MilestoneMomentView(moment: moment, viewModel: viewModel) }
                }
                .transaction { if reduceMotion { $0.disablesAnimations = true } }
        }
    }
}
