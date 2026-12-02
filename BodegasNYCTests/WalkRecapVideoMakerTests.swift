//
//  WalkRecapVideoMakerTests.swift
//  BodegasNYCTests
//
//  Share Video's render and file (#221 PR 2; eng E5, E10, E11, E15; design
//  DS5; AC 6 as reworded by E11, AC 8): no file before the tap; cancel,
//  failure, a request change and leaving the foreground leave no file; a
//  cancelled share deletes the file at once; a completed share keeps it
//  until the next sweep and records the event once; Clear History closes
//  the share sheet. Each test has its own root under the temporary
//  directory; most stub the writer (the real one is WalkRecapVideoTests').
//

import Foundation
import Testing

@testable import BodegasNYC

/// A count shared with a stub's closures.
private final class RecapShareCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { lock.withLock { count } }

    func add() {
        lock.withLock { count += 1 }
    }
}

/// A writer stub: writes a partial file, then finishes, fails, or waits to
/// be cancelled, as told.
private struct StubWriter {
    enum Ending: Sendable {
        case finish
        case fail
        case waitForCancel
        /// Finishes even when cancelled (a late result).
        case finishIgnoringCancel
    }

    let ending: Ending
    let started = RecapShareCounter()

    var writer: WalkRecapVideoMaker.Writer {
        let ending = ending
        let started = started
        return { _, _, _, url, progress in
            try Data("partial".utf8).write(to: url)
            started.add()
            progress(0.5)
            switch ending {
            case .finish:
                return
            case .fail:
                throw WalkRecapVideo.WriterFailed(reason: "stub")
            case .waitForCancel:
                while true {
                    try Task.checkCancellation()
                    try await Task.sleep(for: .milliseconds(5))
                }
            case .finishIgnoringCancel:
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
}

@Suite
@MainActor
struct WalkRecapVideoMakerTests {
    private typealias R = WalkRecapTests

    private static let history = R.history()
    private static let october = WalkRecapMonth(month: R.october, history: history, today: R.nov5)
    private static let november = WalkRecapMonth(month: R.november, history: history, today: R.nov5)

    private static func request(_ month: WalkRecapMonth, version: Int = 1, user: UUID? = nil) -> WalkRecapRequest {
        WalkRecapRequest(month: month, historyVersion: version, userID: user)
    }

    private static func root() -> URL {
        URL.temporaryDirectory.appending(path: "WalkRecapVideoMakerTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    private static func picture(for request: WalkRecapRequest, month: WalkRecapMonth = october) async throws -> WalkRecapPicture {
        let layers = WalkRecapLayers.make(
            month: month, prefix: WalkRewindPrefix(history: history), grid: StreetFixtures.cornerGrid()
        )
        let snapshot = try await UITestFixtures.FlatWalkSnapshotter()
            .snapshot(region: layers.region, size: WalkRecapRenderer.mapSize)
        let scene = WalkRecapScene.make(layers: layers, snapshot: snapshot, bodegas: [])
        return WalkRecapPicture(id: 1, request: request, layers: layers, snapshot: snapshot, scene: scene, bodegasAdded: 0)
    }

    /// Every file under `root`.
    private static func files(_ root: URL) -> [URL] {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])
        return (enumerator?.allObjects as? [URL] ?? []).filter {
            (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
    }

    /// protects=E11's AC 6 and DS8's name: no file before the tap; the
    /// tap's video lands on the share sheet as `<root>/<uuid>/Walks, October
    /// 2026.mp4`; a cancelled share deletes it at once, records nothing and
    /// asks focus back to Share Video; fails_when=a file exists before the
    /// tap, the name differs, a cancelled share leaves the file, or a
    /// cancel is recorded; no_claim=the system sheet itself (UI test).
    @Test func aCancelledShareDeletesTheFileAtOnce() async throws {
        let root = Self.root()
        defer { try? FileManager.default.removeItem(at: root) }
        let stub = StubWriter(ending: .finish)
        let recorded = RecapShareCounter()
        let maker = WalkRecapVideoMaker(root: root, writer: stub.writer) { recorded.add() }
        let request = Self.request(Self.october)
        #expect(Self.files(root).isEmpty)

        maker.start(request, picture: try await Self.picture(for: request), month: Self.october)
        #expect(maker.isMaking(request))
        await maker.waitForJob()
        let share = try #require(maker.sharing)
        #expect(share.request == request)
        #expect(share.file.lastPathComponent == "Walks, October 2026.mp4")
        #expect(share.file.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL
            == root.standardizedFileURL)
        #expect(Self.files(root).count == 1)
        #expect(!maker.isMaking(request))

        maker.shareFinished(share, completed: false)
        #expect(maker.sharing == nil)
        #expect(!FileManager.default.fileExists(atPath: share.file.deletingLastPathComponent().path))
        #expect(recorded.value == 0)
        #expect(maker.shareClosedCount == 1)
    }

    /// protects=E11 and E15: a completed share keeps the file for the
    /// destination (even through a sweep while the sheet is up), records
    /// `recap_video_shared` once, and the next render's sweep, or the
    /// launch sweep, removes it; fails_when=the file is deleted while the
    /// sheet is up or as the sheet completes, survives the next sweep, or
    /// the event is not recorded exactly once; no_claim=the event's
    /// properties (TelemetryEventTests), a destination reading late.
    @Test func aCompletedShareKeepsTheFileUntilTheNextSweep() async throws {
        let root = Self.root()
        defer { try? FileManager.default.removeItem(at: root) }
        let stub = StubWriter(ending: .finish)
        let recorded = RecapShareCounter()
        let maker = WalkRecapVideoMaker(root: root, writer: stub.writer) { recorded.add() }
        let request = Self.request(Self.october)
        let picture = try await Self.picture(for: request)

        maker.start(request, picture: picture, month: Self.october)
        await maker.waitForJob()
        let share = try #require(maker.sharing)
        WalkRecapVideoFiles.sweep(root)
        #expect(FileManager.default.fileExists(atPath: share.file.path), "a sweep took the file on the sheet")

        maker.shareFinished(share, completed: true)
        #expect(FileManager.default.fileExists(atPath: share.file.path))
        #expect(recorded.value == 1)

        // The next render sweeps it.
        maker.start(request, picture: picture, month: Self.october)
        await maker.waitForJob()
        #expect(!FileManager.default.fileExists(atPath: share.file.path))
        let second = try #require(maker.sharing)
        maker.shareFinished(second, completed: true)
        #expect(recorded.value == 2)

        // So does the launch sweep.
        WalkRecapVideoFiles.sweep(root)
        #expect(Self.files(root).isEmpty)
    }

    /// protects=AC 8 and DS5 for Cancel: cancelling while making stops the
    /// writer, leaves no file and no line, and nothing reaches the share
    /// sheet; fails_when=a partial file stays, the failure line shows, or
    /// the share sheet opens after a cancel; no_claim=the real writer's own
    /// cleanup (WalkRecapVideoTests).
    @Test func cancelLeavesNoFileAndNoLine() async throws {
        let root = Self.root()
        defer { try? FileManager.default.removeItem(at: root) }
        let stub = StubWriter(ending: .waitForCancel)
        let maker = WalkRecapVideoMaker(root: root, writer: stub.writer)
        let request = Self.request(Self.october)
        maker.start(request, picture: try await Self.picture(for: request), month: Self.october)
        while stub.started.value == 0 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(Self.files(root).count == 1)

        maker.cancel()
        #expect(!maker.isMaking(request))
        await maker.waitForJob()
        #expect(Self.files(root).isEmpty)
        #expect(!maker.hasFailed(request))
        #expect(maker.sharing == nil)
    }

    /// protects=AC 8 and DS5 for a writer failure: the request shows the
    /// failure line, no file is left and nothing is shared; the line is the
    /// failed request's only, and goes on a new request; fails_when=a
    /// partial file stays, the line is missing, or it shows on another
    /// month; no_claim=AVFoundation's own failure modes (the stub throws).
    @Test func aFailureShowsItsLineAndLeavesNoFile() async throws {
        let root = Self.root()
        defer { try? FileManager.default.removeItem(at: root) }
        let maker = WalkRecapVideoMaker(root: root, writer: StubWriter(ending: .fail).writer)
        let request = Self.request(Self.october)
        maker.start(request, picture: try await Self.picture(for: request), month: Self.october)
        await maker.waitForJob()
        #expect(maker.hasFailed(request))
        #expect(maker.sharing == nil)
        #expect(Self.files(root).isEmpty)

        let november = Self.request(Self.november)
        #expect(!maker.hasFailed(november))
        maker.requestChanged(to: november)
        #expect(!maker.hasFailed(request), "the line outlived its request")
    }

    /// protects=E5: a month change, a new history version or a sign-in
    /// cancels a render in flight, leaving no file and no line; a render's
    /// own request does not cancel it; fails_when=the old month's video
    /// reaches the share sheet, a file stays, or a same-request update
    /// cancels; no_claim=which view events call `requestChanged` (the
    /// view's `onChange(of: request)`).
    @Test func aNewRequestCancelsTheRender() async throws {
        let request = Self.request(Self.october)
        for next in [Self.request(Self.november), Self.request(Self.october, version: 2), Self.request(Self.october, user: UUID())] {
            let root = Self.root()
            defer { try? FileManager.default.removeItem(at: root) }
            let stub = StubWriter(ending: .waitForCancel)
            let maker = WalkRecapVideoMaker(root: root, writer: stub.writer)
            maker.start(request, picture: try await Self.picture(for: request), month: Self.october)
            while stub.started.value == 0 { try await Task.sleep(for: .milliseconds(5)) }
            maker.requestChanged(to: request)
            #expect(maker.isMaking(request), "its own request cancelled it")
            maker.requestChanged(to: next)
            #expect(!maker.isMaking(request))
            await maker.waitForJob()
            #expect(Self.files(root).isEmpty)
            #expect(maker.sharing == nil && !maker.hasFailed(request) && !maker.hasFailed(next))
        }
    }

    /// protects=E10 and DS5: the app leaving the foreground mid-render is a
    /// failure with the same line, with the real writer, and leaves no file;
    /// fails_when=the render goes on in the background, no line shows, or a
    /// file stays; no_claim=what iOS does to an encoder in the background
    /// (the maker stops it first).
    @Test func leavingTheForegroundFailsTheRender() async throws {
        let root = Self.root()
        defer { try? FileManager.default.removeItem(at: root) }
        let maker = WalkRecapVideoMaker(root: root)
        let request = Self.request(Self.october)
        maker.start(request, picture: try await Self.picture(for: request), month: Self.october)
        while maker.progress == 0 { try await Task.sleep(for: .milliseconds(5)) }
        maker.leftForeground()
        #expect(maker.hasFailed(request))
        await maker.waitForJob()
        #expect(Self.files(root).isEmpty)
        #expect(maker.sharing == nil)
    }

    /// protects=DS5's Clear History: it closes the share sheet (the item
    /// goes, which the presenter treats as a cancel) and deletes its file
    /// at once; while making, it cancels the render; fails_when=the sheet's
    /// item stays, or the file outlives the clear; no_claim=the system
    /// sheet's dismissal animation (presenter, on screen).
    @Test func clearHistoryClosesTheShareSheet() async throws {
        let root = Self.root()
        defer { try? FileManager.default.removeItem(at: root) }
        let maker = WalkRecapVideoMaker(root: root, writer: StubWriter(ending: .finish).writer)
        let request = Self.request(Self.october)
        maker.start(request, picture: try await Self.picture(for: request), month: Self.october)
        await maker.waitForJob()
        let share = try #require(maker.sharing)
        maker.historyCleared()
        #expect(maker.sharing == nil)
        #expect(!FileManager.default.fileExists(atPath: share.file.path))
        // The presenter's late finish for the closed sheet changes nothing.
        maker.shareFinished(share, completed: false)
        #expect(Self.files(root).isEmpty)
    }

    /// protects=E5's late results: a render that finishes after it was
    /// cancelled never reaches the share sheet and its file is deleted;
    /// fails_when=a cancelled render's file is shared or left behind;
    /// no_claim=none beyond protects.
    @Test func aLateResultIsDropped() async throws {
        let root = Self.root()
        defer { try? FileManager.default.removeItem(at: root) }
        let stub = StubWriter(ending: .finishIgnoringCancel)
        let maker = WalkRecapVideoMaker(root: root, writer: stub.writer)
        let request = Self.request(Self.october)
        maker.start(request, picture: try await Self.picture(for: request), month: Self.october)
        while stub.started.value == 0 { try await Task.sleep(for: .milliseconds(5)) }
        maker.cancel()
        await maker.waitForJob()
        #expect(maker.sharing == nil)
        #expect(Self.files(root).isEmpty)
    }

    /// protects=DS5's "Making the video" for Share Video in the session:
    /// it pauses playback and makes the shown request's video; a month
    /// with no new block, or a request whose picture is not ready, makes
    /// nothing; fails_when=playback keeps running, or a still month makes a
    /// video; no_claim=the button's enabled state (UI test, view).
    @Test func shareVideoPausesPlaybackAndNeedsANewBlock() async throws {
        let root = Self.root()
        defer { try? FileManager.default.removeItem(at: root) }
        let maker = WalkRecapVideoMaker(root: root, writer: StubWriter(ending: .waitForCancel).writer)
        let session = WalkRecapSession(
            snapshotter: UITestFixtures.FlatWalkSnapshotter(),
            loadLayers: { month, history in
                WalkRecapLayers.make(
                    month: month, prefix: WalkRewindPrefix(history: history), grid: StreetFixtures.cornerGrid()
                )
            },
            recordPlayed: { _ in },
            clock: ManualClock(),
            video: maker
        )
        let request = Self.request(Self.october)
        session.shareVideo(request, month: Self.october)
        #expect(maker.making == nil, "made a video before the picture was ready")

        await session.make(request, month: Self.october, history: Self.history, bodegas: .signedOut)
        session.show(Self.october)
        session.playback.play()
        #expect(session.playback.isPlaying)
        session.shareVideo(request, month: Self.october)
        #expect(!session.playback.isPlaying)
        #expect(maker.isMaking(request))
        maker.cancel()
        await maker.waitForJob()

        let still = WalkRecapMonth(month: R.november, history: Self.history, today: WalkedDayKey(value: 20261101))
        #expect(!still.hasNewBlocks)
        let stillRequest = Self.request(still)
        await session.make(stillRequest, month: still, history: Self.history, bodegas: .signedOut)
        session.shareVideo(stillRequest, month: still)
        #expect(maker.making == nil, "a month with no new block made a video")
    }
}
