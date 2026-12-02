import SwiftUI

// Share Video (#221 PR 2, design DS3 item 6, DS5, DS7): the bottom bar's
// line, progress and button.
extension WalkRecapView {
    /// Which of the bar's buttons VoiceOver is on.
    enum ShareFocus: Hashable {
        case share
        case cancel
    }

    /// The bar (DS5). While the video is made: a determinate linear bar over
    /// "Making the video…" and a `.bordered` Cancel. Otherwise the line
    /// directly above the button when there is one (a month with no new
    /// block, the failed render's line), then Share Video,
    /// `.borderedProminent`, `.controlSize(.large)`, full width; its hint is
    /// the no-new-blocks line when that disables it, else "Shares the whole
    /// month."
    @ViewBuilder
    func shareControls(_ page: RecapPage) -> some View {
        let video = session.video
        VStack(alignment: .leading, spacing: 8) {
            if page.isMakingVideo {
                ProgressView(value: video.progress)
                    .progressViewStyle(.linear)
                    .accessibilityHidden(true)
                Text(AppCopy.RecapVideo.makingVideo.withTrailingEllipsis)
                    .font(.footnote)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("recap.makingVideo")
                Button {
                    video.cancel()
                } label: {
                    Text(AppCopy.cancelAction.copy.text).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityFocused($shareFocus, equals: .cancel)
                .accessibilityIdentifier("recap.cancelVideo")
            } else {
                let reason = shareReason(page)
                if let reason {
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(page.canShare ? "recap.videoFailed" : "recap.noNewBlocks")
                }
                Button {
                    session.shareVideo(page.request, month: page.month)
                } label: {
                    Text(AppCopy.RecapVideo.shareVideo.copy.text).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!page.canShare || video.sharing != nil)
                .accessibilityHint(
                    page.phase == .ready && !page.month.hasNewBlocks
                        ? AppCopy.Recap.noNewBlocks.copy.text
                        : AppCopy.RecapVideo.shareVideoHint.copy.text
                )
                .accessibilityFocused($shareFocus, equals: .share)
                .accessibilityIdentifier("recap.shareVideo")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The line above Share Video: a month with no new block (D3), else the
    /// failed render's line for this request.
    private func shareReason(_ page: RecapPage) -> String? {
        if page.phase == .ready, !page.month.hasNewBlocks { return AppCopy.Recap.noNewBlocks.copy.text }
        if session.video.hasFailed(page.request) { return AppCopy.RecapVideo.videoFailed.copy.text }
        return nil
    }
}

/// Share Video's VoiceOver (DS5, DS7): the failure line announced once;
/// "Video ready." only when focus was on Cancel as the video landed; focus
/// back on Share Video when the share sheet closes.
struct RecapShareAnnouncements: ViewModifier {
    let page: WalkRecapView.RecapPage
    let video: WalkRecapVideoMaker
    let focus: AccessibilityFocusState<WalkRecapView.ShareFocus?>.Binding

    func body(content: Content) -> some View {
        content
            .onChange(of: video.hasFailed(page.request)) { _, failed in
                if failed {
                    AccessibilityNotification.Announcement(AppCopy.RecapVideo.videoFailed.copy.text).post()
                }
            }
            .onChange(of: video.sharing?.file) { _, file in
                guard file != nil, focus.wrappedValue == .cancel else { return }
                AccessibilityNotification.Announcement(AppCopy.RecapVideo.videoReady.copy.text).post()
            }
            .onChange(of: video.shareClosedCount) {
                focus.wrappedValue = .share
            }
    }
}
