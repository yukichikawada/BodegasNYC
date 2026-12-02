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
    ///
    /// The status area over the button keeps the height of its tallest
    /// content in every state (each variant laid out hidden underneath), so
    /// a render starting, failing or landing never changes the bar's height:
    /// the picture's cap and the 200 pt rule read that height and must not
    /// move with it.
    func shareControls(_ page: RecapPage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                statusReservation
                status(page)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            shareButton(page)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Every status the bar can show, hidden: the area's height.
    private var statusReservation: some View {
        ZStack(alignment: .bottomLeading) {
            makingStatus(progress: 0)
            statusLine(AppCopy.Recap.noNewBlocks.copy.text)
            statusLine(AppCopy.RecapVideo.videoFailed.copy.text)
        }
        .hidden()
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func status(_ page: RecapPage) -> some View {
        if page.isMakingVideo {
            makingStatus(progress: session.video.progress)
        } else if let reason = shareReason(page) {
            statusLine(reason)
                .accessibilityIdentifier(page.canShare ? "recap.videoFailed" : "recap.noNewBlocks")
        }
    }

    private func makingStatus(progress: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .accessibilityHidden(true)
            statusLine(AppCopy.RecapVideo.makingVideo.withTrailingEllipsis)
                .accessibilityIdentifier("recap.makingVideo")
        }
    }

    private func statusLine(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func shareButton(_ page: RecapPage) -> some View {
        let video = session.video
        if page.isMakingVideo {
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

    /// The line above Share Video: a month with no new block (D3), else the
    /// failed render's line for this request.
    private func shareReason(_ page: RecapPage) -> String? {
        if page.phase == .ready, !page.month.hasNewBlocks { return AppCopy.Recap.noNewBlocks.copy.text }
        if session.video.hasFailed(page.request) { return AppCopy.RecapVideo.videoFailed.copy.text }
        return nil
    }
}

/// Share Video's VoiceOver (DS5, DS7): the failure line announced once;
/// "Video ready." only when focus was on Cancel while the video was made
/// (the maker keeps that, since landing removes Cancel and clears the focus
/// in the same update); focus back on Share Video when the share sheet
/// closes.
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
            .onChange(of: focus.wrappedValue) { _, focused in
                video.cancelFocusChanged(isOnCancel: focused == .cancel)
            }
            .onChange(of: video.readyAnnouncements) {
                AccessibilityNotification.Announcement(AppCopy.RecapVideo.videoReady.copy.text).post()
            }
            .onChange(of: video.shareClosedCount) {
                focus.wrappedValue = .share
            }
    }
}
