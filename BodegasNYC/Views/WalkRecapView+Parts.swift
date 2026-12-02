import SwiftUI
import UIKit

// The Recap tab's picture panel, labels, play row and lines (#221 DS3, DS5).
extension WalkRecapView {
    func picturePanel(_ page: RecapPage, size: CGSize) -> some View {
        let isCurrent = session.shown?.pictureID == page.picture?.id && page.picture != nil
        return ZStack {
            Color(.secondarySystemBackground)
            if let shown = session.shown, page.phase != .failed {
                Image(uiImage: shown.image)
                    .resizable()
                    .scaledToFit()
                    .opacity(isCurrent ? 1 : 0.4)
            }
            switch page.phase {
            case .making:
                VStack(spacing: 8) {
                    ProgressView()
                    Text(AppCopy.ShareWalk.makingPicture.withTrailingEllipsis)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                }
                .accessibilityElement(children: .combine)
            case .failed:
                VStack(spacing: 12) {
                    Text(AppCopy.ShareWalk.pictureFailed.copy.text)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(AppCopy.retryAction.copy.text) { session.retry() }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("recap.retry")
                }
                .padding(16)
            case .ready:
                EmptyView()
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier("recap.picture")
    }

    /// Title over detail (DS3), each reserving its lines so Play never
    /// moves, and every line free to wrap at any size (DS7).
    func labels(_ page: RecapPage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topLeading) {
                reservedHeight
                Text(page.text.title).fixedSize(horizontal: false, vertical: true)
            }
            .font(.headline)
            ZStack(alignment: .topLeading) {
                reservedHeight
                Text(page.text.detail).fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline)
            .foregroundStyle(.primary)
            if page.month.isEstimate {
                Text(AppCopy.ShareWalk.estimate.copy.text)
                    .font(.footnote)
                    .foregroundStyle(Color.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var reservedHeight: some View {
        Text(verbatim: dynamicTypeSize >= .accessibility1 ? "0\n0" : "0").hidden()
    }

    /// Play's slot, then the slider (DS3): one stop per step; dragging
    /// pauses. Disabled until the picture is ready, and for a month with no
    /// new block.
    func playRow(_ page: RecapPage) -> some View {
        let playback = session.playback
        let days = Double(page.month.dayCount)
        let position = Binding<Double>(
            get: { Double(playback.showsTotals ? playback.timeline.days : playback.stop) },
            set: { playback.scrub(to: Int($0.rounded())) }
        )
        return HStack(spacing: 8) {
            Color.clear
                .frame(width: 44, height: 44)
                .anchorPreference(key: RecapPlaySlot.self, value: .bounds) { $0 }
            Slider(value: position, in: 0 ... max(days, 1), step: 1) { editing in
                if editing { playback.pause() }
            }
            .disabled(!page.canPlay)
            .accessibilityHidden(page.phase != .ready)
            .accessibilityIdentifier("recap.slider")
        }
    }

    func playButton(_ page: RecapPage) -> some View {
        let isPlaying = session.playback.isPlaying
        return Button {
            session.togglePlay(page.month.month)
        } label: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.title2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .tint(.accentColor)
        .disabled(!page.canPlay)
        .accessibilityLabel((isPlaying ? AppCopy.Recap.pause : .play).copy.text)
        .accessibilityHint(AppCopy.Recap.playHint.copy.text)
        .accessibilityIdentifier("recap.play")
    }

    /// The privacy lines after the play row, before Share Video in reading
    /// order (DS3 item 5, DS8): line 2's second sentence only when the
    /// month has a bodega you added. A month with no new block says why
    /// nothing plays directly above the button (`shareControls`).
    func lines(_ page: RecapPage) -> some View {
        let lines = AppCopy.recapVideoPrivacyLines(hasBodegasAdded: (page.picture?.bodegasAdded ?? 0) > 0)
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(lines, id: \.text) { line in
                Text(line.text)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("recap.privacy")
    }
}
