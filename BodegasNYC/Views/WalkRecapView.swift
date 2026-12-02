import SwiftUI
import UIKit

/// Your Walks' Recap tab (#221 PR 1, design DS3 to DS5, DS7): a month of
/// walking played back over its map.
///
/// One scroll on the sheet's opaque `systemGroupedBackground`, at the 16 pt
/// inset: the month row (Deli Green 44 pt chevrons either side of the month
/// in `.headline`, header trait), the picture (the renderer's map only,
/// 360:424, 12 pt radius, on `secondarySystemBackground`, always dark while
/// the sheet follows the phone; capped so the month row, labels and play
/// row stay on screen with it, never under 200 pt, the page scrolling when
/// the screen leaves less), the labels (`.headline` over `.subheadline`,
/// monospaced digits, one line each reserved, two from `.accessibility1`,
/// so Play never moves; the estimate line in `.footnote` `textMuted`), and
/// the play row (a 44 pt `play.fill` / `pause.fill` in the tint, then the
/// system `Slider`, one stop per step). Compact height puts the picture
/// leading at the height the screen gives and the rest in a trailing
/// column; accessibility sizes keep one column.
///
/// VoiceOver: the picture, the labels and the slider are one adjustable
/// element, "Day", stepping one step and pausing; Play is its own button.
/// Nothing is announced per day; the totals are announced once when
/// playback ends, and a failure once.
///
/// Under the play row (PR 2, DS3 items 5 and 6, DS5, DS8): the privacy
/// lines, then Share Video in a bottom `safeAreaInset` on the same ground,
/// at the end of the scroll when the pinned bar would leave under 200 pt
/// to read (`WalkRecapView+Share.swift`).
struct WalkRecapView: View {
    let recap: WalkRecap
    let session: WalkRecapSession

