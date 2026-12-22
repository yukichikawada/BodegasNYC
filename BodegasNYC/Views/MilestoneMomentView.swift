import MapKit
import SwiftUI

/// A big milestone, full screen (#280 PR 3, design DS2, DS3): the app's
/// second authored moment. It opens only from a tap, on the map's card or on
/// a row of the milestones list.
///
/// The first time it celebrates: a place's blocks light up outward from the
/// first one walked and a counter runs up to its share (DS3), then the medal
/// comes in from the distance spinning and lands in a burst of coins on
/// turning rays, with the haptic (DS2). A tap anywhere goes straight to the
/// end. It ends on the medal, the name in the display register, the count,
/// the date, Share and Done, which is all there is under Reduce Motion, for
/// VoiceOver and every later time (DS2, DS11).
///
/// The name is there from the first frame; the map gets half a second, then
/// everything starts without it (DS9).
struct MilestoneMomentView: View {
    let moment: MilestoneMoment
    let viewModel: StreetsWalkedViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    enum Phase: Equatable {
        case waiting
        case playing(since: Date)
        case atRest
    }

    @State private var phase = Phase.waiting
    @State private var motion: MilestoneMotion
    @State private var scene: MilestoneScene?
    @State private var drawing: MilestoneStageDrawing?
    @State private var map: UIImage?
    @State private var layout: MilestoneStageLayout?
    @State private var haptics = MilestoneHaptics()
    @State private var isMarked = false
    @State private var sharing: MilestoneShareItem?
    @AccessibilityFocusState private var isTitleFocused: Bool

    init(moment: MilestoneMoment, viewModel: StreetsWalkedViewModel) {
        self.moment = moment
        self.viewModel = viewModel
        // Dark from the first frame: `play` turns the lights off only when
        // there is nothing to light.
        _motion = State(initialValue: MilestoneMotion(hasLights: moment.countsTo != nil))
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
            TimelineView(.animation(paused: !isPlaying)) { context in
                let time = time(at: context.date)
                ZStack(alignment: .topLeading) {
                    MilestoneStage(
                        moment: moment, motion: motion, time: time, layout: layout, drawing: drawing, map: map
                    )
                    .offset(x: -insets.leading, y: -insets.top)
                    words(foot: motion.foot(at: time), layout: layout, topInset: insets.top)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                .contentShape(Rectangle())
                .onTapGesture { finish() }
            }
            .onChange(of: layout, initial: true) { _, new in
                self.layout = new
                drawing = scene.map { MilestoneStageDrawing($0, layout: new) }
            }
        }
        .background(Color(.secondarySystemBackground).ignoresSafeArea())
        .background { FileSharePresenter(item: $sharing) { _, _ in } }
        .task { await play() }
        .task { await loadScene() }
        .task(id: MapKey(layout: layout, hasScene: drawing != nil, isDark: colorScheme == .dark)) { await loadMap() }
        .accessibilityAction(.escape) { dismiss() }
    }

    private var isPlaying: Bool { if case .playing = phase { true } else { false } }

    private var isStill: Bool { !moment.celebrates || reduceMotion || isVoiceOverOn }

    /// Seconds in; before the start nothing has moved, and at rest all has.
    private func time(at date: Date) -> Double {
        switch phase {
        case .waiting: isStill ? MilestoneMotion.atRest : 0
        case .playing(let start): max(0, date.timeIntervalSince(start))
        case .atRest: MilestoneMotion.atRest
        }
    }

    // MARK: Words and buttons

    private func words(foot: Double, layout: MilestoneStageLayout, topInset: CGFloat) -> some View {
        let medalBottom = layout.medalCenter.y + layout.medalDiameter / 2 - topInset
        return HStack(spacing: 0) {
            if layout.isCompact { Color.clear.frame(width: layout.compactTextInset).accessibilityHidden(true) }
            VStack(spacing: 16) {
                if !layout.isCompact { Color.clear.frame(height: medalBottom + 12).accessibilityHidden(true) }
                ScrollView {
                    text(foot: foot)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .defaultScrollAnchor(layout.isCompact ? .center : .top, for: .alignment)
                buttons
                    .opacity(foot)
                    .offset(y: 16 * (1 - foot))
                    .allowsHitTesting(foot > 0)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
            }
        }
    }

    private func text(foot: Double) -> some View {
        VStack(spacing: 8) {
            Text(moment.title)
                .font(.display(.largeTitle))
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
        Button { sharing = MilestoneShareItem(moment) } label: {
            Text(AppCopy.ShareWalk.shareAction.copy.text).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("milestone.share")
        Button { dismiss() } label: {
            Text(AppCopy.doneAction.copy.text).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("milestone.done")
    }

    // MARK: Playing

    /// The celebration from start to rest, or rest at once.
    private func play() async {
        guard !isStill else {
            phase = .atRest
            if moment.celebrates {
                haptics.prepare()
                haptics.play()
                mark()
            }
            isTitleFocused = true
            return
        }
        haptics.prepare()
        let deadline = ContinuousClock.now + MilestoneMotion.longestWait
        while ContinuousClock.now < deadline, drawing == nil || map == nil {
            guard await pause(0.05) else { return }
        }
        guard phase == .waiting else { return }
        motion.hasLights = moment.countsTo != nil && drawing != nil && layout?.isCompact == false
        phase = .playing(since: .now)
        guard await pause(motion.landing), isPlaying else { return }
        haptics.play()
        guard await pause(motion.rest - motion.landing), isPlaying else { return }
        mark()
        guard await pause(motion.end - motion.rest), isPlaying else { return }
        phase = .atRest
    }

    /// False when the screen went away meanwhile.
    private func pause(_ seconds: Double) async -> Bool {
        (try? await Task.sleep(for: .seconds(seconds))) != nil
    }

    /// A tap while it plays: to the end, which counts as played.
    private func finish() {
        guard phase != .atRest else { return }
        phase = .atRest
        mark()
    }

    private func mark() {
        guard moment.celebrates, !isMarked else { return }
        isMarked = true
        viewModel.milestoneCelebrated(moment)
    }

    // MARK: The map behind

    private struct MapKey: Equatable {
        let layout: MilestoneStageLayout?
        let hasScene: Bool
        let isDark: Bool
    }

    private func loadScene() async {
        scene = await viewModel.matcher.milestoneScene(for: moment.milestone)
        if let scene, let layout { drawing = MilestoneStageDrawing(scene, layout: layout) }
    }

    private func loadMap() async {
        guard let layout, let drawing else { return }
        let snapshotter = StreetsWalkedViewModel.milestoneSnapshotter(isDark: colorScheme == .dark)
        let snapshot = try? await snapshotter.snapshot(region: MKCoordinateRegion(drawing.mapRect), size: layout.size)
        if !Task.isCancelled, let snapshot { map = snapshot.image }
    }
}
