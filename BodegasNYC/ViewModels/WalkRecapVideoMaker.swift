import Foundation
import Observation

/// The Recap tab's Share Video (#221 PR 2; eng E5, E10, E11, E15; design
/// DS5): makes the month's video for one request, then hands the file to
/// the share sheet.
///
/// The video belongs to the request it was made for (E5). A month change,
/// a new history version, a sign-in or sign-out, leaving the tab and Clear
/// History cancel a render in flight; the app leaving the foreground fails
/// it, with the failure line. Clear History also closes the share sheet.
/// A cancelled or failed render leaves no file. A cancelled share deletes
/// the file at once; a completed one leaves it for the destination and the
/// next sweep (before the next render, or at launch) removes it (E11), and
/// records `recap_video_shared` with no properties (E15).
@MainActor
@Observable
final class WalkRecapVideoMaker {
    /// Writes one video; `WalkRecapVideo.write` outside tests.
    typealias Writer = @Sendable (
        WalkRecapScene, WalkRecapMonth, Int, URL, @escaping @Sendable (Double) -> Void
    ) async throws -> Void

    /// What the share sheet is handed: the request's file and its title.
    nonisolated struct Share: Equatable, FileShareItem {
        let request: WalkRecapRequest
        let file: URL

        var activityItems: [Any] { [file] }
    }

    /// The request whose video is being made, while it is.
    private(set) var making: WalkRecapRequest?
    /// The share of frames written, 0 to 1, for the determinate bar.
    private(set) var progress: Double = 0
    /// The request whose last render failed: the line shows for it only.
    private(set) var failed: WalkRecapRequest?
    /// The file on the share sheet, while it is up.
    var sharing: Share?
    /// Bumped when the share sheet closes, so VoiceOver focus returns to
    /// Share Video (DS5).
    private(set) var shareClosedCount = 0
    /// Bumped when a video lands while VoiceOver was on Cancel: the one
    /// "Video ready." announcement (DS7).
    private(set) var readyAnnouncements = 0

    @ObservationIgnored private let root: URL
    @ObservationIgnored private let writer: Writer
    @ObservationIgnored private let recordShared: () -> Void
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The job in flight; a result for any other job is dropped.
    @ObservationIgnored private var job: UUID?
    /// VoiceOver is on Cancel, as last reported while a render was in
    /// flight. Kept here because landing removes Cancel, and the focus
    /// state clears with it in the same update.
    @ObservationIgnored private var cancelFocused = false
    /// The share Clear History closed: the presenter's late report of that
    /// sheet closing changes nothing.
    @ObservationIgnored private var clearedShare: Share?

    init(
        root: URL = WalkRecapVideoFiles.defaultRoot,
        writer: @escaping Writer = { scene, month, bodegas, url, progress in
            try await WalkRecapVideo.write(scene, month: month, bodegasAdded: bodegas, to: url, progress: progress)
        },
        recordShared: @escaping () -> Void = {}
    ) {
        self.root = root
        self.writer = writer
        self.recordShared = recordShared
    }

    func isMaking(_ request: WalkRecapRequest) -> Bool { making == request }
    func hasFailed(_ request: WalkRecapRequest) -> Bool { failed == request }

    /// Share Video was tapped (DS5): sweeps earlier videos, then makes the
    /// whole month's (DS4: wherever the thumb is) for `request`, off the
    /// main actor, and puts it on the share sheet.
    func start(_ request: WalkRecapRequest, picture: WalkRecapPicture, month: WalkRecapMonth) {
        guard making == nil, sharing == nil, picture.request == request else { return }
        failed = nil
        WalkRecapVideoFiles.sweep(root)
        let file: URL
        do {
            file = try WalkRecapVideoFiles.makeFile(named: AppCopy.recapVideoTitle(month).text, in: root)
        } catch {
            failed = request
            return
        }
        let job = UUID()
        self.job = job
        making = request
        progress = 0
        cancelFocused = false
        let writer = writer
        let scene = picture.scene
        let bodegas = picture.bodegasAdded
        // Held strongly for the render only: the task ends with it.
        task = Task {
            do {
                try await writer(scene, month, bodegas, file) { share in
                    Task { @MainActor in self.progressed(share, job: job) }
                }
                landed(file, for: request, job: job)
            } catch {
                WalkRecapVideoFiles.discard(file)
                ended(job: job, failed: error is CancellationError ? nil : request)
            }
        }
    }

    /// Cancel while making (DS5: back to ready, no line). The writer
    /// deletes its file as it stops.
    func cancel() {
        guard making != nil else { return }
        task?.cancel()
        job = nil
        making = nil
        progress = 0
        cancelFocused = false
    }

    /// The tab's request is now `request` (E5): a render for another one is
    /// cancelled, and another request's failure line is forgotten.
    func requestChanged(to request: WalkRecapRequest) {
        if let making, making != request { cancel() }
        if let failed, failed != request { self.failed = nil }
    }

    /// The app left the foreground mid-render: a failure, with its line
    /// (E10, DS5).
    func leftForeground() {
        guard let making else { return }
        cancel()
        failed = making
    }

    /// Clear History (DS5): cancels a render and closes the share sheet,
    /// deleting its file.
    func historyCleared() {
        cancel()
        failed = nil
        if let sharing {
            clearedShare = sharing
            self.sharing = nil
            WalkRecapVideoFiles.discard(sharing.file)
        }
    }

    /// Where VoiceOver is in the bar: counts only while a render is in
    /// flight, so the focus clearing as Cancel goes away does not.
    func cancelFocusChanged(isOnCancel: Bool) {
        guard making != nil else { return }
        cancelFocused = isOnCancel
    }

    /// The share sheet closed. Completed: one `recap_video_shared`, and the
    /// file stays for the destination until the next sweep. Cancelled (or
    /// closed by Clear History): the file goes now.
    /// The sheet Clear History closed reports back as a cancel: nothing
    /// more happens, and focus stays where it is (Share Video is gone).
    func shareFinished(_ share: Share, completed: Bool) {
        if clearedShare == share {
            clearedShare = nil
            return
        }
        if sharing == share { sharing = nil }
        if completed {
            WalkRecapVideoFiles.markDone(share.file)
            recordShared()
        } else {
            WalkRecapVideoFiles.discard(share.file)
        }
        shareClosedCount += 1
    }

    /// Waits for the job in flight (tests).
    func waitForJob() async {
        await task?.value
    }

    private func progressed(_ share: Double, job: UUID) {
        guard self.job == job else { return }
        progress = share
    }

    private func landed(_ file: URL, for request: WalkRecapRequest, job: UUID) {
        guard self.job == job else {
            WalkRecapVideoFiles.discard(file)
            return
        }
        self.job = nil
        making = nil
        progress = 1
        if cancelFocused { readyAnnouncements += 1 }
        cancelFocused = false
        WalkRecapVideoFiles.markLive(file)
        sharing = Share(request: request, file: file)
    }

    private func ended(job: UUID, failed request: WalkRecapRequest?) {
        guard self.job == job else { return }
        self.job = nil
        making = nil
        progress = 0
        failed = request
    }
}