    @Environment(\.recapBodegas) private var bodegas
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.displayScale) private var displayScale
    /// Everything but the picture in the one-column layout, measured, so
    /// the picture's cap leaves it on screen.
    @State private var columnChrome: CGFloat = 0
    @State private var monthRowHeight: CGFloat = 0
    /// Play Recap under VoiceOver opens on the totals with focus on "Day" (#221 DS6).
    @AccessibilityFocusState private var isDayFocused: Bool
    /// Share Video's bar, measured for the 200 pt rule.
    @State var shareBarHeight: CGFloat = 0
    /// VoiceOver on Share Video or Cancel (DS5, DS7).
    @AccessibilityFocusState var shareFocus: ShareFocus?

    static let pageInset: CGFloat = 16
    static let minimumPictureHeight: CGFloat = 200
    static let aspect = WalkRecapRenderer.mapSize.width / WalkRecapRenderer.mapSize.height

    var body: some View {
        let month = recap.month(recap.listed(session.selected))
        let request = WalkRecapRequest(month: month, historyVersion: recap.history.version, userID: bodegas.userID)
        let phase = session.state.phase(for: request)
        let picture = session.state.readyPicture(for: request)
        let text = month.text(session.playback.presentation, bodegasAdded: picture?.bodegasAdded ?? 0)
        let page = RecapPage(
            month: month,
            request: request,
            phase: phase,
            picture: picture,
            text: text,
            isMakingVideo: session.video.isMaking(request)
        )
        GeometryReader { proxy in
            Group {
                if verticalSizeClass == .compact, !dynamicTypeSize.isAccessibilitySize {
                    landscape(page, size: proxy.size)
                } else {
                    portrait(page, size: proxy.size)
                }
            }
            .task(id: DrawKey(
                pictureID: picture?.id,
                presentation: session.playback.presentation,
                scale: Self.drawScale(width: pictureSize(page, in: proxy.size).width, displayScale: displayScale)
            )) {
                guard let picture else { return }
                let scale = Self.drawScale(width: pictureSize(page, in: proxy.size).width, displayScale: displayScale)
                await session.draw(picture, session.playback.presentation, text: text, scale: scale)
            }
        }
        .background(Color(.systemGroupedBackground))
        .task(id: MakeKey(request: request, attempt: session.state.attempt)) {
            await session.make(request, month: month, history: recap.history, bodegas: bodegas)
        }
        // A new request (a month, a history version, a sign-in or sign-out,
        // the rollover) cancels what is in flight and pauses playback (E5, E9).
        .onChange(of: request) {
            session.playback.pause()
            session.video.requestChanged(to: request)
        }
        .onChange(of: TimelineKey(month: month.month, days: month.dayCount), initial: true) {
            session.show(month)
        }
        .onChange(of: phase) { old, new in
            if old != new, new == .failed {
                AccessibilityNotification.Announcement(AppCopy.ShareWalk.pictureFailed.copy.text).post()
            }
        }
        .onChange(of: session.playback.finishCount) {
            AccessibilityNotification.Announcement(
                month.text(.totals, bodegasAdded: picture?.bodegasAdded ?? 0).spokenValue
            ).post()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { session.playback.pause() }
            if phase == .background { session.video.leftForeground() }
        }
        .modifier(RecapShareAnnouncements(page: page, video: session.video, focus: $shareFocus))
        .onChange(of: AutoplayKey(month: month.month, phase: phase), initial: true) {
            // The month-end card's Play Recap (#221 DS6).
            if session.autoplayIfReady(month, phase: phase) == .focusDay { isDayFocused = true }
        }
        .onDisappear {
            session.playback.pause()
            session.dropAutoplay()
            // Leaving the tab or the sheet cancels a render (DS5: no line).
            session.video.cancel()
        }
    }

    private struct AutoplayKey: Equatable {
        let month: RecapMonth
        let phase: WalkRecapState.Phase
    }

    /// What one render of the page shows.
    struct RecapPage {
        let month: WalkRecapMonth
        let request: WalkRecapRequest
        let phase: WalkRecapState.Phase
        let picture: WalkRecapPicture?
        let text: WalkRecapText
        /// Share Video is making this request's video (DS5).
        let isMakingVideo: Bool

        /// The month can be played and shared: ready, with a new block
        /// (design D3).
        var canShare: Bool { phase == .ready && month.hasNewBlocks }
        /// Play and the slider: as `canShare`, and not while the video is
        /// made (DS5).
        var canPlay: Bool { canShare && !isMakingVideo }
    }

    private struct MakeKey: Hashable {
        let request: WalkRecapRequest
        let attempt: Int
    }

    private struct DrawKey: Hashable {
        let pictureID: Int?
        let presentation: WalkRecapPresentation
        let scale: CGFloat
    }

    private struct TimelineKey: Equatable {
        let month: RecapMonth
        let days: Int
    }

    /// The picture's pixels per point: its width on screen at the display's
    /// scale, in quarter steps so a layout pass does not redraw it.
    static func drawScale(width: CGFloat, displayScale: CGFloat) -> CGFloat {
        let scale = width / WalkRecapRenderer.mapSize.width * displayScale
        return max(1, (scale * 4).rounded(.up) / 4)
    }

    // MARK: Layouts

    private func portrait(_ page: RecapPage, size: CGSize) -> some View {
        let pinsBar = StreetsWalkedIntro.pinsButtonBar(availableHeight: size.height, barHeight: shareBarHeight)
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Measured without the privacy lines: the picture's cap
                // keeps the month row, labels and play row on screen (DS3).
                VStack(alignment: .leading, spacing: 12) {
                    monthRow(page.month)
                    dayGroup(page, pictureSize: pictureSize(page, in: size), stacked: true)
                }
                .padding([.horizontal, .top], Self.pageInset)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    let chrome = max(0, height + Self.pageInset - pictureSize(page, in: size).height)
                    // Whole points only: the picture's height follows this
                    // and the pinned bar's, and sub-point changes between
                    // the two would lay the page out forever.
                    if abs(chrome - columnChrome) >= 1 { columnChrome = chrome.rounded(.up) }
                }
                lines(page)
                    .padding(.horizontal, Self.pageInset)
                if !pinsBar {
                    shareControls(page)
                        .padding(.horizontal, Self.pageInset)
                }
            }
            .padding(.bottom, Self.pageInset)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinsBar {
                shareControls(page)
                    .padding(.horizontal, Self.pageInset)
                    .padding(.top, 12)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity)
                    .background(Color(.systemGroupedBackground))
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if abs(height - shareBarHeight) >= 1 { shareBarHeight = height.rounded(.up) }
                    }
            }
        }
    }

    /// Compact height (DS3): the month row over the picture, leading, and
    /// the labels and play row in a trailing column, the lines under it
    /// (outside the "Day" element, so VoiceOver reads them). The page scrolls
    /// when the trailing column outgrows the screen (large text in
    /// landscape).
    private func landscape(_ page: RecapPage, size: CGSize) -> some View {
        let picture = pictureSize(page, in: size)
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                monthRow(page.month)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { monthRowHeight = $0 }
                dayGroup(page, pictureSize: picture, stacked: false)
                // Under the trailing column, outside the "Day" element: the
                // privacy lines, then Share Video (DS3's trailing column).
                VStack(alignment: .leading, spacing: 16) {
                    lines(page)
                    shareControls(page)
                }
                .padding(.leading, picture.width + Self.pageInset)
            }
            .padding(.horizontal, Self.pageInset)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// The picture's size (DS3): the page width at 360:424, its height
    /// capped so the rest of the column stays on screen, never under 200
    /// pt; in compact height, the height the screen gives.
    private func pictureSize(_ page: RecapPage, in size: CGSize) -> CGSize {
        let width = max(size.width - 2 * Self.pageInset, 1)
        let natural = width / Self.aspect
        let height: CGFloat
        if verticalSizeClass == .compact, !dynamicTypeSize.isAccessibilitySize {
            height = max(Self.minimumPictureHeight, size.height - monthRowHeight - 8 - 16)
            return CGSize(width: min(height * Self.aspect, width / 2), height: min(height, width / 2 / Self.aspect))
        }
        let pinsBar = StreetsWalkedIntro.pinsButtonBar(availableHeight: size.height, barHeight: shareBarHeight)
        let available = size.height - columnChrome - (pinsBar ? shareBarHeight : 0)
        height = min(natural, max(Self.minimumPictureHeight, available))
        return CGSize(width: height * Self.aspect, height: height)
    }

    // MARK: Parts

    /// Chevrons either side of the month (DS3): disabled at the ends, both
    /// with one month.
    private func monthRow(_ month: WalkRecapMonth) -> some View {
        HStack(spacing: 0) {
            chevron("chevron.left", label: .previousMonth, to: recap.previous(of: month.month))
            Text(AppCopy.recapMonthTitle(month.month, isCurrent: month.isCurrent).text)
                .font(.headline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("recap.month")
            chevron("chevron.right", label: .nextMonth, to: recap.next(of: month.month))
        }
    }

    private func chevron(_ symbol: String, label: AppCopy.Recap, to month: RecapMonth?) -> some View {
        Button {
            if let month { session.select(month) }
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .tint(.accentColor)
        .disabled(month == nil || session.video.making != nil)
        .accessibilityLabel(label.copy.text)
    }

    /// The picture, the labels and the play row: one adjustable "Day"
    /// element while the picture is ready (DS7), with Play laid over its
    /// slot as its own button.
    private func dayGroup(_ page: RecapPage, pictureSize: CGSize, stacked: Bool) -> some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 12) {
                    picturePanel(page, size: pictureSize)
                        .frame(maxWidth: .infinity)
                    labels(page)
                    playRow(page)
                }
            } else {
                HStack(alignment: .top, spacing: Self.pageInset) {
                    picturePanel(page, size: pictureSize)
                    VStack(alignment: .leading, spacing: 12) {
                        labels(page)
                        playRow(page)
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        }
        .modifier(RecapDayElement(
            isActive: page.phase == .ready,
            value: page.text.spokenValue,
            isAdjustable: page.canPlay,
            step: { session.playback.step(by: $0) }
        ))
        .accessibilityFocused($isDayFocused)
        .overlayPreferenceValue(RecapPlaySlot.self) { anchor in
            GeometryReader { proxy in
                if let anchor {
                    let slot = proxy[anchor]
                    playButton(page).position(x: slot.midX, y: slot.midY)
                }
            }
        }
    }
}

/// Where Play sits in the play row, so the button can be laid over the
/// "Day" element as its own button.
struct RecapPlaySlot: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// The picture, labels and slider as one adjustable "Day" element while
/// the picture is ready (DS7, Rewind's pattern); before that, the panel's
/// spinner line, failure line and Retry read on their own. A month with no
/// new block is one element with its totals and no adjustable action.
private struct RecapDayElement: ViewModifier {
    let isActive: Bool
    let value: String
    let isAdjustable: Bool
    let step: (Int) -> Void

    func body(content: Content) -> some View {
        if isActive, isAdjustable {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(AppCopy.Recap.day.copy.text)
                .accessibilityValue(value)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: step(1)
                    case .decrement: step(-1)
                    @unknown default: break
                    }
                }
                .accessibilityIdentifier("recap.day")
        } else if isActive {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(AppCopy.Recap.day.copy.text)
                .accessibilityValue(value)
                .accessibilityIdentifier("recap.day")
        } else {
            content.accessibilityElement(children: .contain)
        }
    }
}
